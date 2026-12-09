// A database driver can hand back value objects of its own (package:postgres
// decodes a `point` column to a `Point`) whose Dart text is not input the
// database accepts. The plugin that owns the driver registers how to write
// them as the database's input text; the cell editor and the cell-edit guard
// read it here, so core never imports a driver.

/// The database's input text for [value] when it is one of this driver's own
/// value objects, else null.
typedef DriverValueText = String? Function(Object value);

/// Process-wide registry, filled by connection-kind plugins through
/// `host.driverValueTexts`.
class DriverValueTextRegistry {
  DriverValueTextRegistry._();
  static final instance = DriverValueTextRegistry._();

  final Map<String, DriverValueText> _byPluginId = {};

  /// Registers [inputText] for the plugin [pluginId]. Registering the same
  /// id again replaces it.
  void register(String pluginId, DriverValueText inputText) {
    _byPluginId[pluginId] = inputText;
  }

  /// [value] in its database's input syntax when a registered driver knows
  /// its type, else [value] unchanged.
  Object? inputTextOf(Object? value) {
    if (value == null) return null;
    for (final inputText in _byPluginId.values) {
      final text = inputText(value);
      if (text != null) return text;
    }
    return value;
  }
}
