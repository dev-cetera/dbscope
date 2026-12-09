// Bundle of connection-kind plugins shipped on platforms that have
// dart:io: direct Postgres and Cloud SQL, local SQLite, on-device SQLite
// over adb/devicectl, the pg-proxy WebSocket and PGlite (run in Node).
//
// main.dart hands every entry to `DbscopePluginRegistry.register`, so
// removing a plugin is one line in this file plus the matching pubspec
// dependency drop.

import 'package:dbscope_pg_proxy_plugin/dbscope_pg_proxy_plugin.dart';
import 'package:dbscope_pglite_plugin/dbscope_pglite_plugin.dart';
import 'package:dbscope_postgres_plugin/dbscope_postgres_plugin.dart';
import 'package:dbscope_sqflite_plugin/dbscope_sqflite_plugin.dart';
import 'package:dbscope_sqlite_plugin/dbscope_sqlite_plugin.dart';

import 'dbscope_plugin.dart';

List<DbscopePlugin> platformConnectionPlugins() => [
  PostgresPlugin(),
  SqlitePlugin(),
  CloudSqlPlugin(),
  SqfliteRemotePlugin(),
  PgProxyPlugin(),
  PglitePlugin(),
];
