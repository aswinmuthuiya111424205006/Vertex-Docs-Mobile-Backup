import 'package:flutter/material.dart';

/// Official JM Vertex Docs AI Agent Color Theme.
///
/// Designed with strict adherence to the brand specification:
/// - Neon green: #39FF00
/// - Primary green: #00C853
/// - Deep green: #003B20
/// - Black: #050B08
/// - Dark surface: #101A14
/// - White: #FFFFFF
/// - Light background: #F7FAF8
/// - Secondary text: #718078
class AiAgentTheme {
  // Brand Color Palette Constants
  static const Color neonGreen = Color(0xFF39FF00);
  static const Color primaryGreen = Color(0xFF00C853);
  static const Color deepGreen = Color(0xFF003B20);
  static const Color black = Color(0xFF050B08);
  static const Color darkSurface = Color(0xFF101A14);
  static const Color white = Color(0xFFFFFFFF);
  static const Color lightBackground = Color(0xFFF7FAF8);
  static const Color brandSecondaryText = Color(0xFF718078);

  // Light Theme Specification Constants
  static const Color backgroundLight = Color(0xFFF7FAF8);
  static const Color cardSurfaceLight = Color(0xFFFFFFFF);
  static const Color borderLight = Color(0xFFDFE9E1);
  static const Color primaryTextLight = Color(0xFF050B08);
  static const Color secondaryTextLight = Color(0xFF718078);
  static const Color primaryGreenLight = Color(0xFF00C853);
  static const Color accentLimeLight = Color(0xFF39FF00);

  // Dark Theme Specification Constants
  static const Color backgroundDark = Color(0xFF050B08);
  static const Color cardSurfaceDark = Color(0xFF101A14);
  static const Color borderDark = Color(0xFF003B20);
  static const Color primaryTextDark = Color(0xFFFFFFFF);
  static const Color secondaryTextDark = Color(0xFF8B9E93);
  static const Color primaryGreenDark = Color(0xFF00C853);
  static const Color accentLimeDark = Color(0xFF39FF00);

  // Backwards-compatible aliases
  static const Color deepEmerald = Color(0xFF003B20);
  static const Color brightGreen = Color(0xFF00C853);
  static const Color lightGreen = Color(0xFFE9F8EE);

  // Gradients
  static const LinearGradient heroGradient = LinearGradient(
    colors: [Color(0xFF003B20), Color(0xFF00C853)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient glowGradient = LinearGradient(
    colors: [Color(0xFF00C853), Color(0xFF39FF00)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient buttonGradient = LinearGradient(
    colors: [Color(0xFF00C853), Color(0xFF16B84E)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient subtleGreenGradient = LinearGradient(
    colors: [Color(0xFFE9F8EE), Color(0xFFF7FAF8)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  // Dynamic Theme-Aware Helpers
  static Color background(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? backgroundDark
          : backgroundLight;

  static Color cardSurface(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? cardSurfaceDark
          : cardSurfaceLight;

  static Color border(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? borderDark
          : borderLight;

  static Color primaryText(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? primaryTextDark
          : primaryTextLight;

  static Color secondaryTextColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? secondaryTextDark
          : secondaryTextLight;

  // For compatibility with previous calls
  static Color secondaryText(BuildContext context) => secondaryTextColor(context);

  static Color primaryGreenColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? primaryGreenDark
          : primaryGreenLight;

  static Color accentLime(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? accentLimeDark
          : accentLimeLight;

  static List<BoxShadow> softShadow(BuildContext context) => [
        BoxShadow(
          color: Theme.of(context).brightness == Brightness.dark
              ? Colors.black.withValues(alpha: 0.5)
              : const Color(0x0C003B20),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
      ];

  static List<BoxShadow> heroShadow = [
    BoxShadow(
      color: const Color(0xFF003B20).withValues(alpha: 0.35),
      blurRadius: 22,
      offset: const Offset(0, 8),
    ),
  ];
}
