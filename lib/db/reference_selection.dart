// What a reference picker holds: no row, one row's key, or a list of keys.
// It turns into the raw edit value `CellEditor.updateCell` takes, so a
// picked value is written by the same UPDATE (and the same
// optimistic-concurrency guard) as a typed one.

import '../catalog/column_reference.dart';
import 'dml.dart';
import 'pg_array_literal.dart';

sealed class ReferenceSelection {
  const ReferenceSelection();

  /// The value for `CellEditor.updateCell(newValueRaw: …)`.
  Object? get editValue;

  /// The selection a cell holding [value] shows, for a column of
  /// [cardinality]. [value] is what the driver read: a key, a Dart List of
  /// keys, or (for an array type the driver has no codec for) the array's
  /// Postgres text.
  ///
  /// Throws [FormatException] when [value] doesn't fit [cardinality] (a
  /// List in a single-key column, an array holding a NULL element): a
  /// picker that guessed would write back something else.
  static ReferenceSelection fromCell(Object? value, ReferenceCardinality cardinality) {
    if (value == null) return const NoReference();
    switch (cardinality) {
      case ReferenceCardinality.single:
        if (value is List) {
          throw FormatException('Expected one key, got a list: $value');
        }
        return OneReference(value);
      case ReferenceCardinality.multi:
        final elements = switch (value) {
          final List<Object?> list => list,
          final String literal => decodePgArrayLiteral(literal),
          _ => throw FormatException('Expected a list of keys, got ${value.runtimeType}: $value'),
        };
        if (elements.contains(null)) {
          throw FormatException('The list holds an empty (NULL) key: $value');
        }
        return ManyReferences([for (final element in elements) element!]);
    }
  }
}

/// SQL NULL. Offered only for a nullable column (`ColumnReference.allowsNone`).
final class NoReference extends ReferenceSelection {
  const NoReference();

  @override
  Object? get editValue => null;
}

/// One key of a single-choice column.
final class OneReference extends ReferenceSelection {
  const OneReference(this.key);
  final Object key;

  @override
  Object? get editValue => key == '' ? const ExplicitText('') : key;
}

/// The keys of a multi-choice (array) column, in order. Empty is the empty
/// array `{}`, which is not NULL.
final class ManyReferences extends ReferenceSelection {
  const ManyReferences(this.keys);
  final List<Object> keys;

  @override
  Object? get editValue => encodePgArrayLiteral([for (final key in keys) referenceKeyText(key)]);

  /// [key] added at the end, or removed if it is already chosen.
  ManyReferences toggled(Object key) {
    final text = referenceKeyText(key);
    final without = [
      for (final chosen in keys)
        if (referenceKeyText(chosen) != text) chosen,
    ];
    return ManyReferences(without.length == keys.length ? [...keys, key] : without);
  }

  bool contains(Object key) {
    final text = referenceKeyText(key);
    return keys.any((chosen) => referenceKeyText(chosen) == text);
  }
}
