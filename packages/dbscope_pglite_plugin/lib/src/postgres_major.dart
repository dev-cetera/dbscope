import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'pglite_source.dart';

/// Postgres majors dbscope can open, each with the PGlite release pinned in
/// `js/pg<major>/package.json`. A PGlite database only opens in a PGlite built
/// on the same Postgres major, so dbscope picks the install by the database's
/// `PG_VERSION`.
const kSupportedPostgresMajors = [17, 18, 19];

/// The Postgres major a PGlite source was made by, from its `PG_VERSION`
/// file. Refuses a source that is missing, isn't a PGlite database, or was
/// made by a Postgres dbscope has no PGlite for.
Future<int> readPostgresMajor(PgliteSource source) async {
  final text = switch (source.kind) {
    PgliteSourceKind.directory => await _pgVersionOfDirectory(source.path),
    PgliteSourceKind.dump => await _pgVersionOfDump(source.path),
  };
  final major = int.tryParse(text.trim());
  if (major == null) {
    throw PgliteException(
      '${source.path} has a PG_VERSION of "${text.trim()}", which isn\'t a '
      'Postgres version.',
    );
  }
  if (!kSupportedPostgresMajors.contains(major)) {
    throw PgliteException(
      '${source.path} was made by a PGlite on Postgres $major. dbscope opens '
      'PGlite databases from Postgres ${kSupportedPostgresMajors.join(', ')}.',
    );
  }
  return major;
}

Future<String> _pgVersionOfDirectory(String path) async {
  if (!Directory(path).existsSync()) {
    throw PgliteException("The folder $path doesn't exist.");
  }
  final file = File('$path${Platform.pathSeparator}PG_VERSION');
  if (!file.existsSync()) {
    throw PgliteException(
      "$path isn't a PGlite data folder (it has no PG_VERSION file).",
    );
  }
  return file.readAsString();
}

Future<String> _pgVersionOfDump(String path) async {
  final file = File(path);
  if (!file.existsSync()) {
    throw PgliteException("The dump file $path doesn't exist.");
  }
  final bytes = await file.readAsBytes();
  final text = pgVersionInTar(_isGzip(bytes) ? _gunzip(bytes, path) : bytes);
  if (text == null) {
    throw PgliteException(
      "$path isn't a PGlite dump (no PG_VERSION inside it). A dump is the "
      "file PGlite's dumpDataDir() makes.",
    );
  }
  return text;
}

bool _isGzip(Uint8List bytes) => bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;

Uint8List _gunzip(Uint8List bytes, String path) {
  try {
    return Uint8List.fromList(gzip.decode(bytes));
  } on FormatException {
    throw PgliteException("$path isn't a PGlite dump (it is a damaged gzip file).");
  }
}

/// The text of the top-level `PG_VERSION` entry of a tar archive, or null
/// when the archive has none (or isn't a tar). `dumpDataDir()` names it
/// `/PG_VERSION`; `PG_VERSION` and `./PG_VERSION` are accepted too.
String? pgVersionInTar(Uint8List tar) {
  const block = 512;
  var offset = 0;
  while (offset + block <= tar.length) {
    final header = Uint8List.sublistView(tar, offset, offset + block);
    if (header.every((byte) => byte == 0)) return null; // end of archive
    final name = _tarString(header, 0, 100);
    final size = int.tryParse(_tarString(header, 124, 12).trim(), radix: 8);
    if (size == null) return null; // not a tar header
    final dataStart = offset + block;
    if (const {'/PG_VERSION', 'PG_VERSION', './PG_VERSION'}.contains(name)) {
      if (dataStart + size > tar.length) return null;
      return utf8.decode(Uint8List.sublistView(tar, dataStart, dataStart + size));
    }
    offset = dataStart + (size + block - 1) ~/ block * block;
  }
  return null;
}

String _tarString(Uint8List header, int start, int length) {
  final field = Uint8List.sublistView(header, start, start + length);
  final end = field.indexOf(0);
  return latin1.decode(end == -1 ? field : Uint8List.sublistView(field, 0, end));
}
