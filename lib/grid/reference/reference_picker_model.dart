// What the reference picker popover shows and does, apart from how it
// looks: the rows (None, pinned choices, the searched pages), the
// highlighted row, the selection, and saving it.
//
// - Single choice: picking a row (or None) saves at once.
// - Multi choice: picking a row ticks or unticks it; None (when the column
//   is nullable) means NULL; Clear empties the list (`{}`); Save writes.
//   The keys chosen when the popover opened are pinned at the top while
//   the search is empty, and stay where they are when unticked.
// - A refused save keeps the popover open with the reason.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../catalog/column_reference.dart';
import '../../db/cell_write_outcome.dart';
import '../../db/reference_selection.dart';
import '../../query/reference_choices.dart';
import '../../util/pg_errors.dart';

/// One row of the popover's list.
sealed class ReferencePickerEntry {
  const ReferencePickerEntry();
}

/// "None (empty)": SQL NULL.
final class NoneEntry extends ReferencePickerEntry {
  const NoneEntry();
}

final class ChoiceEntry extends ReferencePickerEntry {
  const ChoiceEntry(this.choice, {required this.pinned});
  final ReferenceChoice choice;

  /// Chosen when the popover opened (multi choice only).
  final bool pinned;
}

/// What happened when a row was picked or Save pressed.
enum ReferencePickResult {
  /// Saved: the popover closes.
  saved,

  /// Still open: a tick changed, nothing was picked, or the save was refused.
  stayOpen,
}

class ReferencePickerModel extends ChangeNotifier {
  ReferencePickerModel({
    required this.reference,
    required this.source,
    required ReferenceSelection initial,
    required this.save,
    this.onChoicesRead,
  }) : _selection = initial;

  final ColumnReference reference;
  final ReferenceChoiceSource source;

  /// Writes a selection through the normal cell write.
  final Future<CellWriteOutcome> Function(ReferenceSelection selection) save;

  /// Told about every choice read, so cells can show their labels.
  final void Function(List<ReferenceChoice> choices)? onChoicesRead;

  ReferenceSelection _selection;
  ReferenceSelection get selection => _selection;

  bool get isMulti => reference.cardinality == ReferenceCardinality.multi;

  var _search = '';
  String get search => _search;

  var _pinned = const <ReferenceChoice>[];
  var _choices = <ReferenceChoice>[];
  ReferenceChoicePager? _pager;

  /// Bumped by every new search; answers for an older one are dropped.
  var _generation = 0;
  var _loadingGeneration = -1;

  bool get isLoading => _loadingGeneration == _generation;
  bool get isDone => _pager?.isDone ?? false;

  var _saving = false;
  bool get isSaving => _saving;

  /// Why the last load or save failed, shown in the popover.
  String? _problem;
  String? get problem => _problem;

  var _highlighted = 0;
  int get highlighted => _highlighted;

  var _disposed = false;

  /// Reads the pinned labels (multi) and the first page.
  Future<void> start() async {
    final current = _selection;
    if (isMulti && current is ManyReferences && current.keys.isNotEmpty) {
      try {
        final found = await source.lookup(current.keys);
        if (_disposed) return;
        _pinned = [
          for (final key in current.keys)
            found[referenceKeyText(key)] ?? ReferenceChoice(key: key, label: null),
        ];
        onChoicesRead?.call(found.values.toList());
      } catch (error) {
        if (_disposed) return;
        _problem = classify(error).message;
      }
    }
    if (_disposed) return;
    // Only kick off the initial unfiltered page if the user hasn't already
    // typed a search while pinned labels were loading.
    if (_generation == 0) {
      await setSearch('');
    } else {
      _notify();
    }
  }

  /// The rows, top to bottom.
  List<ReferencePickerEntry> get entries {
    final showPinned = _search.trim().isEmpty;
    final pinnedTexts = {for (final choice in _pinned) choice.keyText};
    return [
      if (reference.allowsNone) const NoneEntry(),
      if (showPinned)
        for (final choice in _pinned) ChoiceEntry(choice, pinned: true),
      for (final choice in _choices)
        if (!showPinned || !pinnedTexts.contains(choice.keyText))
          ChoiceEntry(choice, pinned: false),
    ];
  }

  bool isChosen(ReferencePickerEntry entry) {
    final current = _selection;
    return switch (entry) {
      NoneEntry() => current is NoReference,
      ChoiceEntry(:final choice) => switch (current) {
        NoReference() => false,
        OneReference(:final key) => referenceKeyText(key) == choice.keyText,
        ManyReferences() => current.contains(choice.key),
      },
    };
  }

  /// Starts a new search from its first page.
  Future<void> setSearch(String text) async {
    _search = text;
    _generation++;
    _choices = [];
    _highlighted = 0;
    _pager = source.pager(search: text);
    _notify();
    await loadMore();
  }

  /// Reads the next page, unless one is already on its way or the list is
  /// complete.
  Future<void> loadMore() async {
    final pager = _pager;
    if (pager == null || pager.isDone || isLoading) return;
    final generation = _generation;
    _loadingGeneration = generation;
    _notify();
    try {
      final page = await pager.fetchNext();
      if (generation != _generation) return;
      _choices = [..._choices, ...page];
      onChoicesRead?.call(page);
    } catch (error) {
      if (generation != _generation) return;
      _problem = classify(error).message;
    } finally {
      if (_loadingGeneration == generation) _loadingGeneration = -1;
      _notify();
    }
  }

  void moveHighlight(int delta) {
    final count = entries.length;
    if (count == 0) return;
    _highlighted = (_highlighted + delta).clamp(0, count - 1);
    _notify();
    // Arrowing onto the last rows reads the next page.
    if (_highlighted >= count - 3) unawaited(loadMore());
  }

  void highlight(int index) {
    _highlighted = index;
    _notify();
  }

  /// Picks the highlighted row.
  Future<ReferencePickResult> activateHighlighted() async {
    final rows = entries;
    if (_highlighted < 0 || _highlighted >= rows.length) return ReferencePickResult.stayOpen;
    return activate(rows[_highlighted]);
  }

  /// Picks [entry]: saves at once for a single choice, ticks it for a
  /// multi choice.
  Future<ReferencePickResult> activate(ReferencePickerEntry entry) async {
    final next = switch (entry) {
      NoneEntry() => const NoReference(),
      ChoiceEntry(:final choice) => isMulti ? _toggled(choice) : OneReference(choice.key),
    };
    if (isMulti) {
      _selection = next;
      _problem = null;
      _notify();
      return ReferencePickResult.stayOpen;
    }
    return _save(next);
  }

  ReferenceSelection _toggled(ReferenceChoice choice) => switch (_selection) {
    final ManyReferences many => many.toggled(choice.key),
    NoReference() || OneReference() => ManyReferences([choice.key]),
  };

  /// Multi choice: unticks everything (the empty list, not NULL).
  void clear() {
    _selection = const ManyReferences([]);
    _problem = null;
    _notify();
  }

  /// Multi choice: writes the ticked keys.
  Future<ReferencePickResult> commit() => _save(_selection);

  Future<ReferencePickResult> _save(ReferenceSelection selection) async {
    if (_saving) return ReferencePickResult.stayOpen;
    _saving = true;
    _problem = null;
    _notify();
    final CellWriteOutcome outcome;
    try {
      outcome = await save(selection);
    } finally {
      _saving = false;
    }
    switch (outcome) {
      case CellWriteSaved():
        _selection = selection;
        _notify();
        return ReferencePickResult.saved;
      case CellWriteNotAllowed(:final message):
      case CellWriteRefused(:final message):
      case CellWriteStale(:final message):
        _problem = message;
        _notify();
        return ReferencePickResult.stayOpen;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
