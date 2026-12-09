// Contract: a PGlite profile carries its source as two plain strings in
// `extra` ("source": "directory" | "dump", "path"), so anything that can
// describe a profile can describe one. Reading a profile that lacks either,
// or names another source, refuses with a plain message instead of opening
// something else. The dump action suggests a new file name, never the dump's
// own.

import 'package:dbscope/connection/profile.dart';
import 'package:dbscope_pglite_plugin/dbscope_pglite_plugin.dart';
import 'package:dbscope_pglite_plugin/src/save_dump_action.dart';
import 'package:flutter_test/flutter_test.dart';

ConnectionProfile _profile(Map<String, Object?> extra, {String kind = kPgliteKind}) =>
    ConnectionProfile(kind: kind, name: 'test', extra: extra);

void main() {
  test('a source survives a round trip through a profile', () {
    for (final kind in PgliteSourceKind.values) {
      final source = PgliteSource(kind: kind, path: '/data/app');
      final profile = _profile(source.toExtra());
      expect(PgliteSource.fromProfile(profile), source);
    }
  });

  test('the profile fields are plain JSON strings', () {
    const source = PgliteSource(kind: PgliteSourceKind.dump, path: '/tmp/app.tar.gz');
    expect(source.toExtra(), {'source': 'dump', 'path': '/tmp/app.tar.gz'});
    final reloaded = ConnectionProfile.fromJson(_profile(source.toExtra()).toJson(), '');
    expect(PgliteSource.fromProfile(reloaded), source);
  });

  test('refuses a profile with no path', () {
    expect(
      () => PgliteSource.fromProfile(_profile({'source': 'directory'})),
      throwsA(isA<PgliteException>().having((e) => e.message, 'message', contains('no path'))),
    );
    expect(
      () => PgliteSource.fromProfile(_profile({'source': 'directory', 'path': '  '})),
      throwsA(isA<PgliteException>()),
    );
  });

  test('refuses a source it does not know', () {
    expect(
      () => PgliteSource.fromProfile(_profile({'source': 'socket', 'path': '/x'})),
      throwsA(
        isA<PgliteException>().having(
          (e) => e.message,
          'message',
          contains('"directory" or "dump"'),
        ),
      ),
    );
    expect(
      () => PgliteSource.fromProfile(_profile({'path': '/x'})),
      throwsA(isA<PgliteException>()),
    );
  });

  test('refuses a profile of another kind', () {
    expect(
      () => PgliteSource.fromProfile(_profile({'source': 'dump', 'path': '/x'}, kind: 'postgres')),
      throwsStateError,
    );
  });

  test('Save as suggests a new name, not the dump being edited', () {
    expect(
      suggestedDumpName(const PgliteSource(kind: PgliteSourceKind.dump, path: '/d/app.tar.gz')),
      'app-edited.tar.gz',
    );
    expect(
      suggestedDumpName(const PgliteSource(kind: PgliteSourceKind.dump, path: '/d/app.tgz')),
      'app-edited.tar.gz',
    );
    expect(
      suggestedDumpName(const PgliteSource(kind: PgliteSourceKind.directory, path: '/d/pgdata/')),
      'pgdata.tar.gz',
    );
  });
}
