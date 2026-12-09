// Contract: built-in Postgres type oids map to their type names (arrays as
// `<element>[]`), and an oid outside the built-in table maps to null.

import 'package:dbscope_pg_core/dbscope_pg_core.dart';
import 'package:test/test.dart';

void main() {
  test('built-in oids map to names', () {
    expect(pgTypeNameForOid(2950), 'uuid');
    expect(pgTypeNameForOid(25), 'text');
    expect(pgTypeNameForOid(1007), 'int4[]');
    expect(pgTypeNameForOid(999999), isNull);
  });
}
