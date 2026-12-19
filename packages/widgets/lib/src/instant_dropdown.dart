import 'package:flutter/material.dart';

import 'chrome.dart';
import 'context_menu.dart';
import 'palette.dart';

/// One choice in an [InstantDropdown].
class InstantDropdownItem {
  const InstantDropdownItem({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });
  final String label;

  /// A disabled item is listed but can't be picked.
  final bool enabled;

  /// Whether this is the current value. The button shows the first
  /// selected item's label, or the hint when none is selected.
  final bool selected;
  final VoidCallback onSelected;
}

/// A compact desktop dropdown that opens its menu on the very next frame.
///
/// Use it instead of `DropdownButton`, whose menu route always takes
/// 300 ms to open. The menu uses [showAppContextMenu] placed cleanly
/// below the button, with the current value checked.
///
/// Give it a [decoration] to stand in for `DropdownButtonFormField`: the
/// button is then drawn as an input field with that label and border.
class InstantDropdown extends StatefulWidget {
  const InstantDropdown({
    super.key,
    required this.items,
    this.enabled = true,
    this.hint = '',
    this.style,
    this.isExpanded = false,
    this.focusNode,
    this.decoration,
  });
  final List<InstantDropdownItem> items;
  final bool enabled;
  final String hint;
  final TextStyle? style;

  /// Fill the available width, like `DropdownButton.isExpanded`.
  final bool isExpanded;
  final FocusNode? focusNode;

  /// Draw the button as a form field. Null draws a compact desktop
  /// toolbar dropdown chip.
  final InputDecoration? decoration;

  @override
  State<InstantDropdown> createState() => _InstantDropdownState();
}

class _InstantDropdownState extends State<InstantDropdown> {
  var _hovered = false;
  var _open = false;

  Future<void> _showMenu() async {
    final button = context.findRenderObject() as RenderBox?;
    if (button == null) return;
    final bottomLeft = button.localToGlobal(Offset(0.0, button.size.height + 2.0));
    setState(() => _open = true);
    final picked = await showAppContextMenu<InstantDropdownItem>(
      context: context,
      globalPosition: bottomLeft,
      minWidth: button.size.width.clamp(120.0, 320.0),
      items: [
        for (final item in widget.items)
          AppMenuEntry<InstantDropdownItem>(
            value: item,
            label: item.label,
            checked: item.selected,
            enabled: item.enabled,
          ),
      ],
    );
    if (mounted) setState(() => _open = false);
    picked?.onSelected();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<AppPalette>();
    final textStyle = widget.style ?? theme.textTheme.bodyMedium;
    String? selectedLabel;
    for (final item in widget.items) {
      if (item.selected) {
        selectedLabel = item.label;
        break;
      }
    }
    final label = Text(
      selectedLabel ?? widget.hint,
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
      style:
          selectedLabel == null || !widget.enabled
              ? textStyle?.copyWith(color: theme.disabledColor)
              : textStyle,
    );
    final chevronColor =
        widget.enabled ? (palette?.mutedText ?? theme.hintColor) : theme.disabledColor;
    final content = Row(
      mainAxisSize: widget.isExpanded ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (widget.isExpanded) Expanded(child: label) else Flexible(child: label),
        const SizedBox(width: 4.0),
        Icon(Icons.keyboard_arrow_down, size: 14.0, color: chevronColor),
      ],
    );
    final decoration = widget.decoration;
    // Read as one button named for the field, with the current choice as its
    // value, so a screen reader or an agent reads `button "Kind"
    // value="Postgres"` instead of loose text.
    final fieldName = decoration?.labelText ?? '';

    Widget trigger;
    if (decoration != null) {
      trigger = InkWell(
        focusNode: widget.focusNode,
        canRequestFocus: widget.enabled,
        onTap: widget.enabled ? _showMenu : null,
        child: InputDecorator(
          decoration: decoration.copyWith(enabled: widget.enabled),
          isEmpty: selectedLabel == null && widget.hint.isEmpty,
          child: content,
        ),
      );
    } else if (palette != null && palette.isBevel) {
      trigger = InkWell(
        focusNode: widget.focusNode,
        canRequestFocus: widget.enabled,
        onTap: widget.enabled ? _showMenu : null,
        child: bevelBox(
          palette: palette,
          sunken: _open,
          background: palette.surface,
          padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
          child: content,
        ),
      );
    } else {
      final borderColor =
          _open
              ? (palette?.accent ?? theme.colorScheme.primary)
              : _hovered && widget.enabled
              ? (palette?.borderStrong ?? theme.colorScheme.outline)
              : (palette?.border ?? theme.dividerColor);
      final bgColor =
          _open
              ? (palette?.accentSoft.withValues(alpha: 0.45) ??
                  theme.colorScheme.primaryContainer.withValues(alpha: 0.4))
              : _hovered && widget.enabled
              ? (palette?.rowHover ?? theme.hoverColor)
              : (palette?.field.withValues(alpha: 0.45) ?? Colors.transparent);
      final radius = BorderRadius.circular(palette?.cornerRadius ?? 4.0);
      trigger = MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Focus(
          focusNode: widget.focusNode,
          canRequestFocus: widget.enabled,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? _showMenu : null,
            child: Container(
              height: 24.0,
              padding: const EdgeInsets.symmetric(horizontal: 7.0),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: radius,
                border: Border.all(color: borderColor),
              ),
              alignment: Alignment.centerLeft,
              child: content,
            ),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      button: true,
      enabled: widget.enabled,
      label: fieldName.isEmpty ? (selectedLabel ?? widget.hint) : fieldName,
      value: fieldName.isEmpty ? null : (selectedLabel ?? widget.hint),
      excludeSemantics: true,
      onTap: widget.enabled ? _showMenu : null,
      child: trigger,
    );
  }
}
