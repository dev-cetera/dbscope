// The hosted plugin manifest: what one JSON document fetched from an HTTPS
// endpoint may say, and the one parser that checks it. The format is
// documented in docs/architecture.md ("Hosted plugins"); keep the two in
// step. Every rule fails with a plain sentence the Add plugin dialog shows
// as is, so a publisher can fix their manifest from the message alone.

/// The manifest format this dbscope reads. A manifest names the format it
/// was written for in [ManifestKeys.dbscopePluginFormat]; any other number
/// is refused, so a format change is never misread.
const kHostedManifestFormat = 1;

/// The JSON keys of a manifest and of each connection kind in it.
abstract final class ManifestKeys {
  static const dbscopePluginFormat = 'dbscopePluginFormat';
  static const id = 'id';
  static const name = 'name';
  static const iconUrl = 'iconUrl';
  static const publisher = 'publisher';
  static const connectionKinds = 'connectionKinds';
  static const label = 'label';
  static const signIn = 'signIn';
  static const authorizeUrl = 'authorizeUrl';
  static const tokenUrl = 'tokenUrl';
  static const clientId = 'clientId';
  static const queryUrl = 'queryUrl';
  static const whoAmIUrl = 'whoAmIUrl';
  static const capabilitiesUrl = 'capabilitiesUrl';
}

/// A manifest the user can't use, with a sentence saying why.
class ManifestException implements Exception {
  const ManifestException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// How a connection kind signs in: OAuth 2.0 authorization code with PKCE,
/// in the system browser (see `HostedSignIn`).
class HostedSignInSpec {
  const HostedSignInSpec({
    required this.authorizeUrl,
    required this.tokenUrl,
    required this.clientId,
  });

  /// Where the browser goes to sign in.
  final Uri authorizeUrl;

  /// Where dbscope trades the one-time code, or a refresh token, for a
  /// bearer token.
  final Uri tokenUrl;

  /// The OAuth client id the publisher registered for dbscope.
  final String clientId;
}

/// One connection kind a hosted plugin adds to New connection.
class HostedKindSpec {
  const HostedKindSpec({
    required this.id,
    required this.label,
    required this.signIn,
    required this.queryUrl,
    required this.whoAmIUrl,
    required this.capabilitiesUrl,
  });
  final String id;
  final String label;
  final HostedSignInSpec signIn;

  /// The dbscope_pg_proxy-protocol endpoint, opened as a WebSocket (wss).
  final Uri queryUrl;

  /// Optional: answers `{"displayName": "..."}` for "Signed in as".
  final Uri? whoAmIUrl;

  /// Optional: answers `{"readOnly": true|false}`.
  final Uri? capabilitiesUrl;

  /// [queryUrl] as the WebSocket URL dbscope connects to.
  Uri get queryWebSocketUrl => queryUrl.replace(scheme: 'wss');

  Iterable<Uri> get urls => [
    signIn.authorizeUrl,
    signIn.tokenUrl,
    queryUrl,
    ?whoAmIUrl,
    ?capabilitiesUrl,
  ];
}

/// A parsed, checked manifest.
class HostedPluginManifest {
  const HostedPluginManifest({
    required this.sourceUrl,
    required this.id,
    required this.name,
    required this.iconUrl,
    required this.publisher,
    required this.kinds,
    required this.json,
  });

  /// The URL the manifest was fetched from. Relative URLs inside it
  /// resolve against this.
  final Uri sourceUrl;
  final String id;
  final String name;
  final Uri iconUrl;

  /// The domain that serves the manifest, shown to the user before adding.
  final String publisher;
  final List<HostedKindSpec> kinds;

  /// The manifest as fetched, saved so the plugin loads before the
  /// network answers on the next launch.
  final Map<String, Object?> json;

  /// The connection-kind id a kind of this plugin registers under, and
  /// saves in its profiles. Prefixed so it can't collide with a built-in.
  String kindIdFor(HostedKindSpec kind) => 'hosted:$id/${kind.id}';

  /// Every host the plugin talks to other than [publisher] (a separate
  /// sign-in service, say), shown beside the publisher before adding.
  List<String> get otherHosts {
    final hosts = <String>{
      for (final url in [iconUrl, for (final kind in kinds) ...kind.urls]) url.host,
    }..remove(publisher);
    return hosts.toList()..sort();
  }
}

/// Ids are short, lowercase and stable: they become part of saved
/// connection kinds, so a manifest must never change them.
final _kIdPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$');

/// Checks [json] (already decoded) as a manifest fetched from [sourceUrl].
/// Throws [ManifestException] naming the first problem.
HostedPluginManifest parseHostedManifest(Object? json, {required Uri sourceUrl}) {
  if (json is! Map<String, Object?>) {
    throw const ManifestException(
      'The URL did not return a dbscope plugin manifest (expected a JSON object).',
    );
  }
  final format = json[ManifestKeys.dbscopePluginFormat];
  if (format == null) {
    throw const ManifestException(
      'This is not a dbscope plugin manifest: it has no "${ManifestKeys.dbscopePluginFormat}" field.',
    );
  }
  if (format != kHostedManifestFormat) {
    throw ManifestException(
      'This plugin is written for manifest format $format, but this version of dbscope reads '
      'format $kHostedManifestFormat.${format is int && format > kHostedManifestFormat ? ' Update dbscope.' : ''}',
    );
  }
  _rejectUnknownKeys(json, const {
    ManifestKeys.dbscopePluginFormat,
    ManifestKeys.id,
    ManifestKeys.name,
    ManifestKeys.iconUrl,
    ManifestKeys.publisher,
    ManifestKeys.connectionKinds,
  }, where: 'the manifest');

  final publisher = _string(json, ManifestKeys.publisher, where: 'the manifest').toLowerCase();
  if (publisher != sourceUrl.host.toLowerCase()) {
    throw ManifestException(
      '"${ManifestKeys.publisher}" is "$publisher", but the manifest was served from '
      '"${sourceUrl.host}". They must match.',
    );
  }

  final kindsJson = json[ManifestKeys.connectionKinds];
  if (kindsJson is! List<Object?> || kindsJson.isEmpty) {
    throw const ManifestException(
      '"${ManifestKeys.connectionKinds}" must be a list with at least one connection kind.',
    );
  }
  final kinds = <HostedKindSpec>[];
  for (final (index, kindJson) in kindsJson.indexed) {
    final kind = _parseKind(kindJson, where: 'connection kind ${index + 1}', sourceUrl: sourceUrl);
    if (kinds.any((existing) => existing.id == kind.id)) {
      throw ManifestException('Two connection kinds share the id "${kind.id}".');
    }
    kinds.add(kind);
  }

  return HostedPluginManifest(
    sourceUrl: sourceUrl,
    id: _id(json, where: 'the manifest'),
    name: _string(json, ManifestKeys.name, where: 'the manifest'),
    iconUrl: _url(json, ManifestKeys.iconUrl, where: 'the manifest', sourceUrl: sourceUrl),
    publisher: publisher,
    kinds: kinds,
    json: json,
  );
}

HostedKindSpec _parseKind(Object? json, {required String where, required Uri sourceUrl}) {
  if (json is! Map<String, Object?>) {
    throw ManifestException('$where must be a JSON object.');
  }
  _rejectUnknownKeys(json, const {
    ManifestKeys.id,
    ManifestKeys.label,
    ManifestKeys.signIn,
    ManifestKeys.queryUrl,
    ManifestKeys.whoAmIUrl,
    ManifestKeys.capabilitiesUrl,
  }, where: where);
  final signInJson = json[ManifestKeys.signIn];
  if (signInJson is! Map<String, Object?>) {
    throw ManifestException('"${ManifestKeys.signIn}" in $where must be a JSON object.');
  }
  final signInWhere = '"${ManifestKeys.signIn}" of $where';
  _rejectUnknownKeys(signInJson, const {
    ManifestKeys.authorizeUrl,
    ManifestKeys.tokenUrl,
    ManifestKeys.clientId,
  }, where: signInWhere);
  return HostedKindSpec(
    id: _id(json, where: where),
    label: _string(json, ManifestKeys.label, where: where),
    signIn: HostedSignInSpec(
      authorizeUrl: _url(
        signInJson,
        ManifestKeys.authorizeUrl,
        where: signInWhere,
        sourceUrl: sourceUrl,
      ),
      tokenUrl: _url(signInJson, ManifestKeys.tokenUrl, where: signInWhere, sourceUrl: sourceUrl),
      clientId: _string(signInJson, ManifestKeys.clientId, where: signInWhere),
    ),
    queryUrl: _url(json, ManifestKeys.queryUrl, where: where, sourceUrl: sourceUrl),
    whoAmIUrl: json.containsKey(ManifestKeys.whoAmIUrl)
        ? _url(json, ManifestKeys.whoAmIUrl, where: where, sourceUrl: sourceUrl)
        : null,
    capabilitiesUrl: json.containsKey(ManifestKeys.capabilitiesUrl)
        ? _url(json, ManifestKeys.capabilitiesUrl, where: where, sourceUrl: sourceUrl)
        : null,
  );
}

void _rejectUnknownKeys(Map<String, Object?> json, Set<String> known, {required String where}) {
  for (final key in json.keys) {
    if (!known.contains(key)) {
      throw ManifestException('Unknown field "$key" in $where.');
    }
  }
}

String _string(Map<String, Object?> json, String key, {required String where}) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw ManifestException('"$key" in $where must be a non-empty string.');
  }
  return value.trim();
}

String _id(Map<String, Object?> json, {required String where}) {
  final id = _string(json, ManifestKeys.id, where: where);
  if (!_kIdPattern.hasMatch(id)) {
    throw ManifestException(
      '"${ManifestKeys.id}" in $where must be 1-64 lowercase letters, digits, ".", "_" or "-" '
      '(got "$id").',
    );
  }
  return id;
}

/// A URL field, resolved against [sourceUrl] and required to be https.
Uri _url(Map<String, Object?> json, String key, {required String where, required Uri sourceUrl}) {
  final raw = _string(json, key, where: where);
  final Uri resolved;
  try {
    resolved = sourceUrl.resolve(raw);
  } on FormatException {
    throw ManifestException('"$key" in $where is not a valid URL ("$raw").');
  }
  if (resolved.scheme != 'https' || resolved.host.isEmpty) {
    throw ManifestException('"$key" in $where must be an https:// URL (got "$resolved").');
  }
  return resolved;
}
