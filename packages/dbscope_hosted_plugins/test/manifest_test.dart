// Contract: parseHostedManifest accepts only a manifest dbscope can use,
// and names the first problem in a plain sentence otherwise.
//
// - Format: "dbscopePluginFormat" must be present and equal 1; a newer
//   number asks the user to update dbscope.
// - Fields: id, name, iconUrl, publisher and a non-empty connectionKinds
//   list; each kind has id, label, signIn {authorizeUrl, tokenUrl,
//   clientId} and queryUrl; whoAmIUrl and capabilitiesUrl are optional.
//   Unknown fields are refused, so a typo is never silently ignored.
// - URLs resolve against the manifest's own URL and must be https.
// - "publisher" must equal the host that served the manifest: it is the
//   name the user is shown before adding.
// - Ids are short lowercase tokens, and kind ids are unique in a manifest.

import 'package:dbscope_hosted_plugins/src/manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/manifests.dart';

HostedPluginManifest _parse(Map<String, Object?> json) =>
    parseHostedManifest(json, sourceUrl: kManifestUrl);

Matcher _refusedWith(String text) =>
    throwsA(isA<ManifestException>().having((e) => e.message, 'message', contains(text)));

Map<String, Object?> _kind(Map<String, Object?> manifest) =>
    (manifest['connectionKinds']! as List<Object?>).first! as Map<String, Object?>;

void main() {
  group('a valid manifest', () {
    test('reads every field', () {
      final manifest = _parse(validManifestJson());
      expect(manifest.id, 'com.example.reports');
      expect(manifest.name, 'Example Reports');
      expect(manifest.publisher, 'api.example.com');
      final kind = manifest.kinds.single;
      expect(kind.id, 'warehouse');
      expect(kind.label, 'Example warehouse');
      expect(kind.signIn.clientId, 'dbscope');
    });

    test('resolves relative URLs against the manifest URL', () {
      final manifest = _parse(validManifestJson());
      final kind = manifest.kinds.single;
      expect(manifest.iconUrl.toString(), 'https://api.example.com/v1/icon.png');
      expect(kind.signIn.tokenUrl.toString(), 'https://api.example.com/v1/oauth/token');
      expect(kind.queryUrl.toString(), 'https://api.example.com/v1/dbscope/query');
      expect(kind.whoAmIUrl.toString(), 'https://api.example.com/v1/dbscope/me');
    });

    test('connects to the query endpoint as a secure WebSocket', () {
      final kind = _parse(validManifestJson()).kinds.single;
      expect(kind.queryWebSocketUrl.toString(), 'wss://api.example.com/v1/dbscope/query');
    });

    test('lists the hosts it talks to besides the publisher', () {
      expect(_parse(validManifestJson()).otherHosts, ['auth.example.net']);
    });

    test('treats the account endpoints as optional', () {
      final json = validManifestJson();
      _kind(json)
        ..remove('whoAmIUrl')
        ..remove('capabilitiesUrl');
      final kind = _parse(json).kinds.single;
      expect(kind.whoAmIUrl, isNull);
      expect(kind.capabilitiesUrl, isNull);
    });

    test('registers its kinds under a prefixed id', () {
      final manifest = _parse(validManifestJson());
      expect(manifest.kindIdFor(manifest.kinds.single), 'hosted:com.example.reports/warehouse');
    });
  });

  group('a bad manifest', () {
    test('is refused when it is not a JSON object', () {
      expect(
        () => parseHostedManifest(['x'], sourceUrl: kManifestUrl),
        _refusedWith('expected a JSON object'),
      );
    });

    test('is refused without a format number', () {
      expect(
        () => _parse(validManifestJson()..remove('dbscopePluginFormat')),
        _refusedWith('not a dbscope plugin manifest'),
      );
    });

    test('is refused with a newer format, asking for an update', () {
      expect(
        () => _parse(validManifestJson()..['dbscopePluginFormat'] = 2),
        _refusedWith('Update dbscope'),
      );
    });

    test('is refused with an unknown field', () {
      expect(
        () => _parse(validManifestJson()..['homepage'] = 'x'),
        _refusedWith('Unknown field "homepage"'),
      );
    });

    test('is refused with an unknown field in a kind', () {
      final json = validManifestJson();
      _kind(json)['whoamiUrl'] = '/me';
      expect(() => _parse(json), _refusedWith('Unknown field "whoamiUrl" in connection kind 1'));
    });

    test('is refused when the publisher is not the serving host', () {
      expect(
        () => _parse(validManifestJson()..['publisher'] = 'example.com'),
        _refusedWith('but the manifest was served from "api.example.com"'),
      );
    });

    test('is refused with a plain http URL', () {
      final json = validManifestJson();
      _kind(json)['queryUrl'] = 'http://api.example.com/query';
      expect(
        () => _parse(json),
        _refusedWith('"queryUrl" in connection kind 1 must be an https:// URL'),
      );
    });

    test('is refused with a missing name', () {
      expect(
        () => _parse(validManifestJson()..remove('name')),
        _refusedWith('"name" in the manifest must be a non-empty string'),
      );
    });

    test('is refused without connection kinds', () {
      expect(
        () => _parse(validManifestJson()..['connectionKinds'] = <Object?>[]),
        _refusedWith('at least one connection kind'),
      );
    });

    test('is refused with two kinds sharing an id', () {
      final json = validManifestJson();
      final kinds = json['connectionKinds']! as List<Object?>;
      json['connectionKinds'] = [kinds.first, kinds.first];
      expect(() => _parse(json), _refusedWith('Two connection kinds share the id "warehouse"'));
    });

    test('is refused with an id that is not a short lowercase token', () {
      expect(
        () => _parse(validManifestJson(id: 'Example Reports')),
        _refusedWith('lowercase letters'),
      );
    });

    test('is refused when a kind has no sign-in', () {
      final json = validManifestJson();
      _kind(json).remove('signIn');
      expect(
        () => _parse(json),
        _refusedWith('"signIn" in connection kind 1 must be a JSON object'),
      );
    });

    test('is refused when sign-in has no client id', () {
      final json = validManifestJson();
      (_kind(json)['signIn']! as Map<String, Object?>).remove('clientId');
      expect(() => _parse(json), _refusedWith('"clientId" in "signIn" of connection kind 1'));
    });
  });
}
