// lib/theme/input_device_styles.dart
// Scoped typography tokens for Input Device detail pages, their three-dot overflow menus,
// and the related Event Log page.
// Strictly scoped: does NOT affect Lamp, Fan, Curtain, KTH, Corridor, Home, Scenes, or any other page.

import 'package:flutter/material.dart';
import 'app_theme.dart';

class InputDeviceTypography {
  InputDeviceTypography._();

  /// Segoe UI with standard fallbacks
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = [
    'Segoe UI Semilight',
    'Selawik',
    'Roboto',
    'sans-serif',
  ];

  /// Standard font weight: strictly w400 everywhere on input device pages and event log
  static const FontWeight defaultWeight = FontWeight.w400;

  /// Primary text color: #434242
  static const Color textColor = Color(0xFF434242);

  /// Secondary text color: #7B7B7B
  static const Color secondaryColor = Color(0xFF7B7B7B);

  /// Title style: fontSize 20, w400, Segoe UI, textColor
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Subtitle style: fontSize 18, w400, Segoe UI, textColor
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Three-dot overflow menu item style: fontSize 20, w400, Segoe UI, textColor
  static const TextStyle menuItemStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Body style: fontSize 15, w400, Segoe UI, textColor
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Label / button style: fontSize 16, w400, Segoe UI, textColor
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Secondary detail style: fontSize 13, w400, Segoe UI, secondaryColor
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Caption / metadata style: fontSize 12, w400, Segoe UI, secondaryColor
  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Menu item compact padding (reduces excessive right-side spacing)
  static const EdgeInsets menuItemPadding = EdgeInsets.only(left: 16, right: 8);

  /// Menu constraints (compact and balanced)
  static const BoxConstraints menuConstraints = BoxConstraints(
    minWidth: 160,
    maxWidth: 320,
  );

  /// Maximum text scale factor allowed to prevent layout clipping while maintaining readability.
  static const double maxTextScaleFactor = 1.2;

  /// Creates a local ThemeData scoped strictly to Input Device pages and Event Log.
  static ThemeData createScopedTheme(BuildContext context) {
    final baseTheme = Theme.of(context);
    final textTheme = baseTheme.textTheme.copyWith(
      headlineLarge: titleStyle,
      headlineMedium: titleStyle,
      headlineSmall: subtitleStyle,
      titleLarge: titleStyle,
      titleMedium: subtitleStyle,
      titleSmall: subtitleStyle,
      bodyLarge: bodyStyle,
      bodyMedium: secondaryStyle,
      bodySmall: captionStyle,
      labelLarge: labelStyle,
      labelMedium: secondaryStyle,
      labelSmall: captionStyle,
    );
    return baseTheme.copyWith(
      textTheme: textTheme,
      appBarTheme: baseTheme.appBarTheme.copyWith(
        titleTextStyle: titleStyle,
        elevation: 0,
      ),
      popupMenuTheme: baseTheme.popupMenuTheme.copyWith(
        textStyle: menuItemStyle,
        color: AppColors.pureWhite,
      ),
      dialogTheme: baseTheme.dialogTheme.copyWith(
        titleTextStyle: subtitleStyle,
        contentTextStyle: secondaryStyle,
      ),
      bottomSheetTheme: baseTheme.bottomSheetTheme.copyWith(
        backgroundColor: AppColors.pureWhite,
      ),
      snackBarTheme: baseTheme.snackBarTheme.copyWith(
        contentTextStyle: captionStyle.copyWith(color: AppColors.pureWhite),
      ),
    );
  }

  /// Wraps [child] in a [MediaQuery] with textScaler clamped to [maxTextScaleFactor].
  static Widget wrapWithClampedMediaQuery(BuildContext context, Widget child) {
    final mediaQuery = MediaQuery.of(context);
    return MediaQuery(
      data: mediaQuery.copyWith(
        textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: maxTextScaleFactor),
      ),
      child: child,
    );
  }
}
