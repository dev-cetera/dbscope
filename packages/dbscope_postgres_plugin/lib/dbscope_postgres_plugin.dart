// Direct Postgres and Cloud SQL connection kinds for dbscope, plus the
// Postgres-only `copy_table` job. Native only: it opens TCP sockets and
// shells out to `cloud-sql-proxy` / `gcloud`. The web build reaches Postgres
// through dbscope_pg_proxy_plugin instead.
//
// Usage: register both plugins once during app startup —
//
// DbscopePluginRegistry.instance
//   ..register(PostgresPlugin())
//   ..register(CloudSqlPlugin());

export 'src/cli_auto_connect.dart' show autoConnectProfileFromEnv;
export 'src/cloudsql/cloudsql_config.dart' show CloudSqlConfig, kCloudSqlKind;
export 'src/cloudsql/cloudsql_plugin.dart' show CloudSqlKindPlugin, CloudSqlPlugin;
export 'src/copy_table_job.dart' show CopyColumnInfo, CopyColumnPlan, CopyTableJob;
export 'src/postgres_executor.dart' show PostgresExecutor;
export 'src/postgres_plugin.dart' show PostgresKindPlugin, PostgresPlugin;
