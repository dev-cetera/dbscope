import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chrome.dart';
import 'palette.dart';

/// Pass as `popUpAnimationStyle` to any Material `showMenu` / `PopupMenuButton`
/// that remains. Desktop menus appear at once without Material's 300 ms grow.
const AnimationStyle kInstantPopUp = AnimationStyle.noAnimation;

/// Single entry for [showAppContextMenu]. Use [AppMenuEntry.divider] for a
/// hairline separator between groups, or [AppMenuEntry.header] for a quiet
/// non-interactive section label. A null [value] also acts as non-selectable.
class AppMenuEntry<T> {
  const AppMenuEntry({
    this.value,
    this.label,
    this.icon,
    this.shortcut,
    this.tooltip,
    this.checked = false,
    this.enabled = true,
    this.destructive = false,
  }) : divider = false,
       header = false;

  const AppMenuEntry.divider()
    : value = null,
      label = null,
      icon = null,
      shortcut = null,
      tooltip = null,
      checked = false,
      enabled = false,
      destructive = false,
      divider = true,
      header = false;

  const AppMenuEntry.header(String this.label)
    : value = null,
      icon = null,
      shortcut = null,
      tooltip = null,
      checked = false,
      enabled = false,
      destructive = false,
      divider = false,
      header = true;

  final T? value;
  final String? label;
  final IconData? icon;
  final String? shortcut;
  final String? tooltip;
  final bool checked;
  final bool enabled;
  final bool destructive;
  final bool divider;
  final bool header;
}

/// Crisp desktop popup menu for right-click context menus, dropdowns, and
/// toolbar actions.
///
/// Opens on the next frame with zero fade/grow animation, compact 24 px rows,
/// 1 px hairline dividers, an aligned icon/check gutter, right-aligned
/// shortcut hints, theme-matched hover highlights (including classic navy
/// under Win95), keyboard navigation, and automatic edge-clamping so menus
/// never clip off-screen.
Future<T?> showAppContextMenu<T>({
  required BuildContext context,
  required Offset globalPosition,
  required List<AppMenuEntry<T>> items,
  double minWidth = 176.0,
  double maxWidth = 340.0,
}) async {
  final cleaned = _normalizeEntries(items);
  if (cleaned.isEmpty) return null;
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (overlay == null) return null;
  final localAnchor = overlay.globalToLocal(globalPosition);

  return showGeneralDialog<T>(
    context: context,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder:
        (dialogContext, _, _) => _DesktopMenuRoute<T>(
          anchor: localAnchor,
          items: cleaned,
          minWidth: minWidth,
          maxWidth: maxWidth,
        ),
  );
}

/// Drops leading, trailing, and consecutive dividers so menus never show
/// orphaned separator lines.
List<AppMenuEntry<T>> _normalizeEntries<T>(List<AppMenuEntry<T>> items) {
  final out = <AppMenuEntry<T>>[];
  for (final entry in items) {
    if (entry.divider) {
      if (out.isEmpty || out.last.divider) continue;
    }
    out.add(entry);
  }
  while (out.isNotEmpty && out.last.divider) {
    out.removeLast();
  }
  return out;
}

class _MenuColors {
  const _MenuColors({
    required this.background,
    required this.border,
    required this.divider,
    required this.text,
    required this.mutedText,
    required this.disabledText,
    required this.highlightBg,
    required this.highlightFg,
    required this.destructiveText,
    required this.destructiveHighlightBg,
    required this.destructiveHighlightFg,
    required this.shadowColor,
    required this.isBevel,
    required this.cornerRadius,
    required this.itemRadius,
    required this.uiFontFamily,
    required this.bodyFontSize,
    required this.smallFontSize,
    required this.palette,
  });

  factory _MenuColors.resolve(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<AppPalette>();
    final isDark = theme.brightness == Brightness.dark;
    if (palette != null) {
      final isBevel = palette.isBevel;
      final highlightBg =
          isBevel ? palette.accent : (isDark ? palette.accentSoft : palette.rowSelected);
      final highlightFg = isBevel ? palette.onAccent : (isDark ? Colors.white : palette.text);
      return _MenuColors(
        background: isBevel ? palette.surface : palette.surfaceRaised,
        border: isDark ? palette.borderStrong : palette.border,
        divider: palette.border,
        text: palette.text,
        mutedText: palette.mutedText,
        disabledText: palette.mutedText.withValues(alpha: 0.55),
        highlightBg: highlightBg,
        highlightFg: highlightFg,
        destructiveText: theme.colorScheme.error,
        destructiveHighlightBg:
            isBevel ? theme.colorScheme.error : theme.colorScheme.errorContainer,
        destructiveHighlightFg: isBevel ? palette.onAccent : theme.colorScheme.onErrorContainer,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.50 : 0.14),
        isBevel: isBevel,
        cornerRadius: isBevel ? 0.0 : (palette.cornerRadius + 1.0).clamp(3.0, 6.0),
        itemRadius: isBevel ? 0.0 : (palette.cornerRadius - 1.0).clamp(2.0, 4.0),
        uiFontFamily: palette.uiFontFamily,
        bodyFontSize: palette.bodyFontSize,
        smallFontSize: palette.smallFontSize,
        palette: palette,
      );
    }

    final scheme = theme.colorScheme;
    return _MenuColors(
      background: scheme.surfaceContainerHigh,
      border: scheme.outline,
      divider: theme.dividerColor,
      text: scheme.onSurface,
      mutedText: theme.hintColor,
      disabledText: theme.disabledColor,
      highlightBg: scheme.primaryContainer,
      highlightFg: scheme.onPrimaryContainer,
      destructiveText: scheme.error,
      destructiveHighlightBg: scheme.errorContainer,
      destructiveHighlightFg: scheme.onErrorContainer,
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
      isBevel: false,
      cornerRadius: 5.0,
      itemRadius: 3.0,
      uiFontFamily: theme.textTheme.bodyMedium?.fontFamily,
      bodyFontSize: theme.textTheme.bodyMedium?.fontSize ?? 13.0,
      smallFontSize: theme.textTheme.bodySmall?.fontSize ?? 11.0,
      palette: null,
    );
  }

  final Color background;
  final Color border;
  final Color divider;
  final Color text;
  final Color mutedText;
  final Color disabledText;
  final Color highlightBg;
  final Color highlightFg;
  final Color destructiveText;
  final Color destructiveHighlightBg;
  final Color destructiveHighlightFg;
  final Color shadowColor;
  final bool isBevel;
  final double cornerRadius;
  final double itemRadius;
  final String? uiFontFamily;
  final double bodyFontSize;
  final double smallFontSize;
  final AppPalette? palette;
}

class _DesktopMenuRoute<T> extends StatefulWidget {
  const _DesktopMenuRoute({
    required this.anchor,
    required this.items,
    required this.minWidth,
    required this.maxWidth,
  });

  final Offset anchor;
  final List<AppMenuEntry<T>> items;
  final double minWidth;
  final double maxWidth;

  @override
  State<_DesktopMenuRoute<T>> createState() => _DesktopMenuRouteState<T>();
}

class _DesktopMenuRouteState<T> extends State<_DesktopMenuRoute<T>> {
  final _focusNode = FocusNode(debugLabel: 'desktop-menu');
  int? _activeIndex;

  bool _isSelectable(AppMenuEntry<T> entry) =>
      !entry.divider && !entry.header && entry.enabled && entry.value != null;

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

  void _jumpToEdge({required bool last}) {
    final selectable = <int>[
      for (var i = 0; i < widget.items.length; i++)
        if (_isSelectable(widget.items[i])) i,
    ];
    if (selectable.isEmpty) return;
    setState(() => _activeIndex = last ? selectable.last : selectable.first);
  }

  void _activateCurrent() {
    final idx = _activeIndex;
    if (idx == null || idx < 0 || idx >= widget.items.length) return;
    final entry = widget.items[idx];
    if (!_isSelectable(entry)) return;
    Navigator.of(context).pop<T>(entry.value);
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
    if (key == LogicalKeyboardKey.home) {
      _jumpToEdge(last: false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _jumpToEdge(last: true);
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
    final colors = _MenuColors.resolve(context);
    final hasLeading = widget.items.any(
      (e) => !e.divider && !e.header && (e.icon != null || e.checked),
    );
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxMenuHeight = (screenHeight - 16.0).clamp(120.0, screenHeight);

    final listContent = SingleChildScrollView(
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < widget.items.length; i++)
              _buildRow(i, widget.items[i], colors, hasLeading: hasLeading),
          ],
        ),
      ),
    );

    final Widget surface;
    if (colors.isBevel && colors.palette != null) {
      surface = bevelBox(
        palette: colors.palette!,
        sunken: false,
        background: colors.background,
        padding: const EdgeInsets.all(2.0),
        child: listContent,
      );
    } else {
      surface = DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(colors.cornerRadius),
          border: Border.all(color: colors.border),
          boxShadow: [
            BoxShadow(
              color: colors.shadowColor,
              blurRadius: 14.0,
              offset: const Offset(0.0, 6.0),
            ),
            BoxShadow(
              color: colors.shadowColor.withValues(alpha: 0.4),
              blurRadius: 2.0,
              offset: const Offset(0.0, 1.0),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(4.0),
          child: listContent,
        ),
      );
    }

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
            delegate: _MenuPositionDelegate(anchor: widget.anchor, margin: 8.0),
            child: Material(
              type: MaterialType.transparency,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: widget.minWidth,
                  maxWidth: widget.maxWidth,
                  maxHeight: maxMenuHeight,
                ),
                child: surface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(
    int index,
    AppMenuEntry<T> entry,
    _MenuColors colors, {
    required bool hasLeading,
  }) {
    if (entry.divider) {
      return Padding(
        padding: EdgeInsets.symmetric(
          vertical: colors.isBevel ? 3.0 : 4.0,
          horizontal: colors.isBevel ? 2.0 : 6.0,
        ),
        child: Container(
          height: 1.0,
          color: colors.divider,
        ),
      );
    }

    if (entry.header) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8.0, 5.0, 8.0, 2.0),
        child: Text(
          entry.label ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: colors.uiFontFamily,
            fontSize: (colors.smallFontSize - 1.0).clamp(9.0, 11.0),
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
            color: colors.mutedText,
          ),
        ),
      );
    }

    final selectable = _isSelectable(entry);
    final active = selectable && _activeIndex == index;
    final Color fg;
    if (!selectable) {
      fg = colors.disabledText;
    } else if (active) {
      fg = entry.destructive ? colors.destructiveHighlightFg : colors.highlightFg;
    } else if (entry.destructive) {
      fg = colors.destructiveText;
    } else {
      fg = colors.text;
    }

    final Color? bg;
    if (active) {
      bg = entry.destructive ? colors.destructiveHighlightBg : colors.highlightBg;
    } else {
      bg = null;
    }

    final shortcutColor =
        active ? fg.withValues(alpha: 0.85) : (selectable ? colors.mutedText : colors.disabledText);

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
        selected: entry.checked,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: selectable ? () => Navigator.of(context).pop<T>(entry.value) : null,
          child: Container(
            height: 24.0,
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(colors.itemRadius),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasLeading) ...[
                  SizedBox(
                    width: 16.0,
                    child: Center(
                      child:
                          entry.checked
                              ? Icon(Icons.check, size: 13.0, color: fg)
                              : entry.icon != null
                              ? Icon(entry.icon, size: 14.0, color: fg)
                              : null,
                    ),
                  ),
                  const SizedBox(width: 7.0),
                ],
                Expanded(
                  child: Text(
                    entry.label ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: colors.uiFontFamily,
                      fontSize: colors.bodyFontSize,
                      color: fg,
                      height: 1.2,
                    ),
                  ),
                ),
                if (entry.shortcut != null) ...[
                  const SizedBox(width: 18.0),
                  Text(
                    entry.shortcut!,
                    style: TextStyle(
                      fontFamily: colors.uiFontFamily,
                      fontSize: colors.smallFontSize,
                      color: shortcutColor,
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

    final tooltip = entry.tooltip;
    if (tooltip != null && tooltip.isNotEmpty) {
      row = Tooltip(message: tooltip, child: row);
    }
    return row;
  }
}

class _MenuPositionDelegate extends SingleChildLayoutDelegate {
  _MenuPositionDelegate({required this.anchor, required this.margin});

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
  bool shouldRelayout(_MenuPositionDelegate oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.margin != margin;
}
