import 'dart:async';

import 'package:dbscope/connection/profile.dart';
import 'package:dbscope_quick_connect/src/offer.dart';
import 'package:dbscope_quick_connect/src/quick_connect.dart';

/// Records what quick connect asked of dbscope's connections.
class FakeTarget implements QuickConnectTarget {
  final connected = <ConnectionProfile>[];
  final renewed = <ConnectionProfile>[];
  final open = <String>{};

  /// When set, connect and renew fail with this sentence.
  String? failWith;

  @override
  bool hasKind(String kind) => kind == 'pg_proxy';

  @override
  Future<void> connect(ConnectionProfile profile) async {
    if (failWith case final sentence?) throw QuickConnectException(sentence);
    connected.add(profile);
    open.add(profile.id);
  }

  @override
  bool isConnected(String profileId) => open.contains(profileId);

  @override
  Future<void> renew(ConnectionProfile profile) async {
    if (failWith case final sentence?) throw QuickConnectException(sentence);
    renewed.add(profile);
  }
}

/// A timer that never fires by itself: the test calls [fire].
class ManualTimer implements Timer {
  ManualTimer(this.delay, this._callback);
  final Duration delay;
  final void Function() _callback;
  var _active = true;

  void fire() {
    if (!_active) throw StateError('This timer was cancelled or already fired.');
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;
}
