// DbExecutor — backend-agnostic SQL execution surface.
//
// Design notes (locked in before migrating the call sites; see plugin
// architecture in lib/db/plugin.dart):
//
// 1. The interface is positional+named parameter aware. Postgres-backed
// implementations forward to pg.Sql / pg.Sql.named; non-Postgres plugins
// (e.g. an HTTP `dbexecute` API) translate to whatever wire format their
// backend wants.
//
// 2. Columns expose `name` and `typeName` only. Backends that return
// untyped rows (string-only payloads, etc.) report `null` typeName and
// callers must degrade gracefully — PgType.unknown for colouring,
// untyped grid cells, etc.
//
// 3. Capability flags let call sites disable features cleanly instead of
// throwing UnsupportedError from a degraded path. Add a flag when a
// real feature can't be supported by some backend, then guard the
// feature with the flag at the UI level.
//
// 4. Cancellation goes through `CancelToken`. Backends that can stop a
// running statement report `cancelsRunningStatement` (Postgres sends the
// protocol's CancelRequest; the proxy forwards it). The others still honour
// the token by checking it before returning rows (best effort).

import 'package:dbscope_row_cap/dbscope_row_cap.dart';

import '../query/cancel_token.dart';
import 'sql_dialect.dart';

export 'package:dbscope_row_cap/dbscope_row_cap.dart';

export 'sql_dialect.dart';

/// Backend-agnostic result of executing one statement.
class DbResult {
  const DbResult({
    required this.columns,
    required this.rows,
    this.affectedRows = 0,
    this.truncated = false,
  });
  final List<DbColumn> columns;
  final List<List<Object?>> rows;
  final int affectedRows;

  /// A [RowCap] left rows out.
  final bool truncated;

  bool get isEmpty => rows.isEmpty;
  List<Object?> get first => rows.first;
}

/// Column metadata from a result set.
class DbColumn {
  const DbColumn({required this.name, this.typeName});
  final String name;

  /// Postgres-style type name (e.g. 'int4', 'text'). Null if the backend
  /// doesn't expose types — callers map null to PgType.unknown.
  final String? typeName;
}

/// Capability flags. Default to false for safety; backends override
/// `capabilities` to advertise what they support.
class DbCapabilities {
  const DbCapabilities({
    this.sessionReadOnly = false,
    this.cancelsRunningStatement = false,
    this.dml = false,
    this.transactions = false,
  });

  /// Whether `setReadOnly` is real (SET default_transaction_read_only).
  /// HTTP-mediated backends can't toggle session state.
  final bool sessionReadOnly;

  /// Whether cancelling a [CancelToken] stops a statement that is already
  /// running, leaving the connection open.
  final bool cancelsRunningStatement;

  /// Whether the backend supports DML at all (INSERT/UPDATE/DELETE).
  final bool dml;

  /// Whether multi-statement transactions are supported.
  final bool transactions;

  static const postgres = DbCapabilities(
    sessionReadOnly: true,
    cancelsRunningStatement: true,
    dml: true,
    transactions: true,
  );
}

/// Abstract execution surface. Implementations are owned by a
/// ConnectionRegistry entry (per window) and/or a ConnectionService entry
/// (server-side) and are created by the kind plugin that owns the profile.
abstract class DbExecutor {
  /// The plugin kind that produced this executor (e.g. 'postgres',
  /// 'sqlite'). For messages and diagnostics; code that writes SQL branches
  /// on [dialect] instead.
  String get kind;

  /// The SQL this executor accepts. Catalog queries, paging, cell edits and
  /// metadata SQL follow it.
  SqlDialect get dialect;

  bool get isOpen;

  DbCapabilities get capabilities;

  /// Execute one statement. Pass exactly one of [positional] / [named].
  /// When neither is supplied the SQL is sent raw (no parameters).
  Future<DbResult> execute(
    String sql, {
    List<Object?>? positional,
    Map<String, Object?>? named,
    CancelToken? cancelToken,
    RowCap? rowCap,
  });

  /// Toggle session read-only behaviour. Real Postgres backends issue
  /// `SET default_transaction_read_only = {ON,OFF}`. Backends without
  /// session state should make this a no-op (and report
  /// `capabilities.sessionReadOnly == false`).
  Future<void> setReadOnly({required bool readOnly});

  /// Close the executor. `force = true` aborts whatever is in flight: the
  /// Stop button's last resort when asking a statement to stop isn't enough.
  Future<void> close({bool force = false});
}
