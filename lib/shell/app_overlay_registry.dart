import 'package:flutter/widgets.dart';

/// Process-wide registry of plugin overlays: widgets mounted in the root
/// `Stack` of every window whatever the theme, above the shell. A plugin
/// uses one for status it must show without a menu click, such as a
/// banner saying something it loaded at startup broke. Theme-only
/// decorations belong on `ThemePlugin.overlays` instead.
///
/// Overlays register once at startup and are read when the root builds, so
/// an overlay that changes shows itself by listening to its own state.
class AppOverlayRegistry {
  AppOverlayRegistry._();
  static final instance = AppOverlayRegistry._();

  final List<WidgetBuilder> _builders = [];

  void register(WidgetBuilder builder) => _builders.add(builder);

  List<WidgetBuilder> get all => List.unmodifiable(_builders);
}
