import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:highlight/languages/sql.dart';
import 'package:widgets/widgets.dart';

class SqlEditor extends StatefulWidget {
  const SqlEditor({
    super.key,
    required this.initialText,
    required this.onChanged,
    this.onRun,
    this.readOnly = false,
  });
  final String initialText;
  final ValueChanged<String> onChanged;
  final VoidCallback? onRun;
  final bool readOnly;

  @override
  State<SqlEditor> createState() => _SqlEditorState();
}

/// SQL-only [CodeController] that skips [CodeController.analyzeCode].
///
/// `CodeController`'s constructor calls `unawaited(analyzeCode())` with
/// `DefaultLocalAnalyzer`, which completes on a microtask and calls
/// `notifyListeners()` before `CodeField` has laid out its RenderBox or
/// attached its ScrollController. `CodeField._onTextChanged` then calls
/// `box.localToGlobal` and `_codeScroll.offset`, throwing both
/// `RenderBox was not laid out` and `ScrollController not attached to any
/// scroll views`. SQL tabs do not use named-section block analysis, so
/// skipping `analyzeCode` avoids both launch assertions completely.
class _SafeSqlCodeController extends CodeController {
  _SafeSqlCodeController({super.text, super.language});

  @override
  Future<void> analyzeCode() async {}
}

class _SqlEditorState extends State<SqlEditor> {
  late final CodeController _controller;

  void _onControllerChanged() {
    if (!mounted) return;
    widget.onChanged(_controller.text);
  }

  @override
  void initState() {
    super.initState();
    _controller = _SafeSqlCodeController(
      text: widget.initialText,
      language: sql,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.addListener(_onControllerChanged);
    });
  }

  @override
  void didUpdateWidget(covariant SqlEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialText != widget.initialText && widget.initialText != _controller.text) {
      _controller.text = widget.initialText;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter, meta: true): _RunIntent(),
        SingleActivator(LogicalKeyboardKey.enter, control: true): _RunIntent(),
      },
      child: Actions(
        actions: {
          _RunIntent: CallbackAction<_RunIntent>(
            onInvoke: (_) {
              widget.onRun?.call();
              return null;
            },
          ),
        },
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            border: Border.all(color: theme.dividerColor),
          ),
          child: FieldName(
            'SQL',
            child: CodeField(
              controller: _controller,
              readOnly: widget.readOnly,
              textStyle: const TextStyle(fontFamily: 'Menlo', fontSize: 13),
              background: theme.colorScheme.surfaceContainerLow,
              gutterStyle: GutterStyle(
                textStyle: TextStyle(
                  fontFamily: 'Menlo',
                  fontSize: 12.0,
                  color: theme.hintColor,
                ),
                background: theme.colorScheme.surfaceContainer,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RunIntent extends Intent {
  const _RunIntent();
}
