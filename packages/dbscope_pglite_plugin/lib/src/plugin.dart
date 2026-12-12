import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/plugin.dart';
import 'package:dbscope/plugins/dbscope_plugin.dart';
import 'package:dbscope/shell/command_registry.dart';
import 'package:flutter/material.dart';

import 'executor.dart';
import 'pglite_server.dart';
import 'pglite_source.dart';
import 'profile_dialog.dart';
import 'save_dump_action.dart';

/// Universal-plugin wrapper. Registered on desktop only
/// (`lib/plugins/platform_plugins_io.dart`): it starts Node, which the web
/// build can't.
class PglitePlugin extends DbscopePlugin {
  @override
  String get id => kPgliteKind;
  @override
  String get label => 'PGlite';

  @override
  void register(DbscopeHost host) {
    host.connections.register(PgliteKindPlugin(PgliteServers.instance));
    host.commands.register(
      CommandContribution(
        menu: AppMenu.file.label,
        build: () => [
          KeyCommand(
            id: 'save_pglite_dump',
            hiddenFrom: const {KeySurface.agents},
            label: 'Save PGlite dump as…',
            onRun: (_) => saveActivePgliteDumpAs(appContext()),
          ),
        ],
      ),
    );
  }
}

/// Opens a PGlite data folder or dump: starts (or reuses) a PGlite server
/// for it and connects to that as Postgres.
class PgliteKindPlugin implements ConnectionKindPlugin {
  const PgliteKindPlugin(this._servers);

  final PgliteServers _servers;

  @override
  String get id => kPgliteKind;

  @override
  String get label => 'PGlite';

  @override
  Future<OpenResult> open(
    ConnectionProfile profile, {
    BuildContext? context,
  }) async {
    final executor = await PgliteExecutor.open(_servers, PgliteSource.fromProfile(profile));
    return OpenResult(executor: executor);
  }

  @override
  Future<ConnectionProfile?> showProfileDialog(
    BuildContext context, {
    ConnectionProfile? initial,
  }) {
    return showDialog<ConnectionProfile>(
      context: context,
      builder: (_) => PgliteConnectionDialog(initial: initial),
    );
  }
}
