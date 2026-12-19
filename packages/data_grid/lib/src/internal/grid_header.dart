import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../grid_data.dart';
import '../grid_model.dart';
import '../grid_style.dart';

/// How long the pointer must rest on a header before its tooltip appears.
const _kTooltipDelay = Duration(milliseconds: 400);

/// Column-header row. Each header is a draggable handle for reorder
/// and has a resize handle on its right edge. Click toggles sort.
class GridHeader<TypeTag> extends StatelessWidget {
  const GridHeader({
    super.key,
    required this.data,
    required this.model,
    required this.style,
    required this.height,
    required this.sortColumn,
    required this.sortDescending,
    required this.onSortToggle,
    required this.onWidthChanged,
    required this.onReorder,
    this.onAutoFitColumn,
    this.headerBuilder,
  });
  final GridData<TypeTag> data;
  final GridModel model;
  final GridStyle style;
  final double height;
  final String? sortColumn;
  final bool sortDescending;
  final void Function(int originalIdx)? onSortToggle;
  final void Function(int originalIdx, double width) onWidthChanged;
  final void Function(int originalIdx)? onAutoFitColumn;
  final void Function(int fromView, int toView) onReorder;
  final Widget Function(BuildContext context, int columnIdx, Widget header)? headerBuilder;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: style.headerBackground,
        border: Border(
          bottom: BorderSide(color: style.headerBorderStrong),
        ),
      ),
      child: Row(
        children: [
          for (var viewIndex = 0; viewIndex < model.order.length; viewIndex++)
            _HeaderCell<TypeTag>(
              viewIndex: viewIndex,
              originalIndex: model.viewToOriginal(viewIndex),
              spec: data.columns[model.viewToOriginal(viewIndex)],
              width: model.widthAt(viewIndex),
              height: height,
              style: style,
              isSorted: sortColumn == data.columns[model.viewToOriginal(viewIndex)].name,
              sortDescending: sortDescending,
              onSortToggle: onSortToggle,
              onWidthChanged: onWidthChanged,
              onAutoFitColumn: onAutoFitColumn,
              onReorder: onReorder,
              headerBuilder: headerBuilder,
            ),
        ],
      ),
    );
  }
}

/// Grab strip on a header cell's right edge. Wide enough to hit without
/// pixel hunting; it sits above the cell's reorder Draggable, so a near
/// miss starts a column reorder instead of a resize.
const double _kResizeHandleWidth = 10;

/// Resizes from where the drag started — start width plus total pointer
/// travel — rather than adding each event's delta to the last-built
/// width. When several pointer events land before the next rebuild, the
/// incremental form keeps only the last delta and the column falls
/// behind the cursor.
class _ColumnResizeHandle extends StatefulWidget {
  const _ColumnResizeHandle({
    required this.width,
    required this.accentColor,
    required this.onChanged,
    this.onDoubleTap,
  });
  final double width;
  final Color accentColor;
  final ValueChanged<double> onChanged;
  final VoidCallback? onDoubleTap;

  @override
  State<_ColumnResizeHandle> createState() => _ColumnResizeHandleState();
}

class _ColumnResizeHandleState extends State<_ColumnResizeHandle> {
  var _startWidth = 0.0;
  var _startX = 0.0;
  var _hovered = false;
  var _dragging = false;
  Offset? _downPos;
  Timer? _doubleClickWindow;

  @override
  void dispose() {
    _doubleClickWindow?.cancel();
    super.dispose();
  }

  /// Tracks stationary double-clicks via raw pointer events so no tap or
  /// double-tap recognizer competes with horizontal drags in the gesture arena.
  void _onPointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.mouse && event.buttons != kPrimaryButton) return;
    _downPos = event.position;
  }

  void _onPointerUp(PointerUpEvent event) {
    final down = _downPos;
    _downPos = null;
    if (down == null || widget.onDoubleTap == null) return;
    if ((event.position - down).distance > kTouchSlop) return;
    final window = _doubleClickWindow;
    if (window != null && window.isActive) {
      window.cancel();
      _doubleClickWindow = null;
      widget.onDoubleTap!();
      return;
    }
    _doubleClickWindow = Timer(kDoubleTapTimeout, () {});
  }

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _dragging;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerUp,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) {
            _startWidth = widget.width;
            _startX = details.globalPosition.dx;
            setState(() => _dragging = true);
          },
          onHorizontalDragUpdate: (details) {
            _doubleClickWindow?.cancel();
            widget.onChanged(
              _startWidth + details.globalPosition.dx - _startX,
            );
          },
          onHorizontalDragEnd: (_) => setState(() => _dragging = false),
          onHorizontalDragCancel: () => setState(() => _dragging = false),
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              width: active ? 2.0 : 0.0,
              color: active
                  ? widget.accentColor.withValues(alpha: _dragging ? 0.95 : 0.6)
                  : Colors.transparent,
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderCell<TypeTag> extends StatelessWidget {
  const _HeaderCell({
    required this.viewIndex,
    required this.originalIndex,
    required this.spec,
    required this.width,
    required this.height,
    required this.style,
    required this.isSorted,
    required this.sortDescending,
    required this.onSortToggle,
    required this.onWidthChanged,
    required this.onAutoFitColumn,
    required this.onReorder,
    required this.headerBuilder,
  });
  final int viewIndex;
  final int originalIndex;
  final GridColumnSpec<TypeTag> spec;
  final double width;
  final double height;
  final GridStyle style;
  final bool isSorted;
  final bool sortDescending;
  final void Function(int originalIdx)? onSortToggle;
  final void Function(int originalIdx, double width) onWidthChanged;
  final void Function(int originalIdx)? onAutoFitColumn;
  final void Function(int fromView, int toView) onReorder;
  final Widget Function(BuildContext context, int columnIdx, Widget header)? headerBuilder;

  @override
  Widget build(BuildContext context) {
    final badges = <String>[
      if (spec.primaryKey) 'PK',
      if (spec.indexed && !spec.primaryKey) 'IDX',
    ];

    final body = Container(
      width: width,
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 4.0),
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: style.cellBorder)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        spec.name,
                        style: style.headerTitleStyle,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (spec.marker != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 4.0),
                        child: Text(
                          spec.marker!,
                          style: style.headerSubtitleStyle,
                        ),
                      ),
                    if (badges.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 4.0),
                        child: Text(
                          badges.join('/'),
                          style: style.headerSubtitleStyle.copyWith(
                            color: style.accent,
                          ),
                        ),
                      ),
                    if (isSorted)
                      Icon(
                        sortDescending ? Icons.arrow_drop_down : Icons.arrow_drop_up,
                        size: 14.0,
                        color: style.textColor,
                      ),
                  ],
                ),
                if (spec.typeLabel.isNotEmpty)
                  Text(
                    spec.typeLabel,
                    style: style.headerSubtitleStyle,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    final draggable = Draggable<int>(
      data: viewIndex,
      axis: Axis.horizontal,
      feedback: Material(
        elevation: 4.0,
        color: style.headerBackground,
        child: SizedBox(
          width: width,
          height: height,
          child: Opacity(opacity: 0.85, child: body),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: body),
      // One node named for the column, with the sort as its value, so a
      // screen reader or an agent reads `button "email" value="sorted
      // ascending"` rather than the title, badges and type as loose text.
      child: Semantics(
        container: true,
        button: onSortToggle != null,
        label: spec.name,
        value: isSorted ? (sortDescending ? 'sorted descending' : 'sorted ascending') : null,
        onTap: onSortToggle == null ? null : () => onSortToggle!(originalIndex),
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onSortToggle == null ? null : () => onSortToggle!(originalIndex),
          child: _wrapped(context, body),
        ),
      ),
    );

    final dropTarget = DragTarget<int>(
      onWillAcceptWithDetails: (details) => details.data != viewIndex,
      onAcceptWithDetails: (details) => onReorder(details.data, viewIndex),
      builder: (_, candidate, rejected) {
        return Stack(
          children: [
            draggable,
            if (candidate.isNotEmpty)
              Positioned(
                left: 0.0,
                top: 0.0,
                bottom: 0.0,
                width: 2.0,
                child: Container(color: style.accent),
              ),
          ],
        );
      },
    );

    return Stack(
      children: [
        dropTarget,
        Positioned(
          right: 0.0,
          top: 0.0,
          bottom: 0.0,
          width: _kResizeHandleWidth,
          child: _ColumnResizeHandle(
            width: width,
            accentColor: style.accent,
            onChanged: (next) => onWidthChanged(originalIndex, next),
            onDoubleTap: onAutoFitColumn == null ? null : () => onAutoFitColumn!(originalIndex),
          ),
        ),
      ],
    );
  }

  /// The whole header cell (not just its title) carries the tooltip, so
  /// hovering anywhere on it shows what the column is.
  Widget _wrapped(BuildContext context, Widget body) {
    final builder = headerBuilder;
    if (builder != null) return builder(context, originalIndex, body);
    final tooltip = spec.tooltip;
    if (tooltip == null || tooltip.isEmpty) return body;
    return Tooltip(
      message: tooltip,
      waitDuration: _kTooltipDelay,
      child: body,
    );
  }
}
