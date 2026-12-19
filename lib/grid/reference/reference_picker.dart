// The reference picker: a popover under a cell whose column names rows of
// another table. Search at the top, then "None (empty)" when the column
// may be NULL, then the choices with their labels, read a page at a time
// as the list scrolls. A multi choice has tick boxes, the chosen rows
// pinned at the top, and Clear / Save.
//
// Keyboard: Up / Down move, Enter picks (ticks, for a multi choice),
// Cmd/Ctrl+Enter saves a multi choice, Escape closes without changing
// anything. What it does lives in `ReferencePickerModel`; this file is
// layout.

import 'dart:async';

import 'package:data_grid/data_grid.dart' as g;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:widgets/widgets.dart';

import '../../catalog/column_reference.dart';
import '../../catalog/pg_type.dart';
import '../../db/cell_write_outcome.dart';
import '../../db/reference_selection.dart';
import '../../query/reference_choices.dart';
import 'reference_columns.dart';
import 'reference_picker_model.dart';

/// What the grid needs to offer reference pickers: the table's reference
/// columns and the tab's cell write.
class ReferencePickerHost {
  const ReferencePickerHost({required this.columns, required this.write});

  final ReferenceColumns columns;

  /// Writes a raw value into a row and column of the grid, through the
  /// tab's normal cell write.
  /// normal cell write.
  final Future<CellWriteOutcome> Function(int rowIdx, String column, Object? newValueRaw) write;
}

/// Opens the picker for [request]'s cell, or a toast saying why there is
/// none. The picker saves by itself, so the grid gets no value back.
Future<void> openReferencePicker(
  BuildContext context, {
  required ReferencePickerHost host,
  required ColumnReference reference,
  required g.CellDialogRequest<PgType> request,
}) => openReferencePickerForField(
  context,
  columns: host.columns,
  reference: reference,
  currentValue: request.currentValue,
  anchor: request.anchor,
  write: (newValueRaw) => host.write(request.rowIdx, reference.column, newValueRaw),
);

/// Opens the reference picker popover anchored to [anchor] (global rect),
/// writing the chosen value through [write]. Shared by the grid, the
/// property inspector, and the insert-row dialog.
Future<void> openReferencePickerForField(
  BuildContext context, {
  required ReferenceColumns columns,
  required ColumnReference reference,
  required Object? currentValue,
  required Rect anchor,
  required Future<CellWriteOutcome> Function(Object? newValueRaw) write,
}) async {
  final load = await columns.choicesFor(reference);
  if (!context.mounted) return;
  final ReferenceChoiceSource source;
  switch (load) {
    case ReferenceChoicesUnavailable(:final reason):
      showToast(context, reason);
      return;
    case ReferenceChoicesAvailable(source: final available):
      source = available;
  }
  final ReferenceSelection initial;
  try {
    initial = ReferenceSelection.fromCell(currentValue, reference.cardinality);
  } on FormatException catch (error) {
    showToast(context, 'This cell can’t be picked from a list: ${error.message}');
    return;
  }
  final model = ReferencePickerModel(
    reference: reference,
    source: source,
    initial: initial,
    save: (selection) => write(selection.editValue),
    onChoicesRead: (choices) => columns.remember(reference.column, choices),
  );
  unawaited(model.start());
  try {
    await showGeneralDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => ReferencePicker(model: model, anchor: anchor),
    );
  } finally {
    model.dispose();
  }
}

/// The popover, placed under [anchor] (global coordinates), or above it
/// when there is no room below.
class ReferencePicker extends StatefulWidget {
  const ReferencePicker({super.key, required this.model, required this.anchor});

  final ReferencePickerModel model;
  final Rect anchor;

  static const width = 340.0;
  static const maxHeight = 360.0;
  static const rowHeight = 26.0;

  @override
  State<ReferencePicker> createState() => _ReferencePickerState();
}

class _ReferencePickerState extends State<ReferencePicker> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  Timer? _searchDebounce;

  ReferencePickerModel get _model => widget.model;

  @override
  void initState() {
    super.initState();
    // After the route is in, so the key that opened it isn't typed here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onSearchChanged(String text) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (mounted) unawaited(_model.setSearch(text));
    });
  }

  void _close() => Navigator.of(context).pop();

  Future<void> _pick(Future<ReferencePickResult> picking) async {
    final result = await picking;
    if (mounted && result == ReferencePickResult.saved) _close();
  }

  void _move(int delta) {
    _model.moveHighlight(delta);
    if (!_scroll.hasClients) return;
    final top = _model.highlighted * ReferencePicker.rowHeight;
    final viewport = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + ReferencePicker.rowHeight > _scroll.offset + viewport) {
      _scroll.jumpTo(top + ReferencePicker.rowHeight - viewport);
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.extentAfter < ReferencePicker.rowHeight * 4) {
      unawaited(_model.loadMore());
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final minWidth = ReferencePicker.width < screen.width ? ReferencePicker.width : screen.width;
    final width = widget.anchor.width.clamp(minWidth, screen.width);
    final left = widget.anchor.left.clamp(0.0, (screen.width - width).clamp(0.0, screen.width));
    final roomBelow = screen.height - widget.anchor.bottom;
    final below = roomBelow >= ReferencePicker.maxHeight || roomBelow >= widget.anchor.top;
    final save = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.enter, meta: true): () => _pick(_model.commit()),
      const SingleActivator(LogicalKeyboardKey.enter, control: true): () => _pick(_model.commit()),
    };
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close),
        ),
        Positioned(
          left: left,
          top: below ? widget.anchor.bottom : null,
          bottom: below ? null : screen.height - widget.anchor.top,
          width: width,
          child: CallbackShortcuts(
            bindings: <ShortcutActivator, VoidCallback>{
              const SingleActivator(LogicalKeyboardKey.escape): _close,
              const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
              const SingleActivator(LogicalKeyboardKey.enter): () =>
                  _pick(_model.activateHighlighted()),
              const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
                  _pick(_model.activateHighlighted()),
              if (_model.isMulti) ...save,
            },
            child: ListenableBuilder(
              listenable: _model,
              builder: (context, _) => _Panel(
                model: _model,
                searchField: _SearchField(
                  controller: _searchController,
                  focusNode: _searchFocus,
                  onChanged: _onSearchChanged,
                ),
                scroll: _scroll,
                onScroll: _onScroll,
                onTapEntry: (entry) => _pick(_model.activate(entry)),
                onClear: _model.clear,
                onSave: () => _pick(_model.commit()),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.model,
    required this.searchField,
    required this.scroll,
    required this.onScroll,
    required this.onTapEntry,
    required this.onClear,
    required this.onSave,
  });

  final ReferencePickerModel model;
  final Widget searchField;
  final ScrollController scroll;
  final bool Function(ScrollNotification notification) onScroll;
  final void Function(ReferencePickerEntry entry) onTapEntry;
  final VoidCallback onClear;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final entries = model.entries;
    final problem = model.problem;
    return Material(
      elevation: 8.0,
      color: palette.surfaceRaised,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: palette.borderStrong),
        borderRadius: BorderRadius.circular(palette.cornerRadius),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: ReferencePicker.maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.all(6.0), child: searchField),
            if (problem != null) _ProblemLine(message: problem),
            Flexible(
              child: entries.isEmpty
                  ? _EmptyLine(loading: model.isLoading)
                  : NotificationListener<ScrollNotification>(
                      onNotification: onScroll,
                      child: ListView.builder(
                        controller: scroll,
                        shrinkWrap: true,
                        itemExtent: ReferencePicker.rowHeight,
                        itemCount: entries.length,
                        itemBuilder: (context, index) => _EntryRow(
                          entry: entries[index],
                          multi: model.isMulti,
                          chosen: model.isChosen(entries[index]),
                          highlighted: index == model.highlighted,
                          onTap: () => onTapEntry(entries[index]),
                          onHover: () => model.highlight(index),
                        ),
                      ),
                    ),
            ),
            if (entries.isNotEmpty && model.isLoading) const _EmptyLine(loading: true),
            if (model.isMulti)
              _MultiFooter(saving: model.isSaving, onClear: onClear, onSave: onSave),
          ],
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.focusNode, required this.onChanged});

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      style: TextStyle(color: palette.text, fontSize: palette.smallFontSize),
      decoration: InputDecoration(
        hintText: 'Search…',
        isDense: true,
        filled: true,
        fillColor: palette.field,
        prefixIcon: Icon(Icons.search, size: 16.0, color: palette.mutedText),
        prefixIconConstraints: const BoxConstraints(minWidth: 28.0),
        border: OutlineInputBorder(borderSide: BorderSide(color: palette.border)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.multi,
    required this.chosen,
    required this.highlighted,
    required this.onTap,
    required this.onHover,
  });

  final ReferencePickerEntry entry;
  final bool multi;
  final bool chosen;
  final bool highlighted;
  final VoidCallback onTap;
  final VoidCallback onHover;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final small = TextStyle(color: palette.text, fontSize: palette.smallFontSize);
    final IconData mark;
    if (multi) {
      mark = chosen ? Icons.check_box : Icons.check_box_outline_blank;
    } else {
      mark = chosen ? Icons.radio_button_checked : Icons.radio_button_unchecked;
    }
    final text = switch (entry) {
      NoneEntry() => Text(
        'None (empty)',
        style: small.copyWith(fontStyle: FontStyle.italic, color: palette.mutedText),
      ),
      ChoiceEntry(:final choice) => Row(
        children: [
          Flexible(
            child: Text(
              choice.keyText,
              overflow: TextOverflow.ellipsis,
              style: small.copyWith(fontFamily: palette.monoFontFamily),
            ),
          ),
          if (choice.label != null) ...[
            const SizedBox(width: 10.0),
            Expanded(
              child: Text(
                choice.label!,
                overflow: TextOverflow.ellipsis,
                style: small.copyWith(color: palette.mutedText),
              ),
            ),
          ],
        ],
      ),
    };
    return MouseRegion(
      onEnter: (_) => onHover(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          color: highlighted ? palette.rowHover : null,
          padding: const EdgeInsets.symmetric(horizontal: 8.0),
          child: Row(
            children: [
              Icon(mark, size: 14.0, color: chosen ? palette.accent : palette.mutedText),
              const SizedBox(width: 8.0),
              Expanded(child: text),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProblemLine extends StatelessWidget {
  const _ProblemLine({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
      child: SelectableText(
        message,
        style: TextStyle(
          color: scheme.onErrorContainer,
          fontSize: AppPalette.of(context).smallFontSize,
        ),
      ),
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Text(
        loading ? 'Loading…' : 'No matches',
        style: TextStyle(color: palette.mutedText, fontSize: palette.smallFontSize),
      ),
    );
  }
}

class _MultiFooter extends StatelessWidget {
  const _MultiFooter({required this.saving, required this.onClear, required this.onSave});

  final bool saving;
  final VoidCallback onClear;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.border)),
      ),
      padding: const EdgeInsets.all(6.0),
      child: Row(
        children: [
          AppButton(onPressed: saving ? null : onClear, child: const Text('Clear')),
          const Spacer(),
          AppButton(onPressed: saving ? null : onSave, child: Text(saving ? 'Saving…' : 'Save')),
        ],
      ),
    );
  }
}
