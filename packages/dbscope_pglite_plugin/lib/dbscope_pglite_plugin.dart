// PGlite connection kind for DBScope. Opens a PGlite data folder or a
// dumpDataDir() file by running PGlite in Node behind
// @electric-sql/pglite-socket on 127.0.0.1, then connecting to it as
// Postgres. Desktop only. See docs/architecture.md, "PGlite plugin".
//
// Usage: register the plugin once during app startup —
//
// DbscopePluginRegistry.instance.register(PglitePlugin());

export 'src/executor.dart' show PgliteExecutor;
export 'src/pglite_server.dart' show PgliteServer, PgliteServers;
export 'src/pglite_source.dart' show PgliteException, PgliteSource, PgliteSourceKind, kPgliteKind;
export 'src/plugin.dart' show PgliteKindPlugin, PglitePlugin;
