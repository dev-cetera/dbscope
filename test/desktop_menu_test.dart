import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets/widgets.dart';

Widget _themedHost(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? buildVsCodeDarkTheme(),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('showAppContextMenu opens immediately and supports keyboard selection', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      _themedHost(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showAppContextMenu<String>(
                context: context,
                globalPosition: const Offset(100.0, 100.0),
                items: const [
                  AppMenuEntry.divider(),
                  AppMenuEntry.header('ACTIONS'),
                  AppMenuEntry(value: 'disabled', label: 'Disabled', enabled: false),
                  AppMenuEntry(value: 'first', label: 'Copy', icon: Icons.copy, shortcut: '⌘C'),
                  AppMenuEntry.divider(),
                  AppMenuEntry.divider(),
                  AppMenuEntry(value: 'second', label: 'Delete', destructive: true),
                  AppMenuEntry.divider(),
                ],
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();

    expect(find.text('ACTIONS'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('⌘C'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);

    final route = ModalRoute.of(tester.element(find.text('Copy')))!;
    expect(route.animation!.status, AnimationStatus.completed);

    // ArrowDown skips header + disabled item to highlight 'Copy', second ArrowDown moves to 'Delete'.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(result, 'second');
  });

  testWidgets('showAppContextMenu dismisses on Escape and clamps near viewport edge', (
    tester,
  ) async {
    String? result = 'sentinel';
    await tester.pumpWidget(
      _themedHost(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showAppContextMenu<String>(
                context: context,
                globalPosition: const Offset(790.0, 590.0),
                items: const [
                  AppMenuEntry(value: 'a', label: 'Alpha'),
                  AppMenuEntry(value: 'b', label: 'Beta'),
                ],
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();

    final rect = tester.getRect(find.text('Alpha'));
    expect(rect.right, lessThanOrEqualTo(800.0));
    expect(rect.bottom, lessThanOrEqualTo(600.0));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(result, isNull);
    expect(find.text('Alpha'), findsNothing);
  });

  testWidgets('AppFormDialog renders header, body, and footer cleanly across themes', (
    tester,
  ) async {
    for (final theme in [buildVsCodeDarkTheme(), buildWin95Theme()]) {
      var submitted = false;
      await tester.pumpWidget(
        _themedHost(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                unawaited(
                  showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AppFormDialog(
                      title: 'Edit record',
                      submitLabel: 'Save',
                      onSubmit: () {
                        submitted = true;
                        Navigator.of(dialogContext).pop();
                      },
                      content: const Text('Body content'),
                    ),
                  ),
                );
              },
              child: const Text('Launch'),
            ),
          ),
          theme: theme,
        ),
      );

      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();

      expect(find.text('Edit record'), findsOneWidget);
      expect(find.text('Body content'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(submitted, isTrue);
    }
  });
}
