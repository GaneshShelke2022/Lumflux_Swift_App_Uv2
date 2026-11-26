// navigation_styles.dart - Centralized design system and tokens for the Bottom Navigation Menu (Touchmatik app).
// Navigation widgets read typography, dimensions, colors and responsive scaling from here.

import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Centralized scoped typography for the Bottom Navigation Bar only.
abstract class NavigationTypography {
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = ['Selawik', 'Roboto', 'sans-serif'];
  static const FontWeight defaultWeight = FontWeight.w400;

  static const Color textColor = Color(0xFF434242);

  /// ~70% opaque blend of textColor (0xFF434242) with white background:
  /// round(67 * 0.7 + 255 * 0.3) = 123 (0x7B) -> Color(0xFF7B7B7B). Completely opaque tone.
  static const Color secondaryColor = Color(0xFF7B7B7B);

  /// Active state accent color
  static const Color activeColor = AppColors.actionOrange;

  /// Inactive state color
  static const Color inactiveColor = AppColors.mediumGray;

  /// Title font size: 20 (Segoe UI, Semilight / w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Subtitle font size: 18 (Segoe UI, Semilight / w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Default navigation item label (12px, Segoe UI, w400, #434242)
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.2,
    letterSpacing: 0.1,
  );

  /// Active navigation item label (12px, Segoe UI, w600, actionOrange)
  static const TextStyle activeLabelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    color: activeColor,
    height: 1.2,
    letterSpacing: 0.1,
  );

  /// Inactive navigation item label (12px, Segoe UI, w400, mediumGray)
  static const TextStyle inactiveLabelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: inactiveColor,
    height: 1.2,
    letterSpacing: 0.1,
  );
}

/// Navigation dimensions, paddings and animation tokens
abstract class NavigationTokens {
  static const double barHeight = 62.0;
  static const double iconSize = 25.0;
  static const double activeScale = 1.08;
  static const double minTouchTarget = 48.0;
  static const double maxContentWidth = 600.0;
  static const Duration transitionDuration = Duration(milliseconds: 220);
  static const Curve transitionCurve = Curves.easeInOutCubic;
  static const Color backgroundColor = AppColors.pureWhite;
  static const Color borderColor = Color(0xFFEFE8DE);
}
