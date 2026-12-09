// Fetching a connection offer from its address. The address carries a
// secret in its path, so no message here ever repeats it: they name only
// the host and port.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'offer.dart';

/// How long one fetch may take. Long, because the tool serving the offer
/// may first ask its user to confirm (a passkey tap in a browser, say).
const kOfferFetchTimeout = Duration(minutes: 3);

/// An offer bigger than this is refused unread: a real one is well under
/// a kilobyte.
const int _kMaxOfferBytes = 64 * 1024;

/// The key of the plain sentence a tool sends with a refusal.
const kOfferErrorKey = 'error';

/// The address the user typed, checked before anything is fetched. An
/// address with no scheme is read as `http://`, so `127.0.0.1:5000/…`
/// works as printed.
Uri parseOfferAddress(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    throw const QuickConnectException('Enter the address.');
  }
  final Uri address;
  try {
    address = Uri.parse(trimmed.contains('://') ? trimmed : 'http://$trimmed');
  } on FormatException {
    throw const QuickConnectException('That is not an address.');
  }
  checkOfferAddress(address);
  return address;
}

/// Refuses an address an offer may not come from: anything but `https`,
/// except plain `http` on this computer, where a tool on the same machine
/// serves it (nothing crosses a network).
void checkOfferAddress(Uri address) {
  final isHttps = address.scheme == 'https' && address.host.isNotEmpty;
  final isLoopbackHttp = address.scheme == 'http' && isLoopbackHost(address.host);
  if (!isHttps && !isLoopbackHttp) {
    throw const QuickConnectException(
      'Use an https:// address, or an http:// one on this computer (127.0.0.1).',
    );
  }
}

/// Reads the quick connect address a web link carries in its fragment
/// (`https://<dbscope>/#http://127.0.0.1:<port>/<secret>`). Stricter than
/// [parseOfferAddress]: anyone can send a link, so a link may only point at
/// a tool on this computer (`http://127.0.0.1` or `http://localhost`, the
/// scheme written out), never at a server that would hand dbscope a
/// connection of its choosing.
Uri parseLaunchLinkAddress(String fragment) {
  final address = Uri.tryParse(fragment.trim());
  final host = address?.host.toLowerCase();
  if (address == null ||
      address.scheme != 'http' ||
      address.userInfo.isNotEmpty ||
      (host != '127.0.0.1' && host != 'localhost')) {
    throw const QuickConnectException(
      'The link can only connect through an address on this computer '
      '(http://127.0.0.1 or http://localhost). Nothing was opened.',
    );
  }
  return address;
}

/// Whether [host] is this computer.
bool isLoopbackHost(String host) {
  final h = host.toLowerCase();
  return h == 'localhost' || h == '::1' || h == '[::1]' || h.startsWith('127.');
}

class QuickConnectFetcher {
  QuickConnectFetcher(this._client);
  final http.Client _client;

  /// GETs the offer at [address] and returns its decoded JSON. A refusal
  /// (any answer but 200) that carries a sentence (`{"error": "…"}`) is
  /// shown as the provider's words, never as dbscope's own advice.
  Future<Object?> fetch(Uri address) async {
    checkOfferAddress(address);
    final where = address.hasPort ? '${address.host}:${address.port}' : address.host;
    final request = http.Request('GET', address)
      ..headers['Accept'] = 'application/json'
      // A redirect would serve the offer from somewhere the user never saw.
      ..followRedirects = false;
    final http.Response response;
    try {
      Future<http.Response> sendAndRead() async =>
          http.Response.fromStream(await _client.send(request));
      response = await sendAndRead().timeout(kOfferFetchTimeout);
    } on TimeoutException {
      throw QuickConnectException(
        '$where did not answer within ${kOfferFetchTimeout.inMinutes} minutes.',
      );
    } on http.ClientException {
      throw QuickConnectException(
        'Nothing answered at $where. Is the tool that gave you this address still running?',
      );
    }
    if (response.bodyBytes.length > _kMaxOfferBytes) {
      throw QuickConnectException('$where sent an answer too large to be an offer.');
    }
    if (response.statusCode >= 300 && response.statusCode < 400) {
      throw QuickConnectException(
        '$where redirects elsewhere (HTTP ${response.statusCode}); offers are not followed.',
      );
    }
    final json = _decodeJson(response);
    if (response.statusCode != 200) {
      if (json case {kOfferErrorKey: final String sentence} when sentence.trim().isNotEmpty) {
        throw QuickConnectException("The connection's provider refused: ${sentence.trim()}");
      }
      throw QuickConnectException('$where answered HTTP ${response.statusCode}.');
    }
    if (json == null) {
      throw QuickConnectException('$where did not send a connection offer (not JSON).');
    }
    return json;
  }

  /// The body as JSON, or null when it isn't JSON.
  Object? _decodeJson(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }
}
