// The reference picker popover, over a real (SQLite) roles table. The
// contract:
// * Single choice: "None (empty)" first when the column may be NULL, then
//   the keys with their labels; picking one (tap, or arrows + Enter)
//   writes it and closes. Escape closes and writes nothing.
// * None writes NULL; a NOT NULL column has no None row.
// * Multi choice: the chosen keys are ticked and pinned at the top;
//   picking ticks or unticks; Save writes the array, Clear empties it.
// * A refused write keeps the popover open and shows the reason.
// * Read-only: the cell shows its row's label beside the key, and the
//   editor offers no picker.

import 'dart:io';

import 'package:data_grid/data_grid.dart' as g;
import 'package:dbscope/catalog/column_reference.dart';
import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/cell_write_outcome.dart';
import 'package:dbscope/db/edit_policy.dart';
import 'package:dbscope/db/executor.dart';
import 'package:dbscope/grid/pg_grid_adapters.dart';
import 'package:dbscope/grid/reference/reference_columns.dart';
import 'package:dbscope/grid/reference/reference_picker.dart';
import 'package:dbscope/query/reference_choices.dart';
import 'package:dbscope_sqlite_plugin/dbscope_sqlite_plugin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets/widgets.dart';

ColumnReference _reference({
  ReferenceCardinality cardinality = ReferenceCardinality.single,
  bool allowsNone = true,
}) => ColumnReference(
  schema: 'main',
  table: 'grants',
  column: 'role_key',
  targetSchema: 'main',
  targetTable: 'roles',
  targetColumn: 'key',
  cardinality: cardinality,
  allowsNone: allowsNone,
  isVirtual: false,
);

/// What the picker asked the tab to write.
class _Writes {
  final values = <Object?>[];
  CellWriteOutcome answer = const CellWriteSaved();

  Future<CellWriteOutcome> write(int rowIdx, String column, Object? value) async {
    expect((rowIdx, column), (3, 'role_key'));
    values.add(value);
    return answer;
  }
}

void main() {
  late DbExecutor executor;
  late _Writes writes;

  setUp(() async {
    final dir = Directory.systemTemp.createTempSync('dbscope_picker_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/picker.db';
    File(path).createSync();
    final opened = await const SqliteKindPlugin().open(
      ConnectionProfile(kind: kSqliteKind, name: 'picker', extra: {'path': path}),
    );
    executor = opened.executor;
    await executor.execute('CREATE TABLE roles (key TEXT PRIMARY KEY, name TEXT)');
    await executor.execute(
      "INSERT INTO roles (key, name) VALUES ('admin', 'Administrator'), "
      "('editor', 'Editor'), ('viewer', 'Viewer')",
    );
    writes = _Writes();
  });
  tearDown(() => executor.close());

  /// Opens the picker on row 3's cell holding [current]; the returned
  /// future completes when the popover closes.
  Future<({Future<void> closed})> open(
    WidgetTester tester,
    Object? current, {
    ColumnReference? reference,
  }) async {
    final ref = reference ?? _reference();
    final columns = ReferenceColumns(
      references: TableReferences(byColumn: {ref.column: ref}, ambiguousColumns: const {}),
      loadChoices: (r) => ReferenceChoiceSource.load(conn: executor, reference: r, profile: null),
    );
    addTearDown(columns.dispose);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: const VsCodeDarkTheme().themeData,
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    final closed = openReferencePicker(
      context,
      host: ReferencePickerHost(columns: columns, write: writes.write),
      reference: ref,
      request: g.CellDialogRequest<PgType>(
        rowIdx: 3,
        column: const g.GridColumnSpec<PgType>(name: 'role_key', type: PgType.text),
        currentValue: current,
        anchor: const Rect.fromLTWH(20.0, 40.0, 160.0, 26.0),
      ),
    );
    await settle(tester);
    return (closed: closed);
  }

  bool isOpen(WidgetTester tester) => find.byType(ReferencePicker).evaluate().isNotEmpty;

  /// The row labels, top to bottom.
  List<String> rows(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(of: find.byType(ListView), matching: find.byType(Text)),
    ))
      text.data!,
  ];

  IconData markOf(WidgetTester tester, String key) => tester
      .widget<Icon>(
        find.descendant(
          of: find.ancestor(of: find.text(key), matching: find.byType(GestureDetector)).first,
          matching: find.byType(Icon),
        ),
      )
      .icon!;

  group('single choice', () {
    testWidgets('lists None, then each key with its label', (tester) async {
      await open(tester, 'editor');
      expect(rows(tester), [
        'None (empty)',
        'admin',
        'Administrator',
        'editor',
        'Editor',
        'viewer',
        'Viewer',
      ]);
      expect(markOf(tester, 'editor'), Icons.radio_button_checked);
      expect(markOf(tester, 'admin'), Icons.radio_button_unchecked);
    });

    testWidgets('tapping a key writes it and closes', (tester) async {
      final opened = await open(tester, 'editor');
      await tester.tap(find.text('viewer'));
      await settle(tester);
      await opened.closed;
      expect(writes.values, ['viewer']);
      expect(isOpen(tester), isFalse);
    });

    testWidgets('arrow keys and Enter pick from the keyboard', (tester) async {
      await open(tester, null);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(writes.values, ['editor']);
      expect(isOpen(tester), isFalse);
    });

    testWidgets('Escape closes and writes nothing', (tester) async {
      await open(tester, 'editor');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(writes.values, isEmpty);
      expect(isOpen(tester), isFalse);
    });

    testWidgets('search narrows the list by key or label', (tester) async {
      await open(tester, null);
      await tester.enterText(find.byType(TextField), 'ADMINISTR');
      await settle(tester);
      expect(rows(tester), ['None (empty)', 'admin', 'Administrator']);
    });
  });

  group('none', () {
    testWidgets('None writes NULL', (tester) async {
      await open(tester, 'editor');
      await tester.tap(find.text('None (empty)'));
      await settle(tester);
      expect(writes.values, [null]);
      expect(isOpen(tester), isFalse);
    });

    testWidgets('a column that can’t be empty has no None row', (tester) async {
      await open(tester, 'editor', reference: _reference(allowsNone: false));
      expect(find.text('None (empty)'), findsNothing);
      expect(rows(tester).first, 'admin');
    });
  });

  group('many', () {
    final many = _reference(cardinality: ReferenceCardinality.multi);

    testWidgets('chosen keys are ticked and pinned first', (tester) async {
      await open(tester, '{viewer}', reference: many);
      expect(rows(tester), [
        'None (empty)',
        'viewer',
        'Viewer',
        'admin',
        'Administrator',
        'editor',
        'Editor',
      ]);
      expect(markOf(tester, 'viewer'), Icons.check_box);
      expect(markOf(tester, 'admin'), Icons.check_box_outline_blank);
    });

    testWidgets('ticking stays open; Save writes the array', (tester) async {
      final opened = await open(tester, '{viewer}', reference: many);
      await tester.tap(find.text('admin'));
      await settle(tester);
      expect(writes.values, isEmpty);
      expect(markOf(tester, 'admin'), Icons.check_box);
      await tester.tap(find.text('Save'));
      await settle(tester);
      await opened.closed;
      expect(writes.values, ['{"viewer","admin"}']);
    });

    testWidgets('unticking keeps the row pinned where it was', (tester) async {
      await open(tester, '{viewer}', reference: many);
      await tester.tap(find.text('viewer'));
      await settle(tester);
      expect(rows(tester)[1], 'viewer');
      expect(markOf(tester, 'viewer'), Icons.check_box_outline_blank);
    });

    testWidgets('Clear then Save writes the empty array', (tester) async {
      await open(tester, '{viewer,admin}', reference: many);
      await tester.tap(find.text('Clear'));
      await settle(tester);
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(writes.values, ['{}']);
    });

    testWidgets('Cmd+Enter saves from the keyboard', (tester) async {
      await open(tester, null, reference: many);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await settle(tester);
      expect(writes.values, ['{"admin"}']);
      expect(isOpen(tester), isFalse);
    });
  });

  group('read-only', () {
    testWidgets('the cell shows the label, and there is no picker', (tester) async {
      final ref = _reference();
      final columns = ReferenceColumns(
        references: TableReferences(byColumn: {ref.column: ref}, ambiguousColumns: const {}),
        loadChoices: (r) => ReferenceChoiceSource.load(conn: executor, reference: r, profile: null),
      );
      addTearDown(columns.dispose);
      const spec = g.GridColumnSpec<PgType>(name: 'role_key', type: PgType.text);
      final renderer = PgTypeCellRenderer(referenceColumns: columns);
      await tester.pumpWidget(
        MaterialApp(
          theme: const VsCodeDarkTheme().themeData,
          home: Scaffold(
            body: Builder(
              builder: (context) => renderer.build(
                context,
                const g.CellRenderContext<PgType>(
                  value: 'admin',
                  column: spec,
                  isSelected: false,
                  isFocused: false,
                  isEditable: false,
                  rowIdx: 3,
                  originalIdx: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(find.text('admin'), findsOneWidget);
      expect(find.text('Administrator'), findsOneWidget);

      final editor = EditPolicyCellEditor(
        const {
          'role_key': EditPolicy(
            schema: 'main',
            table: 'grants',
            pkColumns: ['id'],
            column: 'role_key',
            type: PgType.text,
            typeName: 'text',
            nullable: true,
            isGenerated: false,
            isIdentity: false,
            readOnly: true,
            multiLine: false,
            nullIfBlank: true,
            readOnlyReason: 'Connection is read-only.',
          ),
        },
        referencePicker: ReferencePickerHost(columns: columns, write: writes.write),
      );
      expect(editor.canEdit(spec), isFalse);
    });
  });

  group('refusal', () {
    testWidgets('a refused write stays open and says why', (tester) async {
      writes.answer = const CellWriteRefused(
        'Update failed: new row violates check constraint "grants_role_check".',
      );
      await open(tester, 'editor');
      await tester.tap(find.text('admin'));
      await settle(tester);
      expect(writes.values, ['admin']);
      expect(isOpen(tester), isTrue);
      expect(
        find.text('Update failed: new row violates check constraint "grants_role_check".'),
        findsOneWidget,
      );
      // The cell still holds its old value.
      expect(markOf(tester, 'editor'), Icons.radio_button_checked);
    });
  });
}

/// Lets the database answer and the popover redraw. The SQLite reads are
/// real I/O, so they run outside the test's fake clock.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 200));
  }
}
