// Contract: SignInRequest is one browser sign-in attempt (OAuth 2.0
// authorization code with PKCE).
//
// - The authorize URL carries the client id, the redirect URL, a one-time
//   `state` and the S256 hash of a secret verifier that never leaves the
//   machine; parameters already on the manifest's authorize URL are kept.
// - codeFrom accepts a callback only when its `state` equals this
//   attempt's: a missing or different state is refused before anything
//   else in the URL is trusted, so a forged or stale link can't sign in.
// - A provider error comes back as a plain sentence; "access_denied"
//   reads as a cancelled sign-in. A callback without a code is refused.
// - Every attempt gets a fresh state and verifier.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dbscope_hosted_plugins/src/manifest.dart';
import 'package:dbscope_hosted_plugins/src/sign_in_request.dart';
import 'package:flutter_test/flutter_test.dart';

final _spec = HostedSignInSpec(
  authorizeUrl: Uri.parse('https://auth.example.net/authorize?prompt=login'),
  tokenUrl: Uri.parse('https://api.example.com/v1/oauth/token'),
  clientId: 'dbscope',
);
final Uri _redirect = Uri.parse('http://127.0.0.1:53111/callback');

SignInRequest _request() => SignInRequest(state: 'state-123', codeVerifier: 'verifier-abc');

Uri _callback(Map<String, String> query) => _redirect.replace(queryParameters: query);

Matcher _refusedWith(String text) =>
    throwsA(isA<SignInException>().having((e) => e.message, 'message', contains(text)));

void main() {
  group('authorizeUrl', () {
    test("asks for a code with PKCE and the attempt's state", () {
      final query = _request().authorizeUrl(_spec, redirectUri: _redirect).queryParameters;
      expect(query['response_type'], 'code');
      expect(query['client_id'], 'dbscope');
      expect(query['redirect_uri'], _redirect.toString());
      expect(query['state'], 'state-123');
      expect(query['code_challenge_method'], 'S256');
    });

    test('sends the hash of the verifier, never the verifier', () {
      final query = _request().authorizeUrl(_spec, redirectUri: _redirect).queryParameters;
      final expected = base64UrlEncode(sha256.convert(ascii.encode('verifier-abc')).bytes)
          .replaceAll('=', '');
      expect(query['code_challenge'], expected);
      expect(query.values, isNot(contains('verifier-abc')));
    });

    test('keeps parameters already on the authorize URL', () {
      final url = _request().authorizeUrl(_spec, redirectUri: _redirect);
      expect(url.host, 'auth.example.net');
      expect(url.queryParameters['prompt'], 'login');
    });
  });

  group('codeFrom', () {
    test('returns the code when the state matches', () {
      expect(
        _request().codeFrom(_callback({'state': 'state-123', 'code': 'one-time'})),
        'one-time',
      );
    });

    test('refuses a callback with a different state', () {
      expect(
        () => _request().codeFrom(_callback({'state': 'someone-else', 'code': 'one-time'})),
        _refusedWith('did not match'),
      );
    });

    test('refuses a callback without a state', () {
      expect(
        () => _request().codeFrom(_callback({'code': 'one-time'})),
        _refusedWith('without the sign-in check value'),
      );
    });

    test('checks the state before reading an error', () {
      expect(
        () => _request().codeFrom(_callback({'state': 'someone-else', 'error': 'access_denied'})),
        _refusedWith('did not match'),
      );
    });

    test('reads access_denied as a cancelled sign-in', () {
      expect(
        () => _request().codeFrom(_callback({'state': 'state-123', 'error': 'access_denied'})),
        _refusedWith('Sign-in was cancelled.'),
      );
    });

    test("passes on the provider's description of other errors", () {
      expect(
        () => _request().codeFrom(
          _callback({
            'state': 'state-123',
            'error': 'server_error',
            'error_description': 'Try later',
          }),
        ),
        _refusedWith('Sign-in failed: Try later.'),
      );
    });

    test('refuses a matching callback without a code', () {
      expect(
        () => _request().codeFrom(_callback({'state': 'state-123'})),
        _refusedWith('without a sign-in code'),
      );
    });
  });

  test('every attempt gets a fresh state and verifier', () {
    final first = SignInRequest.random();
    final second = SignInRequest.random();
    expect(first.state, isNot(second.state));
    expect(first.codeVerifier, isNot(second.codeVerifier));
    expect(first.state.length, greaterThanOrEqualTo(43));
  });
}
