// One connection kind from a hosted plugin manifest. Its profiles keep the
// signed-in session as their password (so it lives in the keychain) and
// connect to the kind's query endpoint over the dbscope_pg_proxy protocol,
// sending the bearer token instead of database credentials.

import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/executor.dart';
import 'package:dbscope/db/plugin.dart';
import 'package:dbscope_pg_proxy_plugin/dbscope_pg_proxy_plugin.dart';
import 'package:flutter/material.dart';

import 'hosted_http.dart';
import 'hosted_session.dart';
import 'hosted_sign_in.dart';
import 'manifest.dart';
import 'sign_in_request.dart';
import 'ui/hosted_profile_dialog.dart';
import 'ui/sign_in_again_dialog.dart';

/// Opens the query endpoint at [url] with [token]. Swapped out in tests.
typedef HostedConnector = Future<DbExecutor> Function(Uri url, String token);

Future<DbExecutor> _connectWithPgProxy(Uri url, String token) =>
    PgProxyExecutor.connect(url, {'token': token});

class HostedConnectionKind implements ConnectionKindPlugin {
  HostedConnectionKind({
    required this.manifest,
    required this.spec,
    required this.http,
    required this.signIn,
    HostedConnector connect = _connectWithPgProxy,
    DateTime Function() clock = DateTime.now,
  }) : _connect = connect,
       _clock = clock;

  final HostedPluginManifest manifest;
  final HostedKindSpec spec;
  final HostedHttp http;
  final HostedSignIn signIn;
  final HostedConnector _connect;
  final DateTime Function() _clock;

  @override
  String get id => manifest.kindIdFor(spec);

  @override
  String get label => '${spec.label} (${manifest.publisher})';

  @override
  Future<OpenResult> open(ConnectionProfile profile, {BuildContext? context}) async {
    final stored = profile.password.isEmpty ? null : HostedSession.decode(profile.password);
    final session = await _usableSession(stored, context: context);
    final executor = await _connect(spec.queryWebSocketUrl, session.accessToken);
    return OpenResult(
      executor: executor,
      updatedProfile: identical(session, stored)
          ? null
          : profile.copyWith(password: session.encode()),
    );
  }

  /// [stored] if it is still good; else a refreshed one; else, when the
  /// user is there to do it, a new sign-in.
  Future<HostedSession> _usableSession(
    HostedSession? stored, {
    required BuildContext? context,
  }) async {
    if (stored != null && !stored.needsRenewal(_clock())) return stored;
    if (stored != null && stored.refreshToken != null) {
      try {
        return await http.refresh(spec.signIn, stored, now: _clock());
      } on Exception catch (e) {
        // A revoked or expired refresh token is normal; signing in again
        // is the way on.
        debugPrint('Hosted plugin ${manifest.id}: refresh failed, signing in again: $e');
      }
    }
    if (context == null || !context.mounted) {
      throw SignInException(
        stored == null
            ? 'You are not signed in to ${spec.label}. Edit the connection and sign in.'
            : 'Your sign-in to ${spec.label} has expired. Connect again to sign in.',
      );
    }
    final renewed = await showSignInAgainDialog(context, kind: this, expired: stored != null);
    if (renewed == null) throw const SignInException('Sign-in was cancelled.');
    return renewed;
  }

  @override
  Future<ConnectionProfile?> showProfileDialog(
    BuildContext context, {
    ConnectionProfile? initial,
  }) => showHostedProfileDialog(context, kind: this, initial: initial);
}
