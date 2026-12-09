// Link tables: a table whose rows only join two others (`role_permissions`
// joins `roles` and `permissions`). On a parent row, a link table reads as
// a multi choice of the other side's rows; adding a choice inserts a link
// row and removing one deletes it.
//
// A table counts as a link table only when that is all it can mean:
// - its primary key is exactly two columns,
// - each is a single-column foreign key,
// - and every other column fills itself in (nullable, a default,
//   generated or identity), so a link row can be made from the two keys.
// A link table with a required column of its own (an `effect` with no
// default, say) is not offered: a checkbox can't fill that column in.
//
// Pure: no database access.

import 'column_reference.dart';
import 'schema_catalog.dart';

/// One way a parent row reaches other rows through a link table.
class LinkTableRelation {
  const LinkTableRelation({required this.toParent, required this.toOther});

  /// The link table's foreign key to the parent row's table.
  final ForeignKey toParent;

  /// The link table's foreign key to the table whose rows are chosen.
  final ForeignKey toOther;

  String get linkSchema => toParent.fromSchema;
  String get linkTable => toParent.fromTable;

  /// The choices this relation offers: the other side's keys, many per
  /// parent row. None (NULL) never applies: no rows is an empty set.
  ColumnReference get choices => ColumnReference(
    schema: linkSchema,
    table: linkTable,
    column: toOther.fromColumn,
    targetSchema: toOther.toSchema,
    targetTable: toOther.toTable,
    targetColumn: toOther.toColumn,
    cardinality: ReferenceCardinality.multi,
    allowsNone: false,
    isVirtual: toOther.isVirtual,
  );
}

/// The relations through the link table [linkSchema].[linkTable] (described
/// by [linkTableSchema]) that start at [parentSchema].[parentTable]. Empty
/// when the table is not a link table or doesn't reach the parent.
///
/// A link table joining a table to itself (`role_inclusions`: a role and
/// the role it includes) gives two relations, one from each column.
List<LinkTableRelation> linkTableRelations({
  required String parentSchema,
  required String parentTable,
  required String linkSchema,
  required String linkTable,
  required TableSchema linkTableSchema,
  required List<ForeignKey> foreignKeys,
}) {
  final pk = linkTableSchema.pkColumns;
  if (pk.length != 2 || pk[0] == pk[1]) return const [];
  final byConstraint = <String, List<ForeignKey>>{};
  for (final foreignKey in foreignKeys) {
    if (foreignKey.fromSchema != linkSchema || foreignKey.fromTable != linkTable) continue;
    byConstraint.putIfAbsent(foreignKey.constraintKey, () => []).add(foreignKey);
  }
  ForeignKey? singleKeyFrom(String column) {
    final matches = [
      for (final group in byConstraint.values)
        if (group.length == 1 && group.single.fromColumn == column) group.single,
    ];
    final targets = {
      for (final foreignKey in matches)
        (foreignKey.toSchema, foreignKey.toTable, foreignKey.toColumn),
    };
    return targets.length == 1 ? matches.first : null;
  }

  final first = singleKeyFrom(pk[0]);
  final second = singleKeyFrom(pk[1]);
  if (first == null || second == null) return const [];
  for (final column in linkTableSchema.columns) {
    if (pk.contains(column.name)) continue;
    final fillsItself =
        column.nullable || column.defaultExpr != null || column.isGenerated || column.isIdentity;
    if (!fillsItself) return const [];
  }
  bool reachesParent(ForeignKey foreignKey) =>
      foreignKey.toSchema == parentSchema && foreignKey.toTable == parentTable;
  return [
    if (reachesParent(first)) LinkTableRelation(toParent: first, toOther: second),
    if (reachesParent(second)) LinkTableRelation(toParent: second, toOther: first),
  ];
}

/// The link rows to add and remove to go from `before` to `after` (key
/// lists of the other side), compared by key text. Order is kept: `add`
/// follows `after`, `remove` follows `before`.
({List<Object> add, List<Object> remove}) diffLinkKeys(List<Object> before, List<Object> after) {
  final beforeTexts = {for (final key in before) referenceKeyText(key)};
  final afterTexts = {for (final key in after) referenceKeyText(key)};
  return (
    add: [
      for (final key in after)
        if (!beforeTexts.contains(referenceKeyText(key))) key,
    ],
    remove: [
      for (final key in before)
        if (!afterTexts.contains(referenceKeyText(key))) key,
    ],
  );
}
