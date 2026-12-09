// Contract, against a real PGlite run in Node: for each supported Postgres
// major, a data folder opens through the plugin as a Postgres executor, reads
// and edits through it, and keeps the edit after it closes. Two connections
// share one server; closing the last one stops the Node process, frees its
// port and removes its lock. A dump opens in memory: edits never touch the
// dump, and Save as writes a new dump that has them. A dump reports unsaved
// edits from its first write until a save (reads don't count); a data folder
// never does.
//
// Needs Node.js 20+ with npm and the internet (the first run installs the
// pinned PGlite releases). Skipped when Node isn't found, like the live
// Postgres tests skip without a server:
//
//   cd packages/dbscope_pglite_plugin && fvm flutter test test/pglite_live_test.dart

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/db/executor.dart';
import 'package:dbscope_pglite_plugin/dbscope_pglite_plugin.dart';
import 'package:dbscope_pglite_plugin/src/node_tools.dart';
import 'package:dbscope_pglite_plugin/src/pglite_runtime.dart';
import 'package:dbscope_pglite_plugin/src/postgres_major.dart';
import 'package:dbscope_postgres_plugin/dbscope_postgres_plugin.dart';
import 'package:flutter_test/flutter_test.dart';

/// Makes a PGlite data folder with one table, run with a major's install.
const _kCreateDatabase = '''
import { PGlite } from '@electric-sql/pglite';
const db = await PGlite.create({ dataDir: process.argv[1] });
await db.exec("CREATE TABLE pets (id int PRIMARY KEY, name text NOT NULL); INSERT INTO pets VALUES (1, 'Rex'), (2, 'Tom');");
await db.close();
''';

Future<String?> _nodeMissing() async {
  try {
    await NodeTools.find();
    return null;
  } on PgliteException catch (e) {
    return e.message;
  }
}

ConnectionProfile _profile(PgliteSource source) =>
    ConnectionProfile(kind: kPgliteKind, name: 'live', extra: source.toExtra());

Future<List<Object?>> _names(DbExecutor executor) async =>
    (await executor.execute('SELECT name FROM pets ORDER BY id')).rows
        .map((row) => row.single)
        .toList();

bool _processRuns(int pid) => Process.runSync('kill', ['-0', '$pid']).exitCode == 0;

Future<bool> _portOpen(int port) async {
  try {
    (await Socket.connect('127.0.0.1', port)).destroy();
    return true;
  } on SocketException {
    return false;
  }
}

String _hashOf(String path) => sha256.convert(File(path).readAsBytesSync()).toString();

Future<void> main() async {
  final skip = await _nodeMissing();
  late Directory temp;
  late PgliteRuntime runtime;
  late PgliteServers servers;
  late PgliteKindPlugin plugin;

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('pglite_live_');
    runtime = PgliteRuntime(
      loadBundled: (path) async => File('js/$path').readAsString(),
      supportFolder: () async => Directory('${temp.path}/support'),
    );
    servers = PgliteServers(runtime);
    plugin = PgliteKindPlugin(servers);
  });
  tearDownAll(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<String> createDatabase(int major) async {
    final install = await runtime.ensureInstalled(major);
    final folder = '${temp.path}/pg$major-data';
    final made = await Process.run(
      install.tools.node,
      ['--input-type=module', '-e', _kCreateDatabase, folder],
      workingDirectory: install.folder.path,
    );
    expect(made.exitCode, 0, reason: '${made.stderr}');
    return folder;
  }

  for (final major in kSupportedPostgresMajors) {
    group('Postgres $major', () {
      late String folder;
      setUpAll(() async => folder = await createDatabase(major));

      test('a data folder opens, reads, edits, and its server stops on close', () async {
        final source = PgliteSource(kind: PgliteSourceKind.directory, path: folder);
        final first = (await plugin.open(_profile(source))).executor as PgliteExecutor;
        final second = (await plugin.open(_profile(source))).executor as PgliteExecutor;
        expect(first, isA<PostgresExecutor>());
        expect(second.lease.server.port, first.lease.server.port, reason: 'one server per source');
        final server = first.lease.server;
        expect(server.pid, isNotNull);

        expect(
          (await first.execute("SELECT current_setting('server_version_num')::int / 10000"))
              .rows
              .single
              .single,
          major,
        );
        expect(await _names(first), ['Rex', 'Tom']);
        final update = await second.execute(
          r'UPDATE pets SET name = $1 WHERE id = $2',
          positional: ['Max', 2],
        );
        expect(update.affectedRows, 1);
        expect(await _names(first), ['Rex', 'Max']);
        expect(await first.hasUnsavedWork(), isFalse, reason: 'a folder is written as it goes');

        await first.close();
        expect(_processRuns(server.pid!), isTrue, reason: 'second connection still open');
        await second.close();
        expect(_processRuns(server.pid!), isFalse);
        expect(await _portOpen(server.port), isFalse);
        expect(Directory('${temp.path}/support/locks').listSync(), isEmpty);

        final reopened = (await plugin.open(_profile(source))).executor;
        expect(await _names(reopened), [
          'Rex',
          'Max',
        ], reason: 'the edit was written to the folder');
        await reopened.close();
      });

      test('another window reuses the running server and never stops it', () async {
        final source = PgliteSource(kind: PgliteSourceKind.directory, path: folder);
        final owner = (await plugin.open(_profile(source))).executor as PgliteExecutor;
        final otherWindow = PgliteKindPlugin(PgliteServers(runtime));
        final guest = (await otherWindow.open(_profile(source))).executor as PgliteExecutor;
        expect(guest.lease.server.port, owner.lease.server.port);
        expect(guest.lease.server.pid, isNull, reason: 'it did not start the server');
        await guest.close();
        expect(await _names(owner), isNotEmpty);
        await owner.close();
        expect(_processRuns(owner.lease.server.pid!), isFalse);
      });

      test('a dump opens in memory, and Save as writes a new dump with the edits', () async {
        final folderSource = PgliteSource(kind: PgliteSourceKind.directory, path: folder);
        final fromFolder = (await plugin.open(_profile(folderSource))).executor as PgliteExecutor;
        final original = '${temp.path}/pg$major.tar.gz';
        await fromFolder.lease.server.saveDump(original);
        await fromFolder.close();
        final originalHash = _hashOf(original);

        final dumpSource = PgliteSource(kind: PgliteSourceKind.dump, path: original);
        final dump = (await plugin.open(_profile(dumpSource))).executor as PgliteExecutor;
        await _names(dump);
        expect(await dump.hasUnsavedWork(), isFalse, reason: 'reads change nothing');
        await dump.execute("INSERT INTO pets VALUES (3, 'Bo')");
        expect(await dump.hasUnsavedWork(), isTrue);
        final saved = '${temp.path}/pg$major-edited.tar.gz';
        await dump.lease.server.saveDump(saved);
        expect(await dump.hasUnsavedWork(), isFalse, reason: 'saved');
        await dump.close();

        expect(_hashOf(original), originalHash, reason: 'the dump itself is never written');
        final reopenedOriginal = (await plugin.open(_profile(dumpSource))).executor;
        expect((await _names(reopenedOriginal)).length, 2);
        await reopenedOriginal.close();
        final reopenedSaved = (await plugin.open(
          _profile(PgliteSource(kind: PgliteSourceKind.dump, path: saved)),
        )).executor;
        expect((await _names(reopenedSaved)).last, 'Bo');
        await reopenedSaved.close();
      });
    }, skip: skip);
  }

  test('a folder that is not a PGlite database is refused before Node starts', () async {
    final empty = Directory('${temp.path}/empty')..createSync();
    await expectLater(
      plugin.open(_profile(PgliteSource(kind: PgliteSourceKind.directory, path: empty.path))),
      throwsA(
        isA<PgliteException>().having((e) => e.message, 'message', contains('no PG_VERSION')),
      ),
    );
  });
}
