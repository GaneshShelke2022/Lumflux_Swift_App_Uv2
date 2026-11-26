// schedules_styles.dart - Centralized design system and tokens for the Schedules page (Touchmatik app).
// Schedules widgets read typography, dimensions, colors and responsive scaling from here.

import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Centralized scoped typography for the Schedules page and its sub-screens/dialogs.
abstract class SchedulesTypography {
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = ['Selawik', 'Roboto', 'sans-serif'];
  static const FontWeight defaultWeight = FontWeight.w400;

  static const Color textColor = Color(0xFF434242);

  /// ~70% opaque blend of textColor (0xFF434242) with white background:
  /// round(67 * 0.7 + 255 * 0.3) = 123 (0x7B) -> Color(0xFF7B7B7B). Completely opaque tone.
  static const Color secondaryColor = Color(0xFF7B7B7B);

  // Exact font sizes matching Scenes design reference:
  static const double fontSizeTitle = 26.0;
  static const double fontSizeSubtitle = 20.0;
  static const double fontSizeNumbers = 20.0;
  static const double fontSizeMenu = 18.0;
  static const double fontSizeDropdown = 20.0;
  static const double fontSizeCaption = 16.0;

  // Icon sizes:
  static const double iconSize = 26.0;
  static const double menuTriggerIconSize = 25.0;

  /// Page titles ("Schedules", "Edit Schedule", "Repeat", popup titles), schedule name on card, "Target Devices", board names (21, w400, #434242)
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeTitle,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// "Automated timers & schedules", section headings, field/row labels, card secondary lines, device names, repeat options (19, w400, #434242)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeSubtitle,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Subtitle variant matching subtitleStyle
  static const TextStyle subtitleStyles = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeSubtitle,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Row text, list items, text field input (19, w400, #434242)
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeSubtitle,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Numbers, times ("3:04 PM"), counts ("1 / 16", "4 / 8 actions", "4 Devices"), time-wheel numbers, grid numbers (20, w400, #434242)
  static const TextStyle numberStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeNumbers,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Three-dot popup items ("Edit", "Test Run Now", "Delete"), dialog action buttons (18, w400, #434242)
  static const TextStyle menuStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeMenu,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Action buttons, chip labels, button text (19, w400, #434242)
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeSubtitle,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Supporting secondary text (19, w400, #7B7B7B)
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeSubtitle,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Dropdown ON/OFF value style (21, w400)
  static const TextStyle dropdownStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeDropdown,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Captions, helper text, notes, hints (14, w400, #7B7B7B)
  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSizeCaption,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Maximum text scale factor allowed to prevent layout clipping while maintaining readability.
  static const double maxTextScaleFactor = 1.2;

  /// Creates a local ThemeData scoped only to Schedules pages and their dialogs/sheets/modals.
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
        textStyle: menuStyle,
        color: AppColors.pureWhite,
      ),
    );
  }
}
