part of '../column_input.dart';

class _NumberInput extends StatelessWidget {
  const _NumberInput({
    required this.value,
    required this.enabled,
    required this.compact,
    required this.allowDecimal,
    required this.onChanged,
    this.hintOverride,
    this.focusNode,
  });
  final String? value;
  final bool enabled;
  final bool compact;
  final bool allowDecimal;
  final String? hintOverride;
  final ValueChanged<Object?> onChanged;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final pattern = allowDecimal ? RegExp(r'^-?\d*\.?\d*$') : RegExp(r'^-?\d*$');
    return _RawTextInput(
      value: value,
      enabled: enabled,
      compact: compact,
      monospace: true,
      hint: hintOverride ?? (allowDecimal ? '0.0' : '0'),
      keyboardType: TextInputType.numberWithOptions(
        signed: true,
        decimal: allowDecimal,
      ),
      formatters: [
        FilteringTextInputFormatter.allow(
          allowDecimal ? RegExp(r'[0-9\.\-]') : RegExp(r'[0-9\-]'),
        ),
        TextInputFormatter.withFunction((oldValue, newValue) {
          if (newValue.text.isEmpty || pattern.hasMatch(newValue.text)) {
            return newValue;
          }
          return oldValue;
        }),
      ],
      onChanged: onChanged,
      focusNode: focusNode,
    );
  }
}
