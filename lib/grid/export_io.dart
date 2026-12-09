import 'dart:io';

import 'package:file_selector/file_selector.dart';

import '../grid/data_grid.dart';
import 'export_json.dart';

class ResultExporter {
  static Future<String?> exportSqlText(
    String sql, {
    String suggestedName = 'query.sql',
  }) async {
    final location = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'SQL', extensions: ['sql']),
      ],
    );
    if (location == null) return null;
    await File(location.path).writeAsString(sql);
    return location.path;
  }

  static Future<String?> exportCsv(GridData data) async {
    final location = await getSaveLocation(
      suggestedName: 'export.csv',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'CSV', extensions: ['csv']),
      ],
    );
    if (location == null) return null;
    final buffer = StringBuffer();
    buffer.writeln(
      data.columns.map((column) => _csvEscape(column.name)).join(','),
    );
    for (final row in data.rows) {
      buffer.writeln(row.map(_csvCell).join(','));
    }
    final file = File(location.path);
    await file.writeAsString(buffer.toString());
    return location.path;
  }

  static Future<String?> exportJson(GridData data) async {
    final location = await getSaveLocation(
      suggestedName: 'export.json',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'JSON', extensions: ['json']),
      ],
    );
    if (location == null) return null;
    final file = File(location.path);
    await file.writeAsString(
      encodeRowsAsJson([for (final c in data.columns) c.name], data.rows),
    );
    return location.path;
  }

  static String _csvCell(Object? value) {
    if (value == null) return '';
    final text = value.toString();
    return _csvEscape(text);
  }

  static String _csvEscape(String text) {
    // A bare `\r` ends a record for RFC 4180 readers just like `\n` does.
    if (text.contains(',') || text.contains('"') || text.contains('\n') || text.contains('\r')) {
      return '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }
}
