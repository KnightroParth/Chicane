import 'package:flutter/material.dart';

/// Core design tokens for Chicane.
/// Vermilion is strictly reserved for redline, hazards, active recording, and SOS.
class ChicaneColors {
  ChicaneColors._();

  static const Color asphalt = Color(0xFF0B0D0F);
  static const Color slate = Color(0xFF14171C);
  static const Color hairlineDark = Color(0xFF232830);
  static const Color bone = Color(0xFFF2F0EB);
  static const Color mutedDark = Color(0xFF8A8F98);

  static const Color paper = Color(0xFFF4F2ED);
  static const Color cardLight = Color(0xFFECE9E1);
  static const Color hairlineLight = Color(0xFFD2CCC0);
  static const Color carbon = Color(0xFF111315);
  static const Color mutedLight = Color(0xFF5D5952);

  /// Reserved solely for redline, hazards, recording state, and SOS.
  static const Color vermilion = Color(0xFFE8452C);
}

class ChicaneMetrics {
  ChicaneMetrics._();

  /// Minimum interactive size for gloved hands on handlebars.
  static const double gloveTarget = 56.0;
  static const double panelRadius = 10.0;
  static const double edgePadding = 16.0;
}

class ChicaneTheme {
  ChicaneTheme._();

  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  static TextStyle monoReadout({
    required Color color,
    double size = 12,
    FontWeight weight = FontWeight.w600,
    double letterSpacing = 0.6,
  }) {
    return TextStyle(
      fontFamily: 'monospace',
      color: color,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      fontFeatures: tabularFigures,
    );
  }

  static ThemeData dark() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: ChicaneColors.asphalt,
      colorScheme: const ColorScheme.dark(
        surface: ChicaneColors.slate,
        onSurface: ChicaneColors.bone,
        primary: ChicaneColors.bone,
        onPrimary: ChicaneColors.asphalt,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: ChicaneColors.slate,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
          side: const BorderSide(color: ChicaneColors.hairlineDark),
        ),
      ),
      useMaterial3: true,
    );
  }

  static ThemeData daylight() {
    return ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: ChicaneColors.paper,
      colorScheme: const ColorScheme.light(
        surface: ChicaneColors.cardLight,
        onSurface: ChicaneColors.carbon,
        primary: ChicaneColors.carbon,
        onPrimary: ChicaneColors.paper,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: ChicaneColors.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ChicaneMetrics.panelRadius),
          side: const BorderSide(color: ChicaneColors.hairlineLight),
        ),
      ),
      useMaterial3: true,
    );
  }
}
