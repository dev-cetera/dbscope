// Local SQLite files for dbscope, through package:sqlite3 (FFI to a bundled
// libsqlite3): the connection kind, File ▸ Open .db file…, and the `.db`
// export of a query result. Native only; the web build has no SQLite.
//
// Usage: register the plugin once during app startup —
//
// DbscopePluginRegistry.instance.register(SqlitePlugin());

export 'src/sqlite_executor.dart' show SqliteExecutor;
export 'src/sqlite_plugin.dart' show SqliteKindPlugin, SqlitePlugin, kSqliteKind;
