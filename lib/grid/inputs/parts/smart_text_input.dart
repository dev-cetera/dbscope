part of '../column_input.dart';

enum _SmartKind { auto, plain, email, phone, url }

class _SmartTextInput extends StatefulWidget {
  const _SmartTextInput({
    required this.value,
    required this.enabled,
    required this.compact,
    required this.multiLine,
    required this.onChanged,
    this.hint,
    this.focusNode,
  });
  final String? value;
  final bool enabled;
  final bool compact;
  final bool multiLine;
  final String? hint;
  final ValueChanged<Object?> onChanged;
  final FocusNode? focusNode;

  @override
  State<_SmartTextInput> createState() => _SmartTextInputState();
}

class _SmartTextInputState extends State<_SmartTextInput> {
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final _phone = RegExp(r'^\+?[\d\s\-()]{7,}$');
  static final _url = RegExp(r'^https?://\S+$');

  _SmartKind _override = _SmartKind.auto;

  _SmartKind _detect(String text) {
    if (text.isEmpty) return _SmartKind.plain;
    if (_email.hasMatch(text)) return _SmartKind.email;
    if (_url.hasMatch(text)) return _SmartKind.url;
    if (_phone.hasMatch(text)) return _SmartKind.phone;
    return _SmartKind.plain;
  }

  _SmartKind get _effective {
    if (_override != _SmartKind.auto) return _override;
    return _detect(widget.value ?? '');
  }

  Widget? _iconFor(_SmartKind kind) {
    switch (kind) {
      case _SmartKind.email:
        return const Icon(Icons.alternate_email, size: 14.0);
      case _SmartKind.phone:
        return const Icon(Icons.call, size: 14.0);
      case _SmartKind.url:
        return const Icon(Icons.link, size: 14.0);
      case _SmartKind.plain:
      case _SmartKind.auto:
        return null;
    }
  }

  String _labelFor(_SmartKind kind) {
    switch (kind) {
      case _SmartKind.auto:
        return 'Auto';
      case _SmartKind.plain:
        return 'Plain';
      case _SmartKind.email:
        return 'Email';
      case _SmartKind.phone:
        return 'Phone';
      case _SmartKind.url:
        return 'URL';
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = _effective;
    final icon = _iconFor(kind);
    final keyboard = switch (kind) {
      _SmartKind.email => TextInputType.emailAddress,
      _SmartKind.phone => TextInputType.phone,
      _SmartKind.url => TextInputType.url,
      _ => widget.multiLine ? TextInputType.multiline : TextInputType.text,
    };
    return _RawTextInput(
      value: widget.value,
      enabled: widget.enabled,
      compact: widget.compact,
      hint: widget.hint,
      multiLine: widget.multiLine,
      keyboardType: keyboard,
      prefix: icon == null
          ? null
          : Tooltip(
              message: 'Detected: ${_labelFor(kind)}',
              child: icon,
            ),
      // Omit the kind-override icon inside tight inline grid cells so the
      // cell keeps full width for the text itself.
      suffix: widget.enabled && !widget.compact
          ? _SmartKindMenu(
              current: _override,
              detected: _detect(widget.value ?? ''),
              labelFor: _labelFor,
              onSelected: (selectedKind) => setState(() => _override = selectedKind),
            )
          : null,
      onChanged: widget.onChanged,
      focusNode: widget.focusNode,
    );
  }
}

class _SmartKindMenu extends StatelessWidget {
  const _SmartKindMenu({
    required this.current,
    required this.detected,
    required this.labelFor,
    required this.onSelected,
  });
  final _SmartKind current;
  final _SmartKind detected;
  final String Function(_SmartKind) labelFor;
  final ValueChanged<_SmartKind> onSelected;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final origin = box.localToGlobal(Offset(0.0, box.size.height + 2.0));
    final picked = await showAppContextMenu<_SmartKind>(
      context: context,
      globalPosition: origin,
      minWidth: 160.0,
      items: [
        for (final kind in _SmartKind.values)
          AppMenuEntry<_SmartKind>(
            value: kind,
            checked: kind == current,
            label: kind == _SmartKind.auto
                ? '${labelFor(kind)} (${labelFor(detected)})'
                : labelFor(kind),
          ),
      ],
    );
    if (picked != null) onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Builder(
      builder: (buttonContext) => IconButton(
        tooltip: 'Field kind',
        icon: Icon(Icons.tune, size: 14.0, color: palette.text, semanticLabel: 'Field kind'),
        onPressed: () => _open(buttonContext),
      ),
    );
  }
}
