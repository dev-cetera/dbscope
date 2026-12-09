// Contract: HostedSession is what a sign-in leaves behind, read from the
// publisher's OAuth token response and kept as the profile password.
//
// - A token response needs an access token, a Bearer token type (when it
//   names one) and a positive expires_in; anything else is refused with a
//   plain sentence rather than guessed.
// - A refresh that sends no new refresh token keeps the old one.
// - A session needs renewal from one minute before it expires.
// - encode / decode round-trip; a stored value decode can't read throws.

import 'package:dbscope_hosted_plugins/src/hosted_session.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 12, 9, 10);

Map<String, Object?> _response({Object? refreshToken = 'refresh-1'}) => {
  'access_token': 'access-1',
  'token_type': 'Bearer',
  'expires_in': 3600,
  'refresh_token': ?refreshToken,
};

Matcher _refusedWith(String text) =>
    throwsA(isA<TokenResponseException>().having((e) => e.message, 'message', contains(text)));

void main() {
  test('reads a token response', () {
    final session = HostedSession.fromTokenResponse(_response(), now: _now);
    expect(session.accessToken, 'access-1');
    expect(session.expiresAt, _now.add(const Duration(hours: 1)));
    expect(session.refreshToken, 'refresh-1');
  });

  test('keeps the previous refresh token when a refresh sends none', () {
    final session = HostedSession.fromTokenResponse(
      _response(refreshToken: null),
      now: _now,
      previousRefreshToken: 'refresh-0',
    );
    expect(session.refreshToken, 'refresh-0');
  });

  test('refuses a response without an access token', () {
    expect(
      () => HostedSession.fromTokenResponse(_response()..remove('access_token'), now: _now),
      _refusedWith('no access token'),
    );
  });

  test('refuses a token that is not a Bearer token', () {
    expect(
      () => HostedSession.fromTokenResponse(_response()..['token_type'] = 'mac', now: _now),
      _refusedWith('Bearer'),
    );
  });

  test('refuses a response without a positive expires_in', () {
    expect(
      () => HostedSession.fromTokenResponse(_response()..remove('expires_in'), now: _now),
      _refusedWith('expires'),
    );
    expect(
      () => HostedSession.fromTokenResponse(_response()..['expires_in'] = 0, now: _now),
      _refusedWith('expires'),
    );
  });

  test('needs renewal from one minute before expiry', () {
    final session = HostedSession.fromTokenResponse(_response(), now: _now);
    expect(session.needsRenewal(_now.add(const Duration(minutes: 58))), isFalse);
    expect(session.needsRenewal(_now.add(const Duration(minutes: 59))), isTrue);
  });

  test('round-trips through encode and decode', () {
    final session = HostedSession.fromTokenResponse(_response(), now: _now);
    final decoded = HostedSession.decode(session.encode());
    expect(decoded.accessToken, session.accessToken);
    expect(decoded.expiresAt, session.expiresAt);
    expect(decoded.refreshToken, session.refreshToken);
  });

  test('refuses to decode a stored value it did not write', () {
    expect(() => HostedSession.decode('{"accessToken": "x"}'), throwsFormatException);
  });
}
