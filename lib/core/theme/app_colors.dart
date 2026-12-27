import 'package:flutter/material.dart';

/// Design tokens for BizManager: warm cream background, white surfaces,
/// soft orange primary accent, and high-contrast readable typography.
class AppColors {
  AppColors._();

  // Brand Accent (Soft Orange)
  static const Color primary = Color(0xFFE07A38);
  static const Color primaryDark = Color(0xFFC46224);
  static const Color primaryLight = Color(0xFFF6D8C2);
  static const Color primarySoft = Color(0xFFFDF0E6);

  // Light Theme Surfaces (Warm Cream)
  static const Color creamBackground = Color(0xFFFAF6F0);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceAlt = Color(0xFFF3EDE4);
  static const Color lightBorder = Color(0xFFE7DDD0);
  static const Color lightTextPrimary = Color(0xFF231F1B);
  static const Color lightTextSecondary = Color(0xFF6B6258);
  static const Color lightTextMuted = Color(0xFF9A9085);

  // Dark Theme Surfaces (Warm Charcoal)
  static const Color darkBackground = Color(0xFF171513);
  static const Color darkSurface = Color(0xFF211E1B);
  static const Color darkSurfaceAlt = Color(0xFF2B2723);
  static const Color darkBorder = Color(0xFF3A342E);
  static const Color darkTextPrimary = Color(0xFFF4EFE9);
  static const Color darkTextSecondary = Color(0xFFB8AEA2);
  static const Color darkTextMuted = Color(0xFF83796E);

  // Semantic Colors
  static const Color success = Color(0xFF2E8B57);
  static const Color successSoft = Color(0xFFE6F4EC);
  static const Color warning = Color(0xFFD98A1C);
  static const Color warningSoft = Color(0xFFFDF3E1);
  static const Color error = Color(0xFFC94A3F);
  static const Color errorSoft = Color(0xFFFCEAE8);
  static const Color info = Color(0xFF3B74A8);
  static const Color infoSoft = Color(0xFFE8F1F8);
}
