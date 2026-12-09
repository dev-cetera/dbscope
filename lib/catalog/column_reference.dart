// Which columns of a table name rows of another table, so editing one can
// offer a list of that table's rows instead of a bare text box.
//
// - A single-column foreign key (real, or virtual from a metadata `link`
//   row) is a single choice.
// - An array column with a metadata `link` row (`to: schema.table.column`)
//   is a multi choice: Postgres has no foreign keys on array elements, so
//   the metadata link is how dbscope knows which table the elements name.
//   `SchemaCatalog.listForeignKeys` already turns such a link into a
//   virtual foreign key; the array type is what makes it multi.
// - Composite foreign keys get no choice list (one cell can't pick a
//   multi-column key), the same rule the grid's link overlay follows.
//
// Pure: no database access. The choices themselves are read by
// `ReferenceChoiceSource` (`lib/query/reference_choices.dart`).

import 'pg_type.dart';
import 'schema_catalog.dart';

/// How many rows of the target table one cell names.
enum ReferenceCardinality {
  /// A plain column holding one key.
  single,

  /// An array column holding a list of keys.
  multi,
}

/// A column whose value names a row (or rows) of another table.
class ColumnReference {
  const ColumnReference({
    required this.schema,
    required this.table,
    required this.column,
    required this.targetSchema,
    required this.targetTable,
    required this.targetColumn,
    required this.cardinality,
    required this.allowsNone,
    required this.isVirtual,
  });

  final String schema;
  final String table;
  final String column;
  final String targetSchema;
  final String targetTable;

  /// The target's key column: the one the foreign key points at.
  final String targetColumn;
  final ReferenceCardinality cardinality;

  /// The column is nullable, so "None" (SQL NULL) may be offered.
  final bool allowsNone;

  /// Declared by schema metadata rather than a real constraint, so the
  /// database won't check that a chosen key exists.
  final bool isVirtual;
}

/// The references of one table, by column name.
class TableReferences {
  const TableReferences({required this.byColumn, required this.ambiguousColumns});

  final Map<String, ColumnReference> byColumn;

  /// Columns with foreign keys to more than one target. They get no
  /// choice list: picking from one target would hide the other.
  final Set<String> ambiguousColumns;

  static const empty = TableReferences(byColumn: {}, ambiguousColumns: {});
}

/// The references from [schema].[table], whose visible [columns] are
/// given, found in [foreignKeys] (the catalog's list, which already holds
/// the virtual foreign keys from metadata `link` rows).
TableReferences resolveColumnReferences({
  required String schema,
  required String table,
  required List<ColumnInfo> columns,
  required List<ForeignKey> foreignKeys,
}) {
  final byConstraint = <String, List<ForeignKey>>{};
  for (final foreignKey in foreignKeys) {
    if (foreignKey.fromSchema != schema || foreignKey.fromTable != table) continue;
    byConstraint.putIfAbsent(foreignKey.constraintKey, () => []).add(foreignKey);
  }
  final columnsByName = {for (final column in columns) column.name: column};
  final candidates = <String, List<ForeignKey>>{};
  for (final group in byConstraint.values) {
    if (group.length != 1) continue;
    final foreignKey = group.single;
    if (!columnsByName.containsKey(foreignKey.fromColumn)) continue;
    candidates.putIfAbsent(foreignKey.fromColumn, () => []).add(foreignKey);
  }

  final byColumn = <String, ColumnReference>{};
  final ambiguous = <String>{};
  for (final entry in candidates.entries) {
    final targets = {
      for (final foreignKey in entry.value)
        (foreignKey.toSchema, foreignKey.toTable, foreignKey.toColumn),
    };
    if (targets.length > 1) {
      ambiguous.add(entry.key);
      continue;
    }
    // A real constraint and a metadata link naming the same target are one
    // reference; it is checked by the database if either is real.
    final isVirtual = entry.value.every((foreignKey) => foreignKey.isVirtual);
    final foreignKey = entry.value.first;
    final column = columnsByName[entry.key]!;
    byColumn[entry.key] = ColumnReference(
      schema: schema,
      table: table,
      column: column.name,
      targetSchema: foreignKey.toSchema,
      targetTable: foreignKey.toTable,
      targetColumn: foreignKey.toColumn,
      cardinality: column.type == PgType.array
          ? ReferenceCardinality.multi
          : ReferenceCardinality.single,
      allowsNone: column.nullable,
      isVirtual: isVirtual,
    );
  }
  return TableReferences(byColumn: byColumn, ambiguousColumns: ambiguous);
}

/// What a choice shows next to its key.
sealed class ChoiceLabel {
  const ChoiceLabel();

  /// The target columns the label reads.
  List<String> get columns;
}

/// One text column of the target row (`name`, `title`, `label`, `key`).
final class ChoiceLabelColumn extends ChoiceLabel {
  const ChoiceLabelColumn(this.column);
  final String column;

  @override
  List<String> get columns => [column];
}

/// The target table's metadata `display.rowLabel` (`"{name} ({status})"`).
final class ChoiceLabelTemplate extends ChoiceLabel {
  const ChoiceLabelTemplate(this.template, this.columns);
  final String template;

  @override
  final List<String> columns;
}

/// The key alone: the target has no obvious text column.
final class NoChoiceLabel extends ChoiceLabel {
  const NoChoiceLabel();

  @override
  List<String> get columns => const [];
}

/// The column names, in order of preference, that make an obvious label.
const kChoiceLabelColumnNames = ['name', 'title', 'label', 'key'];

/// Types a label column may have: text a person reads.
const Set<PgType> _kLabelTypes = {PgType.text, PgType.varchar, PgType.name};

/// The label for choices from a target table whose visible columns are
/// [targetColumns] and whose key column is [keyColumn].
///
/// 1. The target's metadata `display.rowLabel`, when it names at least one
///    visible column. (A template naming only hidden columns has nothing to
///    show; the next rule applies.)
/// 2. The first of [kChoiceLabelColumnNames] that is a visible, unmasked
///    text column other than the key.
/// 3. No label: the key alone.
ChoiceLabel chooseChoiceLabel({
  required List<ColumnInfo> targetColumns,
  required String keyColumn,
  String? rowLabelTemplate,
}) {
  final byName = {for (final column in targetColumns) column.name: column};
  final template = rowLabelTemplate?.trim();
  if (template != null && template.isNotEmpty) {
    final named = [
      for (final match in RegExp(r'\{([A-Za-z0-9_]+)\}').allMatches(template)) match.group(1)!,
    ];
    final visible = [
      for (final name in {...named})
        if (byName.containsKey(name)) name,
    ];
    if (visible.isNotEmpty) return ChoiceLabelTemplate(template, visible);
  }
  for (final candidate in kChoiceLabelColumnNames) {
    for (final column in targetColumns) {
      if (column.name.toLowerCase() != candidate) continue;
      if (column.name == keyColumn || column.isMasked) continue;
      if (!_kLabelTypes.contains(column.type)) continue;
      return ChoiceLabelColumn(column.name);
    }
  }
  return const NoChoiceLabel();
}

/// Key column types a choice list can offer: the driver hands these back
/// as text or whole numbers, so a key's text is the database's own. A key
/// of any other type (a date comes back as a Dart DateTime) has no text
/// form that reliably round-trips through an edit. `unknown` is mostly
/// enums and other types the driver returns as their text.
bool isPickableKeyType(PgType type) => switch (type) {
  PgType.text ||
  PgType.varchar ||
  PgType.name ||
  PgType.int2 ||
  PgType.int4 ||
  PgType.int8 ||
  PgType.numeric ||
  PgType.uuid ||
  PgType.unknown => true,
  PgType.real ||
  PgType.doublePrecision ||
  PgType.bool_ ||
  PgType.date ||
  PgType.time ||
  PgType.timestamp ||
  PgType.timestamptz ||
  PgType.interval ||
  PgType.json ||
  PgType.jsonb ||
  PgType.bytea ||
  PgType.array => false,
};

/// The text of a key as the database writes it. Keys come back from the
/// driver as text or whole numbers (`isPickableKeyType`), so Dart's text
/// for them is the database's.
String referenceKeyText(Object key) => key is String ? key : key.toString();
