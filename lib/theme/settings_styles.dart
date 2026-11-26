// settings_styles.dart - Centralized design system and tokens for the Settings page (Touchmatik app).
// Settings widgets read typography, dimensions, colors and responsive scaling from here.

import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Centralized scoped typography for the Settings page and its sub-screens/dialogs.
abstract class SettingsTypography {
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = ['Selawik', 'Roboto', 'sans-serif'];
  static const FontWeight defaultWeight = FontWeight.w400;

  static const Color textColor = Color(0xFF434242);

  /// ~70% opaque blend of textColor (0xFF434242) with white background:
  /// round(67 * 0.7 + 255 * 0.3) = 123 (0x7B) -> Color(0xFF7B7B7B). Completely opaque tone.
  static const Color secondaryColor = Color(0xFF7B7B7B);

  /// Page headings such as "Settings", "Mesh Network Status", "Device Logs" (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 27,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Section headings such as "Connectivity", "Overview", "Boards", "Proxy link", dialog and modal titles (18, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );
 static const TextStyle subtitleStyles = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 22,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );
  /// List tile titles, setting row titles, proxy display name, board names (16, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Buttons such as Connect/Disconnect, popup menu items, modal action buttons (15, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Supporting text such as state, proxy address, status descriptions, modal messages (14, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Hints, helper/error text, version info, command stats, board subtitles, stat labels (12, w400, #434242, height ~1.3, letterSpacing 0)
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

  /// Creates a local ThemeData scoped only to Settings pages and their dialogs/sheets/modals.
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
      popupMenuTheme: baseTheme.popupMenuTheme.copyWith(
        textStyle: labelStyle,
        color: AppColors.pureWhite,
      ),
    );
  }
}
