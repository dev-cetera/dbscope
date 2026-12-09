// Contract: the database login's own privileges decide what the grid may do,
// on any Postgres connection (direct, Cloud SQL, pg-proxy, hosted plugins).
//
// - The sidebar lists only tables the login can SELECT: the catalog's
//   table query filters on has_table_privilege(..., 'SELECT'), matching the
//   way metadata access control hides tables (hidden, not greyed).
// - SchemaCatalog.tablePrivileges asks Postgres for SELECT / INSERT /
//   UPDATE / DELETE on the quoted relation; SQLite has no privileges and
//   reports everything allowed without a query.
// - No UPDATE: every column's EditPolicy is read-only with a plain reason.
// - No INSERT / no DELETE: TableWriteRules refuses with a plain reason; a
//   soft delete is an UPDATE, so it needs UPDATE rather than DELETE.
// - TablePrivileges.notice is the grid banner: null with every write
//   privilege, one line naming what's missing otherwise.

import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/catalog/schema_catalog.dart';
import 'package:dbscope/catalog/table_privileges.dart';
import 'package:dbscope/db/edit_policies.dart';
import 'package:dbscope/db/sqlite_kind.dart';
import 'package:dbscope/db/write_rules.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_executor.dart';

const _readOnlyLogin = TablePrivileges(
  select: true,
  insert: false,
  update: false,
  delete: false,
);

const _columns = [
  ColumnInfo(
    name: 'id',
    type: PgType.int8,
    typeName: 'int8',
    nullable: false,
    defaultExpr: null,
    isGenerated: false,
    isIdentity: false,
  ),
  ColumnInfo(
    name: 'name',
    type: PgType.text,
    typeName: 'text',
    nullable: true,
    defaultExpr: null,
    isGenerated: false,
    isIdentity: false,
  ),
  ColumnInfo(
    name: 'deleted_at',
    type: PgType.timestamptz,
    typeName: 'timestamptz',
    nullable: true,
    defaultExpr: null,
    isGenerated: false,
    isIdentity: false,
  ),
];

void main() {
  group('catalog', () {
    test('lists only tables the login can SELECT', () async {
      final executor = FakeDbExecutor(kind: 'postgres');
      await SchemaCatalog(executor).listTables('public');
      expect(
        executor.calls.single.sql,
        contains("has_table_privilege(format('%I.%I', t.table_schema, t.table_name), 'SELECT')"),
      );
    });

    test('reads the four privileges for the quoted relation', () async {
      final executor = FakeDbExecutor(kind: 'postgres')..enqueueRow([true, false, true, false]);
      final privileges = await SchemaCatalog(executor).tablePrivileges('Sales', 'order items');
      expect(executor.calls.single.named, {'relation': '"Sales"."order items"'});
      expect(privileges.select, isTrue);
      expect(privileges.insert, isFalse);
      expect(privileges.update, isTrue);
      expect(privileges.delete, isFalse);
    });

    test('SQLite reports every privilege without a query', () async {
      final executor = FakeDbExecutor(kind: kSqliteKind);
      final privileges = await SchemaCatalog(executor).tablePrivileges('main', 'items');
      expect(executor.calls, isEmpty);
      expect(privileges.update && privileges.insert && privileges.delete, isTrue);
    });
  });

  group('edit policies', () {
    test('no UPDATE makes every column read-only with a reason', () {
      final policies = buildEditPolicies(
        conn: FakeDbExecutor(),
        schema: 'public',
        table: 'items',
        columns: _columns,
        pkColumns: const ['id'],
        privileges: _readOnlyLogin,
      );
      for (final policy in policies) {
        expect(policy.readOnly, isTrue, reason: policy.column);
        expect(policy.readOnlyReason, contains('no UPDATE privilege'));
      }
    });

    test('UPDATE leaves ordinary columns editable', () {
      final policies = buildEditPolicies(
        conn: FakeDbExecutor(),
        schema: 'public',
        table: 'items',
        columns: _columns,
        pkColumns: const ['id'],
        privileges: TablePrivileges.all,
      );
      final name = policies.firstWhere((policy) => policy.column == 'name');
      expect(name.readOnly, isFalse);
      expect(name.readOnlyReason, isNull);
    });
  });

  group('write rules', () {
    TableWriteRules rulesFor(TablePrivileges privileges, {String? softDeleteColumn}) =>
        writeRulesFor(
          FakeDbExecutor(),
          schema: 'public',
          table: 'items',
          columns: _columns,
          pkColumns: const ['id'],
          privileges: privileges,
        ).withSoftDeleteColumn(softDeleteColumn);

    test('no INSERT refuses inserts', () {
      expect(
        rulesFor(_readOnlyLogin).whyNoInsert(pkColumns: const ['id']),
        contains('no INSERT privilege'),
      );
    });

    test('no DELETE refuses hard deletes', () {
      expect(
        rulesFor(_readOnlyLogin).whyNoDelete(pkColumns: const ['id'], pkValues: const {'id': 1}),
        contains('no DELETE privilege'),
      );
    });

    test('a soft delete needs UPDATE, not DELETE', () {
      const updateOnly = TablePrivileges(select: true, insert: false, update: true, delete: false);
      expect(
        rulesFor(updateOnly, softDeleteColumn: 'deleted_at').whyNoDelete(
          pkColumns: const ['id'],
          pkValues: const {'id': 1},
        ),
        isNull,
      );
      expect(
        rulesFor(_readOnlyLogin, softDeleteColumn: 'deleted_at').whyNoDelete(
          pkColumns: const ['id'],
          pkValues: const {'id': 1},
        ),
        contains('no UPDATE privilege'),
      );
    });

    test('every privilege allows inserts and deletes', () {
      final rules = rulesFor(TablePrivileges.all);
      expect(rules.whyNoInsert(pkColumns: const ['id']), isNull);
      expect(rules.whyNoDelete(pkColumns: const ['id'], pkValues: const {'id': 1}), isNull);
    });
  });

  group('banner notice', () {
    test('null with every write privilege', () {
      expect(TablePrivileges.all.notice, isNull);
    });

    test('names a read-only login plainly', () {
      expect(
        _readOnlyLogin.notice,
        startsWith('Read-only: your database login can only read this table'),
      );
    });

    test('names the missing privileges', () {
      const noDelete = TablePrivileges(select: true, insert: true, update: true, delete: false);
      const noInsertOrDelete = TablePrivileges(
        select: true,
        insert: false,
        update: true,
        delete: false,
      );
      expect(noDelete.notice, 'Your database login has no DELETE privilege on this table.');
      expect(
        noInsertOrDelete.notice,
        'Your database login has no INSERT or DELETE privilege on this table.',
      );
    });
  });
}

extension on TableWriteRules {
  /// The soft-delete column normally comes from metadata or the profile;
  /// tests set it directly.
  TableWriteRules withSoftDeleteColumn(String? column) => TableWriteRules(
    privileges: privileges,
    access: access,
    softDeleteColumn: column,
    deleteRefusal: deleteRefusal,
    hardDeleteRefusal: hardDeleteRefusal,
    returningList: returningList,
  );
}
