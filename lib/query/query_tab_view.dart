import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter/services.dart';
import 'package:widgets/widgets.dart';

import '../ai/sql_assistant.dart';
import '../catalog/dbml_cache.dart';
import '../connection/registry.dart';
import '../db/executor.dart';
import '../grid/data_grid.dart';
import '../grid/export.dart';
import '../grid/result_export.dart';
import '../inspector/grid_with_inspector.dart';
import '../inspector/result_inspector_panel.dart';
import '../meta/meta_cache.dart';
import '../meta/meta_models.dart';
import '../query/cancel_token.dart';
import '../query/history_store.dart';
import '../query/runner.dart';
import '../query/sql_editor.dart';
import '../shell/app_state.dart';
import '../util/pg_errors.dart';

/// How many recent queries the history rail lists.
const _kMaxRailHistoryEntries = 100;

class QueryTabView extends StatefulWidget {
  const QueryTabView({super.key, required this.tab});
  final QueryTab tab;

  @override
  State<QueryTabView> createState() => _QueryTabViewState();
}

class _QueryTabViewState extends State<QueryTabView> {
  List<HistoryEntry> _history = [];
  List<SavedQuery> _saved = [];
  late final TextEditingController _promptController;

  static const double _historyRailWidth = 220;

  @override
  void initState() {
    super.initState();
    _promptController = TextEditingController(text: widget.tab.prompt);
    DbmlCache.instance.addListener(_onCacheChanged);
    unawaited(_loadHistoryAndSaved());
    if (widget.tab.autoRun && widget.tab.data == null && !widget.tab.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.tab.autoRun = false;
        unawaited(_run());
      });
    }
  }

  @override
  void dispose() {
    _promptController.dispose();
    DbmlCache.instance.removeListener(_onCacheChanged);
    super.dispose();
  }

  void _onCacheChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadHistoryAndSaved() async {
    final history = await HistoryStore.instance.loadHistory(
      widget.tab.connectionId,
    );
    final saved = await HistoryStore.instance.loadSaved(
      widget.tab.connectionId,
    );
    if (!mounted) return;
    setState(() {
      _history = history;
      _saved = saved;
    });
  }

  DbExecutor? _executor() => ConnectionRegistry.instance.connectionFor(widget.tab.connectionId);

  /// [aiGenerated]: the SQL came from the assistant and runs without the
  /// user reading it first, so it runs through `executeReadOnly`: a
  /// read-only transaction on Postgres, `query_only` on local SQLite.
  /// Backends without transactions (pg-proxy, on-device sqflite) can't be
  /// fenced, so there `enforceReadOnly` (a lexical scan that refuses write
  /// keywords anywhere in the statement) is the only guard.
  Future<void> _run({bool aiGenerated = false}) async {
    // One run at a time: the Run button is disabled while loading, but
    // Cmd/Ctrl+Enter reaches here too, and two overlapping runs would share
    // `isLoading`/`cancelToken` and race their results onto the grid.
    if (widget.tab.isLoading) return;
    final executor = _executor();
    if (executor == null) {
      setState(() => widget.tab.error = 'No connection.');
      AppState.instance.notifyChange();
      return;
    }
    if (widget.tab.sql.trim().isEmpty) return;
    // Access control: free SQL can't be policed column by column, so it is
    // its own capability. Named queries are the alternative for roles
    // without it.
    final policy = MetadataCache.instance.policyForExecutor(executor);
    if (!policy.can(Capability.query)) {
      setState(
        () => widget.tab.error =
            'Your role on this connection cannot run free SQL (the query '
            'capability). Use the named queries under "Queries & dashboards".',
      );
      AppState.instance.notifyChange();
      return;
    }
    final token = CancelToken();
    setState(() {
      widget.tab.isLoading = true;
      widget.tab.error = null;
      widget.tab.cancelToken = token;
    });
    AppState.instance.notifyChange();
    try {
      final runner = QueryRunner(executor);
      final result = await runner.runSql(
        widget.tab.sql,
        cancelToken: token,
        readOnly: aiGenerated,
      );
      if (!mounted) return;
      setState(() {
        widget.tab.data = result.data;
        widget.tab.selectedRowIndex = null;
        widget.tab.elapsed = result.elapsed;
        widget.tab.truncated = result.truncated;
        widget.tab.isLoading = false;
        widget.tab.cancelToken = null;
      });
      try {
        await HistoryStore.instance.appendHistory(
          widget.tab.connectionId,
          widget.tab.sql,
        );
        await _loadHistoryAndSaved();
      } catch (e) {
        // The query itself succeeded; don't report a history-file
        // problem as a query error.
        debugPrint('Query history update failed: $e');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        widget.tab.error = classify(e).message;
        widget.tab.isLoading = false;
        widget.tab.cancelToken = null;
      });
    } finally {
      AppState.instance.notifyChange();
    }
  }

  Future<void> _askAi() async {
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty) return;
    final executor = _executor();
    if (executor == null) {
      showToast(context, 'Connect first.');
      return;
    }
    final tab = widget.tab;
    final token = CancelToken();
    setState(() {
      widget.tab.prompt = prompt;
      widget.tab.isAsking = true;
      widget.tab.error = null;
      widget.tab.cancelToken = token;
    });
    AppState.instance.notifyChange();
    try {
      final assistant = SqlAssistant(
        executor,
        profileId: widget.tab.connectionId,
      );
      // The abort trigger stops the provider request itself (so it stops
      // billing); untilCancelled also stops the wait on the schema and
      // model-list lookups before it, which can't be aborted.
      final sql = await untilCancelled(
        assistant.askSql(
          prompt,
          focusSchema: widget.tab.focusSchema,
          focusTable: widget.tab.focusTable,
          abortTrigger: token.whenCancelled,
        ),
        token,
      );
      if (sql == null) {
        // Stopped. The view may be gone by now, but the tab must still stop
        // counting as running.
        tab
          ..isAsking = false
          ..cancelToken = null;
        if (mounted) setState(() {});
        AppState.instance.notifyChange();
        return;
      }
      if (!mounted) return;
      setState(() {
        widget.tab.isAsking = false;
        widget.tab.cancelToken = null;
        widget.tab.sql = sql;
      });
      AppState.instance.notifyChange();
      await _run(aiGenerated: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        widget.tab.isAsking = false;
        widget.tab.cancelToken = null;
        widget.tab.error = 'AI: $e';
      });
      AppState.instance.notifyChange();
    }
  }

  Future<void> _save() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _SaveQueryDialog(initialName: widget.tab.savedName ?? ''),
    );
    if (!mounted || name == null || name.isEmpty) return;
    final list = List<SavedQuery>.from(_saved);
    final existingIndex = list.indexWhere((saved) => saved.name == name);
    final id = existingIndex >= 0
        ? list[existingIndex].id
        : DateTime.now().millisecondsSinceEpoch.toString();
    final entry = SavedQuery(id: id, name: name, sql: widget.tab.sql);
    if (existingIndex >= 0) {
      list[existingIndex] = entry;
    } else {
      list.add(entry);
    }
    await HistoryStore.instance.saveSaved(widget.tab.connectionId, list);
    if (!mounted) return;
    setState(() {
      _saved = list;
      widget.tab.savedName = name;
    });
    AppState.instance.notifyChange();
  }

  Future<void> _deleteSaved(SavedQuery query) async {
    final list = List<SavedQuery>.from(_saved)..removeWhere((saved) => saved.id == query.id);
    await HistoryStore.instance.saveSaved(widget.tab.connectionId, list);
    if (!mounted) return;
    setState(() => _saved = list);
  }

  /// Runs [save], one of the export buttons, once the role allows exports.
  Future<void> _export(Future<String?> Function() save) async {
    final executor = _executor();
    if (executor != null &&
        !MetadataCache.instance.policyForExecutor(executor).can(Capability.export)) {
      showToast(context, 'Your role on this connection cannot export.');
      return;
    }
    try {
      final path = await save();
      if (!mounted) return;
      if (path != null) showToast(context, 'Saved to $path');
    } catch (e) {
      if (!mounted) return;
      showToast(context, 'Export failed: $e');
    }
  }

  void _toggleHistoryRail() {
    setState(() {
      widget.tab.historyRailOpen = !widget.tab.historyRailOpen;
    });
    AppState.instance.notifyChange();
  }

  void _loadHistorySql(String sql) {
    setState(() => widget.tab.sql = sql);
    AppState.instance.notifyChange();
  }

  void _loadSavedQuery(SavedQuery query) {
    setState(() {
      widget.tab.sql = query.sql;
      widget.tab.savedName = query.name;
    });
    AppState.instance.notifyChange();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final tab = widget.tab;
    final hasResultData = tab.data != null;
    final historyTooltip = tab.historyRailOpen ? 'Hide history' : 'Show history';
    final inspectorTooltip = AppState.instance.propertyInspectorCollapsed
        ? 'Show row inspector'
        : 'Hide row inspector';
    return Column(
      children: [
        PanelHeader(
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
          titleIcon: Icons.code,
          title: 'Query',
          subtitle: tab.focusTable != null ? 'Focus: ${tab.focusSchema}.${tab.focusTable}' : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: historyTooltip,
                icon: Icon(
                  tab.historyRailOpen ? Icons.history : Icons.history_outlined,
                  size: 16.0,
                  semanticLabel: historyTooltip,
                ),
                onPressed: _toggleHistoryRail,
              ),
              IconButton(
                tooltip: 'Save query',
                icon: const Icon(
                  Icons.bookmark_add_outlined,
                  size: 16.0,
                  semanticLabel: 'Save query',
                ),
                onPressed: tab.sql.trim().isEmpty ? null : _save,
              ),
              IconButton(
                tooltip: 'Download .sql',
                icon: const Icon(
                  Icons.file_download_outlined,
                  size: 16.0,
                  semanticLabel: 'Download .sql',
                ),
                onPressed: tab.sql.trim().isEmpty
                    ? null
                    : () => _export(() => ResultExporter.exportSqlText(widget.tab.sql)),
              ),
              if (hasResultData) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: SizedBox(
                    height: 16.0,
                    child: VerticalDivider(width: 1.0, color: palette.border),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.table_chart_outlined, size: 14.0),
                  label: const Text('CSV'),
                  onPressed: () => _export(() => ResultExporter.exportCsv(widget.tab.data!)),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.data_object, size: 14.0),
                  label: const Text('JSON'),
                  onPressed: () => _export(() => ResultExporter.exportJson(widget.tab.data!)),
                ),
                for (final export in ResultExportRegistry.instance.all)
                  TextButton.icon(
                    icon: Icon(export.icon, size: 14.0),
                    label: Text(export.label),
                    onPressed: () => _export(() => export.save(widget.tab.data!)),
                  ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6.0),
                child: SizedBox(
                  height: 16.0,
                  child: VerticalDivider(width: 1.0, color: palette.border),
                ),
              ),
              FilledButton.icon(
                onPressed: tab.isLoading ? null : _run,
                icon: const Icon(Icons.play_arrow, size: 15.0),
                label: const Text('Run'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0.0, 26.0),
                  padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
                ),
              ),
              const SizedBox(width: 4.0),
              IconButton(
                tooltip: inspectorTooltip,
                icon: Icon(
                  AppState.instance.propertyInspectorCollapsed
                      ? Icons.view_sidebar_outlined
                      : Icons.view_sidebar,
                  size: 16.0,
                  semanticLabel: inspectorTooltip,
                ),
                onPressed: AppState.instance.togglePropertyInspector,
              ),
            ],
          ),
        ),
        const Divider(height: 1.0),
        _AiPromptStrip(
          tab: tab,
          controller: _promptController,
          onAsk: _askAi,
          onClearFocus: () {
            setState(() {
              tab.focusSchema = null;
              tab.focusTable = null;
            });
            AppState.instance.notifyChange();
          },
        ),
        // Keep `_EditorAndGrid` inside the same `Row` whether the history
        // rail is open or closed so toggling the rail never unmounts the
        // SQL editor or discards its cursor, focus, or result grid state.
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (tab.historyRailOpen) ...[
                SizedBox(
                  width: _historyRailWidth,
                  child: _HistoryRail(
                    history: _history,
                    saved: _saved,
                    activeSavedName: tab.savedName,
                    onSelectHistory: _loadHistorySql,
                    onSelectSaved: _loadSavedQuery,
                    onDeleteSaved: _deleteSaved,
                  ),
                ),
                const VerticalDivider(width: 1.0, thickness: 1.0),
              ],
              Expanded(
                child: _EditorAndGrid(
                  tab: tab,
                  onRun: _run,
                  onRowSelected: _selectRow,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _selectRow(int? rowIndex) {
    if (widget.tab.selectedRowIndex == rowIndex) return;
    setState(() => widget.tab.selectedRowIndex = rowIndex);
    AppState.instance.notifyChange();
  }
}

/// The SQL editor stacked above the result grid and its row inspector.
class _EditorAndGrid extends StatelessWidget {
  const _EditorAndGrid({
    required this.tab,
    required this.onRun,
    required this.onRowSelected,
  });
  final QueryTab tab;
  final VoidCallback onRun;
  final void Function(int? rowIndex) onRowSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        VResizable(
          height: AppState.instance.sqlEditorHeight,
          minHeight: 120.0,
          maxHeight: 800.0,
          onResized: AppState.instance.setSqlEditorHeight,
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: SqlEditor(
              initialText: tab.sql,
              onChanged: (text) {
                tab.sql = text;
              },
              onRun: onRun,
            ),
          ),
        ),
        const Divider(height: 1.0),
        Expanded(
          child: GridWithInspector(
            grid: DataGrid(
              key: ValueKey(tab.id),
              data: tab.data ?? const GridData(columns: [], rows: []),
              isLoading: tab.isLoading,
              error: tab.error,
              viewMode: tab.viewMode,
              onRowSelected: onRowSelected,
            ),
            inspector: ResultInspectorPanel(
              schema: tab.focusSchema,
              table: tab.focusTable,
              data: tab.data,
              selectedRowIndex: tab.selectedRowIndex,
              connectionId: tab.connectionId,
            ),
          ),
        ),
      ],
    );
  }
}

class _AiPromptStrip extends StatelessWidget {
  const _AiPromptStrip({
    required this.tab,
    required this.controller,
    required this.onAsk,
    required this.onClearFocus,
  });
  final QueryTab tab;
  final TextEditingController controller;
  final Future<void> Function() onAsk;
  final VoidCallback onClearFocus;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final status = DbmlCache.instance.statusFor(tab.connectionId);
    final ready = status == DbmlStatus.ready;
    final pending = status == DbmlStatus.pending;
    final askHint = ready
        ? 'Ask in plain English · Enter to generate'
        : pending
        ? 'Indexing schema… please wait'
        : 'Connect to a database to start';
    return Container(
      padding: const EdgeInsets.fromLTRB(12.0, 8.0, 12.0, 8.0),
      color: palette.surfaceRaised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Focus(
                  onKeyEvent: (node, event) {
                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                    if (event.logicalKey != LogicalKeyboardKey.enter &&
                        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
                      return KeyEventResult.ignored;
                    }
                    if (HardwareKeyboard.instance.isShiftPressed) {
                      return KeyEventResult.ignored;
                    }
                    if (!ready || tab.isAsking) return KeyEventResult.handled;
                    unawaited(onAsk());
                    return KeyEventResult.handled;
                  },
                  child: FieldName(
                    askHint,
                    child: TextField(
                      controller: controller,
                      enabled: !tab.isAsking,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.newline,
                      style: TextStyle(
                        fontFamily: palette.uiFontFamily,
                        fontSize: palette.bodyFontSize,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.auto_awesome, size: 16.0),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8.0,
                          vertical: 10.0,
                        ),
                        hintText: askHint,
                        hintStyle: TextStyle(color: palette.mutedText),
                      ),
                      onChanged: (prompt) {
                        tab.prompt = prompt;
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8.0),
              FilledButton.icon(
                onPressed: (!ready || tab.isAsking) ? null : onAsk,
                icon: tab.isAsking
                    ? const SizedBox(
                        width: 14.0,
                        height: 14.0,
                        child: CircularProgressIndicator(strokeWidth: 2.0),
                      )
                    : const Icon(Icons.bolt, size: 16.0),
                label: const Text('Generate'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          if (tab.focusTable != null || pending) ...[
            const SizedBox(height: 6.0),
            Row(
              children: [
                if (tab.focusTable != null) ...[
                  Icon(
                    Icons.center_focus_strong,
                    size: 13.0,
                    color: palette.mutedText,
                  ),
                  const SizedBox(width: 4.0),
                  Text(
                    '${tab.focusSchema}.${tab.focusTable}',
                    style: TextStyle(
                      fontSize: palette.smallFontSize,
                      color: palette.mutedText,
                      fontFamily: palette.uiFontFamily,
                    ),
                  ),
                  const SizedBox(width: 4.0),
                  Semantics(
                    container: true,
                    button: true,
                    label: 'Clear focus table',
                    child: InkWell(
                      onTap: onClearFocus,
                      child: Icon(
                        Icons.close,
                        size: 12.0,
                        color: palette.mutedText,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (pending)
                  Row(
                    children: [
                      const SizedBox(
                        width: 12.0,
                        height: 12.0,
                        child: CircularProgressIndicator(strokeWidth: 2.0),
                      ),
                      const SizedBox(width: 6.0),
                      Text(
                        'Indexing schema…',
                        style: TextStyle(
                          fontSize: palette.smallFontSize,
                          color: palette.mutedText,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryRail extends StatefulWidget {
  const _HistoryRail({
    required this.history,
    required this.saved,
    required this.activeSavedName,
    required this.onSelectHistory,
    required this.onSelectSaved,
    required this.onDeleteSaved,
  });
  final List<HistoryEntry> history;
  final List<SavedQuery> saved;
  final String? activeSavedName;
  final ValueChanged<String> onSelectHistory;
  final ValueChanged<SavedQuery> onSelectSaved;
  final ValueChanged<SavedQuery> onDeleteSaved;

  @override
  State<_HistoryRail> createState() => _HistoryRailState();
}

class _HistoryRailState extends State<_HistoryRail> {
  var _filter = '';

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final filter = _filter.toLowerCase();
    final saved = filter.isEmpty
        ? widget.saved
        : widget.saved
              .where(
                (query) =>
                    query.name.toLowerCase().contains(filter) ||
                    query.sql.toLowerCase().contains(filter),
              )
              .toList();
    final history = filter.isEmpty
        ? widget.history
        : widget.history.where((e) => e.sql.toLowerCase().contains(filter)).toList();
    return ColoredBox(
      color: palette.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8.0, 6.0, 8.0, 6.0),
            child: FieldName(
              'Filter…',
              child: TextField(
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 14.0),
                  hintText: 'Filter…',
                  hintStyle: TextStyle(
                    fontSize: palette.smallFontSize,
                    color: palette.mutedText,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6.0,
                    vertical: 8.0,
                  ),
                ),
                style: TextStyle(
                  fontSize: palette.smallFontSize,
                  fontFamily: palette.uiFontFamily,
                ),
                onChanged: (text) => setState(() => _filter = text),
              ),
            ),
          ),
          const Divider(height: 1.0),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                if (saved.isNotEmpty)
                  _RailSection(
                    label: 'Saved (${saved.length})',
                    icon: Icons.bookmark_outline,
                  ),
                for (final query in saved)
                  _SavedRow(
                    q: query,
                    active: query.name == widget.activeSavedName,
                    onTap: () => widget.onSelectSaved(query),
                    onDelete: () => widget.onDeleteSaved(query),
                  ),
                if (history.isNotEmpty)
                  _RailSection(
                    label: 'Recent (${history.length})',
                    icon: Icons.history,
                  ),
                for (final e in history.take(_kMaxRailHistoryEntries))
                  _HistoryRow(
                    sql: e.sql,
                    onTap: () => widget.onSelectHistory(e.sql),
                  ),
                if (saved.isEmpty && history.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      'No queries yet. Saved queries and recent runs will show up here.',
                      style: TextStyle(
                        fontSize: palette.smallFontSize,
                        color: palette.mutedText,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RailSection extends StatelessWidget {
  const _RailSection({required this.label, required this.icon});
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8.0, 8.0, 8.0, 4.0),
      child: Row(
        children: [
          Icon(icon, size: 12.0, color: palette.mutedText),
          const SizedBox(width: 4.0),
          Text(
            label,
            style: TextStyle(
              fontSize: palette.smallFontSize,
              fontWeight: FontWeight.w600,
              color: palette.mutedText,
              fontFamily: palette.uiFontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedRow extends StatelessWidget {
  const _SavedRow({
    required this.q,
    required this.active,
    required this.onTap,
    required this.onDelete,
  });
  final SavedQuery q;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Semantics(
      container: true,
      button: true,
      selected: active,
      child: InkWell(
        onTap: onTap,
        child: Container(
          color: active ? palette.surfaceRaised : null,
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
          child: Row(
            children: [
              Icon(Icons.bookmark, size: 12.0, color: palette.accent),
              const SizedBox(width: 6.0),
              Expanded(
                child: Text(
                  q.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: palette.bodyFontSize,
                    fontFamily: palette.uiFontFamily,
                  ),
                ),
              ),
              Semantics(
                container: true,
                button: true,
                label: 'Delete saved query',
                child: InkWell(
                  onTap: onDelete,
                  child: Icon(Icons.close, size: 12.0, color: palette.mutedText),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.sql, required this.onTap});
  final String sql;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final summary = sql.replaceAll(RegExp(r'\s+'), ' ').trim();
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
          child: Text(
            summary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: palette.monoFontFamily,
              fontSize: palette.smallFontSize,
              color: palette.text,
            ),
          ),
        ),
      ),
    );
  }
}

class _SaveQueryDialog extends StatefulWidget {
  const _SaveQueryDialog({required this.initialName});
  final String initialName;

  @override
  State<_SaveQueryDialog> createState() => _SaveQueryDialogState();
}

class _SaveQueryDialogState extends State<_SaveQueryDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Save query',
      width: 420.0,
      submitLabel: 'Save',
      onSubmit: _submit,
      content: FieldName(
        'Name',
        child: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (_) => _submit(),
        ),
      ),
    );
  }
}
