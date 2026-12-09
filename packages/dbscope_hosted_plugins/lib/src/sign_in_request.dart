// One browser sign-in attempt: the one-time state value and PKCE verifier
// it was started with, the authorize URL built from them, and the check of
// what the browser brought back. Pure code, so the security-relevant part
// (a callback is only accepted with the exact state this attempt sent) is
// tested without a browser.
//
// The flow is OAuth 2.0 authorization code with PKCE for native and
// browser apps (RFC 6749, RFC 7636, RFC 8252).

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'manifest.dart';

/// The query parameter names of the authorize request and its callback.
abstract final class AuthorizeKeys {
  static const responseType = 'response_type';
  static const clientId = 'client_id';
  static const redirectUri = 'redirect_uri';
  static const state = 'state';
  static const codeChallenge = 'code_challenge';
  static const codeChallengeMethod = 'code_challenge_method';
  static const code = 'code';
  static const error = 'error';
  static const errorDescription = 'error_description';
}

/// The form fields of a token request (RFC 6749 §4.1.3 and §6).
abstract final class TokenRequestKeys {
  static const grantType = 'grant_type';
  static const code = 'code';
  static const redirectUri = 'redirect_uri';
  static const clientId = 'client_id';
  static const codeVerifier = 'code_verifier';
  static const refreshToken = 'refresh_token';
}

/// A sign-in that did not finish, with a sentence saying why.
class SignInException implements Exception {
  const SignInException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 32 random bytes: the size RFC 7636 recommends for the verifier, and
/// plenty for an unguessable state.
const _kRandomBytes = 32;

class SignInRequest {
  SignInRequest({required this.state, required this.codeVerifier});

  /// A fresh attempt with random [state] and [codeVerifier].
  factory SignInRequest.random([Random? random]) {
    final source = random ?? Random.secure();
    String token() => base64UrlEncode([
      for (var i = 0; i < _kRandomBytes; i++) source.nextInt(256),
    ]).replaceAll('=', '');
    return SignInRequest(state: token(), codeVerifier: token());
  }

  /// Sent with the authorize URL and required back unchanged, so a
  /// callback this attempt didn't start (a forged or stale link) is
  /// refused.
  final String state;

  /// Kept on this machine; only its hash goes to the browser, and the
  /// token endpoint checks the two match.
  final String codeVerifier;

  String get codeChallenge =>
      base64UrlEncode(sha256.convert(ascii.encode(codeVerifier)).bytes).replaceAll('=', '');

  /// The URL the browser opens: [spec]'s authorize URL with the request's
  /// parameters added to any it already has.
  Uri authorizeUrl(HostedSignInSpec spec, {required Uri redirectUri}) {
    final base = spec.authorizeUrl;
    return base.replace(
      queryParameters: {
        ...base.queryParameters,
        AuthorizeKeys.responseType: AuthorizeKeys.code,
        AuthorizeKeys.clientId: spec.clientId,
        AuthorizeKeys.redirectUri: redirectUri.toString(),
        AuthorizeKeys.state: state,
        AuthorizeKeys.codeChallenge: codeChallenge,
        AuthorizeKeys.codeChallengeMethod: 'S256',
      },
    );
  }

  /// The one-time code in [callback], the URL the browser was sent back
  /// to. Throws [SignInException] when the sign-in failed or the callback
  /// does not belong to this attempt.
  String codeFrom(Uri callback) {
    final parameters = callback.queryParameters;
    final returnedState = parameters[AuthorizeKeys.state];
    if (returnedState == null) {
      throw const SignInException(
        'The sign-in page sent dbscope back without the sign-in check value. Try again.',
      );
    }
    if (returnedState != state) {
      throw const SignInException(
        'The sign-in reply did not match the sign-in dbscope started, so it was ignored. Try again.',
      );
    }
    final error = parameters[AuthorizeKeys.error];
    if (error != null) {
      if (error == 'access_denied') {
        throw const SignInException('Sign-in was cancelled.');
      }
      final description = parameters[AuthorizeKeys.errorDescription];
      throw SignInException('Sign-in failed: ${description ?? error}.');
    }
    final code = parameters[AuthorizeKeys.code];
    if (code == null || code.isEmpty) {
      throw const SignInException(
        'The sign-in page sent dbscope back without a sign-in code. Try again.',
      );
    }
    return code;
  }
}
