// Regression tests from BUGS.md (2026-11-03) for the SQLite plugin:
// * The SQLite placeholder translator turns a Postgres type on a
//   placeholder (`@x:int8`, `$1::int8`) into a CAST or drops it.
// * SqliteExecutor returns the rows of a bound query whatever it starts
//   with (a comment), matches `dbscope_iregexp`, and stops
//   a statement at its timeout.

import 'package:dbscope/db/statement_timeout.dart';
import 'package:dbscope_sqlite_plugin/dbscope_sqlite_plugin.dart';
import 'package:dbscope_sqlite_plugin/src/sqlite_param_translator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sq;

void main() {
  group('SQLite placeholder translator', () {
    test('driver annotation becomes a CAST for known affinities', () {
      expect(translateNamedToSqlite('WHERE id = @id:int8'), 'WHERE id = CAST(:id AS INTEGER)');
      expect(translateNamedToSqlite('WHERE n = @n::text'), 'WHERE n = CAST(:n AS TEXT)');
      expect(translateNamedToSqlite('WHERE u = @u:uuid'), 'WHERE u = :u');
      expect(translateNamedToSqlite('WHERE a = @a'), 'WHERE a = :a');
    });

    test('positional cast becomes a CAST or is dropped', () {
      expect(translatePositionalToSqlite(r'WHERE id = $1::int8'), 'WHERE id = CAST(?1 AS INTEGER)');
      expect(translatePositionalToSqlite(r'WHERE t = $2::timestamptz'), 'WHERE t = ?2');
      expect(translatePositionalToSqlite(r'WHERE x = ANY($1::int4[])'), 'WHERE x = ANY(?1)');
      expect(translatePositionalToSqlite(r'WHERE a = $1 AND b = $2'), 'WHERE a = ?1 AND b = ?2');
    });
  });

  group('SqliteExecutor', () {
    late SqliteExecutor executor;

    setUp(() {
      final db = sq.sqlite3.openInMemory();
      executor = SqliteExecutor(db);
      db.execute('CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT)');
      db.execute("INSERT INTO t (name) VALUES ('Alpha'), ('beta'), ('gamma')");
    });

    tearDown(() => executor.close());

    test('a bound query that starts with a comment returns rows', () async {
      final commented = await executor.execute(
        '-- all rows\nSELECT id FROM t WHERE id > @min',
        named: {'min': 0},
      );
      expect(commented.rows, hasLength(3));
      final block = await executor.execute(
        r'/* two rows */ SELECT id FROM t WHERE id = $1 UNION SELECT id FROM t WHERE id = $2',
        positional: [1, 2],
      );
      expect(block.rows, hasLength(2));
    });

    test('RETURNING after a newline returns the row', () async {
      final result = await executor.execute(
        'INSERT INTO t (name) VALUES (@n)\nRETURNING id',
        named: {'n': 'delta'},
      );
      expect(result.rows, [
        [4],
      ]);
    });

    test('a typed annotation runs on SQLite', () async {
      final result = await executor.execute(
        'SELECT name FROM t WHERE id = @id:int8',
        named: {'id': 2},
      );
      expect(result.rows, [
        ['beta'],
      ]);
    });

    test('dbscope_iregexp is a case-insensitive regex match', () async {
      final result = await executor.execute(
        r'SELECT id FROM t WHERE dbscope_iregexp($1, CAST(name AS TEXT)) ORDER BY id',
        positional: ['^a|^G'],
      );
      expect(result.rows, [
        [1],
        [3],
      ]);
    });

    test('withStatementTimeout stops a runaway statement', () async {
      const runaway =
          'WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM n) '
          'SELECT count(*) FROM n';
      await expectLater(
        executor.withStatementTimeout(
          const Duration(milliseconds: 200),
          () => executor.execute(runaway),
        ),
        throwsA(isA<StatementTimedOut>()),
      );
      // The connection still works afterwards.
      final after = await executor.execute('SELECT count(*) FROM t');
      expect(after.rows.first.first, 3);
    });
  });
}
