import 'dart:io';

import 'package:dbscope/util/shell_env.dart';

import 'pglite_source.dart';

/// Oldest Node.js major the pinned PGlite releases run on.
const kMinimumNodeMajor = 20;

const _kInstallNodeHint =
    'Install it from https://nodejs.org (or run `brew install node`), then '
    'connect again.';

/// The `node` and `npm` programs dbscope runs PGlite with.
class NodeTools {
  const NodeTools({required this.node, required this.npm});

  final String node;
  final String npm;

  /// Folders to look for `node` and `npm` in. An app opened from the Finder
  /// gets a minimal PATH, so this adds the shell profile's PATH and the usual
  /// install places (Homebrew, nvm, Volta) to the process's.
  static List<String> searchFolders() {
    final separator = Platform.isWindows ? ';' : ':';
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
    return <String>[
      ...(Platform.environment['PATH'] ?? '').split(separator),
      ...(ShellEnv.instance.fileValue('PATH') ?? '').split(separator),
      '/opt/homebrew/bin',
      '/usr/local/bin',
      '/usr/bin',
      if (home.isNotEmpty) ...[
        ..._nvmFolders('$home/.nvm/versions/node'),
        '$home/.volta/bin',
        '$home/.local/bin',
      ],
    ].where((folder) => folder.isNotEmpty).toSet().toList();
  }

  /// nvm's installs, newest version first.
  static List<String> _nvmFolders(String root) {
    final directory = Directory(root);
    if (!directory.existsSync()) return const [];
    final versions = directory.listSync().whereType<Directory>().toList()
      ..sort((a, b) => _compareVersions(b.path.split('/').last, a.path.split('/').last));
    return [for (final version in versions) '${version.path}/bin'];
  }

  static int _compareVersions(String a, String b) {
    final left = parseNodeVersion(a) ?? const [0];
    final right = parseNodeVersion(b) ?? const [0];
    for (var i = 0; i < left.length && i < right.length; i++) {
      if (left[i] != right[i]) return left[i].compareTo(right[i]);
    }
    return left.length.compareTo(right.length);
  }

  /// Finds `node` (version [kMinimumNodeMajor] or newer) and `npm` in
  /// [folders]. Refuses with what to install when either is missing.
  static Future<NodeTools> find({List<String>? folders}) async {
    final searched = folders ?? searchFolders();
    final node = _firstIn(searched, 'node');
    if (node == null) {
      throw const PgliteException(
        'Opening a PGlite database needs Node.js $kMinimumNodeMajor or newer, '
        "and dbscope couldn't find it. $_kInstallNodeHint",
      );
    }
    final versionRun = await Process.run(node, ['--version']);
    final version = (versionRun.stdout as String).trim();
    final major = parseNodeVersion(version)?.first;
    if (versionRun.exitCode != 0 || major == null) {
      throw PgliteException(
        "$node --version didn't say which Node.js it is, so dbscope can't "
        'run PGlite with it. $_kInstallNodeHint',
      );
    }
    if (major < kMinimumNodeMajor) {
      throw PgliteException(
        'Opening a PGlite database needs Node.js $kMinimumNodeMajor or newer, '
        'and $node is $version. $_kInstallNodeHint',
      );
    }
    // npm normally sits beside the node it came with; prefer that one.
    final nodeFolder = File(node).parent.path;
    final npm = _firstIn([nodeFolder, ...searched], 'npm');
    if (npm == null) {
      throw const PgliteException(
        'dbscope found Node.js but not npm, which it uses to install PGlite '
        'the first time. npm comes with Node.js. $_kInstallNodeHint',
      );
    }
    return NodeTools(node: node, npm: npm);
  }

  /// The environment to run npm in: npm is a Node script, so the folder of
  /// the [node] dbscope found goes first on its PATH.
  Map<String, String> get environment {
    final separator = Platform.isWindows ? ';' : ':';
    return {
      'PATH': [File(node).parent.path, ...searchFolders()].join(separator),
    };
  }

  static String? _firstIn(List<String> folders, String name) {
    final names = Platform.isWindows ? ['$name.exe', '$name.cmd', name] : [name];
    for (final folder in folders) {
      for (final candidate in names) {
        final path = '$folder${Platform.pathSeparator}$candidate';
        if (File(path).existsSync()) return path;
      }
    }
    return null;
  }
}

/// `v24.7.0` → `[24, 7, 0]`. Null when [text] isn't a version.
List<int>? parseNodeVersion(String text) {
  final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(text.trim());
  if (match == null) return null;
  return [for (var group = 1; group <= 3; group++) int.parse(match.group(group)!)];
}
