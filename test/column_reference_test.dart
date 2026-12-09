// Which columns get a reference picker, and what it holds. The contract:
// * A single-column foreign key is a single choice; an array column with a
//   (virtual, metadata `link`) foreign key is a multi choice.
// * None is offered only for a nullable column, and writes NULL: never an
//   empty string, and for an array never the empty array.
// * Composite foreign keys, hidden columns and columns pointing at two
//   different targets get no picker.
// * The label is the target's metadata rowLabel, else its first visible
//   unmasked text column named name / title / label / key (never the key
//   itself), else the key alone.
// * A cell's current value reads back into a selection, and one that
//   doesn't fit the column (a NULL inside the array) throws instead of
//   being dropped.

import 'package:dbscope/catalog/column_reference.dart';
import 'package:dbscope/catalog/pg_type.dart';
import 'package:dbscope/catalog/schema_catalog.dart';
import 'package:dbscope/db/dml.dart';
import 'package:dbscope/db/edit_policy.dart';
import 'package:dbscope/db/reference_selection.dart';
import 'package:dbscope/meta/meta_models.dart';
import 'package:flutter_test/flutter_test.dart';

ColumnInfo _col(
  String name, {
  PgType type = PgType.text,
  String? typeName,
  bool nullable = true,
  AccessLevel access = AccessLevel.full,
}) => ColumnInfo(
  name: name,
  type: type,
  typeName: typeName ?? type.name,
  nullable: nullable,
  defaultExpr: null,
  isGenerated: false,
  isIdentity: false,
  accessLevel: access,
);

ForeignKey _fk(
  String fromColumn,
  String toTable,
  String toColumn, {
  String fromTable = 'access_grants',
  String? constraint,
  bool isVirtual = false,
}) => ForeignKey(
  constraintName: constraint ?? '${fromTable}_${fromColumn}_fkey',
  fromSchema: 'public',
  fromTable: fromTable,
  fromColumn: fromColumn,
  toSchema: 'public',
  toTable: toTable,
  toColumn: toColumn,
  isVirtual: isVirtual,
);

EditPolicy _policy(String column, PgType type, {required bool nullable}) => EditPolicy(
  schema: 'public',
  table: 'access_grants',
  pkColumns: const ['id'],
  column: column,
  type: type,
  typeName: type.name,
  nullable: nullable,
  isGenerated: false,
  isIdentity: false,
  readOnly: false,
  multiLine: false,
  nullIfBlank: nullable,
);

void main() {
  group('resolveColumnReferences', () {
    TableReferences resolve(List<ColumnInfo> columns, List<ForeignKey> foreignKeys) =>
        resolveColumnReferences(
          schema: 'public',
          table: 'access_grants',
          columns: columns,
          foreignKeys: foreignKeys,
        );

    test('a single-column foreign key is a single choice to its target key', () {
      final refs = resolve([_col('role_key')], [_fk('role_key', 'roles', 'key')]);
      final ref = refs.byColumn['role_key']!;
      expect(ref.cardinality, ReferenceCardinality.single);
      expect((ref.targetSchema, ref.targetTable, ref.targetColumn), ('public', 'roles', 'key'));
      expect(ref.isVirtual, isFalse);
    });

    test('None is offered only when the column is nullable', () {
      final refs = resolve(
        [_col('role_key'), _col('permission_key', nullable: false)],
        [_fk('role_key', 'roles', 'key'), _fk('permission_key', 'permissions', 'key')],
      );
      expect(refs.byColumn['role_key']!.allowsNone, isTrue);
      expect(refs.byColumn['permission_key']!.allowsNone, isFalse);
    });

    test('an array column with a metadata link is a multi choice', () {
      final refs = resolve(
        [_col('role_keys', type: PgType.array, typeName: '_text')],
        [_fk('role_keys', 'roles', 'key', constraint: 'virtual:grant_roles', isVirtual: true)],
      );
      final ref = refs.byColumn['role_keys']!;
      expect(ref.cardinality, ReferenceCardinality.multi);
      expect(ref.isVirtual, isTrue);
    });

    test('a composite foreign key gets no picker', () {
      final refs = resolve(
        [_col('a'), _col('b')],
        [
          _fk('a', 'pairs', 'x', constraint: 'pair_fkey'),
          _fk('b', 'pairs', 'y', constraint: 'pair_fkey'),
        ],
      );
      expect(refs.byColumn, isEmpty);
    });

    test('a column the viewer can’t see gets no picker', () {
      final refs = resolve([_col('id')], [_fk('role_key', 'roles', 'key')]);
      expect(refs.byColumn, isEmpty);
    });

    test('foreign keys from other tables are ignored', () {
      final refs = resolve(
        [_col('role_key')],
        [_fk('role_key', 'roles', 'key', fromTable: 'role_permissions')],
      );
      expect(refs.byColumn, isEmpty);
    });

    test('two links to different targets are ambiguous: no picker', () {
      final refs = resolve(
        [_col('owner_key')],
        [
          _fk('owner_key', 'roles', 'key'),
          _fk('owner_key', 'permissions', 'key', constraint: 'virtual:x', isVirtual: true),
        ],
      );
      expect(refs.byColumn, isEmpty);
      expect(refs.ambiguousColumns, {'owner_key'});
    });

    test('a real key and a metadata link to the same target are one checked reference', () {
      final refs = resolve(
        [_col('role_key')],
        [
          _fk('role_key', 'roles', 'key'),
          _fk('role_key', 'roles', 'key', constraint: 'virtual:x', isVirtual: true),
        ],
      );
      expect(refs.byColumn['role_key']!.isVirtual, isFalse);
      expect(refs.ambiguousColumns, isEmpty);
    });
  });

  group('chooseChoiceLabel', () {
    test('picks the first obvious text column', () {
      final label = chooseChoiceLabel(
        targetColumns: [
          _col('id', type: PgType.uuid),
          _col('title'),
          _col('name'),
        ],
        keyColumn: 'id',
      );
      expect(label, isA<ChoiceLabelColumn>().having((l) => l.column, 'column', 'name'));
    });

    test('never labels a key with itself', () {
      // compledo's roles: the key column is `key`, and nothing else is an
      // obvious label.
      final label = chooseChoiceLabel(
        targetColumns: [
          _col('key'),
          _col('description'),
          _col('kind', type: PgType.unknown),
        ],
        keyColumn: 'key',
      );
      expect(label, isA<NoChoiceLabel>());
    });

    test('uses a `key` column to label a uuid id', () {
      final label = chooseChoiceLabel(
        targetColumns: [
          _col('id', type: PgType.uuid),
          _col('key'),
        ],
        keyColumn: 'id',
      );
      expect(label, isA<ChoiceLabelColumn>().having((l) => l.column, 'column', 'key'));
    });

    test('skips a masked or non-text candidate', () {
      final label = chooseChoiceLabel(
        targetColumns: [
          _col('id', type: PgType.int8),
          _col('name', access: AccessLevel.masked),
          _col('title', type: PgType.jsonb),
          _col('label'),
        ],
        keyColumn: 'id',
      );
      expect(label, isA<ChoiceLabelColumn>().having((l) => l.column, 'column', 'label'));
    });

    test('the metadata rowLabel wins, reading only visible columns', () {
      final label = chooseChoiceLabel(
        targetColumns: [_col('id'), _col('name'), _col('status')],
        keyColumn: 'id',
        rowLabelTemplate: '{name} ({status}) {secret}',
      );
      expect(
        label,
        isA<ChoiceLabelTemplate>().having((l) => l.columns, 'columns', ['name', 'status']),
      );
    });

    test('a rowLabel naming only hidden columns gives way to the column rule', () {
      final label = chooseChoiceLabel(
        targetColumns: [_col('id'), _col('name')],
        keyColumn: 'id',
        rowLabelTemplate: '{secret}',
      );
      expect(label, isA<ChoiceLabelColumn>());
    });
  });

  group('ReferenceSelection', () {
    test('None writes NULL, never an empty string', () {
      const none = NoReference();
      expect(none.editValue, isNull);
      expect(
        CellEditor.parseValue(_policy('role_key', PgType.text, nullable: true), none.editValue),
        isNull,
      );
    });

    test('None on an array column writes NULL, not the empty array', () {
      expect(
        CellEditor.parseValue(
          _policy('role_keys', PgType.array, nullable: true),
          const NoReference().editValue,
        ),
        isNull,
      );
    });

    test('an empty multi choice writes the empty array', () {
      expect(const ManyReferences([]).editValue, '{}');
    });

    test('a multi choice writes an array literal of its keys', () {
      expect(const ManyReferences(['admin', 'editor']).editValue, '{"admin","editor"}');
      expect(const ManyReferences([1, 2]).editValue, '{"1","2"}');
    });

    test('a single choice writes its key, parsed by the column type', () {
      final value = const OneReference(42).editValue;
      expect(CellEditor.parseValue(_policy('team_id', PgType.int8, nullable: false), value), 42);
    });

    test('toggled adds a missing key at the end and removes a chosen one', () {
      const start = ManyReferences(['a', 'b']);
      expect(start.toggled('c').keys, ['a', 'b', 'c']);
      expect(start.toggled('a').keys, ['b']);
    });

    test('keys compare by their text', () {
      expect(const ManyReferences([7]).contains('7'), isTrue);
    });

    group('fromCell', () {
      test('NULL reads as None for either cardinality', () {
        expect(ReferenceSelection.fromCell(null, ReferenceCardinality.single), isA<NoReference>());
        expect(ReferenceSelection.fromCell(null, ReferenceCardinality.multi), isA<NoReference>());
      });

      test('a key reads as a single choice', () {
        expect(
          ReferenceSelection.fromCell('admin', ReferenceCardinality.single),
          isA<OneReference>().having((s) => s.key, 'key', 'admin'),
        );
      });

      test('a driver List reads as a multi choice', () {
        expect(
          ReferenceSelection.fromCell(['a', 'b'], ReferenceCardinality.multi),
          isA<ManyReferences>().having((s) => s.keys, 'keys', ['a', 'b']),
        );
      });

      test('array text reads as a multi choice', () {
        expect(
          ReferenceSelection.fromCell('{a,b}', ReferenceCardinality.multi),
          isA<ManyReferences>().having((s) => s.keys, 'keys', ['a', 'b']),
        );
      });

      test('the empty array reads as an empty multi choice, not None', () {
        expect(
          ReferenceSelection.fromCell(<Object?>[], ReferenceCardinality.multi),
          isA<ManyReferences>().having((s) => s.keys, 'keys', isEmpty),
        );
      });

      test('a NULL inside the array throws', () {
        expect(
          () => ReferenceSelection.fromCell(['a', null], ReferenceCardinality.multi),
          throwsFormatException,
        );
      });

      test('a List in a single-key column throws', () {
        expect(
          () => ReferenceSelection.fromCell(['a'], ReferenceCardinality.single),
          throwsFormatException,
        );
      });
    });
  });

  group('isPickableKeyType', () {
    test('text, whole-number and uuid keys can be picked', () {
      for (final type in [PgType.text, PgType.int4, PgType.int8, PgType.uuid]) {
        expect(isPickableKeyType(type), isTrue, reason: type.name);
      }
    });

    test('keys whose Dart text is not the database’s can’t', () {
      for (final type in [PgType.timestamptz, PgType.date, PgType.jsonb, PgType.bytea]) {
        expect(isPickableKeyType(type), isFalse, reason: type.name);
      }
    });
  });
}
