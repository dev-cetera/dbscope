part of '../linked_view.dart';

/// Canvas: hosts the node Stack, applies pan/zoom locally during gestures
/// so per-frame drag doesn't trigger an app-wide rebuild. Drag deltas only
/// commit to LinkedTab + notify AppState on drag-end.
class _Canvas extends StatefulWidget {
  const _Canvas({
    required this.tab,
    required this.onRowNodeMounted,
    required this.onViewChanged,
    this.onRowNodeActivate,
    this.onNodeContextMenu,
  });
  final LinkedTab tab;

  /// Called after a wheel zoom changes `tab.scale` / `tab.pan`, so the
  /// view can refresh what shows them (the header's zoom percentage)
  /// without notifying the whole window on every wheel tick.
  final VoidCallback onViewChanged;

  /// Called when a row node first mounts so the view can kick off the
  /// catalog + row load. The _NodeShell forwards this through.
  final void Function(LinkedRowNode node) onRowNodeMounted;

  /// Drill-in action. When the user clicks the SchemaCard's open
  /// button on a row node, this fires with the node so the host can
  /// open the row in a Table tab, the Navigator, the inspector, etc.
  /// null hides the open button.
  final void Function(LinkedRowNode node)? onRowNodeActivate;

  /// Right-click handler. Called with the node and the global pointer
  /// position so the host can show a context menu anchored to the click.
  final void Function(LinkedNode node, Offset globalPosition)? onNodeContextMenu;

  @override
  State<_Canvas> createState() => _CanvasState();
}

class _CanvasState extends State<_Canvas> with SingleTickerProviderStateMixin {
  /// Live pan delta accumulated during a background-pan gesture. Added
  /// to `tab.pan` for display; committed on `panEnd`.
  Offset _panDelta = Offset.zero;

  /// Active per-node drag. While set, the node renders at `node.position
  /// + _dragDelta`; on `panEnd` the delta is committed to `node.position`.
  String? _dragNodeId;
  Offset _dragDelta = Offset.zero;

  /// Active per-node width resize. While non-null, `_separateResizedNodes`
  /// holds off so neighbouring cards do not jump on every pointer move; one
  /// separation pass runs when the resize ends.
  String? _resizingNodeId;

  // Trackpad pinch / two-finger pan state (mirrors SchemaCanvas).
  var _pinchBaseScale = 1.0;
  Offset _pinchPan = Offset.zero;
  Offset _pinchFocalLocal = Offset.zero;

  /// Last-interacted node id. Renders last so it sits on top of the
  /// stack — clicking, dragging, or just touching the header brings the
  /// node forward without changing tab.nodes order.
  String? _topNodeId;

  /// Node widgets built at the start of a node drag, by node id. A drag
  /// only moves nodes, so handing Flutter the same widget instance each
  /// pointer move lets it skip rebuilding every card. Cleared when a
  /// drag starts and ends.
  final _dragCards = <String, Widget>{};

  /// Node ids whose width has already been auto-fitted at least once.
  /// We only auto-grow on first paint; subsequent paints leave the
  /// width alone so a manual resize is sticky.
  final _autoSizedOnce = <String>{};

  /// Each row node's size as of the last build. A card that appears or
  /// changes size (width auto-fit, columns loading, a manual resize)
  /// pushes its neighbours away so cards never sit on top of each other.
  /// Null until the first build, which takes the layout as given.
  Map<String, Size>? _lastSizes;

  /// Drives the chevron animation on edges. 0..1, wraps every cycle.
  late final Ticker _ticker;
  final _chevronPhase = ValueNotifier<double>(0.0);
  Duration _lastTick = Duration.zero;
  static const _kChevronCycle = Duration(milliseconds: 3500);

  /// Where this canvas's top-left sat inside the window on the previous
  /// frame. See [_anchorViewport].
  Offset? _lastViewportOrigin;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _chevronPhase.dispose();
    super.dispose();
  }

  /// Advances the chevrons only. The edge painter repaints from
  /// [_chevronPhase] by itself, so the animation never rebuilds the cards.
  void _onTick(Duration elapsed) {
    _anchorViewport();
    final dt = elapsed - _lastTick;
    _lastTick = elapsed;
    final ms = dt.inMicroseconds / Duration.microsecondsPerMillisecond;
    final delta = ms / _kChevronCycle.inMilliseconds;
    _chevronPhase.value = (_chevronPhase.value + delta) % 1.0;
  }

  /// Keep the nodes pinned to the screen when the viewport's own origin
  /// moves. `tab.pan` is canvas-local, so a node sits at `pan +
  /// position * scale` measured from this widget's top-left; when the
  /// left row-picker panel opens, closes, or is dragged, that top-left
  /// slides and the whole graph slides with it. Shifting the pan by the
  /// inverse holds every node where it is on screen.
  ///
  /// Twin of `_SchemaCanvasState._anchorViewport` in
  /// package:schema_viewer — same reasoning, same ticker-driven hook.
  void _anchorViewport() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    final previous = _lastViewportOrigin;
    _lastViewportOrigin = origin;
    // First frame: record the baseline, never correct against it.
    if (previous == null || origin == previous) return;
    // Only this canvas draws from `pan`, so rebuild just the canvas: a
    // window-wide notify here ran every frame of a panel drag.
    setState(() => widget.tab.pan -= origin - previous);
  }

  Offset get _effectivePan => widget.tab.pan + _panDelta;
  double get _scale => widget.tab.scale;

  void _onBackgroundPanUpdate(DragUpdateDetails details) {
    setState(() => _panDelta += details.delta);
  }

  void _onBackgroundPanEnd() {
    if (_panDelta == Offset.zero) return;
    widget.tab.pan += _panDelta;
    _panDelta = Offset.zero;
    AppState.instance.notifyChange();
  }

  void _onNodeDragStart(LinkedNode node) {
    setState(() {
      _dragCards.clear();
      _dragNodeId = node.id;
      _dragDelta = Offset.zero;
      _topNodeId = node.id;
    });
  }

  void _bringToFront(LinkedNode node) {
    if (_topNodeId == node.id) return;
    setState(() => _topNodeId = node.id);
  }

  void _onNodeDragUpdate(DragUpdateDetails details) {
    // _NodeShell sits inside a FittedBox that hit-tests with the inverse
    // scale applied, so gesture deltas reported inside the shell are
    // already in canvas (unscaled) units — no further division needed.
    setState(() => _dragDelta += details.delta);
  }

  void _onNodeDragEnd() {
    final id = _dragNodeId;
    if (id == null) {
      setState(() {
        _dragDelta = Offset.zero;
      });
      return;
    }
    final node = widget.tab.nodes.cast<LinkedNode?>().firstWhere(
      (candidate) => candidate?.id == id,
      orElse: () => null,
    );
    if (node != null && _dragDelta != Offset.zero) {
      node.position += _dragDelta;
      _separateFrom({node.id});
    }
    setState(() {
      _dragCards.clear();
      _dragNodeId = null;
      _dragDelta = Offset.zero;
    });
    if (node != null) AppState.instance.notifyChange();
  }

  /// Mouse wheel + Ctrl/Cmd zooms the canvas around the pointer. Plain
  /// wheel passes through so trackpad scroll on a list node still works.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final isZoomModifierPressed =
        keys.contains(LogicalKeyboardKey.controlLeft) ||
        keys.contains(LogicalKeyboardKey.controlRight) ||
        keys.contains(LogicalKeyboardKey.metaLeft) ||
        keys.contains(LogicalKeyboardKey.metaRight);
    if (!isZoomModifierPressed) return;
    final factor = event.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1;
    final newScale = (widget.tab.scale * factor).clamp(0.25, 3.0);
    if (newScale == widget.tab.scale) return;
    // Keep the point under the cursor stable. Canvas-space point under
    // the cursor before the zoom equals (screen - pan) / scale; after the
    // zoom we want the same canvas point under the same screen point, so
    // pan must move to: screen - canvasPoint * newScale.
    final box = context.findRenderObject() as RenderBox?;
    if (box != null) {
      final local = box.globalToLocal(event.position);
      final canvasPoint = (local - _effectivePan) / widget.tab.scale;
      widget.tab.pan = local - canvasPoint * newScale - _panDelta;
    }
    widget.tab.scale = newScale;
    widget.onViewChanged();
  }

  /// Trackpad pinch-to-zoom and two-finger pan on macOS (same baseline
  /// integration as `SchemaCanvas`).
  void _onPanZoomStart(PointerPanZoomStartEvent event) {
    _pinchBaseScale = widget.tab.scale;
    _pinchPan = widget.tab.pan + _panDelta;
    _pinchFocalLocal = event.localPosition;
  }

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    final newScale = (_pinchBaseScale * event.scale).clamp(0.25, 3.0);
    final canvasPoint = (_pinchFocalLocal - _pinchPan) / _pinchBaseScale;
    final newPan = _pinchFocalLocal - canvasPoint * newScale + event.pan;
    _panDelta = Offset.zero;
    widget.tab.scale = newScale;
    widget.tab.pan = newPan;
    setState(() {});
    widget.onViewChanged();
  }

  void _onPanZoomEnd(PointerPanZoomEndEvent event) {
    if (_panDelta != Offset.zero) {
      widget.tab.pan += _panDelta;
      _panDelta = Offset.zero;
    }
    AppState.instance.notifyChange();
  }

  /// Push neighbours away from every card that is new or changed size
  /// since the last build. The first build only records sizes, so a
  /// restored canvas keeps the layout the user left it in.
  void _separateResizedNodes(
    List<LinkedRowNode> rows,
    List<ForeignKey> foreignKeys,
  ) {
    final sizes = <String, Size>{
      for (final node in rows) node.id: Size(node.width, _nodeHeightFor(node, foreignKeys)),
    };
    final previous = _lastSizes;
    _lastSizes = sizes;
    if (previous == null || _resizingNodeId != null) return;
    final grown = <String>{
      for (final entry in sizes.entries)
        if (previous[entry.key] != entry.value) entry.key,
    };
    if (grown.isNotEmpty) _separateFrom(grown, sizes: sizes);
  }

  /// Push every row node that overlaps one of [pinnedIds] (or a node
  /// pushed in turn) out of the way. [pinnedIds] keep their positions.
  void _separateFrom(Set<String> pinnedIds, {Map<String, Size>? sizes}) {
    final foreignKeys = widget.tab.foreignKeys;
    final rows = {
      for (final node in widget.tab.nodes)
        if (node is LinkedRowNode) node.id: node,
    };
    final positions = {for (final node in rows.values) node.id: node.position};
    final moved = cascadeSeparate(
      movedIds: pinnedIds,
      positions: positions,
      dimsFor: (id) {
        final node = rows[id];
        if (node == null) return null;
        final size = sizes?[id] ?? Size(node.width, _nodeHeightFor(node, foreignKeys));
        return (w: size.width, h: size.height);
      },
      allIds: positions.keys,
    );
    for (final id in moved) {
      rows[id]!.position = positions[id]!;
    }
  }

  /// Build only the LinkedRowNode positions. `_topNodeId` (if any) is
  /// rendered last so it stacks on top.
  List<Widget> _buildRowNodes(Offset pan) {
    final foreignKeys = widget.tab.foreignKeys;
    final rows = <LinkedRowNode>[
      for (final node in widget.tab.nodes)
        if (node is LinkedRowNode) node,
    ];
    final topIndex = _topNodeId == null ? -1 : rows.indexWhere((row) => row.id == _topNodeId);
    if (topIndex >= 0) {
      final top = rows.removeAt(topIndex);
      rows.add(top);
    }
    // Auto-fit the width once FKs are loaded and the user hasn't
    // resized the card themselves. We only widen, never shrink — so a
    // manual resize sticks. Done for every card before any is placed,
    // so the separation pass below sees final sizes.
    for (final node in rows) {
      if (widget.tab.fksLoaded && !_autoSizedOnce.contains(node.id)) {
        final fit = _autoWidthFor(node, foreignKeys);
        if (fit > node.width) node.width = fit;
        _autoSizedOnce.add(node.id);
      }
    }
    _separateResizedNodes(rows, foreignKeys);
    return [
      for (final node in rows)
        () {
          final height = _nodeHeightFor(node, foreignKeys);
          final width = node.width;
          Widget buildScaledNode() => RepaintBoundary(
            child: _ScaledNode(
              scale: _scale,
              width: width,
              height: height,
              child: _NodeShell(
                node: node,
                tab: widget.tab,
                isSelected: widget.tab.selectedNodeId == node.id,
                onDragStart: () => _onNodeDragStart(node),
                onDragUpdate: _onNodeDragUpdate,
                onDragEnd: _onNodeDragEnd,
                onTap: () {
                  _bringToFront(node);
                  widget.tab.selectedNodeId = node.id;
                  widget.tab.previewRow = null;
                  AppState.instance.notifyChange();
                },
                onMount: () => widget.onRowNodeMounted(node),
                onActivate: widget.onRowNodeActivate == null
                    ? null
                    : () => widget.onRowNodeActivate!(node),
                onSecondaryTapDown: (globalPosition) =>
                    widget.onNodeContextMenu?.call(node, globalPosition),
                onResizeStart: () => setState(() => _resizingNodeId = node.id),
                onResizeWidth: (nextWidth) {
                  final clamped = nextWidth.clamp(_kMinNodeWidth, 1000.0);
                  if (clamped == node.width) return;
                  setState(() => node.width = clamped);
                },
                onResizeEnd: () {
                  setState(() {
                    _resizingNodeId = null;
                    _separateFrom({node.id});
                  });
                  AppState.instance.notifyChange();
                },
              ),
            ),
          );
          return Positioned(
            key: ValueKey(node.id),
            left:
                pan.dx +
                (node.position.dx + (node.id == _dragNodeId ? _dragDelta.dx : 0.0)) * _scale,
            top:
                pan.dy +
                (node.position.dy + (node.id == _dragNodeId ? _dragDelta.dy : 0.0)) * _scale,
            width: width * _scale,
            height: height * _scale,
            child: _dragNodeId == null
                ? buildScaledNode()
                : _dragCards.putIfAbsent(node.id, buildScaledNode),
          );
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tab = widget.tab;
    final rowCount = tab.nodes.whereType<LinkedRowNode>().length;
    if (rowCount == 0) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: _onBackgroundPanUpdate,
        onPanEnd: (_) => _onBackgroundPanEnd(),
        child: const EmptyState(
          icon: Icons.hub_outlined,
          iconSize: 56.0,
          message:
              'Pick a row from the left panel to drop it on the canvas. '
              'Its FK-linked rows expand automatically.',
        ),
      );
    }

    final pan = _effectivePan;

    // Background-pan is its own layer in the Stack BENEATH the nodes —
    // hit tests resolve top-down, so a drag that starts on a node body
    // never reaches the background pan handler (which would otherwise
    // steal text selection / cell edit gestures).
    return Listener(
      onPointerSignal: _onPointerSignal,
      onPointerPanZoomStart: _onPanZoomStart,
      onPointerPanZoomUpdate: _onPanZoomUpdate,
      onPointerPanZoomEnd: _onPanZoomEnd,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: _onBackgroundPanUpdate,
                onPanEnd: (_) => _onBackgroundPanEnd(),
              ),
            ),
            // Its own layer: the chevrons repaint every frame, and without
            // the boundary each repaint would repaint every card too.
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _EdgePainter(
                    tab: tab,
                    pan: pan,
                    scale: _scale,
                    dragNodeId: _dragNodeId,
                    dragDelta: _dragDelta,
                    chevronPhase: _chevronPhase,
                  ),
                ),
              ),
            ),
            // Only row nodes render as cards. LinkedListNode is kept for
            // bookkeeping but no longer drawn — the left side panel is the
            // searchable row picker now.
            ..._buildRowNodes(pan),
          ],
        ),
      ),
    );
  }
}

/// Scales the child to fill the laid-out (already-scaled) `Positioned`
/// slot. Internally renders the child at its natural unscaled size and
/// uses FittedBox to scale during paint — this lets the edge painter
/// keep using the unscaled column layout coordinates while the visible
/// card matches the Positioned dimensions exactly. Direct
/// `Transform.scale` doesn't work here because tight parent constraints
/// prevent the inner SizedBox from reaching its requested unscaled
/// size, which causes the scale to compound and the connector
/// endpoints to drift away from the card edges as you zoom.
class _ScaledNode extends StatelessWidget {
  const _ScaledNode({
    required this.scale,
    required this.width,
    required this.height,
    required this.child,
  });
  final double scale;
  final double width;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (scale == 1.0) {
      return SizedBox(width: width, height: height, child: child);
    }
    return FittedBox(
      fit: BoxFit.fill,
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: height,
        child: child,
      ),
    );
  }
}
