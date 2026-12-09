// Contract: the offer's address and its fetch.
//
// - An address is https, or plain http on this computer; one typed with no
//   scheme is read as http.
// - A 200 answer's JSON comes back. A refusal shows the tool's own
//   `{"error": "…"}` sentence, or the HTTP status when it sent none. A
//   redirect is refused, not followed. Nothing answering says so.
// - No message ever repeats the address's path, which is a secret.

import 'dart:convert';
import 'dart:io';

import 'package:dbscope_quick_connect/src/offer.dart';
import 'package:dbscope_quick_connect/src/offer_fetcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _secretPath = '/s3cr3t-path/offer';
final Uri _address = Uri.parse('http://127.0.0.1:5000$_secretPath');

QuickConnectFetcher _answering(int status, String body, {Map<String, String> headers = const {}}) =>
    QuickConnectFetcher(MockClient((_) async => http.Response(body, status, headers: headers)));

Matcher _refusedWith(String text) => throwsA(
  isA<QuickConnectException>()
      .having((e) => e.message, 'message', contains(text))
      .having((e) => e.message, 'message', isNot(contains('s3cr3t'))),
);

void main() {
  group('parseOfferAddress', () {
    test('reads an address with no scheme as http on this computer', () {
      expect(parseOfferAddress(' 127.0.0.1:5000$_secretPath '), _address);
    });

    test('accepts https anywhere', () {
      expect(parseOfferAddress('https://tools.example.com/offer').host, 'tools.example.com');
    });

    test('accepts http on localhost', () {
      expect(parseOfferAddress('http://localhost:5000/offer').port, 5000);
    });

    test('refuses plain http to another computer', () {
      expect(() => parseOfferAddress('http://tools.example.com/offer'), _refusedWith('https://'));
    });

    test('refuses an empty address', () {
      expect(() => parseOfferAddress('  '), _refusedWith('Enter the address'));
    });
  });

  group('fetch', () {
    test('returns the offer JSON', () async {
      final fetcher = QuickConnectFetcher(
        MockClient((request) async {
          expect(request.url, _address);
          expect(request.headers['Accept'], 'application/json');
          return http.Response(jsonEncode({'dbscopeQuickConnectFormat': 1}), 200);
        }),
      );
      expect(await fetcher.fetch(_address), {'dbscopeQuickConnectFormat': 1});
    });

    test("shows the provider's refusal as the provider's", () async {
      final fetcher = _answering(
        403,
        jsonEncode({'error': 'This account may not query the database.'}),
      );
      await expectLater(
        fetcher.fetch(_address),
        _refusedWith("The connection's provider refused: This account may not query the database."),
      );
    });

    test('shows the status of a refusal without a sentence', () async {
      await expectLater(
        _answering(500, 'oops').fetch(_address),
        _refusedWith('127.0.0.1:5000 answered HTTP 500'),
      );
    });

    test('refuses a redirect', () async {
      final fetcher = _answering(302, '', headers: {'location': 'https://elsewhere.example.com/'});
      await expectLater(fetcher.fetch(_address), _refusedWith('redirects'));
    });

    test('refuses an answer that is not JSON', () async {
      await expectLater(_answering(200, '<html>').fetch(_address), _refusedWith('not JSON'));
    });

    test('says when nothing answers', () async {
      // A port nothing listens on: bind one, note it, close it.
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      final fetcher = QuickConnectFetcher(http.Client());
      await expectLater(
        fetcher.fetch(Uri.parse('http://127.0.0.1:$port$_secretPath')),
        _refusedWith('Nothing answered at 127.0.0.1:$port'),
      );
    });

    test('refuses an address that is not https or this computer', () async {
      await expectLater(
        _answering(200, '{}').fetch(Uri.parse('http://tools.example.com$_secretPath')),
        _refusedWith('https://'),
      );
    });
  });
}
