import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import 'pglite_runtime.dart';
import 'pglite_source.dart';
import 'postgres_major.dart';

/// How long PGlite may take to load a database before dbscope gives up.
/// A large dump is read into memory first.
const _kStartTimeout = Duration(seconds: 90);

/// How long a stopping server may take to close its database (flushing a data
/// folder to disk) before it is killed.
const _kStopTimeout = Duration(seconds: 10);

/// How long asking for unsaved edits may take. PGlite answers between
/// statements, so a long one running holds the answer up.
const _kUnsavedTimeout = Duration(seconds: 3);

/// A running PGlite server: the Postgres port to connect to, and the control
/// port that makes dumps. Both are on 127.0.0.1.
class PgliteServer {
  const PgliteServer({
    required this.source,
    required this.port,
    required this.controlPort,
    required this.token,
    required this.pid,
  });

  final PgliteSource source;
  final int port;
  final int controlPort;

  /// Sent with every control request; only dbscope knows it.
  final String token;

  /// The Node process, when this window started it. Null when another
  /// window or dbscope process already served [source] and this one reuses
  /// it (and so never stops it).
  final int? pid;

  /// Writes the database as a `dumpDataDir()` tarball to [path]. PGlite writes
  /// a temp file beside it and renames it over [path], so a failed save
  /// leaves [path] as it was.
  Future<void> saveDump(String path) async {
    final client = HttpClient();
    try {
      final request = await client.post('127.0.0.1', controlPort, '/dump');
      request.headers
        ..set('x-dbscope-token', token)
        ..contentType = ContentType.json;
      request.write(jsonEncode({'path': File(path).absolute.path}));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw PgliteException("PGlite couldn't save the dump: ${_errorOf(body)}");
      }
    } finally {
      client.close(force: true);
    }
  }

  /// Whether a dump source holds edits no dump has saved yet (a data folder
  /// never does). Throws [PgliteException] when PGlite can't tell, for
  /// instance while a long statement runs.
  Future<bool> hasUnsavedEdits() => _askUnsaved().timeout(
    _kUnsavedTimeout,
    onTimeout: () => throw const PgliteException(
      "PGlite didn't say whether there are unsaved edits in time (a statement may still be running).",
    ),
  );

  Future<bool> _askUnsaved() async {
    final client = HttpClient();
    try {
      final request = await client.get('127.0.0.1', controlPort, '/unsaved');
      request.headers.set('x-dbscope-token', token);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw PgliteException(
          "PGlite couldn't tell whether there are unsaved edits: ${_errorOf(body)}",
        );
      }
      return (jsonDecode(body) as Map<String, Object?>)['unsaved']! as bool;
    } finally {
      client.close(force: true);
    }
  }

  static String _errorOf(String body) {
    try {
      return (jsonDecode(body) as Map<String, Object?>)['error']! as String;
    } on Object {
      return body;
    }
  }
}

/// Starts and stops PGlite servers, one per source, shared by every
/// connection in this window (isolate) and counted by [PgliteLease]: the
/// server stops when its last lease is released.
///
/// Across windows and dbscope processes the Node side keeps it to one server
/// per source too (a lock file in the support folder): a window that finds
/// one running reuses it and never stops it. Like the Cloud SQL proxy, that
/// server goes away when the window that started it closes its connection.
///
/// A started server also stops when dbscope quits or crashes: it watches its
/// stdin, which closes with this process.
class PgliteServers {
  PgliteServers(this._runtime);

  static final instance = PgliteServers(PgliteRuntime());

  final PgliteRuntime _runtime;
  final Map<PgliteSource, _Entry> _entries = {};

  /// A lease on the running server for [source], started if needed. Release
  /// it once when the connection that uses it closes.
  Future<PgliteLease> acquire(PgliteSource source) async {
    var entry = _entries[source];
    if (entry == null || entry.exited) {
      // A server that died on its own is replaced; leases on it still
      // release into their own entry.
      entry = _Entry(_start(source));
      _entries[source] = entry;
    }
    entry.leases++;
    try {
      final started = await entry.started;
      return PgliteLease._(this, entry, started.server);
    } catch (_) {
      entry.leases--;
      if (entry.leases == 0 && identical(_entries[source], entry)) _entries.remove(source);
      rethrow;
    }
  }

  Future<void> _release(_Entry entry, PgliteSource source) async {
    entry.leases--;
    if (entry.leases > 0) return;
    if (identical(_entries[source], entry)) _entries.remove(source);
    await entry.stop();
  }

  Future<_Started> _start(PgliteSource source) async {
    final major = await readPostgresMajor(source);
    final install = await _runtime.ensureInstalled(major);
    final process = await Process.start(
      install.tools.node,
      [
        install.serverScript,
        '--source',
        source.kind.name,
        '--path',
        File(source.path).absolute.path,
        '--locks',
        install.locksFolder.path,
      ],
      workingDirectory: install.folder.path,
    );
    final stderr = StringBuffer();
    process.stderr.transform(utf8.decoder).listen((text) {
      stderr.write(text);
      debugPrint('[pglite] $text');
    });
    final firstLine = Completer<String?>();
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (!firstLine.isCompleted) firstLine.complete(line);
          },
          onDone: () {
            if (!firstLine.isCompleted) firstLine.complete(null);
          },
        );

    final String? line;
    try {
      line = await firstLine.future.timeout(_kStartTimeout);
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      throw PgliteException(
        'PGlite took longer than ${_kStartTimeout.inSeconds} s to open ${source.path}.',
      );
    }
    if (line == null) {
      final exitCode = await process.exitCode;
      throw PgliteException(
        'PGlite stopped before opening ${source.path} (exit $exitCode). '
        '${stderr.toString().trim()}',
      );
    }
    final Map<String, Object?> message;
    try {
      message = jsonDecode(line) as Map<String, Object?>;
    } catch (e) {
      process.kill(ProcessSignal.sigkill);
      throw StateError('pglite_server.mjs printed non-JSON output: $line ($e)');
    }
    final event = message['event'];
    switch (event) {
      case 'ready':
      case 'busy':
        final owned = event == 'ready';
        final server = PgliteServer(
          source: source,
          port: message['port']! as int,
          controlPort: message['controlPort']! as int,
          token: message['token']! as String,
          pid: owned ? process.pid : null,
        );
        return _Started(server, owned ? process : null);
      case 'error':
        await process.exitCode;
        throw PgliteException(message['message']! as String);
      default:
        process.kill(ProcessSignal.sigkill);
        throw StateError('pglite_server.mjs said something unknown: $line');
    }
  }
}

class _Started {
  const _Started(this.server, this.process);
  final PgliteServer server;
  final Process? process;
}

/// One connection's hold on a running server. [release] it exactly once.
class PgliteLease {
  PgliteLease._(this._servers, this._entry, this.server);

  final PgliteServers _servers;
  final _Entry _entry;
  final PgliteServer server;
  var _released = false;

  Future<void> release() async {
    if (_released) throw StateError('PGlite lease on ${server.source.key} released twice');
    _released = true;
    await _servers._release(_entry, server.source);
  }
}

class _Entry {
  _Entry(this.started) {
    unawaited(_watchExit());
  }

  Future<void> _watchExit() async {
    try {
      final process = (await started).process;
      // A reused server belongs to another window; it can't be watched.
      if (process == null) return;
      await process.exitCode;
    } on Object {
      // Failing to start is reported to whoever awaited [started].
    }
    exited = true;
  }

  final Future<_Started> started;
  var leases = 0;

  /// The server this window started has exited (or never started).
  var exited = false;

  Future<void> stop() async {
    final _Started value;
    try {
      value = await started;
    } on Object {
      return; // It never started, so there is nothing to stop.
    }
    final process = value.process;
    if (process == null || exited) return;
    // Closing stdin is the server's signal to close the database and exit.
    try {
      await process.stdin.close();
    } on SocketException {
      // It exited meanwhile; exitCode below returns at once.
    }
    try {
      await process.exitCode.timeout(_kStopTimeout);
    } on TimeoutException {
      debugPrint("[pglite] ${value.server.source.key} didn't stop in time; killing it");
      process.kill(ProcessSignal.sigkill);
      await process.exitCode;
    }
  }
}
