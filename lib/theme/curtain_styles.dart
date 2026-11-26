// curtain_styles.dart
// Scoped typography tokens, colors, and layout dimensions for Curtain device/node detail views ONLY.
// UI-ONLY: Does NOT alter global ThemeData, AppTheme, or other device pages.

import 'package:flutter/material.dart';

class CurtainStyles {
  CurtainStyles._();

  // ---------------------------------------------------------------------------
  // Typography
  // ---------------------------------------------------------------------------

  /// Primary font family: Segoe UI. Note: Segoe UI is a licensed Microsoft font
  /// that must be bundled in assets/fonts to render on Android/iOS.
  static const String fontFamily = 'Segoe UI';

  /// Fallback font stack
  static const List<String> fontFamilyFallback = ['Selawik', 'Roboto', 'sans-serif'];

  /// Default font weight across titles, body, subtitles and captions
  static const FontWeight defaultWeight = FontWeight.w400;

  /// Emphasis font weight
  static const FontWeight emphasisWeight = FontWeight.w600;

  // ---------------------------------------------------------------------------
  // Colors (page-local, opaque blends)
  // ---------------------------------------------------------------------------

  /// Default text color: #434242
  static const Color textColor = Color(0xFF434242);

  /// Secondary text color: opaque blend of #434242 against white (~70%)
  static const Color secondaryColor = Color(0xFF7B7B7B);

  /// Primary action orange (matches Lumflux accent)
  static const Color primaryOrange = Color(0xFFF56A00);

  /// Primary orange tint (~15% opaque tone on white)
  static const Color primaryOrangeTint = Color(0xFFFEEFE6);

  /// Page background: comfortable warm cream (#FBF8F2)
  static const Color pageBackground = Color(0xFFFBF8F2);

  /// Card surface color
  static const Color cardBackground = Color(0xFFFFFFFF);

  /// Card divider / button border color
  static const Color dividerColor = Color(0xFFEFE8DE);

  /// Subtle border grey
  static const Color borderGrey = Color(0xFFE2DDD5);

  /// Active status green (e.g. online, running)
  static const Color statusActiveGreen = Color(0xFF2E7D32);

  /// Active status green tint
  static const Color statusActiveGreenTint = Color(0xFFE8F5E9);

  /// Stopped / idle status neutral grey
  static const Color statusNeutralGrey = Color(0xFF757575);

  /// Stopped / idle status tint
  static const Color statusNeutralGreyTint = Color(0xFFF0EFEB);

  // ---------------------------------------------------------------------------
  // Shadows
  // ---------------------------------------------------------------------------

  /// Soft card drop shadow
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x0C000000),
      blurRadius: 18,
      offset: Offset(0, 4),
    ),
  ];

  /// Hero curtain scene drop shadow
  static const List<BoxShadow> sceneShadow = [
    BoxShadow(
      color: Color(0x14000000),
      blurRadius: 22,
      offset: Offset(0, 8),
    ),
    BoxShadow(
      color: Color(0x06000000),
      blurRadius: 6,
      offset: Offset(0, 2),
    ),
  ];

  // ---------------------------------------------------------------------------
  // Layout Dimensions
  // ---------------------------------------------------------------------------

  /// Maximum content width for tablet / desktop layouts
  static const double contentMaxWidth = 600.0;

  /// Card corner radius
  static const double cardRadius = 20.0;

  /// Curtain scene hero card corner radius
  static const double sceneRadius = 24.0;

  /// Button corner radius
  static const double buttonRadius = 16.0;

  /// Standard horizontal side margins
  static const double sideMargin = 14.0;

  /// Gap between vertical content blocks
  static const double blockGap = 16.0;

  /// Minimum accessible touch target size (48x48)
  static const double minHitTarget = 48.0;

  // ---------------------------------------------------------------------------
  // Named Text Styles
  // ---------------------------------------------------------------------------

  /// Title style: 20pt, w400, #434242 (app bar node name)
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 20,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
    letterSpacing: -0.2,
  );

  /// Subtitle style: 18pt, w400, #434242 (header card title)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
  );

  /// Subtitle bold style: 18pt, w600
  static const TextStyle subtitleBoldStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: emphasisWeight,
    color: textColor,
    height: 1.3,
  );

  /// Body style: 16pt, w400, #434242
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.35,
  );

  /// Secondary style: 14pt, w400, #7B7B7B
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 14,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.35,
  );

  /// Caption style: 12pt, w400, #7B7B7B
  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 12,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.3,
  );

  /// Section label style: 12pt, w400, uppercase, letterSpacing 0.8
  static const TextStyle sectionLabelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 12,
    fontWeight: defaultWeight,
    color: secondaryColor,
    letterSpacing: 0.8,
    height: 1.3,
  );

  /// Button label style: 16pt, single line
  static const TextStyle buttonLabelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.2,
  );

  // ---------------------------------------------------------------------------
  // Accessibility & Scaling Helpers
  // ---------------------------------------------------------------------------

  /// Clamps textScaler to [maxScale] (default 1.2) so huge system font scalings
  /// do not clip controls or overflow headers.
  static Widget wrapWithClampedMediaQuery(
    BuildContext context,
    Widget child, {
    double maxScale = 1.2,
  }) {
    final mq = MediaQuery.of(context);
    final clampedScale = mq.textScaler.clamp(minScaleFactor: 0.85, maxScaleFactor: maxScale);
    return MediaQuery(
      data: mq.copyWith(textScaler: clampedScale),
      child: child,
    );
  }
}
