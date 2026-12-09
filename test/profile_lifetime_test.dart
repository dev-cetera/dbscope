// A session profile (a quick connect offer) lives for this run only:
// * it is never written to disk, and its password never to the keychain;
// * its password is still handed to whoever opens the connection;
// * between windows its JSON carries `lifetime: session`; a saved profile's
//   JSON carries no lifetime, and an unknown one fails loudly.

import 'package:dbscope/connection/profile.dart';
import 'package:dbscope/connection/profile_store.dart';
import 'package:dbscope/connection/secure_store.dart';
import 'package:dbscope/server/services/bus_service.dart';
import 'package:dbscope/server/services/profile_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStore implements ProfileStore {
  final saves = <List<String>>[];
  final deleted = <String>[];

  @override
  Future<List<ConnectionProfile>> load() async => [];

  @override
  Future<void> save(List<ConnectionProfile> profiles) async =>
      saves.add([for (final profile in profiles) profile.id]);

  @override
  Future<void> delete(ConnectionProfile profile) async => deleted.add(profile.id);

  @override
  Future<void> forgetPassword(String profileId) async {}
}

class _FakeSecure implements SecureStore {
  final passwords = <String, String>{};

  @override
  Future<String?> readPassword(String profileId) async => passwords[profileId];

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ConnectionProfile _profile(String id, ProfileLifetime lifetime) => ConnectionProfile(
  id: id,
  kind: 'pg_proxy',
  name: id,
  password: 'secret-$id',
  readOnly: true,
  lifetime: lifetime,
);

void main() {
  late _FakeStore store;
  late _FakeSecure secure;
  late ProfileService service;

  setUp(() {
    store = _FakeStore();
    secure = _FakeSecure()..passwords['kept'] = 'secret-kept';
    service = ProfileService(store: store, secure: secure, bus: BusService());
  });

  test('a session profile is never saved; a saved one is', () async {
    await service.upsertFromPlugin(_profile('kept', ProfileLifetime.saved));
    await service.upsertFromPlugin(_profile('offer', ProfileLifetime.session));

    expect(store.saves.last, ['kept']);
    expect([for (final profile in await service.all()) profile.id], ['kept', 'offer']);
  });

  test('its password comes from memory, a saved one from the keychain', () async {
    await service.upsertFromPlugin(_profile('kept', ProfileLifetime.saved));
    await service.upsertFromPlugin(_profile('offer', ProfileLifetime.session));

    expect(await service.passwordFor('offer'), 'secret-offer');
    expect(await service.passwordFor('kept'), 'secret-kept');
    expect(secure.passwords.containsKey('offer'), isFalse);
  });

  test('JSON carries the lifetime only for a session profile', () {
    final session = _profile('offer', ProfileLifetime.session);
    final saved = _profile('kept', ProfileLifetime.saved);

    expect(session.toJson()['lifetime'], 'session');
    expect(saved.toJson().containsKey('lifetime'), isFalse);
    expect(ConnectionProfile.fromJson(session.toJson(), '').lifetime, ProfileLifetime.session);
    expect(ConnectionProfile.fromJson(saved.toJson(), '').lifetime, ProfileLifetime.saved);
    expect(session.copyWith(name: 'renamed').lifetime, ProfileLifetime.session);
  });

  test('an unknown lifetime fails loudly', () {
    final json = {..._profile('x', ProfileLifetime.saved).toJson(), 'lifetime': 'forever'};
    expect(() => ConnectionProfile.fromJson(json, ''), throwsArgumentError);
  });
}
