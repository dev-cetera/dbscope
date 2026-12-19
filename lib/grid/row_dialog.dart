import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:widgets/widgets.dart';

import '../catalog/column_reference.dart';
import '../db/cell_write_outcome.dart';
import '../db/edit_policy.dart';
import 'inputs/column_input.dart';
import 'reference/reference_columns.dart';
import 'reference/reference_picker.dart';

class InsertRowDialog extends StatefulWidget {
  const InsertRowDialog({
    super.key,
    required this.policies,
    this.referenceColumns,
  });
  final List<EditPolicy> policies;

  /// Optional reference columns so foreign-key fields open the searchable
  /// reference picker and show human labels beside their chosen keys.
  final ReferenceColumns? referenceColumns;

  @override
  State<InsertRowDialog> createState() => _InsertRowDialogState();
}

class _InsertRowDialogState extends State<InsertRowDialog> {
  static const _kFilterThreshold = 8;

  late final Map<String, Object?> _values;
  late final Set<String> _touched;
  final _filterController = TextEditingController();
  var _filter = '';

  @override
  void initState() {
    super.initState();
    _values = {
      for (final policy in widget.policies.where((policy) => !policy.readOnly)) policy.column: null,
    };
    _touched = <String>{};
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  void _setValue(String column, Object? value) {
    setState(() {
      _values[column] = value;
      _touched.add(column);
    });
  }

  void _submit() {
    final out = <String, Object?>{};
    for (final policy in widget.policies.where((policy) => !policy.readOnly)) {
      final value = _values[policy.column];
      // Skip columns the user never touched and that ended up empty,
      // so column defaults / sequences kick in.
      if (!_touched.contains(policy.column)) {
        if (value == null) continue;
        if (value is String && value.isEmpty) continue;
      }
      out[policy.column] = value;
    }
    Navigator.of(context).pop(out);
  }

  String? _badgeFor(EditPolicy policy) {
    if (policy.isRequiredOnInsert) return 'required';
    if (policy.hasDefault) return 'default';
    return null;
  }

  Widget _buildField(EditPolicy policy) {
    final refColumns = widget.referenceColumns;
    final reference = refColumns?.referenceFor(policy.column);
    if (refColumns != null && reference != null) {
      return _ReferenceFormField(
        policy: policy,
        reference: reference,
        columns: refColumns,
        value: _values[policy.column],
        badge: _badgeFor(policy),
        onChanged: (value) => _setValue(policy.column, value),
      );
    }
    return ColumnInput.forPolicy(
      policy: policy,
      value: _values[policy.column],
      badge: _badgeFor(policy),
      onChanged: (value) => _setValue(policy.column, value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final editable = widget.policies.where((policy) => !policy.readOnly).toList();
    final needle = _filter.trim().toLowerCase();
    final matching = needle.isEmpty
        ? editable
        : [
            for (final policy in editable)
              if (policy.column.toLowerCase().contains(needle) ||
                  policy.typeName.toLowerCase().contains(needle))
                policy,
          ];
    // Required columns first so wide tables with many defaulted columns
    // surface what the user must fill in immediately.
    final requiredCols = [
      for (final policy in matching)
        if (policy.isRequiredOnInsert) policy,
    ];
    final optionalCols = [
      for (final policy in matching)
        if (!policy.isRequiredOnInsert) policy,
    ];

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        if (editable.isNotEmpty) ...{
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): _submit,
          const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
        },
      },
      child: AppFormDialog(
        title: 'Insert row',
        width: 540.0,
        submitLabel: 'Insert',
        onSubmit: editable.isEmpty ? null : _submit,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (editable.length > _kFilterThreshold)
              Padding(
                padding: const EdgeInsets.only(bottom: 10.0),
                child: FieldName(
                  'Filter columns',
                  child: TextField(
                    controller: _filterController,
                    onChanged: (value) => setState(() => _filter = value),
                    style: TextStyle(
                      fontSize: palette.bodyFontSize,
                      fontFamily: palette.uiFontFamily,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Filter ${editable.length} columns...',
                      prefixIcon: const Icon(Icons.search, size: 15.0),
                      suffixIcon: _filter.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear filter',
                              icon: const Icon(
                                Icons.close,
                                size: 14.0,
                                semanticLabel: 'Clear filter',
                              ),
                              onPressed: () {
                                _filterController.clear();
                                setState(() => _filter = '');
                              },
                            ),
                    ),
                  ),
                ),
              ),
            for (final policy in requiredCols) _buildField(policy),
            if (requiredCols.isNotEmpty && optionalCols.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2.0, bottom: 10.0),
                child: Row(
                  children: [
                    Expanded(child: Divider(color: theme.dividerColor)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
                      child: Text(
                        'Optional / defaults',
                        style: theme.textTheme.labelSmall?.copyWith(color: palette.mutedText),
                      ),
                    ),
                    Expanded(child: Divider(color: theme.dividerColor)),
                  ],
                ),
              ),
            for (final policy in optionalCols) _buildField(policy),
            if (editable.isEmpty)
              Text(
                'No editable columns. The table may have no PK or all columns are generated/identity.',
                style: theme.textTheme.bodySmall,
              )
            else if (matching.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12.0),
                child: Text(
                  'No columns match "$_filter".',
                  style: theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Foreign-key selector field for [InsertRowDialog]. Opens the shared
/// [ReferencePicker] popover anchored below the field and shows the chosen
/// row's human label beside its key.
class _ReferenceFormField extends StatelessWidget {
  const _ReferenceFormField({
    required this.policy,
    required this.reference,
    required this.columns,
    required this.value,
    required this.onChanged,
    this.badge,
  });
  final EditPolicy policy;
  final ColumnReference reference;
  final ReferenceColumns columns;
  final Object? value;
  final ValueChanged<Object?> onChanged;
  final String? badge;

  Future<void> _openPicker(BuildContext fieldContext) async {
    final box = fieldContext.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    await openReferencePickerForField(
      fieldContext,
      columns: columns,
      reference: reference,
      currentValue: value,
      anchor: anchor,
      write: (newValueRaw) async {
        onChanged(newValueRaw);
        return const CellWriteSaved();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);
    final isNull = value == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.link, size: 12.0, color: theme.colorScheme.secondary),
                    const SizedBox(width: 4.0),
                    Flexible(
                      child: Text(
                        policy.column,
                        style: palette.boldText,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 6.0),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5.0, vertical: 1.0),
                        decoration: BoxDecoration(
                          color: badge == 'required'
                              ? theme.colorScheme.errorContainer
                              : palette.surfaceRaised,
                          borderRadius: BorderRadius.circular(palette.cornerRadius),
                        ),
                        child: Text(
                          badge!,
                          style: TextStyle(
                            color: badge == 'required'
                                ? theme.colorScheme.onErrorContainer
                                : palette.mutedText,
                            fontSize: palette.smallFontSize - 1,
                            fontWeight: badge == 'required' ? FontWeight.w600 : FontWeight.w500,
                            fontFamily: palette.uiFontFamily,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                '${reference.targetTable}.${reference.targetColumn}',
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: palette.smallFontSize,
                  fontFamily: palette.monoFontFamily,
                ),
              ),
              if (policy.nullable && !isNull)
                Padding(
                  padding: const EdgeInsets.only(left: 6.0),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Semantics(
                      container: true,
                      button: true,
                      label: 'Clear ${policy.column}',
                      child: GestureDetector(
                        onTap: () => onChanged(null),
                        child: AppBevel(
                          color: palette.surface,
                          padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
                          child: Text(
                            'NULL',
                            style: TextStyle(
                              color: palette.text,
                              fontSize: palette.smallFontSize,
                              fontWeight: FontWeight.bold,
                              fontFamily: palette.uiFontFamily,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3.0),
          Builder(
            builder: (fieldContext) => ListenableBuilder(
              listenable: columns,
              builder: (context, _) {
                final label = isNull ? null : columns.labelFor(policy.column, value);
                return MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Semantics(
                    container: true,
                    button: true,
                    label: 'Pick ${policy.column}',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => unawaited(_openPicker(fieldContext)),
                      child: AppBevel(
                        raised: false,
                        color: palette.field,
                        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
                        child: Row(
                          children: [
                            Expanded(
                              child: isNull
                                  ? Text(
                                      'Pick ${reference.targetTable}...',
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontStyle: FontStyle.italic,
                                        fontSize: palette.bodyFontSize,
                                        fontFamily: palette.uiFontFamily,
                                      ),
                                    )
                                  : Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            '$value',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: palette.text,
                                              fontSize: palette.bodyFontSize,
                                              fontFamily: palette.monoFontFamily,
                                            ),
                                          ),
                                        ),
                                        if (label != null) ...[
                                          const SizedBox(width: 8.0),
                                          Expanded(
                                            child: Text(
                                              label,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: palette.mutedText,
                                                fontSize: palette.smallFontSize,
                                                fontFamily: palette.uiFontFamily,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                            ),
                            Icon(Icons.arrow_drop_down, size: 16.0, color: palette.mutedText),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
