// dbscope is a general database tool: no file names one service that uses
// it. A service plugs in through a manifest, a connection offer or a
// metadata file it serves itself, never through code, docs or tests here.
//
// The guard reads every tracked file. The changelog is the one exception:
// its dated entries are history and are never edited.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Names that must not appear, built so this file doesn't hold them.
final List<String> _forbidden = [
  ['comp', 'ledo'].join(),
];

/// History, never edited.
const _history = {'CHANGELOG'};

void main() {
  test('no tracked file names a service that uses dbscope', () {
    final listed = Process.runSync('git', ['ls-files', '-z']);
    expect(listed.exitCode, 0, reason: '${listed.stderr}');
    final paths = (listed.stdout as String).split('\u0000').where((p) => p.isNotEmpty);
    final hits = <String>[];
    for (final path in paths) {
      if (_history.any(path.startsWith)) continue;
      final file = File(path);
      // A file deleted in the working tree but still tracked.
      if (!file.existsSync()) continue;
      final text = utf8.decode(file.readAsBytesSync(), allowMalformed: true).toLowerCase();
      final lowerPath = path.toLowerCase();
      for (final name in _forbidden) {
        if (lowerPath.contains(name) || text.contains(name)) hits.add('$path: "$name"');
      }
    }
    expect(hits, isEmpty);
  });
}
