// Result-set export formats a plugin adds to a query tab, after the built-in
// CSV and JSON buttons (the SQLite plugin adds `.db`).

import 'package:flutter/widgets.dart';

import 'data_grid.dart';

/// One plugin-contributed export button.
class ResultExport {
  const ResultExport({required this.label, required this.icon, required this.save});

  /// The button's text, e.g. `.db`.
  final String label;
  final IconData icon;

  /// Writes [GridData] where the user picks. Returns where it went, or null
  /// when the user cancelled.
  final Future<String?> Function(GridData data) save;
}

/// Process-wide registry, filled by plugins through `host.resultExports`.
class ResultExportRegistry {
  ResultExportRegistry._();
  static final instance = ResultExportRegistry._();

  final Map<String, ResultExport> _byLabel = {};

  /// Registering a second export with the same label replaces the first.
  void register(ResultExport export) {
    _byLabel[export.label] = export;
  }

  List<ResultExport> get all => List.unmodifiable(_byLabel.values);
}
