// A signed-in session with one hosted connection kind: the bearer token,
// when it expires, and the refresh token if the publisher gave one. It is
// stored as the profile's password (so it lives in the keychain, like every
// other secret) as the JSON below.

import 'dart:convert';

/// A token this close to expiry is refreshed before connecting, so it can't
/// run out between the check and the proxy's `open`.
const kSessionExpiryMargin = Duration(minutes: 1);

abstract final class _SessionKeys {
  static const accessToken = 'accessToken';
  static const expiresAt = 'expiresAt';
  static const refreshToken = 'refreshToken';
}

/// The JSON keys of an OAuth 2.0 token response (RFC 6749 §5.1).
abstract final class TokenResponseKeys {
  static const accessToken = 'access_token';
  static const tokenType = 'token_type';
  static const expiresIn = 'expires_in';
  static const refreshToken = 'refresh_token';
}

/// A token endpoint answer dbscope can't use, with a sentence saying why.
class TokenResponseException implements Exception {
  const TokenResponseException(this.message);
  final String message;
  @override
  String toString() => message;
}

class HostedSession {
  const HostedSession({
    required this.accessToken,
    required this.expiresAt,
    required this.refreshToken,
  });

  /// Reads a token endpoint's JSON answer received at [now]. A refresh
  /// that returns no new refresh token keeps [previousRefreshToken], as
  /// RFC 6749 §6 allows.
  factory HostedSession.fromTokenResponse(
    Object? json, {
    required DateTime now,
    String? previousRefreshToken,
  }) {
    if (json is! Map<String, Object?>) {
      throw const TokenResponseException('The sign-in server did not answer with a JSON object.');
    }
    final accessToken = json[TokenResponseKeys.accessToken];
    if (accessToken is! String || accessToken.isEmpty) {
      throw const TokenResponseException('The sign-in server sent no access token.');
    }
    final tokenType = json[TokenResponseKeys.tokenType];
    if (tokenType != null && (tokenType is! String || tokenType.toLowerCase() != 'bearer')) {
      throw TokenResponseException(
        'The sign-in server sent a "$tokenType" token; dbscope needs a Bearer token.',
      );
    }
    final expiresIn = json[TokenResponseKeys.expiresIn];
    if (expiresIn is! num || expiresIn <= 0) {
      throw const TokenResponseException(
        'The sign-in server did not say when the token expires ("expires_in" must be a positive number of seconds).',
      );
    }
    final refreshToken = json[TokenResponseKeys.refreshToken];
    if (refreshToken != null && refreshToken is! String) {
      throw const TokenResponseException(
        'The sign-in server sent a refresh token that is not a string.',
      );
    }
    return HostedSession(
      accessToken: accessToken,
      expiresAt: now.toUtc().add(Duration(seconds: expiresIn.toInt())),
      refreshToken: (refreshToken as String?) ?? previousRefreshToken,
    );
  }

  /// Reads a session saved by [encode]. Throws [FormatException] for
  /// anything else: a stored session is written only by this class.
  factory HostedSession.decode(String stored) {
    final json = jsonDecode(stored);
    if (json is! Map<String, Object?>) {
      throw const FormatException('A stored hosted-plugin session is not a JSON object.');
    }
    final accessToken = json[_SessionKeys.accessToken];
    final expiresAt = json[_SessionKeys.expiresAt];
    final refreshToken = json[_SessionKeys.refreshToken];
    if (accessToken is! String ||
        expiresAt is! String ||
        (refreshToken != null && refreshToken is! String)) {
      throw const FormatException('A stored hosted-plugin session is missing a field.');
    }
    return HostedSession(
      accessToken: accessToken,
      expiresAt: DateTime.parse(expiresAt),
      refreshToken: refreshToken as String?,
    );
  }

  final String accessToken;
  final DateTime expiresAt;

  /// Null when the publisher gives no refresh token: the user signs in
  /// again when [accessToken] expires.
  final String? refreshToken;

  /// Whether the token must be refreshed (or the user sign in again)
  /// before it is used at [now].
  bool needsRenewal(DateTime now) => !now.add(kSessionExpiryMargin).isBefore(expiresAt);

  String encode() => jsonEncode({
    _SessionKeys.accessToken: accessToken,
    _SessionKeys.expiresAt: expiresAt.toUtc().toIso8601String(),
    _SessionKeys.refreshToken: ?refreshToken,
  });
}
