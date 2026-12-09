// Contract: a hosted connection kind connects with the session kept as the
// profile's password, renewing it first when it is about to expire.
//
// - A session that is still good is used as is, and the profile is not
//   rewritten.
// - A session near expiry is refreshed with its refresh token; the new
//   session is returned as the updated profile, so it is saved.
// - With no usable session and no window to ask in (a background open),
//   open throws a plain "sign in again" error instead of connecting
//   without credentials.
// - The kind registers under the manifest's prefixed id, and connects to
//   the query endpoint as a secure WebSocket with the bearer token.

import 'dart:convert';

import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/executor.dart';
import 'package:dbscope/query/cancel_token.dart';
import 'package:dbscope_hosted_plugins/src/hosted_connection_kind.dart';
import 'package:dbscope_hosted_plugins/src/hosted_http.dart';
import 'package:dbscope_hosted_plugins/src/hosted_session.dart';
import 'package:dbscope_hosted_plugins/src/hosted_sign_in.dart';
import 'package:dbscope_hosted_plugins/src/manifest.dart';
import 'package:dbscope_hosted_plugins/src/sign_in_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/manifests.dart';

final _now = DateTime.utc(2026, 12, 9, 10);

class _OpenedExecutor implements DbExecutor {
  @override
  String get kind => 'test';

  @override
  SqlDialect get dialect => SqlDialect.postgres;
  @override
  bool get isOpen => true;
  @override
  DbCapabilities get capabilities => const DbCapabilities();
  @override
  Future<DbResult> execute(
    String sql, {
    List<Object?>? positional,
    Map<String, Object?>? named,
    CancelToken? cancelToken,
    RowCap? rowCap,
  }) => throw UnimplementedError();
  @override
  Future<void> setReadOnly({required bool readOnly}) async {}
  @override
  Future<void> close({bool force = false}) async {}
}

/// Records what the kind connected with.
class _Connections {
  final List<(Uri, String)> made = [];
  Future<DbExecutor> connect(Uri url, String token) async {
    made.add((url, token));
    return _OpenedExecutor();
  }
}

HostedConnectionKind _kind(_Connections connections, {required http.Client client}) {
  final manifest = parseHostedManifest(validManifestJson(), sourceUrl: kManifestUrl);
  final hostedHttp = HostedHttp(client);
  return HostedConnectionKind(
    manifest: manifest,
    spec: manifest.kinds.single,
    http: hostedHttp,
    signIn: HostedSignIn(hostedHttp),
    connect: connections.connect,
    clock: () => _now,
  );
}

ConnectionProfile _profile(HostedSession session) => ConnectionProfile(
  kind: 'hosted:com.example.reports/warehouse',
  name: 'Reports',
  password: session.encode(),
);

final _noNetwork = MockClient((_) async => throw StateError('no request expected'));

void main() {
  test('registers under the prefixed id', () {
    expect(_kind(_Connections(), client: _noNetwork).id, 'hosted:com.example.reports/warehouse');
  });

  test('connects with a good session and leaves the profile alone', () async {
    final connections = _Connections();
    final session = HostedSession(
      accessToken: 'access-1',
      expiresAt: _now.add(const Duration(hours: 1)),
      refreshToken: null,
    );
    final result = await _kind(connections, client: _noNetwork).open(_profile(session));
    expect(connections.made.single, (
      Uri.parse('wss://api.example.com/v1/dbscope/query'),
      'access-1',
    ));
    expect(result.updatedProfile, isNull);
  });

  test('refreshes a session near expiry and saves the new one', () async {
    final connections = _Connections();
    final client = MockClient((request) async {
      expect(request.bodyFields['grant_type'], 'refresh_token');
      expect(request.bodyFields['refresh_token'], 'refresh-1');
      return http.Response(
        jsonEncode({'access_token': 'access-2', 'token_type': 'Bearer', 'expires_in': 3600}),
        200,
      );
    });
    final stale = HostedSession(
      accessToken: 'access-1',
      expiresAt: _now.add(const Duration(seconds: 30)),
      refreshToken: 'refresh-1',
    );
    final result = await _kind(connections, client: client).open(_profile(stale));
    expect(connections.made.single.$2, 'access-2');
    final saved = HostedSession.decode(result.updatedProfile!.password);
    expect(saved.accessToken, 'access-2');
    expect(saved.refreshToken, 'refresh-1');
  });

  test('asks to sign in again when the refresh fails and no window can ask', () async {
    final connections = _Connections();
    final client = MockClient((_) async => http.Response('{"error": "invalid_grant"}', 400));
    final stale = HostedSession(
      accessToken: 'access-1',
      expiresAt: _now,
      refreshToken: 'refresh-1',
    );
    await expectLater(
      _kind(connections, client: client).open(_profile(stale)),
      throwsA(
        isA<SignInException>().having(
          (e) => e.message,
          'message',
          contains('has expired. Connect again'),
        ),
      ),
    );
    expect(connections.made, isEmpty);
  });

  test('refuses to connect a profile that never signed in', () async {
    final connections = _Connections();
    final profile = ConnectionProfile(
      kind: 'hosted:com.example.reports/warehouse',
      name: 'Reports',
    );
    await expectLater(
      _kind(connections, client: _noNetwork).open(profile),
      throwsA(
        isA<SignInException>().having((e) => e.message, 'message', contains('not signed in')),
      ),
    );
    expect(connections.made, isEmpty);
  });
}
