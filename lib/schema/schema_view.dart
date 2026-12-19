import 'dart:async';

import 'package:flutter/material.dart';
import 'package:schema_viewer/schema_viewer.dart';
import 'package:widgets/widgets.dart';

import '../catalog/schema_catalog.dart';
import '../connection/registry.dart';
import '../db/executor.dart';
import '../shell/app_state.dart';
import 'schema_tab.dart';

/// View widget for [SchemaTab]. Loads catalog data for the active
/// connection (tables, columns, FKs), maps it onto [SchemaNodeData] /
/// [SchemaEdgeData], runs the dagre-like layout, and hands everything
/// off to the shared [SchemaCanvas] from package:schema_viewer.
class SchemaTabView extends StatefulWidget {
  const SchemaTabView({super.key, required this.tab});
  final SchemaTab tab;

  @override
  State<SchemaTabView> createState() => _SchemaTabViewState();
}

class _SchemaTabViewState extends State<SchemaTabView> {
  late final _canvasController = SchemaCanvasController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.tab.isLoaded) unawaited(_loadSchema());
    });
  }

  DbExecutor? _executor() => ConnectionRegistry.instance.connectionFor(widget.tab.connectionId);

  Future<void> _loadSchema({bool force = false}) async {
    final tab = widget.tab;
    if (tab.isLoading) return;
    tab.isLoading = true;
    tab.error = null;
    AppState.instance.notifyChange();
    try {
      final executor = _executor();
      if (executor == null) {
        tab.error = 'No connection.';
        return;
      }
      final catalog = SchemaCatalog(executor);
      final schemas = await catalog.listSchemas();
      final userSchemas = schemas
          .where((schema) => !schema.isSystem)
          .map((schema) => schema.name)
          .toList();
      // Gather diagrammable tables across every user schema first, so we
      // can spot table names that collide across schemas. A table living
      // in more than one schema (e.g. `public.groups` and `auth.groups`)
      // would otherwise render as two identical-looking "groups" cards,
      // since the card header shows only the bare table name.
      final diagramTables = <(String schema, TableInfo table)>[];
      for (final schemaName in userSchemas) {
        final tables = await catalog.listTables(schemaName);
        for (final table in tables) {
          if (table.kind != 'BASE TABLE' && table.kind != 'VIEW') continue;
          diagramTables.add((schemaName, table));
        }
      }
      final nameCounts = <String, int>{};
      for (final (_, table) in diagramTables) {
        nameCounts[table.name] = (nameCounts[table.name] ?? 0) + 1;
      }

      // Fetch columns and primary keys in bounded batches so large schemas
      // (90+ tables) do not wait on hundreds of sequential round-trips.
      const batchSize = 8;
      final nodes = <SchemaNodeData>[];
      for (var i = 0; i < diagramTables.length; i += batchSize) {
        final end = (i + batchSize).clamp(0, diagramTables.length);
        final batch = diagramTables.sublist(i, end);
        final batchNodes = await Future.wait([
          for (final (schemaName, table) in batch)
            () async {
              final cached = force ? null : tab.cachedColumns(schemaName, table.name);
              final (columns, primaryKeyColumns) = await (
                cached != null ? Future.value(cached) : catalog.listColumns(schemaName, table.name),
                catalog.primaryKey(schemaName, table.name),
              ).wait;
              tab.setCachedColumns(schemaName, table.name, columns);
              final pkSet = primaryKeyColumns.toSet();
              return SchemaNodeData(
                id: '$schemaName.${table.name}',
                schema: schemaName,
                tableName: table.name,
                // Disambiguate cards when the same table name exists in more
                // than one schema; single-schema names stay uncluttered.
                subtitle: (nameCounts[table.name] ?? 0) > 1 ? schemaName : null,
                fields: [
                  for (final column in columns)
                    SchemaFieldSpec(
                      name: column.name,
                      typeLabel: column.typeName,
                      pk: pkSet.contains(column.name),
                    ),
                ],
              );
            }(),
        ]);
        nodes.addAll(batchNodes);
      }

      final foreignKeys = await catalog.listForeignKeys();
      final byId = {for (final node in nodes) node.id: node};
      final edges = <SchemaEdgeData>[];
      var edgeId = 0;
      for (final foreignKey in foreignKeys) {
        final srcId = '${foreignKey.fromSchema}.${foreignKey.fromTable}';
        final tgtId = '${foreignKey.toSchema}.${foreignKey.toTable}';
        final srcNode = byId[srcId];
        final tgtNode = byId[tgtId];
        if (srcNode != null) {
          final fieldIndex = srcNode.fields.indexWhere(
            (field) => field.name == foreignKey.fromColumn,
          );
          if (fieldIndex >= 0) {
            final orig = srcNode.fields[fieldIndex];
            srcNode.fields[fieldIndex] = SchemaFieldSpec(
              name: orig.name,
              typeLabel: orig.typeLabel,
              pk: orig.pk,
              fk: true,
              isRefTarget: orig.isRefTarget,
              linkedTable: foreignKey.toTable,
            );
          }
        }
        if (tgtNode != null) {
          final fieldIndex = tgtNode.fields.indexWhere(
            (field) => field.name == foreignKey.toColumn,
          );
          if (fieldIndex >= 0) {
            final orig = tgtNode.fields[fieldIndex];
            tgtNode.fields[fieldIndex] = SchemaFieldSpec(
              name: orig.name,
              typeLabel: orig.typeLabel,
              pk: orig.pk,
              fk: orig.fk,
              isRefTarget: true,
              linkedTable: orig.linkedTable ?? foreignKey.fromTable,
            );
          }
        }
        if (srcId == tgtId) continue;
        if (srcNode == null || tgtNode == null) continue;
        edges.add(
          SchemaEdgeData(
            id: 'e${edgeId++}',
            sourceId: srcId,
            targetId: tgtId,
            sourceField: foreignKey.fromColumn,
            targetField: foreignKey.toColumn,
            dashed: foreignKey.isVirtual,
          ),
        );
      }

      layoutSchemaNodes(nodes, edges, mode: tab.layoutMode);

      tab.nodes
        ..clear()
        ..addAll(nodes);
      tab.edges
        ..clear()
        ..addAll(edges);
      tab.isLoaded = true;
    } catch (e) {
      tab.error = e.toString();
    } finally {
      tab.isLoading = false;
      AppState.instance.notifyChange();
      if (mounted) setState(() {});
    }
  }

  void _setLayoutMode(SchemaLayoutMode mode) {
    final tab = widget.tab;
    if (tab.layoutMode == mode) return;
    tab.layoutMode = mode;
    layoutSchemaNodes(tab.nodes, tab.edges, mode: mode);
    AppState.instance.notifyChange();
    setState(() {});
  }

  void _onCardActivated(String nodeId) {
    final tab = widget.tab;
    SchemaNodeData? n;
    for (final node in tab.nodes) {
      if (node.id == nodeId) {
        n = node;
        break;
      }
    }
    if (n == null) return;
    AppState.instance.openOrFocusTable(
      connectionId: tab.connectionId,
      schema: n.schema,
      table: n.tableName,
      estimatedRows: -1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tab = widget.tab;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelHeader(
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
          titleIcon: Icons.account_tree_outlined,
          title: tab.isLoaded
              ? '${tab.nodes.length} tables • ${tab.edges.length} relationships'
              : 'Schema',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: 'Left to right (roots on left, leaves on right)',
                child: AppToggleButton(
                  selected: tab.layoutMode == SchemaLayoutMode.lr,
                  onPressed: () => _setLayoutMode(SchemaLayoutMode.lr),
                  child: const Text('LR'),
                ),
              ),
              const SizedBox(width: 4.0),
              Tooltip(
                message: 'Top to bottom',
                child: AppToggleButton(
                  selected: tab.layoutMode == SchemaLayoutMode.tb,
                  onPressed: () => _setLayoutMode(SchemaLayoutMode.tb),
                  child: const Text('TB'),
                ),
              ),
              const SizedBox(width: 8.0),
              IconButton(
                tooltip: 'Zoom out',
                icon: const Icon(Icons.remove, size: 18.0, semanticLabel: 'Zoom out'),
                onPressed: tab.isLoaded ? () => _canvasController.zoomBy(1 / 1.5) : null,
              ),
              IconButton(
                tooltip: 'Fit to view',
                icon: const Icon(
                  Icons.center_focus_strong_outlined,
                  size: 18.0,
                  semanticLabel: 'Fit to view',
                ),
                onPressed: tab.isLoaded ? () => _canvasController.fitView() : null,
              ),
              IconButton(
                tooltip: 'Zoom in',
                icon: const Icon(Icons.add, size: 18.0, semanticLabel: 'Zoom in'),
                onPressed: tab.isLoaded ? () => _canvasController.zoomBy(1.5) : null,
              ),
              const SizedBox(width: 8.0),
              IconButton(
                tooltip: 'Refresh schema',
                icon: tab.isLoading
                    ? const SizedBox(
                        width: 14.0,
                        height: 14.0,
                        child: CircularProgressIndicator(strokeWidth: 2.0),
                      )
                    : const Icon(Icons.refresh, size: 18.0, semanticLabel: 'Refresh schema'),
                onPressed: tab.isLoading ? null : () => _loadSchema(force: true),
              ),
            ],
          ),
        ),
        const Divider(height: 1.0),
        Expanded(
          child: tab.error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      tab.error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                )
              : !tab.isLoaded
              ? Center(
                  child: tab.isLoading
                      ? const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 12.0),
                            Text('Loading schema...'),
                          ],
                        )
                      : const Text('Loading schema...'),
                )
              : SchemaCanvas(
                  controller: _canvasController,
                  nodes: tab.nodes,
                  edges: tab.edges,
                  pan: tab.pan,
                  scale: tab.scale,
                  // Only this view draws from pan and scale, and these fire
                  // per pinch event and per frame while a side panel is
                  // dragged, so they rebuild this view, not the window.
                  onPanChanged: (pan) => setState(() => tab.pan = pan),
                  onScaleChanged: (scale) => setState(() => tab.scale = scale),
                  selectedId: tab.selectedId,
                  onSelectedChanged: (id) {
                    tab.selectedId = id;
                    AppState.instance.notifyChange();
                    setState(() {});
                  },
                  onCompactToggled: (id, {required willBeCompact}) {
                    AppState.instance.notifyChange();
                  },
                  onCardActivated: _onCardActivated,
                  cardActivateTooltip: 'Open this table',
                ),
        ),
      ],
    );
  }
}
