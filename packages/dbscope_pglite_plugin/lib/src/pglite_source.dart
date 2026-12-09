import 'package:dbscope/connection/profile.dart';
import 'package:flutter/foundation.dart' show immutable;

/// Kind id saved in `ConnectionProfile.kind` for PGlite connections.
const kPgliteKind = 'pglite';

/// What a PGlite profile opens. Saved in `ConnectionProfile.extra` under
/// [PgliteSource.sourceKey] by its [name], so these names are a file format.
enum PgliteSourceKind {
  /// A PGlite data directory on disk. Edits are written to it.
  directory,

  /// A `dumpDataDir()` tarball. It is loaded into memory; edits stay there
  /// until the user saves a new dump with File ▸ Save PGlite dump as….
  dump,
}

/// Something the user can fix (a wrong path, Node missing). Its message is
/// shown as it is, so it is plain words.
class PgliteException implements Exception {
  const PgliteException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The database a PGlite profile points at. A profile carries it as two plain
/// strings in `extra`, so anything that can describe a connection profile
/// (a connection link, a quick-connect offer) can describe this one:
///
/// ```json
/// {"kind": "pglite", "extra": {"source": "directory", "path": "/abs/path"}}
/// ```
@immutable
class PgliteSource {
  const PgliteSource({required this.kind, required this.path});

  /// Reads the source from a PGlite profile. Refuses one that isn't complete,
  /// so a broken profile fails with a reason instead of opening something
  /// else.
  factory PgliteSource.fromProfile(ConnectionProfile profile) {
    if (profile.kind != kPgliteKind) {
      throw StateError('Not a PGlite profile (kind "${profile.kind}")');
    }
    final rawKind = profile.extra[sourceKey];
    final kind = PgliteSourceKind.values.where((value) => value.name == rawKind).firstOrNull;
    if (kind == null) {
      throw PgliteException(
        'This PGlite connection says its source is "$rawKind"; it must be '
        '"directory" or "dump". Edit the connection and choose one.',
      );
    }
    final rawPath = profile.extra[pathKey];
    if (rawPath is! String || rawPath.trim().isEmpty) {
      throw const PgliteException(
        'This PGlite connection has no path. Edit the connection and choose '
        'a data folder or a dump file.',
      );
    }
    return PgliteSource(kind: kind, path: rawPath.trim());
  }

  static const sourceKey = 'source';
  static const pathKey = 'path';

  final PgliteSourceKind kind;

  /// Absolute path of the data directory or dump file.
  final String path;

  Map<String, Object?> toExtra() => {sourceKey: kind.name, pathKey: path};

  /// Identifies the running server for this source within one window.
  String get key => '${kind.name}:$path';

  @override
  bool operator ==(Object other) =>
      other is PgliteSource && other.kind == kind && other.path == path;

  @override
  int get hashCode => Object.hash(kind, path);
}
