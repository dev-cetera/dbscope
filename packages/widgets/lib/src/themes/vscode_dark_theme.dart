import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../palette.dart';

/// VS Code "Dark Modern" palette values. Constants live here; widgets read
/// role-based colors via [AppPalette.of].
class _VsCodeDark {
  // Workbench surfaces: clear 3-tier layering (recessed chrome -> canvas -> floating).
  static const sideBarBg = Color(0xFF181818); // recessed sidebar, tab strip, status bar
  static const editorBg = Color(0xFF1F1F1F); // primary workspace & grid canvas
  static const elevatedBg = Color(0xFF252526); // headers, popups, dialogs, tooltips

  // Inputs / fields.
  static const inputBg = Color(0xFF2B2B2D);
  static const inputDisabledBg = Color(0xFF242426);

  // Borders.
  static const border = Color(0xFF2E2E30);
  static const borderStrong = Color(0xFF454548);

  // Text.
  static const foreground = Color(0xFFD4D4D4);
  static const descriptionForeground = Color(0xFF969696);

  // Accent / focus / selection.
  static const accent = Color(0xFF0078D4);
  static const accentText = Color(0xFFFFFFFF);
  static const accentSoft = Color(0xFF04395E); // list.activeSelectionBackground

  // List / row states.
  static const listHover = Color(0xFF2A2D2E); // list.hoverBackground
  static const listActiveSel = Color(0xFF04395E);

  // Editor highlight tints.
  static const editingTint = Color(0xFF3C3C00); // soft amber on dark

  // Syntax token colors from the Dark Modern theme.
  static const tokenString = Color(0xFFCE9178); // strings
  static const tokenNumber = Color(0xFFB5CEA8); // numeric literals
  static const tokenKeyword = Color(0xFF569CD6); // true / false / null keyword
  static const tokenType = Color(0xFF4EC9B0); // class / type names
  static const tokenFunction = Color(0xFFDCDCAA); // function names
  static const tokenVariable = Color(0xFF9CDCFE); // variables / properties
  static const tokenRegex = Color(0xFFD7BA7D); // regex / dates feel
  static const tokenComment = Color(0xFF6A9955); // comments
}

const vsCodeDarkPalette = AppPalette(
  surface: _VsCodeDark.editorBg,
  surfaceRaised: _VsCodeDark.elevatedBg,
  surfaceRecessed: _VsCodeDark.sideBarBg,
  field: _VsCodeDark.inputBg,
  fieldDisabled: _VsCodeDark.inputDisabledBg,
  border: _VsCodeDark.border,
  borderStrong: _VsCodeDark.borderStrong,
  text: _VsCodeDark.foreground,
  mutedText: _VsCodeDark.descriptionForeground,
  accent: _VsCodeDark.accent,
  onAccent: _VsCodeDark.accentText,
  accentSoft: _VsCodeDark.accentSoft,
  rowHover: _VsCodeDark.listHover,
  rowSelected: _VsCodeDark.listActiveSel,
  rowEditing: _VsCodeDark.editingTint,
  rowReadOnly: _VsCodeDark.inputDisabledBg,
  typeString: _VsCodeDark.tokenString,
  typeNumber: _VsCodeDark.tokenNumber,
  typeBool: _VsCodeDark.tokenKeyword,
  typeDate: _VsCodeDark.tokenRegex,
  typeUuid: _VsCodeDark.tokenType,
  typeJson: _VsCodeDark.tokenFunction,
  typeBinary: _VsCodeDark.tokenVariable,
  typeNull: _VsCodeDark.tokenComment,
  // Unused under [ChromeKind.flat] but kept for completeness.
  bevelHighlight: _VsCodeDark.border,
  bevelShadow: _VsCodeDark.border,
  chrome: ChromeKind.flat,
  cornerRadius: 4,
  uiFontFamily: '.AppleSystemUIFont',
  monoFontFamily: 'Menlo',
  bodyFontSize: 13,
  smallFontSize: 12,
);

/// The logo's orange (`site/assets/dbscope_icon.svg` background).
const _dbscopeOrange = Color(0xFFE5452B);

/// Deep rust that plays the role Dark Modern's `#04395E` navy plays:
/// selected rows and soft accent fills, dark enough for `#D4D4D4` text.
const _dbscopeOrangeSoft = Color(0xFF5C2216);

/// VS Code Dark Modern with the blue accent swapped for the dbscope logo's
/// orange. Every other role (surfaces, text, syntax tokens) is unchanged.
final AppPalette vsCodeOrangePalette = vsCodeDarkPalette.copyWith(
  accent: _dbscopeOrange,
  accentSoft: _dbscopeOrangeSoft,
  rowSelected: _dbscopeOrangeSoft,
);

/// Builds the VS Code Dark Modern [ThemeData]. The optional [fontFamily]
/// overrides the default `.AppleSystemUIFont`.
ThemeData buildVsCodeDarkTheme({String? fontFamily}) =>
    buildVsCodeThemeFromPalette(vsCodeDarkPalette, fontFamily: fontFamily);

/// Builds the orange variant of VS Code Dark Modern (see
/// [vsCodeOrangePalette]). The optional [fontFamily] overrides the default
/// `.AppleSystemUIFont`.
ThemeData buildVsCodeOrangeTheme({String? fontFamily}) =>
    buildVsCodeThemeFromPalette(vsCodeOrangePalette, fontFamily: fontFamily);

/// Builds a flat, dark desktop [ThemeData] from [base]. Both the blue and
/// orange variants go through here, so they differ only by palette.
ThemeData buildVsCodeThemeFromPalette(AppPalette base, {String? fontFamily}) {
  final palette = fontFamily == null ? base : base.copyWith(uiFontFamily: fontFamily);
  final radius = BorderRadius.circular(palette.cornerRadius);

  OutlineInputBorder outline(Color color) => OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: color),
  );

  final bodyText = palette.bodyText;
  final smallText = palette.smallText;
  final boldText = palette.boldText;

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    primaryColor: palette.accent,
    canvasColor: palette.surface,
    scaffoldBackgroundColor: palette.surface,
    cardColor: palette.surfaceRaised,
    dividerColor: palette.border,
    hintColor: palette.mutedText,
    // No ink splash: InkSparkle spreads over 617 ms after every click,
    // which reads as lag in a desktop app. Hover and pressed highlights
    // still show at once, as in VS Code itself.
    splashFactory: NoSplash.splashFactory,
    highlightColor: palette.accent.withValues(alpha: 0.12),
    hoverColor: palette.rowHover,
    focusColor: palette.accent.withValues(alpha: 0.18),
    fontFamily: palette.uiFontFamily,
    extensions: [palette],
    textTheme: TextTheme(
      bodyLarge: bodyText,
      bodyMedium: bodyText,
      bodySmall: smallText,
      labelLarge: bodyText,
      labelMedium: bodyText,
      labelSmall: smallText,
      titleLarge: TextStyle(
        color: palette.text,
        fontFamily: palette.uiFontFamily,
        fontSize: 14.0,
        fontWeight: FontWeight.w600,
        height: 1.2,
      ),
      titleMedium: boldText,
      titleSmall: boldText,
    ),
    colorScheme: ColorScheme.dark(
      primary: palette.accent,
      onPrimary: palette.onAccent,
      secondary: palette.accent,
      onSecondary: palette.onAccent,
      surface: palette.surface,
      onSurface: palette.text,
      surfaceContainer: palette.surfaceRecessed,
      surfaceContainerHigh: palette.surfaceRaised,
      surfaceContainerHighest: palette.surfaceRaised,
      error: const Color(0xFFF48771),
      onError: palette.onAccent,
      tertiaryContainer: palette.accentSoft,
      onTertiaryContainer: palette.text,
      errorContainer: const Color(0xFF5A1D1D),
      onErrorContainer: const Color(0xFFFFB4AB),
      primaryContainer: palette.accentSoft,
      onPrimaryContainer: palette.text,
      outline: palette.borderStrong,
      outlineVariant: palette.border,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 10.0,
      shadowColor: Colors.black.withValues(alpha: 0.55),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(palette.cornerRadius + 2.0),
        side: BorderSide(color: palette.borderStrong),
      ),
      titleTextStyle: TextStyle(
        color: palette.text,
        fontFamily: palette.uiFontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: bodyText,
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.text,
        side: BorderSide(color: palette.borderStrong),
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 11.0, vertical: 5.0),
        minimumSize: const Size(0.0, 28.0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: bodyText,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: palette.surface,
        selectedBackgroundColor: palette.accentSoft,
        foregroundColor: palette.text,
        selectedForegroundColor: palette.text,
        side: BorderSide(color: palette.borderStrong),
        shape: RoundedRectangleBorder(borderRadius: radius),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: bodyText,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 8.0,
        vertical: 7.0,
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 28.0, minHeight: 28.0),
      suffixIconConstraints: const BoxConstraints(minWidth: 28.0, minHeight: 28.0),
      border: outline(palette.borderStrong),
      enabledBorder: outline(palette.borderStrong),
      focusedBorder: outline(palette.accent),
      labelStyle: TextStyle(
        color: palette.mutedText,
        fontFamily: palette.uiFontFamily,
        fontSize: palette.bodyFontSize,
      ),
      hintStyle: TextStyle(
        color: palette.mutedText,
        fontFamily: palette.uiFontFamily,
        fontSize: palette.bodyFontSize,
      ),
      floatingLabelStyle: TextStyle(
        color: palette.accent,
        fontFamily: palette.uiFontFamily,
        fontSize: palette.bodyFontSize,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: palette.borderStrong),
      ),
      textStyle: bodyText,
      elevation: 6.0,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(palette.surfaceRaised),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: palette.borderStrong),
          ),
        ),
        elevation: const WidgetStatePropertyAll(6),
      ),
    ),
    cardTheme: CardThemeData(
      color: palette.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0.0,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: palette.border),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: palette.onAccent,
        shape: RoundedRectangleBorder(borderRadius: radius),
        elevation: 0.0,
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 5.0),
        minimumSize: const Size(0.0, 28.0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: boldText,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: palette.onAccent,
        shape: RoundedRectangleBorder(borderRadius: radius),
        elevation: 0.0,
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 5.0),
        minimumSize: const Size(0.0, 28.0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: boldText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.text,
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 5.0),
        minimumSize: const Size(0.0, 26.0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: bodyText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: palette.text,
        hoverColor: palette.rowHover,
        shape: RoundedRectangleBorder(borderRadius: radius),
        backgroundColor: Colors.transparent,
        padding: const EdgeInsets.all(4.0),
        minimumSize: const Size(26.0, 26.0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.0)),
      side: BorderSide(color: palette.borderStrong),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6.0),
      radius: const Radius.circular(3.0),
      crossAxisMargin: 2.0,
      mainAxisMargin: 2.0,
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.dragged) || states.contains(WidgetState.hovered)) {
          return palette.mutedText.withValues(alpha: 0.65);
        }
        return palette.borderStrong.withValues(alpha: 0.65);
      }),
    ),
    iconTheme: IconThemeData(color: palette.text, size: 16.0),
    dividerTheme: DividerThemeData(
      color: palette.border,
      space: 1,
      thickness: 1.0,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.surfaceRaised,
      contentTextStyle: TextStyle(
        color: palette.text,
        fontFamily: palette.uiFontFamily,
        fontSize: palette.bodyFontSize,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: palette.borderStrong),
      ),
      elevation: 6.0,
      behavior: SnackBarBehavior.floating,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.accent,
      linearTrackColor: palette.border,
      circularTrackColor: palette.border,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: _VsCodeDark.sideBarBg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: palette.text,
      elevation: 0.0,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      preferBelow: true,
      decoration: BoxDecoration(
        color: palette.surfaceRaised,
        borderRadius: radius,
        border: Border.all(color: palette.borderStrong),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.40),
            blurRadius: 8.0,
            offset: const Offset(0.0, 3.0),
          ),
        ],
      ),
      textStyle: TextStyle(
        color: palette.text,
        fontFamily: palette.uiFontFamily,
        fontSize: palette.smallFontSize,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return palette.onAccent;
        return palette.mutedText;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return palette.accent;
        return palette.surfaceRecessed;
      }),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 10.0),
      minVerticalPadding: 2,
      dense: true,
      textColor: palette.text,
      iconColor: palette.text,
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(palette.surfaceRaised),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: palette.borderStrong),
          ),
        ),
        elevation: const WidgetStatePropertyAll(6),
      ),
      textStyle: bodyText,
    ),
  );
}

/// [AppTheme] wrapper around [buildVsCodeDarkTheme] for theme registries.
class VsCodeDarkTheme implements AppTheme {
  const VsCodeDarkTheme({this.fontFamily});

  /// Overrides the default `.AppleSystemUIFont`: pass any platform font.
  final String? fontFamily;

  @override
  String get name => 'VS Code Dark';

  @override
  ThemeData get themeData => buildVsCodeDarkTheme(fontFamily: fontFamily);
}

/// [AppTheme] wrapper around [buildVsCodeOrangeTheme] for theme registries.
class VsCodeOrangeTheme implements AppTheme {
  const VsCodeOrangeTheme({this.fontFamily});

  /// Overrides the default `.AppleSystemUIFont`: pass any platform font.
  final String? fontFamily;

  @override
  String get name => 'dbscope Orange';

  @override
  ThemeData get themeData => buildVsCodeOrangeTheme(fontFamily: fontFamily);
}
