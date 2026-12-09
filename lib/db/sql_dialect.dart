// The SQL dialect an executor speaks. Core code that writes SQL (the catalog,
// the pager, cell edits, metadata) branches on this, never on which plugin
// produced the executor: a Postgres-wire plugin (direct, Cloud SQL, pg-proxy,
// hosted, PGlite) speaks `postgres`; a SQLite plugin (local file, on-device)
// speaks `sqlite`.

/// Which SQL an executor accepts. Every `DbExecutor` reports one.
enum SqlDialect { postgres, sqlite }

/// Name of the case-insensitive regex function every [SqlDialect.sqlite]
/// executor registers on its connection: `dbscope_iregexp(pattern, value)` is
/// SQLite's spelling of Postgres `value ~* pattern`.
const kSqliteIRegexpFunction = 'dbscope_iregexp';
