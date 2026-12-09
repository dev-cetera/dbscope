// Hosted plugins for DBScope: connection kinds described by a JSON
// manifest fetched from an HTTPS endpoint. The format and flow are in
// docs/architecture.md ("Hosted plugins").
//
// Usage: register the plugin once during app startup —
//
// DbscopePluginRegistry.instance.register(HostedPluginsPlugin());

export 'src/plugin.dart' show HostedPluginsPlugin;
