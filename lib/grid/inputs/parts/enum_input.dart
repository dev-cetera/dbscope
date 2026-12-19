part of '../column_input.dart';

/// Enum picker: short enums use [InstantDropdown]; long enums (more than
/// 8 members, common in larger schemas) open a searchable popup
/// menu so the user can type a few letters and press Enter.
class _EnumInput extends StatelessWidget {
  const _EnumInput({
    required this.values,
    required this.value,
    required this.enabled,
    required this.compact,
    required this.onChanged,
    this.focusNode,
  });
  final List<String> values;
  final String? value;
  final bool enabled;
  final bool compact;
  final ValueChanged<Object?> onChanged;
  final FocusNode? focusNode;

  static const _kSearchableThreshold = 8;

  Future<void> _openSearchable(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final topLeft = box.localToGlobal(Offset.zero);
    final palette = AppPalette.of(context);
    final picked = await showSearchableMenu<String>(
      context: context,
      position: Offset(topLeft.dx, topLeft.dy + box.size.height),
      width: box.size.width.clamp(220.0, 380.0),
      hint: 'Filter enum values...',
      items: [
        for (final option in values)
          SearchableMenuItem<String>(
            value: option,
            searchKey: option,
            child: Row(
              children: [
                SizedBox(
                  width: 16.0,
                  child: option == value
                      ? Icon(Icons.check, size: 13.0, color: palette.accent)
                      : null,
                ),
                const SizedBox(width: 4.0),
                Expanded(
                  child: Text(
                    option,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: palette.monoFontFamily,
                      fontSize: palette.bodyFontSize,
                      fontWeight: option == value ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final textStyle = TextStyle(
      color: enabled ? palette.text : palette.mutedText,
      fontSize: compact ? palette.smallFontSize : palette.bodyFontSize,
      fontFamily: palette.monoFontFamily,
    );
    final padding = compact
        ? const EdgeInsets.symmetric(horizontal: 4.0, vertical: 1.0)
        : const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0);
    if (values.length > _kSearchableThreshold) {
      final hasValue = value != null && value!.isNotEmpty;
      return _Field(
        enabled: enabled,
        padding: padding,
        child: Builder(
          builder: (buttonContext) => InkWell(
            focusNode: focusNode,
            canRequestFocus: enabled,
            onTap: enabled ? () => _openSearchable(buttonContext) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      hasValue ? value! : 'Pick...',
                      overflow: TextOverflow.ellipsis,
                      style: hasValue ? textStyle : textStyle.copyWith(color: palette.mutedText),
                    ),
                  ),
                  Icon(
                    Icons.arrow_drop_down,
                    size: 16.0,
                    color: enabled ? textStyle.color : palette.mutedText,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return _Field(
      enabled: enabled,
      padding: padding,
      child: InstantDropdown(
        enabled: enabled,
        focusNode: focusNode,
        isExpanded: true,
        style: textStyle,
        hint: 'Pick...',
        items: [
          for (final option in values)
            InstantDropdownItem(
              label: option,
              selected: option == value,
              onSelected: () => onChanged(option),
            ),
        ],
      ),
    );
  }
}
