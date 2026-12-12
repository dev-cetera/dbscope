import 'dart:async';

import 'package:dbscope/plugins/dbscope_plugin.dart';
import 'package:dbscope/shell/command_registry.dart';
import 'package:dbscope/util/error_reporting.dart';
import 'package:http/http.dart' as http;

import 'hosted_connection_kind.dart';
import 'hosted_http.dart';
import 'hosted_plugin_loader.dart';
import 'hosted_sign_in.dart';
import 'plugin_store.dart';
import 'ui/add_plugin_dialog.dart';
import 'ui/manage_plugins_dialog.dart';
import 'ui/problems_banner.dart';

/// Hosted plugins: connection kinds described by JSON manifests the user
/// adds from an HTTPS URL. Registers the File menu entries, the problems
/// banner, and (through [HostedPluginLoader]) one connection kind per
/// manifest kind.
class HostedPluginsPlugin extends DbscopePlugin {
  @override
  String get id => 'hosted-plugins';

  @override
  String get label => 'Hosted plugins';

  @override
  void register(DbscopeHost host) {
    final hostedHttp = HostedHttp(http.Client());
    final signIn = HostedSignIn(hostedHttp);
    final loader = HostedPluginLoader(
      store: const SharedPreferencesPluginStore(),
      fetch: hostedHttp.fetchManifest,
      kinds: host.connections,
      kindFor: (manifest, kind) =>
          HostedConnectionKind(manifest: manifest, spec: kind, http: hostedHttp, signIn: signIn),
    );
    host.commands.register(
      CommandContribution(
        menu: AppMenu.file.label,
        build: () => [
          KeyCommand(
            id: 'add_hosted_plugin',
            hiddenFrom: const {KeySurface.agents},
            label: 'Add plugin from URL…',
            onRun: (_) => showAddPluginDialog(appContext(), loader: loader),
          ),
          KeyCommand(
            id: 'manage_hosted_plugins',
            hiddenFrom: const {KeySurface.agents},
            label: 'Hosted plugins…',
            onRun: (_) => showManagePluginsDialog(appContext(), loader: loader),
          ),
        ],
      ),
    );
    host.overlays.register((_) => HostedPluginProblemsBanner(loader: loader));
    // Saved manifests register as soon as settings storage answers (before
    // main() restores the last connection, which waits on the same
    // storage); re-fetching each one then runs in the background.
    unawaited(
      loader.start().catchError((Object e, StackTrace st) {
        recordError(e, st, context: 'hosted plugins: start');
      }),
    );
  }
}
