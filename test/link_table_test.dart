// Link tables read as a multi choice on the parent row. The contract:
// * A link table's primary key is exactly two single-column foreign keys,
//   and every other column fills itself in (nullable, default, generated,
//   identity). Anything else is not a link table: a checkbox can't fill in
//   a required column of its own.
// * From the parent table, the relation's choices are the other side's
//   keys, many per row, with no None.
// * A table linking a table to itself gives one relation per column.
// * The add/remove diff compares keys by text and keeps order.

import 'package:dbscope/catalog/column_reference.dart';
import 'package:dbscope/catalog/link_table.dart';
import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/catalog/schema_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

ColumnInfo _col(String name, {bool nullable = false, String? defaultExpr}) => ColumnInfo(
  name: name,
  type: PgType.text,
  typeName: 'text',
  nullable: nullable,
  defaultExpr: defaultExpr,
  isGenerated: false,
  isIdentity: false,
);

ForeignKey _fk(String table, String fromColumn, String toTable) => ForeignKey(
  constraintName: '${table}_${fromColumn}_fkey',
  fromSchema: 'public',
  fromTable: table,
  fromColumn: fromColumn,
  toSchema: 'public',
  toTable: toTable,
  toColumn: 'key',
);

// compledo's role_permissions: two keys, plus columns with defaults.
final _rolePermissions = TableSchema(
  columns: [
    _col('role_key'),
    _col('permission_key'),
    _col('effect', defaultExpr: "'ALLOW'"),
    _col('is_own_only', defaultExpr: 'false'),
    _col('created_at', defaultExpr: 'now()'),
    _col('dev_notes', nullable: true),
  ],
  pkColumns: const ['role_key', 'permission_key'],
  indexedColumns: const {},
);

final List<ForeignKey> _rolePermissionKeys = [
  _fk('role_permissions', 'role_key', 'roles'),
  _fk('role_permissions', 'permission_key', 'permissions'),
];

List<LinkTableRelation> _relations({
  required String parent,
  required String link,
  required TableSchema schema,
  required List<ForeignKey> foreignKeys,
}) => linkTableRelations(
  parentSchema: 'public',
  parentTable: parent,
  linkSchema: 'public',
  linkTable: link,
  linkTableSchema: schema,
  foreignKeys: foreignKeys,
);

void main() {
  test('a role reaches its permissions through role_permissions', () {
    final relations = _relations(
      parent: 'roles',
      link: 'role_permissions',
      schema: _rolePermissions,
      foreignKeys: _rolePermissionKeys,
    );
    final choices = relations.single.choices;
    expect((choices.table, choices.column), ('role_permissions', 'permission_key'));
    expect((choices.targetTable, choices.targetColumn), ('permissions', 'key'));
    expect(choices.cardinality, ReferenceCardinality.multi);
    expect(choices.allowsNone, isFalse);
    expect(relations.single.toParent.fromColumn, 'role_key');
  });

  test('works from the other side too', () {
    final relations = _relations(
      parent: 'permissions',
      link: 'role_permissions',
      schema: _rolePermissions,
      foreignKeys: _rolePermissionKeys,
    );
    expect(relations.single.choices.targetTable, 'roles');
  });

  test('a table it doesn’t reach gets nothing', () {
    expect(
      _relations(
        parent: 'accounts',
        link: 'role_permissions',
        schema: _rolePermissions,
        foreignKeys: _rolePermissionKeys,
      ),
      isEmpty,
    );
  });

  test('a required column of its own means not a link table', () {
    final schema = TableSchema(
      columns: [..._rolePermissions.columns, _col('effect_required')],
      pkColumns: _rolePermissions.pkColumns,
      indexedColumns: const {},
    );
    expect(
      _relations(
        parent: 'roles',
        link: 'role_permissions',
        schema: schema,
        foreignKeys: _rolePermissionKeys,
      ),
      isEmpty,
    );
  });

  test('a primary key that isn’t exactly the two keys means not a link table', () {
    final schema = TableSchema(
      columns: [_col('id'), ..._rolePermissions.columns],
      pkColumns: const ['id'],
      indexedColumns: const {},
    );
    expect(
      _relations(
        parent: 'roles',
        link: 'role_permissions',
        schema: schema,
        foreignKeys: _rolePermissionKeys,
      ),
      isEmpty,
    );
  });

  test('a key column without a foreign key means not a link table', () {
    expect(
      _relations(
        parent: 'roles',
        link: 'role_permissions',
        schema: _rolePermissions,
        foreignKeys: [_rolePermissionKeys.first],
      ),
      isEmpty,
    );
  });

  test('a table linking roles to roles gives one relation per column', () {
    final schema = TableSchema(
      columns: [_col('role_key'), _col('included_role_key')],
      pkColumns: const ['role_key', 'included_role_key'],
      indexedColumns: const {},
    );
    final relations = _relations(
      parent: 'roles',
      link: 'role_inclusions',
      schema: schema,
      foreignKeys: [
        _fk('role_inclusions', 'role_key', 'roles'),
        _fk('role_inclusions', 'included_role_key', 'roles'),
      ],
    );
    expect([for (final r in relations) r.choices.column], ['included_role_key', 'role_key']);
  });

  test('diffLinkKeys lists what to add and remove, by key text, in order', () {
    final diff = diffLinkKeys(['a', 'b', 3], ['c', 'b', '3', 'd']);
    expect(diff.add, ['c', 'd']);
    expect(diff.remove, ['a']);
  });
}
