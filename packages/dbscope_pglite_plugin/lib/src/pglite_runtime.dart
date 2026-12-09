import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'node_tools.dart';
import 'pglite_source.dart';

/// Reads one file of the package's `js/` folder, by its path inside it
/// (`pglite_server.mjs`, `pg18/package.json`).
typedef BundledJsLoader = Future<String> Function(String relativePath);

/// Loads the `js/` files from the app's assets.
Future<String> loadBundledJsAsset(String relativePath) =>
    rootBundle.loadString('packages/dbscope_pglite_plugin/js/$relativePath');

/// dbscope's own folder for PGlite: the npm installs and the lock files that
/// keep one server per database. `<Application Support>/pglite` on macOS.
Future<Directory> defaultPgliteSupportFolder() async =>
    Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}pglite');

/// A ready install of PGlite for one Postgres major.
class PgliteInstall {
  const PgliteInstall({required this.tools, required this.folder, required this.locksFolder});
  final NodeTools tools;
  final Directory folder;
  final Directory locksFolder;

  String get serverScript => '${folder.path}${Platform.pathSeparator}pglite_server.mjs';
}

/// How the Node side ships: `js/pglite_server.mjs` plus, per Postgres major,
/// a pinned `package.json` and `package-lock.json`. On first use for a major,
/// they are copied into `<support>/runtimes/pg<major>-<hash>` and installed
/// there with `npm ci`, which needs the internet once. The hash covers the
/// three files, so a dbscope update that changes them installs afresh.
class PgliteRuntime {
  PgliteRuntime({
    BundledJsLoader? loadBundled,
    Future<Directory> Function()? supportFolder,
    Future<NodeTools> Function()? findTools,
  }) : _loadBundled = loadBundled ?? loadBundledJsAsset,
       _supportFolder = supportFolder ?? defaultPgliteSupportFolder,
       _findTools = findTools ?? NodeTools.find;

  final BundledJsLoader _loadBundled;
  final Future<Directory> Function() _supportFolder;
  final Future<NodeTools> Function() _findTools;

  /// Installs in progress in this window, so two connections opening at
  /// once don't both run npm.
  final Map<int, Future<PgliteInstall>> _installing = {};

  Future<PgliteInstall> ensureInstalled(int postgresMajor) {
    final pending = _installing[postgresMajor];
    if (pending != null) return pending;
    final install = _install(postgresMajor);
    _installing[postgresMajor] = install;
    unawaited(_forgetIfFailed(postgresMajor, install));
    return install;
  }

  /// Lets the next connect try again after a failed install (once the user
  /// has installed Node, say). The failure itself reaches the caller.
  Future<void> _forgetIfFailed(int major, Future<PgliteInstall> install) async {
    try {
      await install;
    } on Object {
      _installing.remove(major)?.ignore();
    }
  }

  Future<PgliteInstall> _install(int major) async {
    final tools = await _findTools();
    final files = {
      'pglite_server.mjs': await _loadBundled('pglite_server.mjs'),
      'package.json': await _loadBundled('pg$major/package.json'),
      'package-lock.json': await _loadBundled('pg$major/package-lock.json'),
    };
    final hash = sha256
        .convert(utf8.encode(files.entries.map((file) => '${file.key}\n${file.value}').join('\n')))
        .toString()
        .substring(0, 12);
    final support = await _supportFolder();
    final runtimes = Directory('${support.path}/runtimes');
    final locks = Directory('${support.path}/locks');
    await locks.create(recursive: true);
    final folder = Directory('${runtimes.path}/pg$major-$hash');
    if (File('${folder.path}/$_kInstalledMarker').existsSync()) {
      return PgliteInstall(tools: tools, folder: folder, locksFolder: locks);
    }

    // Install into a private folder and rename it into place, so another
    // window never sees a half-installed one.
    final staging = Directory(
      '${runtimes.path}/pg$major-$hash.installing-$pid-${Random().nextInt(1 << 32)}',
    );
    await staging.create(recursive: true);
    try {
      for (final file in files.entries) {
        await File('${staging.path}/${file.key}').writeAsString(file.value);
      }
      final npm = await Process.run(
        tools.npm,
        ['ci', '--omit=dev', '--ignore-scripts', '--no-audit', '--no-fund'],
        workingDirectory: staging.path,
        environment: tools.environment,
      );
      if (npm.exitCode != 0) {
        throw PgliteException(
          "dbscope couldn't install PGlite with npm (exit ${npm.exitCode}). It "
          'does this once, on first use, so it needs the internet. npm said: '
          '${_tail('${npm.stderr}'.trim())}',
        );
      }
      await File('${staging.path}/$_kInstalledMarker').writeAsString('');
      try {
        await staging.rename(folder.path);
      } on FileSystemException {
        // Another window finished the same install first; use that one.
        if (!File('${folder.path}/$_kInstalledMarker').existsSync()) rethrow;
        await staging.delete(recursive: true);
      }
    } catch (_) {
      if (staging.existsSync()) await staging.delete(recursive: true);
      rethrow;
    }
    return PgliteInstall(tools: tools, folder: folder, locksFolder: locks);
  }
}

const _kInstalledMarker = '.dbscope-installed';

String _tail(String text, [int max = 800]) =>
    text.length <= max ? text : '…${text.substring(text.length - max)}';
