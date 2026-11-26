// lib/theme/device_details_styles.dart
// Scoped typography tokens for Device Details, Diagnostics, Notifications, and Node Actions.
// UI-only: Does NOT affect global ThemeData, AppTheme.theme, or any other shared pages.

import 'package:flutter/material.dart';
import 'app_theme.dart';

class DeviceDetailsTypography {
  DeviceDetailsTypography._();

  /// Segoe UI with fallback to Segoe UI Semilight, Selawik (metric-compatible), Roboto, and generic sans-serif.
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = ['Segoe UI Semilight', 'Selawik', 'Roboto', 'sans-serif'];

  /// Default weight: w400
  static const FontWeight defaultWeight = FontWeight.w400;

  /// Primary text color: #434242
  static const Color textColor = Color(0xFF434242);

  /// Secondary text color: opaque blend of #434242 at ~70% against pure white (#7B7B7B)
  static const Color secondaryColor = Color(0xFF7B7B7B);

  /// Page titles such as "Device Details", "Diagnostics", "Input node diagnostics" (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 22,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Bottom bar ON/OFF button labels (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle bottomOnOffStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 24,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Section headings such as "Inputs", "Composition", dialog titles, bottom sheet headers (18, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Three-dot overflow menu items on Device Details page (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle menuStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Tile titles, switch names, fan names, card headers, text input fields (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Button labels ("Save", "Cancel", "Reset Node", "Delete Node", "Retry", menu items) (15, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Secondary details, toast notifications, descriptions, dialog body text, list subtitles (14, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Helper metadata, diagnostics row labels, size/room info, health banners, speed captions (12, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Monospace code / hex dump values in diagnostics (12, w400, #434242, monospace, height ~1.3)
  static const TextStyle codeStyle = TextStyle(
    fontFamily: 'monospace',
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Maximum text scale factor allowed to prevent layout clipping while maintaining readability.
  static const double maxTextScaleFactor = 1.2;

  /// Creates a local ThemeData scoped only to Device Details, Diagnostics, and related sheets/modals.
  static ThemeData createScopedTheme(BuildContext context) {
    final baseTheme = Theme.of(context);
    final textTheme = baseTheme.textTheme.copyWith(
      headlineLarge: titleStyle,
      headlineMedium: titleStyle,
      headlineSmall: subtitleStyle,
      titleLarge: titleStyle,
      titleMedium: subtitleStyle,
      titleSmall: bodyStyle,
      bodyLarge: bodyStyle,
      bodyMedium: secondaryStyle,
      bodySmall: captionStyle,
      labelLarge: labelStyle,
      labelMedium: secondaryStyle,
      labelSmall: captionStyle,
    );
    return baseTheme.copyWith(
      textTheme: textTheme,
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
