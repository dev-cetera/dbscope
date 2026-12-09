// Contract: HostedPluginLoader turns installed manifests into connection
// kinds on the normal ConnectionKindRegistry.
//
// - start() registers every saved manifest before any network answer,
//   then re-fetches each one: a fresh copy replaces the saved one (and is
//   saved); a failed fetch or a changed id keeps the saved copy
//   registered and is listed in `problems`, never silently dropped.
// - A saved copy that no longer parses is a problem, and registers nothing.
// - preview() refuses a URL or plugin id that is already installed.
// - add() saves the manifest and registers its kinds; remove() unsaves
//   it, unregisters its kinds and clears its problems.

import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/plugin.dart';
import 'package:dbscope_hosted_plugins/src/hosted_plugin_loader.dart';
import 'package:dbscope_hosted_plugins/src/manifest.dart';
import 'package:dbscope_hosted_plugins/src/plugin_store.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/manifests.dart';

const _kKindId = 'hosted:com.example.reports/warehouse';

class _MemoryStore implements PluginStore {
  _MemoryStore([List<SavedPlugin> saved = const []]) : saved = List.of(saved);
  List<SavedPlugin> saved;

  @override
  Future<List<SavedPlugin>> read() async => saved;

  @override
  Future<void> write(List<SavedPlugin> plugins) async => saved = List.of(plugins);
}

/// Stands in for a hosted connection kind; only its id and label matter
/// to the loader.
class _FakeKind implements ConnectionKindPlugin {
  _FakeKind(this.id, this.label);
  @override
  final String id;
  @override
  final String label;

  @override
  Future<OpenResult> open(ConnectionProfile profile, {BuildContext? context}) =>
      throw UnimplementedError();

  @override
  Future<ConnectionProfile?> showProfileDialog(
    BuildContext context, {
    ConnectionProfile? initial,
  }) => throw UnimplementedError();
}

HostedPluginManifest _manifest(Map<String, Object?> json, {Uri? url}) =>
    parseHostedManifest(json, sourceUrl: url ?? kManifestUrl);

SavedPlugin _saved(Map<String, Object?> json) => SavedPlugin(url: kManifestUrl, manifestJson: json);

HostedPluginLoader _loader(_MemoryStore store, ManifestFetcher fetch) => HostedPluginLoader(
  store: store,
  fetch: fetch,
  kinds: ConnectionKindRegistry.instance,
  kindFor: (manifest, kind) =>
      _FakeKind(manifest.kindIdFor(kind), '${kind.label} from ${manifest.name}'),
);

String? _registeredLabel() => ConnectionKindRegistry.instance.lookup(_kKindId)?.label;

void main() {
  tearDown(() {
    if (ConnectionKindRegistry.instance.lookup(_kKindId) != null) {
      ConnectionKindRegistry.instance.unregister(_kKindId);
    }
  });

  group('start', () {
    test('registers a saved manifest before the re-fetch answers', () async {
      final store = _MemoryStore([_saved(validManifestJson())]);
      final loader = _loader(
        store,
        (_) => Future.delayed(const Duration(hours: 1), () => throw StateError('never')),
      );
      final started = loader.start();
      await Future<void>.delayed(Duration.zero);
      expect(_registeredLabel(), 'Example warehouse from Example Reports');
      expect(loader.installed.single.id, 'com.example.reports');
      started.ignore();
    });

    test('replaces the saved copy with the re-fetched one, and saves it', () async {
      final store = _MemoryStore([_saved(validManifestJson())]);
      final loader = _loader(
        store,
        (url) async => _manifest(validManifestJson(name: 'Reports v2'), url: url),
      );
      await loader.start();
      expect(_registeredLabel(), 'Example warehouse from Reports v2');
      expect(store.saved.single.manifestJson['name'], 'Reports v2');
      expect(loader.problems, isEmpty);
    });

    test('keeps the saved copy and reports a problem when the re-fetch fails', () async {
      final store = _MemoryStore([_saved(validManifestJson())]);
      final loader = _loader(
        store,
        (_) async => throw const FormatException('The server answered 500.'),
      );
      await loader.start();
      expect(_registeredLabel(), 'Example warehouse from Example Reports');
      final problem = loader.problems.single;
      expect(problem.pluginName, 'Example Reports');
      expect(problem.message, contains('could not be refreshed'));
      expect(problem.message, contains('The server answered 500.'));
    });

    test('keeps the saved copy and reports a problem when the id changed', () async {
      final store = _MemoryStore([_saved(validManifestJson())]);
      final loader = _loader(
        store,
        (url) async => _manifest(validManifestJson(id: 'com.example.other'), url: url),
      );
      await loader.start();
      expect(_registeredLabel(), 'Example warehouse from Example Reports');
      expect(loader.problems.single.message, contains('now has the id "com.example.other"'));
      expect(store.saved.single.manifestJson['id'], 'com.example.reports');
    });

    test('reports a saved copy that no longer parses, and registers nothing', () async {
      final store = _MemoryStore([_saved(validManifestJson()..['dbscopePluginFormat'] = 99)]);
      final loader = _loader(store, (_) async => throw StateError('not fetched'));
      await loader.start();
      expect(_registeredLabel(), isNull);
      expect(loader.installed, isEmpty);
      expect(loader.problems.single.message, contains('The saved copy could not be read'));
    });
  });

  group('add, preview and remove', () {
    test('add saves the manifest and registers its kinds', () async {
      final store = _MemoryStore();
      final loader = _loader(store, (url) async => _manifest(validManifestJson(), url: url));
      await loader.add(await loader.preview(kManifestUrl));
      expect(_registeredLabel(), 'Example warehouse from Example Reports');
      expect(store.saved.single.url, kManifestUrl);
    });

    test('preview refuses a URL that is already installed', () async {
      final loader = _loader(
        _MemoryStore(),
        (url) async => _manifest(validManifestJson(), url: url),
      );
      await loader.add(await loader.preview(kManifestUrl));
      expect(
        () => loader.preview(kManifestUrl),
        throwsA(
          isA<AddPluginException>().having(
            (e) => e.message,
            'message',
            contains('already installed from this URL'),
          ),
        ),
      );
    });

    test('preview refuses a second URL serving an installed plugin id', () async {
      final otherUrl = Uri.parse('https://api.example.com/v2/dbscope-plugin');
      final loader = _loader(
        _MemoryStore(),
        (url) async => _manifest(validManifestJson(), url: url),
      );
      await loader.add(await loader.preview(kManifestUrl));
      expect(
        () => loader.preview(otherUrl),
        throwsA(
          isA<AddPluginException>().having(
            (e) => e.message,
            'message',
            contains('is already installed from'),
          ),
        ),
      );
    });

    test('remove unsaves the plugin, unregisters its kinds and clears its problems', () async {
      final store = _MemoryStore([_saved(validManifestJson())]);
      final loader = _loader(store, (_) async => throw const FormatException('offline'));
      await loader.start();
      expect(loader.problems, hasLength(1));
      await loader.remove(kManifestUrl);
      expect(_registeredLabel(), isNull);
      expect(store.saved, isEmpty);
      expect(loader.installed, isEmpty);
      expect(loader.problems, isEmpty);
    });
  });
}
