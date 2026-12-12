import 'package:flutter/material.dart';

import '../hosted_plugin_loader.dart';

/// Keeps the banner above the window's footer bar.
const _kFooterClearance = 40.0;

/// Shown over every window while an installed plugin has a problem (its
/// manifest failed to re-fetch at launch, say), so a broken plugin is never
/// silent. Each problem can be dismissed until the next launch.
class HostedPluginProblemsBanner extends StatelessWidget {
  const HostedPluginProblemsBanner({super.key, required this.loader});
  final HostedPluginLoader loader;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: loader,
    builder: (context, _) {
      final problems = loader.problems;
      if (problems.isEmpty) return const SizedBox.shrink();
      final theme = Theme.of(context);
      // The root stack sits above the Navigator: no Overlay (so no
      // tooltips) and no Material until this one.
      return Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12.0, 12.0, 12.0, _kFooterClearance),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520.0),
            child: Material(
              elevation: 4.0,
              color: theme.colorScheme.errorContainer,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4.0),
                side: BorderSide(color: theme.colorScheme.error),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12.0, 8.0, 4.0, 8.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final problem in problems)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.extension_off_outlined,
                            size: 18.0,
                            color: theme.colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: 8.0),
                          Expanded(
                            child: Text(
                              'Plugin "${problem.pluginName}": ${problem.message}',
                              style: TextStyle(color: theme.colorScheme.onErrorContainer),
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: theme.colorScheme.onErrorContainer,
                            ),
                            onPressed: () => loader.dismiss(problem),
                            child: const Text('Dismiss'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
