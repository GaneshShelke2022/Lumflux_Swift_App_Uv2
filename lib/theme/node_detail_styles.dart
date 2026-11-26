// node_detail_styles.dart
// Scoped typography tokens, colors, and layout dimensions for KTH and Corridor node detail views ONLY.
// UI-ONLY: Does NOT alter global ThemeData, AppTheme, or any other shared pages.

import 'package:flutter/material.dart';

class NodeDetailStyles {
  NodeDetailStyles._();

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

  /// Semilight font weight (bundled as assets/fonts/segoeuisl.ttf)
  static const FontWeight semilightWeight = FontWeight.w300;

  /// Named constant for emphasis look (e.g. status values, row names), switchable in one place.
  /// Set to w600 as bundled in assets/fonts/seguisb.ttf.
  static const FontWeight emphasisWeight = FontWeight.w600;

  // ---------------------------------------------------------------------------
  // Colors (page-local, opaque blends)
  // ---------------------------------------------------------------------------

  /// Default text color: #434242
  static const Color textColor = Color(0xFF434242);

  /// Secondary text color: opaque ~70% blend of #434242 against pure white
  static const Color secondaryColor = Color(0xFF7B7B7B);

  /// Primary action orange (matches Lumflux accent)
  static const Color primaryOrange = Color(0xFFF56A00);

  /// Primary orange tint (~14% opaque tone on white)
  static const Color primaryOrangeTint = Color(0xFFFEEFE6);

  /// Success green for active states and online pills
  static const Color successGreen = Color(0xFF2E7D32);

  /// Soft green tint background for active status tiles and online pills
  static const Color successGreenTint = Color(0xFFE8F5E9);

  /// Warning amber for firmware or degraded state notices
  static const Color warningAmber = Color(0xFFE65100);

  /// Warning amber tint background
  static const Color warningAmberTint = Color(0xFFFFF3E0);

  /// Inactive / neutral grey for offline / unlinked / idle state
  static const Color inactiveGrey = Color(0xFF757575);

  /// Neutral off background for row icon tiles
  static const Color neutralOffBackground = Color(0xFFF4F1EA);

  /// Page background: comfortable warm cream (#FBF8F2)
  static const Color pageBackground = Color(0xFFFBF8F2);

  /// Card surface color
  static const Color cardBackground = Color(0xFFFFFFFF);

  /// Card divider color
  static const Color dividerColor = Color(0xFFEFE8DE);

  /// Switch inactive track color
  static const Color switchInactiveTrack = Color(0xFFE2DDD5);

  /// Switch inactive thumb color
  static const Color switchInactiveThumb = Color(0xFFA8A39D);

  /// Soft card drop shadow
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x0C000000),
      blurRadius: 18,
      offset: Offset(0, 4),
    ),
  ];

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

  /// Subtitle style: 18pt, w400, #434242 (header card title, status tile values)
  static const TextStyle subtitleStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 18,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
  );

  /// Body style: 16pt, w400, #434242 (row names, tile labels)
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 16,
    fontWeight: defaultWeight,
    color: textColor,
    height: 1.3,
  );

  /// Secondary style: 14pt, w400, secondaryColor (address line, captions under values, state text)
  static const TextStyle secondaryStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 14,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.3,
  );

  /// Caption style: 12pt, w400, secondaryColor (section labels, notes, small status)
  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 12,
    fontWeight: defaultWeight,
    color: secondaryColor,
    height: 1.3,
  );

  /// Note style: 12pt, w300 (Semilight), secondaryColor for notes and descriptions
  static const TextStyle noteStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 12,
    fontWeight: semilightWeight,
    color: secondaryColor,
    height: 1.4,
  );

  /// Section label style: 12pt, uppercase, letterSpacing 0.8
  static const TextStyle sectionLabelStyle = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontSize: 12,
    fontWeight: defaultWeight,
    color: secondaryColor,
    letterSpacing: 0.8,
    height: 1.3,
  );

  // ---------------------------------------------------------------------------
  // Dimension and Layout Constants
  // ---------------------------------------------------------------------------

  static const double kContentMaxWidth = 600.0;
  static const double kSideMargin = 14.0;
  static const double kBlockGap = 12.0;
  static const double kSectionLabelGap = 8.0;
  static const double kCardRadius = 20.0;
  static const double kHeaderIconTileSize = 52.0;
  static const double kRowIconTileSize = 44.0;
  static const double kStatusTilePadding = 14.0;
  static const double kMinTapTarget = 48.0;
  static const double kStatusTileStackBreakpoint = 340.0;
  static const double kTwoColumnBreakpoint = 700.0;

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// Clamps textScaler to max 1.2 and applies typography scoped to this page
  static Widget wrapWithClampedMediaQuery(BuildContext context, Widget child) {
    final media = MediaQuery.of(context);
    final clampedScaler = media.textScaler.clamp(maxScaleFactor: 1.2);
    return MediaQuery(
      data: media.copyWith(textScaler: clampedScaler),
      child: child,
    );
  }
}
