// The `.db` export of a query result (the query tab's `.db` button).

import 'dart:io';

import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/grid/data_grid.dart';
import 'package:dbscope/grid/export_names.dart';
import 'package:dbscope/util/sql_quote.dart';
import 'package:file_selector/file_selector.dart';
import 'package:sqlite3/sqlite3.dart' as sq;

/// Exports a query result to a SQLite file the user picks: one table named
/// `export` holding the grid's columns. An existing file is replaced only
/// after the new one is fully written. Returns the saved path, or null when
/// the user cancelled.
Future<String?> exportResultToSqliteFile(GridData data) async {
  const tableName = 'export';
  final location = await getSaveLocation(
    suggestedName: 'export.db',
    acceptedTypeGroups: const [
      XTypeGroup(label: 'SQLite', extensions: ['db', 'sqlite', 'sqlite3']),
    ],
  );
  if (location == null) return null;
  // Build the database in a temp file beside the target and rename it over
  // the target only once it is complete, so a failed export (a full disk,
  // a bad value) never destroys a database the user chose to overwrite.
  final tmpPath = '${location.path}.tmp-$pid-${DateTime.now().microsecondsSinceEpoch}';
  final tmpFile = File(tmpPath);
  try {
    final db = sq.sqlite3.open(tmpPath);
    try {
      _writeSqlite(db, data, tableName);
    } finally {
      db.dispose();
    }
    await tmpFile.rename(location.path);
  } catch (_) {
    try {
      if (tmpFile.existsSync()) await tmpFile.delete();
    } catch (_) {}
    rethrow;
  }
  return location.path;
}

/// `CREATE TABLE` + bulk insert into a fresh [db]. Column names are made
/// unique (`id`, `id_2`, …) because a result set may legally repeat one
/// (`SELECT a.id, b.id …`) while a SQLite table may not.
void _writeSqlite(sq.Database db, GridData data, String tableName) {
  // Type affinities come from the column's PgType. Anything non-
  // numeric becomes TEXT to avoid lossy coercions; numerics get
  // INTEGER/REAL so casts in downstream tools work.
  final names = uniqueColumnNames([for (final c in data.columns) c.name]);
  final colDefs = <String>[
    for (var i = 0; i < data.columns.length; i++)
      '${quoteIdent(names[i])} ${_sqliteAffinityFor(data.columns[i])}',
  ];
  final table = quoteIdent(tableName);
  db.execute('CREATE TABLE $table (${colDefs.join(', ')})');
  if (data.rows.isEmpty) return;
  final columns = names.map(quoteIdent).join(', ');
  final placeholders = List.filled(names.length, '?').join(', ');
  final statement = db.prepare(
    'INSERT INTO $table ($columns) VALUES ($placeholders)',
  );
  try {
    db.execute('BEGIN');
    for (final row in data.rows) {
      statement.execute([for (final value in row) _toSqliteValue(value)]);
    }
    db.execute('COMMIT');
  } finally {
    statement.dispose();
  }
}

String _sqliteAffinityFor(GridColumnSpec column) {
  // Match SQLite's type-affinity rules: INTEGER for ints, REAL for
  // floats, BLOB for bytea, TEXT for everything else. This mirrors
  // how SQLite itself classifies declared types.
  switch (column.type) {
    case PgType.int2:
    case PgType.int4:
    case PgType.int8:
      return 'INTEGER';
    case PgType.real:
    case PgType.doublePrecision:
    case PgType.numeric:
      return 'REAL';
    case PgType.bytea:
      return 'BLOB';
    case PgType.text:
    case PgType.varchar:
    case PgType.name:
    case PgType.bool_:
    case PgType.date:
    case PgType.time:
    case PgType.timestamp:
    case PgType.timestamptz:
    case PgType.interval:
    case PgType.uuid:
    case PgType.json:
    case PgType.jsonb:
    case PgType.array:
    case PgType.unknown:
    case null:
      return 'TEXT';
  }
}

Object? _toSqliteValue(Object? value) {
  if (value == null) return null;
  if (value is String || value is num || value is bool) return value;
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is BigInt) return value.toString();
  if (value is List<int>) return value;
  return value.toString();
}
