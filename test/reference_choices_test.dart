// The rows a reference picker offers, read from a real (SQLite) database.
// The contract:
// * Choices are the target's keys in key order, with the chosen label,
//   paged (never the whole table) until the last page.
// * Search matches the key or the label anywhere, any case; `%` and `_`
//   in what was typed are plain characters.
// * The profile's tenant filter applies, and soft-deleted rows are left
//   out of the list; looking up a cell's current keys still finds a
//   soft-deleted row so it keeps its label.
// * A key with no row is absent from the lookup, not invented.
// * On Postgres the search is ILIKE with an explicit escape character.

import 'dart:io';

import 'package:dbscope/catalog/column_reference.dart';
import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/catalog/schema_catalog.dart';
import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/executor.dart';
import 'package:dbscope/query/reference_choices.dart';
import 'package:dbscope_sqlite_plugin/dbscope_sqlite_plugin.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_executor.dart';

ColumnReference _reference({String table = 'roles', String column = 'key'}) => ColumnReference(
  schema: 'main',
  table: 'grants',
  column: 'role_key',
  targetSchema: 'main',
  targetTable: table,
  targetColumn: column,
  cardinality: ReferenceCardinality.single,
  allowsNone: true,
  isVirtual: false,
);

Future<ReferenceChoiceSource> _load(
  DbExecutor executor, {
  ColumnReference? reference,
  ConnectionProfile? profile,
}) async {
  final load = await ReferenceChoiceSource.load(
    conn: executor,
    reference: reference ?? _reference(),
    profile: profile,
  );
  return switch (load) {
    ReferenceChoicesAvailable(:final source) => source,
    ReferenceChoicesUnavailable(:final reason) => fail('No picker: $reason'),
  };
}

Future<List<ReferenceChoice>> _all(ReferenceChoicePager pager) async {
  final out = <ReferenceChoice>[];
  while (!pager.isDone) {
    out.addAll(await pager.fetchNext());
  }
  return out;
}

void main() {
  late DbExecutor executor;

  setUp(() async {
    final dir = Directory.systemTemp.createTempSync('dbscope_choices_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/choices.db';
    File(path).createSync();
    final opened = await const SqliteKindPlugin().open(
      ConnectionProfile(kind: kSqliteKind, name: 'choices', extra: {'path': path}),
    );
    executor = opened.executor;
    await executor.execute(
      'CREATE TABLE roles (key TEXT PRIMARY KEY, name TEXT, description TEXT NOT NULL, '
      'account_id INTEGER, deleted_at TEXT)',
    );
    await executor.execute(
      'CREATE TABLE grants (id INTEGER PRIMARY KEY, role_key TEXT REFERENCES roles(key))',
    );
  });
  tearDown(() => executor.close());

  Future<void> insertRole(String key, String name, {int account = 1, bool deleted = false}) =>
      executor.execute(
        r'INSERT INTO roles (key, name, description, account_id, deleted_at) VALUES ($1, $2, $3, $4, $5)',
        positional: [key, name, 'about $key', account, if (deleted) '2026-01-01' else null],
      );

  test('the catalog’s foreign key resolves to a single choice', () async {
    final columns = await SchemaCatalog(executor).listColumns('main', 'grants');
    final refs = resolveColumnReferences(
      schema: 'main',
      table: 'grants',
      columns: columns,
      foreignKeys: await SchemaCatalog(executor).listForeignKeys(),
    );
    final ref = refs.byColumn['role_key']!;
    expect((ref.targetTable, ref.targetColumn), ('roles', 'key'));
    expect(ref.cardinality, ReferenceCardinality.single);
    expect(ref.allowsNone, isTrue);
  });

  test('lists keys in order with their name as the label', () async {
    await insertRole('editor', 'Editor');
    await insertRole('admin', 'Admin');
    final source = await _load(executor);
    expect(source.label, isA<ChoiceLabelColumn>());
    final choices = await _all(source.pager());
    expect(
      [for (final c in choices) (c.keyText, c.label)],
      [
        ('admin', 'Admin'),
        ('editor', 'Editor'),
      ],
    );
  });

  test('pages through a big table a page at a time', () async {
    for (var i = 0; i < 7; i++) {
      await insertRole('role_$i', 'Role $i');
    }
    final pager = (await _load(executor)).pager(pageSize: 3);
    final first = await pager.fetchNext();
    expect([for (final c in first) c.keyText], ['role_0', 'role_1', 'role_2']);
    expect(pager.isDone, isFalse);
    final rest = await _all(pager);
    expect([for (final c in rest) c.keyText], ['role_3', 'role_4', 'role_5', 'role_6']);
    expect(pager.isDone, isTrue);
  });

  test('search matches the key or the label, any case', () async {
    await insertRole('admin', 'Administrator');
    await insertRole('viewer', 'Read only');
    await insertRole('editor', 'Writer');
    final source = await _load(executor);
    expect([for (final c in await _all(source.pager(search: 'ADMIN'))) c.keyText], ['admin']);
    expect([for (final c in await _all(source.pager(search: 'read'))) c.keyText], ['viewer']);
  });

  test('wildcards in the search are plain characters', () async {
    await insertRole('a_b', 'under');
    await insertRole('axb', 'plain');
    await insertRole('100%', 'percent');
    await insertRole('1000', 'number');
    final source = await _load(executor);
    expect([for (final c in await _all(source.pager(search: 'a_b'))) c.keyText], ['a_b']);
    expect([for (final c in await _all(source.pager(search: '0%'))) c.keyText], ['100%']);
  });

  test('a target with no obvious text column shows the key alone', () async {
    await executor.execute('CREATE TABLE codes (code TEXT PRIMARY KEY, weight INTEGER)');
    await executor.execute(r"INSERT INTO codes VALUES ('x1', 3)");
    final source = await _load(
      executor,
      reference: _reference(table: 'codes', column: 'code'),
    );
    final choices = await _all(source.pager());
    expect(choices.single.keyText, 'x1');
    expect(choices.single.label, isNull);
  });

  test('the tenant filter applies and soft-deleted rows are left out', () async {
    await insertRole('mine', 'Mine');
    await insertRole('theirs', 'Theirs', account: 2);
    await insertRole('gone', 'Gone', deleted: true);
    final profile = ConnectionProfile(
      id: 'p',
      name: 'p',
      kind: kSqliteKind,
      tenantFilter: const TenantFilter(column: 'account_id', value: 1),
      tableOverrides: const {'main.roles': TableOverrides(softDeleteColumn: 'deleted_at')},
    );
    final source = await _load(executor, profile: profile);
    expect([for (final c in await _all(source.pager())) c.keyText], ['mine']);
  });

  test('lookup labels a cell’s keys, soft-deleted rows included, missing keys absent', () async {
    await insertRole('admin', 'Admin');
    await insertRole('gone', 'Gone', deleted: true);
    final profile = ConnectionProfile(
      id: 'p',
      name: 'p',
      kind: kSqliteKind,
      tableOverrides: const {'main.roles': TableOverrides(softDeleteColumn: 'deleted_at')},
    );
    final source = await _load(executor, profile: profile);
    final found = await source.lookup(['admin', 'gone', 'nobody']);
    expect(found.keys.toSet(), {'admin', 'gone'});
    expect(found['gone']!.label, 'Gone');
  });

  test('lookup refuses more keys than it reads at once', () async {
    final source = await _load(executor);
    expect(
      () => source.lookup([for (var i = 0; i <= ReferenceChoiceSource.maxLookupKeys; i++) 'k$i']),
      throwsArgumentError,
    );
  });

  test('a key column the viewer can’t see gives no picker', () async {
    final load = await ReferenceChoiceSource.load(
      conn: executor,
      reference: _reference(column: 'missing'),
      profile: null,
    );
    expect(load, isA<ReferenceChoicesUnavailable>());
  });

  test('on Postgres the search is ILIKE with an explicit escape', () async {
    final fake = FakeDbExecutor();
    ColumnInfo col(String name, PgType type) => ColumnInfo(
      name: name,
      type: type,
      typeName: type.name,
      nullable: false,
      defaultExpr: null,
      isGenerated: false,
      isIdentity: false,
    );
    final source = ReferenceChoiceSource(
      conn: fake,
      reference: _reference(),
      keyColumn: col('id', PgType.uuid),
      label: const ChoiceLabelColumn('name'),
      labelColumns: [col('name', PgType.text)],
      profile: null,
      targetColumnNames: const {'id', 'name'},
      metaSoftDelete: null,
    );
    await source.pager(search: '50%').fetchNext();
    final call = fake.calls.single;
    expect(
      call.sql,
      contains(
        r'''"id" IS NOT NULL AND (CAST("id" AS text) ILIKE $1 ESCAPE '\' OR CAST("name" AS text) ILIKE $2 ESCAPE '\')''',
      ),
    );
    expect(call.positional, [r'%50\%%', r'%50\%%']);
  });

  test('escapeLikePattern escapes the escape character first', () {
    expect(escapeLikePattern(r'a\%_'), r'a\\\%\_');
  });
}
