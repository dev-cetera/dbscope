// A connection offer: one ready connection of any kind dbscope has, with
// its secret, as another tool serves it at an address. Format 1 is
// documented in docs/architecture.md ("Quick connect"). Unknown fields are
// refused at every level, so a typo fails loudly instead of being ignored.

import 'dart:convert';

import 'package:dbscope/connection/profile.dart';
import 'package:uuid/uuid.dart';

/// The format version this dbscope reads.
const kQuickConnectFormat = 1;

/// A quick connect step that failed, with one plain sentence saying why.
/// The sentence never holds the offer's address: its path is a secret.
class QuickConnectException implements Exception {
  const QuickConnectException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The keys of an offer.
abstract final class OfferKeys {
  static const format = 'dbscopeQuickConnectFormat';
  static const connection = 'connection';
  static const secret = 'secret';
  static const expiresAt = 'expiresAt';
}

/// The keys of an offer's `connection`: a saved profile's own fields
/// (`ConnectionProfile.toJson`), less the id dbscope gives it and the
/// settings that belong to the user (tenant filter, table overrides,
/// metadata).
abstract final class OfferConnectionKeys {
  static const kind = 'kind';
  static const name = 'name';
  static const readOnly = 'readOnly';
  static const host = 'host';
  static const port = 'port';
  static const database = 'database';
  static const username = 'username';
  static const sslMode = 'sslMode';
  static const extra = 'extra';

  static const Set<String> all = {
    kind,
    name,
    readOnly,
    host,
    port,
    database,
    username,
    sslMode,
    extra,
  };
}

/// A checked offer: the profile to connect, its secret as the password,
/// and when the secret stops working (null: it doesn't expire).
class QuickConnectOffer {
  const QuickConnectOffer({required this.profile, required this.expiresAt});
  final ConnectionProfile profile;
  final DateTime? expiresAt;
}

/// Checks [json] (a decoded offer) and builds its profile. [hasKind] says
/// whether this dbscope has a connection kind; [now] is compared with the
/// expiry. Throws [QuickConnectException] for anything it can't use.
QuickConnectOffer parseQuickConnectOffer(
  Object? json, {
  required bool Function(String kind) hasKind,
  required DateTime now,
}) {
  final offer = _object(json, 'The offer');
  _refuseUnknownKeys(offer, const {
    OfferKeys.format,
    OfferKeys.connection,
    OfferKeys.secret,
    OfferKeys.expiresAt,
  }, 'The offer');
  final format = offer[OfferKeys.format];
  if (format is! int) {
    throw const QuickConnectException(
      'This is not a dbscope connection offer (it has no "${OfferKeys.format}").',
    );
  }
  if (format > kQuickConnectFormat) {
    throw QuickConnectException(
      'This connection offer is format $format; this dbscope reads up to '
      '$kQuickConnectFormat. Update dbscope.',
    );
  }
  if (format < 1) {
    throw QuickConnectException('"${OfferKeys.format}" $format is not a format.');
  }

  final connection = _object(offer[OfferKeys.connection], '"${OfferKeys.connection}"');
  _refuseUnknownKeys(connection, OfferConnectionKeys.all, '"${OfferKeys.connection}"');
  final kind = _requiredString(connection, OfferConnectionKeys.kind);
  if (!hasKind(kind)) {
    throw QuickConnectException(
      'This connection needs the "$kind" connection kind, which this dbscope does not have.',
    );
  }
  final name = _requiredString(connection, OfferConnectionKeys.name);
  final readOnly = connection[OfferConnectionKeys.readOnly];
  if (readOnly is! bool) {
    throw const QuickConnectException(
      '"${OfferConnectionKeys.readOnly}" must be true or false.',
    );
  }
  final host = _optionalString(connection, OfferConnectionKeys.host);
  final port = connection[OfferConnectionKeys.port];
  if (port != null && (port is! int || port < 1 || port > 65535)) {
    throw const QuickConnectException('"${OfferConnectionKeys.port}" must be a port number.');
  }
  // An omitted field takes a saved profile's default, as in a profile's
  // own JSON.
  final portNumber = port as int? ?? 5432;
  final database = _optionalString(connection, OfferConnectionKeys.database);
  final username = _optionalString(connection, OfferConnectionKeys.username);
  final sslMode = _sslMode(connection[OfferConnectionKeys.sslMode]);
  final extraRaw = connection[OfferConnectionKeys.extra];
  final extra = extraRaw == null ? const <String, Object?>{} : _object(extraRaw, '"extra"');

  final secret = offer[OfferKeys.secret];
  if (secret != null && secret is! String) {
    throw const QuickConnectException('"${OfferKeys.secret}" must be a string.');
  }
  final expiresAt = _expiresAt(offer[OfferKeys.expiresAt]);
  if (expiresAt != null && !expiresAt.isAfter(now)) {
    throw const QuickConnectException('This connection offer has expired. Ask for a new one.');
  }

  final profile = ConnectionProfile(
    id: quickConnectProfileId(
      kind: kind,
      host: host ?? '',
      port: portNumber,
      database: database ?? '',
      username: username ?? '',
      extra: extra,
    ),
    kind: kind,
    name: name,
    host: host ?? '',
    port: portNumber,
    database: database ?? '',
    username: username ?? '',
    password: secret as String? ?? '',
    sslMode: sslMode ?? SslMode.disable,
    readOnly: readOnly,
    extra: extra,
    // One-time by design: only the tool that served it can give a new
    // secret, so it is never saved or reopened at the next start.
    lifetime: ProfileLifetime.session,
  );
  return QuickConnectOffer(profile: profile, expiresAt: expiresAt);
}

/// The id an offer's profile is kept under for this run: derived from
/// where it connects (kind, address, database, user and the kind's
/// settings), not from its name, secret or read-only flag. Offering the
/// same connection again, with a new secret or read-only switched, updates
/// the same connection instead of adding another to the picker.
String quickConnectProfileId({
  required String kind,
  required String host,
  required int port,
  required String database,
  required String username,
  required Map<String, Object?> extra,
}) => const Uuid().v5(
  Namespace.url.value,
  'dbscope-quick-connect:${jsonEncode([kind, host, port, database, username, _sortedKeys(extra)])}',
);

/// [value] with every map's keys in order, so two equal settings maps
/// give one id whatever order their keys came in.
Object? _sortedKeys(Object? value) => switch (value) {
  final Map<String, Object?> map => {
    for (final key in map.keys.toList()..sort()) key: _sortedKeys(map[key]),
  },
  final List<Object?> list => [for (final item in list) _sortedKeys(item)],
  _ => value,
};

Map<String, Object?> _object(Object? value, String what) {
  if (value is! Map<String, Object?>) {
    throw QuickConnectException('$what must be a JSON object.');
  }
  return value;
}

void _refuseUnknownKeys(Map<String, Object?> object, Set<String> known, String what) {
  final unknown = object.keys.where((key) => !known.contains(key)).toList();
  if (unknown.isNotEmpty) {
    throw QuickConnectException(
      '$what has fields this dbscope does not know: ${unknown.join(', ')}.',
    );
  }
}

String _requiredString(Map<String, Object?> object, String key) {
  final value = object[key];
  if (value is! String || value.trim().isEmpty) {
    throw QuickConnectException('"$key" is missing.');
  }
  return value.trim();
}

String? _optionalString(Map<String, Object?> object, String key) {
  final value = object[key];
  if (value != null && value is! String) {
    throw QuickConnectException('"$key" must be a string.');
  }
  return value as String?;
}

SslMode? _sslMode(Object? value) {
  if (value == null) return null;
  for (final mode in SslMode.values) {
    if (mode.name == value) return mode;
  }
  throw QuickConnectException(
    '"${OfferConnectionKeys.sslMode}" must be one of: '
    '${SslMode.values.map((mode) => mode.name).join(', ')}.',
  );
}

DateTime? _expiresAt(Object? value) {
  if (value == null) return null;
  final parsed = value is String ? DateTime.tryParse(value) : null;
  if (parsed == null || !parsed.isUtc) {
    throw const QuickConnectException(
      '"${OfferKeys.expiresAt}" must be a UTC time such as 2026-12-09T13:00:00Z.',
    );
  }
  return parsed;
}
