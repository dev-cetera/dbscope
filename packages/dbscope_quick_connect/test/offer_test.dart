// Contract: parseQuickConnectOffer reads format 1 of a connection offer
// (docs/architecture.md, "Quick connect") into a ready profile.
//
// - The connection's fields are a saved profile's own; the secret becomes
//   the password; omitted fields take a profile's defaults.
// - The profile id comes from where the connection goes, so offering it
//   again (new secret, other name, read-only switched, keys reordered)
//   updates one saved connection.
// - Refused, each with a sentence: unknown fields at either level, no
//   format, a newer format, a kind this dbscope lacks, no read-only flag,
//   an unknown SSL mode, a secret that isn't a string, an expiry that has
//   passed or isn't UTC.

import 'package:dbscope/connection/profile.dart';
import 'package:dbscope_quick_connect/src/offer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/offers.dart';

final _now = DateTime.utc(2026, 12, 9, 10);

QuickConnectOffer _parse(Map<String, Object?> json) => parseQuickConnectOffer(
  json,
  hasKind: (kind) => kind == 'pg_proxy' || kind == 'postgres',
  now: _now,
);

Matcher _refusedWith(String text) =>
    throwsA(isA<QuickConnectException>().having((e) => e.message, 'message', contains(text)));

void main() {
  test('builds the profile with the secret as its password', () {
    final offer = _parse(pgProxyOffer());
    final profile = offer.profile;
    expect(profile.kind, 'pg_proxy');
    expect(profile.name, 'Example (local)');
    expect(profile.readOnly, isTrue);
    expect(profile.password, 'token-1');
    // One-time by design: never saved, never reopened at the next start.
    expect(profile.lifetime, ProfileLifetime.session);
    expect(profile.extra, {'proxyUrl': 'ws://127.0.0.1:8099/query', 'signIn': 'accessToken'});
    expect(offer.expiresAt, DateTime.utc(2026, 12, 9, 11));
  });

  test("omitted fields take a saved profile's defaults", () {
    final profile = _parse(pgProxyOffer(expiresAt: null)).profile;
    expect(profile.host, '');
    expect(profile.port, 5432);
    expect(profile.sslMode, SslMode.disable);
  });

  test('reads a direct Postgres connection with its login', () {
    final profile = _parse(
      pgProxyOffer(
        change: (offer, connection) => connection
          ..['kind'] = 'postgres'
          ..['host'] = 'db.example.com'
          ..['port'] = 6543
          ..['database'] = 'app'
          ..['username'] = 'reader'
          ..['sslMode'] = 'verifyFull'
          ..remove('extra'),
      ),
    ).profile;
    expect(profile.kind, 'postgres');
    expect(profile.host, 'db.example.com');
    expect(profile.port, 6543);
    expect(profile.database, 'app');
    expect(profile.username, 'reader');
    expect(profile.sslMode, SslMode.verifyFull);
    expect(profile.extra, isEmpty);
  });

  test('an offer without an expiry has none', () {
    expect(_parse(pgProxyOffer(expiresAt: null)).expiresAt, isNull);
  });

  test('the same connection offered again keeps its id', () {
    final first = _parse(pgProxyOffer()).profile;
    final again = _parse(
      pgProxyOffer(
        secret: 'token-2',
        change: (offer, connection) => connection
          ..['name'] = 'Renamed'
          ..['readOnly'] = false
          ..['extra'] = {'signIn': 'accessToken', 'proxyUrl': 'ws://127.0.0.1:8099/query'},
      ),
    ).profile;
    expect(again.id, first.id);
  });

  test('another connection gets another id', () {
    final first = _parse(pgProxyOffer()).profile;
    final other = _parse(
      pgProxyOffer(
        change: (offer, connection) => connection['extra'] = {
          'proxyUrl': 'ws://127.0.0.1:9000/query',
          'signIn': 'accessToken',
        },
      ),
    ).profile;
    expect(other.id, isNot(first.id));
  });

  group('refuses', () {
    test('an unknown field in the offer', () {
      expect(
        () => _parse(pgProxyOffer(change: (offer, _) => offer['token'] = 'x')),
        _refusedWith('token'),
      );
    });

    test('an unknown field in the connection', () {
      expect(
        () => _parse(pgProxyOffer(change: (_, connection) => connection['tenantFilter'] = {})),
        _refusedWith('tenantFilter'),
      );
    });

    test('something that is not an offer', () {
      expect(() => _parse({'connection': {}}), _refusedWith('not a dbscope connection offer'));
      expect(
        () => parseQuickConnectOffer([1], hasKind: (_) => true, now: _now),
        _refusedWith('JSON object'),
      );
    });

    test('a newer format', () {
      expect(
        () => _parse(pgProxyOffer(change: (offer, _) => offer['dbscopeQuickConnectFormat'] = 2)),
        _refusedWith('Update dbscope'),
      );
    });

    test('a kind this dbscope does not have', () {
      expect(
        () => _parse(pgProxyOffer(change: (_, connection) => connection['kind'] = 'oracle')),
        _refusedWith('"oracle" connection kind'),
      );
    });

    test('a connection without a read-only flag', () {
      expect(
        () => _parse(pgProxyOffer(change: (_, connection) => connection.remove('readOnly'))),
        _refusedWith('readOnly'),
      );
    });

    test('an unknown SSL mode', () {
      expect(
        () => _parse(pgProxyOffer(change: (_, connection) => connection['sslMode'] = 'prefer')),
        _refusedWith('sslMode'),
      );
    });

    test('a secret that is not a string', () {
      expect(
        () => _parse(pgProxyOffer(change: (offer, _) => offer['secret'] = 42)),
        _refusedWith('secret'),
      );
    });

    test('an offer that has expired', () {
      expect(
        () => _parse(pgProxyOffer(expiresAt: '2026-12-09T10:00:00Z')),
        _refusedWith('expired'),
      );
    });

    test('an expiry that is not UTC', () {
      expect(() => _parse(pgProxyOffer(expiresAt: '2026-12-09T11:00:00')), _refusedWith('UTC'));
    });
  });
}
