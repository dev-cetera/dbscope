// A launch can name the connection to open on startup. On the desktop it
// does so through environment variables: a project's start script sets
// `DBSCOPE_AUTO_*` (read by the Postgres plugin), a tool sets a quick
// connect address (read by the quick connect plugin). In the web build it
// does so through the page link's fragment (`…#<quick connect address>`),
// which web/index.html takes out of the address bar before Flutter starts.
// A plugin that understands a launch registers a reader here; main.dart
// opens what it returns instead of restoring the last-used connection.

import 'profile.dart';
import 'registry.dart';

/// Opens the connection a launch asked for. Not awaited by startup: it must
/// not hold up the first frame, and it reports its own failures.
typedef AutoConnectOpen = Future<void> Function();

/// How dbscope was started.
class AppLaunch {
  const AppLaunch({this.environment = const {}, this.linkFragment});

  /// The process environment (desktop). Empty in a browser.
  final Map<String, String> environment;

  /// The fragment of the link that opened the web build, without the `#`.
  /// Null on the desktop, and when the link had none.
  final String? linkFragment;
}

/// How to open the connection [launch] asks for, or null when it names
/// none this reader understands.
typedef AutoConnectReader = AutoConnectOpen? Function(AppLaunch launch);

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

  /// How to open the connection [launch] asks for, or null when no reader
  /// finds one. Two readers answering is a conflict between plugins (or a
  /// launcher that set both), so it throws.
  AutoConnectOpen? openerForLaunch(AppLaunch launch) {
    final answers = [
      for (final entry in _byPluginId.entries)
        if (entry.value(launch) case final open?) (pluginId: entry.key, open: open),
    ];
    if (answers.length > 1) {
      throw StateError(
        'More than one plugin reads a startup connection from the launch: '
        '${answers.map((answer) => answer.pluginId).join(', ')}',
      );
    }
    return answers.firstOrNull?.open;
  }
}
