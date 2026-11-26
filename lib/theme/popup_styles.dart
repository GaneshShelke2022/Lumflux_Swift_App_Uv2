// lib/theme/popup_styles.dart
// Standardized typography and layout specifications for popups (dialogs) only.
// UI-ONLY: Does NOT alter non-popup pages, global ThemeData, or business logic.
// Keetronics 1.7.0+9 copy (their popup standard), kept as they made it.
// 1.10.0 (30-Oct-2026): buttonsFitOnOneLine disposes its two TextPainters (GP-9 / K-m13).

import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Centralized popup styling tokens and typography standards.
class PopupStyles {
  PopupStyles._();

  /// Segoe UI font family with fallback to metric-compatible Selawik and Roboto.
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = ['Selawik', 'Roboto'];

  /// Strict FontWeight.w400 across all popup text elements.
  static const FontWeight defaultWeight = FontWeight.w400;

  // Text Colors
  static const Color textColor = AppColors.deepCharcoal;
  static const Color secondaryColor = AppColors.mediumGray;
  static const Color dangerColor = AppColors.dangerRed;
  static const Color actionColor = AppColors.actionOrange;
  static const Color surfaceColor = AppColors.pureWhite;

  /// popupTitleStyle: size 20, w400 ("Great!", "Reset Node", "Rename Board / Node")
  static const TextStyle popupTitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// popupLabelStyle: size 21, w400 ("Display name" input label)
  static const TextStyle popupLabelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 21,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// popupSubtitleStyle: size 18, w400 (messages, text field input, floating label)
  static const TextStyle popupSubtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.4,
    letterSpacing: 0,
  );

  /// popupButtonStyle: size 20, w400 ("Ok", "Cancel", "Reset Node", "Save")
  static const TextStyle popupButtonStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  // Layout Dimensions
  static const double maxDialogWidth = 420.0;
  static const double cornerRadius = 24.0;
  static const double horizontalInsetPadding = 24.0;
  static const double verticalInsetPadding = 24.0;

  static const EdgeInsets insetPadding = EdgeInsets.symmetric(
    horizontal: horizontalInsetPadding,
    vertical: verticalInsetPadding,
  );

  static const EdgeInsets innerPadding = EdgeInsets.fromLTRB(24, 24, 24, 20);

  static const double titleToContentGap = 16.0;
  static const double contentToButtonsGap = 24.0;

  // Button Dimensions
  static const double buttonMinHeight = 48.0;
  static const double buttonMinWidth = 96.0;
  static const double buttonHorizontalPadding = 20.0;
  static const double buttonVerticalPadding = 12.0;
  static const double buttonRadius = 12.0;
  static const double feedbackButtonRadius = 14.0;
  static const double buttonSpacing = 12.0;

  // Responsiveness Constraints
  static const double maxTextScale = 1.2;
  static const double maxHeightFactor = 0.85;

  /// Calculates whether two buttons with given text and padding can fit side-by-side on one row.
  static bool buttonsFitOnOneLine({
    required BuildContext context,
    required String label1,
    required String label2,
    required TextStyle style,
    required double availableWidth,
    double minButtonWidth = buttonMinWidth,
    double buttonHorizontalPadding = buttonHorizontalPadding,
    double spacing = buttonSpacing,
  }) {
    final textScaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxTextScale);
    final textPainter1 = TextPainter(
      text: TextSpan(text: label1, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final textPainter2 = TextPainter(
      text: TextSpan(text: label2, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();

    final width1 = (textPainter1.width + buttonHorizontalPadding * 2).clamp(minButtonWidth, double.infinity);
    final width2 = (textPainter2.width + buttonHorizontalPadding * 2).clamp(minButtonWidth, double.infinity);
    // 1.10.0 (GP-9 / K-m13): the painters hold native text layouts - freed here (this runs on every build of
    // every two-button popup)
    textPainter1.dispose();
    textPainter2.dispose();

    return (width1 + spacing + width2) <= availableWidth;
  }
}
