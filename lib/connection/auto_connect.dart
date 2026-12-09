// A command-line launch can name the database to open on startup through
// environment variables (`DBSCOPE_AUTO_*`, read by the Postgres plugin). A
// plugin that understands such variables registers a reader here; main.dart
// connects to the profile it returns instead of restoring the last-used
// connection.

import 'profile.dart';

/// The profile [environment] asks to open on startup, or null when it names
/// none this reader understands.
typedef AutoConnectReader = ConnectionProfile? Function(Map<String, String> environment);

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

  /// The profile [environment] asks to open, or null when no reader finds
  /// one. Two readers answering is a conflict between plugins, so it throws.
  ConnectionProfile? profileFromEnvironment(Map<String, String> environment) {
    final answers = [
      for (final entry in _byPluginId.entries)
        if (entry.value(environment) case final profile?) (pluginId: entry.key, profile: profile),
    ];
    if (answers.length > 1) {
      throw StateError(
        'More than one plugin reads a startup connection from the environment: '
        '${answers.map((answer) => answer.pluginId).join(', ')}',
      );
    }
    return answers.firstOrNull?.profile;
  }
}
