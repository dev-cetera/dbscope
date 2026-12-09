import 'dart:io';

import 'package:dbscope/connection/profile.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'node_tools.dart';
import 'pglite_source.dart';

/// New / edit dialog for a PGlite connection: a name, whether it opens a
/// data folder or a dump file, and its path.
class PgliteConnectionDialog extends StatefulWidget {
  const PgliteConnectionDialog({super.key, this.initial});
  final ConnectionProfile? initial;

  @override
  State<PgliteConnectionDialog> createState() => _PgliteConnectionDialogState();
}

class _PgliteConnectionDialogState extends State<PgliteConnectionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _path;
  PgliteSourceKind _kind = PgliteSourceKind.directory;
  var _readOnly = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final source = initial == null ? null : PgliteSource.fromProfile(initial);
    _name = TextEditingController(text: initial?.name ?? '');
    _path = TextEditingController(text: source?.path ?? '');
    _kind = source?.kind ?? PgliteSourceKind.directory;
    _readOnly = initial?.readOnly ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _path.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    final picked = switch (_kind) {
      PgliteSourceKind.directory => await getDirectoryPath(),
      PgliteSourceKind.dump => (await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'PGlite dump', extensions: ['gz', 'tgz', 'tar']),
          XTypeGroup(label: 'All files'),
        ],
      ))?.path,
    };
    if (picked == null) return;
    setState(() {
      _path.text = picked;
      if (_name.text.trim().isEmpty) _name.text = _displayName(picked);
    });
  }

  static String _displayName(String path) =>
      File(path).uri.pathSegments.where((segment) => segment.isNotEmpty).last;

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final path = _path.text.trim();
    final source = PgliteSource(kind: _kind, path: path);
    Navigator.of(context).pop(
      ConnectionProfile(
        id: widget.initial?.id,
        kind: kPgliteKind,
        name: _name.text.trim(),
        // Shown in the connection picker, as for SQLite.
        database: _displayName(path),
        readOnly: _readOnly,
        extra: source.toExtra(),
      ),
    );
  }

  String? _validatePath(String? value) {
    final path = value?.trim() ?? '';
    if (path.isEmpty) return 'required';
    return switch (_kind) {
      PgliteSourceKind.directory =>
        File('$path/PG_VERSION').existsSync()
            ? null
            : 'Not a PGlite data folder (no PG_VERSION file)',
      PgliteSourceKind.dump => File(path).existsSync() ? null : 'File not found',
    };
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'New PGlite connection' : 'Edit PGlite connection'),
      content: SizedBox(
        width: 480.0,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (value) => (value == null || value.trim().isEmpty) ? 'required' : null,
              ),
              const SizedBox(height: 12.0),
              SegmentedButton<PgliteSourceKind>(
                segments: const [
                  ButtonSegment(value: PgliteSourceKind.directory, label: Text('Data folder')),
                  ButtonSegment(value: PgliteSourceKind.dump, label: Text('Dump file')),
                ],
                selected: {_kind},
                onSelectionChanged: (selected) => setState(() => _kind = selected.single),
              ),
              const SizedBox(height: 12.0),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _path,
                      decoration: InputDecoration(
                        labelText: switch (_kind) {
                          PgliteSourceKind.directory => 'Data folder',
                          PgliteSourceKind.dump => 'Dump file',
                        },
                        hintText: switch (_kind) {
                          PgliteSourceKind.directory => '/path/to/pgdata',
                          PgliteSourceKind.dump => '/path/to/dump.tar.gz',
                        },
                      ),
                      validator: _validatePath,
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  IconButton(
                    tooltip: 'Browse',
                    icon: const Icon(Icons.folder_open),
                    onPressed: _browse,
                  ),
                ],
              ),
              const SizedBox(height: 8.0),
              Text(
                switch (_kind) {
                  PgliteSourceKind.directory =>
                    'Edits are saved to this folder. Runs PGlite in Node.js $kMinimumNodeMajor or newer.',
                  PgliteSourceKind.dump =>
                    'Edits stay in memory until File ▸ Save PGlite dump as…. Runs PGlite in Node.js $kMinimumNodeMajor or newer.',
                },
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12.0),
              SwitchListTile(
                value: _readOnly,
                onChanged: (value) => setState(() => _readOnly = value),
                title: const Text('Read-only'),
                subtitle: const Text('Enforced via SET default_transaction_read_only'),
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
}
