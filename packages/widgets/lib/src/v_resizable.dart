import 'package:flutter/material.dart';

enum VResizeSide { top, bottom }

/// Vertically resizable container. Wraps [child] in a `SizedBox` of
/// [height] with a thin horizontal drag handle on the [side] edge.
/// Dragging resizes it live and [onResized] reports the final height
/// once, when the drag ends. See `Resizable` for why.
class VResizable extends StatefulWidget {
  const VResizable({
    super.key,
    required this.height,
    required this.onResized,
    required this.child,
    this.minHeight = 80,
    this.maxHeight = 2000,
    this.side = VResizeSide.bottom,
  });
  final double height;
  final double minHeight;
  final double maxHeight;
  final VResizeSide side;
  final ValueChanged<double> onResized;
  final Widget child;

  @override
  State<VResizable> createState() => _VResizableState();
}

class _VResizableState extends State<VResizable> {
  /// Unclamped height during a drag in progress; null when idle. See
  /// `Resizable` for why clamping happens only on display and commit.
  double? _rawDragHeight;
  var _hovered = false;

  double? get _clampedDragHeight => _rawDragHeight?.clamp(widget.minHeight, widget.maxHeight);

  void _endDrag() {
    final height = _clampedDragHeight;
    if (height == null) return;
    setState(() => _rawDragHeight = null);
    if (height != widget.height) widget.onResized(height);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDragging = _rawDragHeight != null;
    final active = _hovered || isDragging;
    final handle = MouseRegion(
      cursor: SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: (_) => setState(() => _rawDragHeight = widget.height),
        onVerticalDragUpdate: (details) {
          final delta = widget.side == VResizeSide.bottom ? details.delta.dy : -details.delta.dy;
          final prevClamped = _clampedDragHeight;
          _rawDragHeight = (_rawDragHeight ?? widget.height) + delta;
          if (_clampedDragHeight != prevClamped) setState(() {});
        },
        onVerticalDragEnd: (_) => _endDrag(),
        onVerticalDragCancel: _endDrag,
        child: Container(
          height: 6.0,
          color: Colors.transparent,
          alignment: Alignment.center,
          child: Container(
            height: active ? 2.0 : 1.0,
            color:
                active
                    ? theme.colorScheme.primary.withValues(alpha: isDragging ? 0.9 : 0.55)
                    : theme.dividerColor,
          ),
        ),
      ),
    );
    return SizedBox(
      height: _clampedDragHeight ?? widget.height,
      child: Column(
        children: [
          if (widget.side == VResizeSide.top) handle,
          Expanded(child: widget.child),
          if (widget.side == VResizeSide.bottom) handle,
        ],
      ),
    );
  }
}
