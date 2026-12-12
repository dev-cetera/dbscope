# Architecture

How dbscope fits together: the parts no single file shows. Agents and contributors read this before any non-trivial change. Workflow rules (checks, where to record bugs) live in `AGENTS.md`.

## What this is

dbscope is a Flutter desktop database viewer/editor (macOS today, plus a web build; Windows and Linux platform folders don't exist yet) with a pluggable backend model: Postgres is the original and most fully-featured backend, but the same UI also drives sqflite (local file and on-device pull-edit-push), and more can be added via `ConnectionKindPlugin` (see "Pluggable backends" below). It has a multi-window architecture built on an in-process RPC layer.

## Toolchain & commands

Flutter version is pinned via FVM in `.fvmrc` (3.47.7, Dart 3.13.5). The app and its app-specific plugin packages set `environment.sdk` to match the pinned Dart (`^3.13.5`); the reusable packages (`data_grid`, `schema_viewer`, `widgets`, `dbscope_sqflite_plugin`, `app_data_explorer`) keep deliberately lower floors. `dbscope_pg_core` is pure Dart, so the web proxy can use it without Flutter, and it caps `postgres` below 3.6.0 because of one private import (see "Stopping statements and capping rows"). Prefix commands with `fvm` to get the right SDK:

```
fvm flutter pub get
fvm flutter run -d macos             # primary dev target
fvm flutter analyze                  # lint via flutter_lints
fvm flutter test                     # whole suite
fvm flutter test test/server_test.dart         # single file
fvm flutter test test/server_test.dart --plain-name 'routes req'   # single test by name
```

Tests are per-unit and live under `test/`: `sql_quote`, `envelope`, `cancel_token`, `dml`, `pager`, `server`, `bus_service`, `shell_env`, `sql_parse`, `pg_type`, `grid_row_ownership`, `resizable`, `agent`, `agent_accessibility`, `instant_dropdown`, and the `meta_*` suite. They share `test/support/fake_executor.dart` — a `DbExecutor` stub used wherever a test needs to exercise something that would otherwise want a live DB. Each test file opens with a comment block stating the contract it pins down; read that before editing the production code it covers. `test/widget_test.dart` is an intentional placeholder — do not add coverage there. A package with its own `test/` folder (`dbscope_hosted_plugins`, `dbscope_postgres_plugin`, `dbscope_sqlite_plugin`, `dbscope_sqflite_plugin`, `dbscope_pg_core`, `dbscope_pglite_plugin`, `dbscope_quick_connect`) is tested from inside that folder (`cd packages/dbscope_hosted_plugins && fvm flutter test`); the root run covers `test/` only, and CI runs both.

## CI, releases, web and landing page

All under `.github/workflows/`; every job reads the Flutter version from `.fvmrc`, so bumping FVM bumps CI.

- `ci.yml` — `analyze` + `test` on PRs and pushes to main (ubuntu).
- `release.yml` — on a `v*` tag (or manual dispatch → draft): universal macOS build, then sign + notarize **only if** the `MACOS_CERT_P12_BASE64` / `APPLE_*` secrets exist, else ships unsigned with Gatekeeper instructions in the notes. Asset names are versionless (`dbscope-macos.dmg`) because the README and landing page link to `releases/latest/download/…` — don't rename them.
- `web.yml` — builds web into a per-deploy folder and deploys to Firebase Hosting `dbscope-prod` (keyless, via the `GCP_WIF_PROVIDER` / `GCP_DEPLOY_SA` repo variables).
- `pages.yml` — publishes the static landing page in `site/` to GitHub Pages. Plain HTML, no build step; `site/assets/og.png` is rendered from `og.svg` with `rsvg-convert`.

## Updates (web refresh prompt, macOS self-update)

`lib/update/` checks for a newer build from the host window only (`main.dart` calls `UpdateService.instance.start()`; `UpdatePrompt` is mounted in the root stack in `app.dart`).

- **Version stamp.** CI bakes the version in with `--dart-define=APP_VERSION=...` (`kRunningVersionStamp`): `release.yml` stamps the tag's version, `web.yml` stamps `<pubspec version>+<run number>`, so every web deploy is strictly newer. A local `flutter run` has no stamp, so checks stay off.
- **Web caching.** Flutter's file names aren't content-hashed, and the first deploys served every `.js`/`.json` `max-age=31536000, immutable`, so browsers that visited then never re-ask for `/main.dart.js` or `/flutter_bootstrap.js` (that is what kept the old crashing build alive after the fix). So each deploy builds with `--base-href /b/<run>/` and `scripts/stage_web_build.sh` moves everything there; only `index.html` (no-store), `version.json` and Flutter's self-unregistering `flutter_service_worker.js` stay at the root. `/b/**` is cached immutable, which is safe because the folder name changes every deploy. No service worker is registered (`web/flutter_bootstrap.js`).
- **Web.** Polls the root `/version.json` (Flutter writes it from `--build-name`/`--build-number`) every 15 min; a newer one shows "A new version of dbscope (…) is ready" + **Refresh** at the bottom, which reloads the page into the new folder.
- **macOS.** Polls GitHub's latest release every 6 h; a newer one shows **Install update** bottom-right. Installing (`update_installer_io.dart`) downloads `dbscope-macos.zip`, verifies it against `SHA256SUMS.txt`, checks the bundle id, then starts a detached `swap.sh` that waits for the app to quit, swaps the bundle (restoring the old one on failure) and relaunches. Log: `~/Library/Logs/dbscope-update.log`. It refuses (with a "Download manually" fallback) when the app is translocated or its folder isn't writable. Release asset names are a contract with `release.yml` (`ReleaseSource`).
- **Boot screen and check.** `web/index.html` shows a loading screen until Flutter's `flutter-first-frame` event, and turns it into "dbscope failed to start" + the error + **Reload** if startup throws first, so a crash is never a blank page. CI and the deploy run `scripts/check_web_boots.sh` (headless Chrome), which fails on any uncaught error or if the boot screen is still up after 20 s.

## Architecture: two isolates, one Server

The single biggest concept that isn't obvious from the plan or from any one file:

**There is exactly one canonical `Server` in the host window's isolate.** Every other window is a subwindow spawned by `desktop_multi_window`, runs in its own isolate with its own Flutter engine, and talks to the host's `Server` via `IsolateTransport` over method channels. The wire format is `Envelope` JSON (`lib/rpc/envelope.dart`) — `req`/`res`/`sub`/`unsub`/`evt`/`end`/`err`. Transports are interchangeable (`LocalTransport` in-process, `IsolateTransport` cross-window).

`desktop_multi_window` allows **one** method handler per isolate, and `WindowRouter` (`lib/rpc/isolate_transport_io.dart`) owns it. Anything else that needs a cross-window message adds a route with `WindowRouter.instance.addRoute(method, handler)`. Never call `DesktopMultiWindow.setMethodHandler` directly: it silently replaces the router, and every RPC from then on hangs (`BackendClient` has no request timeout). `WindowRouter.instance.windowId` is the current window's id (0 = host), so a spawned window knows where to reply. The code editor passes it as `replyToWindowId`.

The boundary:

- `main.dart` branches on `args.first == 'multi_window'`. Host builds `HostBackend` + installs `HostWindowRouter`; subwindows build only an `IsolateTransport`-backed `BackendClient`. Both then run `DBScopeApp` with their `BackendClient` injected via `BackendScope` (`lib/rpc/scope.dart`).
- `Server` (`lib/server/server.dart`) is transport-agnostic. It maps `method` → handler and emits via a `Replier` callback supplied per-`dispatch`. Subscriptions are streams; cancel = `unsub`.
- Services that register handlers: `ProfileService`, `ConnectionService`, `JobService`, `BusService` (all under `lib/server/services/`). `BusService` is the cross-cutting event bus — topics like `profile.changed`, `connection.state:<id>`, `job.progress:<id>`. Subscribe with `topic: 'foo.*'` for prefix matches.

Where state actually lives:

- **Profiles** are owned by `ProfileService` (server). All mutations flow through RPC; the server broadcasts `profile.changed` on the bus and every window's `ConnectionRegistry` rehydrates from that event.
- **`DbExecutor` objects** live in **two** places. `ConnectionService` (server) owns the executor used by server-side code (jobs). It's one shared connection per profile, and the Postgres driver throws on any query while a `runTx` is open on it. So a job that holds a transaction for a long time (the copy job's source snapshot) opens its own with `ConnectionService.openDedicated` and closes it when done. `ConnectionRegistry` (per-window, `lib/connection/registry.dart`) owns the executor the UI uses. For Postgres profiles these are two independent TCP sockets to the same database. Keep that in mind before "consolidating" — server-side jobs must not depend on a window being open, and UI features (query cancel, grid pagination) need a connection they own.
- **Passwords** stay in `flutter_secure_storage`. `profile.list` never carries them; they're fetched on demand via `profile.password` by whoever opens a connection — `ConnectionService._open` server-side, and each window's `ConnectionRegistry` (every window opens its own executor). So window-side profiles hold `password: ''` until connect, and `ProfileService` keeps its stored password when a settings-only update arrives blank.

When adding a new RPC method, the pattern is: add a `server.onRequest('foo.bar', ...)` in a service, then a thin client wrapper under `lib/rpc/services/` that wraps `client.request('foo.bar', params)`.

## Universal plugin system (DbscopePlugin / DbscopeHost)

Every cross-cutting extension goes through one umbrella interface. `main.dart` has exactly one place where plugins register, and every entry — host built-ins, themes, connection kinds, third-party plugins — shares the same shape:

```dart
DbscopePluginRegistry.instance.register(MyPlugin());
```

- `lib/plugins/dbscope_plugin.dart` defines `DbscopePlugin` (`id` + `label` + `register(host)`) and `DbscopeHost` (a façade over every per-domain registry).
- Every plugin's `register(host)` wires whatever it contributes into the matching sub-registry.

`DbscopeHost` exposes these contribution surfaces:
- **`host.themes`** → `ThemePlugin(id, label, build, overlays)` (`lib/shell/theme_registry.dart`). The active theme's `overlays` are mounted in the root `Stack`, so the Doom mugshot only ships when the Doom theme is registered.
- **`host.connections`** → `ConnectionKindPlugin` (`lib/db/plugin.dart`). Postgres / SQLite / pg-proxy / on-device sqflite / PGlite / hosted plugins. Kinds that come and go at runtime (a hosted plugin the user removes) use `unregister`.
- **`host.tabs`** → `TabKind` (`lib/tabs/tab_kind.dart`). The core tab kinds (agent included) ship through `BuiltinPlugin`; a plugin can add more.
- **`host.commands`** → `CommandContribution(menu, build)` (`lib/shell/command_registry.dart`): key_flow commands added to a menu, which also become shortcuts, palette entries and agent tools. See "Commands, menus and shortcuts" below.
- **`host.sidebarActions`** → `SidebarTableAction(...)` (`lib/shell/sidebar_table_actions.dart`).
- **`host.aiBrokers`** → `AiBroker` from `package:ai_broker`. The bundled OpenAI / Anthropic / Gemini / DeepSeek brokers register through `BuiltinPlugin`; the user's own OpenAI-compatible endpoint is registered from settings (see "AI features" below).
- **`host.overlays`** → a `WidgetBuilder` mounted in the root `Stack` of every window, whatever the theme (`lib/shell/app_overlay_registry.dart`). It sits above the Navigator, so it brings its own `Material` and can't use tooltips. The hosted-plugin problems banner uses it.

### Built-in plugins

| Plugin | Location | What it registers |
|--------|----------|-------------------|
| `BuiltinPlugin` | `lib/plugins/builtin_plugin.dart` | The core tab kinds (agent included), the default sidebar table-row actions, the packaged AI brokers, and File ▸ Show crash log. |
| `PostgresPlugin`, `CloudSqlPlugin` | `packages/dbscope_postgres_plugin/` | The direct Postgres and Cloud SQL connection kinds, the copy-table job, the geometric-value input text and the `DBSCOPE_AUTO_*` auto-connect. |
| `SqlitePlugin` | `packages/dbscope_sqlite_plugin/` | The local SQLite connection kind, its File-menu "Open .db file…" item and the `.db` result export. |

Every database engine is a plugin package: the core holds no engine code and has no `postgres` or `sqlite3` dependency. What an engine adds beyond a connection kind goes through the host registries: `host.jobs` (`JobHandlerRegistry`, `lib/server/jobs/job.dart`), `host.driverValueTexts` (`lib/db/driver_value_text.dart`: how a driver value shows in an edit box), `host.resultExports` (`lib/grid/result_export.dart`: extra result-export buttons), `host.autoConnect` (`lib/connection/auto_connect.dart`: how to open the connection the process environment names, read once at launch; the Postgres plugin reads `DBSCOPE_AUTO_*`, quick connect reads `DBSCOPE_QUICK_CONNECT_URL`, and two readers answering at once is a `StateError`) and `LocalFileConnectionKind` (`lib/db/plugin.dart`: a kind that opens a local file from the File menu). SQL that differs per engine family stays in the core, keyed by `DbExecutor.dialect` (`SqlDialect`, `lib/db/sql_dialect.dart`), because several plugins share each family. Postgres-wire code shared with the web proxy lives in `packages/dbscope_pg_core/`; `RowCap` lives in `packages/dbscope_row_cap/` so the core can name it without depending on the driver.

### Platform split

`lib/plugins/platform_plugins.dart` conditionally exports an `_io` or `_web` variant. Both export `List<DbscopePlugin> platformConnectionPlugins()`; `main.dart` iterates that list. The web variant drops Postgres-direct, Cloud SQL, local SQLite (no dart:io / native libs) and PGlite (it starts Node), so their jobs, exports, menu items and auto-connect are absent too; only pg-proxy is registered on web.

### Removing a plugin

1. Delete the package folder (e.g. `packages/dbscope_doom_plugin/`).
2. Drop its `path:` dependency from the root `pubspec.yaml`.
3. Drop the `registry.register(MyPlugin())` line in `main.dart`.

The core has zero references to a specific plugin by name. A `grep -rn doom lib/` after the Doom plugin is removed returns nothing functional.

### Theme plugins

Every theme ships as a standalone package; the host has no built-in themes. Currently:

- `packages/dbscope_doom_plugin/` — Doom theme + sprite assets + floating mugshot overlay. The theme's `overlays` list is what makes the mugshot appear; remove the plugin and the mugshot is gone.
- `packages/dbscope_win95_plugin/`
- `packages/dbscope_vscode_dark_plugin/` — registers two themes: "dbscope Orange" (`vsCodeOrange`, the default) and the original blue "VS Code Dark Modern" (`vsCodeDark`).
- `packages/dbscope_warcraft_plugin/`
- `packages/dbscope_portal_plugin/`

Each theme plugin owns its palette, its `ThemeData` builder, and any asset it ships. Assets shipped from a plugin must use the `packages/<plugin-name>/assets/...` path in `Image.asset(...)` — that's how Flutter finds package-bundled assets at runtime.

`ThemePlugin.build` runs once per theme switch. The builders return a fresh `ThemeData` that never compares equal to the last one, and handing `MaterialApp` a new one restarts its 200 ms theme animation, which rebuilds every `Theme.of` dependant on each frame. So the app root (`_DBScopeAppState`) rebuilds only when the theme plugin changes, not on every `AppState` notify. One consequence: a widget inserted as `const` under the shell isn't rebuilt by its parent, so it must subscribe itself. `TabStrip` and `Footer` use `shellListenable` (`lib/shell/shell_listenable.dart`, AppState + ConnectionRegistry). The menu bar (key_flow's `KeyFlowMenuBar`) re-sends the native macOS menu only when what it shows changes, so `AppKeyFlow` can rebuild the command tree on every shell notify.

The first-registered theme is the fallback when no preference is stored or when the user's saved theme id no longer resolves (e.g. the plugin was removed between sessions). `AppState.setThemeId(id)` is a no-op for unknown ids, so a typo can't silently fall back.

## Pluggable backends (DbExecutor / ConnectionKindPlugin)

dbscope supports more than one kind of database backend. The core never talks to `pg.Connection` directly any more — every call site goes through `DbExecutor` (`lib/db/executor.dart`).

- **DbExecutor** exposes `execute(sql, {positional, named, cancelToken, rowCap})` returning a `DbResult { columns, rows, affectedRows, truncated }`, plus `setReadOnly`, `close({force})`, and `capabilities`. Capability flags (`sessionReadOnly`, `cancelsRunningStatement`, `dml`, `transactions`) let UI code disable features cleanly for backends that can't support them — guard at the call site, don't throw `UnsupportedError`.
- **ConnectionKindPlugin** (`lib/db/plugin.dart`) is what produces a `DbExecutor` from a `ConnectionProfile`. Every plugin owns: a `kind` id (the string serialised in `ConnectionProfile.kind`), a label, an `open(profile, {context})` factory, and a `showProfileDialog(...)` builder.
- `DbExecutor.kind` names the backend in messages; `DbExecutor.dialect` (`SqlDialect.postgres` / `.sqlite`) is what core code branches on.
- `PostgresKindPlugin` (`packages/dbscope_postgres_plugin/`) wraps the `pg.Connection` path and is registered through `platformConnectionPlugins()`. External plugins register themselves the same way — one `register*()` call from `main.dart`.
- `ConnectionProfile.kind` discriminates which plugin owns a profile. `ConnectionProfile.extra` is an opaque JSON blob the core persists for plugin-owned state (env URL, last-used email, etc.). The core never reads it.
- `CopyTableJob` (registered by `PostgresPlugin` through `host.jobs`) is a Postgres-only path — it downcasts `DbExecutor` to `PostgresExecutor` (both in `packages/dbscope_postgres_plugin/`) and throws `unsupported_backend` for any other kind. Use the same pattern when a feature genuinely requires pg-specific behaviour.
- Removing a plugin = delete its package folder + drop the `path:` dependency in `pubspec.yaml` + drop its `register*()` line in `main.dart`. The core has no plugin-specific imports.

## On-device SQLite plugin (adb / devicectl pull-edit-push)

`packages/dbscope_sqflite_plugin/` lets dbscope read AND edit the SQLite file inside any app on a USB-connected Android / iOS device. There is no in-app agent — file IO goes through `adb run-as` (Android, debuggable APKs only) and `xcrun devicectl` (iOS), wrapped by the bundled `packages/app_data_explorer/` library.

- Profile-kind id on disk stays `'sqflite_remote'` (unchanged from the prior VM-service implementation) so `ConnectionKindRegistry` lookups still match; profile *extras* are different (`deviceKind`, `deviceId`, `appId`, `dbPath`) so old VM-service profiles must be re-saved.
- Add-Connection dialog (`profile_dialog.dart`) is a three-step picker: device → app → on-device .db file. Single-device / single-DB cases auto-select. Apps are filtered to "has reachable data" via `androidAppHasData` / `iosAppHasData`. Files are filtered to `.db`/`.sqlite`/`.sqlite3`/`.db3`, excluding `-wal`/`-shm`/`-journal` sidecars (they're paired automatically at open time).
- Open flow (`DeviceSqliteExecutor.open` in `executor.dart`): pull `<name>.db` plus any `-wal` and `-shm` sidecar into a temp dir, run `PRAGMA wal_checkpoint(TRUNCATE)` to fold WAL into the main file, switch to `journal_mode = DELETE` so subsequent local writes don't recreate WAL sidecars, then wrap the resulting `sqlite3.Database` in a regular `SqliteExecutor`.
- Write path: every `execute` is delegated to the inner `SqliteExecutor`, then if the statement changed the file (SQLite's `total_changes()` or `schema_version` moved, or a write keyword with no counter such as VACUUM or `PRAGMA x = y`), the main `.db` is pushed back once no transaction is open (a `BEGIN … COMMIT` pushes once, at the COMMIT). The result's `affectedRows` is not used: for a SELECT it is the row count to the device and stale `-wal`/`-shm` on device are deleted. Push uses `adb push /data/local/tmp/ + run-as cp` on Android (because `adb push` can't write directly into `/data/data/<pkg>/`) and `devicectl device copy to` on iOS — see `Backend.push` in `packages/app_data_explorer/lib/app_data_explorer.dart`.
- Concurrency caveat shown in the dialog as a banner: the file is a snapshot. If the device app writes between pull and push, those writes are lost; pushing while the app holds the DB open can corrupt it. Users are told to force-stop the app before editing.
- The executor reports `dialect == SqlDialect.sqlite` so `SchemaCatalog` reuses the sqlite branch. Capabilities: `sessionReadOnly: true`, `dml: true`, `transactions: false` (each push is an independent network round-trip, can't span a multi-statement TX), `cancelsRunningStatement: false`.
- macOS sandbox is **disabled** in `macos/Runner/{DebugProfile,Release}.entitlements` because `Process.run('adb', ...)` / `Process.run('xcrun', ...)` doesn't work inside the sandbox. Do not ship this build to the App Store.
- Android requirements: USB debugging on, target APK built debuggable (release/Play APKs give `run-as: package not debuggable`). iOS: paired device with developer mode.

## Cloud SQL backend (auto-launched Auth Proxy)

`packages/dbscope_postgres_plugin/lib/src/cloudsql/` is a connection kind (`kind == 'cloudsql'`, label "Cloud SQL (Postgres)") for GCP Cloud SQL Postgres instances that have no public IP. It is "a Postgres profile reached through a locally-launched Cloud SQL Auth Proxy" — so the regular profile fields carry the Postgres side (host is always `127.0.0.1`, port is the local proxy port), and `ConnectionProfile.extra` carries the proxy side via `CloudSqlConfig` (`instanceConnectionName` = `project:region:instance`, `gcpProject`, `instanceName`, `localPort`, `assignPublicIp`, optional `cloudSqlProxyPath`/`gcloudPath`). Registered from `platform_plugins_io.dart` (IO-only — it shells out to `cloud-sql-proxy` / `gcloud`).

- `CloudSqlKindPlugin.open` (`cloudsql_plugin.dart`): acquire the proxy, then reuse `PostgresKindPlugin.openConnection(...)` (the shared enum-codec discovery, extracted for this) against `127.0.0.1:localPort`, with a retry loop that tolerates the warm-up window of a freshly-assigned public IP but fails fast on auth errors. Wrapped in `CloudSqlExecutor` (extends `PostgresExecutor`, so `is PostgresExecutor` downcasts like `CopyTableJob` still work) which releases the proxy ref on `close()`.
- `CloudSqlProxyManager` (`cloudsql_proxy_manager.dart`): per-isolate, **reference-counted, one proxy per (instance, port)**. If something is already listening on the local port (e.g. `backend/scripts/remote/db_proxy.sh`), it is reused and never killed. Otherwise the manager optionally `gcloud sql instances patch --assign-ip`, spawns `cloud-sql-proxy`, and on the last release kills the proxy + `--no-assign-ip`. Binary resolution searches PATH plus Homebrew / gcloud-SDK dirs because GUI-launched apps get a minimal PATH. Needs the macOS sandbox off (already disabled, same as the sqflite plugin) and `gcloud auth login`.

## PGlite plugin (`packages/dbscope_pglite_plugin/`)

Opens a [PGlite](https://pglite.dev) database without a second SQL engine: dbscope starts PGlite in Node behind `@electric-sql/pglite-socket`, a Postgres-protocol server, and connects to it like any Postgres. `PgliteExecutor` extends `PostgresExecutor`, so the catalog, the grid, DML and the copy job all take the Postgres path. Registered from `platform_plugins_io.dart` only: the web build can't start Node, so the kind is absent there.

- **Profile.** `kind: 'pglite'`, and `extra` holds two plain strings: `source` (`directory` or `dump`) and `path` (`PgliteSource`). Nothing else, so a connection link or any other profile description carries it as is.
- **Sources.** A *data folder* is opened in place, and edits are written to it. A *dump* (the tarball PGlite's `dumpDataDir()` makes) is loaded into memory; edits stay there until File ▸ Save PGlite dump as…, which writes a new dump to a file the user picks (the dump itself is only replaced if the user picks it and confirms the save panel's replace prompt). While a dump has edits no save holds (the server compares the next transaction id with the one at load or the last save, so reads don't count), every close a person starts (Disconnect, Cancel, editing or removing the connection, re-importing it with other settings, quitting) asks first: Save…, Don't save or Cancel. A close nobody is there to ask about (a quick-connect renewal) is refused instead (`wouldLoseUnsavedWork`). That question is core's `HoldsUnsavedWork` (`lib/db/unsaved_work.dart`) and `mayCloseConnections` (`lib/connection/close_prompt.dart`), which any executor can implement. Save as works for a folder too, as an export. Before Node starts, the source's `PG_VERSION` (the folder's file, or the dump's top-level tar entry) picks the PGlite release: a PGlite database opens only in a PGlite on the same Postgres major.
- **How the JS side ships.** `js/pglite_server.mjs` plus, per supported Postgres major, a `js/pg<major>/package.json` and `package-lock.json` with exact versions (17: PGlite 0.4.6, 18: 0.5.17, 19: 0.6.0). They are Flutter assets of the package. On first use of a major, `PgliteRuntime` copies them into `<Application Support>/pglite/runtimes/pg<major>-<hash>/` and runs `npm ci --omit=dev --ignore-scripts` there (needs the internet once), in a staging folder renamed into place so another window never sees half an install. The hash covers the three files, so changing a pin installs afresh. Supporting another major is one more `js/pg<major>/` folder and an entry in `kSupportedPostgresMajors`.
- **Node.** `NodeTools.find` looks for `node` (20 or newer) and `npm` on the process PATH, the shell profile's PATH (`ShellEnv`), Homebrew, nvm and Volta. Missing or too old, the connect fails with a plain message naming what to install; nothing crashes.
- **The server process.** It binds the Postgres port and a small HTTP control port (dumps, health) to 127.0.0.1 on ports the OS picks, and every control request carries a random token. One server per source: in a window, `PgliteServers` shares it between connections by lease and stops it when the last one closes; across windows and dbscope processes, the script takes an exclusive lock file in `<Application Support>/pglite/locks/`, and a second starter that finds a live server reuses it (and never stops it, as with the Cloud SQL proxy). The process exits when its stdin closes, which happens when dbscope closes the connection, quits or crashes, so it can't be orphaned. It closes the database first, so a data folder is flushed.
- **Limits.** PGlite has one session. pglite-socket multiplexes connections onto it and runs one statement at a time, so session settings (`SET`, read-only mode) are shared by every connection to the same database, and a long statement makes the others wait. It ignores CancelRequest, so `PgliteExecutor` reports `cancelsRunningStatement: false` and Stop closes the connection. Every contrib extension PGlite ships (citext, pgcrypto, …) is loaded, so databases that use them open; other extensions (pgvector and the like) aren't.

## Hosted plugins (`packages/dbscope_hosted_plugins/`)

A hosted plugin adds connection kinds without shipping code: it is a JSON manifest that an ordinary API endpoint returns (for example `GET https://api.example.com/v1/dbscope-plugin`; no special hosting or `.well-known` path). The package is a normal `DbscopePlugin` (`HostedPluginsPlugin`): one path dependency and one `register` line in `main.dart`, and removing it follows "Removing a plugin". The core knows nothing about it; it only gained two generic hooks, `ConnectionKindRegistry.unregister` and `host.overlays`.

**Manifest, format 1.** Unknown fields are refused at every level, so a typo fails loudly instead of being ignored. Relative URLs resolve against the manifest's own URL, and every URL must be `https`.

```json
{
  "dbscopePluginFormat": 1,
  "id": "com.example.reports",
  "name": "Example Reports",
  "iconUrl": "icon.png",
  "publisher": "api.example.com",
  "connectionKinds": [
    {
      "id": "warehouse",
      "label": "Example warehouse",
      "signIn": {
        "authorizeUrl": "https://auth.example.net/authorize",
        "tokenUrl": "/v1/oauth/token",
        "clientId": "dbscope"
      },
      "queryUrl": "/v1/dbscope/query",
      "whoAmIUrl": "/v1/dbscope/me",
      "capabilitiesUrl": "/v1/dbscope/capabilities"
    }
  ]
}
```

- `dbscopePluginFormat` is the format version. A newer number is refused with "Update dbscope"; a breaking change to the format bumps it and keeps a parser for the old one.
- `publisher` must equal the host that served the manifest. It is the name the user is shown before adding, so it can't claim to be someone else. Other hosts the manifest points at are listed in the confirm dialog.
- `id` and each kind's `id` are short lowercase tokens. A kind registers as `hosted:<plugin id>/<kind id>`, which is what its saved profiles store, so it can't collide with a built-in kind.
- `whoAmIUrl` (answers `{"displayName": "…"}`) and `capabilitiesUrl` (answers `{"readOnly": true|false}`) are optional and are sent the bearer token. They feed "Signed in as …" and force the profile read-only.

**Sign-in.** OAuth 2.0 authorization code with PKCE (S256) and a one-time `state` (`SignInRequest`). The callback's `state` is checked before anything else in it is read. The code is exchanged at `tokenUrl` (form POST), which must answer a standard token response: `access_token`, `token_type` Bearer, a positive `expires_in`, optionally `refresh_token`. The redirect:

- **macOS:** a loopback server on `http://127.0.0.1:<random port>/callback` (RFC 8252), and the authorize URL opens in the user's browser. The publisher must allow any loopback port.
- **Web:** a popup opened inside the click; the redirect is the dbscope page's own URL, and dbscope reads the code from the popup once it is back on its origin. The token, "who am I" and capabilities endpoints need CORS for the dbscope origin.

The session (`HostedSession`: token, expiry, refresh token) is stored as the profile's password, so it lives in the keychain like every other secret and never in profile JSON. On connect, a session within a minute of expiry is refreshed; if that fails, a window shows "Sign in again" and a background open (the server's job connection) fails with a plain "sign in again" error.

**Queries.** `queryUrl` speaks the `dbscope_pg_proxy` WebSocket protocol (reusing `PgProxyExecutor`), opened with `{type: open, token}` instead of database credentials, because a browser can't set an `Authorization` header on a WebSocket. The server behind it decides what the token may read; dbscope's database-privilege checks then apply as on any Postgres connection.

**Adding, storing, removing.** File ▸ Add plugin from URL… takes an `https` URL, fetches it (no redirects, 256 KB cap, 15 s timeout), validates it, and shows the publisher, the kinds it adds and the other hosts before **Add plugin**. Installed manifests are saved in SharedPreferences (`hostedPlugins.installed`, beside dbscope's other settings) with the URL they came from, so their kinds register at startup without the network. Each is then re-fetched: a failure or a changed `id` keeps the saved copy and shows a banner naming the plugin. File ▸ Hosted plugins… lists them with their problems and a Remove button; removing unregisters the kinds, and saved connections of those kinds stay but can't connect until the plugin is added again.

**Limits.** Subwindows have no SharedPreferences, so hosted kinds connect from the main window only.

## Quick connect (`packages/dbscope_quick_connect/`)

Quick connect lets any tool hand dbscope a ready connection: one step, no form, no passphrase. The tool serves a **connection offer** (JSON) at an address; dbscope fetches it and opens it as a **session profile** (`ProfileLifetime.session`): in the picker for this run only, its secret held in memory, never written to disk or the keychain, and never the connection reopened at the next start. An offer is one-time by design: only the tool that served it can give a new secret, so a saved copy could only fail later. An offer describes a connection of **any kind dbscope has** (direct Postgres, Cloud SQL, pg-proxy, SQLite, a hosted plugin's kind), as the same fields a saved profile holds. The package is a normal `DbscopePlugin` (`QuickConnectPlugin`): it reaches kinds only through `ConnectionKindRegistry`, reads its launch address through `host.autoConnect`, and the core gained one generic hook for it, `ConnectionRegistry.isConnectedFor`.

**Three ways in.**

- *File ▸ Quick connect…*: one field, the address, and **Connect**. An address typed without a scheme is read as `http://`, so `127.0.0.1:53211/…` works as a tool prints it.
- **At launch**: a tool starts dbscope with `DBSCOPE_QUICK_CONNECT_URL=<address>` in its environment. Quick connect reads it through `host.autoConnect`, so it opens in place of the last-used connection; a launch that also sets `DBSCOPE_AUTO_*` is a conflict, and startup stops with a `StateError` naming both plugins. A launch failure shows in a banner, since nobody is waiting on a dialog.
- **A web link** (the web build): `https://dbscope-prod.web.app/#http://127.0.0.1:<port>/<secret>`. The fragment is never sent to a server. `web/index.html` takes it out of the address bar and the history entry before Flutter starts (so it never reaches a bookmark, a reload or Flutter's hash routing) and leaves it in `window.dbscopeLaunchFragment`; `main.dart` reads it once (`takeLaunchLinkFragment`) into the `AppLaunch` every `host.autoConnect` reader gets. Quick connect accepts only `http://127.0.0.1` or `http://localhost` there (`parseLaunchLinkAddress`): anyone can send a link, so a link must never point dbscope at a server of the sender's choosing. Anything else is refused in the banner and nothing is fetched. The tool serving the offer must answer CORS for the page's origin (only that origin), and the browser must let an https page reach `http://127.0.0.1`: Chrome asks the person once for local network access.

**Offer, format 1.** Unknown fields are refused at every level, so a typo fails loudly.

```json
{
  "dbscopeQuickConnectFormat": 1,
  "connection": {
    "kind": "pg_proxy",
    "name": "Example (read-only)",
    "readOnly": true,
    "extra": { "proxyUrl": "wss://api.example.com/v1/query", "signIn": "accessToken" }
  },
  "secret": "<the password or access token>",
  "expiresAt": "2026-12-09T13:00:00Z"
}
```

- `connection` holds a saved profile's own fields (`ConnectionProfile.toJson`): `kind`, `name` and `readOnly` are required; `host`, `port`, `database`, `username`, `sslMode` and `extra` (the kind's own settings) are optional and default as a profile's do. The id and the user's own settings (tenant filter, table overrides, metadata) are not offered. `kind` must be a kind this dbscope has registered, or the offer is refused naming it.
- `secret` (optional) becomes the profile's password, held in memory for this run only (never the keychain). `readOnly` is the producer's to set; the user can still switch it, and the database's own privileges decide either way.
- `expiresAt` (optional, UTC) is when the secret stops working. An expired offer is refused.
- The saved profile's id is derived from where the connection goes (kind, host, port, database, user, `extra`), not its name, secret or read-only flag, so the same connection offered again updates one saved entry.
- **A refusal** is any answer but 200; send `{"error": "<one plain sentence>"}` and dbscope shows it as the provider's words: "The connection's provider refused: <sentence>" (a missing permission, say). Otherwise it shows the HTTP status. dbscope adds no advice of its own: only the provider knows what fixes it.

**Renewal.** While a connection from an offer with `expiresAt` is open, dbscope fetches **the same address** again a minute before the expiry (half the secret's lifetime when that is shorter), saves the new secret and reopens the connection with it, without changing the active connection. A connection the user closed is not renewed. A fetch that fails, or an offer that now describes a different connection, shows a banner; the connection keeps working until its secret runs out. dbscope remembers the address only in memory, for this run: a renewal works only while the tool that served it keeps serving it, so a tool controls a session's length by how long it serves.

**Where an offer may come from, and secrets.** The address must be `https`, or plain `http` on this computer (`127.0.0.1`, `::1`, `localhost`), where nothing crosses a network. The fetch follows no redirects, caps the answer at 64 KB and waits up to 3 minutes (a tool may ask its user to confirm first). An address's path is meant to carry a secret, so dbscope never shows or logs the whole address, only its host and port.

**Producing an offer (another tool).** Serve the offer JSON with `GET` at an address only the intended dbscope learns: for a tool on the same machine, a server bound to `127.0.0.1` on a random port, with a long random secret in the path. Hand the address over in `DBSCOPE_QUICK_CONNECT_URL` when you launch dbscope (an environment variable, never an argument: other programs can read a process's arguments), or print it for the user to paste. Answer each fetch with a fresh secret if yours expire, and stop serving when your tool exits. Refuse a fetch with `{"error": …}` rather than a bare status, so the user reads why. A server that holds its own database login can offer a pg-proxy connection with `signIn: accessToken` and its access token as the secret.

**pg-proxy with an access token.** A `pg_proxy` profile's `extra.signIn` says how it opens: absent or `databaseLogin` sends the database login (`{type: open, host, …}`) for the proxy binary; `accessToken` sends `{type: open, token}` with the profile's password as the token, for a server that holds its own database login (wire in `packages/dbscope_pg_proxy/README.md`). The connection dialog's "Sign in with" sets it.

## Portable connection links (`.dbscopeconn`)

Normally profile JSON omits the password (it lives in the OS keychain, keyed by profile id). A **connection link** (`lib/connection/connection_link.dart`) is the portable alternative: a single self-contained file that carries the whole profile *plus* the password, AES-GCM-256 encrypted under a passphrase (PBKDF2-HMAC-SHA256, 210k iterations; via `package:cryptography`). Loading it decrypts and connects with no keychain dependency, so a link works on any machine. `ConnectionLinkFlow` (`connection_link_flow.dart`) drives import/export from the File / Connection menus (import tries the `DBSCOPE_CONN_PASSPHRASE` env var before prompting — resolved through `ShellEnv`, see "Shell environment" below, so exporting it in `~/.zshenv` is enough). `packages/dbscope_postgres_plugin/tool/make_connection_link.dart` generates a link from the CLI (secret via `DB_PASSWORD` / `LINK_PASSPHRASE` env). Round-trip + tamper contract is pinned by `test/connection_link_test.dart`.

## Command-line auto-connect (`DBSCOPE_AUTO_*`)

A connection link still needs one GUI step (File ▸ Import) and a passphrase. `autoConnectProfileFromEnv(env)` (`packages/dbscope_postgres_plugin/lib/src/cli_auto_connect.dart`, registered through `host.autoConnect`) skips that entirely: `main.dart`'s host-window startup asks `AutoConnectRegistry` before the normal "restore last connection" path, and if `DBSCOPE_AUTO_HOST` is set in the process environment, it builds a `ConnectionProfile` (plain Postgres, or `kind: cloudsql` when `DBSCOPE_AUTO_CLOUDSQL_INSTANCE` is also set) and calls `ConnectionRegistry.connectProfile` on it — no file, no encryption, no prompt. The profile's id is a UUID v5 derived from `host:port:database:username`, so re-launching with the same env updates the same saved profile instead of growing the picker. The consuming side is a project's own start script, which sets the env vars per environment (for example local trust auth, or Cloud SQL credentials read from Terraform) and runs `flutter run -d macos`.

## Shell environment (File ▸ Environment…)

**`Platform.environment` is not the environment on desktop.** An app launched from Finder — or from an IDE, or by `flutter run` — inherits launchd's minimal environment, so every `export FOO=bar` in the user's shell profile is invisible to it. A user whose `~/.zshenv` exports `GEMINI_API_KEY` would watch the AI features claim no key is configured.

`ShellEnv` (`lib/util/shell_env.dart`, conditional-export io/web) closes that gap. It reads one shell profile file at startup (`main.dart`, right after `AppState.loadPersisted()`, so the configured path is known) and caches it, so lookups stay synchronous. **`Platform.environment` still wins**; the file only fills gaps. An empty value counts as absent on both sides.

- Default file is `~/.zshenv` — the one zsh file *every* shell sources, login or not, which is why it's where machine-wide exports belong. Null on Windows (no convention to guess at), so the feature is inert there until a path is set. The user overrides the path in File ▸ Environment…; it persists in `UiPrefs.envFilePath`.
- `parseShellEnv` is **not a shell**. It reads `export NAME=value` / `NAME=value` lines plus `source` / `.` includes, and ignores everything else (conditionals, function bodies, command calls) rather than guess. Quotes, `#` comments, and `$NAME` / `${NAME}` expansion follow shell rules; single quotes are literal. Contract pinned by `test/shell_env_test.dart` — read it before touching the parser.
- **Never surface a value in the UI.** The Environment dialog lists variable *names* only; the values are API keys and passphrases, and a screenshot of that dialog has to be safe to paste in a bug report.
- Consumers: `envValue()` in `lib/util/portable_io.dart` (so the `DBSCOPE_CONN_PASSPHRASE` import path gets it for free), `AiKeyResolver` (`lib/ai/ai_key_resolver.dart` — keychain first, then `OPENAI_API_KEY` / `ANTHROPIC_API_KEY` / `GEMINI_API_KEY`), and `CloudSqlProxyManager._resolveBinary`. **`PATH` is the one key read via `fileValue` rather than `value`** — the launchd PATH is real, it just lacks whatever the profile prepends, so the two are merged instead of one winning.
- A missing or malformed file is never fatal: `load` records `ShellEnvStatus` + an error string and degrades to "process environment only". The dialog is where that shows up.

## Pluggable tabs (TabKind / TabKindRegistry)

Tab kinds follow the same plugin pattern as connection kinds. Every tab kind owns a `TabKind` constant (`lib/tabs/tab_kind.dart`) that bundles:

- a stable string `id` (persisted in the open-tabs JSON)
- the concrete `TabModel` subclass it owns
- an `IconData` for the tab strip
- a `buildView(tab)` builder
- optional `serialize` / `deserialize` (skip for transient kinds like Job/Json)
- optional `isRunning(tab)` predicate (drives the footer Cancel button)
- optional `footerSummary(tab)` for the bottom-of-window status

Each tab feature folder co-locates its three pieces:

```
lib/table/
  table_tab.dart        # model
  table_tab_view.dart   # UI
  table_tab_kind.dart   # the TabKind constant
```

Same layout for `lib/query/`, `lib/ai/`, `lib/navigator/`, `lib/linked/`, `lib/inspector/json_*`, `lib/shell/jobs/`. Kinds register from `main.dart` (one `r.register(...)` line each), so adding a tab type touches **one new folder + one line in main.dart**. No switch statements anywhere — `_MainArea` (`app.dart`), `restorePersistedTabs` (`app_state.dart`), `_iconFor` (`tab_strip.dart`), and the footer summary all go through `TabKindRegistry.instance.lookupForTab(tab)`.

`AppState` is still a singleton `ChangeNotifier` that owns the tab list, active tab, sidebar layout, and theme. Tab persistence is opt-in: only the host window calls `enableTabPersistence`; sub-windows would otherwise clobber the host's saved list (SharedPreferences is process-wide).

## Commands, menus and shortcuts (key_flow)

Every app-level action is a `KeyCommand` in one [key_flow](https://pub.dev/packages/key_flow) tree, and that tree is at once the menu bar (native on macOS, drawn in the window elsewhere), the keyboard shortcuts, the ⌘K palette, the `?` shortcut sheet, ⌘J jump mode, and the tools the AI agent can call. Adding a command is one edit and it shows up everywhere.

- **Where:** `buildAppCommands` (`lib/shell/app_commands.dart`) returns the top-level menus (`AppMenu`: File, View, Connection, AI, Help) as `KeyGroup(inMenuBar: true)`. `AppKeyFlow` (`lib/shell/app_key_flow.dart`) mounts `KeyFlow` + `KeyFlowMenuBar` in `MaterialApp.builder`, so the commands cover every route and dialog, and rebuilds them on `shellListenable` so labels, `enabled` and `checked` follow live state.
- **Dialogs:** `KeyFlow` sits above the Navigator, so a command's `onRun` context can't open a dialog. Use `appContext()` (`lib/shell/command_registry.dart`), which reads `appNavigatorKey` (passed to `MaterialApp.navigatorKey`).
- **Plugins** register a `CommandContribution(menu: AppMenu.file.label | <new label>, build: () => [...])` through `host.commands`. Contributed commands follow the menu's built-ins after a divider; a new label becomes a new top-level menu.
- **Areas:** the sidebar and the open tab are `KeyFlowScope(region: ...)`s in `app.dart`; F6 moves between them, and a scope can add commands that apply only while the focus is inside it.
- **User keys:** key_flow's `keyOverrides` are saved in `UiPrefs.keyOverrides`.
- **Agent gate:** a command the agent must not run (exports a secret, changes settings or the connection, opens a file picker) carries `hiddenFrom: {KeySurface.agents}` (`_peopleOnly` in `app_commands.dart`). Check new commands against that list. A command with only `onInput` (like `view.open_table`) is for the agent alone and is hidden from people.
- `lib/code/code_editor_subwindow.dart` is its own `MaterialApp` with no key_flow root.

## Accessibility for screen readers and agents

Agents such as apprentice drive dbscope from outside through the macOS accessibility tree: they list named buttons and fields, click them with the real cursor and use `menu "File > …"` on the native menu bar. Flutter on macOS gets in the way three times, and each has one fix:

- **The tree is off.** Flutter builds it only once the app is told a screen reader started, and agents don't send that to a native app. `macos/Runner/MainFlutterWindow.swift` posts it at launch and again for each window `desktop_multi_window` opens (each runs its own engine).
- **Tooltips are dropped.** A control's tooltip never reaches macOS, so an icon-only `IconButton` is a button with no name. Give its `Icon` a `semanticLabel` with the tooltip's text.
- **Text-field labels are dropped.** Wrap a field in `FieldName('Host', child: ...)` (`packages/widgets/lib/src/field_name.dart`), which adds the name as a text node over the field on macOS only.

A `GestureDetector` or `InkWell` alone is not a button to these tools. Wrap a custom click target in `Semantics(container: true, button: true, ...)`, with `enabled`, `selected` or `toggled` where it has that state; the shared `AppButton`, `AppToggleButton`, `AppTabBar` and `InstantDropdown` already do. Contract: `test/agent_accessibility_test.dart`.

## Sidebar actions

- **Sidebar table-row context menu**: built-in actions are registered from `lib/shell/sidebar_table_actions_default.dart` via `SidebarTableActionRegistry` (`lib/shell/sidebar_table_actions.dart`). Plugins / new features add their own `SidebarTableAction` with no edit to the sidebar widget itself. Each action has an optional `visibleWhen(ctx)` predicate so backend capability gating (e.g. hide soft-delete on read-only backends) doesn't have to live in the sidebar widget.

## Big-feature view files use `part` libraries

A few view files own enough widgets that putting them all in one file makes navigation painful. Those use Dart `part` libraries so the private `_Foo` classes can move into focused files without becoming public:

- `lib/linked/linked_view.dart` — host file declares `library;` and `part 'parts/canvas.dart'` etc. The parts (`canvas.dart`, `edge_painter.dart`, `node_shell.dart`, `node_widgets.dart`, `row_picker_panel.dart`, `table_picker_dialog.dart`) start with `part of '../linked_view.dart';` and share the host's imports.
- `lib/navigator/navigator_view.dart` — host + `parts/{table_list_column,row_list_column,row_detail_column}.dart`.
- `lib/shell/sidebar.dart` — host + `parts/{connection_picker,table_row}.dart`.

Adding a widget to one of these: edit the relevant part file. The host file holds the public entry-point widget + its State.

## Shared State boilerplate (mixins)

Two mixins under `lib/util/` cover the repetitive State plumbing:

- `HoverStateMixin` (`hover_state_mixin.dart`) replaces every `bool _hovered` + `onEnter`/`onExit` triple. Use `isHovered` to read and `setHovered(bool)` to write. Used by `_TabState`, `_CloseDotState`, `_NewTabButtonState`.
- `ListenableStateMixin` (`listenable_state_mixin.dart`) replaces the `singleton.addListener(_onChange)` / `removeListener` / `setState(() {})` triple. Override `listenables` to return the set you want to subscribe to. Used by `_NamedQueryViewState` and `_DashboardViewState`. Don't use it when the callback needs custom logic; use a manual `addListener` there. The sidebar is the example: it listens to `AppState` by hand and rebuilds only when the selected table changes, since rebuilding the whole table list on every notify was wasted work.

## Tabs & UI shell legacy

`AppState.notifyChange()` is called from view widgets that mutate fields directly on the tab model — there's no separate per-tab notifier. This is intentional; don't introduce one.

Themes and reusable widgets live in `packages/widgets/` (Dart package name `widgets`, depended on via `path:`). Three palettes (`win95Palette`, `vsCodeDarkPalette`, and `vsCodeOrangePalette`, the default theme: Dark Modern with the logo's orange as accent) implement the shared `AppPalette` `ThemeExtension`; widgets read role-based fields via `AppPalette.of(context)` and shape-adapt via `ChromeKind` (`bevel` vs `flat`). Anything outside the package imports from a single barrel: `import 'package:widgets/widgets.dart';`. Menus must answer at once: pass `kInstantPopUp` (`packages/widgets/lib/src/context_menu.dart`) as `popUpAnimationStyle` to every `showMenu` and `PopupMenuButton`, and use `InstantDropdown` rather than `DropdownButton`, whose menu always takes 300 ms to open. The themes use `NoSplash` for the same reason. The package ships the bundled MS Sans Serif TTF under `lib/assets/fonts/` so it works standalone in any consumer project. Typed-cell colors are driven by the `type*` roles on `AppPalette` (e.g. `typeString`, `typeNumber`, `typeJson`, `typeNull`); the PG-type → role mapping lives in `lib/grid/typed_value_text.dart`.

## The grid and pagination

The grid is a hand-rolled `ListView.builder` widget (`lib/grid/data_grid.dart` and `lib/grid/internal/`) — it replaced `pluto_grid` because pluto couldn't host the shared `ColumnInput` editor, drag-range selection, or TSV copy without major workarounds. Everything that matters about scaling lives in `DataGrid` / `DataGridController`:

- The controller exposes `replaceAll` / `appendRows` / `removeFirstRows` / `removeRowAt` / `prependRow` / `updateCell`. **When a controller is attached, the grid ignores `widget.data` identity changes** — all updates must go through the controller. `QueryTabView` doesn't attach one and keeps reactive behavior; `TableTabView` does.
- The grid keeps **its own copy** of the row list (the row lists inside are shared). `TableTabView` mutates its tab buffer *and* forwards the same delta to the controller, which is only correct because the two outer lists are separate. Pinned by `test/grid_row_ownership_test.dart`. Selection and in-progress edits follow their row across `removeRowAt` / `removeFirstRows` / `prependRow` (`GridModel.rowsRemoved` / `rowsInserted`), and are dropped when their row is removed.
- The app-side wrapper (`lib/grid/data_grid.dart`) converts `widget.data` once per object. A fresh `GridData` on every build looks like new data to a controller-less grid, which then resets column widths and selection.
- `TableTabView` enforces a 50 000-row in-memory window with 5 000-row trim chunks (`_maxBufferedRows`, `_trimChunk`) to make billion-row tables work. Trade-off: scrollback past the window loses rows (use Refresh); changing these numbers shifts the memory-vs-scrollback balance. `removeFirstRows` compensates the scroll offset (`jumpTo(prev - removed * _kRowHeight)`) so the viewport stays put when the top is trimmed.
- Pagination is keyset, not OFFSET, except for a table with no primary key: it has no cursor to seek by, so `KeysetPager` pages it by OFFSET, and when sorted also orders by its other sortable, unmasked columns so tied rows can't move between pages. Left unsorted it stays unordered, because sorting would make opening a huge table a full scan per page. `KeysetPager` (`lib/query/pager.dart`) builds `(sort_col, pk_cols...) > ($lastSort, $lastPk...)` cursors. A nullable sort column splits the cursor into its NULL and non-NULL runs (Postgres sorts NULLs last in ASC, SQLite first), because a tuple compare against NULL matches nothing. The ORDER BY stays plain so an index still serves it. The optional `baseWhere`/`baseWhereParams` slot is how the Navigator threads inbound-FK and regex filters through the same pager.
- Query tabs cap at 10 000 rows (no pagination). This is deliberate, and the cap is enforced by the backend, not by trimming a result already in memory. See "Stopping statements and capping rows".
- Cancellation: `CancelToken` (`lib/query/cancel_token.dart`) lives on the `TabModel`. The Stop button cancels all running tabs. It only closes the connection (`ConnectionRegistry.killConnection`) when the backend can't stop a running statement, a running tab has no token, or the tab is still running when Stop is pressed again (`AppState.cancelAll`).

Grid view modes (`enum GridViewMode { table, typed }`, in `lib/grid/grid_data.dart`) are passed through to `GridCell`, which uses the mode to flag `CellValueDisplay`'s `colored` / `detectUrl` knobs (`lib/grid/internal/grid_cell.dart`). To add a mode that just tweaks cell rendering, add an enum value and branch in `GridCell`; for a mode that swaps the whole grid (card / gallery view), branch one level up in `TableTabView`. Tab models already persist `viewMode`.

## Stopping statements and capping rows

`packages/dbscope_pg_core/` (`PgSession`, `PgValueText`, `pgGeometryText`) is shared by `PostgresExecutor` and the web proxy, so both stop statements, cap rows and show values the same way. Cloud SQL inherits it through `PostgresExecutor`. `test/pg_cap_and_cancel_live_test.dart` pins all of this against a real server, directly and through the proxy (skipped unless `DBSCOPE_LIVE_PG` is set).

- **Stopping.** A fired `CancelToken` sends the protocol's CancelRequest through the driver's `cancelPendingStatement`, so the connection and any open transaction survive. It needs no second login and works through PgBouncer. The method is `@internal` to `package:postgres` and 3.6.0 moved it, which is why `dbscope_pg_core` caps the version; the typed import turns a driver change into a compile error. A CancelRequest stops whatever is running on the server, so `PgSession` holds one back until its statement reaches the front of the driver's queue, and repeats it each second because one that lands between statements does nothing.
- **Capping.** `QueryRunner` picks a `RowCapMode`. A plain read (`isPlainRead`) becomes `SELECT * FROM (<sql>) LIMIT n+1`, so the server never produces more than the limit. Anything that may write uses `readAndDrop`: it has to finish, so the extra rows are read and dropped. On SQLite the executor steps the statement by hand instead.
- **Two tempting alternatives are wrong.** Cancelling once enough rows have arrived doesn't work: while a socket always has data ready, a Dart isolate gets no turn for timers or new sockets, so the cancel connection never opens and a huge result freezes the UI. That flood is also why `readAndDrop` on a very large `RETURNING` can't be interrupted. A cursor needs a transaction, and the connection is shared by every tab: another tab's `BEGIN` is a no-op inside that transaction, so its COMMIT would commit that tab's work. Don't open a transaction on the shared connection behind the user's back.
- **A function called by a capped read can write.** `isPlainRead` can't see that. `SELECT archive(id) FROM big` past the limit commits the writes for the rows it reached and no others.
- **The proxy runs statements concurrently,** so its read loop stays free to receive `cancel` (Postgres still runs them in order). That exposes a vanished client's socket errors on futures nobody awaits, so each session runs in `runZonedGuarded`: one client's reset must not kill the process.

## Navigator (Miller-column explorer)

`NavigatorTab` is a path of `NavStep`s rendered as horizontally-stacking columns à la Finder. `RowListStep` lazy-paginates via `KeysetPager` fetching **PK columns only** (cheap on huge tables); `RowDetailStep` shows one row with FK chips and inbound-relation rows, delegating field rendering to the shared `PropertyInspector` (`lib/inspector/property_inspector.dart`, also used by the table view's right-side panel). `pushFrom(i, step)` is canonical Miller behavior (truncate-and-append). The sidebar is the implicit column 0 — a `TableListStep` class exists but is never constructed in production. The regex filter and inbound-FK filter are threaded into `KeysetPager` via its `baseWhere` / `baseWhereParams` slot, so they compose with the keyset cursor rather than bypassing it.

## Linked view (FK graph canvas)

`LinkedTab` (`lib/linked/`) is the third row-explorer alongside `TableTab` and `NavigatorTab`. The canvas is a `Stack` of free-floating, drag-by-header nodes connected by bezier edges; each node is either a `LinkedRowNode` (single row → `PropertyInspector`) or a `LinkedListNode` (paginated `KeysetPager` rows the user clicks to promote into row nodes). Outbound FK clicks in the inspector spawn row nodes; inbound clicks spawn list nodes filtered by the inbound FK (same `InboundFilter` the navigator uses). The cached `foreignKeys` list is loaded once per tab. Nodes are a fixed `_kNodeWidth × _kNodeHeight` so the edge painter can anchor connectors to rim midpoints without measuring widget sizes — a clean shape but it constrains body content. Background-pan lives as a `Positioned.fill` at the bottom of the stack so node hit-tests preempt it (otherwise horizontal drags inside an inspector field would pan the canvas instead of selecting text). Cards never overlap: whenever a card appears, changes size (width auto-fit, columns loading, a manual resize) or is dropped after a drag, the canvas runs `cascadeSeparate` from `package:schema_viewer` with that card pinned, the same pass the Schema viewer runs on expand and drag. Seed entry points: sidebar context menu → "Open as Linked" (sets `seedSchema`/`seedTable`, bootstraps a list node on first build), or empty `LinkedTab` + "Add table" header button.

Row cards are rendered via the shared `SchemaCard` widget (see "Schema viewer"), with `SchemaFieldSpec.valueDisplay` populated from the loaded `row` map — so a Linked row card shows live data values instead of column type labels once the row loads. Edge styling (gradient stroke + two animated chevrons per edge, 3.5s cycle) is identical to the Schema viewer's `_EdgePainter` so the two views feel like one product.

## Schema viewer (`View → Schema`)

The diagram primitives live in **`packages/schema_viewer/`** as a backend-agnostic Flutter package. The host app supplies `SchemaNodeData` + `SchemaEdgeData` and the package handles layout, rendering, pan/zoom/drag, click-to-isolate, and edge animation. Exports: `SchemaCanvas`, `SchemaCard`, `SchemaEdgePainter`, `layoutSchemaNodes`, `cascadeSeparate`, `colorForTable` / `buildTableColorMap` / `kRelationshipPalette` (the relationship-gutter palette), `colorForType` / `classifyTypeName`, and the dimension constants. The package has zero dbscope-specific imports — drop it into any Flutter app that has tables and FKs.

`SchemaTab` (`lib/schema/`) is the host-side glue: it loads the catalog (schemas → tables → columns + the global FK list) via `SchemaCatalog`, maps the result onto the package's data types, runs the layout, and renders `SchemaCanvas`. Layout modes: LR (default) and TB. The Sugiyama-style ranked layout is in `packages/schema_viewer/lib/src/schema_layout.dart` — not full dagre, but close enough for typical schemas (60+ tables) and zero external deps.

Card states: idle, `isSelected` (2-px primary outline, deeper shadow), `isHighlighted` (neighbour in the same FK component as the selection), dimmed (anything else, 35% opacity, when something is selected). Selecting any card isolates its 1-hop FK neighbourhood; clicking the background clears the selection. Header affordances: `onActivate` (drill-in action — the Schema tab wires it to open a `TableTab`; the Linked view wires it to open the row's table in a fresh tab), `onToggleCompact` (PK/FK-only filter — both hosts wire this). Edges are gradient bezier strokes with two chevrons animating along the path (a 6 s cycle here, 3.5 s in the Linked view). A single `Ticker` per canvas advances a `ValueNotifier` that the edge painter repaints from, inside its own `RepaintBoundary`. The animation runs every frame for the life of the canvas, so it must never call `setState`: that rebuilt every card on every frame and starved drags and clicks across the whole window.

Entry point: `View → Schema` (Cmd-D) in `app_commands.dart`; that method focuses the existing `SchemaTab` for the active connection if one is open, otherwise creates a fresh one. The tab kind is registered through `BuiltinPlugin` alongside the other built-ins.

The palette previously living at `lib/shell/relationship_gutter.dart` (`colorForTable`, `colorIndexForTable`, `buildTableColorMap`, `kRelationshipPalette`) was moved into `package:schema_viewer/schema_viewer.dart`; `relationship_gutter.dart` re-exports them so existing import sites (sidebar, etc.) keep working unchanged.

## Schema metadata (`lib/meta/`)

User-facing reference: README "Schema metadata". The shape of the code:

- **Pure core, no Flutter**: `selector.dart` (grammar + specificity), `meta_models.dart` (rows, kinds, typed specs, roles/grants, `mergeMetaSources`), `meta_parse.dart` (tolerant: bad rows become `MetaProblem`s, never exceptions), `meta_index.dart` (`MetaIndex` — the only place the merge/specificity rules live), `access_policy.dart` (`AccessPolicy.resolve`), `action_binding.dart` (`@name` binding + scanner), `chart_sql.dart`, `enforcement_sql.dart`, `value_format.dart`. Each has a `test/meta_*_test.dart` that opens with its contract.
- **Sources** (`meta_sources.dart`): `NativeCommentSource` (COMMENT ON on schemas, relations, columns, types), `DbTableSource` (three outcomes — absent / loaded / **unreadable, which fails closed**), `FileSource` (YAML/JSON with includes), `ProfileOverrideSource`. `native_facts.dart` reads constraints/indexes/triggers/policies live for the About dialogs.
- **`MetadataCache`** (per window, per profile, like `DbmlCache`): loaded by `ConnectionRegistry._connect` *before* the connection is marked connected (so hidden tables never flash), reloaded via `reloadMetadata` and broadcast to other windows on the bus (`bus.publish` → `meta.changed:<id>`; BusService wildcards only match `.*`, so windows subscribe to `meta.*`). It maps executor → profile with an Expando so code holding only a `DbExecutor` finds the policy.
- **The choke points** — keep them the only ones: `SchemaCatalog` (default constructor filters through the policy, adds virtual FKs; `SchemaCatalog.unfiltered` for DML/internals), `KeysetPager` (masked → `NULL AS col`, PK fetched then masked; `explicitColumns` when access control is active), `buildEditPolicies` (`lib/db/edit_policies.dart` — every EditPolicy list), `loadRowByPk`, `applyColumnAccess` for query results. A new `SELECT *`, a new `EditPolicy(` construction or a new AI egress path bypasses access control — route it through these.
- **Metadata SQL is untrusted code**: `MetaTrust` (`ui/action_trust.dart`) pins a SHA-256 per scope (read / exec) in SharedPreferences (machine-local on purpose); `executeReadOnly` fences reads in `BEGIN TRANSACTION READ ONLY` (Postgres) / `PRAGMA query_only` (local SQLite). Its `timeout` is `SET LOCAL statement_timeout` on Postgres and, on SQLite (local and on-device), a `sqlite3_progress_handler` deadline (`packages/dbscope_sqlite_plugin/lib/src/sqlite_progress.dart`, via `StatementTimeoutCapable`), since package:sqlite3 runs statements synchronously and has no interrupt. Backends without transactions (pg-proxy, on-device sqflite) can't be fenced.
- **UI**: `meta_plugin.dart` registers the named-query and dashboard tab kinds, the Metadata menu (fixed labels — menus are built once, everything decides at click time) and a sidebar action provider. `ui/meta_menu.dart` builds every right-click's metadata entries from one `MetaClickContext`.
- `tool/meta_to_sql.dart` reuses `MetaWriter` through a recording executor, so the CLI and the app write identical SQL. `test/meta_live_pg_test.dart` runs every query/check/chart/action of a real database's metadata (skipped unless `DBSCOPE_LIVE_PG` is set).
- Gotcha that cost a hang: `future.whenComplete(() => map.remove(key))` returns the removed future, and `whenComplete` waits on it — a load that waits on itself. Use a block body.

## Reference pickers (foreign-key choices)

Editing a cell that names a row of another table offers that table's rows, in a popover under the cell. Link tables, the row dialog and the inspector don't use it yet (TODO.md).

- **Which columns** (`lib/catalog/column_reference.dart`, `resolveColumnReferences`): a single-column foreign key is a single choice. An array column is a multi choice when a metadata `link` row (`to: schema.table.column`) targets it: Postgres has no foreign keys on array elements, the `link` kind already exists, `listForeignKeys` already turns it into a virtual FK, and the array type is what makes it multi. No new comment convention. Composite FKs, hidden columns and a column with links to two different targets get no picker.
- **Link tables** (`lib/catalog/link_table.dart`): a primary key of exactly two single-column FKs, with every other column filling itself in, reads as a multi choice on the parent row (add = insert a link row, remove = delete it). A link table with a required column of its own is not one: a tick can't fill that column in.
- **Label**: the target's metadata `display.rowLabel`, else its first visible, unmasked text column named `name` / `title` / `label` / `key` (never the key itself), else the key alone.
- **Choices** (`lib/query/reference_choices.dart`): `KeysetPager` on the key column, 50 a page, searched with `ILIKE` / `LIKE … ESCAPE '\'` on the key and the unmasked label columns, through `composeBaseWhere` (tenant filter; soft-deleted rows left out of the list but still found by `lookup`, so a cell naming one keeps its label). A masked or hidden key column, or a key type whose Dart text isn't the database's (`isPickableKeyType`), gives no picker.
- **Writes** (`lib/db/reference_selection.dart`): `NoReference` (NULL, only for a nullable column; for an array it is not the empty array), `OneReference`, `ManyReferences` (sent as an array literal, `lib/db/pg_array_literal.dart`). Each is a raw value for `CellEditor.updateCell`, so the usual UPDATE, its optimistic-concurrency guard and the database's own constraints and privileges decide. dbscope's Postgres executor reads arrays back as their text, which `ReferenceSelection.fromCell` decodes.

- **The popover** (`lib/grid/reference/`): double-click or Enter on an editable reference cell. `data_grid`'s `CellDialogRequest` carries the cell's global rect; `EditPolicyCellEditor` opens `openReferencePicker` and returns null, because the picker writes by itself through the tab's `_writeCell`, whose `CellWriteOutcome` (saved / not allowed / refused by the database / stale) it shows in place: a refusal keeps it open with the reason. Search at the top, "None (empty)" when the column is nullable, then pages of choices read as the list scrolls. A single choice saves on pick; a multi choice ticks, pins the keys chosen at open at the top, and saves with Save (or Cmd/Ctrl+Enter); Clear writes `{}`. Up/Down move, Enter picks, Escape closes writing nothing. Behaviour lives in `ReferencePickerModel`, layout in `ReferencePicker`.
- **Cell labels** (`ReferenceColumns`): each reference cell shows its row's label, muted, after the key, on every connection (a read-only one shows the label and no picker). Labels are looked up only for cells drawn, batched per column after the frame (`lookup`, at most 500 keys a query), and the picker's pages fill them too.

## Database privileges (any Postgres connection)

Schema metadata is dbscope's own access layer; the database login's privileges are Postgres's. Both apply, on every Postgres-speaking connection (direct, Cloud SQL, pg-proxy, hosted plugins), so a least-privileged login gets a clear read-only view instead of "permission denied" errors.

- **Hidden, not greyed.** `SchemaCatalog.listTables` keeps only tables where `has_table_privilege(…, 'SELECT')` is true, the same way metadata access control hides a table at `none`. Every view that lists tables reads the catalog, so the sidebar, Schema view, Navigator, DBML export and AI context agree.
- **Read-only with a reason.** `SchemaCatalog.tablePrivileges` (`lib/catalog/table_privileges.dart`) reads SELECT / INSERT / UPDATE / DELETE when a table, Navigator step or Linked card loads, and is passed into the two choke points: `buildEditPolicies` (no UPDATE → every column read-only, `readOnlyReason` says why) and `writeRulesFor` (no INSERT / no DELETE → `whyNoInsert` / `whyNoDelete`; a soft delete is an UPDATE, so it needs UPDATE). The table grid shows `TablePrivileges.notice` as a banner and disables Insert.
- SQLite has no privileges: `tablePrivileges` answers `TablePrivileges.all` without a query.
- Column-level grants are not read: a table needs table-level SELECT to be listed.

## AI features (ai_broker)

Providers come from [ai_broker](https://pub.dev/packages/ai_broker). Every AI feature resolves the configured provider, key and model through `AiTarget.resolve` (`lib/ai/ai_target.dart`), so they all fail with the same messages.

- **Keys:** `AiKeyResolver` reads the keychain first, then the vendor's env var through ai_broker's `EnvKeyResolver` with `ShellEnv` as its lookup (see "Shell environment").
- **Custom endpoint:** `AiSettings.customBaseUrl` registers an `OpenAiCompatibleBroker` under id `openai_compatible` (`lib/ai/custom_endpoint.dart`). `AiSettingsStore.load`/`save` keep the registry in step. It needs no key; a keyless call sends the placeholder `no-key`, because brokers skip a request with an empty key.
- **Structured output:** the SQL assistant asks for `{"sql", "clarify"}` (`sqlReplySchema`, parsed by `parseSqlReply`) and the regex inferrer for `{"column"}`, through `ChatRequest.jsonSchema`. DeepSeek and custom endpoints only get JSON mode, so the parsers still tolerate a code fence.
- **Cancellation:** Stop completes the tab's `CancelToken`, whose `whenCancelled` is the request's `abortTrigger`; ai_broker closes the connection and throws `AiAbortedException` (an `AiBrokerException`, so catch it first).
- **The agent** (`lib/agent/`): an `AgentTab` holds an `AgentSession`, a tool-calling loop capped at `kAgentMaxTurns` turns. `sendToAgent` (`agent_runner.dart`) gives it the database tools (`database_tools.dart`) and the app's key_flow commands (`app_command_tools.dart`). It needs the `ai` capability, and `query` for the query tools. Database tools go through the policy-filtered `SchemaCatalog`, `enforceReadOnly` and `runSql(readOnly: true)`; row values go to the provider only with the sample-rows opt-in. Pinned by `test/agent_test.dart`.

## SQL safety invariants

These are non-negotiable; the plan covers them and the codebase enforces them:

- **Identifier vs value quoting.** Schema/table/column names go through `quoteIdent` / `quoteQualified` (`lib/util/sql_quote.dart`). Values are positional params (`$1`, `$2`). Never concatenate user values into SQL.
- **Optimistic concurrency on UPDATE.** All cell edits issue `... AND <col> IS NOT DISTINCT FROM $oldValue`. 0 rows affected = conflict toast + refresh that row. See `lib/db/dml.dart`.
- **Statement splitting** (`containsMultipleStatements` / `stripCommentsAndLeading` in `lib/util/sql_parse.dart`) takes a required `SqlDialect`. Take it from `executor.dialect`. Postgres syntax (`E''`, `$$`, nested comments) on SQLite would hide a real second statement.
- **AI-generated SQL** (the query tab's Ask AI and the agent's `db_run_query`) auto-runs through `runSql(readOnly: true)`, which fences it into a read-only transaction (`executeReadOnly`). `enforceReadOnly` checks the first keyword and refuses `INSERT`/`UPDATE`/`DELETE`/`MERGE`/`CREATE`/`EXECUTE`, `REPLACE INTO` and `SELECT … INTO` anywhere outside literals and comments (so a data-modifying CTE or `EXPLAIN ANALYZE DELETE` is caught). Backends without transactions (pg-proxy, on-device sqflite) can't be fenced, so that scan is their only guard.
- **Read-only mode** is enforced by `SET default_transaction_read_only = ON` on the connection itself, not by parsing SQL. Toggled per-profile; `ConnectionService` and `ConnectionRegistry` both apply it on open and on `setReadOnly`.

## Postgres version floor

dbscope targets **Postgres 14–17** — i.e. every currently-supported PG major version. The catalog SQL in `lib/catalog/schema_catalog.dart` references three columns/features whose introduction sets a hard floor below that range:

- `pg_attribute.attgenerated` (PG 12) — used to detect `GENERATED ... STORED` columns in `listColumns`.
- `pg_attribute.attidentity` (PG 10) — used to detect `GENERATED ... AS IDENTITY` columns.
- `unnest(...) WITH ORDINALITY` (PG 9.4) and `array_position` (PG 9.5) — used by `listForeignKeys` / `primaryKey`.

The driver (`postgres >=3.5.11 <3.6.0`) does not constrain the floor further in practice. If you add catalog SQL, prefer features available in PG 14 so the floor stays at "currently-supported only" — don't reach into PG 16/17-only catalog views without a server-version branch, and don't drop below PG 14 expectations without updating this section.

## Other notes

- **Uncaught errors and quitting:** `installErrorHandlers` (`lib/util/error_reporting.dart`, first call in `main` for every isolate) sends framework errors and uncaught async errors to the console and, on desktop, to `~/Library/Logs/dbscope/dbscope.log` (rotated at 1 MB; `<temp>/dbscope/` off macOS; File ▸ Show crash log opens the folder). Uncaught async errors are marked handled so one failed background task doesn't kill the window; release builds show a small placeholder instead of a grey box for a widget that threw. Each quit step (save tabs, close connections, stop the backend) is capped at 3 s and logged on failure, so a dead database socket can't hang Quit. Anything restored before the first frame (saved tabs, saved profiles) skips an entry it can't read instead of throwing; `ProfileStore` writes unreadable profile entries back unchanged on save.
- **Table-open latency:** `TableLoader.loadTable` (`lib/query/runner.dart`) fires `listColumns`, `primaryKey`, `indexedColumns` together via `Future.wait` (the driver pipelines them); only the first-page `fetchNext` blocks on the catalog round. `TableTabView` also keeps a single-slot prefetch (`_nextPagePrefetch` / `_kickPrefetch`) so the next page is buffered before the user scrolls to it. The pager is not safe for concurrent `fetchNext` — the slot enforces one in-flight at a time, and `_load` / errors clear it.
- **Relationship gutter:** `lib/shell/relationship_gutter.dart` routes each FK edge in its own vertical lane keyed by sorted index (so an edge's lane and color are stable across reloads). Adjust `laneSpacing` / `laneMin` / `cornerRadius` together — the lane count is derived from the available width up to `anchorX - cornerRadius`.
