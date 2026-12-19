import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../grid_style.dart';

/// Single row in [showGridDesktopMenu].
class GridContextItem<T> {
  const GridContextItem({
    required this.value,
    required this.label,
    this.icon,
    this.shortcut,
    this.tooltip,
    this.enabled = true,
    this.destructive = false,
  }) : isDivider = false;

  const GridContextItem.divider()
      : value = null,
        label = '',
        icon = null,
        shortcut = null,
        tooltip = null,
        enabled = false,
        destructive = false,
        isDivider = true;

  final T? value;
  final String label;
  final IconData? icon;
  final String? shortcut;
  final String? tooltip;
  final bool enabled;
  final bool destructive;
  final bool isDivider;
}

/// Crisp desktop context menu for the data grid. Matches the compact 24 px
/// row geometry, 1 px hairline dividers, aligned icon gutter, right-aligned
/// shortcuts, keyboard navigation, and instant open of the app's menus
/// without adding a package dependency from `data_grid` to `widgets`.
Future<T?> showGridDesktopMenu<T>({
  required BuildContext context,
  required Offset globalPosition,
  required GridStyle style,
  required List<GridContextItem<T>> items,
}) async {
  final cleaned = <GridContextItem<T>>[];
  for (final item in items) {
    if (item.isDivider && (cleaned.isEmpty || cleaned.last.isDivider)) continue;
    cleaned.add(item);
  }
  while (cleaned.isNotEmpty && cleaned.last.isDivider) {
    cleaned.removeLast();
  }
  if (cleaned.isEmpty) return null;

  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (overlay == null) return null;
  final localAnchor = overlay.globalToLocal(globalPosition);

  return showGeneralDialog<T>(
    context: context,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (dialogContext, animation, secondaryAnimation) => _GridDesktopMenu<T>(
      anchor: localAnchor,
      style: style,
      items: cleaned,
    ),
  );
}

class _GridDesktopMenu<T> extends StatefulWidget {
  const _GridDesktopMenu({
    required this.anchor,
    required this.style,
    required this.items,
  });

  final Offset anchor;
  final GridStyle style;
  final List<GridContextItem<T>> items;

  @override
  State<_GridDesktopMenu<T>> createState() => _GridDesktopMenuState<T>();
}

class _GridDesktopMenuState<T> extends State<_GridDesktopMenu<T>> {
  final _focusNode = FocusNode(debugLabel: 'grid-context-menu');
  int? _activeIndex;

  bool _isSelectable(GridContextItem<T> item) =>
      !item.isDivider && item.enabled && item.value != null;

  void _step(int delta) {
    final selectable = <int>[
      for (var i = 0; i < widget.items.length; i++)
        if (_isSelectable(widget.items[i])) i,
    ];
    if (selectable.isEmpty) return;
    final currentPos = _activeIndex == null ? -1 : selectable.indexOf(_activeIndex!);
    final int nextPos;
    if (currentPos < 0) {
      nextPos = delta > 0 ? 0 : selectable.length - 1;
    } else {
      nextPos = (currentPos + delta) % selectable.length;
    }
    setState(() => _activeIndex = selectable[nextPos < 0 ? nextPos + selectable.length : nextPos]);
  }

  void _activateCurrent() {
    final idx = _activeIndex;
    if (idx == null || idx < 0 || idx >= widget.items.length) return;
    final item = widget.items[idx];
    if (!_isSelectable(item)) return;
    Navigator.of(context).pop<T>(item.value);
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _step(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _activateCurrent();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isSquare = theme.dialogTheme.shape is RoundedRectangleBorder &&
        (theme.dialogTheme.shape! as RoundedRectangleBorder).borderRadius == BorderRadius.zero;
    final outerRadius = isSquare ? 0.0 : 5.0;
    final itemRadius = isSquare ? 0.0 : 3.0;
    final surfaceBg = theme.popupMenuTheme.color ?? widget.style.headerBackground;
    final borderColor = isDark ? widget.style.headerBorderStrong : widget.style.cellBorder;
    final highlightBg = isSquare
        ? widget.style.accent
        : (isDark ? widget.style.accentSoft : widget.style.focusBackground);
    final highlightFg =
        isSquare ? theme.colorScheme.onPrimary : (isDark ? Colors.white : widget.style.textColor);
    final hasIcons = widget.items.any((e) => !e.isDivider && e.icon != null);
    final fontFamily = theme.textTheme.bodyMedium?.fontFamily;
    final bodySize = theme.textTheme.bodyMedium?.fontSize ?? 13.0;
    final smallSize = theme.textTheme.bodySmall?.fontSize ?? 11.0;
    final maxMenuHeight = (MediaQuery.sizeOf(context).height - 16.0).clamp(120.0, 900.0);

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Stack(
        children: [
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => Navigator.of(context).pop(),
              child: const SizedBox.expand(),
            ),
          ),
          CustomSingleChildLayout(
            delegate: _GridMenuPositionDelegate(anchor: widget.anchor, margin: 8.0),
            child: Material(
              type: MaterialType.transparency,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: 180.0,
                  maxWidth: 340.0,
                  maxHeight: maxMenuHeight,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: surfaceBg,
                    borderRadius: BorderRadius.circular(outerRadius),
                    border: Border.all(color: borderColor),
                    boxShadow: isSquare
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.14),
                              blurRadius: 14.0,
                              offset: const Offset(0.0, 6.0),
                            ),
                          ],
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(isSquare ? 2.0 : 4.0),
                    child: SingleChildScrollView(
                      child: IntrinsicWidth(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < widget.items.length; i++)
                              _buildRow(
                                i,
                                widget.items[i],
                                theme: theme,
                                hasIcons: hasIcons,
                                isSquare: isSquare,
                                itemRadius: itemRadius,
                                highlightBg: highlightBg,
                                highlightFg: highlightFg,
                                fontFamily: fontFamily,
                                bodySize: bodySize,
                                smallSize: smallSize,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(
    int index,
    GridContextItem<T> item, {
    required ThemeData theme,
    required bool hasIcons,
    required bool isSquare,
    required double itemRadius,
    required Color highlightBg,
    required Color highlightFg,
    required String? fontFamily,
    required double bodySize,
    required double smallSize,
  }) {
    if (item.isDivider) {
      return Padding(
        padding: EdgeInsets.symmetric(
          vertical: isSquare ? 3.0 : 4.0,
          horizontal: isSquare ? 2.0 : 6.0,
        ),
        child: Container(height: 1.0, color: widget.style.cellBorder),
      );
    }

    final selectable = _isSelectable(item);
    final active = selectable && _activeIndex == index;
    final Color fg;
    final Color? bg;
    if (!selectable) {
      fg = widget.style.mutedTextColor.withValues(alpha: 0.55);
      bg = null;
    } else if (active) {
      fg = item.destructive
          ? (isSquare ? theme.colorScheme.onError : theme.colorScheme.onErrorContainer)
          : highlightFg;
      bg = item.destructive
          ? (isSquare ? theme.colorScheme.error : theme.colorScheme.errorContainer)
          : highlightBg;
    } else if (item.destructive) {
      fg = theme.colorScheme.error;
      bg = null;
    } else {
      fg = widget.style.textColor;
      bg = null;
    }

    Widget row = MouseRegion(
      cursor: selectable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) {
        if (selectable && _activeIndex != index) {
          setState(() => _activeIndex = index);
        }
      },
      onExit: (_) {
        if (_activeIndex == index) {
          setState(() => _activeIndex = null);
        }
      },
      child: Semantics(
        container: true,
        button: true,
        enabled: selectable,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: selectable ? () => Navigator.of(context).pop<T>(item.value) : null,
          child: Container(
            height: 24.0,
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(itemRadius),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasIcons) ...[
                  SizedBox(
                    width: 16.0,
                    child: item.icon != null
                        ? Center(child: Icon(item.icon, size: 14.0, color: fg))
                        : null,
                  ),
                  const SizedBox(width: 7.0),
                ],
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontSize: bodySize,
                      color: fg,
                      height: 1.2,
                    ),
                  ),
                ),
                if (item.shortcut != null) ...[
                  const SizedBox(width: 18.0),
                  Text(
                    item.shortcut!,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontSize: smallSize,
                      color: active ? fg.withValues(alpha: 0.85) : widget.style.mutedTextColor,
                      height: 1.2,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    final tooltip = item.tooltip;
    if (tooltip != null && tooltip.isNotEmpty) {
      row = Tooltip(message: tooltip, child: row);
    }
    return row;
  }
}

class _GridMenuPositionDelegate extends SingleChildLayoutDelegate {
  _GridMenuPositionDelegate({required this.anchor, required this.margin});

  final Offset anchor;
  final double margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(constraints.biggest);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var x = anchor.dx;
    var y = anchor.dy;
    if (x + childSize.width > size.width - margin) {
      x = anchor.dx - childSize.width;
    }
    if (y + childSize.height > size.height - margin) {
      y = anchor.dy - childSize.height;
    }
    final maxX = (size.width - childSize.width - margin).clamp(margin, size.width);
    final maxY = (size.height - childSize.height - margin).clamp(margin, size.height);
    return Offset(x.clamp(margin, maxX), y.clamp(margin, maxY));
  }

  @override
  bool shouldRelayout(_GridMenuPositionDelegate oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.margin != margin;
}
