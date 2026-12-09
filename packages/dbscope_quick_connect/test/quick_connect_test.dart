// Contract: QuickConnect fetches an offer, connects it, and renews it.
//
// - Connecting fetches the address once and connects the offer's profile.
// - An offer that expires is fetched again a minute before it does (half
//   its lifetime when that is shorter), and its connection reopens with
//   the new secret; each renewal schedules the next.
// - A connection the user closed is not renewed, and renewing stops.
// - A renewal that fails, or that now offers a different connection,
//   shows in [QuickConnect.problem]; so does a launch offer that fails.
// - A web link's address connects the same way; one not on this computer
//   is refused without a fetch, in [QuickConnect.problem].
// - The launch opener reads the desktop variable or the web link, and
//   answers nothing for a launch that names neither.
// - An offer with no expiry is never renewed.

import 'dart:convert';

import 'package:dbscope/connection/auto_connect.dart';
import 'package:dbscope_quick_connect/src/offer.dart';
import 'package:dbscope_quick_connect/src/offer_fetcher.dart';
import 'package:dbscope_quick_connect/src/plugin.dart';
import 'package:dbscope_quick_connect/src/quick_connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fakes.dart';
import 'support/offers.dart';

final Uri _address = Uri.parse('http://127.0.0.1:5000/secret/offer');

class _Harness {
  _Harness(List<http.Response Function()> answers) {
    quickConnect = QuickConnect(
      fetcher: QuickConnectFetcher(
        MockClient((request) async {
          fetches++;
          return answers.removeAt(0)();
        }),
      ),
      target: target,
      now: () => now,
      startTimer: (delay, callback) {
        final timer = ManualTimer(delay, callback);
        timers.add(timer);
        return timer;
      },
    );
  }

  late final QuickConnect quickConnect;
  final target = FakeTarget();
  final timers = <ManualTimer>[];
  var fetches = 0;
  var now = DateTime.utc(2026, 12, 9, 10);

  /// Fires the latest timer and waits for the renewal it starts.
  Future<void> fireRenewal() async {
    timers.last.fire();
    await pumpEventQueue();
  }
}

http.Response Function() _offer({
  String secret = 'token-1',
  String? expiresAt = '2026-12-09T11:00:00Z',
}) =>
    () => http.Response(pgProxyOfferJson(secret: secret, expiresAt: expiresAt), 200);

void main() {
  test('connects the offered profile', () async {
    final harness = _Harness([_offer()]);
    await harness.quickConnect.connect(_address);
    expect(harness.fetches, 1);
    expect(harness.target.connected.single.password, 'token-1');
  });

  test('renews a minute before the secret expires, with the new secret', () async {
    final harness = _Harness([
      _offer(),
      _offer(secret: 'token-2', expiresAt: '2026-12-09T12:00:00Z'),
    ]);
    await harness.quickConnect.connect(_address);
    expect(harness.timers.single.delay, const Duration(minutes: 59));

    harness.now = DateTime.utc(2026, 12, 9, 10, 59);
    await harness.fireRenewal();
    expect(harness.fetches, 2);
    expect(harness.target.renewed.single.password, 'token-2');
    expect(harness.target.renewed.single.id, harness.target.connected.single.id);
    // The next renewal waits for the new secret's expiry.
    expect(harness.timers.last.delay, const Duration(minutes: 60));
    expect(harness.quickConnect.problem.value, isNull);
  });

  test('renews at half the lifetime of a short-lived secret', () async {
    final harness = _Harness([_offer(expiresAt: '2026-12-09T10:01:00Z')]);
    await harness.quickConnect.connect(_address);
    expect(harness.timers.single.delay, const Duration(seconds: 30));
  });

  test('does not renew a connection the user closed, and stops', () async {
    final harness = _Harness([_offer()]);
    await harness.quickConnect.connect(_address);
    harness.target.open.clear();
    await harness.fireRenewal();
    expect(harness.fetches, 1);
    expect(harness.timers, hasLength(1));
  });

  test('a renewal that fails shows a problem', () async {
    final harness = _Harness([
      _offer(),
      () => http.Response(jsonEncode({'error': 'Your session has ended.'}), 401),
    ]);
    await harness.quickConnect.connect(_address);
    await harness.fireRenewal();
    expect(harness.target.renewed, isEmpty);
    expect(harness.quickConnect.problem.value, contains('Your session has ended.'));
    expect(harness.quickConnect.problem.value, contains('could not be renewed'));
  });

  test('a renewal that offers a different connection is refused', () async {
    final harness = _Harness([
      _offer(),
      () => http.Response(
        jsonEncode(
          pgProxyOffer(
            change: (_, connection) => connection['extra'] = {
              'proxyUrl': 'ws://127.0.0.1:9/elsewhere',
              'signIn': 'accessToken',
            },
          ),
        ),
        200,
      ),
    ]);
    await harness.quickConnect.connect(_address);
    await harness.fireRenewal();
    expect(harness.target.renewed, isEmpty);
    expect(harness.quickConnect.problem.value, contains('different connection'));
  });

  test('an offer with no expiry is never renewed', () async {
    final harness = _Harness([_offer(expiresAt: null)]);
    await harness.quickConnect.connect(_address);
    expect(harness.timers, isEmpty);
  });

  test('a connection that does not open is an error for the caller', () async {
    final harness = _Harness([_offer()]);
    harness.target.failWith = 'The database refused the token.';
    await expectLater(
      harness.quickConnect.connect(_address),
      throwsA(
        isA<QuickConnectException>().having(
          (e) => e.message,
          'message',
          'The database refused the token.',
        ),
      ),
    );
    expect(harness.timers, isEmpty);
  });

  test("a launch offer that fails shows the tool's refusal as a problem", () async {
    final harness = _Harness([
      () => http.Response(jsonEncode({'error': 'This account may not query the database.'}), 403),
    ]);
    await harness.quickConnect.connectAtLaunch(_address.toString());
    expect(
      harness.quickConnect.problem.value,
      "Quick connect: The connection's provider refused: This account may not query the database.",
    );
    harness.quickConnect.dismissProblem();
    expect(harness.quickConnect.problem.value, isNull);
  });

  group('a web link', () {
    test('connects the address in the fragment', () async {
      final harness = _Harness([_offer()]);
      await harness.quickConnect.connectFromLink(_address.toString());
      expect(harness.fetches, 1);
      expect(harness.target.connected.single.password, 'token-1');
      expect(harness.quickConnect.problem.value, isNull);
    });

    for (final fragment in [
      'https://example.com/secret',
      'http://192.168.1.5:5000/secret',
      'http://127.0.0.1.example.com/secret',
      'http://user@127.0.0.1:5000/secret',
      '127.0.0.1:5000/secret',
      '/',
    ]) {
      test('refuses "$fragment" without fetching it', () async {
        final harness = _Harness([]);
        await harness.quickConnect.connectFromLink(fragment);
        expect(harness.fetches, 0);
        expect(harness.target.connected, isEmpty);
        expect(
          harness.quickConnect.problem.value,
          'Quick connect: The link can only connect through an address on this computer '
          '(http://127.0.0.1 or http://localhost). Nothing was opened.',
        );
      });
    }

    test('accepts localhost', () {
      expect(
        parseLaunchLinkAddress('http://localhost:5000/s').toString(),
        'http://localhost:5000/s',
      );
    });
  });

  group('quickConnectLaunchOpener', () {
    test('reads the desktop variable', () async {
      final harness = _Harness([_offer()]);
      final open = quickConnectLaunchOpener(
        harness.quickConnect,
        AppLaunch(environment: {kQuickConnectUrlVariable: _address.toString()}),
      );
      await open!();
      expect(harness.target.connected, hasLength(1));
    });

    test('reads the web link', () async {
      final harness = _Harness([_offer()]);
      final open = quickConnectLaunchOpener(
        harness.quickConnect,
        AppLaunch(linkFragment: _address.toString()),
      );
      await open!();
      expect(harness.target.connected, hasLength(1));
    });

    test('a launch naming neither opens nothing', () {
      final harness = _Harness([]);
      expect(quickConnectLaunchOpener(harness.quickConnect, const AppLaunch()), isNull);
      expect(
        quickConnectLaunchOpener(harness.quickConnect, const AppLaunch(linkFragment: ' ')),
        isNull,
      );
    });
  });
}
