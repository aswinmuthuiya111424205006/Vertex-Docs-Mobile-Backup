import 'package:flutter/material.dart';

/// Centralized Border Radius Tokens for Vertex Docs Mobile.
class AppRadius {
  static const double badge = 8.0;
  static const double chip = 12.0;
  static const double cardSmall = 14.0;
  static const double button = 16.0;
  static const double input = 16.0;
  static const double card = 20.0;
  static const double cardLarge = 24.0;
  static const double bottomSheet = 24.0;
  static const double pill = 999.0;

  // BorderRadius helpers
  static final BorderRadius roundedBadge = BorderRadius.circular(badge);
  static final BorderRadius roundedChip = BorderRadius.circular(chip);
  static final BorderRadius roundedCardSmall = BorderRadius.circular(cardSmall);
  static final BorderRadius roundedButton = BorderRadius.circular(button);
  static final BorderRadius roundedInput = BorderRadius.circular(input);
  static final BorderRadius roundedCard = BorderRadius.circular(card);
  static final BorderRadius roundedCardLarge = BorderRadius.circular(cardLarge);
  static const BorderRadius roundedSheet = BorderRadius.vertical(
    top: Radius.circular(bottomSheet),
  );
  static final BorderRadius roundedPill = BorderRadius.circular(pill);
}
