// Where installed hosted plugins are kept between launches: SharedPreferences,
// beside dbscope's other per-machine settings (`UiPrefs`). Each entry is the
// URL the user added and the manifest JSON last fetched from it, so plugins
// register at startup without waiting for the network.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// One installed plugin as saved: its URL and the manifest JSON last
/// fetched from it.
class SavedPlugin {
  const SavedPlugin({required this.url, required this.manifestJson});
  final Uri url;
  final Map<String, Object?> manifestJson;
}

abstract final class _SavedPluginKeys {
  static const url = 'url';
  static const manifest = 'manifest';
}

/// Reads and writes the installed-plugin list. An interface so tests use an
/// in-memory list.
abstract interface class PluginStore {
  Future<List<SavedPlugin>> read();
  Future<void> write(List<SavedPlugin> plugins);
}

class SharedPreferencesPluginStore implements PluginStore {
  const SharedPreferencesPluginStore();

  static const _kKey = 'hostedPlugins.installed';

  @override
  Future<List<SavedPlugin>> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kKey);
    if (raw == null) return const [];
    final json = jsonDecode(raw);
    if (json is! List<Object?>) {
      throw const FormatException('The saved hosted-plugin list is not a JSON list.');
    }
    return [
      for (final entry in json)
        if (entry case {
          _SavedPluginKeys.url: final String url,
          _SavedPluginKeys.manifest: final Map<String, Object?> manifest,
        })
          SavedPlugin(url: Uri.parse(url), manifestJson: manifest)
        else
          throw const FormatException('A saved hosted plugin is missing its URL or manifest.'),
    ];
  }

  @override
  Future<void> write(List<SavedPlugin> plugins) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kKey,
      jsonEncode([
        for (final plugin in plugins)
          {
            _SavedPluginKeys.url: plugin.url.toString(),
            _SavedPluginKeys.manifest: plugin.manifestJson,
          },
      ]),
    );
  }
}
