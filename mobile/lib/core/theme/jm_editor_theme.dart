import 'package:flutter/material.dart';

/// JM Doxs PDF Editor Theme & Color Palette
///
/// Follows strict JM Doxs branding guidelines:
/// - Deep forest green: #003B20
/// - Black: #020B07
/// - Neon green: #39FF14
/// - Emerald: #00A844
/// - White: #FFFFFF
/// - Light background: #F7FAF8
class JmEditorTheme {
  // Brand Primary & Accents
  static const Color forestGreen = Color(0xFF003B20); // Deep forest green
  static const Color black = Color(0xFF020B07);       // Black / Dark text
  static const Color neonGreen = Color(0xFF39FF14);   // Neon green accent
  static const Color emerald = Color(0xFF00A844);     // Emerald green
  static const Color white = Color(0xFFFFFFFF);       // Pure White
  static const Color lightBg = Color(0xFFF7FAF8);     // Clean light background

  // Secondary & Functional Surfaces
  static const Color surfaceCard = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFEDF3EF);
  static const Color border = Color(0xFFD4E3DB);
  static const Color borderStrong = Color(0xFFB8CEBF);
  static const Color textMuted = Color(0xFF5A7264);

  // Editor Accent Palette for Color Pickers
  static const List<Color> editorPalette = [
    Color(0xFF020B07), // Black
    Color(0xFF003B20), // Forest Green
    Color(0xFF00A844), // Emerald
    Color(0xFF39FF14), // Neon Green
    Color(0xFF1E3A8A), // Deep Blue
    Color(0xFFEF4444), // Crimson
    Color(0xFFF59E0B), // Amber
    Color(0xFF8B5CF6), // Purple
    Color(0xFFFFFFFF), // White
  ];

  static const List<Color> highlightPalette = [
    Color(0xFFFFEB3B), // Classic Yellow
    Color(0xFF39FF14), // Neon Green
    Color(0xFF4ADE80), // Soft Green
    Color(0xFF67E8F9), // Cyan
    Color(0xFFF472B6), // Pink
    Color(0xFFFBBF24), // Orange
  ];
}
