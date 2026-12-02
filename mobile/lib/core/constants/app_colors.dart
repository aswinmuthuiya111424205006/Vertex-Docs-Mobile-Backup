import 'package:flutter/material.dart';

/// Centralized Design System Colors for JM Doxs (Vertex Docs Mobile).
///
/// Official JM Vertex Brand Palette:
/// - Deep Black: #020B07
/// - Forest Green: #003B20
/// - Emerald Green: #00A844
/// - Neon Green: #39FF14
/// - Soft White: #F7FAF8
/// - White: #FFFFFF
/// - Secondary Text: #66736B
class AppColors {
  // Official JM Vertex Brand Constants
  static const Color deepBlack = Color(0xFF020B07);
  static const Color forestGreen = Color(0xFF003B20);
  static const Color emeraldGreen = Color(0xFF00A844);
  static const Color neonGreen = Color(0xFF39FF14);
  static const Color softWhite = Color(0xFFF7FAF8);
  static const Color white = Color(0xFFFFFFFF);
  static const Color secondaryTextLight = Color(0xFF66736B);

  // Core Brand Colors (Light Theme Specification)
  static const Color primary = emeraldGreen; // Vibrant Emerald (#00A844)
  static const Color primaryDark = forestGreen; // Forest Green (#003B20)
  static const Color deepPurple =
      forestGreen; // Backwards-compatible alias for primaryDark
  static const Color accent = neonGreen; // Neon Green (#39FF14)
  static const Color accentViolet =
      emeraldGreen; // Backwards-compatible alias for primary emerald
  static const Color secondary = forestGreen; // Secondary Forest Green
  static const Color lightPurple = Color(
    0xFFE8F5EE,
  ); // Soft Pastel Green container
  static const Color primarySoft = Color(
    0xFFE8F5EE,
  ); // Alias for soft green container
  static const Color background =
      softWhite; // Clean Canvas Background (#F7FAF8)
  static const Color surface = white; // Pure White Surface (#FFFFFF)
  static const Color text = Color(0xFF102219); // Primary Main Text (#102219)
  static const Color textSecondary =
      secondaryTextLight; // Secondary Text (#66736B)
  static const Color border = Color(
    0xFFDCE8E0,
  ); // Border Soft Green-Grey (#DCE8E0)
  static const Color borderStrong = Color(0xFFB5CCC0); // High-contrast border
  static const Color disabledBackground = Color(
    0xFFE2EBE5,
  ); // Accessible disabled button background
  static const Color disabledForeground = Color(
    0xFF829489,
  ); // Accessible disabled button text (WCAG AA)
  static const Color success = Color(0xFF00A844); // Vibrant Emerald Success
  static const Color warning = Color(0xFFF59E0B); // Amber Warning
  static const Color error = Color(0xFFEF4444); // Crimson Error
  static const Color cloudAccent = Color(0xFF00A844); // Brand Accent
  static const Color selectedNavigation =
      emeraldGreen; // Selected Navigation in Light Mode (#00A844)

  // Legacy & Dark Navy compatibility
  static const Color darkNavy = Color(0xFF102219); // Primary Dark Text
  static const Color navyPrimary = primary;
  static const Color navyDark = deepPurple;
  static const Color royalBlue = primary;
  static const Color royalBlueLight = Color(0xFF00C752);
  static const Color royalBlueSoft = primarySoft;
  static const Color lightBlue = Color(0xFFE8F5EE);

  // Backgrounds & Surfaces (Light)
  static const Color surfaceWhite = surface;
  static const Color surfaceCard = surface;
  static const Color surfaceMuted = Color(0xFFF0F5F2);
  static const Color surfaceHighlight = Color(0xFFF5FAF7);

  // Dark Theme Palette (Request Signatures Dark Black-Green & Emerald Specification)
  static const Color darkPrimary = Color(0xFF00E676); // Primary Green (#00E676)
  static const Color darkSecondary = Color(
    0xFF00C853,
  ); // Secondary Green (#00C853)
  static const Color darkBackground = Color(
    0xFF020B09,
  ); // Main Background (#020B09)
  static const Color darkSurface = Color(
    0xFF071713,
  ); // Surface Background (#071713)
  static const Color darkSurfaceCard = Color(
    0xFF0C201A,
  ); // Card Background (#0C201A)
  static const Color darkElevatedSurface = Color(
    0xFF10241E,
  ); // Secondary Surface (#10241E)
  static const Color darkSecondaryCard = Color(
    0xFF10241E,
  ); // Secondary Surface (#10241E)
  static const Color darkSurfaceMuted = Color(
    0xFF10241E,
  ); // Input / Muted Surface (#10241E)
  static const Color darkAccent = Color(0xFF00E676); // Primary Green (#00E676)
  static const Color darkBorder = Color(0xFF087A43); // Border (#087A43)
  static const Color darkBorderStrong = Color(
    0xFF087A43,
  ); // Strong Border (#087A43)
  static const Color darkTextPrimary = white; // Main Text (#FFFFFF)
  static const Color darkTextSecondary = Color(
    0xFFAAB8B2,
  ); // Secondary Text (#AAB8B2)
  static const Color darkTextMuted = Color(
    0xFF68756F,
  ); // Disabled / Muted Text (#68756F)
  static const Color darkDisabledBackground = Color(
    0xFF10241E,
  ); // Dark disabled background (#10241E)
  static const Color darkDisabledForeground = Color(
    0xFF68756F,
  ); // Disabled text (#68756F)
  static const Color darkSelectedNavigation = Color(
    0xFF00E676,
  ); // Selected Navigation (#00E676)
  static const Color darkError = Color(0xFFFF5252); // Dark Error (#FF5252)

  // Theme-Aware Helpers
  static bool isDarkMode(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color surfaceColor(BuildContext context) =>
      isDarkMode(context) ? darkSurface : surface;

  static Color surfaceCardColor(BuildContext context) =>
      isDarkMode(context) ? darkSurfaceCard : surfaceCard;

  static Color elevatedSurfaceColor(BuildContext context) =>
      isDarkMode(context) ? darkElevatedSurface : surfaceMuted;

  static Color secondaryCardColor(BuildContext context) =>
      isDarkMode(context) ? darkSecondaryCard : surfaceCard;

  static Color backgroundColor(BuildContext context) =>
      isDarkMode(context) ? darkBackground : background;

  static Color textColor(BuildContext context) =>
      isDarkMode(context) ? darkTextPrimary : text;

  static Color textSecondaryColor(BuildContext context) =>
      isDarkMode(context) ? darkTextSecondary : textSecondary;

  static Color textMutedColor(BuildContext context) =>
      isDarkMode(context) ? darkTextMuted : textMuted;

  static Color borderColor(BuildContext context) =>
      isDarkMode(context) ? darkBorder : border;

  static Color primaryColor(BuildContext context) =>
      isDarkMode(context) ? darkPrimary : primary;

  static Color secondaryColor(BuildContext context) =>
      isDarkMode(context) ? darkSecondary : secondary;

  static Color accentColor(BuildContext context) =>
      isDarkMode(context) ? darkAccent : accent;

  static Color errorColor(BuildContext context) =>
      isDarkMode(context) ? darkError : error;

  static Color selectedNavigationColor(BuildContext context) =>
      isDarkMode(context) ? darkSelectedNavigation : selectedNavigation;

  static Color surfaceMutedColor(BuildContext context) =>
      isDarkMode(context) ? darkSurfaceMuted : surfaceMuted;

  static Color inputFillColor(BuildContext context) =>
      isDarkMode(context) ? darkSurfaceMuted : surfaceMuted;

  static Color disabledBackgroundColor(BuildContext context) =>
      isDarkMode(context) ? darkDisabledBackground : disabledBackground;

  static Color disabledForegroundColor(BuildContext context) =>
      isDarkMode(context) ? darkDisabledForeground : disabledForeground;

  // Borders & Dividers
  static const Color borderSubtle = Color(0xFFE8F2EC);
  static const Color borderFocus = primary;

  // Typography
  static const Color textPrimary = text;
  static const Color textMuted = Color(0xFF829489);
  static const Color textWhite = Color(0xFFFFFFFF);

  // File Type Specific Badges / Accents
  static const Color pdfRed = Color(0xFFEF4444);
  static const Color pdfRedLight = Color(0xFFFEECEC);
  static const Color wordBlue = Color(0xFF3488F6);
  static const Color wordBlueLight = Color(0xFFEFF6FF);
  static const Color excelGreen = Color(0xFF107C41);
  static const Color excelGreenLight = Color(0xFFE8F5E9);
  static const Color pptOrange = Color(0xFFD83B01);
  static const Color pptOrangeLight = Color(0xFFFFF3E0);
  static const Color imagePurple = Color(0xFF00A844);
  static const Color imagePurpleLight = Color(0xFFE8F5EE);

  // Status & Badges
  static const Color goldAccent = Color(0xFFF59E0B);
  static const Color goldLight = Color(0xFFFEF3C7);
  static const Color successSoft = Color(0xFFE8F7F0);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color errorSoft = Color(0xFFFEECEC);

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [forestGreen, emeraldGreen],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient deepPurpleGradient = LinearGradient(
    colors: [forestGreen, emeraldGreen],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient heroGradient = LinearGradient(
    colors: [forestGreen, emeraldGreen],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient purpleBlueGradient = LinearGradient(
    colors: [forestGreen, emeraldGreen],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient cardAccentGradient = LinearGradient(
    colors: [forestGreen, emeraldGreen, neonGreen],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient darkCardGradient = LinearGradient(
    colors: [Color(0xFF071713), Color(0xFF0C201A)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient softCardGradient = LinearGradient(
    colors: [white, softWhite],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  // Shadows
  static const List<BoxShadow> subtleShadow = [
    BoxShadow(color: Color(0x0A020B07), blurRadius: 16, offset: Offset(0, 4)),
  ];

  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x0D020B07), blurRadius: 20, offset: Offset(0, 6)),
  ];

  static const List<BoxShadow> primaryGlow = [
    BoxShadow(color: Color(0x3300A844), blurRadius: 16, offset: Offset(0, 6)),
  ];

  // Editor A4 Page Canvas
  static const Color a4PageBackground = Color(0xFFFFFFFF);
  static const Color a4PageShadow = Color(0x14000000);
}
