part of '../column_input.dart';

class _RawTextInput extends StatefulWidget {
  const _RawTextInput({
    required this.value,
    required this.enabled,
    required this.onChanged,
    this.compact = false,
    this.multiLine = false,
    this.monospace = false,
    this.hint,
    this.formatters,
    this.keyboardType,
    this.prefix,
    this.suffix,
    this.focusNode,
  });
  final String? value;
  final bool enabled;
  final bool compact;
  final bool multiLine;
  final bool monospace;
  final String? hint;
  final ValueChanged<Object?> onChanged;
  final List<TextInputFormatter>? formatters;
  final TextInputType? keyboardType;
  final Widget? prefix;
  final Widget? suffix;
  final FocusNode? focusNode;

  @override
  State<_RawTextInput> createState() => _RawTextInputState();
}

class _RawTextInputState extends State<_RawTextInput> {
  late final TextEditingController _textController;
  late String _lastReportedText;

  @override
  void initState() {
    super.initState();
    final initial = widget.value ?? '';
    _lastReportedText = initial;
    _textController = TextEditingController(text: initial);
    _textController.addListener(_handleChange);
  }

  void _handleChange() {
    // TextEditingController notifies on selection/caret moves too; only
    // report actual text changes so clicking into a field does not mark
    // it dirty or touched.
    final next = _textController.text;
    if (next == _lastReportedText) return;
    _lastReportedText = next;
    widget.onChanged(next);
  }

  @override
  void didUpdateWidget(covariant _RawTextInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = widget.value ?? '';
    if (incoming != _textController.text) {
      _lastReportedText = incoming;
      _textController.removeListener(_handleChange);
      _textController.value = TextEditingValue(
        text: incoming,
        selection: TextSelection.collapsed(offset: incoming.length),
      );
      _textController.addListener(_handleChange);
    }
  }

  @override
  void dispose() {
    _textController.removeListener(_handleChange);
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final style = TextStyle(
      color: widget.enabled ? palette.text : palette.mutedText,
      fontSize: widget.compact ? palette.smallFontSize : palette.bodyFontSize,
      fontFamily: widget.monospace ? palette.monoFontFamily : palette.uiFontFamily,
    );
    final field = TextField(
      controller: _textController,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      maxLines: widget.compact ? (widget.multiLine ? 3 : 1) : (widget.multiLine ? 5 : 1),
      minLines: widget.compact ? 1 : (widget.multiLine ? 3 : 1),
      inputFormatters: widget.formatters,
      keyboardType: widget.keyboardType,
      style: style,
      cursorColor: palette.text,
      cursorWidth: 1,
      decoration: InputDecoration(
        isCollapsed: true,
        contentPadding: EdgeInsets.symmetric(
          vertical: widget.compact ? 3.0 : 6.0,
          horizontal: 4.0,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        hintText: widget.hint,
        hintStyle: TextStyle(
          color: palette.mutedText,
          fontSize: widget.compact ? palette.smallFontSize : palette.bodyFontSize,
          fontStyle: widget.hint == 'NULL' ? FontStyle.italic : null,
          fontFamily: palette.uiFontFamily,
        ),
        fillColor: Colors.transparent,
        filled: false,
      ),
    );
    return _Field(
      enabled: widget.enabled,
      padding: widget.compact
          ? const EdgeInsets.symmetric(horizontal: 2.0)
          : const EdgeInsets.symmetric(horizontal: 4.0, vertical: 1.0),
      child: Row(
        children: [
          if (widget.prefix != null)
            Padding(
              padding: const EdgeInsets.only(right: 4.0),
              child: widget.prefix,
            ),
          Expanded(child: field),
          if (widget.suffix != null) widget.suffix!,
        ],
      ),
    );
  }
}
