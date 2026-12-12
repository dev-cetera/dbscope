import 'dart:async';
import 'dart:ui' as ui;

import 'package:code_field/code_field.dart';
// Doom theme wired out — re-enable with the pubspec dep + register line below.
// import 'package:dbscope_doom_plugin/dbscope_doom_plugin.dart';
import 'package:dbscope_hosted_plugins/dbscope_hosted_plugins.dart';
import 'package:dbscope_portal_plugin/dbscope_portal_plugin.dart';
import 'package:dbscope_quick_connect/dbscope_quick_connect.dart';
import 'package:dbscope_vscode_dark_plugin/dbscope_vscode_dark_plugin.dart';
// Warcraft theme wired out — re-enable with the pubspec dep + register line below.
// import 'package:dbscope_warcraft_plugin/dbscope_warcraft_plugin.dart';
import 'package:dbscope_win95_plugin/dbscope_win95_plugin.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'app.dart';
import 'code/code_editor_payload.dart';
import 'code/code_editor_subwindow.dart';
import 'connection/auto_connect.dart';
import 'connection/close_prompt.dart';
import 'connection/registry.dart';
import 'firebase_options.dart';
import 'meta/meta_plugin.dart';
import 'plugins/builtin_plugin.dart';
import 'plugins/dbscope_plugin.dart';
import 'plugins/platform_plugins.dart';
import 'rpc/backend_client.dart';
import 'rpc/isolate_transport.dart';
import 'server/host.dart';
import 'shell/app_state.dart';
import 'shell/command_registry.dart';
import 'shell/ui_prefs.dart';
import 'shell/welcome_dialog.dart';
import 'update/update_service.dart';
import 'util/error_reporting.dart';
import 'util/portable_io.dart';
import 'util/shell_env.dart';

// Entrypoint for both the host (first) window and any subwindows spawned
// via desktop_multi_window. desktop_multi_window invokes main again in a
// fresh isolate with args = ["multi_window", <id>, <payload>].
//
// Host mode: constructs the canonical Server and a LocalTransport-backed
// client. Also installs a host-side router so subwindows can talk to it.
//
// Subwindow mode: constructs an IsolateTransport-backed client. No
// Server here; we proxy to the host's.
//
// Web mode: forced single-window (no desktop_multi_window). The web
// build of `platformConnectionPlugins()` returns a reduced backend
// set (no Postgres-direct, no local SQLite).
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  installErrorHandlers(
    isolateLabel: !kIsWeb && args.isNotEmpty && args.first == 'multi_window'
        ? 'window ${args.length > 1 ? args[1] : '?'}'
        : 'host',
  );
  // Firebase is wired for the web build only. firebase_options.dart is
  // configured for `web` (project dbscope-prod); desktop targets throw
  // UnsupportedError from DefaultFirebaseOptions, so the init is gated on
  // kIsWeb and the desktop isolates are left completely untouched. Not
  // awaited: it downloads the Firebase JS SDK, nothing at startup needs it,
  // and on a cold cache it would hold the first frame back.
  if (kIsWeb) {
    unawaited(
      Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform).then<void>(
        (_) {},
        onError: (Object e, StackTrace s) => debugPrint('Firebase init failed: $e\n$s'),
      ),
    );
  }
  _registerPlugins();
  // Load syntax-highlighting grammars from package assets. Sync after
  // this completes — every CodeViewer / SyntaxHighlightPlugin reads
  // from GrammarRegistry.defaults. Asset loading goes through
  // rootBundle which works in every Flutter engine, including
  // desktop_multi_window subwindows.
  await loadBundledGrammars();

  final isSubwindow = !kIsWeb && args.isNotEmpty && args.first == 'multi_window';

  // Code-editor subwindow: detect FIRST, before any plugin-channel work.
  // The subwindow's Flutter engine doesn't auto-register the host's
  // plugins (SharedPreferences, secure storage, etc.), so calling
  // `AppState.loadPersisted()` here would raise a channel-error on
  // macOS/Windows. The code editor doesn't need any of that state —
  // theme, language, and initial text travel in the launch payload.
  if (isSubwindow) {
    final payload = args.length > 2 ? args[2] : '';
    if (CodeEditorLaunchPayload.isCodeEditorPayload(payload)) {
      final windowId = int.tryParse(args.length > 1 ? args[1] : '0') ?? -1;
      runApp(
        CodeEditorSubwindowApp(
          windowId: windowId,
          payload: CodeEditorLaunchPayload.fromJsonString(payload),
        ),
      );
      return;
    }
  }

  // Restore persisted UI preferences (sidebar/inspector sizes, theme,
  // SQL editor height) before the first frame paints so the saved
  // sizes drive initial layout instead of the in-memory defaults.
  // UiPrefs.init swallows channel errors and falls back to defaults,
  // so this is safe even if SharedPreferences isn't bound here.
  await AppState.instance.loadPersisted();

  // Read the user's shell env file (~/.zshenv by default) now that the
  // configured path is known. A GUI-launched app inherits launchd's
  // minimal environment, so this is the only way an `export FOO=bar` in
  // the user's profile reaches `envValue`. Never throws; a missing file
  // just means "process environment only".
  await ShellEnv.instance.load(path: UiPrefs.instance.envFilePath);

  if (isSubwindow) {
    final windowIdRaw = args.length > 1 ? args[1] : '0';
    final payload = args.length > 2 ? args[2] : '';
    final windowId = int.tryParse(windowIdRaw) ?? -1;
    WindowRouter.instance.windowId = windowId;

    final transport = IsolateTransport();
    final client = BackendClient(transport);
    ConnectionRegistry.instance.bind(client: client);
    await ConnectionRegistry.instance.load();
    WidgetsBinding.instance.addObserver(_SubwindowQuitHook());
    runApp(
      DBScopeApp(
        backend: client,
        windowId: windowId,
        launchPayload: payload,
      ),
    );
    return;
  }

  // Host window (or, on web, the only window).
  final host = HostBackend.create();
  if (!kIsWeb) {
    // Wire subwindow→host routing. Skipped on web — there are no
    // subwindows and HostWindowRouter would try to install a
    // desktop_multi_window method-channel handler that doesn't exist.
    HostWindowRouter(
      dispatch: (env, fromWindowId, reply) => host.server.dispatch(
        env,
        reply,
        caller: fromWindowId,
      ),
    );
  }
  ConnectionRegistry.instance.bind(client: host.localClient);
  await ConnectionRegistry.instance.load();
  // Restore the previous session: tabs first (so they're in the bar
  // when the first frame paints), then reopen the last-used connection
  // if it still exists. Sub-windows skip this; only the host owns the
  // persisted session.
  AppState.instance.enableTabPersistence();
  AppState.instance.restorePersistedTabs();
  // A launch that names a connection (a project's start script setting
  // DBSCOPE_AUTO_*, a tool setting a quick connect address, or a web link
  // carrying one) wins over whatever connection was last open in the GUI.
  final startupConnection = AutoConnectRegistry.instance.openerForLaunch(
    AppLaunch(environment: processEnvironment(), linkFragment: takeLaunchLinkFragment()),
  );
  if (startupConnection != null) {
    // Don't await, for the same reason as the branch below.
    unawaited(startupConnection());
  } else {
    final lastConnectionId = UiPrefs.instance.lastConnectionId;
    if (lastConnectionId != null &&
        ConnectionRegistry.instance.profileById(lastConnectionId) != null) {
      // Don't await: auto-connect must not block the first frame, and
      // backends that prompt for credentials (e.g. TOTP) need a
      // BuildContext that doesn't exist yet.
      unawaited(ConnectionRegistry.instance.setActive(lastConnectionId));
    }
  }
  WidgetsBinding.instance.addObserver(_HostQuitHook(host: host));
  // Web: refresh prompt when a newer deploy is live. macOS: install-update
  // prompt when a newer GitHub release exists. Off for unstamped local builds.
  UpdateService.instance.start();
  runApp(
    DBScopeApp(
      backend: host.localClient,
      showWelcome: shouldShowWelcome(
        seen: UiPrefs.instance.welcomeSeen,
        hasSavedProfiles: ConnectionRegistry.instance.profiles.isNotEmpty,
        autoConnecting: startupConnection != null,
      ),
    ),
  );
}

class _HostQuitHook extends WidgetsBindingObserver {
  _HostQuitHook({required this.host});
  final HostBackend host;

  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    if (!await _mayCloseConnectionsOnQuit()) return ui.AppExitResponse.cancel;
    await _quitStep('save open tabs', AppState.instance.flushTabs);
    await _quitStep('close connections', ConnectionRegistry.instance.disconnectAll);
    await _quitStep('stop the backend', host.dispose);
    return ui.AppExitResponse.exit;
  }
}

/// Asks before quitting closes a connection with unsaved edits. Quitting goes
/// ahead when this window shows no UI to ask in.
Future<bool> _mayCloseConnectionsOnQuit() async {
  final context = appNavigatorKey.currentState?.overlay?.context;
  if (context == null) return true;
  return mayCloseConnections(context, ConnectionRegistry.instance.openConnectionIds);
}

/// Longest one quit step may take. Closing a connection to a database that
/// went away can wait on a dead socket, and quitting must never hang on it.
const _kQuitStepTimeout = Duration(seconds: 3);

/// Runs one cleanup step on quit. A step that throws or hangs is logged and
/// skipped, so the app always quits.
Future<void> _quitStep(String name, Future<void> Function() step) async {
  try {
    await step().timeout(_kQuitStepTimeout);
  } catch (e, st) {
    debugPrint('Quit: could not $name: $e');
    recordError(e, st, context: 'quit: $name');
  }
}

// Universal plugin registration — one shape for every contribution.
//
// Every entry here implements [DbscopePlugin]. Its `register(host)`
// wires whatever the plugin contributes (themes, connection kinds, tab
// kinds, menu items, sidebar actions, AI brokers) into the matching
// per-domain registry exposed by [DbscopeHost].
//
// Adding a new plugin = one new line in this list. Removing one =
// delete the line + delete the package's pubspec dependency. Nothing
// in the host references a plugin by name.
//
// Registration order matters for themes (first registered = fallback
// + appears first in the View menu). Order is otherwise free.
void _registerPlugins() {
  final registry = DbscopePluginRegistry.instance;

  // Host built-ins (tab kinds, sidebar actions, AI brokers).
  registry.register(BuiltinPlugin());

  // Schema metadata: named queries, dashboards, the Metadata menu.
  registry.register(MetaPlugin());

  // Theme plugins. The first one registered is the default (and the fallback
  // when a saved theme no longer exists), so VS Code Dark goes first: it
  // registers its orange variant (the default) before the original blue one.
  registry.register(VsCodeDarkThemePlugin());
  // Doom theme wired out — re-enable by restoring the import + pubspec dep.
  // registry.register(DoomPlugin());
  registry.register(Win95ThemePlugin());
  // Warcraft theme wired out — re-enable by restoring the import + pubspec dep.
  // registry.register(WarcraftThemePlugin());
  registry.register(PortalThemePlugin());

  // Platform-conditional connection-kind plugins.
  platformConnectionPlugins().forEach(registry.register);

  // Hosted plugins: connection kinds from manifests added by URL.
  registry.register(HostedPluginsPlugin());

  // Quick connect: a ready connection offered at an address by another
  // tool (File ▸ Quick connect…, or DBSCOPE_QUICK_CONNECT_URL at launch).
  registry.register(QuickConnectPlugin());
}

class _SubwindowQuitHook extends WidgetsBindingObserver {
  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    if (!await _mayCloseConnectionsOnQuit()) return ui.AppExitResponse.cancel;
    await _quitStep('close connections', ConnectionRegistry.instance.disconnectAll);
    return ui.AppExitResponse.exit;
  }
}
