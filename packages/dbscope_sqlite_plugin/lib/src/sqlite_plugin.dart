import 'dart:io';

import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/plugin.dart';
import 'package:dbscope/grid/result_export.dart';
import 'package:dbscope/plugins/dbscope_plugin.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' as sq;
import 'package:widgets/widgets.dart';

import 'sqlite_executor.dart';
import 'sqlite_result_export.dart';

/// The on-disk kind id of a local SQLite file connection.
const kSqliteKind = 'sqlite';

/// The file types offered when picking a SQLite file.
const _sqliteFileTypes = [
  XTypeGroup(
    label: 'SQLite',
    extensions: ['db', 'sqlite', 'sqlite3', 'db3'],
  ),
  XTypeGroup(label: 'All files'),
];

/// Local SQLite files: the connection kind (with File ▸ Open .db file…)
/// and the `.db` export of a query result.
class SqlitePlugin extends DbscopePlugin {
  @override
  String get id => kSqliteKind;
  @override
  String get label => 'SQLite';

  @override
  void register(DbscopeHost host) {
    host.connections.register(const SqliteKindPlugin());
    host.resultExports.register(
      const ResultExport(
        label: '.db',
        icon: Icons.storage,
        save: exportResultToSqliteFile,
      ),
    );
  }
}

/// The local SQLite kind. Owns a path-based connection to a local
/// `.db`/`.sqlite` file. The file path lives in `profile.extra['path']`
/// (the core never reads it; this plugin is the only interpreter).
class SqliteKindPlugin implements LocalFileConnectionKind {
  const SqliteKindPlugin();

  @override
  String get id => kSqliteKind;

  @override
  String get label => 'SQLite';

  @override
  Future<OpenResult> open(
    ConnectionProfile profile, {
    BuildContext? context,
  }) async {
    final path = (profile.extra['path'] as String?)?.trim();
    if (path == null || path.isEmpty) {
      throw StateError('SQLite profile has no file path set.');
    }
    final file = File(path);
    if (!file.existsSync()) {
      throw StateError('SQLite file does not exist: $path');
    }
    // Always open read-write so toggling read-only via PRAGMA query_only
    // is possible. The registry calls setReadOnly after open based on the
    // profile's readOnly flag.
    final db = sq.sqlite3.open(path);
    db.execute('PRAGMA foreign_keys = ON');
    return OpenResult(executor: SqliteExecutor(db));
  }

  @override
  Future<ConnectionProfile?> showProfileDialog(
    BuildContext context, {
    ConnectionProfile? initial,
  }) {
    return showDialog<ConnectionProfile>(
      context: context,
      builder: (_) => SqliteConnectionDialog(initial: initial),
    );
  }

  @override
  String get openFileMenuLabel => 'Open .db file…';

  @override
  List<String> get openFileKeys => const ['meta+o'];

  /// Pick a SQLite file and connect to it directly. The resulting profile
  /// is persisted (so it shows up in the connection list), with a name
  /// derived from the file name; the user can rename or delete it later.
  @override
  Future<ConnectionProfile?> pickFileProfile(BuildContext context) async {
    final picked = await openFile(acceptedTypeGroups: _sqliteFileTypes);
    if (picked == null) return null;
    final stem = _basenameNoExt(picked.path);
    return ConnectionProfile(
      kind: kSqliteKind,
      name: stem,
      database: stem,
      readOnly: false,
      extra: {'path': picked.path},
    );
  }
}

/// [filePath]'s file name without its extension.
String _basenameNoExt(String filePath) {
  final sep = filePath.contains(r'\') ? r'\' : '/';
  final base = filePath.split(sep).last;
  final dot = base.lastIndexOf('.');
  return dot <= 0 ? base : base.substring(0, dot);
}

class SqliteConnectionDialog extends StatefulWidget {
  const SqliteConnectionDialog({super.key, this.initial});
  final ConnectionProfile? initial;

  @override
  State<SqliteConnectionDialog> createState() => _SqliteConnectionDialogState();
}

class _SqliteConnectionDialogState extends State<SqliteConnectionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _path;
  var _readOnly = false;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _name = TextEditingController(text: i?.name ?? '');
    _path = TextEditingController(
      text: (i?.extra['path'] as String?) ?? '',
    );
    _readOnly = i?.readOnly ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _path.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final picked = await openFile(acceptedTypeGroups: _sqliteFileTypes);
    if (picked == null) return;
    setState(() {
      _path.text = picked.path;
      if (_name.text.trim().isEmpty) {
        _name.text = _basenameNoExt(picked.path);
      }
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final path = _path.text.trim();
    final base = _basenameNoExt(path);
    final profile = ConnectionProfile(
      id: widget.initial?.id,
      kind: kSqliteKind,
      name: _name.text.trim(),
      // Reuse `database` for picker display.
      database: base,
      readOnly: _readOnly,
      extra: {'path': path},
    );
    Navigator.of(context).pop(profile);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.initial == null ? 'New SQLite connection' : 'Edit SQLite connection',
      ),
      content: SizedBox(
        width: 480.0,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FieldName(
                'Name',
                child: TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: _requiredValidator,
                ),
              ),
              const SizedBox(height: 12.0),
              Row(
                children: [
                  Expanded(
                    child: FieldName(
                      'Database file',
                      child: TextFormField(
                        controller: _path,
                        decoration: const InputDecoration(
                          labelText: 'Database file',
                          hintText: '/path/to/your.db',
                        ),
                        validator: _requiredValidator,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  IconButton(
                    tooltip: 'Browse',
                    icon: const Icon(Icons.folder_open, semanticLabel: 'Browse'),
                    onPressed: _pickFile,
                  ),
                ],
              ),
              const SizedBox(height: 12.0),
              SwitchListTile(
                value: _readOnly,
                onChanged: (value) => setState(() => _readOnly = value),
                title: const Text('Read-only'),
                subtitle: const Text(
                  'Enforced via PRAGMA query_only',
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Connect')),
      ],
    );
  }

  String? _requiredValidator(String? value) =>
      (value == null || value.trim().isEmpty) ? 'required' : null;
}
