# Changelog

---

## 2026-12-20

- Desktop software UI overhaul across all themes: custom 24px desktop popup menus with keyboard nav and Win95 navy highlights (context_menu.dart, grid_context_menu.dart, instant_dropdown.dart, searchable_menu.dart, app_menubar.dart), compact desktop density and 3-tier surface layering in VS Code Dark/Orange, Portal, and Win95, flush IDE-style tabs, edge-to-edge status bar, refined sidebar/toolbars, and structured desktop dialogs (AppFormDialog, confirmDialog). (2026-12-20)
- Polish dragging, resizing, and responsiveness: pointer-anchored Resizable/VResizable with hover highlights, double-click column auto-fit and gutter row-height reset, Linked view trackpad pinch/pan and smooth card resize, instant 0 ms searchable/reference popovers, and batched Schema loading (2026-12-20)
- Improve field editing: direct typing on NULL cells, one-click boolean toggle, searchable menus for long enums, Now/Today and UUID v4 buttons, Tab/Shift+Tab grid navigation, Shift+Enter newlines, and ReferencePicker in PropertyInspector and InsertRowDialog (2026-12-20)
- Fix SqlEditor launch assertions (RenderBox not laid out and detached ScrollController) and keep QueryTabView mounted when toggling the history rail (2026-12-20)

## 2026-12-13

- Audit fixes: merge key-flow/AI agent branch, fix agent/connection/metadata/picker/lifecycle bugs, and unify theme contrast, rounding, and controls (2026-12-13)

## 2026-12-10

- The web build opens a Quick connect address carried in its link (#http://127.0.0.1:<port>/…, this computer only), taken out of the address bar first; Quick connect connections last for the session only (never saved or reopened); a provider's refusal is shown as the provider's (2026-12-10)
- Foreign-key cells open a picker under the cell (search, None, labels, ticks for many, keyboard), show their row's label beside the key, and show a database refusal in place (2026-12-10)

## 2026-12-09

- PGlite: dbscope asks before closing a dump connection with unsaved edits (Save… / Don't save / Cancel on Disconnect, Cancel, edit, remove, link re-import and quit; a quick-connect renewal refuses instead) through core's HoldsUnsavedWork (lib/db/unsaved_work.dart, lib/connection/close_prompt.dart) (2026-12-09)
- PGlite connections (desktop): open a PGlite data folder or dumpDataDir() dump through the Postgres path; dbscope runs PGlite in Node behind pglite-socket on 127.0.0.1, installs the pinned PGlite (Postgres 17–19, chosen by the database's PG_VERSION) with npm on first use, and File ▸ Save PGlite dump as… writes edits to a new dump (packages/dbscope_pglite_plugin) (2026-12-09)
- meta_live_pg_test: a table the policy hides (dbscope's own tables without manage) must list no columns, its primary key included; the check no longer expects that key to stay (2026-12-09)
- Quick connect (File > Quick connect..., or DBSCOPE_QUICK_CONNECT_URL at launch through host.autoConnect, whose readers now return how to open the connection): open a connection of any kind that another tool offers at an address, renewed before its secret expires while that tool keeps serving it (2026-12-09)
- pg-proxy connections can sign in with an access token (Sign in with: Access token), for a server that holds its own database login (2026-12-09)
- Every database engine is a plugin: Postgres + Cloud SQL to packages/dbscope_postgres_plugin, local SQLite to packages/dbscope_sqlite_plugin, RowCap to packages/dbscope_row_cap, pgGeometryText to dbscope_pg_core; core gains DbExecutor.dialect (SqlDialect), host.jobs/driverValueTexts/resultExports/autoConnect and LocalFileConnectionKind (2026-12-09)
- Hosted plugins: File > Add plugin from URL... installs a connection kind described by a JSON manifest; you sign in in your browser and dbscope queries through the publisher's endpoint (packages/dbscope_hosted_plugins) (2026-12-09)
- Postgres connections respect the login's own privileges: tables it can't SELECT are hidden, and the grid is read-only with a plain reason where it lacks UPDATE, INSERT or DELETE (2026-12-09)
## 2026-11-14

- Agents and screen readers driving dbscope on macOS (such as apprentice) can now read every window, and its buttons, tabs, dropdowns and text fields carry names (2026-11-14)

## 2026-11-13

- Pinch-zooming or panning the Schema view and wheel-zooming the Linked view no longer rebuild the whole window, and the sidebar rebuilds only when the selected table changes (2026-11-13)
- Every dropdown in the connection, copy-table, AI settings and Navigator filter UI opens instantly instead of after a 300 ms animation (2026-11-13)
- The table toolbar's View and Auto-refresh pickers and the enum/bool cell editors open instantly instead of after a 300 ms animation (2026-11-13)
- Dragging a card in the Schema or Linked view no longer rebuilds every other card on each mouse move (2026-11-13)
- Context menus and popup menus open instantly instead of growing in over 300 ms, and the VS Code and Portal themes drop the slow ink-sparkle click effect (2026-11-13)
- Clicking a grid cell selects it at once instead of after a 300 ms double-click wait; double-click still opens the editor (2026-11-13)
- Resizing the sidebar, inspector, navigator columns, Linked panel or SQL editor no longer rebuilds the whole window and writes preferences on every mouse move; the size is saved once when the drag ends (2026-11-13)
- Schema and Linked views: the edge animation no longer rebuilds every card on every frame, so dragging, panning and clicking stay smooth on large diagrams (2026-11-13)
- Ask AI and the AI column guess now get JSON replies through the provider's structured output instead of parsing free text (2026-11-13)
- Fix: Stop during an AI question now aborts the request at the provider, so it stops spending API tokens (2026-11-13)
- AI ▸ Ask the agent… (⌘⇧A): a read-only agent that answers from the schema and read-only queries, and opens tables, query tabs and views for you; row values reach it only with the sample-rows opt-in (2026-11-13)
- AI: DeepSeek and any OpenAI-compatible endpoint (e.g. local Ollama or LM Studio) can be used as providers; Verify in AI settings says whether a key was rejected or the provider was unreachable (2026-11-13)
- Menus, shortcuts and a new command palette (⌘K), shortcut sheet (?), jump mode (⌘J) and F6 area switching now come from one key_flow command tree; shortcuts can be remapped and are remembered (2026-11-13)

## 2026-11-07

- A table that fails to load its next page now says so instead of looking finished (2026-11-07)
- When the AI asks a clarifying question the tab shows it instead of an empty SQL error (2026-11-07)
- A malformed include in a metadata file is reported as a problem instead of stopping the connection from opening (2026-11-07)
- Stop on an AI question stops waiting for it without closing the connection, and Stop now closes the connection of the running tab rather than whichever is active (2026-11-07)
- The web build shows interval, bytea, money, inet, array and similar values as Postgres text, matching the desktop app (2026-11-07)
- Sorted tables with no primary key no longer repeat or skip tied rows between pages (2026-11-07)
- The web proxy holds at most --max-rows rows per result instead of reading them all first (2026-11-07)
- Query tabs no longer load a whole huge result to show 10,000 rows: a plain read stops at the limit on the server, including inside an open transaction (2026-11-07)
- Stop now cancels a running Postgres query on the server, directly and through the web proxy, and keeps the connection and any open transaction instead of reconnecting (2026-11-07)
- Fixed: a URL at the end of a sentence in a cell opens without the trailing full stop, comma or bracket (2026-11-07)
- Fixed: Copy table now works on tables with generated or GENERATED ALWAYS identity columns (2026-11-07)
- Fixed: interval, time, bytea, array, money, inet, cidr, macaddr, timetz and bit cells show Postgres text and can be edited (desktop Postgres) (2026-11-07)
- Fixed: editing numeric cells no longer rounds through a double, so long exact decimals save as typed (2026-11-07)
- Fixed: SQLite tables whose names start with sqlite plus one character (sqlite3_meta, sqlitex) now appear in the sidebar (2026-11-07)
- Fixed: tables without a primary key now load beyond their first page (OFFSET paging) instead of stopping at 500 rows (2026-11-07)
- Fixed: Navigator row list ignores a slow older load that finishes after a newer filter, and a stale Load more page (2026-11-07)
- Fixed: Postgres and SQLite index hints no longer mark INCLUDE-payload columns or columns of partial indexes as indexed (2026-11-07)
- Fixed: SQLite INTEGER PRIMARY KEY columns are recognised as identity (DBML export emits increment, insert dialog omits the generated key) (2026-11-07)
- Fixed: the CHECK-violation toast now quotes the constraint of the table that failed, not a same-named one from another table (2026-11-07)
- Fixed: a viewer who cannot see the tenant or soft-delete column of a table is still filtered by it, instead of seeing every tenant's and deleted rows (2026-11-07)
- Table histograms that hit the 10 000-row read limit now say the chart is a sample of the first rows, not the whole table (2026-11-07)
- Row charts whose SQL binds a masked value now say so instead of failing or drawing an empty chart (2026-11-07)
- Role-restricted metadata actions are now unavailable on connections without access control instead of runnable by everyone (2026-11-07)
- Metadata actions with a null 'when' value (for example row.deleted_at: null) now only show on rows where that cell is NULL instead of on every row (2026-11-07)
- View as now rebuilds the schema context sent to the AI and the DBML export, so tables hidden from the previewed role no longer leak into them (2026-11-07)
- On-device Android: database paths with spaces now pull and push correctly (2026-11-07)
- SQLite: [bracket] and backtick identifiers no longer confuse the multi-statement check (2026-11-07)
- Shell env file: source ~/file is now followed, and double-quoted values keep backslashes and escaped dollar signs like a shell (2026-11-07)
- pg-proxy connections now fail immediately with a closed error when the proxy drops the socket before ready (2026-11-07)
- Web proxy: JSON object columns no longer fail every query, and result column types show real Postgres names (int4, text) instead of Type(oid:N) (2026-11-07)

## 2026-11-03

- Schema and Linked view cards no longer end up on top of each other after expanding, resizing, dragging or loading a card (2026-11-03)
- New users now get a welcome dialog on first launch (web and desktop) explaining how to connect and what to try; reopen it from Help ▸ Welcome… (2026-11-03)
- File ▸ Show crash log opens the folder with dbscope.log for bug reports (desktop) (2026-11-03)
- dbscope_pg_proxy can be pinned to one database with --allow-db-host, and caps each result at --max-rows rows (default 100000, flagged truncated) (2026-11-03)
- Releases and web deploys run analyze and the tests on exactly the commit they ship (2026-11-03)
- The web app is served with clickjacking, MIME-sniffing and HSTS security headers (2026-11-03)
- macOS self-update checks that the download is signed by the same Developer ID team as the running app, and gives up on a stalled download (2026-11-03)
- Exported connection links need a passphrase of at least 10 characters (2026-11-03)
- New connections to a database on another machine default to SSL mode require (2026-11-03)
- dbscope_pg_proxy now accepts WebSocket upgrades only from the hosted web app and localhost pages by default (--allow-origin replaces the list, --allow-any-origin turns the check off), so other web pages can't use it to reach your databases (2026-11-03)
- Fixed: one malformed message could crash dbscope_pg_proxy for every client (2026-11-03)
- Fixed: read-only mode was not enforced on PG Proxy connections; the database now refuses writes as it does on direct connections (2026-11-03)
- Fixed: Quit could hang when a database connection had gone away (2026-11-03)
- Fixed: a saved tab or connection that could not be read could stop dbscope from starting or hide every saved connection (2026-11-03)
- Uncaught errors are now written to ~/Library/Logs/dbscope/dbscope.log, and a widget that fails to draw shows a short message instead of a grey box (2026-11-03)
- Cells in point, line, lseg, box, path, polygon and circle columns can be edited on Postgres; the save used to fail every time, and the editor now starts from Postgres syntax like (1,2) (2026-11-03)
- SQLite reports 0 rows affected for DDL instead of the count from the previous write (2026-11-03)
- DBSCOPE_AUTO_READ_ONLY (and DBSCOPE_AUTO_ASSIGN_IP) accept 1/0, yes/no, on/off in any case; =1 used to open the connection read-write (2026-11-03)
- Cells in json and xml columns can be edited on Postgres; the save used to fail every time with "operator does not exist" (2026-11-03)
- JSON export of a query result no longer fails on date and timestamp columns, and no longer drops a column whose name repeats (2026-11-03)
- On a phone's app database, reads no longer push the whole file back to the device; only statements that change the file do, and writes inside BEGIN … COMMIT push once at the COMMIT (2026-11-03)
- New default theme "dbscope Orange": VS Code Dark Modern with the logo's orange as the accent. The blue VS Code theme stays in View > Theme. (2026-11-03)
- Query result headers now also show the names of enums, domains and extension types (looked up once per connection) (2026-11-03)
- The connection dialog's Read-only switch now proposes a default and says why: on when the name says prod/live/main or the server is remote, off for a database on this machine; it stops following once you flip it (2026-11-03)
- Re-importing a connection link (or auto-connecting) for an open profile now reconnects when the host, user, password or other connection settings changed, instead of keeping the old connection (2026-11-03)
- Fix Postgres query result headers showing Type(oid:N) instead of the type name (2026-11-03)
- Fix job tabs showing a fast job as running forever when it finished before the tab subscribed (2026-11-03)
- Fix one window closing a stream (job progress, profile or metadata updates) belonging to another window (2026-11-03)
- Fix soft delete on SQLite, which wrote now(): it now writes CURRENT_TIMESTAMP (2026-11-03)
- Fix keyset paging stopping at the first NULL when sorting by a nullable column (2026-11-03)
- Fix table tabs ignoring a connection's read-only setting: the grid is no longer editable on read-only connections (2026-11-03)
- Fix CSV export leaving a bare carriage return unquoted, which split the row in two (2026-11-03)
- Hide the .db export button on the web build, where it did nothing (2026-11-03)
- Fix copy jobs blocking every other query on the target profile while they run: the target now gets its own connection (2026-11-03)
- Fix .db export destroying an existing file when the export fails, and failing on duplicate column names (they become id_2, …) (2026-11-03)
- Fix cell edits on phones with SQLite older than 3.39 (Android 13 and earlier) failing on IS NOT DISTINCT FROM (2026-11-03)
- Fix two windows saving to the project file or query history at once losing one of the changes (2026-11-03)
- Fix an interrupted project-file save wiping saved connections and queries: writes are atomic and an unreadable file is kept aside as .corrupt-<time> (2026-11-03)
- Fix the Navigator's row filter on SQLite, which used Postgres-only ::text ~* syntax (2026-11-03)
- Fix Export schema as DBML on SQLite: it no longer queries pg_type and labels the file as SQLite (2026-11-03)
- Fix the date/time picker dropping the seconds (and zone) of a timestamp or time cell (2026-11-03)
- Fix metadata SQL with typed placeholders (@id:int8, $1::int8) failing on SQLite (2026-11-03)
- Fix @me_principal binding NULL when no identity is known: actions now say they need it, and on Postgres it falls back to the login (claimed emails are lowercased) (2026-11-03)
- Fix pressing Cmd/Ctrl+Enter twice in a Query tab running two queries at once and losing the Stop button (2026-11-03)
- Fix the row inspector saving an open edit into a different row after you select another row: switching rows now closes the editor (2026-11-03)
- Fix SQLite metadata queries that start with a comment, or a RETURNING after a newline, silently returning no rows (2026-11-03)
- Fix importing a hostile .dbscopeconn file hanging in the key derivation or failing with a raw error: iteration count, nonce and tag sizes are now checked (2026-11-03)
- Fix the timestamp renderer showing a date-only value one day early for viewers east of UTC (2026-11-03)
- Fix metadata charts and queries on SQLite ignoring their timeout: a runaway statement is now stopped at the deadline (2026-11-03)
- Fix the AI assistant's read-only check letting through data-modifying CTEs, EXPLAIN ANALYZE DELETE and SELECT INTO, which could write on the pg proxy and on phones (2026-11-03)
- Fix profiles named like Liverpool, Olive or Maintenance defaulting to read-only: the prod/live/main guess now needs a whole word (2026-11-03)
- Fix connections leaking: a profile deleted in another window now closes this window's connection, connecting an already-open profile reuses it, and two server-side opens of one profile share one connection (2026-11-03)
- Fix the connection dialog's password: you can now tick 'Forget the saved password' to delete it from the keychain (leaving the field empty still keeps it) (2026-11-03)
- Fix scripts/add_changelog_line.sh refusing every line when CHANGELOG.md has no --- header rule: it now adds the rule itself (2026-11-03)
- Fix inline cell editing in table grids: the editor now takes keyboard focus on double-click / Enter, stays open while you type (it used to save and close after one character), lets arrow keys and Cmd-A work inside the field, and saves on Enter, Tab or clicking another cell (Esc discards) (2026-11-03)
- Landing page: canonical URL, fuller social tags, SoftwareApplication and FAQPage structured data, a visible FAQ, sitemap.xml and llms.txt, checked on every Pages deploy by scripts/check_site_seo.sh (2026-11-03)

## 2026-10-19

- Launching with `DBSCOPE_AUTO_HOST` (plus `DBSCOPE_AUTO_DATABASE`/`DBSCOPE_AUTO_USERNAME`/etc., or `DBSCOPE_AUTO_CLOUDSQL_INSTANCE` for Cloud SQL) set auto-connects to that database on startup instead of restoring the last GUI connection — a fully command-line launch, no "Import connection link" step. See `lib/connection/cli_auto_connect.dart`; the compledo repo's `backend/scripts/dbscope/start_dbscope.sh local|dev|prod` drives it. (2026-10-19)

## 2026-10-16

- Flutter 3.47.7 / Dart 3.13.5 (was 3.41.9 / 3.11.5). The app and app-specific plugin packages now require Dart `^3.13.5`; the new SDK's lint fixes are applied, and three deprecated lint rules are dropped. The macOS build now requires **macOS 12** (was 10.15) and pulls plugins through Swift Package Manager; `desktop_multi_window` still comes through CocoaPods, which Flutter warns will eventually be an error. (2026-10-16)
- Table view: loading more rows no longer shows each page twice, deleting a row no longer removes the row below it too, and inserted rows no longer appear twice (the grid and the tab were sharing one row list). The selection now stays on its row after a delete, insert or trim. (2026-10-16)
- Table view: a page fetched before a sort or refresh is no longer added onto the new results. Pressing Stop no longer stops paging for good. (2026-10-16)
- Opening the JSON/code editor no longer breaks every other window's connection to the host, and an editor opened from a secondary window now returns its result. (2026-10-16)
- Postgres enum columns whose names contain "int" (e.g. `appointment_status`), plus `point` and range types, are no longer treated as integers, so editing them works. (2026-10-16)
- Copy table: reads the source through a cursor in one consistent snapshot on its own connection, so rows are no longer skipped or duplicated. Large tables no longer slow down quadratically, and tables with 132 or more columns no longer fail. (2026-10-16)
- AI-generated SQL now runs inside a read-only transaction on Postgres and local SQLite. The Query tab accepts `DO $$ … $$`, function bodies and `E'…'` strings, and SQLite connections get SQLite's lexing rules. (2026-10-16)
- Smoother sidebar, inspector and column resizing: the app no longer rebuilds its theme on every change, column resize keeps up with the pointer, and the resize handles are easier to grab. Query-tab column widths no longer reset when you click a row. (2026-10-16)
- Smaller fixes: the sidebar listing can't be overwritten by a slow load for the previous connection; the server keeps profile passwords after settings changes, so copy jobs keep working; open tabs, including unsaved SQL, are saved on quit; query history survives a damaged file and is written atomically; the menu bar's "Hide/Show sidebar" and theme marker update; and the web build compiles again. (2026-10-16)

## 2026-10-15

- New app icon: a flat "db" monogram (two rings sharing a stem, so it also reads as binoculars), cream on vermilion, replacing the shaded microscope-over-spreadsheet. `assets/icon/dbscope_icon.svg` is the source; the macOS icon set, web icons, maskable icons and favicon are rendered from it. (2026-10-15)

## 2026-10-11

- Metadata tables renamed to `dbscope_metadata`, `dbscope_access_roles`, `dbscope_access_role_members`, `dbscope_access_grants` (SQLite: `_dbscope_*`) so they can't be mistaken for an app's own RBAC tables; existing `dbscope.meta`/`roles`/`role_members`/`grants` tables are not read any more — re-create and reload them. (2026-10-11)
- Descriptions render as coloured Markdown in a width-capped hover card (fine print below a rule); hovering or right-clicking anywhere on a column header, or an inspector field name, explains the column. (2026-10-11)
- Removed the ad-hoc "Visualise column": charts exist only where metadata defines them. (2026-10-11)
- Schema metadata: native Postgres descriptions (comments, constraints, indexes, triggers, policies), optional metadata tables/file with descriptions, display, links, right-click actions, named queries, charts and dashboards, checks, and role-based access control with trust, read-only fencing and enforcement-SQL generation; `tool/meta_to_sql.dart`. (2026-10-11)
- data_grid: hidden columns, header tooltips/markers, context-menu extras for the clicked cell; default renderer typed by the grid. schema_viewer: dashed edges. (2026-10-11)
