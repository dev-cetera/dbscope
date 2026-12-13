# Plan: Extracting `dbscope_core` (Pure Client/Server Split)

## Goal

Turn the Flutter app (`frontend/dbscope/`) into a **strict UI client** that communicates with a headless core exclusively over a versioned, language-neutral JSON-RPC `Envelope` protocol.

This single architecture serves all four target clients:
1. **Flutter desktop + web apps** (in-process `LocalTransport`, multi-window `IsolateTransport`, or local/remote daemon via `WebSocketTransport` / `UnixSocketTransport`).
2. **Standalone CLI / TUI** talking to the same core or daemon.
3. **MCP server** (`dbscope_mcp`) exposing safe DB inspection, query, and metadata tools over stdio to AI assistants.
4. **Remote / self-hosted daemon** (`dbscope_daemon`, compiled via `dart compile exe`) that Flutter and CLI clients connect to over the network.

### Rust-Swappable Design Principle

We extract `dbscope_core` in **pure Dart first** (leveraging ~7k+ lines of tested core code and all 7 existing DB plugins), while enforcing a strict wire-only boundary (`packages/dbscope_protocol`):
- The Flutter client depends **only** on `packages/dbscope_protocol` (wire DTOs, `Envelope`, `Transport`, typed client stubs) — never on server internals or DB drivers.
- Everything crossing the boundary is strict, documented JSON with no Dart-specific types or in-memory callbacks.
- On desktop, once Phase 4 lands, Flutter can spawn or connect to `dbscope_daemon` as a separate process over Unix socket / stdio / WebSocket. At that point, replacing the Dart `dbscope_daemon` binary with a Rust `dbscope-daemon` implementing the same protocol requires **zero changes to the Flutter UI**.

---

## Target Package Topology

```mermaid
flowchart TB
  subgraph Clients["Clients (Zero DB driver imports)"]
    Flutter["Flutter App (macOS + Web)"]
    CLI["dbscope_cli / TUI"]
    MCP["dbscope_mcp (stdio)"]
  end

  Proto["packages/dbscope_protocol (Pure Dart)\nEnvelope, RpcError, Transport, BackendClient,\nTyped Client Stubs, Wire DTOs"]

  subgraph Core["Headless Core (Zero Flutter imports)"]
    CorePkg["packages/dbscope_core (Pure Dart)\nServer, Services, Catalog, SQL/DML, Meta, Agent, Jobs"]
    Daemon["packages/dbscope_daemon\nUnix socket / WSS / stdio server + auth\n(Drop-in replaceable by Rust daemon later)"]
    Engines["Pure-Dart Engine Packages\npostgres, sqlite, pglite, sqflite, pg_proxy"]
  end

  Flutter --> Proto
  CLI --> Proto
  MCP --> Proto
  Proto -->|"Local / Isolate / Unix / WSS"| CorePkg
  Daemon --> CorePkg
  CorePkg --> Engines
```

---

## Architectural Shifts Required

### 1. Close the "two `DbExecutor`s" bypass
Today (`docs/architecture.md`), `ConnectionRegistry` in each Flutter window opens its own `DbExecutor` directly, while `Server`'s `ConnectionService` opens another for jobs.
- **New rule:** Only `Server` opens `DbExecutor`s.
- **Sessions:** Each connected client/tab gets a server-owned connection handle so query cancellation, read-only toggles, transactions, and PGlite unsaved-work tracking stay isolated without leaking raw sockets to clients.
- **Secrets stay on the server:** Remove `profile.password` from the RPC surface. `SecretStore` lives on the server (OS keychain / encrypted file / env vars) and never sends raw DB passwords to clients.

### 2. Language-Neutral Wire Protocol (`docs/protocol.md`)
Extend `Envelope` (`{v, id, kind, method?, params?, result?, error?}`) and document every method with JSON golden fixtures:
- **Handshake & auth:** `hello` (protocol version, client capabilities, optional bearer token) → `welcome` (server version, available engine kinds + config schemas, server capabilities).
- **Typed SQL value encoding:** Explicit JSON representation for non-JSON SQL values (`bytes` base64, `timestamp`/`date`, `numeric`/`decimal`, `bigint`, `uuid`, `jsonb`, `pg_array`, `geometry`) so lossless editing works over the network and in a future Rust core.
- **Server-side cancellation:** `query.execute` accepts a client-supplied `queryId`; `query.cancel({queryId})` cancels it server-side (replaces in-memory `CancelToken`).
- **Server-side policy enforcement:** Read-only mode, write rules (`lib/db/write_rules.dart`), edit policies (`lib/db/edit_policy.dart`), and `RowCap` run on the server so remote and MCP clients cannot bypass them.

### 3. Split Plugins into Engine Plugins vs. UI Plugins
`ConnectionKindPlugin` (`lib/db/plugin.dart`) currently mixes headless DB opening (`open(profile)`) with Flutter UI (`showProfileDialog(BuildContext)`).
- **Server side (`ConnectionEngine`, pure Dart):** `id`, `label`, `dialect`, `capabilities`, `open(profile)`, `autoConnect()`, `jobs`, `driverValueText`.
- **Client side (`ConnectionKindPlugin` / `ConnectionUiPlugin`, Flutter):** `id` (matches engine id), `showProfileDialog`, `openFileKeys`, `resultExports`, themes, overlays.
- For remote engine kinds the client doesn't have a custom dialog for, Flutter can render a generic schema-driven form from the engine's config schema advertised in `welcome`.

### 4. Replace Flutter Primitives in Core
| Currently in core | Replacement in `dbscope_core` |
|---|---|
| `ChangeNotifier` (`DbmlCache`, `MetaCache`, `ConnectionRegistry`) | `BusService` topics (`catalog.changed`, `meta.changed`, `connection.state:<id>`) + pure Dart `Stream`s |
| `flutter_secure_storage` (`ProfileService`) | Injected `SecretStore` interface |
| `shared_preferences` / `path_provider` (`ProfileStore` / `ProjectStore`) | Injected `ProfileStorage` / `ConfigStore` / `DataDir` interfaces |
| `BuildContext` in `ConnectionKindPlugin.open` | Removed; interactive prompts (unsaved work, auth challenges) become explicit RPC responses/error codes (`would_lose_unsaved_work`) |

---

## Phased Migration Plan

Each phase leaves `main` green (`fvm flutter analyze`, `fvm dart analyze`, and all tests passing) and ships independently.

### Phase 1 — Scaffold `packages/dbscope_protocol` & `packages/dbscope_core` (Zero Flutter Coupling)

Create the two pure-Dart packages and extract the RPC, `Server`, core services, and DB contract layer, leaving thin `export` shims in `lib/` so existing app code, tests, and sibling plugins keep compiling with zero churn.

1. **`packages/dbscope_protocol`** (pure Dart, `sdk: ^3.13.5`, depends on `dbscope_row_cap`, `uuid`; zero `flutter` dep):
   - Move `Envelope`, `RpcError`, `Transport`, `LocalTransport`, `BackendClient`, and client stubs (`BusClient`, `JobClient`, `ProfileClient`) from `lib/rpc/`.
   - Move pure wire models: `ConnectionProfile` (`lib/connection/profile.dart`), `MetadataSettings` (`lib/meta/meta_settings.dart`), `SqlDialect` (`lib/db/sql_dialect.dart`), and wire-safe `DbResult` / `DbColumn` / `DbCapabilities` / `CellWriteOutcome`.
   - Add pure-Dart `test/protocol_test.dart` covering envelope serialization, model round-trips, and `BackendClient` flows.

2. **`packages/dbscope_core`** (pure Dart, `sdk: ^3.13.5`, depends on `dbscope_protocol`, `dbscope_row_cap`, `uuid`; zero `flutter` dep):
   - Introduce host interfaces:
     - `SecretStore` (`readPassword`, `writePassword`, `deletePassword`, `readAiKey`, `writeAiKey`, `deleteAiKey`).
     - `ProfileStorage` (`load`, `save`, `delete`, `forgetPassword`).
     - `ConnectionEngine`, `OpenResult`, `ConnectionEngineRegistry` (pure Dart, no `BuildContext`).
   - Move `CancelToken`, `DbExecutor`, `HoldsUnsavedWork`, `DriverValueText`, `pg_array_literal`, `statement_timeout`.
   - Move `Server`, `HostBackend`, `JobHandlerRegistry`, `BusService`, `ProfileService`, `ConnectionService`, `JobService` (all taking injected interfaces instead of Flutter singletons).
   - Add pure-Dart `test/core_server_test.dart` booting `HostBackend` with in-memory `ProfileStorage`, `SecretStore`, and a fake `ConnectionEngine`.

3. **Flutter client wiring (`frontend/dbscope/`):**
   - Add path dependencies on `dbscope_protocol` and `dbscope_core` in `pubspec.yaml`.
   - Have `SecureStore` implement `SecretStore`, `ProfileStore` implement `ProfileStorage`, and `ConnectionKindPlugin` implement `ConnectionEngine` (mirroring `ConnectionKindRegistry` into `ConnectionEngineRegistry.instance`).
   - Pass `ProfileStore.instance` and `SecureStore.instance` into `HostBackend.create(...)` in `main.dart`.
   - Keep thin `export` shims in `lib/rpc/`, `lib/server/`, `lib/db/`, `lib/connection/profile.dart`, `lib/meta/meta_settings.dart`, and `lib/query/cancel_token.dart` until callers migrate in Phases 2–3.

**Phase 1 Gate:** `fvm dart analyze --fatal-infos && fvm dart test` pass in both `packages/dbscope_protocol` and `packages/dbscope_core` with zero Flutter SDK dependency; `fvm flutter analyze && fvm flutter test` and all sibling package tests pass.

---

### Phase 2 — Move All DB Execution & State Behind `Server` RPC

Eliminate direct `DbExecutor` usage in Flutter by expanding `Server` services in `dbscope_core`:
1. **`ConnectionService`:** `connection.open`, `connection.close`, `connection.kill`, `connection.setReadOnly`, `connection.status`, `connection.saveWork` (PGlite dumps). Remove `profile.password` from the RPC surface.
2. **`QueryService`:** `query.execute` (with `queryId`, `rowCap`, params), `query.cancel`, `table.page` (keyset/offset pagination, sort, filter).
3. **`EditService`:** `edit.applyCell`, `edit.insertRow`, `edit.deleteRows` (server-side DML generation + write-rule & edit-policy enforcement).
4. **`CatalogService`:** `catalog.load`, `catalog.refresh`, `catalog.dbml`, `catalog.search` (publishes `catalog.changed` on bus).
5. **`MetaService`:** `meta.load`, `meta.save`, `meta.runNamedQuery`, `meta.runAction` (publishes `meta.changed` on bus).
6. **`AgentService`:** Move `AgentSession` + DB tools into `dbscope_core` (`agent.start`, `agent.send`, `agent.cancel`, `agent.subscribe`) so CLI, web, and remote clients share the AI agent loop; keep UI-only `key_flow` actions as optional client-registered tool callbacks.
7. Refactor Flutter's `ConnectionRegistry`, `DbmlCache`, `MetaCache`, `QueryPager`, `TableTabView`, `QueryTabView`, and `AgentTabView` into thin RPC-backed client view models.

**Phase 2 Gate:** Zero direct `DbExecutor` usage anywhere in `frontend/dbscope/lib/`.

---

### Phase 3 — Split Engine Plugins (Pure Dart) from UI Plugins (Flutter)

Separate headless DB drivers from Flutter dialogs/menus:
- `dbscope_postgres_plugin` → pure-Dart `PostgresEngine` + `CloudSqlEngine` + `CopyTableJob` (UI dialogs stay in Flutter plugin).
- `dbscope_sqlite_plugin` → pure-Dart `SqliteEngine`.
- `dbscope_pglite_plugin` → pure-Dart `PgliteEngine`.
- `dbscope_sqflite_plugin` → pure-Dart `DeviceSqliteEngine` (via `app_data_explorer`).
- `dbscope_pg_proxy_plugin` → pure-Dart `PgProxyEngine` (usable on web as well).
- `dbscope_hosted_plugins` & `dbscope_quick_connect` → pure-Dart loaders on server + Flutter banners/menus on client.
- Remove Phase 1 re-export shims from `frontend/dbscope/lib/`.

**Phase 3 Gate:** `frontend/dbscope/pubspec.yaml` has zero direct DB driver dependencies (`postgres`, `sqlite3`, etc.) in client-only builds; a pure-Dart server test boots all IO engines without Flutter.

---

### Phase 4 — Transports, Standalone Daemon, CLI & MCP

1. **Formal protocol spec:** Write `docs/protocol.md` + language-neutral JSON golden fixtures in `packages/dbscope_protocol/test/fixtures/` (reusable verbatim as a conformance test suite for a future Rust daemon).
2. **Transports in `packages/dbscope_protocol`:**
   - `WebSocketTransport` (remote/self-hosted daemon + Flutter web) with bearer-token auth and reconnect/resubscribe.
   - `UnixSocketTransport` / localhost TCP (local desktop daemon & CLI).
   - `StdioTransport` (subprocess piping).
3. **`packages/dbscope_daemon`** (`bin/dbscope_daemon.dart`, compiled via `dart compile exe`):
   - Runs `dbscope_core` + all IO engines over Unix socket, stdio, or HTTPS/WSS with token auth and config file (`~/.config/dbscope/daemon.yaml`).
   - Flutter desktop supports spawning/connecting to `dbscope_daemon` (or a remote daemon URL) so Flutter has zero runtime coupling to `dbscope_core` — enabling a drop-in Rust daemon swap later.
4. **`packages/dbscope_mcp`:** Thin MCP stdio server calling `dbscope_core` (in-process or via daemon socket), exposing `list_connections`, `list_tables`, `describe_table`, `run_query` (honouring server read-only & row caps), and `meta_*` tools.
5. **`packages/dbscope_cli`:** Thin CLI/TUI client talking to the same daemon or in-process `dbscope_core`.
6. **CI:** Add pure-Dart `analyze` + `test` jobs for `dbscope_protocol`, `dbscope_core`, `dbscope_daemon`, `dbscope_mcp`, and `dbscope_cli` in `.github/workflows/ci.yml`.
