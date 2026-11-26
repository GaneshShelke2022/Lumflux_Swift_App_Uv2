// lib/theme/ble_scanning_styles.dart
// Scoped typography tokens for the BLE Scanning page (BleScanProvisionScreen,
// ScanStatusPanel, and associated dialogs/modals).
// UI-only: Does NOT affect global ThemeData, AppTheme.theme, or any other pages.
// Keetronics 1.7.0+9 copy: title 26, label 20, secondary 18, caption 18 (their bigger sizes).
// 1.10.0 (30-Oct-2026): the doc comments name those values (they still said 20 / 15 / 14 / 12).

import 'package:flutter/material.dart';
import 'app_theme.dart';

class BleScanningTypography {
  BleScanningTypography._();

  /// Segoe UI with fallback to Selawik (metric-compatible), Roboto, and generic sans-serif.
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = ['Selawik', 'Roboto', 'sans-serif'];

  /// Default weight: w400
  static const FontWeight defaultWeight = FontWeight.w400;

  /// Primary text color: #434242
  static const Color textColor = Color(0xFF434242);

  /// Secondary text color: opaque blend of #434242 at ~70% against pure white (#7B7B7B)
  static const Color secondaryColor = Color(0xFF7B7B7B);

  /// Page titles such as "Searching for new boards...", "Device Provisioned!" (26, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 26,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Dialog, modal, and provisioning pop-up headings such as "Pairing Instructions", "Device Provisioned", "Provisioning Failed" (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Primary scanned device name in scanned lists and cards (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle deviceNameStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Card headers such as "Provisioning your device...", message card titles, instruction headings (16, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Action buttons ("Done", "Got it", "Retry", "Try Again", "Scan again", "Cancel") (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Instructions, dialog bodies, secondary details, checklist explanations (18, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Subtitles, radar board names, device labels, status countdown, banner hints, helper metadata (18, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Maximum text scale factor allowed to prevent layout clipping while maintaining readability.
  static const double maxTextScaleFactor = 1.2;

  /// Creates a local ThemeData scoped only to BLE scanning pages and their dialogs/sheets/modals.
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
}
