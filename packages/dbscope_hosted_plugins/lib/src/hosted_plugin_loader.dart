// Turns hosted plugin manifests into connection kinds. The loader owns the
// installed list: it registers every saved manifest's kinds through the
// normal ConnectionKindRegistry at startup, re-fetches each manifest to pick
// up changes, and adds or removes plugins when the user asks. The core never
// learns that a kind came from a manifest.
//
// A manifest that fails to re-fetch keeps its saved copy registered, so
// saved connections keep working, and the failure is listed in [problems]
// for the startup banner and the Hosted plugins dialog to show.

import 'package:dbscope/db/plugin.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException;

import 'manifest.dart';
import 'plugin_store.dart';

/// Builds the connection kind for one kind of one manifest.
typedef HostedKindFactory = ConnectionKindPlugin Function(
  HostedPluginManifest manifest,
  HostedKindSpec kind,
);

/// Fetches and checks the manifest at a URL.
typedef ManifestFetcher = Future<HostedPluginManifest> Function(Uri url);

/// A plugin the user can't add, with a sentence saying why.
class AddPluginException implements Exception {
  const AddPluginException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Something wrong with an installed plugin, shown to the user.
class HostedPluginProblem {
  const HostedPluginProblem({required this.url, required this.pluginName, required this.message});
  final Uri url;

  /// The plugin's name, or its URL when even the saved copy is unreadable.
  final String pluginName;
  final String message;
}

class HostedPluginLoader extends ChangeNotifier {
  HostedPluginLoader({
    required PluginStore store,
    required ManifestFetcher fetch,
    required ConnectionKindRegistry kinds,
    required HostedKindFactory kindFor,
  }) : _store = store,
       _fetch = fetch,
       _kinds = kinds,
       _kindFor = kindFor;

  final PluginStore _store;
  final ManifestFetcher _fetch;
  final ConnectionKindRegistry _kinds;
  final HostedKindFactory _kindFor;

  final List<HostedPluginManifest> _installed = [];
  final List<HostedPluginProblem> _problems = [];

  /// Installed plugins, in the order they were added.
  List<HostedPluginManifest> get installed => List.unmodifiable(_installed);

  /// What went wrong loading or re-fetching installed plugins.
  List<HostedPluginProblem> get problems => List.unmodifiable(_problems);

  /// Registers every saved plugin, then re-fetches each one. Call once at
  /// startup.
  Future<void> start() async {
    final List<SavedPlugin> saved;
    try {
      saved = await _store.read();
    } on MissingPluginException {
      // Subwindows run their own Flutter engine without the settings
      // plugin, so they have no saved list to read; hosted kinds are
      // available in the main window.
      debugPrint('Hosted plugins: settings storage is not available in this window.');
      return;
    }
    for (final plugin in saved) {
      try {
        _register(parseHostedManifest(plugin.manifestJson, sourceUrl: plugin.url));
      } on ManifestException catch (e) {
        _problems.add(
          HostedPluginProblem(
            url: plugin.url,
            pluginName: plugin.url.toString(),
            message: 'The saved copy could not be read: ${e.message}',
          ),
        );
      }
    }
    notifyListeners();
    for (final manifest in List.of(_installed)) {
      await _refresh(manifest);
    }
  }

  /// Fetches the manifest at [url] without installing it, for the user to
  /// review. Throws [AddPluginException] if it is already installed.
  Future<HostedPluginManifest> preview(Uri url) async {
    _checkNotInstalled(url: url);
    final manifest = await _fetch(url);
    _checkNotInstalled(url: url, id: manifest.id);
    return manifest;
  }

  /// Installs [manifest] (from [preview]) and registers its kinds.
  Future<void> add(HostedPluginManifest manifest) async {
    _checkNotInstalled(url: manifest.sourceUrl, id: manifest.id);
    await _store.write([..._saved, _savedFrom(manifest)]);
    _register(manifest);
    notifyListeners();
  }

  /// Uninstalls the plugin added from [url]. Saved connections of its
  /// kinds stay, and can't connect until it is added again.
  Future<void> remove(Uri url) async {
    final manifest = _installed.firstWhere(
      (installed) => installed.sourceUrl == url,
      orElse: () => throw StateError('No hosted plugin is installed from $url.'),
    );
    await _store.write([
      for (final installed in _installed)
        if (installed.sourceUrl != url) _savedFrom(installed),
    ]);
    _unregister(manifest);
    _installed.remove(manifest);
    _problems.removeWhere((problem) => problem.url == url);
    notifyListeners();
  }

  /// Hides [problem] until the next launch.
  void dismiss(HostedPluginProblem problem) {
    _problems.remove(problem);
    notifyListeners();
  }

  Future<void> _refresh(HostedPluginManifest saved) async {
    final HostedPluginManifest fresh;
    try {
      fresh = await _fetch(saved.sourceUrl);
    } on Exception catch (e) {
      if (!_installed.contains(saved)) return;
      _addProblem(
        saved,
        'It could not be refreshed, so dbscope is using the copy saved earlier. $e',
      );
      return;
    }
    if (!_installed.contains(saved)) return;
    if (fresh.id != saved.id) {
      _addProblem(
        saved,
        'Its manifest now has the id "${fresh.id}" instead of "${saved.id}". dbscope is using the copy '
        'saved earlier; remove the plugin and add it again to use the new one.',
      );
      return;
    }
    final index = _installed.indexOf(saved);
    if (index < 0) return;
    _unregister(saved);
    _installed.removeAt(index);
    _register(fresh, at: index);
    await _store.write(_saved);
    notifyListeners();
  }

  void _addProblem(HostedPluginManifest manifest, String message) {
    _problems.add(
      HostedPluginProblem(url: manifest.sourceUrl, pluginName: manifest.name, message: message),
    );
    notifyListeners();
  }

  void _checkNotInstalled({required Uri url, String? id}) {
    for (final installed in _installed) {
      if (installed.sourceUrl == url) {
        throw AddPluginException('"${installed.name}" is already installed from this URL.');
      }
      if (installed.id == id) {
        throw AddPluginException(
          'A plugin with the id "$id" ("${installed.name}") is already installed from ${installed.sourceUrl}.',
        );
      }
    }
  }

  void _register(HostedPluginManifest manifest, {int? at}) {
    _installed.insert(at ?? _installed.length, manifest);
    for (final kind in manifest.kinds) {
      final plugin = _kindFor(manifest, kind);
      if (plugin.id != manifest.kindIdFor(kind)) {
        throw StateError(
          'A hosted kind must register as "${manifest.kindIdFor(kind)}", not "${plugin.id}".',
        );
      }
      _kinds.register(plugin);
    }
  }

  void _unregister(HostedPluginManifest manifest) {
    for (final kind in manifest.kinds) {
      _kinds.unregister(manifest.kindIdFor(kind));
    }
  }

  List<SavedPlugin> get _saved => [for (final manifest in _installed) _savedFrom(manifest)];

  static SavedPlugin _savedFrom(HostedPluginManifest manifest) =>
      SavedPlugin(url: manifest.sourceUrl, manifestJson: manifest.json);
}
