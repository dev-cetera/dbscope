import 'package:flutter/material.dart';
import 'package:widgets/widgets.dart';

import '../ai/field_explainer.dart';

/// Holds the lifecycle of a single "AI Info" request for a property
/// field. The property inspector creates one of these per field row and
/// listens for changes — the row UI stays declarative, the IO + state
/// transitions live here.
class AiInfoController extends ChangeNotifier {
  String? _info;
  var _loading = false;
  var _disposed = false;
  var _requestId = 0;

  String? get info => _info;
  bool get isLoading => _loading;
  bool get isVisible => _loading || _info != null;

  /// Kick off an explanation request. Replaces any previous state.
  Future<void> request({
    required String connectionId,
    required String schema,
    required String table,
    required String column,
    required String typeName,
    required Object? currentValue,
  }) async {
    final id = ++_requestId;
    _loading = true;
    _info = null;
    if (!_disposed) notifyListeners();
    try {
      final explanation = await FieldExplainer.explain(
        connectionId: connectionId,
        schema: schema,
        table: table,
        column: column,
        typeName: typeName,
        currentValue: currentValue,
      );
      if (_disposed || id != _requestId) return;
      _loading = false;
      _info = explanation;
    } catch (e) {
      if (_disposed || id != _requestId) return;
      _loading = false;
      _info = '$e';
    }
    notifyListeners();
  }

  void dismiss() {
    _requestId++;
    if (_info == null && !_loading) return;
    _info = null;
    _loading = false;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _requestId++;
    super.dispose();
  }
}

/// Inline panel under a property field showing either a "Thinking…"
/// spinner or the AI's explanation. Tightly bound to [AiInfoController]
/// but decoupled from any concrete data fetcher.
class AiInfoBlock extends StatelessWidget {
  const AiInfoBlock({super.key, required this.controller});
  final AiInfoController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (_, _) {
        if (!controller.isVisible) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(top: 4.0, bottom: 2.0),
          padding: const EdgeInsets.fromLTRB(8.0, 6.0, 8.0, 6.0),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.1),
            border: Border.all(
              color: theme.colorScheme.primary.withValues(alpha: 0.4),
              width: 0.5,
            ),
            borderRadius: BorderRadius.circular(palette.cornerRadius),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.auto_awesome,
                size: 13.0,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6.0),
              Expanded(
                child: controller.isLoading
                    ? _ThinkingRow(hint: theme.hintColor)
                    : SelectableText(
                        controller.info ?? '',
                        style: theme.textTheme.bodySmall,
                      ),
              ),
              if (!controller.isLoading)
                Semantics(
                  container: true,
                  button: true,
                  label: 'Dismiss',
                  child: InkWell(
                    onTap: controller.dismiss,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4.0, top: 1.0),
                      child: Icon(
                        Icons.close,
                        size: 12.0,
                        color: theme.hintColor,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ThinkingRow extends StatelessWidget {
  const _ThinkingRow({required this.hint});
  final Color hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        const SizedBox(
          width: 12.0,
          height: 12.0,
          child: CircularProgressIndicator(strokeWidth: 2.0),
        ),
        const SizedBox(width: 8.0),
        Text(
          'Thinking…',
          style: theme.textTheme.bodySmall?.copyWith(color: hint),
        ),
      ],
    );
  }
}
