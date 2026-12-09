import 'package:dbscope/connection/close_prompt.dart';
import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/connection/registry.dart';
import 'package:dbscope/db/plugin.dart';

import 'offer.dart';
import 'quick_connect.dart';

/// Quick connect's [QuickConnectTarget] in the app: this window's
/// [ConnectionRegistry], with connection kinds looked up through the plugin
/// registry only, so any kind a plugin adds can be offered.
class RegistryQuickConnectTarget implements QuickConnectTarget {
  RegistryQuickConnectTarget(this._kinds);
  final ConnectionKindRegistry _kinds;

  ConnectionRegistry get _connections => ConnectionRegistry.instance;

  @override
  bool hasKind(String kind) => _kinds.lookup(kind) != null;

  @override
  Future<void> connect(ConnectionProfile profile) async {
    await _connections.connectProfile(profile);
    _requireOpen(profile);
  }

  @override
  bool isConnected(String profileId) => _connections.isConnectedFor(profileId);

  @override
  Future<void> renew(ConnectionProfile profile) async {
    // Renewing reopens the connection, which would drop edits that live only
    // in memory (a PGlite dump), and nobody is there to ask.
    if (await wouldLoseUnsavedWork(profile.id)) {
      throw const QuickConnectException(
        'It has unsaved edits, so it was not reopened with the new access.',
      );
    }
    await _connections.updateProfile(profile);
    await _connections.reconnect(profile.id);
    _requireOpen(profile);
  }

  /// Throws the connection's own error when [profile] didn't open.
  void _requireOpen(ConnectionProfile profile) {
    if (_connections.isConnectedFor(profile.id)) return;
    // The registry keeps the error of the active connection only.
    final error = _connections.activeId == profile.id ? _connections.lastError : null;
    throw QuickConnectException(error ?? '"${profile.name}" did not open.');
  }
}
