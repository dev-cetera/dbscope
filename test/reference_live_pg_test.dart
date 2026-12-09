// Reference pickers against a real Postgres: what the SQL-shape tests
// can't show. The contract:
// * The choice list loads through the catalog, searches with ILIKE (any
//   case, `%` taken literally) and pages integer keys by keyset.
// * A picked value goes through the normal cell edit (`CellEditor`):
//   one key, None (NULL), and for array columns a list, the empty array
//   and NULL, for text and integer arrays alike.
// * The database decides: a key the foreign key refuses throws.
// Skipped unless DBSCOPE_LIVE_PG is set:
//
//   DBSCOPE_LIVE_PG=1 PGHOST=localhost PGUSER=postgres PGPASSWORD=… \
//     fvm flutter test test/reference_live_pg_test.dart
//
// Creates a schema with a random name and drops it; touches nothing else.

import 'dart:io';
import 'dart:math';

import 'package:dbscope/catalog/column_reference.dart';
import 'package:dbscope/catalog/schema_catalog.dart';
import 'package:dbscope/catalog/table_privileges.dart';
import 'package:dbscope/db/dml.dart';
import 'package:dbscope/db/edit_policies.dart';
import 'package:dbscope/db/edit_policy.dart';
import 'package:dbscope/db/reference_selection.dart';
import 'package:dbscope/plugins/dbscope_plugin.dart';
import 'package:dbscope/query/reference_choices.dart';
import 'package:dbscope_postgres_plugin/dbscope_postgres_plugin.dart';
import 'package:flutter_test/flutter_test.dart';

String _env(String name, String fallback) => Platform.environment[name] ?? fallback;

void main() {
  final enabled = Platform.environment['DBSCOPE_LIVE_PG'] != null;

  group('live Postgres reference pickers', skip: !enabled, () {
    late PostgresExecutor executor;
    final schema = 'dbscope_fk_live_${Random().nextInt(1 << 30)}';
    late Map<String, EditPolicy> policies;
    late TableReferences references;

    setUpAll(() async {
      DbscopePluginRegistry.instance.register(PostgresPlugin());
      executor = PostgresExecutor(
        await PostgresKindPlugin.openConnection(
          host: _env('PGHOST', 'localhost'),
          port: int.parse(_env('PGPORT', '5432')),
          database: _env('PGDATABASE', 'postgres'),
          username: _env('PGUSER', 'postgres'),
          password: _env('PGPASSWORD', ''),
        ),
      );
      for (final statement in [
        'CREATE SCHEMA "$schema"',
        'CREATE TABLE "$schema".roles (key text PRIMARY KEY, name text NOT NULL)',
        'CREATE TABLE "$schema".teams (id int PRIMARY KEY, title text NOT NULL)',
        '''
CREATE TABLE "$schema".grants (id int PRIMARY KEY,
  role_key text REFERENCES "$schema".roles(key),
  team_id int NOT NULL REFERENCES "$schema".teams(id),
  role_keys text[], team_ids int[])''',
        '''
INSERT INTO "$schema".roles VALUES
  ('admin', 'Administrator'), ('editor', 'Editor'), ('pct', '50% off')''',
        "INSERT INTO \"$schema\".teams SELECT g, 'Team ' || g FROM generate_series(1, 5) g",
        "INSERT INTO \"$schema\".grants VALUES (1, 'admin', 1, '{admin}', '{1,2}')",
      ]) {
        await executor.execute(statement);
      }
      final catalog = SchemaCatalog(executor);
      final columns = await catalog.listColumns(schema, 'grants');
      policies = {
        for (final policy in buildEditPolicies(
          conn: executor,
          schema: schema,
          table: 'grants',
          columns: columns,
          pkColumns: const ['id'],
          privileges: TablePrivileges.all,
        ))
          policy.column: policy,
      };
      references = resolveColumnReferences(
        schema: schema,
        table: 'grants',
        columns: columns,
        foreignKeys: await catalog.listForeignKeys(),
      );
    });

    tearDownAll(() async {
      await executor.execute('DROP SCHEMA "$schema" CASCADE');
      await executor.close();
    });

    Future<ReferenceChoiceSource> load(String column) async {
      final load = await ReferenceChoiceSource.load(
        conn: executor,
        reference: references.byColumn[column]!,
        profile: null,
      );
      return switch (load) {
        ReferenceChoicesAvailable(:final source) => source,
        ReferenceChoicesUnavailable(:final reason) => fail('No picker: $reason'),
      };
    }

    Future<Object?> read(String column) async =>
        (await executor.execute('SELECT $column FROM "$schema".grants WHERE id = 1'))
            .rows
            .first
            .first;

    /// The executor hands an array back as its Postgres text, so arrays are
    /// compared as the keys a picker would show.
    Future<List<String>?> readKeys(String column) async {
      final selection = ReferenceSelection.fromCell(await read(column), ReferenceCardinality.multi);
      return switch (selection) {
        NoReference() => null,
        ManyReferences(:final keys) => [for (final key in keys) referenceKeyText(key)],
        OneReference() => fail('An array column read as one key'),
      };
    }

    Future<int> write(String column, ReferenceSelection selection) async {
      final result = await CellEditor(executor).updateCell(
        policy: policies[column]!,
        pkValues: const {'id': 1},
        oldValue: await read(column),
        newValueRaw: selection.editValue,
      );
      return result.affectedRows;
    }

    test('real foreign keys resolve to single choices, None only when nullable', () {
      expect(references.byColumn['role_key']!.allowsNone, isTrue);
      expect(references.byColumn['team_id']!.allowsNone, isFalse);
    });

    test('search is case-insensitive and takes % literally', () async {
      final source = await load('role_key');
      Future<List<String>> keys(String search) async => [
        for (final choice in await source.pager(search: search).fetchNext()) choice.keyText,
      ];
      expect(await keys('ADMIN'), ['admin']);
      expect(await keys('50%'), ['pct']);
      expect(await keys('0%'), ['pct']);
      expect(await keys('%'), ['pct']);
    });

    test('integer keys page by keyset and look up by value', () async {
      final source = await load('team_id');
      final pager = source.pager(pageSize: 2);
      final seen = <String>[];
      while (!pager.isDone) {
        seen.addAll([for (final choice in await pager.fetchNext()) choice.keyText]);
      }
      expect(seen, ['1', '2', '3', '4', '5']);
      final found = await source.lookup([2, 4]);
      expect(found['4']!.label, 'Team 4');
      expect(found.keys.toSet(), {'2', '4'});
    });

    test('one key and None write through the cell edit', () async {
      expect(await write('role_key', const OneReference('editor')), 1);
      expect(await read('role_key'), 'editor');
      expect(await write('role_key', const NoReference()), 1);
      expect(await read('role_key'), isNull);
    });

    test('a key the foreign key refuses throws', () async {
      expect(write('role_key', const OneReference('nobody')), throwsA(anything));
    });

    test('a text array takes a list, the empty array and NULL', () async {
      expect(await write('role_keys', const ManyReferences(['admin', 'editor'])), 1);
      expect(await readKeys('role_keys'), ['admin', 'editor']);
      expect(await write('role_keys', const ManyReferences([])), 1);
      expect(await readKeys('role_keys'), isEmpty);
      expect(await write('role_keys', const NoReference()), 1);
      expect(await readKeys('role_keys'), isNull);
    });

    test('an integer array takes a list of picked integer keys', () async {
      final source = await load('team_id');
      final picked = await source.pager(pageSize: 3).fetchNext();
      final selection = ManyReferences([for (final choice in picked) choice.key]);
      expect(await write('team_ids', selection), 1);
      expect(await readKeys('team_ids'), ['1', '2', '3']);
    });

    test('the order picked is the order stored', () async {
      await write('role_keys', const ManyReferences(['editor', 'admin']));
      expect(await readKeys('role_keys'), ['editor', 'admin']);
    });
  });
}
