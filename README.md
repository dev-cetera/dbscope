<p align="center"><img src="assets/icon/dbscope_icon.png" width="96" alt="dbscope icon"></p>

<h1 align="center">dbscope</h1>

<p align="center">
  <a href="https://github.com/dev-cetera/dbscope/releases/latest/download/dbscope-macos.dmg"><b>Download for macOS</b></a> ·
  <a href="https://dbscope-prod.web.app">Try it in the browser</a> ·
  <a href="https://dev-cetera.github.io/dbscope/">Website</a>
</p>

<p align="center">
  <a href="https://github.com/dev-cetera/dbscope/actions/workflows/ci.yml"><img src="https://github.com/dev-cetera/dbscope/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/dev-cetera/dbscope/releases/latest"><img src="https://img.shields.io/github/v/release/dev-cetera/dbscope?include_prereleases" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/dev-cetera/dbscope" alt="MIT License"></a>
</p>

A Flutter desktop database viewer and editor. Browse schemas, run queries, edit rows, navigate foreign-key relationships across huge tables, and ask an AI assistant for SQL in plain English.

> [!NOTE]
> **dbscope is vibe coded and open source.** Most of it was written with an AI (Claude Code), with a human steering, reviewing and testing. It's used daily, but expect rough edges — and please don't point it at production with write access until you trust it. Found a bug? [Open an issue](https://github.com/dev-cetera/dbscope/issues/new/choose). Want to help? See [CONTRIBUTING.md](CONTRIBUTING.md) and the [`good first issue`](https://github.com/dev-cetera/dbscope/labels/good%20first%20issue) label.

**Platforms:** macOS 12+ (universal: Apple Silicon + Intel) is the shipped target. The web build runs in any modern browser but reaches Postgres only through `dbscope_pg_proxy`. Windows and Linux should work — Flutter supports them — but the platform folders haven't been generated or tested yet; [help wanted](https://github.com/dev-cetera/dbscope/issues?q=is%3Aopen+label%3A%22help+wanted%22).

## Install (macOS)

1. Download [`dbscope-macos.dmg`](https://github.com/dev-cetera/dbscope/releases/latest/download/dbscope-macos.dmg) from the [latest release](https://github.com/dev-cetera/dbscope/releases/latest).
2. Open it and drag **dbscope** into **Applications**.
3. If the release notes say the build is not notarized, macOS blocks the first launch: open *System Settings ▸ Privacy & Security* and click **Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/dbscope.app`.

After that, dbscope keeps itself up to date: when a new release is out, an **Install update** prompt appears at the bottom right. One click downloads it, checks its checksum, and restarts dbscope on the new version. The web version shows a **Refresh** prompt instead.

## What it connects to

- **Postgres** (14–17) directly over TCP.
- **Cloud SQL for Postgres** through a Cloud SQL Auth Proxy that dbscope starts and stops for you (needs `gcloud auth login`).
- **Postgres over HTTP** via the bundled `dbscope_pg_proxy` — the only backend in the web build.
- **Local SQLite** files (*File ▸ Open .db file…*).
- **SQLite inside an app on a USB-connected Android or iOS device**, pulled, edited and pushed back via `adb` / `devicectl`. Force-stop the app first: the file is a snapshot.
- **PGlite** databases (Postgres 17–19): a data folder, or a `dumpDataDir()` dump file. dbscope runs PGlite in Node.js (20 or newer, which you install) and installs the pinned PGlite packages with npm the first time. Edits to a folder are saved there; edits to a dump stay in memory until *File ▸ Save PGlite dump as…*, and dbscope asks before closing one with unsaved edits. Desktop only.
- **Hosted plugins** (*File ▸ Add plugin from URL…*): a service can describe its own connection kind in a small JSON manifest. You sign in in your browser and dbscope queries through the service, with the rights your login has. dbscope shows who publishes a plugin and asks before adding it. Format: `docs/architecture.md`, "Hosted plugins".
- **Quick connect** (*File ▸ Quick connect…*): paste an address another tool gives you, and dbscope fetches the connection it offers and opens it, renewing its access while that tool keeps running. A tool can also launch dbscope already connected, or open the web build with a link that carries the address. Format: `docs/architecture.md`, "Quick connect".

Connections can be shared as encrypted `.dbscopeconn` links (*File ▸ Import / Export connection link…*). API keys and passphrases are read from your shell profile (`~/.zshenv` by default, *File ▸ Environment…*), since apps launched from the Finder don't see your shell's exports.

## Keyboard and AI

- **Every command has a name and works from the keyboard.** ⌘K opens a command palette that searches all of them, `?` (or ⌘/) lists every shortcut, ⌘J puts letters on every control so you can press one by typing them, and F6 moves between the sidebar and the open tab. Built on [key_flow](https://pub.dev/packages/key_flow).
- **AI providers:** OpenAI, Anthropic (Claude), Google Gemini, DeepSeek, or any OpenAI-compatible endpoint, such as a local Ollama or LM Studio, so your schema never leaves your machine (*AI ▸ Settings…*). Built on [ai_broker](https://pub.dev/packages/ai_broker).
- **Ask AI** in a query tab turns a question into one read-only query. Stop cancels the request at the provider.
- **The agent** (*AI ▸ Ask the agent…*, ⌘⇧A) answers questions by reading the schema and running read-only queries, and can drive the app: it opens tables, query tabs and views for you. It cannot write: anything that could change data is refused before it runs, and queries run inside a read-only transaction where the backend supports one. It sees row values only if you turn on *Send sample rows to the AI* in AI settings; otherwise it gets column names and counts. It can't export connections, change settings or toggle read-only.

## Building from source

Flutter is pinned to 3.47.7 (Dart 3.13.5) via FVM (see `.fvmrc`). Prefix commands with `fvm` to pick up the right SDK. The macOS build needs macOS 12 or later.

```
fvm flutter pub get
fvm flutter run -d macos     # or -d chrome
```

That's it - the app launches, and you add a connection profile from the UI.

## Other useful commands

```
fvm flutter analyze          # lint
fvm flutter test             # run tests
fvm flutter build macos      # or web
```

The macOS build runs without the App Sandbox (it shells out to `adb`, `xcrun`, `cloud-sql-proxy` and `node`), so it can't ship to the Mac App Store as is.

## Releasing

Push a `v*` tag (`git tag v0.2.0 && git push origin v0.2.0`). [`release.yml`](.github/workflows/release.yml) builds the universal app, signs and notarizes it when the Apple secrets are configured, and attaches `dbscope-macos.dmg` / `.zip` to a GitHub Release. *Actions ▸ Release ▸ Run workflow* does the same as a draft, for testing. Pushes to `main` redeploy the web app ([`web.yml`](.github/workflows/web.yml)) and the landing page in `site/` ([`pages.yml`](.github/workflows/pages.yml)).

## Schema metadata (optional)

dbscope reads what the database already says about itself — Postgres
`COMMENT ON` for schemas, tables, columns and types, plus constraints,
indexes, defaults, triggers and RLS policies (right-click → *About …*). On
top of that, a database can carry optional **metadata** that tells dbscope
what the schema *means* and *who may see what*. Without it, nothing changes.

**Where it comes from** (merged; later wins on equal specificity):

1. Postgres comments (`COMMENT ON …`) — zero setup.
2. Metadata tables in the database, every one prefixed so it can't be
   mistaken for the application's own tables (a bare `roles` could be the
   app's access control): schema `dbscope` with `dbscope_metadata`,
   `dbscope_access_roles`, `dbscope_access_role_members` and
   `dbscope_access_grants` on Postgres; `_dbscope_metadata`, … on SQLite.
   *Metadata ▸ Initialize metadata tables…* shows the DDL first.
3. A metadata file (YAML or JSON) set per connection in *Metadata ▸
   Settings…* — reviewable in PRs, and the only option for databases you
   can't add tables to. `include: [other.yaml]` shares a base.
4. This machine's per-connection overrides (soft-delete column).

`fvm dart run tool/meta_to_sql.dart meta.yaml --replace --out meta.sql`
turns a file into SQL that creates the tables and loads it (psql-ready).

**Selectors** address everything: `*`, `schema`, `schema.table`,
`schema.table.column`, `query:<id>`, `query:<id>.<column>`. Segments are
literals, `"quoted literals"`, or globs (`*`, `*_internal`). The most specific
rule wins: a column selector beats a table selector; then literal > partial
glob > `*`.

**File shape**

```yaml
format: 1
rbac: { default: read, identity: claimed }   # access-control settings
meta:
  - { id: users.label, target: public.users, kind: display, rowLabel: "{name}" }
  - id: overdue
    kind: query
    label: Overdue items
    sql: SELECT id, name, due_at FROM items WHERE due_at < now()
roles:
  - { id: support, label: Support, capabilities: [export] }
members:
  - { role: support, principal: "pg:support_team" }   # or "user:me@example.com"
grants:
  - { id: g1, role: everyone, target: "*.*.password_hash", level: none }
```

**Kinds**

| Kind | What it does |
|---|---|
| `describe` | label, description, unit, examples, deprecation, enum value meanings — tooltips, inspector, DBML notes for the AI |
| `display` | `rowLabel` ("{name} ({status})"), `defaultSort` ("-created_at"), `defaultFilter`, `group` (sidebar folders), `renderer` (money, bytes, duration, timestamp, relative_time, color, url, json…) |
| `sensitive` | `excludeFromAi`, `excludeFromExport` |
| `policy` | `readOnly` + `reason`, `softDelete`, `touch` (stamped on edit), `pattern`/`min`/`max`, `danger: hardDelete` or `delete` |
| `link` | virtual FKs (`to`), polymorphic (`polymorphic: {by, table: lower, map}`), JSON-path ids, URL templates |
| `action` | right-click SQL: scope `global/table/row/cell/selection`, run `query/openTable/exec/url/copy`, placeholders `@row_<col>`, `@pk_<col>`, `@cell`, `@input_<name>`, `@rows_<col>` (always bound as parameters), `when`, `confirm`, `expectRows`, `roles` |
| `query` | named queries — sidebar *Queries & dashboards*; their result columns take every other kind via `query:<id>.<col>` |
| `chart` | line/area/bar/stacked_bar/pie/scatter/histogram/stat from a table (no SQL: `x`, `bucket`, `y: [{agg, column}]`, `series`, `range`, `rangeColumn`), a named query, or row-scoped SQL |
| `dashboard` | a grid of chart ids |
| `check` | SQL that should return no rows — *Metadata ▸ Run checks…* |
| `ai` | notes and example question→SQL pairs for the SQL assistant |

Charts exist only where the metadata defines them: there is no ad-hoc
"visualise any column", so what can be charted is decided in review.

**Access control.** Grant levels `none < masked < read < edit < full` per
selector; capabilities `query` (free SQL), `export`, `ai`, `exec` (write
actions), `manage`. Most specific grant wins across all of a user's roles;
among equals the most generous. `none` columns are never fetched, masked ones
come back as `NULL` and show `••••`. Identity: `pg:` principals are verified
by the login; `user:` principals are claimed (typed into Settings) and only
ever guardrails. Real enforcement is Postgres privileges — *Metadata ▸
Generate enforcement SQL…* writes the GRANT/REVOKE script and reports drift;
dbscope never runs it. Unreadable rules fail closed (read-only).

**Trust.** Metadata SQL (actions, queries, charts, checks, default filters)
runs only after you trust it on this machine; any change asks again and
marks what changed. Queries, charts, checks and query actions also run
inside a read-only transaction where the backend supports it (Postgres,
local SQLite); default and `openTable` filters become part of the grid's own
queries, so trust is their only guard.

## License

[MIT](LICENSE). Contributions welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
