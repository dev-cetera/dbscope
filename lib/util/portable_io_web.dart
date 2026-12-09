// Web stubs. Connection-link import/export is desktop-only; these throw /
// return null so the app still compiles for web.

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

Future<void> writeTextFile(String path, String content) async =>
    throw UnsupportedError('Writing files is not supported on web.');

String? envValue(String key) => null;

/// A browser has no process environment. Empty (not a throw) because
/// "nothing set" is the true answer: there is no launcher to set anything.
Map<String, String> processEnvironment() => const {};

/// The global web/index.html puts the page link's fragment in, before
/// Flutter starts.
const _kLaunchLinkFragmentGlobal = 'dbscopeLaunchFragment';

/// The fragment of the link that opened this page (without the `#`), or
/// null when it had none. web/index.html has already taken it out of the
/// address bar and the history, so a secret in it (a quick connect address)
/// is never in a bookmark, a shared link or a reload; this takes it out of
/// the page too, so it is read once.
String? takeLaunchLinkFragment() {
  final value = globalContext[_kLaunchLinkFragmentGlobal];
  if (value == null) return null;
  globalContext.delete(_kLaunchLinkFragmentGlobal.toJS);
  if (!value.isA<JSString>()) {
    throw StateError('window.$_kLaunchLinkFragmentGlobal is not a string.');
  }
  return (value as JSString).toDart;
}

Future<String> readTextFile(String path) async =>
    throw UnsupportedError('Reading files is not supported on web.');

String parentDirectory(String path) {
  final index = path.lastIndexOf('/');
  return index < 0 ? '' : path.substring(0, index);
}

String resolveRelativePath(String directory, String relative) =>
    relative.startsWith('/') ? relative : '$directory/$relative';
