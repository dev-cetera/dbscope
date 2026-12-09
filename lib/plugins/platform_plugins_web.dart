// Bundle of connection-kind plugins shipped on web. Direct Postgres and
// local SQLite need native code that doesn't exist in a browser, so their
// plugins are absent here by design. Pg-proxy is always available (real Postgres
// via the WebSocket bridge). PGlite is absent too: it runs in Node, which a
// browser can't start.

import 'package:dbscope_pg_proxy_plugin/dbscope_pg_proxy_plugin.dart';

import 'dbscope_plugin.dart';

List<DbscopePlugin> platformConnectionPlugins() => [PgProxyPlugin()];
