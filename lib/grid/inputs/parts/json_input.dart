part of '../column_input.dart';

class _JsonInput extends StatefulWidget {
  const _JsonInput({
    required this.value,
    required this.enabled,
    required this.onChanged,
    this.focusNode,
  });
  final String? value;
  final bool enabled;
  final ValueChanged<Object?> onChanged;
  final FocusNode? focusNode;

  @override
  State<_JsonInput> createState() => _JsonInputState();
}

class _JsonInputState extends State<_JsonInput> {
  late String _text;
  String? _error;

  @override
  void initState() {
    super.initState();
    final raw = widget.value ?? '';
    _text = _pretty(raw);
    _validate(_text);
  }

  @override
  void didUpdateWidget(covariant _JsonInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      final raw = widget.value ?? '';
      if (raw != _text) {
        _text = _pretty(raw);
        _validate(_text);
      }
    }
  }

  static String _pretty(String input) {
    if (input.isEmpty) return input;
    try {
      return const JsonEncoder.withIndent(' ').convert(jsonDecode(input));
    } catch (_) {
      return input;
    }
  }

  void _validate(String text) {
    if (text.isEmpty) {
      _error = null;
      return;
    }
    try {
      jsonDecode(text);
      _error = null;
    } catch (e) {
      _error = 'Invalid JSON';
    }
  }

  void _format() {
    if (_text.isEmpty) return;
    try {
      const encoder = JsonEncoder.withIndent(' ');
      final pretty = encoder.convert(jsonDecode(_text));
      setState(() {
        _text = pretty;
        _error = null;
      });
      widget.onChanged(pretty);
    } catch (_) {
      setState(() => _error = 'Invalid JSON');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RawTextInput(
          value: _text,
          enabled: widget.enabled,
          multiLine: true,
          monospace: true,
          hint: '{"key": "value"}',
          focusNode: widget.focusNode,
          onChanged: (value) {
            final text = value as String? ?? '';
            _text = text;
            setState(() => _validate(text));
            widget.onChanged(text);
          },
          suffix: widget.enabled
              ? MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Semantics(
                    container: true,
                    button: true,
                    label: 'Format JSON',
                    child: GestureDetector(
                      onTap: _format,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6.0),
                        child: Tooltip(
                          message: 'Format JSON',
                          child: Icon(Icons.auto_fix_high, size: 14.0),
                        ),
                      ),
                    ),
                  ),
                )
              : null,
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 2.0, left: 2.0),
            child: Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: palette.smallFontSize,
                fontFamily: palette.uiFontFamily,
              ),
            ),
          ),
      ],
    );
  }
}
