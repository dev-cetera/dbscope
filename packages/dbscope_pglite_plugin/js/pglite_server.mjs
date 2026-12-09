// Runs one PGlite database behind a Postgres-protocol socket, for dbscope.
//
// dbscope copies this file beside one of the pinned `pg<major>/package.json`
// installs (the PGlite release whose Postgres major matches the database),
// starts it with `node pglite_server.mjs --source <directory|dump> --path
// <path> --locks <folder>`, and connects to the port it reports like any
// Postgres. Contract with the Dart side (packages/dbscope_pglite_plugin/lib/src/
// pglite_server.dart):
//
// - stdout carries exactly one JSON line, then nothing:
//     {"event":"ready", "port", "controlPort", "token"}  this process serves it
//     {"event":"busy",  "port", "controlPort", "token"}  another process already
//                                                        serves this source; this
//                                                        one exits at once
//     {"event":"error", "message"}                       nothing started; exit 1
// - Everything binds to 127.0.0.1 only, on ports the OS picks.
// - One server per source across every dbscope window and process: a lock file
//   in --locks, created exclusively, names the live server. A lock whose
//   server no longer answers is stale and is replaced.
// - The process stops when its stdin closes (dbscope closed the connection,
//   quit or crashed), or on SIGTERM / SIGINT / SIGHUP. Stopping closes the
//   database (a data directory is flushed to disk) and removes the lock.
// - Control (HTTP on controlPort, every request carries the token in
//   `x-dbscope-token`): `GET /health`; `GET /unsaved`, which says whether a
//   dump source holds edits no dump has saved yet (`{"unsaved"}`); and
//   `POST /dump {"path"}`, which writes the database as a dumpDataDir()
//   tarball to a temp file beside `path`, then renames it over `path`.

import { createHash, randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { existsSync, promises as fs, openSync, closeSync, writeSync, unlinkSync, readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import { PGLiteSocketServer } from '@electric-sql/pglite-socket';

/// Simultaneous Postgres connections. A dbscope window holds one, the
/// background server one, a copy job one more, and opening a connection
/// briefly takes a second. PGlite runs them one at a time underneath.
const MAX_CONNECTIONS = 16;

function say(message) {
  process.stdout.write(`${JSON.stringify(message)}\n`);
}

function fail(message) {
  say({ event: 'error', message });
  process.exit(1);
}

function parseArgs(argv) {
  const args = {};
  for (let i = 0; i < argv.length; i += 2) {
    const name = argv[i];
    const value = argv[i + 1];
    if (!name?.startsWith('--') || value === undefined) {
      fail(`Bad arguments: ${argv.join(' ')}`);
    }
    args[name.slice(2)] = value;
  }
  for (const required of ['source', 'path', 'locks']) {
    if (!args[required]) fail(`Missing --${required}`);
  }
  if (args.source !== 'directory' && args.source !== 'dump') {
    fail(`Unknown --source "${args.source}" (expected directory or dump)`);
  }
  return args;
}

const args = parseArgs(process.argv.slice(2));
const sourcePath = path.resolve(args.path);
const lockPath = path.join(
  args.locks,
  `${createHash('sha256').update(`${args.source}:${sourcePath}`).digest('hex')}.json`,
);

/// Asks the server named by a lock whether it is alive and still serves this
/// source. Anything else (refused, wrong token, timeout) means stale.
async function lockIsLive(lock) {
  try {
    const response = await fetch(`http://127.0.0.1:${lock.controlPort}/health`, {
      headers: { 'x-dbscope-token': lock.token },
      signal: AbortSignal.timeout(2000),
    });
    if (!response.ok) return false;
    const body = await response.json();
    return body.source === args.source && body.path === sourcePath;
  } catch {
    return false;
  }
}

/// Takes the lock for this source, or returns the live server that holds it.
async function takeLock() {
  await fs.mkdir(args.locks, { recursive: true });
  for (let attempt = 0; attempt < 50; attempt++) {
    try {
      return { fd: openSync(lockPath, 'wx') };
    } catch (error) {
      if (error.code !== 'EEXIST') throw error;
    }
    let lock;
    try {
      lock = JSON.parse(readFileSync(lockPath, 'utf8'));
    } catch {
      // Another process created the lock and hasn't written it yet, or
      // left it empty when it died.
      lock = null;
    }
    if (lock && (await lockIsLive(lock))) return { live: lock };
    if (lock || attempt >= 10) {
      try {
        unlinkSync(lockPath);
      } catch (error) {
        if (error.code !== 'ENOENT') throw error;
      }
    }
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  fail(`Couldn't take the lock ${lockPath}`);
}

/// Every contrib extension this PGlite ships (citext, pgcrypto, ...), so a
/// database that uses one opens with its types and functions working. They
/// load in well under a second.
async function contribExtensions() {
  const folder = new URL('./node_modules/@electric-sql/pglite/dist/contrib/', import.meta.url);
  const extensions = {};
  for (const file of readdirSync(folder)) {
    if (!file.endsWith('.js')) continue;
    const module = await import(`@electric-sql/pglite/contrib/${file.slice(0, -3)}`);
    for (const [name, value] of Object.entries(module)) {
      if (typeof value?.setup === 'function') extensions[name] = value;
    }
  }
  return extensions;
}

async function openDatabase() {
  const extensions = await contribExtensions();
  if (args.source === 'directory') {
    // Checked first because PGlite would otherwise create a new, empty
    // database in a folder that isn't one. (`noInitDb` would refuse it, but
    // with it CREATE EXTENSION hangs.)
    if (!existsSync(path.join(sourcePath, 'PG_VERSION'))) {
      fail(`${sourcePath} isn't a PGlite data directory (it has no PG_VERSION file).`);
    }
    return PGlite.create({ dataDir: sourcePath, extensions });
  }
  const bytes = await fs.readFile(sourcePath);
  return PGlite.create({ loadDataDir: new Blob([bytes]), extensions });
}

/// The first transaction id not yet started. Every committed write takes a
/// new one, so a value that moved since the last save means edits a dump
/// doesn't hold yet. (Reads and read-only transactions never move it.)
async function nextTransactionId(db) {
  const result = await db.query('SELECT pg_snapshot_xmax(pg_current_snapshot())::text AS xmax');
  return result.rows[0].xmax;
}

/// [nextTransactionId] when the database was loaded or last saved as a dump.
let savedAt;

function startControl(db, token) {
  const control = createServer(async (request, response) => {
    const reply = (status, body) => {
      response.writeHead(status, { 'content-type': 'application/json' });
      response.end(JSON.stringify(body));
    };
    if (request.headers['x-dbscope-token'] !== token) return reply(403, { error: 'bad token' });
    try {
      if (request.method === 'GET' && request.url === '/health') {
        return reply(200, { source: args.source, path: sourcePath });
      }
      if (request.method === 'GET' && request.url === '/unsaved') {
        // A data directory writes every edit to disk, so it never has any.
        const unsaved = args.source === 'dump' && (await nextTransactionId(db)) !== savedAt;
        return reply(200, { unsaved });
      }
      if (request.method === 'POST' && request.url === '/dump') {
        let raw = '';
        for await (const chunk of request) raw += chunk;
        const target = JSON.parse(raw).path;
        if (typeof target !== 'string' || !path.isAbsolute(target)) {
          return reply(400, { error: 'path must be an absolute file path' });
        }
        const before = await nextTransactionId(db);
        const dump = await db.dumpDataDir('gzip');
        const bytes = Buffer.from(await dump.arrayBuffer());
        const temp = `${target}.dbscope-${randomBytes(4).toString('hex')}.tmp`;
        await fs.writeFile(temp, bytes);
        await fs.rename(temp, target);
        savedAt = before;
        return reply(200, { path: target, bytes: bytes.length });
      }
      return reply(404, { error: 'not found' });
    } catch (error) {
      return reply(500, { error: String(error?.message ?? error) });
    }
  });
  return new Promise((resolve, reject) => {
    control.once('error', reject);
    control.listen(0, '127.0.0.1', () => resolve(control));
  });
}

const taken = await takeLock();
if (taken.live) {
  say({ event: 'busy', port: taken.live.port, controlPort: taken.live.controlPort, token: taken.live.token });
  process.exit(0);
}

const token = randomBytes(24).toString('hex');
let db;
let socketServer;
let control;
let stopping = false;

async function stop(exitCode) {
  if (stopping) return;
  stopping = true;
  try {
    await socketServer?.stop();
    await new Promise((resolve) => (control ? control.close(resolve) : resolve()));
    await db?.close();
  } catch (error) {
    process.stderr.write(`Stopping PGlite failed: ${error?.stack ?? error}\n`);
    exitCode = 1;
  }
  try {
    closeSync(taken.fd);
  } catch {}
  try {
    // Remove the lock only if it is still ours.
    if (JSON.parse(readFileSync(lockPath, 'utf8')).token === token) unlinkSync(lockPath);
  } catch {}
  process.exit(exitCode);
}

try {
  db = await openDatabase();
  savedAt = await nextTransactionId(db);
  socketServer = new PGLiteSocketServer({ db, host: '127.0.0.1', port: 0, maxConnections: MAX_CONNECTIONS });
  await socketServer.start();
  control = await startControl(db, token);
} catch (error) {
  try {
    closeSync(taken.fd);
    unlinkSync(lockPath);
  } catch {}
  fail(`PGlite couldn't open ${sourcePath}: ${error?.message ?? error}`);
}

// getServerConn() is "127.0.0.1:<port>" once listening.
const port = Number(socketServer.getServerConn().split(':').pop());
const controlPort = control.address().port;
writeSync(taken.fd, JSON.stringify({ pid: process.pid, port, controlPort, token, source: args.source, path: sourcePath }));

for (const signal of ['SIGTERM', 'SIGINT', 'SIGHUP']) process.on(signal, () => stop(0));
process.stdin.on('end', () => stop(0));
process.stdin.on('close', () => stop(0));
process.stdin.resume();

say({ event: 'ready', port, controlPort, token });
