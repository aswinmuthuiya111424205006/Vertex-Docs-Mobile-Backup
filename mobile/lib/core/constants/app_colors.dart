import 'package:flutter/material.dart';

/// Centralized Design System Colors for Vertex Docs Mobile.
///
/// Refreshed Modern Palette:
/// - Primary Purple: #7138F0
/// - Deep Purple: #4920B9
/// - Accent Violet: #8B5CF6
/// - Light Purple: #F1EAFF
/// - Main Background: #F8F7FC
/// - Card Background: #FFFFFF
/// - Primary Text: #17152D
/// - Secondary Text: #77758A
/// - Border: #EAE7F1
/// - Success: #16A36A
/// - Warning: #F59E0B
/// - Error: #EF4444
/// - Cloud Accent: #3488F6
class AppColors {
  // Core Brand Colors (Light Theme Recommended Specification)
  static const Color primary = Color(0xFF7138EA); // Vibrant Primary Purple (#7138EA)
  static const Color deepPurple = Color(0xFF4920B9); // Deep Purple Accent / Dark Navy Tone
  static const Color accentViolet = Color(0xFF8954F5); // Electric Accent Violet (#8954F5)
  static const Color secondary = accentViolet; // Secondary Brand Purple
  static const Color lightPurple = Color(0xFFF1EAFF); // Soft Pastel Purple
  static const Color primarySoft = lightPurple; // Alias for pastel purple accent container
  static const Color background = Color(0xFFF8F7FC); // Clean Canvas Background (#F8F7FC)
  static const Color surface = Color(0xFFFFFFFF); // Pure White Surface (#FFFFFF)
  static const Color text = Color(0xFF19152D); // Primary Main Text (#19152D)
  static const Color textSecondary = Color(0xFF777487); // Secondary Text (#777487)
  static const Color border = Color(0xFFE4E0EB); // Border Grey-Violet (#E4E0EB)
  static const Color borderStrong = Color(0xFFCEC7DC); // High-contrast border
  static const Color disabledBackground = Color(0xFFEDE9F5); // Accessible disabled button background
  static const Color disabledForeground = Color(0xFF777487); // Accessible disabled button text (WCAG AA)
  static const Color success = Color(0xFF16A36A); // Vibrant Emerald Success
  static const Color warning = Color(0xFFF59E0B); // Amber Warning
  static const Color error = Color(0xFFEF4444); // Crimson Error
  static const Color cloudAccent = Color(0xFF3488F6); // Cloud Blue Accent

  // Legacy & Dark Navy compatibility
  static const Color darkNavy = Color(0xFF19152D); // Primary Dark Text/Navy
  static const Color navyPrimary = primary;
  static const Color navyDark = deepPurple;
  static const Color royalBlue = accentViolet;
  static const Color royalBlueLight = Color(0xFF9E7CFF);
  static const Color royalBlueSoft = lightPurple;
  static const Color lightBlue = Color(0xFFEEF2FF);

  // Backgrounds & Surfaces (Light)
  static const Color surfaceWhite = surface;
  static const Color surfaceCard = surface;
  static const Color surfaceMuted = Color(0xFFF3F2F8);
  static const Color surfaceHighlight = Color(0xFFFAF9FF);

  // Dark Theme Palette (Recommended Specification)
  static const Color darkPrimary = Color(0xFF8954F5); // Dark Theme Primary (#8954F5)
  static const Color darkBackground = Color(0xFF151329); // Dark Canvas Background (#151329)
  static const Color darkSurface = Color(0xFF211D3A); // Dark Surface (#211D3A)
  static const Color darkSurfaceCard = Color(0xFF282346); // Dark Card Container
  static const Color darkSurfaceMuted = Color(0xFF312B54); // Dark Muted Surface
  static const Color darkBorder = Color(0xFF39334F); // Dark Border (#39334F)
  static const Color darkBorderStrong = Color(0xFF4E466B); // Dark Strong Border
  static const Color darkTextPrimary = Color(0xFFFFFFFF); // Dark Primary Main Text (#FFFFFF)
  static const Color darkTextSecondary = Color(0xFFB9B3CB); // Dark Secondary Text (#B9B3CB)
  static const Color darkTextMuted = Color(0xFF8E87A5); // Dark Muted Text
  static const Color darkDisabledBackground = Color(0xFF2D274A); // Accessible dark disabled background
  static const Color darkDisabledForeground = Color(0xFF7E7796); // Accessible dark disabled text

  // Theme-Aware Helpers
  static Color surfaceColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkSurface : surface;

  static Color surfaceCardColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkSurfaceCard : surfaceCard;

  static Color backgroundColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkBackground : background;

  static Color textColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkTextPrimary : text;

  static Color textSecondaryColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkTextSecondary : textSecondary;

  static Color borderColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkBorder : border;

  static Color primaryColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkPrimary : primary;

  // Borders & Dividers
  static const Color borderSubtle = Color(0xFFF2F0F7);
  static const Color borderFocus = primary;

  // Typography
  static const Color textPrimary = text;
  static const Color textMuted = Color(0xFF9E9CAF);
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
  static const Color imagePurple = Color(0xFF8B5CF6);
  static const Color imagePurpleLight = Color(0xFFF3E8FF);

  // Status & Badges
  static const Color goldAccent = Color(0xFFF59E0B);
  static const Color goldLight = Color(0xFFFEF3C7);
  static const Color successSoft = Color(0xFFE8F7F0);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color errorSoft = Color(0xFFFEECEC);

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, accentViolet],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient deepPurpleGradient = LinearGradient(
    colors: [deepPurple, primary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient heroGradient = LinearGradient(
    colors: [deepPurple, primary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient purpleBlueGradient = LinearGradient(
    colors: [primary, cloudAccent],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient cardAccentGradient = LinearGradient(
    colors: [primary, accentViolet, cloudAccent],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient darkCardGradient = LinearGradient(
    colors: [Color(0xFF1E1B38), Color(0xFF17152D)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient softCardGradient = LinearGradient(
    colors: [Color(0xFFFFFFFF), Color(0xFFFAF9FF)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  // Shadows
  static const List<BoxShadow> subtleShadow = [
    BoxShadow(
      color: Color(0x0A17152D),
      blurRadius: 16,
      offset: Offset(0, 4),
    ),
  ];

  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x0D17152D),
      blurRadius: 20,
      offset: Offset(0, 6),
    ),
  ];

  static const List<BoxShadow> primaryGlow = [
    BoxShadow(
      color: Color(0x337138F0),
      blurRadius: 16,
      offset: Offset(0, 6),
    ),
  ];

  // Editor A4 Page Canvas
  static const Color a4PageBackground = Color(0xFFFFFFFF);
  static const Color a4PageShadow = Color(0x14000000);
}
