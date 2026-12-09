// Contract: the PGlite install is chosen by the database's own PG_VERSION
// (a data folder's file, or the top-level entry of a dump tarball, gzipped or
// not). A folder or file that isn't a PGlite database, or one made by a
// Postgres major dbscope has no PGlite for, is refused with a plain message
// before anything starts.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbscope_pglite_plugin/dbscope_pglite_plugin.dart';
import 'package:dbscope_pglite_plugin/src/postgres_major.dart';
import 'package:flutter_test/flutter_test.dart';

/// A minimal ustar archive of [files] (name → text).
Uint8List _tar(Map<String, String> files) {
  final out = BytesBuilder();
  for (final file in files.entries) {
    final data = utf8.encode(file.value);
    final header = Uint8List(512);
    header.setAll(0, latin1.encode(file.key));
    header.setAll(100, latin1.encode('0000644\x00'));
    header.setAll(124, latin1.encode('${data.length.toRadixString(8).padLeft(11, '0')}\x00'));
    header.setAll(257, latin1.encode('ustar\x00'));
    out
      ..add(header)
      ..add(data)
      ..add(Uint8List((512 - data.length % 512) % 512));
  }
  out.add(Uint8List(1024));
  return out.toBytes();
}

Matcher _refusal(String text) =>
    throwsA(isA<PgliteException>().having((e) => e.message, 'message', contains(text)));

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('pglite_major_'));
  tearDown(() => temp.deleteSync(recursive: true));

  PgliteSource folder(String name) =>
      PgliteSource(kind: PgliteSourceKind.directory, path: '${temp.path}/$name');
  PgliteSource dump(String name) =>
      PgliteSource(kind: PgliteSourceKind.dump, path: '${temp.path}/$name');

  test("reads a data folder's PG_VERSION", () async {
    Directory('${temp.path}/pgdata').createSync();
    File('${temp.path}/pgdata/PG_VERSION').writeAsStringSync('18\n');
    expect(await readPostgresMajor(folder('pgdata')), 18);
  });

  test('reads PG_VERSION from a gzipped dump and from a plain tar', () async {
    final tar = _tar({'/base/1/PG_VERSION': '17\n', '/PG_VERSION': '19\n'});
    File('${temp.path}/a.tar.gz').writeAsBytesSync(gzip.encode(tar));
    File('${temp.path}/a.tar').writeAsBytesSync(tar);
    expect(await readPostgresMajor(dump('a.tar.gz')), 19);
    expect(await readPostgresMajor(dump('a.tar')), 19);
  });

  test('refuses a folder that is missing or is not a PGlite database', () async {
    await expectLater(readPostgresMajor(folder('nope')), _refusal("doesn't exist"));
    Directory('${temp.path}/empty').createSync();
    await expectLater(readPostgresMajor(folder('empty')), _refusal('no PG_VERSION file'));
  });

  test('refuses a dump that is missing or is not a PGlite dump', () async {
    await expectLater(readPostgresMajor(dump('nope.tar.gz')), _refusal("doesn't exist"));
    File('${temp.path}/notes.txt').writeAsStringSync('hello');
    await expectLater(readPostgresMajor(dump('notes.txt')), _refusal("isn't a PGlite dump"));
    File('${temp.path}/other.tar.gz').writeAsBytesSync(gzip.encode(_tar({'/x': 'y'})));
    await expectLater(readPostgresMajor(dump('other.tar.gz')), _refusal("isn't a PGlite dump"));
    File('${temp.path}/broken.tar.gz').writeAsBytesSync([0x1f, 0x8b, 1, 2, 3]);
    await expectLater(readPostgresMajor(dump('broken.tar.gz')), _refusal('damaged gzip'));
  });

  test('refuses a Postgres major it has no PGlite for, naming the ones it has', () async {
    Directory('${temp.path}/old').createSync();
    File('${temp.path}/old/PG_VERSION').writeAsStringSync('16\n');
    await expectLater(
      readPostgresMajor(folder('old')),
      _refusal('Postgres 16. dbscope opens PGlite databases from Postgres 17, 18, 19'),
    );
  });

  test('every supported major has a pinned install in js/', () {
    for (final major in kSupportedPostgresMajors) {
      final package = jsonDecode(File('js/pg$major/package.json').readAsStringSync()) as Map;
      final lock = jsonDecode(File('js/pg$major/package-lock.json').readAsStringSync()) as Map;
      final dependencies = package['dependencies'] as Map;
      final pinned = (lock['packages'] as Map)['node_modules/@electric-sql/pglite'] as Map;
      expect(pinned['version'], dependencies['@electric-sql/pglite'], reason: 'pg$major lock');
      expect(
        RegExp(r'^\d+\.\d+\.\d+$').hasMatch(dependencies['@electric-sql/pglite'] as String),
        isTrue,
      );
    }
  });
}
