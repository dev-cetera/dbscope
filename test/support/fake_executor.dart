// Test double for DbExecutor. Records every execute() call so a test can
// assert on the SQL text and parameters dbscope produced for a given
// operation. Returns whatever DbResult was set up via [enqueue]; defaults
// to an empty result.

import 'package:dbscope/db/executor.dart';
import 'package:dbscope/query/cancel_token.dart';

class ExecuteCall {
  const ExecuteCall(this.sql, {this.positional, this.named, this.rowCap});
  final RowCap? rowCap;
  final String sql;
  final List<Object?>? positional;
  final Map<String, Object?>? named;
}

class FakeDbExecutor implements DbExecutor {
  FakeDbExecutor({this.dialect = SqlDialect.postgres});

  final List<ExecuteCall> calls = [];
  final List<DbResult> _scripted = [];
  var _open = true;
  var readOnly = false;

  @override
  String get kind => 'fake';

  /// Pass [SqlDialect.sqlite] to exercise SQLite branches.
  @override
  final SqlDialect dialect;

  @override
  bool get isOpen => _open;

  @override
  DbCapabilities get capabilities => const DbCapabilities(
    sessionReadOnly: true,
    dml: true,
    transactions: true,
  );

  /// Queue a result to be returned by the next execute() call. Calls
  /// beyond the queued list get an empty result with zero affectedRows.
  void enqueue(DbResult result) => _scripted.add(result);

  void enqueueAffected(int affectedRows) {
    _scripted.add(
      DbResult(
        columns: const [],
        rows: const [],
        affectedRows: affectedRows,
      ),
    );
  }

  void enqueueRow(List<Object?> row, {List<String> columns = const []}) {
    _scripted.add(
      DbResult(
        columns: [for (final columnName in columns) DbColumn(name: columnName)],
        rows: [row],
      ),
    );
  }

  @override
  Future<DbResult> execute(
    String sql, {
    List<Object?>? positional,
    Map<String, Object?>? named,
    CancelToken? cancelToken,
    RowCap? rowCap,
  }) async {
    calls.add(ExecuteCall(sql, positional: positional, named: named, rowCap: rowCap));
    if (_scripted.isNotEmpty) return _scripted.removeAt(0);
    return const DbResult(columns: [], rows: []);
  }

  @override
  Future<void> setReadOnly({required bool readOnly}) async {
    this.readOnly = readOnly;
  }

  @override
  Future<void> close({bool force = false}) async {
    _open = false;
  }
}
