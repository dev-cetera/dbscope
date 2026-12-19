// Powerdb-specific adapters that turn the generic `data_grid` package
// into the Postgres-aware grid used throughout this app. These wire
// PgType, EditPolicy, ForeignKey overlays, and the AppState row-height
// notifier into the package's pluggable interfaces — see
// `packages/data_grid/lib/data_grid.dart` for the package surface.

import 'package:data_grid/data_grid.dart' as g;
import 'package:flutter/material.dart';
import 'package:widgets/widgets.dart';

import '../catalog/column_reference.dart';
import '../catalog/pg_type.dart';
import '../catalog/schema_catalog.dart';
import '../db/edit_policy.dart';
import '../meta/meta_models.dart';
import 'cell_value_display.dart';
import 'grid_data.dart';
import 'inputs/column_input.dart';
import 'reference/reference_columns.dart';
import 'reference/reference_picker.dart';

/// Cell renderer that delegates to the shared `CellValueDisplay`
/// widget — same code path the property inspector uses, so the email
/// column shows the same thing in both surfaces.
class PgTypeCellRenderer extends g.CellRenderer<PgType> {
  const PgTypeCellRenderer({
    this.outboundByColumn = const {},
    this.inboundByColumn = const {},
    this.onFollowLink,
    this.viewMode = GridViewMode.typed,
    this.displayByColumn = const {},
    this.referenceColumns,
  });
  final Map<String, ForeignKey> outboundByColumn;
  final Map<String, List<ForeignKey>> inboundByColumn;
  final void Function(ForeignKey foreignKey, {required bool incoming})? onFollowLink;
  final GridViewMode viewMode;

  /// Metadata display (renderers) by column name.
  final Map<String, DisplaySpec> displayByColumn;

  /// The table's reference columns, whose cells show their rows' labels.
  final ReferenceColumns? referenceColumns;

  @override
  Widget build(BuildContext context, g.CellRenderContext<PgType> ctx) {
    final references = referenceColumns;
    if (references == null || references.referenceFor(ctx.column.name) == null) {
      return _display(ctx, referenceLabel: null);
    }
    // Rebuilds this cell alone when its label arrives.
    return ListenableBuilder(
      listenable: references,
      builder: (context, _) =>
          _display(ctx, referenceLabel: references.labelFor(ctx.column.name, ctx.value)),
    );
  }

  Widget _display(g.CellRenderContext<PgType> ctx, {required String? referenceLabel}) {
    return CellValueDisplay(
      value: ctx.value,
      pgType: ctx.column.type ?? PgType.unknown,
      columnName: ctx.column.name,
      outboundFk: outboundByColumn[ctx.column.name],
      inboundRefs: inboundByColumn[ctx.column.name] ?? const [],
      onFollowLink: onFollowLink,
      colored: viewMode == GridViewMode.typed,
      detectUrl: viewMode == GridViewMode.typed,
      display: displayByColumn[ctx.column.name],
      referenceLabel: referenceLabel,
    );
  }
}

/// Cell editor backed by `ColumnInput.forPolicy`. Returns canEdit=false
/// when no [EditPolicy] is supplied for the column or the policy is
/// read-only. A reference column (one naming rows of another table) opens
/// the reference picker popover, which saves by itself; JSON columns
/// route through a dialog rather than the inline editor (a multi-line
/// JSON editor would not fit a 32 px row).
class EditPolicyCellEditor extends g.CellEditor<PgType> {
  const EditPolicyCellEditor(this.policiesByColumn, {this.referencePicker});
  final Map<String, EditPolicy> policiesByColumn;

  /// Set where the grid's tab can write cells for the picker (the table
  /// tab). Without it, reference columns edit as plain text.
  final ReferencePickerHost? referencePicker;

  EditPolicy? _policyFor(String column) => policiesByColumn[column];

  ColumnReference? _referenceFor(String column) => referencePicker?.columns.referenceFor(column);

  @override
  bool canEdit(g.GridColumnSpec<PgType> column) {
    final policy = _policyFor(column.name);
    return policy != null && !policy.readOnly;
  }

  @override
  bool requiresDialog(g.GridColumnSpec<PgType> column) {
    if (_referenceFor(column.name) != null) return true;
    final type = column.type;
    return type == PgType.json || type == PgType.jsonb;
  }

  @override
  Future<Object?> openDialog(
    BuildContext context,
    g.CellDialogRequest<PgType> request,
  ) async {
    final reference = _referenceFor(request.column.name);
    final host = referencePicker;
    if (reference != null && host != null) {
      await openReferencePicker(context, host: host, reference: reference, request: request);
      return null;
    }
    return showJsonEditorDialog(
      context,
      columnName: request.column.name,
      currentValue: jsonSourceOf(request.currentValue),
    );
  }

  @override
  Object? canonicalize(Object? raw, g.GridColumnSpec<PgType> column) {
    final type = column.type;
    if ((type == PgType.json || type == PgType.jsonb) && raw is String) {
      return compactJson(raw);
    }
    return raw;
  }

  @override
  Widget build(BuildContext context, g.CellEditContext<PgType> editContext) {
    final policy = _policyFor(editContext.column.name)!;
    return ColumnInput.forPolicy(
      policy: policy,
      value: editContext.value,
      // The grid keeps the pending value and commits it on Enter / Tab or
      // when another cell is clicked; discrete pickers (bool, enum) commit
      // immediately via onQuickCommit.
      onChanged: editContext.onChanged,
      onQuickCommit: editContext.onCommit,
      compact: editContext.compact,
      focusNode: editContext.focusNode,
    );
  }
}

/// Maps an [AppPalette] into the package's [GridStyle] so the grid
/// matches the Win95 / VS Code Dark chrome the rest of the app uses.
g.GridStyle gridStyleFromPalette(AppPalette palette) {
  return g.GridStyle(
    cellBackground: palette.field,
    selectionBackground: palette.rowHover,
    focusBackground: palette.rowSelected,
    cellBorder: palette.border,
    headerBorderStrong: palette.borderStrong,
    accent: palette.accent,
    accentSoft: palette.accentSoft,
    headerBackground: palette.surfaceRaised,
    textColor: palette.text,
    mutedTextColor: palette.mutedText,
    cellTextStyle: TextStyle(
      color: palette.text,
      fontFamily: palette.uiFontFamily,
      fontSize: palette.smallFontSize,
    ),
    headerTitleStyle: TextStyle(
      color: palette.text,
      fontFamily: palette.uiFontFamily,
      fontSize: palette.smallFontSize,
      fontWeight: FontWeight.bold,
    ),
    headerSubtitleStyle: TextStyle(
      color: palette.mutedText,
      fontFamily: palette.uiFontFamily,
      fontSize: palette.smallFontSize - 1,
    ),
  );
}

/// Default per-PgType column width — keeps narrow types narrow (bool,
/// int4) and gives wide types (uuid, jsonb) room to breathe.
double defaultWidthForPgType(PgType type) {
  switch (type) {
    case PgType.bool_:
      return 80;
    case PgType.int2:
    case PgType.int4:
      return 100;
    case PgType.int8:
    case PgType.numeric:
    case PgType.real:
    case PgType.doublePrecision:
      return 140;
    case PgType.uuid:
      return 280;
    case PgType.date:
      return 120;
    case PgType.time:
      return 120;
    case PgType.timestamp:
    case PgType.timestamptz:
      return 200;
    case PgType.json:
    case PgType.jsonb:
      return 280;
    case PgType.bytea:
      return 160;
    case PgType.text:
    case PgType.varchar:
    case PgType.name:
    case PgType.interval:
    case PgType.array:
    case PgType.unknown:
      return 220;
  }
}
