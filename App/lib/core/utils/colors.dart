import 'package:flutter/material.dart';

class AppColors {
  // Primary Colors
  static const Color primaryGreen = Color.fromARGB(
    255,
    36,
    99,
    50,
  ); // Dark forest green
  static const Color secondaryGreen = Color(0xFF1B8A3A); // Medium green
  static const Color tertiaryGreen = Color(
    0xFF77D889,
  ); // Light/background green

  static const Color primaryWhite = Colors.white;

  // Background Colors
  static const Color backgroundColor = Color(0xFF77D889);
  static const Color cardBackgroundGrey = Color(0xFFE0E0E0);

  /// Page background and hairline shared by every screen.
  static const Color canvas = Color(0xFFF3F5EF);
  static const Color outline = Color(0xFFDCE4D8);

  // Green variations for UI elements
  static const Color mediumGreenAccent = Color(0xFFA5D6A7);

  // Text Colors
  static const Color textPrimary = Colors.black87;
  static const Color textSecondary = Color(0xFF757575);
  static const Color textMuted = Color(0xFF465649);
  static const Color textWhite = Colors.white;

  // Shadow and Elevation
  static const Color shadowColor = Color(0x4D000000);

  // Status Colors
  static const Color successColor = Color(0xFF4CAF50);
  static const Color errorColor = Color(0xFFE53935);
  static const Color warningColor = Color(0xFFFF9800);
  static const Color infoColor = Color(0xFF2196F3);

  /// Amber and red dark enough for small text on (or under) white.
  static const Color warningText = Color(0xFF9A4B00);
  static const Color errorText = Color(0xFFC62828);

  // Theme-specific colors
  static const Color appBarBackground = primaryGreen;
}
