import 'package:flutter/material.dart';

import '../quick_connect.dart';

/// Keeps the banner above the window's footer bar.
const _kFooterClearance = 40.0;

/// Shows a quick connect failure nobody was waiting on (the launch's offer,
/// a renewal) until it is dismissed, so it is never silent.
class QuickConnectProblemBanner extends StatelessWidget {
  const QuickConnectProblemBanner({super.key, required this.quickConnect});
  final QuickConnect quickConnect;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: quickConnect.problem,
    builder: (context, problem, _) {
      if (problem == null) return const SizedBox.shrink();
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
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.link_off, size: 18.0, color: theme.colorScheme.onErrorContainer),
                    const SizedBox(width: 8.0),
                    Expanded(
                      child: Text(
                        problem,
                        style: TextStyle(color: theme.colorScheme.onErrorContainer),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.onErrorContainer,
                      ),
                      onPressed: quickConnect.dismissProblem,
                      child: const Text('Dismiss'),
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
