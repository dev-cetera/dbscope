// The one file that ties this plugin to dbscope's Postgres path: PGlite
// speaks the Postgres protocol through pglite-socket, so a PGlite connection
// is a Postgres connection to 127.0.0.1 that also owns a server lease.

import 'package:dbscope/db/executor.dart';
import 'package:dbscope/db/postgres_executor.dart';
import 'package:dbscope/db/postgres_plugin.dart';

import 'pglite_server.dart';
import 'pglite_source.dart';

/// The role and database every PGlite database has. pglite-socket ignores the
/// names a client asks for and serves PGlite's one session anyway.
const _kUser = 'postgres';
const _kDatabase = 'postgres';

/// A Postgres executor on a PGlite server. It is a [PostgresExecutor], so
/// everything Postgres-only (the copy job) works, and closing it releases its
/// lease, which stops the server once no connection needs it.
class PgliteExecutor extends PostgresExecutor {
  PgliteExecutor._(super.conn, this.lease);

  final PgliteLease lease;

  PgliteSource get source => lease.server.source;

  static Future<PgliteExecutor> open(PgliteServers servers, PgliteSource source) async {
    final lease = await servers.acquire(source);
    try {
      final connection = await PostgresKindPlugin.openConnection(
        host: '127.0.0.1',
        port: lease.server.port,
        database: _kDatabase,
        username: _kUser,
        password: '',
      );
      return PgliteExecutor._(connection, lease);
    } catch (_) {
      await lease.release();
      rethrow;
    }
  }

  /// PGlite runs one statement at a time for every connection and ignores
  /// the protocol's CancelRequest, so Stop can't end a running statement.
  /// Saying so makes Stop close the connection instead of waiting.
  @override
  DbCapabilities get capabilities => const DbCapabilities(
    sessionReadOnly: true,
    dml: true,
    transactions: true,
  );

  var _released = false;

  @override
  Future<void> close({bool force = false}) async {
    try {
      await super.close(force: force);
    } finally {
      if (!_released) {
        _released = true;
        await lease.release();
      }
    }
  }
}
