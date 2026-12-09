// The one file that ties this plugin to dbscope's Postgres path: PGlite
// speaks the Postgres protocol through pglite-socket, so a PGlite connection
// is a Postgres connection to 127.0.0.1 that also owns a server lease.

import 'package:dbscope/db/executor.dart';
import 'package:dbscope/db/unsaved_work.dart';
import 'package:dbscope_postgres_plugin/dbscope_postgres_plugin.dart';

import 'pglite_server.dart';
import 'pglite_source.dart';
import 'save_dump_action.dart';

/// The role and database every PGlite database has. pglite-socket ignores the
/// names a client asks for and serves PGlite's one session anyway.
const _kUser = 'postgres';
const _kDatabase = 'postgres';

/// A Postgres executor on a PGlite server. It is a [PostgresExecutor], so
/// everything Postgres-only (the copy job) works, and closing it releases its
/// lease, which stops the server once no connection needs it.
///
/// A dump's edits live only in PGlite's memory, so it [HoldsUnsavedWork]:
/// dbscope asks to save them before closing the connection.
class PgliteExecutor extends PostgresExecutor implements HoldsUnsavedWork {
  PgliteExecutor._(super.conn, this.lease);

  final PgliteLease lease;

  PgliteSource get source => lease.server.source;

  /// Its own kind, though it speaks Postgres ([dialect] is inherited).
  @override
  String get kind => kPgliteKind;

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

  /// A data folder writes every edit to disk; a dump keeps them until saved.
  @override
  Future<bool> hasUnsavedWork() async => switch (source.kind) {
    PgliteSourceKind.directory => false,
    PgliteSourceKind.dump => await lease.server.hasUnsavedEdits(),
  };

  @override
  Future<bool> saveUnsavedWork() async => await saveDumpAs(this) != null;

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
