import 'package:flutter/material.dart';

/// Official Touchmatik Brand Color Palette
class AppColors {
  static const Color actionOrange = Color(0xFFF28C33); // Primary buttons, active state, FAB
  static const Color deepCharcoal = Color(0xFF434242); // Primary text, headings, app bar titles
  static const Color comfortCream = Color(0xFFFAF5EE); // App background, base surface
  static const Color softShield  = Color(0xFFFAD1AF); // Secondary accents, icon background
  static const Color mediumGray  = Color(0xFF8E8E8E); // Sub-copy, disabled, inactive
  static const Color pureWhite   = Color(0xFFFFFFFF); // Card background, popup surface

  static const Color dangerRed = Color(0xFFE74C3C);
  static const Color statusConnectedBg = Color(0xFFE8F8F5);
  static const Color successGreen = Color(0xFF2ECC71);
  static const Color statusSuccessBg = Color(0xFFE8F8F5);
  static const Color statusDisconnectedBg = Color(0xFFFDE8E5);
  static const Color warningOrange = Color(0xFFE67E22);
  static const Color statusWarningBg = Color(0xFFFFF3E0);
  static const Color infoBlue = Color(0xFF2980B9);
  static const Color statusInfoBg = Color(0xFFEBF5FB);
  static const Color statusLoadingBg = Color(0xFFFFF8F0);
}

class AppTheme {
  // Legacy aliases mapped to central AppColors
  static const Color backgroundColor = AppColors.comfortCream;
  static const Color cardColor = AppColors.pureWhite;
  static const Color primaryOrange = AppColors.actionOrange;
  static const Color primaryOrangeHover = Color(0xFFE07A27);
  static const Color softCreamContainer = AppColors.softShield;
  static const Color textDark = AppColors.deepCharcoal;
  static const Color textMuted = AppColors.mediumGray;
  static const Color iconColor = AppColors.deepCharcoal;
  static const Color dangerRed = AppColors.dangerRed;
  static const Color statusDisconnectedBg = AppColors.statusDisconnectedBg;
  static const Color statusConnectedBg = AppColors.statusConnectedBg;

  // Spacing Tokens (Feature 4 - Deliberate rhythm scale)
  static const double spaceXS = 4.0;
  static const double spaceSM = 8.0;
  static const double spaceMD = 12.0;
  static const double spaceLG = 16.0;
  static const double spaceXL = 20.0;
  static const double spaceXXL = 24.0;

  // Radius Tokens
  static const double radiusSM = 8.0;
  static const double radiusMD = 12.0;
  static const double radiusLG = 16.0;
  static const double radiusXL = 18.0;
  static const double radiusXXL = 24.0;

  // Border & Divider Tokens
  static const Color borderColor = Color(0xFFEFE8DE);
  static const double borderWidth = 1.0;

  // Animation Tokens
  static const Duration pressDownDuration = Duration(milliseconds: 90);
  static const Duration pressUpDuration = Duration(milliseconds: 180);
  static const Duration toggleDuration = Duration(milliseconds: 250);
  static const Duration radarSweepDuration = Duration(milliseconds: 3500);
  static const Curve pressDownCurve = Curves.easeOut;
  static const Curve pressUpCurve = Curves.easeOutBack;

  static ThemeData get theme {
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: AppColors.comfortCream,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.actionOrange,
        primary: AppColors.actionOrange,
        surface: AppColors.pureWhite,
        onSurface: AppColors.deepCharcoal,
        error: AppColors.dangerRed,
      ),
      fontFamily: 'Roboto',
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.comfortCream,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: AppColors.deepCharcoal),
        titleTextStyle: TextStyle(
          color: AppColors.deepCharcoal,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.pureWhite,
        elevation: 1,
        shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFEFE8DE), width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.actionOrange,
          foregroundColor: AppColors.pureWhite,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.actionOrange,
          side: const BorderSide(color: AppColors.actionOrange, width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: AppColors.pureWhite,
        selectedItemColor: AppColors.actionOrange,
        unselectedItemColor: AppColors.mediumGray,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
        selectedLabelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
      ),
    );
  }
}
