// Contract: the app bundles the PGlite plugin's Node side (the server script
// and every supported major's pinned package files) where the plugin loads
// them at runtime, and the desktop build includes the plugin (the web build's list,
// `platform_plugins_web.dart`, has no PGlite: it can't start Node).

import 'package:dbscope/plugins/platform_plugins.dart';
import 'package:dbscope_pglite_plugin/dbscope_pglite_plugin.dart';
import 'package:dbscope_pglite_plugin/src/pglite_runtime.dart';
import 'package:dbscope_pglite_plugin/src/postgres_major.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the Node side is in the app bundle', () async {
    expect(await loadBundledJsAsset('pglite_server.mjs'), contains('PGLiteSocketServer'));
    for (final major in kSupportedPostgresMajors) {
      expect(await loadBundledJsAsset('pg$major/package.json'), contains('@electric-sql/pglite'));
      expect(await loadBundledJsAsset('pg$major/package-lock.json'), contains('lockfileVersion'));
    }
  });

  test('the desktop build includes the PGlite plugin', () {
    expect(platformConnectionPlugins().whereType<PglitePlugin>(), hasLength(1));
  });
}
