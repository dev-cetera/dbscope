import 'dart:async';

import 'package:flutter/material.dart';

import 'context_menu.dart';
import 'palette.dart';

class AppMenuItem {
  const AppMenuItem({
    required this.label,
    this.onPressed,
    this.checked = false,
    this.divider = false,
    this.shortcut,
  });
  const AppMenuItem.divider()
    : label = '',
      onPressed = null,
      checked = false,
      divider = true,
      shortcut = null;

  final String label;
  final VoidCallback? onPressed;
  final bool checked;
  final bool divider;
  final String? shortcut;
}

class AppMenu {
  const AppMenu({required this.label, required this.items});
  final String label;
  final List<AppMenuItem> items;
}

/// Top-of-window desktop menu strip. Opens crisp [showAppContextMenu] popups
/// anchored flush below each menu button.
class AppMenuBar extends StatefulWidget {
  const AppMenuBar({super.key, required this.menus});
  final List<AppMenu> menus;

  @override
  State<AppMenuBar> createState() => _AppMenuBarState();
}

class _AppMenuBarState extends State<AppMenuBar> {
  int? _open;
  int? _hovered;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: palette.isBevel ? palette.surface : palette.surfaceRecessed,
        border: palette.isBevel ? null : Border(bottom: BorderSide(color: palette.border)),
      ),
      height: 24.0,
      padding: const EdgeInsets.symmetric(horizontal: 4.0),
      child: Row(
        children: [
          for (var i = 0; i < widget.menus.length; i++) _menuButton(i, widget.menus[i]),
        ],
      ),
    );
  }

  Widget _menuButton(int index, AppMenu menu) {
    final palette = AppPalette.of(context);
    final active = _open == index;
    final hovered = _hovered == index;
    final bg =
        active
            ? (palette.isBevel ? palette.accent : palette.accentSoft)
            : hovered
            ? palette.rowHover
            : null;
    final fg = active && palette.isBevel ? palette.onAccent : palette.text;
    return Builder(
      builder:
          (buttonContext) => MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = index),
            onExit: (_) {
              if (_hovered == index) setState(() => _hovered = null);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) {
                final box = buttonContext.findRenderObject() as RenderBox?;
                if (box == null) return;
                final origin = box.localToGlobal(Offset(0.0, box.size.height));
                unawaited(_show(index, origin, menu));
              },
              child: Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(palette.isBevel ? 0.0 : 3.0),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 3.0),
                child: Text(
                  menu.label,
                  style: TextStyle(
                    fontSize: palette.bodyFontSize,
                    fontFamily: palette.uiFontFamily,
                    color: fg,
                  ),
                ),
              ),
            ),
          ),
    );
  }

  Future<void> _show(int index, Offset origin, AppMenu menu) async {
    setState(() => _open = index);
    final selected = await showAppContextMenu<int>(
      context: context,
      globalPosition: origin,
      items: [
        for (var i = 0; i < menu.items.length; i++)
          if (menu.items[i].divider)
            const AppMenuEntry<int>.divider()
          else
            AppMenuEntry<int>(
              value: i,
              label: menu.items[i].label,
              checked: menu.items[i].checked,
              enabled: menu.items[i].onPressed != null,
              shortcut: menu.items[i].shortcut,
            ),
      ],
    );
    if (!mounted) return;
    setState(() => _open = null);
    if (selected != null) menu.items[selected].onPressed?.call();
  }
}
