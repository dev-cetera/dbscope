// Connection-kind plugin surface.
//
// Each "kind" of database connection (postgres, an external HTTP-mediated
// API, etc.) is a plugin that owns:
// - a kind id ('postgres', 'sqlite', ...) — the string serialised in
// ConnectionProfile.kind on disk
// - a label for the UI
// - a factory that opens a DbExecutor from a profile
// - a connection-dialog builder used when the user adds a profile of
// this kind
//
// Every kind, Postgres and SQLite included, lives in a sibling Dart package
// and registers through `host.connections` from its plugin's `register()`.
// The core never imports a plugin by name — removing a plugin means deleting
// its package + its single `register()` line (main.dart or
// lib/plugins/platform_plugins_io.dart).

import 'package:flutter/widgets.dart';

import '../connection/profile.dart';
import 'executor.dart';

/// Result of opening a connection through a plugin: the executor plus any
/// updates the plugin made to the profile (e.g. a plugin may have learned
/// a refresh token during login and wants it persisted).
class OpenResult {
  const OpenResult({required this.executor, this.updatedProfile});
  final DbExecutor executor;
  final ConnectionProfile? updatedProfile;
}

abstract class ConnectionKindPlugin {
  String get id;
  String get label;

  /// Open a connection for [profile]. May prompt the user (e.g. for a
  /// TOTP code); [context] is the active BuildContext if a UI prompt is
  /// needed. Plugins that never need UI can ignore [context].
  Future<OpenResult> open(ConnectionProfile profile, {BuildContext? context});

  /// Show the "new connection" or "edit connection" dialog for this kind.
  /// Returns the entered profile or null if the user cancelled.
  Future<ConnectionProfile?> showProfileDialog(
    BuildContext context, {
    ConnectionProfile? initial,
  });
}

/// A connection kind whose database is one local file. The File menu shows
/// [openFileMenuLabel] for it; choosing it asks the user for a file and
/// connects to it.
abstract interface class LocalFileConnectionKind implements ConnectionKindPlugin {
  /// The File-menu item, e.g. `Open .db file…`.
  String get openFileMenuLabel;

  /// Key chord strings for key_flow, e.g. `const ['meta+o']`.
  List<String> get openFileKeys;

  /// Asks the user for a file. Returns the profile that opens it, or null
  /// when they cancelled.
  Future<ConnectionProfile?> pickFileProfile(BuildContext context);
}

/// Process-wide registry, filled by connection plugins during main().
class ConnectionKindRegistry {
  ConnectionKindRegistry._();
  static final instance = ConnectionKindRegistry._();

  final Map<String, ConnectionKindPlugin> _kinds = {};

  void register(ConnectionKindPlugin plugin) {
    _kinds[plugin.id] = plugin;
  }

  /// Removes the kind registered as [id]. For plugins whose kinds come and
  /// go at runtime (a hosted plugin the user removes). Saved profiles of
  /// that kind stay, and fail to connect with "No connection-kind plugin
  /// registered" until the kind is registered again.
  void unregister(String id) {
    if (_kinds.remove(id) == null) {
      throw StateError('No connection kind plugin registered for "$id"');
    }
  }

  ConnectionKindPlugin? lookup(String id) => _kinds[id];

  List<ConnectionKindPlugin> get all => List.unmodifiable(_kinds.values);

  ConnectionKindPlugin require(String id) {
    final plugin = _kinds[id];
    if (plugin == null) {
      throw StateError('No connection kind plugin registered for "$id"');
    }
    return plugin;
  }
}
