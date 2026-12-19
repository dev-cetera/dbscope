// Contract for fast, intuitive field editing across ColumnInput,
// PropertyInspector, InsertRowDialog, and DML:
// * Compact inline editing opens a NULL cell straight into the live input
//   so the user can type immediately; clicking NULL toggles SQL NULL.
// * Clicking the non-compact NULL placeholder unlocks and focuses the input.
// * Moving the caret inside a text input does not fire spurious onChanged.
// * Booleans toggle in one click and fire onQuickCommit when provided.
// * Long enums (> 8 members) open a searchable instant menu on the next frame.
// * Date/timestamp inputs offer a one-click Now/Today action, and UUID inputs
//   offer one-click UUID v4 generation.
// * Explicit empty-string foreign-key choices (OneReference('')) are never
//   turned into NULL by nullIfBlank.
// * PropertyInspector enters compact edit mode with no duplicate column
//   header, autofocuses the input, saves on Enter, and uses ReferencePicker
//   for foreign-key columns.
// * InsertRowDialog sorts required fields first with badges, filters wide
//   tables, submits on Cmd+Enter, and picks foreign keys via ReferencePicker.

import 'dart:io';

import 'package:dbscope/catalog/column_reference.dart';
import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/catalog/schema_catalog.dart';
import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/cell_write_outcome.dart';
import 'package:dbscope/db/dml.dart';
import 'package:dbscope/db/edit_policy.dart';
import 'package:dbscope/db/executor.dart';
import 'package:dbscope/db/reference_selection.dart';
import 'package:dbscope/grid/inputs/column_input.dart';
import 'package:dbscope/grid/reference/reference_columns.dart';
import 'package:dbscope/grid/row_dialog.dart';
import 'package:dbscope/inspector/property_inspector.dart';
import 'package:dbscope/query/reference_choices.dart';
import 'package:dbscope_sqlite_plugin/dbscope_sqlite_plugin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets/widgets.dart';

EditPolicy _policy({
  required String column,
  PgType type = PgType.text,
  String? typeName,
  bool nullable = true,
  bool hasDefault = false,
  bool multiLine = false,
  bool readOnly = false,
  List<String>? enumValues,
}) => EditPolicy(
  schema: 'public',
  table: 'nodes',
  pkColumns: const ['id'],
  column: column,
  type: type,
  typeName: typeName ?? type.name,
  nullable: nullable,
  isGenerated: false,
  isIdentity: false,
  hasDefault: hasDefault,
  readOnly: readOnly,
  multiLine: multiLine,
  nullIfBlank: nullable,
  enumValues: enumValues,
);

Widget _wrap(Widget child) => MaterialApp(
  theme: const VsCodeDarkTheme().themeData,
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16.0), child: child),
  ),
);

Future<({DbExecutor executor, ReferenceColumns columns})> _sqliteReferenceFixture(
  WidgetTester tester,
) async {
  final dir = Directory.systemTemp.createTempSync('dbscope_field_edit_');
  addTearDown(() => dir.deleteSync(recursive: true));
  final path = '${dir.path}/edit.db';
  File(path).createSync();
  final opened = await const SqliteKindPlugin().open(
    ConnectionProfile(kind: kSqliteKind, name: 'edit', extra: {'path': path}),
  );
  final executor = opened.executor;
  addTearDown(executor.close);
  await executor.execute('CREATE TABLE groups (id TEXT PRIMARY KEY, name TEXT)');
  await executor.execute(
    "INSERT INTO groups (id, name) VALUES ('g-1', 'Family'), ('g-2', 'Work')",
  );
  const reference = ColumnReference(
    schema: 'main',
    table: 'nodes',
    column: 'group_id',
    targetSchema: 'main',
    targetTable: 'groups',
    targetColumn: 'id',
    cardinality: ReferenceCardinality.single,
    allowsNone: true,
    isVirtual: false,
  );
  final columns = ReferenceColumns(
    references: const TableReferences(
      byColumn: {'group_id': reference},
      ambiguousColumns: {},
    ),
    loadChoices: (r) => ReferenceChoiceSource.load(conn: executor, reference: r, profile: null),
  );
  addTearDown(columns.dispose);
  return (executor: executor, columns: columns);
}

void main() {
  test('OneReference empty string stays empty string even when nullIfBlank is true', () {
    final policy = _policy(column: 'code');
    expect(CellEditor.parseValue(policy, const OneReference('').editValue), '');
    expect(CellEditor.parseValue(policy, const NoReference().editValue), isNull);
  });

  testWidgets('compact ColumnInput opens a NULL cell ready to type', (tester) async {
    Object? latest;
    await tester.pumpWidget(
      _wrap(
        ColumnInput.forPolicy(
          policy: _policy(column: 'notes'),
          value: null,
          compact: true,
          onChanged: (value) => latest = value,
        ),
      ),
    );

    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Buy milk');
    await tester.pump();
    expect(latest, 'Buy milk');

    await tester.tap(find.text('NULL').last);
    await tester.pump();
    expect(latest, isNull);
  });

  testWidgets('moving the caret in a text input does not fire spurious onChanged', (tester) async {
    final reported = <Object?>[];
    await tester.pumpWidget(
      _wrap(
        ColumnInput.forPolicy(
          policy: _policy(column: 'title', nullable: false),
          value: 'hello',
          onChanged: reported.add,
        ),
      ),
    );

    final editable = tester.widget<EditableText>(find.byType(EditableText));
    editable.controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();

    expect(reported, isEmpty);
  });

  testWidgets('bool input toggles in one click and triggers onQuickCommit', (tester) async {
    final committed = <Object?>[];
    await tester.pumpWidget(
      _wrap(
        ColumnInput.forPolicy(
          policy: _policy(column: 'is_active', type: PgType.bool_, nullable: false),
          value: false,
          compact: true,
          onChanged: (_) {},
          onQuickCommit: committed.add,
        ),
      ),
    );

    await tester.tap(find.text('true'));
    await tester.pump();
    expect(committed, [true]);
  });

  testWidgets('long enum opens instant searchable menu and picks filtered item', (tester) async {
    Object? picked;
    final values = [for (var i = 0; i < 12; i++) 'kind_$i'];
    await tester.pumpWidget(
      _wrap(
        ColumnInput.forPolicy(
          policy: _policy(column: 'node_kind', nullable: false, enumValues: values),
          value: 'kind_0',
          onChanged: (value) => picked = value,
        ),
      ),
    );

    await tester.tap(find.text('kind_0'));
    await tester.pump();
    // Searchable menu opens on the very next frame (0 ms transition).
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), '11');
    await tester.pump();
    expect(find.text('kind_11'), findsOneWidget);
    await tester.tap(find.text('kind_11'));
    await tester.pump();

    expect(picked, 'kind_11');
  });

  testWidgets('date input Now button fills formatted timestamp and UUID generates v4', (
    tester,
  ) async {
    Object? timestamp;
    Object? generatedUuid;
    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            ColumnInput.forPolicy(
              policy: _policy(
                column: 'starts_at',
                type: PgType.timestamptz,
                nullable: false,
              ),
              value: '',
              onChanged: (value) => timestamp = value,
            ),
            ColumnInput.forPolicy(
              policy: _policy(column: 'id', type: PgType.uuid, nullable: false),
              value: '',
              onChanged: (value) => generatedUuid = value,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.schedule));
    await tester.pump();
    expect(timestamp, matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$')));

    await tester.tap(find.byIcon(Icons.casino_outlined));
    await tester.pump();
    expect(
      generatedUuid,
      matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
    );
  });

  testWidgets('PropertyInspector edits compactly with autofocus and Enter-to-save', (tester) async {
    final saved = <(String, Object?)>[];
    final policy = _policy(column: 'name', nullable: false);
    const column = ColumnInfo(
      name: 'name',
      type: PgType.text,
      typeName: 'text',
      nullable: false,
      defaultExpr: null,
      isGenerated: false,
      isIdentity: false,
    );

    await tester.pumpWidget(
      _wrap(
        PropertyInspector(
          schema: 'public',
          table: 'nodes',
          columns: const [column],
          row: const {'name': 'Morning routine'},
          editPolicies: [policy],
          pkColumns: const ['id'],
          foreignKeys: const [],
          onSave: (editPolicy, value) async => saved.add((editPolicy.column, value)),
        ),
      ),
    );

    await tester.tap(find.text('Morning routine'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Morning routine'));
    await tester.pumpAndSettle();

    // Only one header label for the column (no duplicate ColumnInput header).
    expect(find.text('name'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);

    await tester.enterText(find.byType(TextField), 'Evening routine');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(saved, [('name', 'Evening routine')]);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('PropertyInspector shows reference labels and opens ReferencePicker', (tester) async {
    final fixture = await _sqliteReferenceFixture(tester);
    final saved = <Object?>[];
    final policy = _policy(column: 'group_id');
    const column = ColumnInfo(
      name: 'group_id',
      type: PgType.text,
      typeName: 'text',
      nullable: true,
      defaultExpr: null,
      isGenerated: false,
      isIdentity: false,
    );

    await tester.pumpWidget(
      _wrap(
        PropertyInspector(
          schema: 'main',
          table: 'nodes',
          columns: const [column],
          row: const {'group_id': 'g-1'},
          editPolicies: [policy],
          pkColumns: const ['id'],
          foreignKeys: const [],
          referenceColumns: fixture.columns,
          onSave: (_, value) async => saved.add(value),
          onSaveOutcome: (_, value) async {
            saved.add(value);
            return const CellWriteSaved();
          },
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(find.text('Family'), findsOneWidget);

    await tester.tap(find.text('g-1'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('g-1'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();

    expect(find.text('Work'), findsOneWidget);
    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();

    expect(saved, ['g-2']);
  });

  testWidgets('InsertRowDialog orders required columns first and picks foreign keys', (
    tester,
  ) async {
    final fixture = await _sqliteReferenceFixture(tester);
    Map<String, Object?>? submitted;

    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              submitted = await showDialog<Map<String, Object?>>(
                context: context,
                builder: (_) => InsertRowDialog(
                  policies: [
                    _policy(column: 'created_at', hasDefault: true, nullable: false),
                    _policy(column: 'group_id', nullable: false),
                    _policy(column: 'title', nullable: false),
                  ],
                  referenceColumns: fixture.columns,
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('required'), findsNWidgets(2));
    expect(find.text('default'), findsOneWidget);
    // Required columns sit above the defaulted column.
    expect(
      tester.getTopLeft(find.text('title')).dy,
      lessThan(tester.getTopLeft(find.text('created_at')).dy),
    );

    await tester.enterText(find.byType(TextField).first, 'Pack bags');
    await tester.tap(find.text('Pick groups...'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    await tester.tap(find.text('Family'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();

    expect(submitted, {'group_id': 'g-1', 'title': 'Pack bags'});
  });
}
