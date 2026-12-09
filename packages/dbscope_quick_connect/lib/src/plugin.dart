import 'package:dbscope/plugins/dbscope_plugin.dart';
import 'package:dbscope/shell/menu_spec.dart';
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

/// Quick connect: File ▸ Quick connect…, the launch variable
/// [kQuickConnectUrlVariable], and the banner that shows a failure nobody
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
    host.menus.register(
      MenuContribution(
        menu: 'File',
        build: (context) => MenuItemSpec(
          label: 'Quick connect…',
          onSelected: () => showQuickConnectDialog(context, quickConnect: quickConnect),
        ),
      ),
    );
    host.overlays.register((_) => QuickConnectProblemBanner(quickConnect: quickConnect));
    host.autoConnect.register(id, (environment) {
      final address = environment[kQuickConnectUrlVariable];
      if (address == null || address.trim().isEmpty) return null;
      return () => quickConnect.connectAtLaunch(address);
    });
  }
}
