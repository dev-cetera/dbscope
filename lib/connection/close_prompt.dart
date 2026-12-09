// The question dbscope asks before closing a connection whose edits would be
// lost (`HoldsUnsavedWork`, e.g. a PGlite dump): save them, close without
// saving, or keep the connection open. Every close a person starts goes
// through [mayCloseConnections] first; closes nobody asked for (a crash) can't.

import 'package:flutter/material.dart';
import 'package:widgets/widgets.dart';

import '../db/executor.dart';
import '../db/unsaved_work.dart';
import '../util/error_reporting.dart';
import 'registry.dart';

/// Asks about each of [profileIds] whose open connection holds unsaved work,
/// one at a time. True when every one may close (nothing unsaved, saved, or
/// the person chose to close without saving); false as soon as the person
/// keeps one open or a save fails.
Future<bool> mayCloseConnections(BuildContext context, Iterable<String?> profileIds) {
  final registry = ConnectionRegistry.instance;
  return mayCloseExecutors(context, [
    for (final id in profileIds.nonNulls.toSet())
      if (registry.connectionFor(id) case final executor?)
        (
          name:
              (registry.profileById(id) ?? (throw StateError('open connection $id has no profile')))
                  .name,
          executor: executor,
        ),
  ]);
}

/// [mayCloseConnections] for executors at hand, each with the connection name
/// the question shows.
Future<bool> mayCloseExecutors(
  BuildContext context,
  List<({String name, DbExecutor executor})> connections,
) async {
  for (final (:name, :executor) in connections) {
    if (!executor.isOpen || executor is! HoldsUnsavedWork) continue;
    final work = executor as HoldsUnsavedWork;
    String? cantTell;
    try {
      if (!await work.hasUnsavedWork()) continue;
    } on Object catch (e, st) {
      recordError(e, st, context: 'checking $name for unsaved edits');
      cantTell = '$e';
    }
    if (!context.mounted) return false;
    final choice = await _ask(context, name: name, cantTell: cantTell);
    switch (choice) {
      case null || _CloseChoice.keepOpen:
        return false;
      case _CloseChoice.closeWithoutSaving:
        continue;
      case _CloseChoice.save:
        try {
          if (!await work.saveUnsavedWork()) return false;
        } on Object catch (e) {
          if (context.mounted) showToast(context, "Couldn't save: $e");
          return false;
        }
    }
  }
  return true;
}

/// For closes nobody is asked about (a background renewal): whether closing
/// [profileId]'s connection now would lose edits. True when it can't tell.
Future<bool> wouldLoseUnsavedWork(String profileId) async {
  final executor = ConnectionRegistry.instance.connectionFor(profileId);
  if (executor == null || !executor.isOpen || executor is! HoldsUnsavedWork) return false;
  try {
    return await (executor as HoldsUnsavedWork).hasUnsavedWork();
  } on Object catch (e, st) {
    recordError(e, st, context: 'checking $profileId for unsaved edits');
    return true;
  }
}

enum _CloseChoice { save, closeWithoutSaving, keepOpen }

Future<_CloseChoice?> _ask(
  BuildContext context, {
  required String name,
  required String? cantTell,
}) {
  return showDialog<_CloseChoice>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      void choose(_CloseChoice choice) => Navigator.of(dialogContext).pop(choice);
      return AlertDialog(
        title: Text('Save your edits to "$name"?'),
        content: Text(
          cantTell == null
              ? "They're only in memory. Closing the connection without saving loses them."
              : "dbscope couldn't check for unsaved edits ($cantTell). If there are "
                    'any, closing the connection without saving loses them.',
        ),
        actions: [
          TextButton(onPressed: () => choose(_CloseChoice.keepOpen), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            onPressed: () => choose(_CloseChoice.closeWithoutSaving),
            child: const Text("Don't save"),
          ),
          FilledButton(onPressed: () => choose(_CloseChoice.save), child: const Text('Save…')),
        ],
      );
    },
  );
}
