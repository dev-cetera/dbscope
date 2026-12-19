import 'package:flutter/material.dart';

enum ResizeSide { left, right }

/// Wraps [child] in a `SizedBox` of [width] with a thin drag handle on
/// the [side] edge. Dragging resizes it live, clamped to
/// [[minWidth], [maxWidth]], and [onResized] reports the final width
/// once, when the drag ends.
///
/// The parent owns the width (controlled-component pattern); only the
/// width of a drag in progress lives here. Reporting every pointer move
/// instead made each caller notify the whole window, so a drag rebuilt
/// the sidebar, the open tab and the tab strip on every frame.
class Resizable extends StatefulWidget {
  const Resizable({
    super.key,
    required this.width,
    required this.onResized,
    required this.child,
    this.minWidth = 120,
    this.maxWidth = 2000,
    this.side = ResizeSide.right,
  });
  final double width;
  final double minWidth;
  final double maxWidth;
  final ResizeSide side;
  final ValueChanged<double> onResized;
  final Widget child;

  @override
  State<Resizable> createState() => _ResizableState();
}

class _ResizableState extends State<Resizable> {
  /// Unclamped width during a drag in progress; null when idle.
  /// Keeping it unclamped while clamping only for display/commit ensures
  /// dragging past [Resizable.minWidth]/[Resizable.maxWidth] and back keeps
  /// the handle aligned with the cursor instead of jumping immediately on
  /// reversal.
  double? _rawDragWidth;
  var _hovered = false;

  double? get _clampedDragWidth => _rawDragWidth?.clamp(widget.minWidth, widget.maxWidth);

  void _endDrag() {
    final width = _clampedDragWidth;
    if (width == null) return;
    setState(() => _rawDragWidth = null);
    if (width != widget.width) widget.onResized(width);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDragging = _rawDragWidth != null;
    final active = _hovered || isDragging;
    final handle = MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => setState(() => _rawDragWidth = widget.width),
        onHorizontalDragUpdate: (details) {
          final delta = widget.side == ResizeSide.right ? details.delta.dx : -details.delta.dx;
          final prevClamped = _clampedDragWidth;
          _rawDragWidth = (_rawDragWidth ?? widget.width) + delta;
          if (_clampedDragWidth != prevClamped) setState(() {});
        },
        onHorizontalDragEnd: (_) => _endDrag(),
        onHorizontalDragCancel: _endDrag,
        child: Container(
          width: 6.0,
          color: Colors.transparent,
          alignment: Alignment.center,
          child: Container(
            width: active ? 2.0 : 1.0,
            color:
                active
                    ? theme.colorScheme.primary.withValues(alpha: isDragging ? 0.9 : 0.55)
                    : theme.dividerColor,
          ),
        ),
      ),
    );
    return SizedBox(
      width: _clampedDragWidth ?? widget.width,
      child: Row(
        children: [
          if (widget.side == ResizeSide.left) handle,
          Expanded(child: widget.child),
          if (widget.side == ResizeSide.right) handle,
        ],
      ),
    );
  }
}
