// Contract: opening PGlite needs `node` (20 or newer) and `npm`. When either
// is missing or Node is too old, dbscope refuses with a plain message saying
// what to install, never a crash. A failed npm install says why and leaves
// no half-installed folder behind, and the next connect tries again.

import 'dart:io';

import 'package:dbscope_pglite_plugin/dbscope_pglite_plugin.dart';
import 'package:dbscope_pglite_plugin/src/node_tools.dart';
import 'package:dbscope_pglite_plugin/src/pglite_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher _refusal(String text) =>
    throwsA(isA<PgliteException>().having((e) => e.message, 'message', contains(text)));

/// Writes an executable shell script called [name] into [folder].
void _script(Directory folder, String name, String body) {
  final file = File('${folder.path}/$name')..writeAsStringSync('#!/bin/sh\n$body\n');
  Process.runSync('chmod', ['+x', file.path]);
}

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('pglite_node_'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('parses node --version', () {
    expect(parseNodeVersion('v24.7.0\n'), [24, 7, 0]);
    expect(parseNodeVersion('20.1.2'), [20, 1, 2]);
    expect(parseNodeVersion('node'), isNull);
  });

  test('missing Node says what to install', () async {
    await expectLater(
      NodeTools.find(folders: [temp.path]),
      _refusal(
        "needs Node.js 20 or newer, and dbscope couldn't find it. Install it from https://nodejs.org",
      ),
    );
  });

  test('an old Node says which one it found', () async {
    _script(temp, 'node', 'echo v18.19.0');
    _script(temp, 'npm', 'exit 0');
    await expectLater(NodeTools.find(folders: [temp.path]), _refusal('is v18.19.0'));
  });

  test('Node without npm says npm is missing', () async {
    _script(temp, 'node', 'echo v22.0.0');
    await expectLater(NodeTools.find(folders: [temp.path]), _refusal('not npm'));
  });

  test('finds node and the npm beside it', () async {
    _script(temp, 'node', 'echo v22.0.0');
    _script(temp, 'npm', 'exit 0');
    final tools = await NodeTools.find(folders: [temp.path]);
    expect(tools.node, '${temp.path}/node');
    expect(tools.npm, '${temp.path}/npm');
  });

  test('a failed npm install says why, cleans up and is retried', () async {
    final bin = Directory('${temp.path}/bin')..createSync();
    _script(bin, 'node', 'echo v22.0.0');
    _script(bin, 'npm', 'echo "network unreachable" >&2; exit 1');
    final support = Directory('${temp.path}/support');
    var attempts = 0;
    final runtime = PgliteRuntime(
      loadBundled: (path) async => File('js/$path').readAsString(),
      supportFolder: () async => support,
      findTools: () {
        attempts++;
        return NodeTools.find(folders: [bin.path]);
      },
    );
    await expectLater(runtime.ensureInstalled(19), _refusal('network unreachable'));
    expect(Directory('${support.path}/runtimes').listSync(), isEmpty);
    await expectLater(runtime.ensureInstalled(19), _refusal('it needs the internet'));
    expect(attempts, 2);
  });
}
