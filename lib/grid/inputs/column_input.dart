library;

import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import 'package:widgets/widgets.dart';

import '../../catalog/pg_type.dart';
import '../../db/driver_value_text.dart';
import '../../db/edit_policy.dart';

part 'parts/bool_input.dart';
part 'parts/date_input.dart';
part 'parts/enum_input.dart';
part 'parts/json_input.dart';
part 'parts/number_input.dart';
part 'parts/raw_text_input.dart';
part 'parts/shared.dart';
part 'parts/smart_text_input.dart';

/// A type-aware input widget for one column of a row insert/edit dialog.
///
/// Picks the right variant via [ColumnInput.forPolicy] based on the column's
/// [PgType] and enum membership. All variants emit either `null` (when the
/// user toggles the NULL button on a nullable column) or a String/bool that
/// `CellEditor.parseValue` accepts.
class ColumnInput extends StatefulWidget {
  const ColumnInput({
    super.key,
    required this.policy,
    required this.value,
    required this.onChanged,
    this.onQuickCommit,
    this.enabled = true,
    this.compact = false,
    this.focusNode,
    this.badge,
  });

  factory ColumnInput.forPolicy({
    Key? key,
    required EditPolicy policy,
    required Object? value,
    required ValueChanged<Object?> onChanged,
    ValueChanged<Object?>? onQuickCommit,
    bool enabled = true,
    bool compact = false,
    FocusNode? focusNode,
    String? badge,
  }) {
    return ColumnInput(
      key: key,
      policy: policy,
      value: value,
      onChanged: onChanged,
      onQuickCommit: onQuickCommit,
      enabled: enabled,
      compact: compact,
      focusNode: focusNode,
      badge: badge,
    );
  }
  final EditPolicy policy;
  final Object? value;
  final ValueChanged<Object?> onChanged;

  /// Optional one-click commit hook for discrete pickers (booleans, enums) in
  /// inline grid editing. When set, picking a value commits right away.
  final ValueChanged<Object?>? onQuickCommit;
  final bool enabled;

  /// When true, drops the column-name / type / NULL header row and the
  /// trailing padding. Used for in-grid cell editing where the parent
  /// already shows the column name in the header and the row height
  /// is fixed.
  final bool compact;

  /// Attached to the input itself, so an owner like the grid can focus it.
  final FocusNode? focusNode;

  /// Optional status badge next to the column name in non-compact mode
  /// (e.g. `required` or `default` in the Insert row dialog).
  final String? badge;

  @override
  State<ColumnInput> createState() => _ColumnInputState();
}

class _ColumnInputState extends State<ColumnInput> {
  var _isNull = false;
  Object? _lastNonNullValue;
  FocusNode? _ownedFocusNode;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ??
      (_ownedFocusNode ??= FocusNode(debugLabel: 'col-${widget.policy.column}'));

  @override
  void initState() {
    super.initState();
    // In compact inline editing, never trap a NULL cell behind a read-only
    // placeholder: open directly into the live input so the user can type or
    // pick immediately. The NULL toggle button stays visible to set NULL
    // explicitly.
    _isNull = !widget.compact && widget.policy.nullable && widget.value == null;
    _lastNonNullValue = widget.value;
  }

  @override
  void dispose() {
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ColumnInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value || widget.policy != oldWidget.policy) {
      if (widget.value != null) {
        _isNull = false;
        _lastNonNullValue = widget.value;
      } else if (!widget.compact && widget.policy.nullable) {
        _isNull = true;
      }
    }
  }

  void _setNull(bool toNull) {
    setState(() {
      _isNull = toNull;
      if (toNull) {
        _lastNonNullValue = widget.value;
        widget.onChanged(null);
      } else {
        widget.onChanged(_lastNonNullValue);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _effectiveFocusNode.canRequestFocus) {
            _effectiveFocusNode.requestFocus();
          }
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final policy = widget.policy;
    final palette = AppPalette.of(context);
    final disabled = !widget.enabled || _isNull;
    final field = FieldName(
      policy.column,
      child: _ColumnInputField(
        policy: policy,
        value: widget.value,
        enabled: !disabled,
        compact: widget.compact,
        onChanged: widget.onChanged,
        onQuickCommit: widget.onQuickCommit,
        focusNode: _effectiveFocusNode,
      ),
    );
    final nullPlaceholder = _NullPlaceholder(
      onTap: widget.enabled ? () => _setNull(false) : null,
    );

    if (widget.compact) {
      // Inline cell-edit form: no header row, no bottom padding. The
      // NULL toggle (if applicable) sits to the right of the input
      // instead of above.
      final input = _isNull ? nullPlaceholder : field;
      if (!policy.nullable) return input;
      return Row(
        children: [
          Expanded(child: input),
          const SizedBox(width: 4.0),
          _NullButton(
            isNull: _isNull || widget.value == null,
            enabled: widget.enabled,
            onToggle: () => _setNull(!_isNull),
          ),
        ],
      );
    }

    final badge = widget.badge;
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
                    Flexible(
                      child: Text(
                        policy.column,
                        style: palette.boldText,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 6.0),
                      _ColumnBadge(
                        label: badge,
                        accent: badge == 'required',
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                policy.typeName,
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: palette.smallFontSize,
                  fontFamily: palette.uiFontFamily,
                ),
              ),
              if (policy.nullable)
                Padding(
                  padding: const EdgeInsets.only(left: 6.0),
                  child: _NullButton(
                    isNull: _isNull,
                    enabled: widget.enabled,
                    onToggle: () => _setNull(!_isNull),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3.0),
          if (_isNull) nullPlaceholder else field,
        ],
      ),
    );
  }
}

/// The type-specific input (text, number, date, JSON, …) for one column,
/// picked from the column's [PgType]. Greyed out when [enabled] is false.
class _ColumnInputField extends StatelessWidget {
  const _ColumnInputField({
    required this.policy,
    required this.value,
    required this.enabled,
    required this.compact,
    required this.onChanged,
    required this.onQuickCommit,
    required this.focusNode,
  });
  final EditPolicy policy;
  final Object? value;
  final bool enabled;
  final bool compact;
  final ValueChanged<Object?> onChanged;
  final ValueChanged<Object?>? onQuickCommit;
  final FocusNode? focusNode;

  static const _uuid = Uuid();

  @override
  Widget build(BuildContext context) {
    final raw = value;
    // Geometric values start out in Postgres's own syntax, so saving an
    // untouched `(1,2)` works (the driver's `Point(1.0,2.0)` is not input
    // Postgres accepts).
    final asString = raw == null
        ? null
        : (raw is String ? raw : '${DriverValueTextRegistry.instance.inputTextOf(raw)}');
    final nullHint = compact && policy.nullable && raw == null ? 'NULL' : null;
    if (policy.enumValues != null && policy.enumValues!.isNotEmpty) {
      return _EnumInput(
        values: policy.enumValues!,
        value: asString,
        enabled: enabled,
        compact: compact,
        onChanged: onQuickCommit ?? onChanged,
        focusNode: focusNode,
      );
    }
    switch (policy.type) {
      case PgType.bool_:
        return _BoolInput(
          value: raw is bool ? raw : _parseBool(asString),
          enabled: enabled,
          compact: compact,
          onChanged: onQuickCommit ?? onChanged,
          focusNode: focusNode,
        );
      case PgType.int2:
      case PgType.int4:
      case PgType.int8:
        return _NumberInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          hintOverride: nullHint,
          allowDecimal: false,
          onChanged: onChanged,
          focusNode: focusNode,
        );
      case PgType.numeric:
      case PgType.real:
      case PgType.doublePrecision:
        return _NumberInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          hintOverride: nullHint,
          allowDecimal: true,
          onChanged: onChanged,
          focusNode: focusNode,
        );
      case PgType.json:
      case PgType.jsonb:
        return _JsonInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          onChanged: onChanged,
          focusNode: focusNode,
        );
      case PgType.date:
        return _DateInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          mode: CupertinoDatePickerMode.date,
          onChanged: onChanged,
          focusNode: focusNode,
        );
      case PgType.time:
        return _DateInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          mode: CupertinoDatePickerMode.time,
          onChanged: onChanged,
          focusNode: focusNode,
        );
      case PgType.timestamp:
      case PgType.timestamptz:
        return _DateInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          mode: CupertinoDatePickerMode.dateAndTime,
          onChanged: onChanged,
          focusNode: focusNode,
        );
      case PgType.text:
      case PgType.varchar:
      case PgType.name:
        return _SmartTextInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          hint: nullHint,
          multiLine: policy.multiLine,
          onChanged: onChanged,
          focusNode: focusNode,
        );
      case PgType.uuid:
        return _RawTextInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          hint: nullHint ?? '00000000-0000-0000-0000-000000000000',
          monospace: true,
          onChanged: onChanged,
          focusNode: focusNode,
          suffix: enabled
              ? _InputIconAction(
                  tooltip: 'Generate UUID v4',
                  icon: Icons.casino_outlined,
                  onTap: () => onChanged(_uuid.v4()),
                )
              : null,
        );
      case PgType.interval:
      case PgType.bytea:
      case PgType.array:
      case PgType.unknown:
        return _RawTextInput(
          value: asString,
          enabled: enabled,
          compact: compact,
          hint: nullHint,
          multiLine: policy.multiLine,
          onChanged: onChanged,
          focusNode: focusNode,
        );
    }
  }
}

/// Minify a JSON string for storage. Returns the input unchanged if
/// it isn't parseable as JSON. Mirror of `_JsonInputState._pretty` —
/// `_pretty` is used on entering edit mode, `compactJson` is used on
/// saving so the database stores the most compact form.
String compactJson(String input) {
  if (input.isEmpty) return input;
  try {
    return jsonEncode(jsonDecode(input));
  } catch (_) {
    return input;
  }
}

bool? _parseBool(String? text) {
  if (text == null) return null;
  final lower = text.toLowerCase();
  if (lower == 'true' || lower == 't' || lower == '1') return true;
  if (lower == 'false' || lower == 'f' || lower == '0') return false;
  return null;
}
