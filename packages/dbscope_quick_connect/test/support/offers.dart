import 'dart:convert';

/// A valid format-1 offer for a pg-proxy connection signed in with an
/// access token, as a tool would serve it. [change] edits it first.
Map<String, Object?> pgProxyOffer({
  String secret = 'token-1',
  String? expiresAt = '2026-12-09T11:00:00Z',
  void Function(Map<String, Object?> offer, Map<String, Object?> connection)? change,
}) {
  final connection = <String, Object?>{
    'kind': 'pg_proxy',
    'name': 'Example (local)',
    'readOnly': true,
    'extra': {'proxyUrl': 'ws://127.0.0.1:8099/query', 'signIn': 'accessToken'},
  };
  final offer = <String, Object?>{
    'dbscopeQuickConnectFormat': 1,
    'connection': connection,
    'secret': secret,
    'expiresAt': ?expiresAt,
  };
  change?.call(offer, connection);
  return offer;
}

String pgProxyOfferJson({String secret = 'token-1', String? expiresAt = '2026-12-09T11:00:00Z'}) =>
    jsonEncode(pgProxyOffer(secret: secret, expiresAt: expiresAt));
