import 'package:dbscope/connection/auto_connect.dart';
import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/plugin.dart';
import 'package:dbscope/plugins/dbscope_plugin.dart';
import 'package:dbscope_pg_core/dbscope_pg_core.dart' show pgGeometryText;
import 'package:flutter/material.dart';
import 'package:postgres/postgres.dart' as pg;

import 'cli_auto_connect.dart';
import 'copy_table_job.dart';
import 'postgres_connection_dialog.dart';
import 'postgres_executor.dart';

/// How long opening a Postgres connection may take before it gives up.
const _kConnectTimeout = Duration(seconds: 15);

/// Direct Postgres: the connection kind, the `copy_table` job, the text of
/// the driver's geometric values, and the `DBSCOPE_AUTO_*` startup
/// connection (a Postgres or Cloud SQL profile).
class PostgresPlugin extends DbscopePlugin {
  @override
  String get id => kPostgresKind;
  @override
  String get label => 'PostgreSQL';

  @override
  void register(DbscopeHost host) {
    host.connections.register(const PostgresKindPlugin());
    host.jobs.register(CopyTableJob());
    host.driverValueTexts.register(id, pgGeometryText);
    host.autoConnect.register(id, (launch) {
      final profile = autoConnectProfileFromEnv(launch.environment);
      return profile == null ? null : connectProfileAtStartup(profile);
    });
  }
}

/// The direct Postgres kind. Owns the TCP connection path —
/// reads host/port/database/username/password/sslMode straight off the
/// profile and opens a pg.Connection.
class PostgresKindPlugin implements ConnectionKindPlugin {
  const PostgresKindPlugin();

  @override
  String get id => kPostgresKind;

  @override
  String get label => 'PostgreSQL';

  @override
  Future<OpenResult> open(
    ConnectionProfile profile, {
    BuildContext? context,
  }) async {
    final connection = await openConnection(
      host: profile.host,
      port: profile.port,
      database: profile.database,
      username: profile.username,
      password: profile.password,
      sslMode: profile.sslMode,
    );
    return OpenResult(executor: PostgresExecutor(connection));
  }

  /// Open a ready-to-use `pg.Connection`, including the two-step enum-codec
  /// discovery. Shared with other kinds that ultimately speak Postgres
  /// (e.g. the Cloud SQL kind, which tunnels through a local proxy).
  ///
  /// package:postgres only accepts a TypeRegistry at construction time, but
  /// the OIDs of user-defined enum types aren't known until we query
  /// pg_catalog. So: open a short-lived discovery connection, learn the enum
  /// OIDs, close it, then open the real connection with a TypeRegistry that
  /// decodes those OIDs as their text label (otherwise enum values come back
  /// as UndecodedBytes and render as bytea hex like \x50415353574f5244).
  static Future<pg.Connection> openConnection({
    required String host,
    required int port,
    required String database,
    required String username,
    required String password,
    SslMode sslMode = SslMode.disable,
    Duration timeout = _kConnectTimeout,
  }) async {
    final endpoint = pg.Endpoint(
      host: host,
      port: port,
      database: database,
      username: username,
      password: password,
    );
    final mode = _sslMap(sslMode);

    final discovery = await pg.Connection.open(
      endpoint,
      settings: pg.ConnectionSettings(sslMode: mode, connectTimeout: timeout),
    );
    final Map<int, pg.Codec> enumCodecs;
    try {
      enumCodecs = await PostgresExecutor.loadEnumCodecs(discovery);
    } finally {
      try {
        await discovery.close();
      } catch (_) {}
    }

    return pg.Connection.open(
      endpoint,
      settings: pg.ConnectionSettings(
        sslMode: mode,
        connectTimeout: timeout,
        typeRegistry: enumCodecs.isEmpty ? null : pg.TypeRegistry(codecs: enumCodecs),
      ),
    );
  }

  @override
  Future<ConnectionProfile?> showProfileDialog(
    BuildContext context, {
    ConnectionProfile? initial,
  }) {
    return showDialog<ConnectionProfile>(
      context: context,
      builder: (_) => PostgresConnectionDialog(initial: initial),
    );
  }

  static pg.SslMode _sslMap(SslMode mode) {
    switch (mode) {
      case SslMode.disable:
        return pg.SslMode.disable;
      case SslMode.require:
        return pg.SslMode.require;
      case SslMode.verifyFull:
        return pg.SslMode.verifyFull;
    }
  }
}
