// Tests for the question asked before closing a connection with unsaved
// edits. The contract it pins down: a connection with nothing unsaved (or
// that can't hold unsaved work) closes without a question; otherwise the
// person picks Save… (closes once saved, stays open if they back out),
// Don't save (closes) or Cancel (stays open).

import 'package:dbscope/connection/close_prompt.dart';
import 'package:dbscope/db/executor.dart';
import 'package:dbscope/db/unsaved_work.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_executor.dart';

class _InMemoryExecutor extends FakeDbExecutor implements HoldsUnsavedWork {
  _InMemoryExecutor({required this.unsaved, this.savePicksAFile = true});

  bool unsaved;
  final bool savePicksAFile;
  var saves = 0;

  @override
  Future<bool> hasUnsavedWork() async => unsaved;

  @override
  Future<bool> saveUnsavedWork() async {
    saves++;
    if (savePicksAFile) unsaved = false;
    return savePicksAFile;
  }
}

/// Runs [mayCloseExecutors] for [executor] from a button, answers the
/// question with [answer] when one shows, and returns its result.
Future<bool> _closeAnswering(
  WidgetTester tester,
  DbExecutor executor, {
  String? answer,
}) async {
  bool? result;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await mayCloseExecutors(context, [(name: 'app.tar.gz', executor: executor)]);
            },
            child: const Text('Close'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Close'));
  await tester.pumpAndSettle();
  if (answer != null) {
    expect(find.text('Save your edits to "app.tar.gz"?'), findsOneWidget);
    await tester.tap(find.text(answer));
    await tester.pumpAndSettle();
  } else {
    expect(find.byType(AlertDialog), findsNothing);
  }
  return result!;
}

void main() {
  testWidgets('a connection that cannot hold unsaved work closes without a question', (
    tester,
  ) async {
    expect(await _closeAnswering(tester, FakeDbExecutor()), isTrue);
  });

  testWidgets('nothing unsaved closes without a question', (tester) async {
    expect(await _closeAnswering(tester, _InMemoryExecutor(unsaved: false)), isTrue);
  });

  testWidgets('Cancel keeps the connection open', (tester) async {
    expect(
      await _closeAnswering(tester, _InMemoryExecutor(unsaved: true), answer: 'Cancel'),
      isFalse,
    );
  });

  testWidgets("Don't save closes without saving", (tester) async {
    final executor = _InMemoryExecutor(unsaved: true);
    expect(await _closeAnswering(tester, executor, answer: "Don't save"), isTrue);
    expect(executor.saves, 0);
  });

  testWidgets('Save… saves, then closes', (tester) async {
    final executor = _InMemoryExecutor(unsaved: true);
    expect(await _closeAnswering(tester, executor, answer: 'Save…'), isTrue);
    expect(executor.saves, 1);
  });

  testWidgets('backing out of the save keeps the connection open', (tester) async {
    final executor = _InMemoryExecutor(unsaved: true, savePicksAFile: false);
    expect(await _closeAnswering(tester, executor, answer: 'Save…'), isFalse);
    expect(executor.saves, 1);
  });
}
