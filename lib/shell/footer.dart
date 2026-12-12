import 'package:flutter/material.dart';
import 'package:widgets/widgets.dart';

import '../connection/close_prompt.dart';
import '../connection/registry.dart';
import '../tabs/tab_kind.dart';
import 'app_state.dart';
import 'shell_listenable.dart';

class Footer extends StatelessWidget {
  const Footer({super.key});

  /// Inserted as `const` under the shell, so a parent rebuild skips it —
  /// it subscribes itself.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: shellListenable,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final state = AppState.instance;
    final tab = state.active;
    final running = state.runningTabs().toList();
    final registry = ConnectionRegistry.instance;

    var left = '—';
    if (tab != null) {
      final summary = TabKindRegistry.instance.lookupForTab(tab)?.footerSummary?.call(tab);
      if (summary != null) left = summary;
    }

    return AppBevel(
      padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 2.0),
      child: SizedBox(
        height: 22.0,
        child: SelectionArea(
          child: Row(
            children: [
              Expanded(
                child: AppBevel(
                  raised: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6.0,
                    vertical: 2.0,
                  ),
                  child: Text(
                    left,
                    style: palette.smallText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 6.0),
              if (registry.profile?.readOnly ?? false)
                AppBevel(
                  raised: false,
                  color: palette.surface,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6.0,
                    vertical: 2.0,
                  ),
                  child: Text(
                    'READ-ONLY',
                    style: palette.boldText.copyWith(fontSize: 10.0),
                  ),
                ),
              if (running.isNotEmpty) ...[
                const SizedBox(width: 6.0),
                Tooltip(
                  message: 'Cancel running operations',
                  child: AppButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8.0,
                      vertical: 2.0,
                    ),
                    onPressed: () async {
                      final toClose = state.cancelAll(
                        canStopStatements: (connectionId) =>
                            registry
                                .connectionFor(connectionId)
                                ?.capabilities
                                .cancelsRunningStatement ??
                            false,
                      );
                      // A connection that can't stop a statement is closed
                      // instead, which mustn't lose unsaved edits.
                      if (!await mayCloseConnections(context, toClose)) return;
                      for (final connectionId in toClose) {
                        if (!context.mounted) return;
                        await registry.reconnect(connectionId, context: context);
                      }
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.stop_circle_outlined,
                          size: 13.0,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 4.0),
                        Text(
                          'Cancel (${running.length})',
                          style: palette.smallText.copyWith(
                            color: theme.colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
