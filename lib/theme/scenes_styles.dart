// scenes_styles.dart - Centralized design system and tokens for the Scenes section (Touchmatik app).
// Scenes widgets read typography, dimensions, colors and responsive scaling from here.

import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Centralized scoped typography for the Scenes section and its sub-screens/dialogs.
abstract class ScenesTypography {
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = ['Selawik', 'Roboto', 'sans-serif'];
  static const FontWeight defaultWeight = FontWeight.w400;

  static const Color textColor = Color(0xFF434242);

  /// ~70% opaque blend of textColor (0xFF434242) with white background:
  /// round(67 * 0.7 + 255 * 0.3) = 123 (0x7B) -> Color(0xFF7B7B7B). Completely opaque tone.
  static const Color secondaryColor = Color(0xFF7B7B7B);

  /// Page headings such as "Scenes", "Edit Scene", "Create Scene", "New mesh scene" (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 26,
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
  /// Section headings, modal and dialog titles (18, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 21,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Scene names, board display names, row titles, text field input (16, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 22,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Action buttons ("Activate", "Recall", "Save Scene"), menu items (15, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Device labels, scene descriptions, dialog messages, empty states (14, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Subtitles, metadata, node/lamp counts, hints, helper/error text (12, w400, #434242, height ~1.3, letterSpacing 0)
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

  /// Creates a local ThemeData scoped only to Scenes pages and their dialogs/sheets/modals.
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
