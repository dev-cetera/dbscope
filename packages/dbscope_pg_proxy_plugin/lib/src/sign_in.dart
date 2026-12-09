import 'package:dbscope/connection/profile.dart';

/// The keys a pg-proxy profile keeps in [ConnectionProfile.extra].
abstract final class PgProxyExtraKeys {
  /// The proxy's WebSocket URL (`ws://` or `wss://`).
  static const proxyUrl = 'proxyUrl';

  /// The proxy binary's `--shared-secret`, for a database login.
  static const sharedSecret = 'sharedSecret';

  /// How the connection signs in: a [PgProxySignIn] name. Absent means
  /// [PgProxySignIn.databaseLogin], which every profile saved before this
  /// key existed uses.
  static const signIn = 'signIn';
}

/// How a pg-proxy connection says who it is in its `open` frame (the wire
/// protocol is in packages/dbscope_pg_proxy/README.md).
enum PgProxySignIn {
  /// The profile's database host, user and password: the proxy binary logs
  /// in to Postgres with them.
  databaseLogin,

  /// The profile's password is an access token, sent as `{type: open,
  /// token}`: a server that holds its own database login and knows the user
  /// by the token.
  accessToken,
}

/// [profile]'s sign-in. Throws [FormatException] for a value this dbscope
/// doesn't know, rather than guessing.
PgProxySignIn pgProxySignInOf(ConnectionProfile profile) {
  final raw = profile.extra[PgProxyExtraKeys.signIn];
  if (raw == null) return PgProxySignIn.databaseLogin;
  for (final signIn in PgProxySignIn.values) {
    if (signIn.name == raw) return signIn;
  }
  throw FormatException(
    'Unknown pg-proxy sign-in "$raw". Expected one of: '
    '${PgProxySignIn.values.map((signIn) => signIn.name).join(', ')}.',
  );
}
