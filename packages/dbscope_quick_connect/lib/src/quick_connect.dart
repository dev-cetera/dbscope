// Quick connect's flow: fetch an offer, connect its profile, and fetch the
// same address again shortly before the secret expires (docs/architecture.md,
// "Quick connect").

import 'dart:async';

import 'package:dbscope/connection/profile.dart';
import 'package:flutter/foundation.dart';

import 'offer.dart';
import 'offer_fetcher.dart';

/// What quick connect needs from dbscope's connections: the window's
/// `ConnectionRegistry` in the app (`RegistryQuickConnectTarget`), a fake in
/// tests.
abstract interface class QuickConnectTarget {
  /// Whether this dbscope has the connection kind [kind].
  bool hasKind(String kind);

  /// Saves [profile] (its password to the keychain), makes it the active
  /// connection and opens it. Throws [QuickConnectException] with the
  /// connection's own error when it doesn't open.
  Future<void> connect(ConnectionProfile profile);

  /// Whether [profileId]'s connection is open.
  bool isConnected(String profileId);

  /// Saves [profile]'s new secret and reopens its open connection with it,
  /// leaving which connection is active alone. Throws
  /// [QuickConnectException] when it doesn't reopen.
  Future<void> renew(ConnectionProfile profile);
}

/// Starts a one-shot timer; tests pass one they fire by hand.
typedef StartTimer = Timer Function(Duration delay, void Function() callback);

/// How long before the secret expires quick connect fetches the offer
/// again, at most: half the secret's lifetime when that is shorter.
const kRenewalLead = Duration(minutes: 1);

class QuickConnect {
  QuickConnect({
    required QuickConnectFetcher fetcher,
    required QuickConnectTarget target,
    DateTime Function()? now,
    StartTimer? startTimer,
  }) : _fetcher = fetcher,
       _target = target,
       _now = now ?? (() => DateTime.now().toUtc()),
       _startTimer = startTimer ?? Timer.new;

  final QuickConnectFetcher _fetcher;
  final QuickConnectTarget _target;
  final DateTime Function() _now;
  final StartTimer _startTimer;

  /// The renewal waiting for each connected offer, by profile id.
  final Map<String, Timer> _renewals = {};

  /// A failure nobody is waiting on (the launch's offer, a renewal), shown
  /// by the problem banner until dismissed. Null when there is none.
  final problem = ValueNotifier<String?>(null);

  /// Fetches the offer at [address] and connects it. Throws
  /// [QuickConnectException] with a plain sentence when the offer can't be
  /// fetched or used, or the connection doesn't open.
  Future<void> connect(Uri address) async {
    final fetchedAt = _now();
    final offer = await _fetchOffer(address);
    await _target.connect(offer.profile);
    _scheduleRenewal(address, offer, fetchedAt);
  }

  /// [connect] for the address a launcher handed dbscope in its
  /// environment. Nobody waits on it, so a failure goes to [problem].
  Future<void> connectAtLaunch(String addressText) =>
      _connectUnwatched(() => parseOfferAddress(addressText));

  /// [connect] for the address in the fragment of the link that opened the
  /// web build ([parseLaunchLinkAddress]: this computer only). Nobody
  /// waits on it, so a failure goes to [problem].
  Future<void> connectFromLink(String fragment) =>
      _connectUnwatched(() => parseLaunchLinkAddress(fragment));

  Future<void> _connectUnwatched(Uri Function() address) async {
    try {
      await connect(address());
    } on QuickConnectException catch (e) {
      problem.value = 'Quick connect: ${e.message}';
    }
  }

  void dismissProblem() => problem.value = null;

  var _disposed = false;

  /// Stops every pending renewal.
  void dispose() {
    _disposed = true;
    for (final timer in _renewals.values) {
      timer.cancel();
    }
    _renewals.clear();
    problem.dispose();
  }

  Future<QuickConnectOffer> _fetchOffer(Uri address) async =>
      parseQuickConnectOffer(await _fetcher.fetch(address), hasKind: _target.hasKind, now: _now());

  void _scheduleRenewal(Uri address, QuickConnectOffer offer, DateTime fetchedAt) {
    if (_disposed) return;
    final profileId = offer.profile.id;
    _renewals.remove(profileId)?.cancel();
    final expiresAt = offer.expiresAt;
    if (expiresAt == null) return;
    final lifetime = expiresAt.difference(fetchedAt);
    final lead = lifetime ~/ 2 < kRenewalLead ? lifetime ~/ 2 : kRenewalLead;
    final delay = expiresAt.subtract(lead).difference(_now());
    _renewals[profileId] = _startTimer(
      delay.isNegative ? Duration.zero : delay,
      () => unawaited(_renew(address, offer.profile)),
    );
  }

  /// Fetches [address] again and reopens [current]'s connection with the
  /// new secret. A connection the user closed is left closed, and renewing
  /// stops there.
  Future<void> _renew(Uri address, ConnectionProfile current) async {
    _renewals.remove(current.id);
    if (_disposed || !_target.isConnected(current.id)) return;
    final fetchedAt = _now();
    try {
      final offer = await _fetchOffer(address);
      if (_disposed || !_target.isConnected(current.id)) return;
      if (offer.profile.id != current.id) {
        throw const QuickConnectException('The address now offers a different connection.');
      }
      await _target.renew(offer.profile);
      if (_disposed) return;
      _scheduleRenewal(address, offer, fetchedAt);
    } on QuickConnectException catch (e) {
      if (_disposed) return;
      problem.value =
          '"${current.name}" could not be renewed, so it stops working when its access runs out. ${e.message}';
    }
  }
}
