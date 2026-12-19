part of '../column_input.dart';

/// One-click segmented `true` / `false` toggle. Faster than a two-click
/// dropdown in grids, the inspector, and insert dialogs, and still clearly
/// shows an unset (null) state when neither option is active.
class _BoolInput extends StatelessWidget {
  const _BoolInput({
    required this.value,
    required this.enabled,
    required this.compact,
    required this.onChanged,
    this.focusNode,
  });
  final bool? value;
  final bool enabled;
  final bool compact;
  final ValueChanged<Object?> onChanged;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Focus(
      focusNode: focusNode,
      canRequestFocus: enabled,
      onKeyEvent: (node, event) {
        if (!enabled || event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.space ||
            event.logicalKey == LogicalKeyboardKey.keyT) {
          onChanged(event.logicalKey == LogicalKeyboardKey.keyT || !(value ?? false));
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyF) {
          onChanged(false);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Row(
        children: [
          Expanded(
            child: _BoolOption(
              label: 'true',
              selected: value == true,
              enabled: enabled,
              compact: compact,
              activeColor: palette.typeBool,
              onTap: () => onChanged(true),
            ),
          ),
          const SizedBox(width: 3.0),
          Expanded(
            child: _BoolOption(
              label: 'false',
              selected: value == false,
              enabled: enabled,
              compact: compact,
              activeColor: palette.accent,
              onTap: () => onChanged(false),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoolOption extends StatelessWidget {
  const _BoolOption({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.compact,
    required this.activeColor,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final bool enabled;
  final bool compact;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final background = selected
        ? activeColor.withValues(alpha: enabled ? 0.22 : 0.12)
        : (enabled ? palette.field : palette.fieldDisabled);
    final border = selected ? activeColor : palette.border;
    final foreground = selected ? (enabled ? palette.text : palette.mutedText) : palette.mutedText;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Semantics(
        container: true,
        button: true,
        enabled: enabled,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Container(
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(
              horizontal: 6.0,
              vertical: compact ? 2.0 : 5.0,
            ),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(palette.isBevel ? 0.0 : palette.cornerRadius),
              border: Border.all(color: border, width: selected ? 1.5 : 1.0),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: foreground,
                fontSize: compact ? palette.smallFontSize : palette.bodyFontSize,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                fontFamily: palette.monoFontFamily,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
