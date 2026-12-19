// Inline cell editing in DataGrid. An editor reports every keystroke
// through CellEditContext.onChanged; only the grid ends the edit.
// * A single click selects at once, even on an editable cell: it never
//   waits out the double-click window first.
// * Double-tapping an editable cell opens its editor with keyboard focus
//   on the input, so the user can type straight away. Two clicks further
//   apart than the double-click window don't.
// * Typing keeps the editor open and reports nothing to onCellEdit.
// * Enter commits the typed value once; clicking another cell commits
//   it too; Esc discards it.
// * While editing, the grid's own arrow / Cmd-A shortcuts stand down so
//   the key reaches the input.

import 'package:data_grid/data_grid.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _TextEditor extends CellEditor<String> {
  const _TextEditor();

  @override
  bool canEdit(GridColumnSpec<String> column) => true;

  @override
  Widget build(BuildContext context, CellEditContext<String> editContext) {
    return TextField(
      controller: TextEditingController(text: '${editContext.value}'),
      focusNode: editContext.focusNode,
      onChanged: editContext.onChanged,
    );
  }
}

GridData<String> _data() => const GridData<String>(
  columns: [GridColumnSpec<String>(name: 'name')],
  rows: [
    <Object?>['alice'],
    <Object?>['bob'],
  ],
);

Future<List<GridEditEvent>> _pumpGrid(
  WidgetTester tester, {
  void Function(int? rowIdx)? onRowSelected,
}) async {
  final edits = <GridEditEvent>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DataGrid<String>(
          data: _data(),
          cellEditor: const _TextEditor(),
          onCellEdit: edits.add,
          onRowSelected: onRowSelected,
        ),
      ),
    ),
  );
  return edits;
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(kDoubleTapMinTime);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

EditableText _editable(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText));

void main() {
  testWidgets('a single click on an editable cell selects without waiting', (tester) async {
    final selectedRows = <int?>[];
    await _pumpGrid(tester, onRowSelected: selectedRows.add);

    await tester.tap(find.text('bob'));
    await tester.pump();

    expect(selectedRows, [1]);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('two clicks further apart than the double-click window do not edit', (
    tester,
  ) async {
    await _pumpGrid(tester);

    await tester.tap(find.text('alice'));
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 1));
    await tester.tap(find.text('alice'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('double-tap focuses the input and typing keeps the editor open', (tester) async {
    final edits = await _pumpGrid(tester);
    await _doubleTap(tester, find.text('alice'));

    expect(find.byType(TextField), findsOneWidget);
    expect(_editable(tester).focusNode.hasFocus, isTrue);

    await tester.enterText(find.byType(TextField), 'alicia');
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget, reason: 'one keystroke must not end the edit');
    expect(edits, isEmpty);
  });

  testWidgets('Enter commits the typed value once', (tester) async {
    final edits = await _pumpGrid(tester);
    await _doubleTap(tester, find.text('alice'));
    await tester.enterText(find.byType(TextField), 'alicia');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(edits, hasLength(1));
    expect(edits.single.rowIdx, 0);
    expect(edits.single.oldValue, 'alice');
    expect(edits.single.newValueRaw, 'alicia');
  });

  testWidgets('clicking another cell commits the typed value', (tester) async {
    final edits = await _pumpGrid(tester);
    await _doubleTap(tester, find.text('alice'));
    await tester.enterText(find.byType(TextField), 'alicia');
    await tester.tap(find.text('bob'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(edits.map((edit) => edit.newValueRaw), ['alicia']);
  });

  testWidgets('Esc discards the typed value', (tester) async {
    final edits = await _pumpGrid(tester);
    await _doubleTap(tester, find.text('alice'));
    await tester.enterText(find.byType(TextField), 'alicia');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(edits, isEmpty);
  });

  testWidgets('arrow keys move the caret, not the grid selection', (tester) async {
    await _pumpGrid(tester);
    await _doubleTap(tester, find.text('alice'));
    final controller = _editable(tester).controller;
    controller.selection = const TextSelection.collapsed(offset: 5);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();

    expect(find.byType(TextField), findsOneWidget);
    expect(controller.selection, const TextSelection.collapsed(offset: 4));
  });

  testWidgets('Tab commits inline edit and moves focus to the next cell across rows', (
    tester,
  ) async {
    final edits = <GridEditEvent>[];
    final selectedRows = <int?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DataGrid<String>(
            data: const GridData<String>(
              columns: [
                GridColumnSpec<String>(name: 'first'),
                GridColumnSpec<String>(name: 'second'),
              ],
              rows: [
                <Object?>['a1', 'b1'],
                <Object?>['a2', 'b2'],
              ],
            ),
            cellEditor: const _TextEditor(),
            onCellEdit: edits.add,
            onRowSelected: selectedRows.add,
          ),
        ),
      ),
    );

    await _doubleTap(tester, find.text('a1'));
    await tester.enterText(find.byType(TextField), 'a1_edited');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    expect(edits.map((e) => (e.rowIdx, e.column, e.newValueRaw)), [(0, 'first', 'a1_edited')]);
    // Pressing Enter now edits the next cell ('b1') because Tab moved focus there.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(_editable(tester).controller.text, 'b1');

    // Tab at the last column of row 0 wraps focus to row 1 col 0 ('a2').
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(selectedRows.last, 1);

    // Shift+Tab steps back to row 0 col 1 ('b1').
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(selectedRows.last, 0);
  });

  testWidgets('double-clicking a column resize handle auto-fits the column width', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DataGrid<String>(
            data: GridData<String>(
              columns: [
                GridColumnSpec<String>(name: 'c', defaultWidth: 80.0),
              ],
              rows: [
                <Object?>['a much wider cell value that needs more room'],
              ],
            ),
          ),
        ),
      ),
    );

    final cellBefore = tester.getRect(
      find.text('a much wider cell value that needs more room'),
    );
    final headerRect = tester.getRect(find.text('c'));
    // Hit the right-edge resize strip of the 80 px column (starting after the 52 px gutter).
    final handlePoint = Offset(52.0 + 80.0 - 3.0, headerRect.center.dy);
    await tester.tapAt(handlePoint);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(handlePoint);
    await tester.pumpAndSettle();

    final cellAfter = tester.getRect(
      find.text('a much wider cell value that needs more room'),
    );
    expect(cellAfter.width, greaterThan(cellBefore.width + 80.0));
  });
}
