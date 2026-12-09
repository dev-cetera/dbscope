// Manifest JSON shared by the hosted-plugin tests.

final Uri kManifestUrl = Uri.parse('https://api.example.com/v1/dbscope-plugin');

/// A valid manifest as served from [kManifestUrl], with relative URLs.
/// Every call returns a fresh copy a test may change.
Map<String, Object?> validManifestJson({
  String id = 'com.example.reports',
  String name = 'Example Reports',
}) => {
  'dbscopePluginFormat': 1,
  'id': id,
  'name': name,
  'iconUrl': 'icon.png',
  'publisher': 'api.example.com',
  'connectionKinds': [
    {
      'id': 'warehouse',
      'label': 'Example warehouse',
      'signIn': {
        'authorizeUrl': 'https://auth.example.net/authorize',
        'tokenUrl': '/v1/oauth/token',
        'clientId': 'dbscope',
      },
      'queryUrl': '/v1/dbscope/query',
      'whoAmIUrl': '/v1/dbscope/me',
      'capabilitiesUrl': '/v1/dbscope/capabilities',
    },
  ],
};
