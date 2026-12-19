// Contract for SqlEditor:
// * Mounting with restored multi-line SQL never triggers flutter_code_editor's
//   pre-layout RenderBox or detached ScrollController assertions.
// * Editing text reports through onChanged, and Cmd/Ctrl+Enter invokes onRun.

import 'package:dbscope/query/sql_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets/widgets.dart';

void main() {
  testWidgets('restored multi-line SQL mounts with zero framework assertions', (tester) async {
    final errors = <FlutterErrorDetails>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = previousOnError);

    const restoredSql =
        'SELECT u.id, u.name\n'
        'FROM public.users u\n'
        'JOIN public.nodes n ON u.id = n.owner_id\n'
        'WHERE n.deleted_at IS NULL\n'
        'GROUP BY u.id\n'
        'HAVING count(n.id) >= 10;';

    await tester.pumpWidget(
      MaterialApp(
        theme: const VsCodeDarkTheme().themeData,
        home: Scaffold(
          body: SizedBox(
            width: 800.0,
            height: 240.0,
            child: SqlEditor(
              initialText: restoredSql,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(errors, isEmpty);
  });

  testWidgets('Cmd+Enter invokes onRun from the SQL editor', (tester) async {
    var ran = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: const VsCodeDarkTheme().themeData,
        home: Scaffold(
          body: SizedBox(
            width: 600.0,
            height: 200.0,
            child: SqlEditor(
              initialText: 'SELECT 1;',
              onChanged: (_) {},
              onRun: () => ran++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(EditableText));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();

    expect(ran, 1);
  });
}
