import 'dart:io';

import 'package:dbscope/connection/registry.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:widgets/widgets.dart';

import 'executor.dart';
import 'pglite_source.dart';

/// File ▸ Save PGlite dump as…: writes the active PGlite connection's
/// database, edits included, to a dump file the user picks. This is how
/// edits to a dump are kept, since the dump itself is never written over
/// unless the user picks it here (the save panel asks before replacing).
Future<void> saveActivePgliteDumpAs(BuildContext context) async {
  final executor = ConnectionRegistry.instance.connection;
  if (executor is! PgliteExecutor || !executor.isOpen) {
    showToast(context, 'Connect to a PGlite database first.');
    return;
  }
  final source = executor.source;
  final location = await getSaveLocation(
    suggestedName: suggestedDumpName(source),
    acceptedTypeGroups: const [
      XTypeGroup(label: 'PGlite dump', extensions: ['tar.gz', 'tgz']),
    ],
  );
  if (location == null) return;
  try {
    await executor.lease.server.saveDump(location.path);
    if (context.mounted) showToast(context, 'Saved to ${location.path}');
  } on Object catch (e) {
    if (context.mounted) showToast(context, "Couldn't save the dump: $e");
  }
}

/// `app-edited.tar.gz` for a dump called `app.tar.gz`, so the save panel
/// starts on a new name; a data folder `data` suggests `data.tar.gz`.
String suggestedDumpName(PgliteSource source) {
  final name = File(source.path).uri.pathSegments.where((segment) => segment.isNotEmpty).last;
  return switch (source.kind) {
    PgliteSourceKind.directory => '$name.tar.gz',
    PgliteSourceKind.dump => '${_withoutDumpExtension(name)}-edited.tar.gz',
  };
}

String _withoutDumpExtension(String name) {
  for (final extension in const ['.tar.gz', '.tgz', '.tar']) {
    if (name.endsWith(extension)) return name.substring(0, name.length - extension.length);
  }
  return name;
}
