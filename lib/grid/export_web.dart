// Web stub of ResultExporter. The web build can't write to a local
// filesystem, so this implementation copies SQL/CSV/JSON to the clipboard
// instead of saving to disk.

import 'package:flutter/services.dart';

import '../grid/data_grid.dart';
import 'export_json.dart';

class ResultExporter {
  static Future<String?> exportSqlText(
    String sql, {
    String suggestedName = 'query.sql',
  }) async {
    await Clipboard.setData(ClipboardData(text: sql));
    return 'clipboard';
  }

  static Future<String?> exportCsv(GridData data) async {
    final buffer = StringBuffer();
    buffer.writeln(
      data.columns.map((column) => _csvEscape(column.name)).join(','),
    );
    for (final row in data.rows) {
      buffer.writeln(row.map(_csvCell).join(','));
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    return 'clipboard';
  }

  static Future<String?> exportJson(GridData data) async {
    await Clipboard.setData(
      ClipboardData(
        text: encodeRowsAsJson([for (final c in data.columns) c.name], data.rows),
      ),
    );
    return 'clipboard';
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
