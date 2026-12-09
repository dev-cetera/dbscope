// A launch can name the connection to open on startup through environment
// variables: a project's start script sets `DBSCOPE_AUTO_*` (read by the
// Postgres plugin), a tool sets a quick connect address (read by the quick
// connect plugin). A plugin that understands such variables registers a
// reader here; main.dart opens what it returns instead of restoring the
// last-used connection.

import 'profile.dart';
import 'registry.dart';

/// Opens the connection a launch asked for. Not awaited by startup: it must
/// not hold up the first frame, and it reports its own failures.
typedef AutoConnectOpen = Future<void> Function();

/// How to open the connection [environment] asks for, or null when it
/// names none this reader understands.
typedef AutoConnectReader = AutoConnectOpen? Function(Map<String, String> environment);

/// The [AutoConnectOpen] for a reader that builds [profile] straight from
/// the environment: save it and make it the active connection.
AutoConnectOpen connectProfileAtStartup(ConnectionProfile profile) =>
    () => ConnectionRegistry.instance.connectProfile(profile);

/// Process-wide registry, filled by plugins through `host.autoConnect`.
class AutoConnectRegistry {
  AutoConnectRegistry._();
  static final instance = AutoConnectRegistry._();

  final Map<String, AutoConnectReader> _byPluginId = {};

  /// Registers [reader] for the plugin [pluginId]. Registering the same id
  /// again replaces it.
  void register(String pluginId, AutoConnectReader reader) {
    _byPluginId[pluginId] = reader;
  }

  /// How to open the connection [environment] asks for, or null when no
  /// reader finds one. Two readers answering is a conflict between plugins
  /// (or a launcher that set both), so it throws.
  AutoConnectOpen? openerFromEnvironment(Map<String, String> environment) {
    final answers = [
      for (final entry in _byPluginId.entries)
        if (entry.value(environment) case final open?) (pluginId: entry.key, open: open),
    ];
    if (answers.length > 1) {
      throw StateError(
        'More than one plugin reads a startup connection from the environment: '
        '${answers.map((answer) => answer.pluginId).join(', ')}',
      );
    }
    return answers.firstOrNull?.open;
  }
}
