// Regression tests for the bugs fixed together from BUGS.md (2026-11-03).
// Each group names the contract it pins:
// * The SQL assistant's JSON reply yields its question when it asks one,
//   else its SQL (trailing semicolons dropped, a code fence tolerated), and
//   anything else is refused with an AssistantException.
// * enforceReadOnly refuses write keywords anywhere outside literals and
//   comments (data-modifying CTEs, EXPLAIN ANALYZE DELETE, SELECT INTO),
//   but not inside a string or a quoted identifier.
// * A date-only value is UTC midnight of that day for the timestamp
//   renderer, wherever the viewer is.
// * Postgres array type names classify as arrays.
// * readOnlyHeuristic matches prod/live/main only as words of their own;
//   suggestReadOnly (the dialog's default) also writes local hosts and
//   guards remote ones.
// * A connection link with an absurd iteration count or a malformed nonce
//   is refused as a FormatException without running the KDF.
// * uniqueColumnNames suffixes duplicates.

import 'dart:convert';

import 'package:dbscope/ai/sql_assistant.dart';
import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/connection/connection_link.dart';
import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/sql_dialect.dart';
import 'package:dbscope/grid/export_names.dart';
import 'package:dbscope/meta/meta_models.dart';
import 'package:dbscope/meta/value_format.dart';
import 'package:flutter_test/flutter_test.dart';

void _refuses(String sql, {SqlDialect dialect = SqlDialect.postgres}) => expect(
  () => enforceReadOnly(sql, dialect: dialect),
  throwsA(isA<AssistantException>()),
  reason: sql,
);

void _allows(String sql, {SqlDialect dialect = SqlDialect.postgres}) =>
    expect(() => enforceReadOnly(sql, dialect: dialect), returnsNormally, reason: sql);

void main() {
  group('enforceReadOnly', () {
    test('refuses writes hidden behind an allowed first word', () {
      _refuses('WITH d AS (DELETE FROM public.items RETURNING *) SELECT * FROM d');
      _refuses('EXPLAIN ANALYZE DELETE FROM public.items');
      _refuses('with x as (update t set a = 1 returning a) select * from x');
      _refuses('WITH c AS (SELECT 1) INSERT INTO t SELECT * FROM c', dialect: SqlDialect.sqlite);
      _refuses('WITH c AS (SELECT 1) REPLACE INTO t SELECT * FROM c', dialect: SqlDialect.sqlite);
      _refuses('SELECT * INTO new_table FROM t');
    });

    test('allows reads, including write words inside literals and quotes', () {
      _allows('SELECT * FROM t');
      _allows('WITH x AS (SELECT 1) SELECT * FROM x');
      _allows('EXPLAIN SELECT * FROM t');
      _allows("SELECT 'DELETE FROM t' AS s");
      _allows('SELECT "update" FROM t');
      _allows('SELECT 1 -- delete everything\n');
      _allows("SELECT replace(name, 'a', 'b'), comment FROM t");
    });
  });

  group('timestamp renderer', () {
    test('a date-only value is UTC midnight of that day', () {
      expect(
        formatForRenderer(ValueRenderer.timestamp, const {'format': 'date'}, '2024-01-01'),
        '2024-01-01',
      );
      expect(
        formatForRenderer(ValueRenderer.timestamp, const {}, '2024-01-01'),
        '2024-01-01 00:00:00 UTC',
      );
    });

    test('zoned and unzoned timestamps keep their meaning', () {
      expect(
        formatForRenderer(ValueRenderer.timestamp, const {}, '2024-01-01 10:00:00'),
        '2024-01-01 10:00:00 UTC',
      );
      expect(
        formatForRenderer(ValueRenderer.timestamp, const {}, '2024-01-01 10:00:00+02'),
        '2024-01-01 08:00:00 UTC',
      );
    });
  });

  group('Postgres type names', () {
    test('array names classify as arrays, not their element', () {
      expect(pgTypeFromTypeName('int4[]'), PgType.array);
      expect(pgTypeFromTypeName('_text'), PgType.array);
      expect(pgTypeFromTypeName('int4'), PgType.int4);
    });
  });

  group('readOnlyHeuristic', () {
    test('matches the words on their own', () {
      for (final name in [
        'prod',
        'Prod DB',
        'my-prod',
        'main_replica',
        'LIVE',
        'prod2',
        'production',
      ]) {
        expect(readOnlyHeuristic.hasMatch(name), isTrue, reason: name);
      }
    });

    test('does not match inside other words', () {
      for (final name in [
        'Liverpool',
        'Olive',
        'Domain admin',
        'Maintenance',
        'Deliveries',
        'product',
      ]) {
        expect(readOnlyHeuristic.hasMatch(name), isFalse, reason: name);
      }
    });
  });

  group('suggestReadOnly', () {
    test('a prod/live/main name wins, even on localhost', () {
      final s = suggestReadOnly(name: 'Prod replica', host: 'localhost');
      expect(s.readOnly, isTrue);
      expect(s.reason, contains('prod'));
    });

    test('local databases default to writable, remote ones to read-only', () {
      expect(suggestReadOnly(name: 'local', host: 'localhost').readOnly, isFalse);
      expect(suggestReadOnly(name: 'dev', host: '127.0.0.1').readOnly, isFalse);
      expect(suggestReadOnly(name: 'Liverpool', host: 'db.example.com').readOnly, isTrue);
    });
  });

  group('ConnectionLink.decode bounds', () {
    Future<Map<String, Object?>> link() async {
      final text = await ConnectionLink.encode(
        profile: ConnectionProfile(id: 'x', name: 'n', password: 'pw'),
        passphrase: 'pass',
      );
      return jsonDecode(text) as Map<String, Object?>;
    }

    Future<void> decodeWith(void Function(Map<String, Object?> secret) edit) async {
      final doc = await link();
      edit(doc['secret']! as Map<String, Object?>);
      await ConnectionLink.decode(jsonText: jsonEncode(doc), passphrase: 'pass');
    }

    test('an absurd or zero iteration count is refused', () async {
      await expectLater(
        decodeWith((secret) => secret['iterations'] = 2000000000),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        decodeWith((secret) => secret['iterations'] = 0),
        throwsA(isA<FormatException>()),
      );
    });

    test('a short nonce is refused', () async {
      await expectLater(
        decodeWith((secret) => secret['nonce'] = base64.encode([1])),
        throwsA(isA<FormatException>()),
      );
    });
  });

  test('uniqueColumnNames suffixes duplicates without colliding', () {
    expect(uniqueColumnNames(['id', 'id', 'name', 'ID', 'id_2']), [
      'id',
      'id_3',
      'name',
      'ID_4',
      'id_2',
    ]);
  });

  group('parseSqlReply', () {
    test('a question in clarify is the answer, even next to SQL', () {
      final reply = parseSqlReply('{"sql": "SELECT 1", "clarify": "  Which table do you mean? "}');
      expect(reply, isA<SqlReplyClarify>().having((r) => r.question, 'question', 'Which table do you mean?'));
    });

    test('a query comes back without trailing semicolons', () {
      final reply = parseSqlReply('{"sql": " SELECT 1 ; ;", "clarify": null}');
      expect(reply, isA<SqlReplyQuery>().having((r) => r.sql, 'sql', 'SELECT 1'));
    });

    test('a reply in a code fence is still read', () {
      final reply = parseSqlReply('```json\n{"sql": "SELECT 2", "clarify": ""}\n```');
      expect(reply, isA<SqlReplyQuery>().having((r) => r.sql, 'sql', 'SELECT 2'));
    });

    test('refuses prose, the wrong shape, and a reply with neither', () {
      for (final raw in ['SELECT 1', '["SELECT 1"]', '{"sql": null, "clarify": null}', '{"sql": "  "}']) {
        expect(() => parseSqlReply(raw), throwsA(isA<AssistantException>()), reason: raw);
      }
    });
  });
}
