// A multi-choice reference column is a Postgres array of keys, written as
// an array literal. The contract:
// * Every element is quoted, so commas, braces, quotes, backslashes and the
//   word NULL inside a key stay that key; a Dart null is the SQL NULL.
// * Decoding reads back exactly what encoding wrote, and the server's own
//   unquoted output (`{a,b}`, `{1,2}`, `{NULL}`).
// * Anything that is not a one-dimensional literal throws instead of being
//   guessed at, so a picker never writes back a different list.

import 'package:dbscope/db/pg_array_literal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('encodePgArrayLiteral', () {
    test('quotes every element', () {
      expect(encodePgArrayLiteral(['a', 'b']), '{"a","b"}');
    });

    test('an empty list is the empty array, not NULL', () {
      expect(encodePgArrayLiteral(const []), '{}');
    });

    test('escapes quotes and backslashes', () {
      expect(encodePgArrayLiteral([r'say "hi"', r'c:\x']), r'{"say \"hi\"","c:\\x"}');
    });

    test('a Dart null is an unquoted NULL; the text NULL is quoted', () {
      expect(encodePgArrayLiteral([null, 'NULL']), '{NULL,"NULL"}');
    });
  });

  group('decodePgArrayLiteral', () {
    test('reads the server’s unquoted form', () {
      expect(decodePgArrayLiteral('{admin,editor}'), ['admin', 'editor']);
      expect(decodePgArrayLiteral('{1,2,3}'), ['1', '2', '3']);
    });

    test('reads the empty array', () {
      expect(decodePgArrayLiteral('{}'), isEmpty);
    });

    test('an unquoted NULL is null, a quoted one is text', () {
      expect(decodePgArrayLiteral('{NULL,"NULL"}'), [null, 'NULL']);
    });

    test('round-trips awkward keys', () {
      final keys = ['a,b', '{x}', r'q"uote', r'back\slash', ' spaced ', ''];
      expect(decodePgArrayLiteral(encodePgArrayLiteral(keys)), keys);
    });

    test('rejects text that is not an array literal', () {
      expect(() => decodePgArrayLiteral('a,b'), throwsFormatException);
    });

    test('rejects a nested array', () {
      expect(() => decodePgArrayLiteral('{{1,2},{3,4}}'), throwsFormatException);
    });

    test('rejects a dimension prefix', () {
      expect(() => decodePgArrayLiteral('[1:2]={1,2}'), throwsFormatException);
    });

    test('rejects an unclosed quote', () {
      expect(() => decodePgArrayLiteral('{"abc}'), throwsFormatException);
    });

    test('rejects an empty element', () {
      expect(() => decodePgArrayLiteral('{a,,b}'), throwsFormatException);
    });
  });
}
