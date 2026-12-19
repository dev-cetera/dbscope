import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Page;
import 'package:widgets/widgets.dart';

import '../catalog/column_reference.dart';
import '../catalog/schema_catalog.dart';
import '../connection/registry.dart';
import '../db/cell_write_outcome.dart';
import '../db/dml.dart';
import '../db/edit_policy.dart';
import '../db/executor.dart';
import '../db/write_rules.dart';
import '../grid/data_grid.dart';
import '../grid/reference/reference_columns.dart';
import '../grid/reference/reference_picker.dart';
import '../grid/row_dialog.dart';
import '../inspector/grid_with_inspector.dart';
import '../inspector/result_inspector_panel.dart';
import '../meta/charts/chart_view.dart';
import '../meta/masked_value.dart';
import '../meta/meta_cache.dart';
import '../meta/meta_models.dart';
import '../meta/named_query/named_query_tab.dart';
import '../meta/ui/action_trust.dart';
import '../meta/ui/description_tooltip.dart';
import '../meta/ui/meta_column_header.dart';
import '../meta/ui/meta_dialogs.dart';
import '../meta/ui/meta_menu.dart';
import '../navigator/navigator_tab.dart';
import '../query/cancel_token.dart';
import '../query/pager.dart';
import '../query/reference_choices.dart';
import '../query/runner.dart';
import '../shell/app_state.dart';
import '../util/pg_errors.dart';
import '../util/sql_quote.dart';

class TableTabView extends StatefulWidget {
  const TableTabView({super.key, required this.tab});
  final TableTab tab;

  @override
  State<TableTabView> createState() => _TableTabViewState();
}

class _TableTabViewState extends State<TableTabView> {
  /// Longest cell value (in characters) shown in a link title before it
  /// is cut with an ellipsis.
  static const _kShortValueMaxLength = 24;

  KeysetPager? _pager;
  Timer? _autoRefreshTimer;
  final _gridController = DataGridController();

  /// Background fetch of the page after the one currently rendered.
  /// Non-null while a prefetch is in flight or its result is waiting to
  /// be consumed by [_loadMore]. Single-slot — the pager is not safe for
  /// concurrent fetchNext calls.
  Future<Page>? _nextPagePrefetch;

  /// Hard cap on the in-memory row buffer. A billion-row table will not
  /// fit in RAM and the grid holds every row we hand it. When the buffer
  /// exceeds this, we drop the oldest [_trimChunk] rows and adjust the
  /// scroll offset to keep the viewport stable.
  ///
  /// 50k rows × ~10 cols × ~50 bytes ≈ 25 MB — generous on desktop and
  /// large enough that ordinary up-down scrolling within a session
  /// stays inside the buffer. Scrolling further back requires Refresh
  /// or Jump-to-PK.
  static const _maxBufferedRows = 50000;
  static const _trimChunk = 5000;

  /// The metadata snapshot this table was last loaded under. When the
  /// metadata reloads (or "View as…" switches roles) the access decisions
  /// may change, so the table reloads.
  Object? _loadedUnder;

  void _onMetadataChanged() {
    if (!mounted) return;
    final current = MetadataCache.instance.snapshotFor(
      widget.tab.connectionId,
    );
    if (current == null || identical(current, _loadedUnder)) return;
    if (current.status != MetaLoadStatus.ready) return;
    _loadedUnder = current;
    unawaited(_load());
  }

  /// Bumped by every [_load]; a load that finishes after a newer one
  /// started discards its result (older policy, older sort/filter).
  var _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    MetadataCache.instance.addListener(_onMetadataChanged);
    _lastReadOnly = _readOnly();
    ConnectionRegistry.instance.addListener(_onRegistryChanged);
    _loadedUnder = widget.tab.loadedUnder;
    final current = MetadataCache.instance.snapshotFor(widget.tab.connectionId);
    if (widget.tab.data != null &&
        current != null &&
        current.status == MetaLoadStatus.ready &&
        !identical(current, widget.tab.loadedUnder)) {
      // Revisited after the policy changed: reload under the current one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onMetadataChanged();
      });
    }
    if (widget.tab.data == null && widget.tab.error == null) {
      // Defer: _load() calls AppState.notifyChange() synchronously, which
      // would fire setState on ancestor listeners while their build is in
      // flight if we ran during initState.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
    _setupAutoRefresh();
  }

  @override
  void didUpdateWidget(covariant TableTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab.autoRefresh != widget.tab.autoRefresh) {
      _setupAutoRefresh();
    }
  }

  @override
  void dispose() {
    MetadataCache.instance.removeListener(_onMetadataChanged);
    ConnectionRegistry.instance.removeListener(_onRegistryChanged);
    _autoRefreshTimer?.cancel();
    _referencePicker?.columns.dispose();
    super.dispose();
  }

  void _setupAutoRefresh() {
    _autoRefreshTimer?.cancel();
    final interval = widget.tab.autoRefresh.duration;
    if (interval != null) {
      _autoRefreshTimer = Timer.periodic(interval, (_) => _autoRefreshTick());
    }
  }

  Future<void> _autoRefreshTick() async {
    final tab = widget.tab;
    if (tab.isLoading || tab.isLoadingMore) return;
    final data = tab.data;
    if (data == null) return;
    // Refresh first page only; the user can scroll again. Preserves the
    // page-1 invariant from the plan without doing a visible-range diff.
    await _load();
  }

  DbExecutor? _executor() => ConnectionRegistry.instance.connectionFor(widget.tab.connectionId);

  bool _readOnly() => ConnectionRegistry.instance.isReadOnlyFor(widget.tab.connectionId);

  /// Labels and the picker for the table's reference columns, for the
  /// current foreign keys and columns; rebuilt when either list changes
  /// (a reload brings new ones, so labels are read afresh).
  ReferencePickerHost? _referencePicker;
  List<ForeignKey>? _referencesFromKeys;
  List<ColumnInfo>? _referencesFromColumns;

  ReferencePickerHost? _currentReferencePicker() {
    final tab = widget.tab;
    if (identical(tab.foreignKeys, _referencesFromKeys) &&
        identical(tab.catalogColumns, _referencesFromColumns)) {
      return _referencePicker;
    }
    final previous = _referencePicker?.columns;
    // Cells of the previous grid still listen until this frame ends.
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
    _referencesFromKeys = tab.foreignKeys;
    _referencesFromColumns = tab.catalogColumns;
    final references = resolveColumnReferences(
      schema: tab.schema,
      table: tab.table,
      columns: tab.catalogColumns,
      foreignKeys: tab.foreignKeys,
    );
    if (references.byColumn.isEmpty) return _referencePicker = null;
    return _referencePicker = ReferencePickerHost(
      columns: ReferenceColumns(references: references, loadChoices: _loadReferenceChoices),
      write: (rowIdx, column, newValueRaw) =>
          _writeCell(GridEditEvent(rowIdx, column, null, newValueRaw)),
    );
  }

  Future<ReferenceChoicesLoad> _loadReferenceChoices(ColumnReference reference) async {
    final executor = _executor();
    if (executor == null) {
      return const ReferenceChoicesUnavailable('The connection is closed.');
    }
    return ReferenceChoiceSource.load(
      conn: executor,
      reference: reference,
      profile: ConnectionRegistry.instance.profileById(widget.tab.connectionId),
    );
  }

  /// Read-only state the current edit policies were built under.
  late bool _lastReadOnly;

  /// The connection's read-only flag can flip mid-session (the footer
  /// toggle, another window). The edit policies bake it in at load time, so
  /// reload when it changes; the grid's own `readOnly` follows on rebuild.
  void _onRegistryChanged() {
    final readOnly = _readOnly();
    if (readOnly == _lastReadOnly) return;
    _lastReadOnly = readOnly;
    if (!mounted) return;
    setState(() {});
    if (widget.tab.data != null) unawaited(_load());
  }

  Future<void> _load() async {
    final executor = _executor();
    if (executor == null) {
      setState(() => widget.tab.error = 'No connection.');
      return;
    }
    final generation = ++_loadGeneration;
    final loadedUnder = MetadataCache.instance.snapshotFor(
      widget.tab.connectionId,
    );
    final token = CancelToken();
    setState(() {
      widget.tab.isLoading = true;
      // A load-more still in flight from the previous pager bails on
      // the generation check without clearing its flag.
      widget.tab.isLoadingMore = false;
      widget.tab.error = null;
      widget.tab.cancelToken = token;
    });
    AppState.instance.notifyChange();
    // Any prefetch from a prior pager is now stale — drop the reference
    // and let it complete into the void. The new pager replaces _pager
    // below, so the old future's result would be discarded anyway.
    _dropPrefetch();
    try {
      _lastReadOnly = _readOnly();
      final loader = TableLoader(executor, connectionReadOnly: _lastReadOnly);
      final profile = ConnectionRegistry.instance.profileById(
        widget.tab.connectionId,
      );
      final result = await loader.loadTable(
        schema: widget.tab.schema,
        table: widget.tab.table,
        profile: profile,
        showDeleted: widget.tab.showDeleted,
        sortColumn: widget.tab.sort?.column,
        descending: widget.tab.sort?.descending ?? false,
        cancelToken: token,
        baseWhere: widget.tab.metaFilter?.where,
        baseWhereParams: widget.tab.metaFilter?.params ?? const [],
        defaultFilterTrusted: _metadataSqlTrusted(),
      );
      if (!mounted || generation != _loadGeneration) return;
      _pager = result.pager;
      widget.tab.loadedUnder = loadedUnder;
      _loadedUnder = loadedUnder;
      // First load seeds the collapsed columns from access-control
      // `default_hidden`; after that the user's choice sticks.
      widget.tab.hiddenColumns ??= {
        for (final column in result.columns)
          if (column.defaultHidden) column.name,
      };
      final newData = _gridDataFor(
        result.columns,
        result.firstRows,
        pk: result.pkColumns,
        indexed: result.indexedColumns,
      );
      setState(() {
        widget.tab.data = newData;
        widget.tab.elapsed = result.elapsed;
        widget.tab.isLoading = false;
        widget.tab.cancelToken = null;
        widget.tab.pkColumns = result.pkColumns;
        widget.tab.indexedColumns = result.indexedColumns;
        widget.tab.catalogColumns = result.columns;
        widget.tab.editPolicies = result.editPolicies;
        widget.tab.hasNextPage = !result.pager.isDone;
        widget.tab.effectiveSoftDeleteColumn = result.effectiveSoftDeleteColumn;
        widget.tab.tenantFilterApplied = result.tenantFilterApplied;
        widget.tab.tableAccess = result.tableAccess;
        widget.tab.privileges = result.privileges;
        widget.tab.defaultFilterApplied = result.defaultFilterApplied;
        widget.tab.defaultFilterPending = result.defaultFilterPending;
        widget.tab.hardDeleteRefusal = result.hardDeleteRefusal;
        widget.tab.deleteRefusal = result.deleteRefusal;
        widget.tab.returningList = result.returningList;
        if (widget.tab.sort == null && result.effectiveSort != null) {
          widget.tab.sort = TableSortState(
            result.effectiveSort!.column,
            descending: result.effectiveSort!.descending,
          );
        }
      });
      // FKs are a one-time per-database query — load them lazily.
      if (widget.tab.foreignKeys.isEmpty) {
        unawaited(_loadForeignKeys(executor));
      }
      // Reset the grid to the fresh column/row set. This is the only
      // place a full rebuild happens (sort change, table open, refresh).
      if (_gridController.isAttached) {
        _gridController.replaceAll(newData);
      }
      // First page is on screen; start fetching the next one in the
      // background so the user's first scroll-to-bottom resolves with
      // no network wait.
      _kickPrefetch();
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        widget.tab.error = classify(e).message;
        widget.tab.isLoading = false;
        widget.tab.cancelToken = null;
      });
    } finally {
      AppState.instance.notifyChange();
    }
  }

  GridData _gridDataFor(
    List<ColumnInfo> columns,
    List<List<Object?>> rows, {
    required List<String> pk,
    required Set<String> indexed,
  }) {
    final hidden = widget.tab.hiddenColumns ?? const <String>{};
    return GridData(
      columns: [
        for (final column in columns)
          gridColumn(
            name: column.name,
            type: column.type,
            typeName: column.typeName,
            primaryKey: pk.contains(column.name),
            indexed: indexed.contains(column.name),
            hidden: hidden.contains(column.name),
            marker: column.isMasked ? '••' : null,
          ),
      ],
      rows: rows,
    );
  }

  /// Fire a non-awaited fetch for the page after the current tail and
  /// stash the Future. The pager isn't safe for concurrent fetchNext,
  /// so this is a no-op if one is already in flight or its result is
  /// still waiting to be consumed.
  void _kickPrefetch() {
    if (!mounted) return;
    final pager = _pager;
    if (pager == null || pager.isDone) return;
    if (_nextPagePrefetch != null) return;
    _nextPagePrefetch = pager.fetchNext(cancelToken: _pageFetchToken());
  }

  /// Forget an unconsumed prefetch. `ignore()` so a stale one that
  /// later fails doesn't surface as an unhandled async error.
  void _dropPrefetch() {
    _nextPagePrefetch?.ignore();
    _nextPagePrefetch = null;
  }

  /// The tab's token for page fetches. A cancelled one is replaced, or
  /// after a Stop every later page fetch would be cancelled on arrival
  /// and come back empty.
  CancelToken _pageFetchToken() {
    final current = widget.tab.cancelToken;
    final token = current == null || current.isCancelled ? CancelToken() : current;
    widget.tab.cancelToken = token;
    return token;
  }

  Future<void> _loadMore() async {
    final pager = _pager;
    if (pager == null || pager.isDone) return;
    // Mid-reload, _pager is still the old one; its pages don't belong
    // to the result set that's about to replace it.
    if (widget.tab.isLoading || widget.tab.isLoadingMore) return;
    final generation = _loadGeneration;
    final token = _pageFetchToken();
    widget.tab.isLoadingMore = true;
    AppState.instance.notifyChange();
    try {
      // Consume an in-flight prefetch if we have one; otherwise issue
      // the fetch synchronously. Either way only one fetchNext is in
      // flight on the pager at a time.
      final pendingFuture = _nextPagePrefetch ?? pager.fetchNext(cancelToken: token);
      _nextPagePrefetch = null;
      final page = await pendingFuture;
      // A reload started while this page was in flight; it belongs to
      // the old pager.
      if (!mounted || generation != _loadGeneration) return;
      final existing = widget.tab.data;
      if (existing == null) return;
      // Mutate the row buffer in place and notify the grid via the
      // controller so it does O(delta) work instead of rebuilding all
      // accumulated rows. Without this, scrolling N pages is O(N²)
      // and the in-memory buffer grows unbounded.
      existing.rows.addAll(page.rows);
      _gridController.appendRows(page.rows);

      // Enforce sliding window. The grid holds every row we hand it,
      // so an audit table with billions of rows would collapse memory
      // without a cap. Trim in chunks of at least `_trimChunk` so we
      // are not paying the trim cost every page.
      if (existing.rows.length > _maxBufferedRows) {
        final overflow = existing.rows.length - _maxBufferedRows;
        final actual = math.max(overflow, _trimChunk);
        existing.rows.removeRange(0, actual);
        _gridController.removeFirstRows(actual);
      }

      setState(() {
        widget.tab.hasNextPage = !pager.isDone;
        widget.tab.isLoadingMore = false;
      });
      // Start fetching the page after the one we just appended so the
      // next scroll-to-bottom is instant.
      _kickPrefetch();
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      // The slot was emptied before the await, so the next attempt
      // issues a fresh request. Without the toast the table would look as if
      // it simply ended here.
      setState(() => widget.tab.isLoadingMore = false);
      showToast(context, 'Could not load more rows: ${classify(e).message}');
    }
    AppState.instance.notifyChange();
  }

  Future<void> _onSort(GridSortEvent event) async {
    final masked = widget.tab.catalogColumns.any(
      (column) => column.name == event.column && column.isMasked,
    );
    if (masked) {
      showToast(
        context,
        '"${event.column}" is masked for you, so it cannot be sorted.',
      );
      return;
    }
    final indexed = widget.tab.indexedColumns;
    final isFast = indexed.contains(event.column) || widget.tab.pkColumns.contains(event.column);
    if (!isFast) {
      final ok = await confirmDialog(
        context,
        title: 'Sort on unindexed column?',
        message:
            'Column "${event.column}" is not indexed. '
            'Sorting may be slow on large tables.',
        confirmLabel: 'Continue',
      );
      if (!ok) return;
    }
    setState(() {
      widget.tab.sort = TableSortState(
        event.column,
        descending: event.descending,
      );
    });
    await _load();
  }

  /// The grid's inline edit: the grid already shows the typed value, so a
  /// refused or stale write reloads the table to put the real one back.
  Future<void> _onCellEdit(GridEditEvent event) async {
    final outcome = await _writeCell(event);
    if (!mounted) return;
    switch (outcome) {
      case CellWriteSaved():
        return;
      case CellWriteNotAllowed(:final message):
        showToast(context, message);
      case CellWriteRefused(:final message):
        showToast(context, message);
        await _load();
      case CellWriteStale(:final message):
        showToast(context, message);
        await _load();
    }
  }

  /// Writes one cell through [CellEditor.updateCell] and keeps the grid in
  /// step. Returns how it ended instead of showing it, so the inline edit
  /// and the reference picker each show it their own way. A stale write
  /// reloads the table here, for every caller.
  Future<CellWriteOutcome> _writeCell(GridEditEvent event) async {
    final tab = widget.tab;
    final data = tab.data;
    if (data == null) {
      return const CellWriteNotAllowed('The table is still loading.');
    }
    if (_readOnly()) {
      return const CellWriteNotAllowed('This connection is read-only.');
    }
    final policy = tab.editPolicies.firstWhere(
      (editPolicy) => editPolicy.column == event.column,
      orElse: () => EditPolicy(
        schema: tab.schema,
        table: tab.table,
        pkColumns: tab.pkColumns,
        column: event.column,
        type: data.columns.firstWhere((column) => column.name == event.column).pgType,
        typeName: data.columns.firstWhere((column) => column.name == event.column).typeName,
        nullable: true,
        isGenerated: false,
        isIdentity: false,
        readOnly: true,
        multiLine: false,
        nullIfBlank: true,
      ),
    );
    if (policy.readOnly) {
      return CellWriteNotAllowed(policy.readOnlyReason ?? '"${policy.column}" is read-only.');
    }
    final invalid = policy.validate(event.newValueRaw);
    if (invalid != null) return CellWriteNotAllowed(invalid);

    final executor = _executor();
    if (executor == null) {
      return const CellWriteNotAllowed('The connection is closed.');
    }

    final rowValues = data.rows[event.rowIdx];
    final columnIndex = data.columns.indexWhere(
      (column) => column.name == event.column,
    );
    final oldValue = rowValues[columnIndex];

    final pkValues = <String, Object?>{};
    for (final primaryKey in policy.pkColumns) {
      final index = data.columns.indexWhere(
        (column) => column.name == primaryKey,
      );
      pkValues[primaryKey] = rowValues[index];
    }
    try {
      final editor = CellEditor(executor);
      final result = await editor.updateCell(
        policy: policy,
        pkValues: pkValues,
        oldValue: oldValue,
        newValueRaw: event.newValueRaw,
      );
      if (result.affectedRows == 0) {
        if (mounted) await _load();
        return const CellWriteStale(
          'Value changed since you loaded it. The table has been refreshed.',
        );
      }
      // Mutate the row in place and push it to the grid, which repaints
      // the cell: an inline edit shows the parsed value, and a value from
      // a dialog or the reference picker shows at all.
      data.rows[event.rowIdx][columnIndex] = result.newValue;
      if (mounted) {
        _gridController.updateCell(event.rowIdx, event.column, result.newValue);
      }
      return const CellWriteSaved();
    } catch (e) {
      return CellWriteRefused(await _describeWriteError(executor, 'Update', e));
    }
  }

  /// Surface a write error as a toast.
  Future<void> _showWriteError(
    DbExecutor? executor,
    String verb,
    Object error,
  ) async {
    final message = await _describeWriteError(executor, verb, error);
    if (!mounted) return;
    showToast(context, message);
  }

  /// A write error in words. For CHECK-violations (code 23514) we look
  /// up the constraint definition so the user sees *what* rule fired
  /// instead of just its name. Best-effort — falls back to the plain
  /// classified message when the catalog lookup misses or errors.
  Future<String> _describeWriteError(
    DbExecutor? executor,
    String verb,
    Object error,
  ) async {
    final classified = classify(error);
    var message = '$verb failed: ${classified.message}';
    if (classified.kind == PgErrorKind.checkViolation &&
        classified.constraintName != null &&
        executor != null) {
      try {
        final checkDefinition =
            await SchemaCatalog(
              executor,
            ).lookupCheckDefinition(
              schema: widget.tab.schema,
              table: widget.tab.table,
              constraintName: classified.constraintName!,
            );
        if (checkDefinition != null && checkDefinition.isNotEmpty) {
          message = '$message\n→ $checkDefinition';
        }
      } catch (_) {
        // Best-effort enrichment — fall back to the base message.
      }
    }
    return message;
  }

  Future<void> _deleteRow(int rowIndex) async {
    final tab = widget.tab;
    final data = tab.data;
    if (data == null) return;
    if (tab.pkColumns.isEmpty) {
      showToast(context, 'Cannot delete: table has no primary key.');
      return;
    }
    if (_readOnly()) {
      showToast(context, 'This connection is read-only.');
      return;
    }
    final executor = _executor();
    if (executor == null) return;

    final rowValues = data.rows[rowIndex];
    final pkValues = <String, Object?>{};
    final pkSummary = <String>[];
    for (final primaryKey in tab.pkColumns) {
      final index = data.columns.indexWhere(
        (column) => column.name == primaryKey,
      );
      pkValues[primaryKey] = rowValues[index];
      pkSummary.add('$primaryKey = ${rowValues[index]}');
    }
    // Shared with the Navigator: access, metadata `danger`, masked keys.
    final refusal = writeRulesFor(
      executor,
      schema: tab.schema,
      table: tab.table,
      columns: tab.catalogColumns,
      pkColumns: tab.pkColumns,
      privileges: tab.privileges,
      profile: ConnectionRegistry.instance.profileById(tab.connectionId),
    ).whyNoDelete(pkColumns: tab.pkColumns, pkValues: pkValues);
    if (refusal != null) {
      showToast(context, refusal);
      return;
    }
    final softDeleteColumn = tab.effectiveSoftDeleteColumn;
    final ok = await confirmDialog(
      context,
      title: softDeleteColumn == null ? 'Delete row?' : 'Soft-delete row?',
      message: softDeleteColumn == null
          ? 'WHERE ${pkSummary.join(' AND ')}'
          : 'UPDATE ${tab.schema}.${tab.table} SET $softDeleteColumn = CURRENT_TIMESTAMP\n'
                'WHERE ${pkSummary.join(' AND ')}',
      confirmLabel: softDeleteColumn == null ? 'Delete' : 'Soft-delete',
      destructive: true,
    );
    if (!ok) return;
    try {
      final editor = CellEditor(executor);
      final affected = softDeleteColumn == null
          ? await editor.deleteRow(
              schema: tab.schema,
              table: tab.table,
              pkColumns: tab.pkColumns,
              pkValues: pkValues,
            )
          : await editor.softDeleteRow(
              schema: tab.schema,
              table: tab.table,
              pkColumns: tab.pkColumns,
              pkValues: pkValues,
              deletedColumn: softDeleteColumn,
            );
      if (!mounted) return;
      if (affected == 0) {
        showToast(context, 'Row already gone.');
      }
      // When "Show deleted" is on, soft-deleted rows stay visible (just
      // with a stamped tombstone). Remove from the grid only when the
      // filter would have hidden them — hard delete or soft delete with
      // showDeleted off.
      if (softDeleteColumn == null || !tab.showDeleted) {
        data.rows.removeAt(rowIndex);
        _gridController.removeRowAt(rowIndex);
      } else {
        // Soft-deleted in place — refresh just this row so the grid
        // shows the new deleted_at timestamp.
        await _load();
      }
    } catch (e) {
      if (!mounted) return;
      await _showWriteError(
        _executor(),
        softDeleteColumn == null ? 'Delete' : 'Soft-delete',
        e,
      );
    }
  }

  Future<void> _insertRow() async {
    final tab = widget.tab;
    if (_readOnly()) {
      showToast(context, 'This connection is read-only.');
      return;
    }
    if (tab.editPolicies.isEmpty) return;
    final insertExecutor = _executor();
    if (insertExecutor == null) return;
    final insertRefusal = writeRulesFor(
      insertExecutor,
      schema: tab.schema,
      table: tab.table,
      columns: tab.catalogColumns,
      pkColumns: tab.pkColumns,
      privileges: tab.privileges,
    ).whyNoInsert(pkColumns: tab.pkColumns);
    if (insertRefusal != null) {
      showToast(context, insertRefusal);
      return;
    }
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => InsertRowDialog(
        policies: tab.editPolicies,
        referenceColumns: _currentReferencePicker()?.columns,
      ),
    );
    if (values == null) return;
    final executor = _executor();
    if (executor == null) return;
    try {
      final editor = CellEditor(executor);
      final returned = await editor.insertRow(
        schema: tab.schema,
        table: tab.table,
        editable: tab.editPolicies.where((policy) => !policy.readOnly).toList(),
        values: values,
        returning: tab.returningList,
      );
      final inserted = maskInsertedRow(returned, {
        for (var i = 0; i < tab.catalogColumns.length; i++)
          if (tab.catalogColumns[i].isMasked) i,
      });
      if (!mounted) return;
      final data = tab.data;
      if (data != null) {
        data.rows.insert(0, inserted);
        _gridController.prependRow(inserted);
      }
    } catch (e) {
      if (!mounted) return;
      await _showWriteError(_executor(), 'Insert', e);
    }
  }

  Future<void> _exactCount() async {
    final executor = _executor();
    if (executor == null) return;
    final tab = widget.tab;
    setState(() => tab.exactRows = null);
    try {
      final catalog = SchemaCatalog(executor);
      final count = await catalog.exactCount(tab.schema, tab.table);
      if (!mounted) return;
      setState(() {
        tab.exactRows = count;
        tab.estimatedRows = count;
      });
      AppState.instance.notifyChange();
    } catch (e) {
      if (!mounted) return;
      showToast(context, classify(e).message);
    }
  }

  Future<void> _loadForeignKeys(DbExecutor executor) async {
    try {
      final foreignKeys = await SchemaCatalog(executor).listForeignKeys();
      if (!mounted) return;
      setState(() => widget.tab.foreignKeys = foreignKeys);
      AppState.instance.notifyChange();
    } catch (_) {
      // FK loading is best-effort; the grid renders fine without it.
    }
  }

  void _followLink(ForeignKey foreignKey, {required bool incoming}) {
    final data = widget.tab.data;
    final selectedIndex = widget.tab.selectedRowIndex;
    if (data == null || selectedIndex == null) return;
    final row = data.rows[selectedIndex];

    if (incoming) {
      // Inbound: spin up a query tab that selects the rows pointing at
      // this row. Self-contained SQL (literal embedded) so Re-run from
      // the editor works without param-binding context.
      final primaryKeyIndex = data.columns.indexWhere(
        (column) => column.name == foreignKey.toColumn,
      );
      if (primaryKeyIndex < 0) return;
      final pkValue = row[primaryKeyIndex];
      if (pkValue is MaskedValue) {
        showToast(
          context,
          "That value is masked for you, so it can't be followed.",
        );
        return;
      }
      final executor = _executor();
      if (executor == null) return;
      final title =
          '${foreignKey.fromTable} where ${foreignKey.fromColumn} = ${_shortValue(pkValue)}';
      final policy = MetadataCache.instance.policyForExecutor(executor);
      if (!policy.can(Capability.query)) {
        // No free SQL for this role: show the referencing rows read-only,
        // with the same column access as the referencing table.
        AppState.instance.openTab(
          NamedQueryTab.adHoc(
            connectionId: widget.tab.connectionId,
            label: title,
            sql:
                'SELECT * FROM ${quoteQualified(foreignKey.fromSchema, foreignKey.fromTable)} '
                'WHERE ${quoteIdent(foreignKey.fromColumn)} = @ref',
            boundParams: {'ref': pkValue},
            accessTable: (
              schema: foreignKey.fromSchema,
              table: foreignKey.fromTable,
            ),
            fromMetadata: false,
          ),
        );
        return;
      }
      final sql =
          'SELECT * FROM ${quoteQualified(foreignKey.fromSchema, foreignKey.fromTable)}\n'
          'WHERE ${quoteIdent(foreignKey.fromColumn)} = ${quoteLiteral(pkValue)};';
      AppState.instance.newQueryTab(
        widget.tab.connectionId,
        initialSql: sql,
        title: title,
        autoRun: true,
      );
    } else {
      // Outbound: jump to the single linked row via the Navigator's
      // detail step (one row, FK chips ready to follow further).
      final fromIndex = data.columns.indexWhere(
        (column) => column.name == foreignKey.fromColumn,
      );
      if (fromIndex < 0) return;
      if (row[fromIndex] is MaskedValue) {
        showToast(
          context,
          "That value is masked for you, so it can't be followed.",
        );
        return;
      }
      final tab = NavigatorTab(connectionId: widget.tab.connectionId);
      tab.steps.add(
        RowDetailStep(
          schema: foreignKey.toSchema,
          table: foreignKey.toTable,
          pkColumns: [foreignKey.toColumn],
          pkValues: [row[fromIndex]],
        ),
      );
      AppState.instance.openTab(tab);
    }
  }

  String _shortValue(Object? value) {
    if (value == null) return 'NULL';
    final text = value.toString();
    return text.length <= _kShortValueMaxLength
        ? text
        : '${text.substring(0, _kShortValueMaxLength - 3)}…';
  }

  Future<void> _saveCellFromInspector(EditPolicy policy, Object? newRaw) async {
    final tab = widget.tab;
    final data = tab.data;
    final rowIndex = tab.selectedRowIndex;
    if (data == null || rowIndex == null) return;
    final columnIndex = data.columns.indexWhere(
      (column) => column.name == policy.column,
    );
    if (columnIndex < 0) return;
    final oldValue = data.rows[rowIndex][columnIndex];
    await _onCellEdit(
      GridEditEvent(rowIndex, policy.column, oldValue, newRaw),
    );
  }

  Future<CellWriteOutcome> _saveCellOutcomeFromInspector(
    EditPolicy policy,
    Object? newRaw,
  ) async {
    final tab = widget.tab;
    final data = tab.data;
    final rowIndex = tab.selectedRowIndex;
    if (data == null || rowIndex == null) {
      return const CellWriteStale('No row selected.');
    }
    final columnIndex = data.columns.indexWhere(
      (column) => column.name == policy.column,
    );
    if (columnIndex < 0) {
      return CellWriteNotAllowed('"${policy.column}" is not in the loaded grid.');
    }
    final oldValue = data.rows[rowIndex][columnIndex];
    return _writeCell(GridEditEvent(rowIndex, policy.column, oldValue, newRaw));
  }

  bool _metadataSqlTrusted() {
    final snapshot = MetadataCache.instance.snapshotFor(
      widget.tab.connectionId,
    );
    if (snapshot == null) return false;
    return MetaTrust.isTrusted(
      widget.tab.connectionId,
      snapshot.index,
      TrustScope.read,
    );
  }

  Future<void> _trustDefaultFilter() async {
    final ok = await ensureTrusted(
      context,
      widget.tab.connectionId,
      TrustScope.read,
    );
    if (ok && mounted) await _load();
  }

  Map<String, DisplaySpec> _displayByColumn() {
    final snapshot = MetadataCache.instance.snapshotFor(
      widget.tab.connectionId,
    );
    if (snapshot == null) return const {};
    return {
      for (final column in widget.tab.catalogColumns)
        column.name: snapshot.index.displayColumn(
          widget.tab.schema,
          widget.tab.table,
          column.name,
        ),
    };
  }

  Map<String, Object?> _rowMap(int rowIndex) {
    final data = widget.tab.data;
    if (data == null || rowIndex < 0 || rowIndex >= data.rows.length) {
      return const {};
    }
    final row = data.rows[rowIndex];
    return {
      for (var i = 0; i < data.columns.length; i++) data.columns[i].name: row[i],
    };
  }

  List<GridMenuEntry> _menuExtras(
    int rowIndex,
    int columnIndex,
    List<int> selectedRows,
  ) {
    final tab = widget.tab;
    final data = tab.data;
    if (data == null) return const [];
    final column = data.columns[columnIndex];
    final row = _rowMap(rowIndex);
    final click = MetaClickContext(
      connectionId: tab.connectionId,
      schema: tab.schema,
      table: tab.table,
      row: row,
      pkColumns: tab.pkColumns,
      column: column.name,
      columnType: column.pgType,
      cell: row[column.name],
      selection: [for (final selectedRow in selectedRows) _rowMap(selectedRow)],
    );
    return [
      for (final item in buildMetaMenuItems(context, click))
        GridMenuEntry(
          label: item.label,
          icon: item.icon,
          enabled: item.enabled,
          disabledReason: item.disabledReason,
          onSelected: item.onSelected,
          startsGroup: item.startsGroup,
        ),
      GridMenuEntry(
        label: 'Hide column "${column.name}"',
        icon: Icons.visibility_off_outlined,
        startsGroup: true,
        onSelected: () => _setHidden({
          ...?tab.hiddenColumns,
          column.name,
        }),
      ),
    ];
  }

  void _setHidden(Set<String> hidden) {
    final tab = widget.tab;
    setState(() {
      tab.hiddenColumns = hidden;
      // Keep the column specs in step: a remounted grid (switching tabs and
      // back) reads its hidden columns from them, not from the controller.
      final data = tab.data;
      if (data != null) {
        tab.data = GridData(
          columns: [
            for (final column in data.columns)
              gridColumn(
                name: column.name,
                type: column.pgType,
                typeName: column.typeName,
                primaryKey: column.primaryKey,
                indexed: column.indexed,
                defaultWidth: column.defaultWidth,
                hidden: hidden.contains(column.name),
                tooltip: column.tooltip,
                marker: column.marker,
              ),
          ],
          rows: data.rows,
        );
      }
    });
    _gridController.setHiddenColumns(hidden);
  }

  Future<void> _pickColumns() async {
    final tab = widget.tab;
    final hidden = {...?tab.hiddenColumns};
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AppFormDialog(
          title: 'Columns of ${tab.table}',
          width: 380.0,
          height: 480.0,
          submitLabel: 'Apply',
          onSubmit: () => Navigator.of(dialogContext).pop(hidden),
          content: Column(
            children: [
              for (final column in tab.catalogColumns)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: !hidden.contains(column.name),
                  title: Text(column.name),
                  subtitle: column.defaultHidden ? const Text('hidden by default') : null,
                  onChanged: (visible) => setDialogState(() {
                    if (visible ?? false) {
                      hidden.remove(column.name);
                    } else {
                      hidden.add(column.name);
                    }
                  }),
                ),
            ],
          ),
        ),
      ),
    );
    if (result != null) _setHidden(result);
  }

  @override
  Widget build(BuildContext context) {
    final tab = widget.tab;
    final readOnly = _readOnly();
    final snapshot = MetadataCache.instance.snapshotFor(tab.connectionId);
    final charts = snapshot?.index.chartsForTable(tab.schema, tab.table) ?? const <ChartSpec>[];
    final executor = _executor();
    final hasNoPrimaryKey = tab.pkColumns.isEmpty && tab.data != null;
    final appState = AppState.instance;
    final showInspector = !appState.propertyInspectorCollapsed;

    final gridArea = Column(
      children: [
        TableTabHeader(
          tab: tab,
          onRefresh: _load,
          onInsert: _insertRow,
          onExactCount: _exactCount,
          onAutoRefreshChanged: (interval) {
            setState(() => widget.tab.autoRefresh = interval);
            AppState.instance.notifyChange();
          },
          onViewModeChanged: (mode) {
            setState(() => widget.tab.viewMode = mode);
            AppState.instance.notifyChange();
          },
          onToggleInspector: AppState.instance.togglePropertyInspector,
          onToggleShowDeleted: () {
            setState(() => widget.tab.showDeleted = !widget.tab.showDeleted);
            unawaited(_load());
          },
          inspectorCollapsed: !showInspector,
          readOnly: readOnly,
          hasCharts: charts.isNotEmpty,
          onToggleCharts: () {
            setState(() => tab.chartsOpen = !tab.chartsOpen);
            AppState.instance.notifyChange();
          },
          onPickColumns: _pickColumns,
          onTrustDefaultFilter: _trustDefaultFilter,
          tableDescription: snapshot?.index.describeTable(tab.schema, tab.table).toMarkdown(),
        ),
        if (tab.chartsOpen && charts.isNotEmpty && executor != null)
          SizedBox(
            height: 236.0,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8.0),
              children: [
                for (final chart in charts)
                  Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: SizedBox(
                      width: 420.0,
                      child: MetaChartCard(
                        chart: chart,
                        executor: executor,
                        autoRun: tab.estimatedRows < kAutoRunChartRowLimit,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (hasNoPrimaryKey)
          const AppBanner(
            message:
                'This table has no primary key. Editing, insert, '
                'and delete are disabled.',
            severity: BannerSeverity.info,
          )
        else if (!readOnly && tab.privileges.notice != null)
          AppBanner(
            message: tab.privileges.notice!,
            severity: BannerSeverity.info,
          ),
        const Divider(height: 1.0),
        Expanded(
          child: DataGrid(
            key: ValueKey(tab.id),
            data: tab.data ?? const GridData(columns: [], rows: []),
            isLoading: tab.isLoading || tab.isLoadingMore,
            error: tab.error,
            editPolicies: tab.editPolicies,
            controller: _gridController,
            onCellEdit: hasNoPrimaryKey ? null : _onCellEdit,
            onDeleteRow: hasNoPrimaryKey ? null : _deleteRow,
            onSort: _onSort,
            onLoadMore: _loadMore,
            onRowSelected: (rowIndex) {
              if (widget.tab.selectedRowIndex == rowIndex) return;
              setState(() => widget.tab.selectedRowIndex = rowIndex);
              AppState.instance.notifyChange();
            },
            hasMore: tab.hasNextPage,
            viewMode: tab.viewMode,
            foreignKeys: tab.foreignKeys,
            schema: tab.schema,
            table: tab.table,
            onFollowLink: _followLink,
            displayByColumn: _displayByColumn(),
            referencePicker: _currentReferencePicker(),
            contextMenuExtras: _menuExtras,
            headerBuilder: (context, columnIndex, header) => MetaColumnHeader.forTable(
              connectionId: tab.connectionId,
              schema: tab.schema,
              table: tab.table,
              column: tab.data!.columns[columnIndex].name,
              columnType: tab.data!.columns[columnIndex].pgType,
              child: header,
            ),
          ),
        ),
      ],
    );

    final referencePicker = _currentReferencePicker();
    return GridWithInspector(
      grid: gridArea,
      inspector: ResultInspectorPanel(
        schema: tab.schema,
        table: tab.table,
        data: tab.data,
        selectedRowIndex: tab.selectedRowIndex,
        catalogColumns: tab.catalogColumns,
        editPolicies: tab.editPolicies,
        pkColumns: tab.pkColumns,
        foreignKeys: tab.foreignKeys,
        connectionId: tab.connectionId,
        onSave: _saveCellFromInspector,
        onSaveOutcome: _saveCellOutcomeFromInspector,
        referenceColumns: referencePicker?.columns,
        onFollowLink: _followLink,
      ),
    );
  }
}

class TableTabHeader extends StatelessWidget {
  const TableTabHeader({
    super.key,
    required this.tab,
    required this.onRefresh,
    required this.onInsert,
    required this.onExactCount,
    required this.onAutoRefreshChanged,
    required this.onViewModeChanged,
    required this.onToggleInspector,
    required this.onToggleShowDeleted,
    required this.inspectorCollapsed,
    required this.readOnly,
    required this.hasCharts,
    required this.onToggleCharts,
    required this.onPickColumns,
    required this.onTrustDefaultFilter,
    this.tableDescription,
  });
  final TableTab tab;
  final VoidCallback onRefresh;
  final VoidCallback onInsert;
  final VoidCallback onExactCount;
  final ValueChanged<AutoRefreshInterval> onAutoRefreshChanged;
  final ValueChanged<GridViewMode> onViewModeChanged;
  final VoidCallback onToggleInspector;
  final VoidCallback onToggleShowDeleted;
  final bool inspectorCollapsed;
  final bool readOnly;
  final bool hasCharts;
  final VoidCallback onToggleCharts;
  final VoidCallback onPickColumns;
  final VoidCallback onTrustDefaultFilter;

  /// Metadata description of the table, shown as the title's tooltip.
  final String? tableDescription;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final chartsTooltip = tab.chartsOpen ? 'Hide charts' : 'Show charts';
    final inspectorTooltip = inspectorCollapsed ? 'Show row inspector' : 'Hide row inspector';
    return PanelHeader(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      titleIcon: Icons.table_chart_outlined,
      title: tab.title,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if ((tableDescription ?? '').isNotEmpty) ...[
            DescriptionTooltip(
              markdown: tableDescription!,
              child: Icon(
                Icons.info_outline,
                size: 14.0,
                color: theme.hintColor,
              ),
            ),
            const SizedBox(width: 8.0),
          ],
          if (tab.tableAccess.level != AccessLevel.full) ...[
            _Badge(
              icon: Icons.shield_outlined,
              label: tab.tableAccess.level.name,
              tooltip: tab.tableAccess.reason,
              color: theme.colorScheme.secondaryContainer,
              foreground: theme.colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8.0),
          ],
          if (tab.metaFilter != null) ...[
            _Badge(
              icon: Icons.filter_alt,
              label: tab.metaFilter!.label,
              tooltip: tab.metaFilter!.where,
              color: theme.colorScheme.tertiaryContainer,
              foreground: theme.colorScheme.onTertiaryContainer,
            ),
            const SizedBox(width: 8.0),
          ],
          if (tab.defaultFilterPending) ...[
            Semantics(
              container: true,
              button: true,
              child: InkWell(
                onTap: onTrustDefaultFilter,
                child: _Badge(
                  icon: Icons.filter_list_off,
                  label: 'default filter off',
                  tooltip:
                      'The metadata defines a default filter for this table. '
                      "It applies once you trust this connection's metadata "
                      'SQL — click to review it.',
                  color: theme.colorScheme.errorContainer,
                  foreground: theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(width: 8.0),
          ],
          if (tab.defaultFilterApplied != null) ...[
            _Badge(
              icon: Icons.filter_list,
              label: 'default filter',
              tooltip: 'Metadata filter: ${tab.defaultFilterApplied}',
              color: theme.colorScheme.tertiaryContainer,
              foreground: theme.colorScheme.onTertiaryContainer,
            ),
            const SizedBox(width: 8.0),
          ],
          if (tab.tenantFilterApplied) ...[
            _Badge(
              icon: Icons.filter_alt_outlined,
              label: 'tenant',
              tooltip:
                  'A profile-level tenant filter is applied to this '
                  'table. Edit the connection to change it.',
              color: theme.colorScheme.tertiaryContainer,
              foreground: theme.colorScheme.onTertiaryContainer,
            ),
            const SizedBox(width: 8.0),
          ],
          if (tab.effectiveSoftDeleteColumn != null) ...[
            Tooltip(
              message: tab.showDeleted
                  ? 'Showing soft-deleted rows. Click to hide them.'
                  : 'Hiding soft-deleted rows (${tab.effectiveSoftDeleteColumn} IS NULL). '
                        'Click to include them.',
              child: Semantics(
                container: true,
                button: true,
                toggled: tab.showDeleted,
                child: InkWell(
                  onTap: onToggleShowDeleted,
                  borderRadius: BorderRadius.circular(palette.cornerRadius),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.0,
                      vertical: 1.0,
                    ),
                    decoration: BoxDecoration(
                      color: tab.showDeleted
                          ? theme.colorScheme.errorContainer
                          : theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(palette.cornerRadius),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          tab.showDeleted ? Icons.visibility : Icons.visibility_off,
                          size: 12.0,
                          color: tab.showDeleted
                              ? theme.colorScheme.onErrorContainer
                              : theme.colorScheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: 3.0),
                        Text(
                          tab.showDeleted ? 'deleted shown' : 'deleted hidden',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: tab.showDeleted
                                ? theme.colorScheme.onErrorContainer
                                : theme.colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8.0),
          ],
          if (tab.sort != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 6.0,
                vertical: 1.0,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(palette.cornerRadius),
              ),
              child: Text(
                'sort: ${tab.sort!.column} ${tab.sort!.descending ? "↓" : "↑"}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(width: 8.0),
          ],
          if (tab.exactRows == null) ...[
            TextButton.icon(
              icon: const Icon(Icons.numbers, size: 14.0),
              label: const Text('Exact count'),
              onPressed: onExactCount,
            ),
            const SizedBox(width: 4.0),
          ],
          InstantDropdown(
            items: [
              for (final mode in GridViewMode.values)
                InstantDropdownItem(
                  label: 'View: ${mode.label}',
                  selected: mode == tab.viewMode,
                  onSelected: () => onViewModeChanged(mode),
                ),
            ],
          ),
          const SizedBox(width: 6.0),
          InstantDropdown(
            items: [
              for (final interval in AutoRefreshInterval.values)
                InstantDropdownItem(
                  label: 'Auto: ${interval.label}',
                  selected: interval == tab.autoRefresh,
                  onSelected: () => onAutoRefreshChanged(interval),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6.0),
            child: SizedBox(
              height: 16.0,
              child: VerticalDivider(width: 1.0, color: palette.border),
            ),
          ),
          IconButton(
            tooltip: 'Columns…',
            icon: const Icon(Icons.view_column_outlined, size: 16.0, semanticLabel: 'Columns…'),
            onPressed: onPickColumns,
          ),
          if (hasCharts)
            IconButton(
              tooltip: chartsTooltip,
              icon: Icon(
                tab.chartsOpen ? Icons.insert_chart : Icons.insert_chart_outlined,
                size: 16.0,
                semanticLabel: chartsTooltip,
              ),
              onPressed: onToggleCharts,
            ),
          IconButton(
            tooltip: 'Insert row',
            icon: const Icon(Icons.add_circle_outline, size: 16.0, semanticLabel: 'Insert row'),
            onPressed:
                (readOnly ||
                    tab.isLoading ||
                    !tab.privileges.insert ||
                    !tab.tableAccess.level.atLeast(AccessLevel.full))
                ? null
                : onInsert,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh, size: 16.0, semanticLabel: 'Refresh'),
            onPressed: tab.isLoading ? null : onRefresh,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4.0),
            child: SizedBox(
              height: 16.0,
              child: VerticalDivider(width: 1.0, color: palette.border),
            ),
          ),
          IconButton(
            tooltip: inspectorTooltip,
            icon: Icon(
              inspectorCollapsed ? Icons.view_sidebar_outlined : Icons.view_sidebar,
              size: 16.0,
              semanticLabel: inspectorTooltip,
            ),
            onPressed: onToggleInspector,
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.color,
    required this.foreground,
  });
  final IconData icon;
  final String label;
  final String tooltip;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 1.0),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(palette.cornerRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.0, color: foreground),
            const SizedBox(width: 3.0),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(color: foreground),
            ),
          ],
        ),
      ),
    );
  }
}
