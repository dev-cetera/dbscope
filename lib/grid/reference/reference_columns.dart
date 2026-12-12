// The reference columns of one open table: which columns name rows of
// another table, their choice sources (loaded once per column), and the
// labels their cells show beside the key.
//
// Labels are looked up lazily, for the cells that are actually drawn:
// asking for a label the first time queues its key, and one batched lookup
// per column (`ReferenceChoiceSource.lookup`) fills them in after the
// frame, then repaints. A big table never has all its keys looked up.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../catalog/column_reference.dart';
import '../../db/reference_selection.dart';
import '../../meta/masked_value.dart';
import '../../query/reference_choices.dart';
import '../../util/error_reporting.dart';

class ReferenceColumns extends ChangeNotifier {
  ReferenceColumns({required this.references, required this.loadChoices});

  final TableReferences references;

  /// Loads the choice source for a reference (`ReferenceChoiceSource.load`
  /// with the tab's connection and profile).
  final Future<ReferenceChoicesLoad> Function(ColumnReference reference) loadChoices;

  final _loads = <String, Future<ReferenceChoicesLoad>>{};

  /// column → key text → label. A null label means the key has none (no
  /// row, no label column, or the lookup failed): it is not asked again.
  final _labels = <String, Map<String, String?>>{};
  final _queued = <String, Map<String, Object>>{};
  var _lookupScheduled = false;
  var _disposed = false;

  ColumnReference? referenceFor(String column) => references.byColumn[column];

  /// The choice source for [reference], loaded once per column.
  Future<ReferenceChoicesLoad> choicesFor(ColumnReference reference) {
    final existing = _loads[reference.column];
    if (existing != null) return existing;
    late final Future<ReferenceChoicesLoad> future;
    future = loadChoices(reference).catchError((Object error, StackTrace stack) {
      if (identical(_loads[reference.column], future)) {
        unawaited(_loads.remove(reference.column));
      }
      Error.throwWithStackTrace(error, stack);
    });
    _loads[reference.column] = future;
    return future;
  }

  /// The labels of the keys in [value], a cell of [column], joined with
  /// ", ". Null while they are being looked up, or when none has a label.
  /// The cell still shows its raw value either way; the label is extra.
  String? labelFor(String column, Object? value) {
    final reference = references.byColumn[column];
    if (reference == null || value == null || value is MaskedValue) return null;
    final List<Object> keys;
    try {
      keys = switch (ReferenceSelection.fromCell(value, reference.cardinality)) {
        NoReference() => const [],
        OneReference(:final key) => [key],
        ManyReferences(:final keys) => keys,
      };
    } on FormatException {
      // Not a list of keys (a NULL inside the array): the cell shows the
      // raw value, and the picker reports the problem when opened.
      return null;
    }
    final known = _labels[column] ??= {};
    final labels = <String>[];
    for (final key in keys) {
      final text = referenceKeyText(key);
      if (!known.containsKey(text)) {
        (_queued[column] ??= {})[text] = key;
        continue;
      }
      final label = known[text];
      if (label != null) labels.add(label);
    }
    if (_queued.isNotEmpty) _scheduleLookup();
    return labels.isEmpty ? null : labels.join(', ');
  }

  /// Records labels a caller already read (the picker's choices), so cells
  /// showing those keys need no lookup.
  void remember(String column, Iterable<ReferenceChoice> choices) {
    if (_disposed) return;
    final known = _labels[column] ??= {};
    for (final choice in choices) {
      known[choice.keyText] = choice.label;
    }
    notifyListeners();
  }

  void _scheduleLookup() {
    if (_lookupScheduled) return;
    _lookupScheduled = true;
    // After the frame that asked: a build must not start work that
    // notifies listeners while the tree is still building.
    scheduleMicrotask(() => unawaited(_lookupQueued()));
  }

  Future<void> _lookupQueued() async {
    _lookupScheduled = false;
    final queued = Map.of(_queued);
    _queued.clear();
    var changed = false;
    for (final entry in queued.entries) {
      final column = entry.key;
      final known = _labels[column] ??= {};
      final keys = entry.value;
      // Mark them asked now, so a repaint before the answer doesn't queue
      // them again.
      for (final text in keys.keys) {
        known[text] = null;
      }
      try {
        final load = await choicesFor(references.byColumn[column]!);
        if (load is! ReferenceChoicesAvailable) continue;
        final values = keys.values.toList();
        for (var start = 0; start < values.length; start += ReferenceChoiceSource.maxLookupKeys) {
          final end = (start + ReferenceChoiceSource.maxLookupKeys).clamp(0, values.length);
          final found = await load.source.lookup(values.sublist(start, end));
          for (final choice in found.values) {
            if (choice.label == null) continue;
            known[choice.keyText] = choice.label;
            changed = true;
          }
        }
      } catch (error, stack) {
        // Labels are extra: the cells keep their keys. Logged so a failing
        // lookup (a privilege, a dropped table) is seen.
        recordError(error, stack, context: 'Reference labels for $column');
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
