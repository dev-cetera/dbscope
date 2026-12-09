// Contract: HostedHttp is every request dbscope makes to a plugin's
// publisher, and each failure reads as a plain sentence naming the host.
//
// - Manifests come only from https URLs; a redirect is refused, not
//   followed, so the content always comes from the URL the user saw.
// - A non-200 answer, a body that isn't JSON and an oversized manifest
//   are refused.
// - Code exchange and refresh POST the OAuth form fields to the token URL;
//   account endpoints are sent the bearer token.

import 'dart:convert';

import 'package:dbscope_hosted_plugins/src/hosted_http.dart';
import 'package:dbscope_hosted_plugins/src/hosted_session.dart';
import 'package:dbscope_hosted_plugins/src/manifest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/manifests.dart';

final _now = DateTime.utc(2026, 12, 9, 10);

HostedHttp _answering(int status, String body, {Map<String, String> headers = const {}}) =>
    HostedHttp(MockClient((_) async => http.Response(body, status, headers: headers)));

Matcher _refusedWith(String text) =>
    throwsA(isA<HostedHttpException>().having((e) => e.message, 'message', contains(text)));

final _session = HostedSession(accessToken: 'access-1', expiresAt: _now, refreshToken: 'refresh-1');

void main() {
  group('parsePluginUrl', () {
    test('accepts an https URL', () {
      expect(
        parsePluginUrl('  https://api.example.com/v1/dbscope-plugin ').host,
        'api.example.com',
      );
    });

    test('refuses a plain http URL', () {
      expect(() => parsePluginUrl('http://api.example.com/plugin'), _refusedWith('https://'));
    });

    test('asks for a URL when the field is empty', () {
      expect(() => parsePluginUrl('   '), _refusedWith('Enter the plugin URL.'));
    });
  });

  group('fetchManifest', () {
    test('parses the manifest served at the URL', () async {
      final manifest = await _answering(
        200,
        jsonEncode(validManifestJson()),
      ).fetchManifest(kManifestUrl);
      expect(manifest.sourceUrl, kManifestUrl);
    });

    test('refuses a redirect instead of following it', () {
      expect(
        _answering(
          302,
          '',
          headers: {'location': 'https://elsewhere.example.org/'},
        ).fetchManifest(kManifestUrl),
        _refusedWith('redirects elsewhere'),
      );
    });

    test('refuses an error status, naming the host', () {
      expect(
        _answering(404, 'nope').fetchManifest(kManifestUrl),
        _refusedWith('api.example.com answered HTTP 404'),
      );
    });

    test('refuses a body that is not JSON', () {
      expect(
        _answering(200, '<html>').fetchManifest(kManifestUrl),
        _refusedWith('is not valid JSON'),
      );
    });

    test('refuses an oversized manifest', () {
      expect(
        _answering(200, ' ' * (300 * 1024)).fetchManifest(kManifestUrl),
        _refusedWith('too large'),
      );
    });

    test('refuses a URL that cannot reach the server', () {
      final client = HostedHttp(
        MockClient((_) async => throw http.ClientException('connection refused')),
      );
      expect(client.fetchManifest(kManifestUrl), _refusedWith('Could not reach api.example.com'));
    });
  });

  group('sign-in endpoints', () {
    final spec = parseHostedManifest(validManifestJson(), sourceUrl: kManifestUrl).kinds.single;

    test('exchanges the code with the verifier', () async {
      http.Request? sent;
      final client = HostedHttp(
        MockClient((request) async {
          sent = request;
          return http.Response(
            jsonEncode({'access_token': 'a', 'token_type': 'Bearer', 'expires_in': 60}),
            200,
          );
        }),
      );
      final session = await client.exchangeCode(
        spec.signIn,
        code: 'one-time',
        redirectUri: Uri.parse('http://127.0.0.1:5000/callback'),
        codeVerifier: 'verifier-abc',
        now: _now,
      );
      expect(sent!.url, spec.signIn.tokenUrl);
      expect(sent!.bodyFields, {
        'grant_type': 'authorization_code',
        'code': 'one-time',
        'redirect_uri': 'http://127.0.0.1:5000/callback',
        'client_id': 'dbscope',
        'code_verifier': 'verifier-abc',
      });
      expect(session.accessToken, 'a');
    });

    test('sends the bearer token to "who am I"', () async {
      final client = HostedHttp(
        MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer access-1');
          return http.Response(jsonEncode({'displayName': ' Sam '}), 200);
        }),
      );
      expect(await client.whoAmI(spec.whoAmIUrl!, _session), 'Sam');
    });

    test('refuses a capabilities answer without a readOnly flag', () {
      expect(
        _answering(200, '{}').readOnly(spec.capabilitiesUrl!, _session),
        _refusedWith('"readOnly": true or false'),
      );
    });
  });
}
