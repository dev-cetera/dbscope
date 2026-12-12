import 'package:dbscope/connection/auto_connect.dart';
import 'package:dbscope/plugins/dbscope_plugin.dart';
import 'package:dbscope/shell/command_registry.dart';
import 'package:http/http.dart' as http;

import 'offer_fetcher.dart';
import 'quick_connect.dart';
import 'registry_target.dart';
import 'ui/problem_banner.dart';
import 'ui/quick_connect_dialog.dart';

/// The launch variable a tool sets to the offer's address, so dbscope opens
/// already connected. An environment variable, never an argument: another
/// program can read a process's arguments.
const kQuickConnectUrlVariable = 'DBSCOPE_QUICK_CONNECT_URL';

/// How [launch] asks quick connect to open a connection: the desktop's
/// [kQuickConnectUrlVariable], or the web link's fragment. Null when it
/// asks for none.
AutoConnectOpen? quickConnectLaunchOpener(QuickConnect quickConnect, AppLaunch launch) {
  final address = launch.environment[kQuickConnectUrlVariable];
  if (address != null && address.trim().isNotEmpty) {
    return () => quickConnect.connectAtLaunch(address);
  }
  final fragment = launch.linkFragment;
  if (fragment != null && fragment.trim().isNotEmpty) {
    return () => quickConnect.connectFromLink(fragment);
  }
  return null;
}

/// Quick connect: File ▸ Quick connect…, the launch variable
/// [kQuickConnectUrlVariable] or a web link's fragment, and the banner that shows a failure nobody
/// was waiting on.
class QuickConnectPlugin extends DbscopePlugin {
  @override
  String get id => 'quick-connect';

  @override
  String get label => 'Quick connect';

  @override
  void register(DbscopeHost host) {
    final quickConnect = QuickConnect(
      fetcher: QuickConnectFetcher(http.Client()),
      target: RegistryQuickConnectTarget(host.connections),
    );
    host.commands.register(
      CommandContribution(
        menu: AppMenu.file.label,
        build: () => [
          KeyCommand(
            id: 'quick_connect',
            hiddenFrom: const {KeySurface.agents},
            label: 'Quick connect…',
            onRun: (_) => showQuickConnectDialog(appContext(), quickConnect: quickConnect),
          ),
        ],
      ),
    );
    host.overlays.register((_) => QuickConnectProblemBanner(quickConnect: quickConnect));
    host.autoConnect.register(id, (launch) => quickConnectLaunchOpener(quickConnect, launch));
  }
}
