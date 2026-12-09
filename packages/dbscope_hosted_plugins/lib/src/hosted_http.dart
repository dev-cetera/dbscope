// Every HTTPS call a hosted plugin makes, apart from the query WebSocket:
// fetching the manifest, trading a sign-in code or refresh token for a
// bearer token, and the optional "who am I" and capabilities endpoints.
// Each failure becomes one plain sentence the UI shows as is.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'hosted_session.dart';
import 'manifest.dart';
import 'sign_in_request.dart';

/// How long one call may take before dbscope gives up on it.
const _kRequestTimeout = Duration(seconds: 15);

/// A manifest bigger than this is refused unread: a real one is a few KB.
const int _kMaxManifestBytes = 256 * 1024;

/// The JSON keys of the optional "who am I" and capabilities answers.
abstract final class AccountKeys {
  static const displayName = 'displayName';
  static const readOnly = 'readOnly';
}

/// A call that failed, with a sentence saying why.
class HostedHttpException implements Exception {
  const HostedHttpException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The URL the user typed, checked before anything is fetched.
Uri parsePluginUrl(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    throw const HostedHttpException('Enter the plugin URL.');
  }
  final Uri url;
  try {
    url = Uri.parse(trimmed);
  } on FormatException {
    throw HostedHttpException('"$trimmed" is not a URL.');
  }
  if (url.scheme != 'https' || url.host.isEmpty) {
    throw const HostedHttpException('Plugin URLs must start with https://.');
  }
  return url;
}

class HostedHttp {
  HostedHttp(this._client);
  final http.Client _client;

  /// Fetches and checks the manifest at [url] (which must be https).
  Future<HostedPluginManifest> fetchManifest(Uri url) async {
    if (url.scheme != 'https') {
      throw const HostedHttpException('Plugin URLs must start with https://.');
    }
    final response = await _send(
      http.Request('GET', url)..headers['Accept'] = 'application/json',
      what: 'the plugin manifest',
    );
    if (response.bodyBytes.length > _kMaxManifestBytes) {
      throw const HostedHttpException('The plugin manifest is too large (over 256 KB).');
    }
    return parseHostedManifest(_decodeJson(response, what: 'The plugin manifest'), sourceUrl: url);
  }

  /// Trades the one-time sign-in [code] for a session.
  Future<HostedSession> exchangeCode(
    HostedSignInSpec spec, {
    required String code,
    required Uri redirectUri,
    required String codeVerifier,
    required DateTime now,
  }) async {
    final response = await _postForm(spec.tokenUrl, {
      TokenRequestKeys.grantType: 'authorization_code',
      TokenRequestKeys.code: code,
      TokenRequestKeys.redirectUri: redirectUri.toString(),
      TokenRequestKeys.clientId: spec.clientId,
      TokenRequestKeys.codeVerifier: codeVerifier,
    });
    return HostedSession.fromTokenResponse(
      _decodeJson(response, what: 'The sign-in server'),
      now: now,
    );
  }

  /// Trades [session]'s refresh token for a new session.
  Future<HostedSession> refresh(
    HostedSignInSpec spec,
    HostedSession session, {
    required DateTime now,
  }) async {
    final refreshToken = session.refreshToken;
    if (refreshToken == null) {
      throw StateError('refresh() needs a session with a refresh token.');
    }
    final response = await _postForm(spec.tokenUrl, {
      TokenRequestKeys.grantType: 'refresh_token',
      TokenRequestKeys.refreshToken: refreshToken,
      TokenRequestKeys.clientId: spec.clientId,
    });
    return HostedSession.fromTokenResponse(
      _decodeJson(response, what: 'The sign-in server'),
      now: now,
      previousRefreshToken: refreshToken,
    );
  }

  /// The signed-in user's name from the "who am I" endpoint.
  Future<String> whoAmI(Uri url, HostedSession session) async {
    final json = await _getWithToken(url, session, what: 'the "who am I" endpoint');
    final displayName = json[AccountKeys.displayName];
    if (displayName is! String || displayName.trim().isEmpty) {
      throw const HostedHttpException(
        'The "who am I" endpoint sent no "${AccountKeys.displayName}".',
      );
    }
    return displayName.trim();
  }

  /// Whether the capabilities endpoint says this login is read-only.
  Future<bool> readOnly(Uri url, HostedSession session) async {
    final json = await _getWithToken(url, session, what: 'the capabilities endpoint');
    final readOnly = json[AccountKeys.readOnly];
    if (readOnly is! bool) {
      throw const HostedHttpException(
        'The capabilities endpoint must send "${AccountKeys.readOnly}": true or false.',
      );
    }
    return readOnly;
  }

  Future<Map<String, Object?>> _getWithToken(
    Uri url,
    HostedSession session, {
    required String what,
  }) async {
    final response = await _send(
      http.Request('GET', url)
        ..headers['Accept'] = 'application/json'
        ..headers['Authorization'] = 'Bearer ${session.accessToken}',
      what: what,
    );
    final json = _decodeJson(response, what: 'The answer from $what');
    if (json is! Map<String, Object?>) {
      throw HostedHttpException('The answer from $what is not a JSON object.');
    }
    return json;
  }

  Future<http.Response> _postForm(Uri url, Map<String, String> fields) => _send(
    http.Request('POST', url)
      ..headers['Accept'] = 'application/json'
      ..bodyFields = fields,
    what: 'the sign-in server',
  );

  Future<http.Response> _send(http.Request request, {required String what}) async {
    // A redirect would serve content from a URL the user never saw, so it
    // is refused rather than followed (browsers follow it themselves).
    request.followRedirects = false;
    final http.Response response;
    try {
      Future<http.Response> sendAndRead() async =>
          http.Response.fromStream(await _client.send(request));
      response = await sendAndRead().timeout(_kRequestTimeout);
    } on TimeoutException {
      throw HostedHttpException(
        '${request.url.host} did not answer within ${_kRequestTimeout.inSeconds} seconds.',
      );
    } on http.ClientException catch (e) {
      throw HostedHttpException('Could not reach ${request.url.host}: ${e.message}');
    }
    if (response.isRedirect || (response.statusCode >= 300 && response.statusCode < 400)) {
      throw HostedHttpException(
        '${request.url} redirects elsewhere (HTTP ${response.statusCode}). Use the final URL.',
      );
    }
    if (response.statusCode != 200) {
      throw HostedHttpException(
        '${request.url.host} answered HTTP ${response.statusCode} for $what.',
      );
    }
    return response;
  }

  Object? _decodeJson(http.Response response, {required String what}) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw HostedHttpException('$what is not valid JSON.');
    }
  }
}
