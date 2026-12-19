import 'package:flutter/material.dart';

import 'package:widgets/widgets.dart';

/// Portal / Aperture Science palette values. Cool clinical whites, signature
/// portal-orange accent, portal-blue selection highlight. Constants live
/// here; widgets read role-based colors via [AppPalette.of].
class _PortalColors {
  // Aperture lab surfaces: crisp 3-tier clinical layering.
  static const labWhite = Color(0xFFFFFFFF); // primary panel & floating menus
  static const labOffWhite = Color(0xFFF6F6F4); // toolbars & panel headers
  static const labPanel = Color(0xFFEEEEEC); // recessed sidebar, tab strip, status bar
  static const labDisabled = Color(0xFFF2F2F0);

  // Borders: refined neutral hairlines.
  static const seam = Color(0xFFD6D6D4);
  static const seamStrong = Color(0xFFA0A09E);

  // Text: high-contrast charcoal, never harsh pure black.
  static const text = Color(0xFF1A1A1A);
  static const mutedText = Color(0xFF6B6B6B);

  // Signature accent: the orange portal.
  static const portalOrange = Color(0xFFE86100);
  static const portalOrangeSoft = Color(0xFFFFE7D1);

  // Secondary accent: the blue portal (hover/selection).
  static const portalBlue = Color(0xFF1F8AC0);
  static const portalBlueSoft = Color(0xFFEAF3FA);
  static const portalBlueSelected = Color(0xFFCBE4F6);

  // Editing tint: pale orange, "you are touching live state".
  static const editingTint = Color(0xFFFFECD2);

  // Data-type cell colors: tuned for legibility on white.
  static const burntOrange = Color(0xFFB85C00);
  static const deepBlue = Color(0xFF1A6FB4);
  static const apertureGreen = Color(0xFF0E7C66);
  static const purple = Color(0xFF6E2C8B);
  static const teal = Color(0xFF006B7A);
  static const olive = Color(0xFF8B6914);
  static const slate = Color(0xFF3D4955);
  static const nullGray = Color(0xFF9A9A9A);
}

/// Clean geometric sans-serif closest readily available to the Univers / DIN
/// family Aperture Science branding uses.
const _portalUiFontFamily = 'Helvetica Neue';

const portalPalette = AppPalette(
  surface: _PortalColors.labWhite,
  surfaceRaised: _PortalColors.labWhite,
  surfaceRecessed: _PortalColors.labPanel,
  field: _PortalColors.labWhite,
  fieldDisabled: _PortalColors.labDisabled,
  border: _PortalColors.seam,
  borderStrong: _PortalColors.seamStrong,
  text: _PortalColors.text,
  mutedText: _PortalColors.mutedText,
  accent: _PortalColors.portalOrange,
  onAccent: _PortalColors.labWhite,
  accentSoft: _PortalColors.portalOrangeSoft,
  rowHover: _PortalColors.portalBlueSoft,
  rowSelected: _PortalColors.portalBlueSelected,
  rowEditing: _PortalColors.editingTint,
  rowReadOnly: _PortalColors.labPanel,
  typeString: _PortalColors.burntOrange,
  typeNumber: _PortalColors.deepBlue,
  typeBool: _PortalColors.apertureGreen,
  typeDate: _PortalColors.purple,
  typeUuid: _PortalColors.teal,
  typeJson: _PortalColors.olive,
  typeBinary: _PortalColors.slate,
  typeNull: _PortalColors.nullGray,
  // Unused under [ChromeKind.flat] but kept for completeness.
  bevelHighlight: _PortalColors.labWhite,
  bevelShadow: _PortalColors.seam,
  chrome: ChromeKind.flat,
  cornerRadius: 3,
  uiFontFamily: _portalUiFontFamily,
  monoFontFamily: 'Menlo',
  bodyFontSize: 12.5,
  smallFontSize: 11.5,
);

/// Builds the Portal / Aperture Science [ThemeData]. The optional
/// [fontFamily] overrides the default `Helvetica Neue` so consumers can
/// fall back to the platform UI font or a bundled face.
ThemeData buildPortalTheme({String? fontFamily}) {
  final palette = fontFamily == null
      ? portalPalette
      : portalPalette.copyWith(uiFontFamily: fontFamily);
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
    brightness: Brightness.light,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    primaryColor: palette.accent,
    canvasColor: palette.surface,
    scaffoldBackgroundColor: palette.surface,
    cardColor: palette.surfaceRaised,
    dividerColor: palette.border,
    hintColor: palette.mutedText,
    // No ink splash: InkSparkle spreads over 617 ms after every click,
    // which reads as lag in a desktop app.
    splashFactory: NoSplash.splashFactory,
    highlightColor: palette.accent.withValues(alpha: 0.10),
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
        letterSpacing: 0.2,
        height: 1.2,
      ),
      titleMedium: TextStyle(
        color: palette.text,
        fontFamily: palette.uiFontFamily,
        fontSize: palette.bodyFontSize,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.15,
        height: 1.2,
      ),
      titleSmall: boldText,
    ),
    colorScheme: const ColorScheme.light(
      primary: _PortalColors.portalOrange,
      secondary: _PortalColors.portalBlue,
      onSecondary: _PortalColors.labWhite,
      onSurface: _PortalColors.text,
      surfaceContainer: _PortalColors.labPanel,
      surfaceContainerHigh: _PortalColors.labOffWhite,
      surfaceContainerHighest: _PortalColors.labOffWhite,
      error: Color(0xFFC1272D),
      tertiaryContainer: _PortalColors.portalBlueSoft,
      onTertiaryContainer: _PortalColors.text,
      errorContainer: Color(0xFFFFE5E5),
      onErrorContainer: Color(0xFF8B0000),
      primaryContainer: _PortalColors.portalOrangeSoft,
      onPrimaryContainer: _PortalColors.text,
      outline: _PortalColors.seamStrong,
      outlineVariant: _PortalColors.seam,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 10.0,
      shadowColor: Colors.black.withValues(alpha: 0.16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(palette.cornerRadius + 2.0),
        side: BorderSide(color: palette.border),
      ),
      titleTextStyle: TextStyle(
        color: palette.text,
        fontFamily: palette.uiFontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.15,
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
        side: BorderSide(color: palette.border),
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
      border: outline(palette.border),
      enabledBorder: outline(palette.border),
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
        fontWeight: FontWeight.w600,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: palette.border),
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
            side: BorderSide(color: palette.border),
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
        textStyle: TextStyle(
          color: palette.onAccent,
          fontFamily: palette.uiFontFamily,
          fontSize: palette.bodyFontSize,
          fontWeight: FontWeight.w600,
        ),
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
        textStyle: TextStyle(
          color: palette.onAccent,
          fontFamily: palette.uiFontFamily,
          fontSize: palette.bodyFontSize,
          fontWeight: FontWeight.w600,
        ),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2.5)),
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
        return palette.borderStrong.withValues(alpha: 0.55);
      }),
    ),
    iconTheme: IconThemeData(color: palette.text, size: 16.0),
    dividerTheme: DividerThemeData(
      color: palette.border,
      space: 1,
      thickness: 1.0,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xFF1F2328),
      contentTextStyle: TextStyle(
        color: _PortalColors.labWhite,
        fontFamily: palette.uiFontFamily,
        fontSize: palette.bodyFontSize,
        fontWeight: FontWeight.w500,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: const BorderSide(color: Color(0xFF383E46)),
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
      backgroundColor: palette.surfaceRecessed,
      surfaceTintColor: Colors.transparent,
      foregroundColor: palette.text,
      elevation: 0.0,
      shape: Border(bottom: BorderSide(color: palette.border)),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      preferBelow: true,
      decoration: BoxDecoration(
        color: const Color(0xFF1F2328),
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 8.0,
            offset: const Offset(0.0, 3.0),
          ),
        ],
      ),
      textStyle: TextStyle(
        color: _PortalColors.labWhite,
        fontFamily: palette.uiFontFamily,
        fontSize: palette.smallFontSize,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return palette.onAccent;
        return palette.surface;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return palette.accent;
        return palette.border;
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
            side: BorderSide(color: palette.border),
          ),
        ),
        elevation: const WidgetStatePropertyAll(6),
      ),
      textStyle: bodyText,
    ),
  );
}

/// [AppTheme] wrapper around [buildPortalTheme] for theme registries.
class PortalTheme implements AppTheme {
  const PortalTheme({this.fontFamily});

  /// Overrides the default `Helvetica Neue`: pass any platform font.
  final String? fontFamily;

  @override
  String get name => 'Portal';

  @override
  ThemeData get themeData => buildPortalTheme(fontFamily: fontFamily);
}
