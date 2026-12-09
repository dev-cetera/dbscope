// The row limit on one statement. Shared by the app's `DbExecutor` contract,
// `dbscope_pg_core`'s `PgSession` and the web proxy, none of which may depend
// on the others' engines.

/// How a [RowCap] is enforced. The choice depends on what the statement does,
/// which the caller knows.
enum RowCapMode {
  /// Read every row and drop those past the limit. For a statement that has to
  /// run to the end, such as a write with `RETURNING`. The server still sends
  /// everything: a large result takes as long as it takes, and while it arrives
  /// the isolate has little time for anything else.
  readAndDrop,

  /// A plain read: the server stops producing rows at the limit.
  stopAtLimit,
}

/// A limit on the rows one statement may return. The backend stops keeping
/// rows at the limit, so a huge result can't exhaust memory.
class RowCap {
  const RowCap(this.maxRows, {required this.mode});

  final int maxRows;
  final RowCapMode mode;
}
