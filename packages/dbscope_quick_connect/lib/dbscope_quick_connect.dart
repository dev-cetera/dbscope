// Quick connect for DBScope: connect to a connection offer another tool
// serves at an address. The offer format and flow are in
// docs/architecture.md ("Quick connect").
//
// Usage: register the plugin once during app startup —
//
// DbscopePluginRegistry.instance.register(QuickConnectPlugin());

export 'src/plugin.dart' show QuickConnectPlugin;
