import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/navigation_styles.dart';
import 'package:ble_mesh_app/views/root_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'segoe_font.dart';

void main() {
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);
  group('NavigationTypography & Tokens', () {
    test('verifies typography specification tokens', () {
      expect(NavigationTypography.fontFamily, 'Segoe UI');
      expect(NavigationTypography.fontFamilyFallback, contains('Selawik'));
      expect(NavigationTypography.fontFamilyFallback, contains('Roboto'));
      expect(NavigationTypography.defaultWeight, FontWeight.w400);
      expect(NavigationTypography.textColor, const Color(0xFF434242));
      expect(NavigationTypography.activeColor, AppColors.actionOrange);
      expect(NavigationTypography.inactiveColor, AppColors.mediumGray);

      // Title font size: 20
      expect(NavigationTypography.titleStyle.fontSize, 20);
      expect(NavigationTypography.titleStyle.fontWeight, FontWeight.w400);
      expect(NavigationTypography.titleStyle.color, const Color(0xFF434242));
      expect(NavigationTypography.titleStyle.fontFamily, 'Segoe UI');

      // Subtitle font size: 18
      expect(NavigationTypography.subtitleStyle.fontSize, 18);
      expect(NavigationTypography.subtitleStyle.fontWeight, FontWeight.w400);
      expect(NavigationTypography.subtitleStyle.color, const Color(0xFF434242));
      expect(NavigationTypography.subtitleStyle.fontFamily, 'Segoe UI');

      // Bottom navigation label style
      expect(NavigationTypography.labelStyle.fontSize, 16);
      expect(NavigationTypography.labelStyle.fontWeight, FontWeight.w400);
      expect(NavigationTypography.labelStyle.color, const Color(0xFF434242));
      expect(NavigationTypography.labelStyle.fontFamily, 'Segoe UI');

      // Active & inactive label styles
      expect(NavigationTypography.activeLabelStyle.fontSize, 18);
      expect(NavigationTypography.activeLabelStyle.fontWeight, FontWeight.w600);
      expect(NavigationTypography.activeLabelStyle.color, AppColors.actionOrange);

      expect(NavigationTypography.inactiveLabelStyle.fontSize, 18);
      expect(NavigationTypography.inactiveLabelStyle.fontWeight, FontWeight.w400);
      expect(NavigationTypography.inactiveLabelStyle.color, AppColors.mediumGray);
    });

    test('verifies navigation tokens and dimensions', () {
      expect(NavigationTokens.barHeight, greaterThanOrEqualTo(48.0));
      expect(NavigationTokens.minTouchTarget, greaterThanOrEqualTo(48.0));
      expect(NavigationTokens.iconSize, 25);
      expect(NavigationTokens.activeScale, greaterThan(1.0));
      expect(NavigationTokens.backgroundColor, AppColors.pureWhite);
      expect(NavigationTokens.borderColor, const Color(0xFFEFE8DE));
    });
  });

  group('AppBottomNavBar Widget Tests', () {
    Widget buildNavBar({
      int currentIndex = 0,
      ValueChanged<int>? onTap,
      Size size = const Size(360, 640),
      double textScaleFactor = 1.0,
    }) {
      return MaterialApp(
        theme: AppTheme.theme,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScaleFactor),
            padding: const EdgeInsets.only(bottom: 24),
          ),
          child: Scaffold(
            bottomNavigationBar: AppBottomNavBar(
              currentIndex: currentIndex,
              onTap: onTap ?? (_) {},
            ),
          ),
        ),
      );
    }

    testWidgets('renders all four navigation items: Home, Scenes, Schedules, Settings', (tester) async {
      await tester.pumpWidget(buildNavBar(currentIndex: 0));
      await tester.pumpAndSettle();

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Scenes'), findsOneWidget);
      expect(find.text('Schedules'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      expect(find.byKey(const Key('bottom_nav_home')), findsOneWidget);
      expect(find.byKey(const Key('bottom_nav_scenes')), findsOneWidget);
      expect(find.byKey(const Key('bottom_nav_schedules')), findsOneWidget);
      expect(find.byKey(const Key('bottom_nav_settings')), findsOneWidget);
    });

    testWidgets('displays active vs inactive icons and colors correctly for selected tab', (tester) async {
      await tester.pumpWidget(buildNavBar(currentIndex: 0));
      await tester.pumpAndSettle();

      // Home is selected (index 0)
      expect(find.byIcon(Icons.home), findsOneWidget);
      expect(find.byIcon(Icons.palette_outlined), findsOneWidget);
      expect(find.byIcon(Icons.schedule_outlined), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);

      final homeIcon = tester.widget<Icon>(find.byIcon(Icons.home));
      expect(homeIcon.color, AppColors.actionOrange);

      final scenesIcon = tester.widget<Icon>(find.byIcon(Icons.palette_outlined));
      expect(scenesIcon.color, AppColors.mediumGray);
    });

    testWidgets('switches selected tab correctly and updates icons and styling', (tester) async {
      int selectedTab = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              theme: AppTheme.theme,
              home: Scaffold(
                bottomNavigationBar: AppBottomNavBar(
                  currentIndex: selectedTab,
                  onTap: (i) => setState(() => selectedTab = i),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      // Initially Home (tab 0)
      expect(find.byIcon(Icons.home), findsOneWidget);
      expect(selectedTab, 0);

      // Tap Scenes (tab 1)
      await tester.tap(find.byKey(const Key('bottom_nav_scenes')));
      await tester.pumpAndSettle();
      expect(selectedTab, 1);
      expect(find.byIcon(Icons.palette), findsOneWidget);
      expect(find.byIcon(Icons.home_outlined), findsOneWidget);

      // Tap Schedules (tab 2)
      await tester.tap(find.byKey(const Key('bottom_nav_schedules')));
      await tester.pumpAndSettle();
      expect(selectedTab, 2);
      expect(find.byIcon(Icons.schedule), findsOneWidget);

      // Tap Settings (tab 3)
      await tester.tap(find.byKey(const Key('bottom_nav_settings')));
      await tester.pumpAndSettle();
      expect(selectedTab, 3);
      expect(find.byIcon(Icons.settings), findsOneWidget);
    });

    testWidgets('renders cleanly without overflow across different screen sizes', (tester) async {
      final testSizes = [
        const Size(320, 568), // Compact phone (iPhone SE 1st gen)
        const Size(360, 640), // Standard Android phone
        const Size(390, 844), // iPhone 12/13/14
        const Size(412, 915), // Pixel 7
        const Size(600, 900), // Small tablet
        const Size(768, 1024), // iPad portrait
        const Size(1024, 768), // iPad landscape
      ];

      for (final size in testSizes) {
        await tester.pumpWidget(buildNavBar(currentIndex: 2, size: size));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'Failed at size $size');
        expect(find.text('Home'), findsOneWidget);
        expect(find.text('Scenes'), findsOneWidget);
        expect(find.text('Schedules'), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
      }
    });

    testWidgets('handles accessibility textScaler gracefully without overflow', (tester) async {
      await tester.pumpWidget(
        buildNavBar(
          currentIndex: 1,
          size: const Size(320, 568),
          textScaleFactor: 2.0, // Extreme accessibility font scale
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Scenes'), findsOneWidget);
      expect(find.text('Schedules'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('provides correct semantics for accessibility', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildNavBar(currentIndex: 1));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.byKey(const Key('bottom_nav_home'))),
        isSemantics(isButton: true, isSelected: false, label: 'Home'),
      );

      expect(
        tester.getSemantics(find.byKey(const Key('bottom_nav_scenes'))),
        isSemantics(isButton: true, isSelected: true, label: 'Scenes'),
      );

      handle.dispose();
    });
  });
}
