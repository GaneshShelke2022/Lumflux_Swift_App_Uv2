// home_styles.dart - Centralized design system and tokens for the Home page and Room Management page (Touchmatik app).
// Every Home and Room Management widget reads styles, dimensions, colors and responsive scaling from here.

import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Centralized scoped typography for the Home page and Room Management page.
abstract class HomeTypography {
  static const String fontFamily = 'Segoe UI';
  static const List<String> fontFamilyFallback = ['Selawik', 'Roboto', 'sans-serif'];
  static const FontWeight defaultWeight = FontWeight.w400;

  static const Color textColor = Color(0xFF434242);

  /// ~70% opaque blend of textColor (0xFF434242) with white background:
  /// round(67 * 0.7 + 255 * 0.3) = 123 (0x7B) -> Color(0xFF7B7B7B). Completely opaque tone.
  static const Color secondaryColor = Color(0xFF7B7B7B);

  ///Room Management Page headings such as the Room Management title (20, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 22,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Section headings such as "Quick Actions", dialog and sheet titles (18, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Room names, room tabs, device names, list rows, text field input (16, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Buttons such as Save/Cancel/Create, menu items (15, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Supporting text such as "Favorites | Online", weather details, Quick Action labels (14, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Hints, helper/error text, bottom-nav labels if they belong to Home scaffold, tiny metadata (12, w400, #434242, height ~1.3, letterSpacing 0)
  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 12,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  /// Creates a local ThemeData scoped only to Home and Room Management pages and their dialogs/sheets.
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
        backgroundColor: HomeColors.cardSurface,
      ),
      popupMenuTheme: baseTheme.popupMenuTheme.copyWith(
        textStyle: labelStyle,
        color: HomeColors.cardSurface,
      ),
    );
  }
}

/// Centralized color tokens for the Home page, mapped to the official AppTheme palette.
abstract class HomeColors {
  static const Color primary = AppColors.actionOrange;
  static const Color onSurface = HomeTypography.textColor;
  /// ~70% opaque blend of deepCharcoal on white/cream: opaque color with contrast ratio >= 4.5:1.
  static const Color secondaryText = HomeTypography.secondaryColor;
  static const Color cardSurface = AppColors.pureWhite;
  static const Color cardBorder = AppTheme.borderColor; // 0xFFEFE8DE
  static final Color shadow = AppColors.deepCharcoal.withValues(alpha: 0.06);
  static const Color background = AppColors.comfortCream;
  static const Color warning = AppColors.warningOrange;
  static const Color warningBg = AppColors.statusWarningBg;
  static const Color warningBorder = Color(0xFFFFB74D);
}

/// Centralized dimension tokens for the Home page.
abstract class HomeDimens {
  // Page & rhythm spacing
  static const double pagePadding = 14.0;
  static const double gapXs = 4.0;   // this gap for the add(+) button and the home
  static const double gapS = 8.0;  // this gap for the home title and the weather & city
  static const double gapM = 12.0;   // this gap for the weather & city and the quick actions
  static const double gapL = 16.0;   // this gap for the quick actions and the room tabs  
  static const double gapXl = 20.0;  // this gap for the room tabs and the board cards
  static const double gapSectionTop = 18.0; // Symmetrical vertical spacing above major sections
  static const double gapFavoritesTop = 18.0; // Vertical spacing above Favorites section

  // Shapes & borders
  static const double radiusCard = 16.0;  // this gap for the board cards corner radius
  static const double cardBorder = 0.5;   // this gap for the board cards border width

  // Icon sizes
  static const double iconPlus = 32.0;  // this gap for the add(+) button size
  static const double iconWeather = 32.0; // this gap for the weather icon size
  static const double iconStatus = 18.0;  // this gap for the status icon size
  static const double iconAction = 43.0; // Prominent, clearly visible icons 
  static const double iconArrow = 24.0; // Prominent, clearly visible icons

  // Cards layout
  static const double actionCardAspect = 0.98;  // Prominent, clearly visible icons 
  static const double actionIconLabelGap = 15.5; // this gap for the action icons and the labels
  static const double deviceCardIconFactor = 0.52;  // this gap for the device card icon factor and the device card icon min and max
  static const double deviceCardIconMin = 60.0;  // 
  static const double deviceCardIconMax = 100.0;   // this gap for the device card icon max
  static const double deviceCardPadding = 12.0;  // this gap for the device card padding
  static const double deviceIconNameGap = 25;  // this gap for the device card icon and the device card name
  static const double deviceCardAspect =  0.76;  // this gap for   the device card aspect
  static const double tabUnderline = 2.5;  // this gap for the tab underline

  // Responsive limits
  static const double maxContentWidth = 640.0;
  static const double maxTextScaleFactor = 1.2;
}

/// Responsive scaling helper: scales dimensions based on standard 390px phone width,
/// clamped between 0.9 and 1.15 and rounded to whole pixels.
double homeScale(double width, [double baseSize = 1.0]) {
  final factor = (width / 390.0).clamp(0.9, 1.15);
  return (baseSize * factor).roundToDouble();
}

/// Centralized typography aliases mapped to HomeTypography.
abstract class HomeTextStyles {
  static const String fontFamily = HomeTypography.fontFamily;

  // Section title ("Quick Actions") -> subtitleStyle: 18
  static const TextStyle sectionTitle = HomeTypography.subtitleStyle;

  // Room tabs (selected and unselected share the same bodyStyle: 16)
  static TextStyle roomTab({required bool selected}) => HomeTypography.bodyStyle;

  static const TextStyle roomTabSelected = HomeTypography.bodyStyle;
  static const TextStyle roomTabUnselected = HomeTypography.bodyStyle;

  // Quick Action labels -> secondaryStyle: 14
  static const TextStyle actionLabel = HomeTypography.secondaryStyle;

  // Device card name & caption
  static const TextStyle deviceName = HomeTypography.bodyStyle; // 16
  static TextStyle get deviceCaption => HomeTypography.secondaryStyle.copyWith(color: HomeTypography.secondaryColor); // 14

  // Weather card
  // Documented exception: temperature display size via titleStyle.copyWith(fontSize: 30)
  static TextStyle get tempValue => HomeTypography.titleStyle.copyWith(fontSize: 30);
  static TextStyle get statusLabel => HomeTypography.secondaryStyle.copyWith(color: HomeTypography.secondaryColor); // 14
  static TextStyle get statusValue => HomeTypography.secondaryStyle.copyWith(color: HomeTypography.secondaryColor); // 14
}

/// Centralized decorations for the Home page.
abstract class HomeDecorations {
  static BoxDecoration cardDecoration = BoxDecoration(
    color: HomeColors.cardSurface,
    borderRadius: BorderRadius.circular(HomeDimens.radiusCard),
    border: Border.all(color: HomeColors.cardBorder, width: HomeDimens.cardBorder),
    boxShadow: [
      BoxShadow(
        color: HomeColors.shadow,
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ],
  );
}
