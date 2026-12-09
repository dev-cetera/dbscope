// The rows a reference picker offers: the target table's keys with their
// labels, searched and paged, never the whole table.
//
// Reads go through the same choke points as the grid: the access-filtered
// catalog (columns at `none` are gone, masked ones are never searched or
// shown), `KeysetPager` (keyset pages on the key column) and
// `composeBaseWhere` (the profile's tenant filter; soft-deleted rows are
// left out of the list but still labelled when a cell already names one).

import '../catalog/column_reference.dart';
import '../catalog/schema_catalog.dart';
import '../connection/profile.dart';
import '../db/executor.dart';
import '../meta/masked_value.dart';
import '../meta/meta_cache.dart';
import '../meta/value_format.dart';
import '../util/sql_quote.dart';
import 'cancel_token.dart';
import 'pager.dart';
import 'runner.dart';

/// One row a picker offers.
class ReferenceChoice {
  const ReferenceChoice({required this.key, required this.label});

  /// The target's key value, as the driver read it.
  final Object key;

  /// The readable label, or null when the target has none (or it is empty
  /// for this row).
  final String? label;

  String get keyText => referenceKeyText(key);
}

/// Whether a picker can be offered for a reference.
sealed class ReferenceChoicesLoad {
  const ReferenceChoicesLoad();
}

final class ReferenceChoicesAvailable extends ReferenceChoicesLoad {
  const ReferenceChoicesAvailable(this.source);
  final ReferenceChoiceSource source;
}

/// No picker; the cell keeps its plain editor. [reason] says why.
final class ReferenceChoicesUnavailable extends ReferenceChoicesLoad {
  const ReferenceChoicesUnavailable(this.reason);
  final String reason;
}

/// Reads choices for one [ColumnReference].
class ReferenceChoiceSource {
  ReferenceChoiceSource({
    required this.conn,
    required this.reference,
    required this.keyColumn,
    required this.label,
    required this.labelColumns,
    required this.profile,
    required this.targetColumnNames,
    required this.metaSoftDelete,
  });

  final DbExecutor conn;
  final ColumnReference reference;
  final ColumnInfo keyColumn;
  final ChoiceLabel label;

  /// The columns [label] reads, as the catalog describes them.
  final List<ColumnInfo> labelColumns;
  final ConnectionProfile? profile;

  /// The target's real column names (unfiltered), for the tenant and
  /// soft-delete filters.
  final Set<String> targetColumnNames;
  final String? metaSoftDelete;

  /// Rows per page.
  static const pageSize = 50;

  /// Most keys [lookup] reads at once.
  static const maxLookupKeys = 500;

  /// Reads the target table's columns and decides the label.
  static Future<ReferenceChoicesLoad> load({
    required DbExecutor conn,
    required ColumnReference reference,
    required ConnectionProfile? profile,
  }) async {
    final schema = reference.targetSchema;
    final table = reference.targetTable;
    final results = await Future.wait([
      SchemaCatalog(conn).listColumns(schema, table),
      SchemaCatalog.unfiltered(conn).listColumns(schema, table),
    ]);
    final columns = results[0];
    final keyColumn = [
      for (final column in columns)
        if (column.name == reference.targetColumn) column,
    ].firstOrNull;
    if (keyColumn == null) {
      return ReferenceChoicesUnavailable(
        'You can’t see $schema.$table.${reference.targetColumn}, so its values can’t be listed.',
      );
    }
    if (keyColumn.isMasked) {
      return ReferenceChoicesUnavailable(
        '$schema.$table.${reference.targetColumn} is masked for you, so its values can’t be listed.',
      );
    }
    if (!isPickableKeyType(keyColumn.type)) {
      return ReferenceChoicesUnavailable(
        '$schema.$table.${reference.targetColumn} is ${keyColumn.typeName}, which can’t be picked from a list.',
      );
    }
    final index = MetadataCache.instance.snapshotForExecutor(conn)?.index;
    final label = chooseChoiceLabel(
      targetColumns: columns,
      keyColumn: keyColumn.name,
      rowLabelTemplate: index?.displayTable(schema, table).rowLabel,
    );
    final byName = {for (final column in columns) column.name: column};
    return ReferenceChoicesAvailable(
      ReferenceChoiceSource(
        conn: conn,
        reference: reference,
        keyColumn: keyColumn,
        label: label,
        labelColumns: [
          for (final name in label.columns)
            if (name != keyColumn.name) byName[name]!,
        ],
        profile: profile,
        targetColumnNames: {for (final column in results[1]) column.name},
        metaSoftDelete: index?.policyTable(schema, table).softDelete,
      ),
    );
  }

  /// The key first, then the label's columns.
  List<ColumnInfo> get _selectColumns => [keyColumn, ...labelColumns];

  /// Pages of choices whose key or label contains [search] (any case);
  /// every choice when [search] is blank. Ordered by key.
  ReferenceChoicePager pager({String search = '', int pageSize = ReferenceChoiceSource.pageSize}) {
    final params = <Object?>[];
    final key = quoteIdent(keyColumn.name);
    final parts = ['$key IS NOT NULL'];
    final needle = search.trim();
    if (needle.isNotEmpty) {
      final pattern = '%${escapeLikePattern(needle)}%';
      final like = conn.dialect == SqlDialect.sqlite ? 'LIKE' : 'ILIKE';
      final textType = conn.dialect == SqlDialect.sqlite ? 'TEXT' : 'text';
      final searched = [
        for (final column in _selectColumns)
          if (!column.isMasked) column,
      ];
      final matches = <String>[];
      for (final column in searched) {
        params.add(pattern);
        matches.add(
          "CAST(${quoteIdent(column.name)} AS $textType) $like \$${params.length} ESCAPE '\\'",
        );
      }
      parts.add('(${matches.join(' OR ')})');
    }
    final composed = composeBaseWhere(
      profile: profile,
      metaSoftDelete: metaSoftDelete,
      defaultFilter: null,
      schema: reference.targetSchema,
      table: reference.targetTable,
      tableColumnNames: targetColumnNames,
      showDeleted: false,
      callerWhere: parts.join(' AND '),
      callerParams: params,
    );
    return ReferenceChoicePager._(
      this,
      KeysetPager(
        conn: conn,
        schema: reference.targetSchema,
        table: reference.targetTable,
        columns: _selectColumns,
        pkColumns: [keyColumn.name],
        pageSize: pageSize,
        baseWhere: composed.where,
        baseWhereParams: composed.params,
        explicitColumns: true,
      ),
    );
  }

  /// The choices for [keys] (a cell's current value), by key text. A key
  /// with no row (deleted, or a virtual reference nothing checks) is
  /// absent from the map. Soft-deleted rows are still found, so a cell
  /// naming one shows its label.
  ///
  /// Throws [ArgumentError] for more than [maxLookupKeys] keys.
  Future<Map<String, ReferenceChoice>> lookup(
    Iterable<Object> keys, {
    CancelToken? cancelToken,
  }) async {
    final distinct = {for (final key in keys) referenceKeyText(key): key};
    if (distinct.isEmpty) return const {};
    if (distinct.length > maxLookupKeys) {
      throw ArgumentError('lookup reads at most $maxLookupKeys keys, got ${distinct.length}.');
    }
    final params = <Object?>[];
    final placeholders = <String>[];
    for (final key in distinct.values) {
      params.add(key);
      placeholders.add('\$${params.length}');
    }
    final composed = composeBaseWhere(
      profile: profile,
      metaSoftDelete: metaSoftDelete,
      defaultFilter: null,
      schema: reference.targetSchema,
      table: reference.targetTable,
      tableColumnNames: targetColumnNames,
      showDeleted: true,
      callerWhere: '${quoteIdent(keyColumn.name)} IN (${placeholders.join(', ')})',
      callerParams: params,
    );
    final selectList = [
      for (final column in _selectColumns)
        if (column.isMasked) 'NULL AS ${quoteIdent(column.name)}' else quoteIdent(column.name),
    ].join(', ');
    final result = await conn.execute(
      'SELECT $selectList FROM ${quoteQualified(reference.targetSchema, reference.targetTable)} '
      'WHERE ${composed.where}',
      positional: composed.params,
      cancelToken: cancelToken,
    );
    final choices = [for (final row in result.rows) _choiceOf(row)];
    return {for (final choice in choices) choice.keyText: choice};
  }

  ReferenceChoice _choiceOf(List<Object?> row) {
    final key = row[0];
    if (key == null) {
      throw StateError('A choice row from ${reference.targetTable} has a NULL key.');
    }
    final values = {
      for (var i = 0; i < _selectColumns.length; i++)
        _selectColumns[i].name: _selectColumns[i].isMasked ? MaskedValue.instance : row[i],
    };
    final text = switch (label) {
      ChoiceLabelColumn(:final column) => values[column]?.toString(),
      ChoiceLabelTemplate(:final template) => renderRowLabel(template, values),
      NoChoiceLabel() => null,
    };
    return ReferenceChoice(key: key, label: text == null || text.isEmpty ? null : text);
  }
}

/// Pages through one search's choices. Not safe for concurrent
/// [fetchNext] calls (the cursor is shared), like [KeysetPager].
class ReferenceChoicePager {
  ReferenceChoicePager._(this._source, this._pager);

  final ReferenceChoiceSource _source;
  final KeysetPager _pager;

  bool get isDone => _pager.isDone;

  /// The next page; empty once [isDone].
  Future<List<ReferenceChoice>> fetchNext({CancelToken? cancelToken}) async {
    final page = await _pager.fetchNext(cancelToken: cancelToken);
    return [for (final row in page.rows) _source._choiceOf(row)];
  }
}

/// [text] with LIKE's wildcards (`%`, `_`) and the escape character (`\`)
/// escaped, for a pattern used with `ESCAPE '\'`.
String escapeLikePattern(String text) =>
    text.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
