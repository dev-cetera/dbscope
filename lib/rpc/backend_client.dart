// BackendClient — typed surface for talking to a Server. Owns id
// assignment, correlation, and lifecycle of pending requests/subs.
// Service clients are thin wrappers that translate domain calls into
// `request`/`subscribe`.

import 'dart:async';

import 'envelope.dart';
import 'transport.dart';

class BackendClient {
  BackendClient(this._transport) {
    _sub = _transport.incoming.listen(_handle);
  }
  final Transport _transport;
  StreamSubscription<Envelope>? _sub;
  var _seq = 0;
  final Map<String, Completer<Object?>> _pending = {};
  final Map<String, StreamController<Object?>> _streams = {};
  var _disposed = false;

  String _nextId() => 'c${++_seq}';

  void _handle(Envelope env) {
    switch (env.kind) {
      case EnvelopeKind.res:
        final completer = _pending.remove(env.id);
        if (completer == null) return;
        if (env.error != null) {
          completer.completeError(env.error!);
        } else {
          completer.complete(env.result);
        }
      case EnvelopeKind.evt:
        _streams[env.id]?.add(env.result);
      case EnvelopeKind.end:
        final controller = _streams.remove(env.id);
        unawaited(controller?.close());
      case EnvelopeKind.err:
        final controller = _streams.remove(env.id);
        if (controller != null) {
          if (env.error != null) {
            controller.addError(env.error!);
          }
          unawaited(controller.close());
        }
      case EnvelopeKind.req:
      case EnvelopeKind.sub:
      case EnvelopeKind.unsub:
        // Server→client requests not used in the current contract.
        break;
    }
  }

  Future<Object?> request(String method, [Object? params]) {
    if (_disposed) {
      return Future.error(const RpcError('disposed', 'client disposed'));
    }
    final id = _nextId();
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _transport.send(Envelope.req(id, method, params));
    return completer.future;
  }

  // Returns a Stream of event payloads. Caller cancels the subscription
  // by cancelling the returned stream's listener — we'll send an unsub.
  Stream<Object?> subscribe(String method, [Object? params]) {
    if (_disposed) {
      return Stream.error(const RpcError('disposed', 'client disposed'));
    }
    final id = _nextId();
    late StreamController<Object?> controller;
    controller = StreamController<Object?>(
      onListen: () {
        _streams[id] = controller;
        _transport.send(Envelope.sub(id, method, params));
      },
      onCancel: () async {
        _streams.remove(id);
        if (!_disposed) {
          _transport.send(Envelope.unsub(id));
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );
    return controller.stream;
  }

  Future<void> dispose() async {
    _disposed = true;
    await _sub?.cancel();
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(const RpcError('disposed', 'client disposed'));
      }
    }
    _pending.clear();
    final controllers = _streams.values.toList();
    _streams.clear();
    for (final controller in controllers) {
      if (!controller.isClosed) {
        await controller.close();
      }
    }
    await _transport.dispose();
  }
}
