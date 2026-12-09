// Web sign-in: a popup window. The redirect URI is the page dbscope is
// served from (query and fragment removed), so a publisher registers the
// dbscope web app's own address. Once the popup is back on that origin,
// dbscope reads its URL and closes it. Until then reading it throws, since
// the browser hides a cross-origin page's address.
//
// The popup must open in the same event as the user's click, before any
// `await`, or the browser blocks it: callers start this straight from a
// button handler.

import 'dart:async';

import 'package:web/web.dart' as web;

import '../sign_in_request.dart';

/// How long the popup has to come back before dbscope stops waiting.
const _kSignInTimeout = Duration(minutes: 5);

/// How often dbscope looks at the popup's address.
const _kPollInterval = Duration(milliseconds: 300);

/// Opens the URL [authorizeUrlFor] builds in a popup and returns the
/// callback URL the popup was sent back to, with its redirect URI.
Future<({Uri callback, Uri redirectUri})> signInInBrowser(
  Uri Function(Uri redirectUri) authorizeUrlFor,
) {
  final page = Uri.base;
  final redirectUri = Uri(scheme: page.scheme, host: page.host, port: page.port, path: page.path);
  final popup = web.window.open(
    authorizeUrlFor(redirectUri).toString(),
    'dbscope-sign-in',
    'popup,width=520,height=720',
  );
  if (popup == null) {
    return Future.error(
      const SignInException(
        'The browser blocked the sign-in window. Allow pop-ups for this site and try again.',
      ),
    );
  }
  final completer = Completer<({Uri callback, Uri redirectUri})>();
  final started = DateTime.now();
  Timer.periodic(_kPollInterval, (timer) {
    if (popup.closed) {
      timer.cancel();
      completer.completeError(
        const SignInException('The sign-in window was closed before sign-in finished.'),
      );
      return;
    }
    if (DateTime.now().difference(started) > _kSignInTimeout) {
      timer.cancel();
      popup.close();
      completer.completeError(const SignInException('Sign-in timed out after 5 minutes.'));
      return;
    }
    final String href;
    try {
      href = popup.location.href;
    } catch (_) {
      // Still on the sign-in site: its address is hidden from dbscope.
      return;
    }
    final current = Uri.parse(href);
    if (current.origin != redirectUri.origin || current.path != redirectUri.path) return;
    if (!current.queryParameters.containsKey(AuthorizeKeys.state)) return;
    timer.cancel();
    popup.close();
    completer.complete((callback: current, redirectUri: redirectUri));
  });
  return completer.future;
}
