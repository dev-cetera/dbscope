// KeysetPager is what makes "browse a billion-row table" feasible. The
// critical invariants:
// * Pages use a tuple-compare keyset cursor, not OFFSET.
// * Placeholder numbering for the optional baseWhere starts at $1; the
// keyset cursor uses placeholders strictly above baseWhereParams.
// * Tables without a PK (information_schema views, ad-hoc relations)
// have no cursor to seek by, so they page by OFFSET: every row is
// reachable, and the first page carries no OFFSET.
// * A sorted table without a PK also sorts by its other sortable, unmasked
// columns, so tied rows keep their order across OFFSET pages. An unsorted one
// stays unordered, so opening a huge table is not a full scan per page.
// * Descending sort flips both the ORDER BY direction and the
// tuple-compare operator (`<` vs `>`).
// * A cancelled fetchNext yields no rows and leaves the cursor (and
// isDone) untouched, so the next fetch resumes where it was.
// * A nullable sort column never compares a cursor against NULL: the
// cursor splits into the NULL and non-NULL runs, in the order the backend
// sorts NULLs (last in Postgres ASC, first in SQLite ASC).

import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/catalog/schema_catalog.dart';
import 'package:dbscope/db/executor.dart';
import 'package:dbscope/meta/meta_models.dart';
import 'package:dbscope/query/cancel_token.dart';
import 'package:dbscope/query/pager.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_executor.dart';

ColumnInfo _col(String name, {bool nullable = true}) => ColumnInfo(
  name: name,
  type: PgType.text,
  typeName: 'text',
  nullable: nullable,
  defaultExpr: null,
  isGenerated: false,
  isIdentity: false,
);

DbResult _rows(List<List<Object?>> rows) => DbResult(columns: const [], rows: rows);

void main() {
  group('KeysetPager — happy path with PK', () {
    test('first page has no cursor WHERE; ORDER BY is PK ascending', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          [1, 'a'],
          [2, 'b'],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'users',
        columns: [_col('id'), _col('name')],
        pkColumns: const ['id'],
        pageSize: 2,
      );

      final page = await pager.fetchNext();
      expect(page.rows, hasLength(2));
      expect(page.lastPkVals, [2]);

      final call = executor.calls.single;
      expect(
        call.sql,
        'SELECT "id", "name" FROM "public"."users" ORDER BY "id" ASC LIMIT 2',
      );
      expect(call.positional, isNull);
    });

    test('second page applies (pk) > (lastPk) tuple-compare cursor', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          [1],
          [2],
        ]),
      );
      executor.enqueue(
        _rows([
          [3],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'users',
        columns: [_col('id')],
        pkColumns: const ['id'],
        pageSize: 2,
      );

      await pager.fetchNext();
      await pager.fetchNext();

      final secondCall = executor.calls[1];
      expect(
        secondCall.sql,
        r'SELECT "id" FROM "public"."users" WHERE ("id") > ($1) ORDER BY "id" ASC LIMIT 2',
      );
      expect(secondCall.positional, [2]);
    });

    test(
      'descending sort flips ORDER BY direction and uses `<` cursor',
      () async {
        final executor = FakeDbExecutor();
        executor.enqueue(
          _rows([
            [10],
            [9],
          ]),
        );
        executor.enqueue(
          _rows([
            [8],
          ]),
        );

        final pager = KeysetPager(
          conn: executor,
          schema: 'public',
          table: 'users',
          columns: [_col('id')],
          pkColumns: const ['id'],
          descending: true,
          pageSize: 2,
        );

        await pager.fetchNext();
        await pager.fetchNext();

        final second = executor.calls[1];
        expect(second.sql, contains('ORDER BY "id" DESC'));
        expect(second.sql, contains(r'WHERE ("id") < ($1)'));
        expect(second.positional, [9]);
      },
    );

    test('explicit sortColumn is prepended to the keyset tuple', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          ['Alice', 1],
          ['Bob', 2],
        ]),
      );
      executor.enqueue(
        _rows([
          ['Carol', 3],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'users',
        columns: [_col('name', nullable: false), _col('id')],
        pkColumns: const ['id'],
        sortColumn: 'name',
        pageSize: 2,
      );

      await pager.fetchNext();
      await pager.fetchNext();

      final second = executor.calls[1];
      expect(
        second.sql,
        contains(
          r'WHERE ("name", "id") > ($1, $2) ORDER BY "name" ASC, "id" ASC',
        ),
      );
      expect(second.positional, ['Bob', 2]);
    });

    test('a nullable sort column keeps the NULL run reachable (Postgres, ASC)', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          ['Alice', 1],
          ['Bob', 2],
        ]),
      );
      executor.enqueue(
        _rows([
          [null, 3],
          [null, 4],
        ]),
      );
      executor.enqueue(
        _rows([
          [null, 5],
        ]),
      );
      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'users',
        columns: [_col('name'), _col('id')],
        pkColumns: const ['id'],
        sortColumn: 'name',
        pageSize: 2,
      );
      await pager.fetchNext();
      await pager.fetchNext();
      await pager.fetchNext();
      // NULLs sort last on Postgres ASC: after a non-NULL boundary they are
      // still to come…
      expect(
        executor.calls[1].sql,
        contains(r'WHERE (("name", "id") > ($1, $2) OR "name" IS NULL)'),
      );
      // …and after a NULL boundary paging continues inside the NULL run by
      // key instead of comparing against NULL (which matches nothing).
      expect(executor.calls[2].sql, contains(r'WHERE ("name" IS NULL AND ("id") > ($1))'));
      expect(executor.calls[2].positional, [4]);
    });

    test('a NULL boundary on SQLite (NULLs first in ASC) moves on to non-NULLs', () async {
      final executor = FakeDbExecutor(dialect: SqlDialect.sqlite);
      executor.enqueue(
        _rows([
          [null, 1],
          [null, 2],
        ]),
      );
      executor.enqueue(
        _rows([
          ['a', 3],
        ]),
      );
      final pager = KeysetPager(
        conn: executor,
        schema: 'main',
        table: 't',
        columns: [_col('name'), _col('id')],
        pkColumns: const ['id'],
        sortColumn: 'name',
        pageSize: 2,
      );
      await pager.fetchNext();
      await pager.fetchNext();
      expect(
        executor.calls[1].sql,
        contains(r'WHERE (("name" IS NULL AND ("id") > ($1)) OR "name" IS NOT NULL)'),
      );
    });

    test('a short page marks the pager done', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          [1],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'users',
        columns: [_col('id')],
        pkColumns: const ['id'],
        pageSize: 100,
      );

      await pager.fetchNext();
      expect(pager.isDone, isTrue);

      // Further fetchNext returns an empty page without touching the executor.
      final empty = await pager.fetchNext();
      expect(empty.rows, isEmpty);
      expect(executor.calls, hasLength(1));
    });
  });

  group('KeysetPager — baseWhere placeholder numbering', () {
    test(r'baseWhere params take $1..$N, cursor params follow', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          [1],
          [2],
        ]),
      );
      executor.enqueue(
        _rows([
          [3],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'items',
        columns: [_col('id')],
        pkColumns: const ['id'],
        pageSize: 2,
        baseWhere: r'"group_id" = $1 AND "deleted_at" IS NULL',
        baseWhereParams: const ['g123'],
      );

      await pager.fetchNext();
      // First page: baseWhere only, no cursor yet.
      final first = executor.calls.first;
      expect(
        first.sql,
        contains(
          r'WHERE "group_id" = $1 AND "deleted_at" IS NULL ORDER BY "id" ASC',
        ),
      );
      expect(first.positional, ['g123']);

      await pager.fetchNext();
      // Second page: baseWhere ($1) AND cursor ($2).
      final second = executor.calls[1];
      expect(
        second.sql,
        contains(
          r'WHERE "group_id" = $1 AND "deleted_at" IS NULL AND ("id") > ($2)',
        ),
      );
      expect(second.positional, ['g123', 2]);
    });
  });

  group('KeysetPager — no PK', () {
    test('streaming via pages() emits a short first page as the only page', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          [1, 'a'],
          [2, 'b'],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'information_schema',
        table: 'columns',
        columns: [_col('a'), _col('b')],
        pkColumns: const [],
        pageSize: 50,
      );

      final pages = await pager.pages().toList();
      expect(pages, hasLength(1));
      expect(pages.single.rows, hasLength(2));

      final call = executor.calls.single;
      // SELECT * is the no-PK fast path; no ORDER BY tuple, just LIMIT.
      expect(
        call.sql,
        'SELECT * FROM "information_schema"."columns" LIMIT 50',
      );
      expect(call.positional, isNull);
    });

    test('no-PK with baseWhere passes params and adds WHERE clause', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          [1],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'view_x',
        columns: [_col('id')],
        pkColumns: const [],
        pageSize: 100,
        baseWhere: r'"flag" = $1',
        baseWhereParams: const [true],
      );

      await pager.pages().toList();

      final call = executor.calls.single;
      expect(
        call.sql,
        r'SELECT * FROM "public"."view_x" WHERE "flag" = $1 LIMIT 100',
      );
      expect(call.positional, [true]);
    });

    test('a full no-PK page is followed by an OFFSET page until a short one', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          [1],
          [2],
        ]),
      );
      executor.enqueue(
        _rows([
          [3],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'log',
        columns: [_col('a')],
        pkColumns: const [],
        pageSize: 2,
      );

      final first = await pager.fetchNext();
      expect(first.rows, hasLength(2));
      expect(pager.isDone, isFalse);
      final second = await pager.fetchNext();
      expect(second.rows, [
        [3],
      ]);
      expect(pager.isDone, isTrue);

      expect(executor.calls[0].sql, 'SELECT * FROM "public"."log" LIMIT 2');
      expect(executor.calls[1].sql, 'SELECT * FROM "public"."log" LIMIT 2 OFFSET 2');
    });

    test('isDone after a single no-PK page', () async {
      final executor = FakeDbExecutor();
      executor.enqueue(
        _rows([
          [1],
        ]),
      );

      final pager = KeysetPager(
        conn: executor,
        schema: 'information_schema',
        table: 'views',
        columns: [_col('a')],
        pkColumns: const [],
      );

      await pager.pages().toList();
      expect(pager.isDone, isTrue);
    });
  });

  group('KeysetPager — cancellation', () {
    test('a cancelled fetchNext neither advances nor finishes', () async {
      final executor = FakeDbExecutor();
      // What a cancelled SQLite query returns: no rows.
      executor.enqueue(_rows(const []));
      executor.enqueue(
        _rows([
          [1],
          [2],
        ]),
      );
      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'users',
        columns: [_col('id')],
        pkColumns: const ['id'],
        pageSize: 2,
      );

      final cancelled = CancelToken()..cancel();
      final skipped = await pager.fetchNext(cancelToken: cancelled);
      expect(skipped.rows, isEmpty);
      expect(pager.isDone, isFalse);

      final page = await pager.fetchNext(cancelToken: CancelToken());
      expect(page.rows, hasLength(2));
      // Still the first page: no keyset cursor from the cancelled fetch.
      expect(executor.calls.last.positional, isNull);
    });
  });

  group('no-PK tiebreak', () {
    ColumnInfo column(String name, String typeName, {AccessLevel level = AccessLevel.full}) =>
        ColumnInfo(
          name: name,
          type: PgType.text,
          typeName: typeName,
          nullable: true,
          defaultExpr: null,
          isGenerated: false,
          isIdentity: false,
          accessLevel: level,
        );

    test('a sorted no-PK table also sorts by its other sortable columns', () async {
      final executor = FakeDbExecutor();
      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'log',
        columns: [
          column('at', 'timestamptz'),
          column('who', 'text'),
          column('doc', 'json'),
          column('secret', 'text', level: AccessLevel.masked),
        ],
        pkColumns: const [],
        sortColumn: 'at',
        descending: true,
      );
      await pager.fetchNext();
      final sql = executor.calls.single.sql;
      expect(sql, contains('ORDER BY "at" DESC, "who" DESC LIMIT'));
    });

    test('on SQLite every column can break a tie', () async {
      final executor = FakeDbExecutor(dialect: SqlDialect.sqlite);
      final pager = KeysetPager(
        conn: executor,
        schema: 'main',
        table: 'log',
        columns: [column('at', ''), column('doc', 'json')],
        pkColumns: const [],
        sortColumn: 'at',
      );
      await pager.fetchNext();
      expect(executor.calls.single.sql, contains('ORDER BY "at" ASC, "doc" ASC LIMIT'));
    });

    test('an unsorted no-PK table stays unordered', () async {
      final executor = FakeDbExecutor();
      final pager = KeysetPager(
        conn: executor,
        schema: 'public',
        table: 'log',
        columns: [column('at', 'timestamptz')],
        pkColumns: const [],
      );
      await pager.fetchNext();
      expect(executor.calls.single.sql, isNot(contains('ORDER BY')));
    });
  });
}
