// Desktop sign-in: a one-shot HTTP server on 127.0.0.1 at a port the OS
// picks, and the system browser. The redirect URI is
// http://127.0.0.1:<port>/callback; RFC 8252 §7.3 requires authorization
// servers to accept any port on a loopback redirect, so publishers register
// it once. A loopback server needs no URL scheme registered with macOS.

import 'dart:async';
import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import '../sign_in_request.dart';

/// How long the browser has to come back before dbscope stops waiting.
const _kSignInTimeout = Duration(minutes: 5);

const _kCallbackPath = '/callback';

const _kDonePage = '''
<!doctype html><meta charset="utf-8"><title>dbscope</title>
<body style="font-family: system-ui, sans-serif; padding: 3em">
<h1>Back to dbscope</h1><p>You can close this tab and return to dbscope.</p>
''';

/// Opens the URL [authorizeUrlFor] builds in the system browser and returns
/// the callback URL the browser was sent back to, with its redirect URI.
Future<({Uri callback, Uri redirectUri})> signInInBrowser(
  Uri Function(Uri redirectUri) authorizeUrlFor,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  try {
    final redirectUri = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: _kCallbackPath,
    );
    final opened = await launchUrl(
      authorizeUrlFor(redirectUri),
      mode: LaunchMode.externalApplication,
    );
    if (!opened) {
      throw const SignInException('dbscope could not open your web browser to sign in.');
    }
    final HttpRequest request;
    try {
      // Browsers also ask for /favicon.ico; only the callback counts.
      request = await server
          .firstWhere((request) {
            if (request.uri.path == _kCallbackPath) return true;
            request.response.statusCode = HttpStatus.notFound;
            unawaited(request.response.close());
            return false;
          })
          .timeout(_kSignInTimeout);
    } on TimeoutException {
      throw const SignInException(
        'Sign-in timed out: the browser did not come back to dbscope within 5 minutes.',
      );
    }
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.html
      ..write(_kDonePage);
    await request.response.close();
    return (callback: request.requestedUri, redirectUri: redirectUri);
  } finally {
    await server.close(force: true);
  }
}
