import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/schedules_styles.dart';
import 'package:ble_mesh_app/views/schedules/schedules_screen.dart';
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);

  group('STEP 1 & STEP 2: SchedulesTypography tokens and named styles', () {
    test('fontFamily and fallback', () {
      expect(SchedulesTypography.fontFamily, 'Segoe UI');
      expect(SchedulesTypography.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(SchedulesTypography.defaultWeight, FontWeight.w400);
    });

    test('colors and opaque blend', () {
      expect(SchedulesTypography.textColor, const Color(0xFF434242));
      expect(SchedulesTypography.secondaryColor, const Color(0xFF7B7B7B));
      expect(SchedulesTypography.secondaryColor.a, 1.0); // Completely opaque
    });

    test('named styles specifications', () {
      final styles = <String, TextStyle>{
        'titleStyle': SchedulesTypography.titleStyle,
        'subtitleStyle': SchedulesTypography.subtitleStyle,
        'bodyStyle': SchedulesTypography.bodyStyle,
        'labelStyle': SchedulesTypography.labelStyle,
        'secondaryStyle': SchedulesTypography.secondaryStyle,
        'captionStyle': SchedulesTypography.captionStyle,
      };

      for (final entry in styles.entries) {
        expect(entry.value.fontFamily, 'Segoe UI', reason: '${entry.key} fontFamily');
        expect(entry.value.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif'], reason: '${entry.key} fallback');
        expect(entry.value.fontWeight, FontWeight.w400, reason: '${entry.key} fontWeight');
        expect(entry.value.color, const Color(0xFF434242), reason: '${entry.key} color');
        expect(entry.value.height, 1.3, reason: '${entry.key} height');
        expect(entry.value.letterSpacing, 0, reason: '${entry.key} letterSpacing');
      }

      expect(SchedulesTypography.titleStyle.fontSize, 26);
      expect(SchedulesTypography.subtitleStyle.fontSize, 20);
      expect(SchedulesTypography.bodyStyle.fontSize, 20);
      expect(SchedulesTypography.labelStyle.fontSize, 20);
      expect(SchedulesTypography.secondaryStyle.fontSize, 18);
      expect(SchedulesTypography.captionStyle.fontSize, 23);
    });
  });

  group('STEP 5: Protection of other pages', () {
    test('Global AppTheme is untouched and retains Roboto', () {
      final theme = AppTheme.theme;
      expect(theme.textTheme.bodyLarge?.fontFamily, 'Roboto');
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Roboto');
    });
  });

  group('SchedulesScreen typography and responsive layouts', () {
    Widget buildSchedulesTestApp({double width = 390, double height = 844, double textScale = 1.0}) {
      return MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, height),
            textScaler: TextScaler.linear(textScale),
          ),
          child: const SchedulesScreen(),
        ),
      );
    }

    testWidgets('SchedulesScreen renders with SchedulesTypography without overflow at multiple screen sizes', (tester) async {
      // 1. Narrow 320 width
      tester.view.physicalSize = const Size(320 * 2, 600 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildSchedulesTestApp(width: 320, height: 600, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify Page Title & Subtitle
      final titleText = tester.widget<Text>(find.text('Schedules'));
      expect(titleText.style?.fontSize, 26);
      expect(titleText.style?.fontFamily, 'Segoe UI');
      expect(titleText.style?.fontWeight, FontWeight.w400);
      expect(titleText.style?.color, const Color(0xFF434242));

      final subtitleText = tester.widget<Text>(find.text('Automated timers & schedules'));
      expect(subtitleText.style?.fontSize, 22);
      expect(subtitleText.style?.fontFamily, 'Segoe UI');
      expect(subtitleText.style?.fontWeight, FontWeight.w400);
      expect(subtitleText.style?.color, const Color(0xFF7B7B7B));

      // Verify Empty State Title & Description
      final emptyTitle = tester.widget<Text>(find.text('No schedules configured'));
      expect(emptyTitle.style?.fontSize, 20);
      expect(emptyTitle.style?.fontFamily, 'Segoe UI');
      expect(emptyTitle.style?.fontWeight, FontWeight.w400);
      expect(emptyTitle.style?.color, const Color(0xFF434242));

      final emptyDesc = tester.widget<Text>(find.text('Automated schedules will appear here.'));
      expect(emptyDesc.style?.fontSize, 18);
      expect(emptyDesc.style?.fontFamily, 'Segoe UI');
      expect(emptyDesc.style?.fontWeight, FontWeight.w400);
      expect(emptyDesc.style?.color, const Color(0xFF7B7B7B));

      // 2. Normal 390 width
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      await tester.pumpWidget(buildSchedulesTestApp(width: 390, height: 844, textScale: 1.0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. Tablet 600 width
      tester.view.physicalSize = const Size(600 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildSchedulesTestApp(width: 600, height: 900, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 4. Landscape 800 width
      tester.view.physicalSize = const Size(800 * 2, 400 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildSchedulesTestApp(width: 800, height: 400, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
