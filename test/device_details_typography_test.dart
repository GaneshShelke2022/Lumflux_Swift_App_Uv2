// test/device_details_typography_test.dart
// Tests for Device Details, Diagnostics, Notifications, and Node Actions Typography.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ble_mesh_app/controllers/lamp_tiles.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/device_details_styles.dart';
import 'package:ble_mesh_app/views/components/fan_card_widget.dart';
import 'package:ble_mesh_app/views/components/module_tiles.dart';
import 'package:ble_mesh_app/views/components/node_health_banner.dart';
import 'package:ble_mesh_app/widgets/app_toast.dart';
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);

  group('STEP 1 & STEP 2: DeviceDetailsTypography tokens and named styles', () {
    test('fontFamily and fallback stack', () {
      expect(DeviceDetailsTypography.fontFamily, 'Segoe UI');
      expect(DeviceDetailsTypography.fontFamilyFallback, ['Segoe UI Semilight', 'Selawik', 'Roboto', 'sans-serif']);
      expect(DeviceDetailsTypography.defaultWeight, FontWeight.w400);
      expect(DeviceDetailsTypography.maxTextScaleFactor, 1.2);
    });

    test('colors and opaque secondary blend (~70%)', () {
      expect(DeviceDetailsTypography.textColor, const Color(0xFF434242));
      expect(DeviceDetailsTypography.secondaryColor, const Color(0xFF7B7B7B));
      expect(DeviceDetailsTypography.secondaryColor.a, 1.0); // Opaque tone, no Opacity widget
    });

    test('all 6 named styles specifications + codeStyle', () {
      final styles = <String, TextStyle>{
        'titleStyle': DeviceDetailsTypography.titleStyle,
        'subtitleStyle': DeviceDetailsTypography.subtitleStyle,
        'bodyStyle': DeviceDetailsTypography.bodyStyle,
        'labelStyle': DeviceDetailsTypography.labelStyle,
        'secondaryStyle': DeviceDetailsTypography.secondaryStyle,
        'captionStyle': DeviceDetailsTypography.captionStyle,
      };

      for (final entry in styles.entries) {
        expect(entry.value.fontFamily, 'Segoe UI', reason: '${entry.key} fontFamily');
        expect(entry.value.fontFamilyFallback, DeviceDetailsTypography.fontFamilyFallback, reason: '${entry.key} fallback');
        expect(entry.value.fontWeight, FontWeight.w400, reason: '${entry.key} fontWeight');
        expect(entry.value.color, const Color(0xFF434242), reason: '${entry.key} color');
        expect(entry.value.height, 1.3, reason: '${entry.key} height');
        expect(entry.value.letterSpacing, 0, reason: '${entry.key} letterSpacing');
      }

      expect(DeviceDetailsTypography.titleStyle.fontSize, 22);
      expect(DeviceDetailsTypography.subtitleStyle.fontSize, 18);
      expect(DeviceDetailsTypography.bodyStyle.fontSize, 20);
      expect(DeviceDetailsTypography.labelStyle.fontSize, 18);
      expect(DeviceDetailsTypography.secondaryStyle.fontSize, 20);
      expect(DeviceDetailsTypography.captionStyle.fontSize, 18);

      // codeStyle for diagnostics
      expect(DeviceDetailsTypography.codeStyle.fontFamily, 'monospace');
      expect(DeviceDetailsTypography.codeStyle.fontSize, 16);
      expect(DeviceDetailsTypography.codeStyle.color, const Color(0xFF434242));
    });

    testWidgets('createScopedTheme produces local theme with Segoe UI textTheme', (tester) async {
      late BuildContext capturedContext;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: Builder(builder: (context) {
          capturedContext = context;
          return const SizedBox();
        }),
      ));

      final scopedTheme = DeviceDetailsTypography.createScopedTheme(capturedContext);
      expect(scopedTheme.textTheme.bodyLarge?.fontFamily, 'Segoe UI');
      // 1.7.0: each text theme slot is the named style it maps (the sizes are pinned in the token test above)
      expect(scopedTheme.textTheme.bodyLarge?.fontSize, DeviceDetailsTypography.bodyStyle.fontSize);
      expect(scopedTheme.textTheme.bodyMedium?.fontFamily, 'Segoe UI');
      expect(scopedTheme.textTheme.bodyMedium?.fontSize, DeviceDetailsTypography.secondaryStyle.fontSize);
      expect(scopedTheme.textTheme.titleLarge?.fontSize, DeviceDetailsTypography.titleStyle.fontSize);
      expect(scopedTheme.textTheme.titleMedium?.fontSize, DeviceDetailsTypography.subtitleStyle.fontSize);
      expect(scopedTheme.textTheme.bodySmall?.fontSize, DeviceDetailsTypography.captionStyle.fontSize);
      expect(scopedTheme.textTheme.labelLarge?.fontSize, DeviceDetailsTypography.labelStyle.fontSize);
    });

    testWidgets('wrapWithClampedMediaQuery clamps textScaler to 1.2', (tester) async {
      late BuildContext capturedContext;
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: Builder(builder: (context) {
            return DeviceDetailsTypography.wrapWithClampedMediaQuery(
              context,
              Builder(builder: (innerContext) {
                capturedContext = innerContext;
                return const SizedBox();
              }),
            );
          }),
        ),
      ));

      final effectiveMq = MediaQuery.of(capturedContext);
      expect(effectiveMq.textScaler.scale(10), 12.0); // 10 * 1.2 = 12.0
    });
  });

  group('STEP 5: Protection of other pages and shared widgets', () {
    test('Global AppTheme is untouched and retains Roboto', () {
      final globalTheme = AppTheme.theme;
      expect(globalTheme.textTheme.bodyLarge?.fontFamily, 'Roboto');
      expect(globalTheme.textTheme.bodyMedium?.fontFamily, 'Roboto');
      expect(globalTheme.textTheme.titleLarge?.fontFamily, 'Roboto');
    });

    testWidgets('NodeHealthBanner maintains backward compatibility when style parameters are omitted', (tester) async {
      const banner = NodeBanner(
        'Chain cable warning',
        NodeBannerAction.none,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeHealthBanner(
              banner: banner,
              busy: false,
              onAction: () {},
            ),
          ),
        ),
      );

      final text = tester.widget<Text>(find.text('Chain cable warning'));
      expect(text.style?.color, AppColors.deepCharcoal);
      expect(text.style?.fontSize, 12.5);
      expect(text.style?.fontFamily, isNull);
    });

    testWidgets('NodeHealthBanner applies custom styles when provided', (tester) async {
      const banner = NodeBanner(
        'Device Details Banner',
        NodeBannerAction.reAdd,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeHealthBanner(
              banner: banner,
              busy: false,
              onAction: () {},
              textStyle: DeviceDetailsTypography.captionStyle.copyWith(color: AppColors.pureWhite),
              actionStyle: DeviceDetailsTypography.captionStyle.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.pureWhite,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
      );

      final msgWidget = tester.widget<Text>(find.text('Device Details Banner'));
      expect(msgWidget.style?.fontFamily, 'Segoe UI');
      expect(msgWidget.style?.fontSize, DeviceDetailsTypography.captionStyle.fontSize);
      expect(msgWidget.style?.color, AppColors.pureWhite);

      final actionWidget = tester.widget<Text>(find.text('Re-add'));
      expect(actionWidget.style?.fontFamily, 'Segoe UI');
      expect(actionWidget.style?.fontWeight, FontWeight.bold);
      expect(actionWidget.style?.decoration, TextDecoration.underline);
    });

    testWidgets('ModuleTileGroups maintains backward compatibility for RoomDetailScreen', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ModuleTileGroups(
              nodeUuid: 'test-node',
              tiles: [],
              enabled: true,
            ),
          ),
        ),
      );

      expect(find.byType(ModuleTileGroups), findsOneWidget);
    });

    testWidgets('ModuleTileGroups accepts headerStyle for DeviceDetailScreen', (tester) async {
      final groups = ModuleTileGroups(
        nodeUuid: 'test-node',
        tiles: const [],
        enabled: true,
        headerStyle: DeviceDetailsTypography.captionStyle.copyWith(fontWeight: FontWeight.bold),
      );
      expect(groups.headerStyle?.fontFamily, 'Segoe UI');
      expect(groups.headerStyle?.fontSize, DeviceDetailsTypography.captionStyle.fontSize);
      expect(groups.headerStyle?.fontWeight, FontWeight.bold);
    });
  });

  group('FanCardWidget typography & display size exception', () {
    testWidgets('FanCardWidget uses bodyStyle for label, titleStyle exception for speed, and captionStyle for status', (tester) async {
      final lamp = LampElement(
        nodeUuid: 'test-node',
        nodeUnicastAddress: 1,
        elementIndex: 0,
        elementAddress: 0x0001,
        deviceNumber: 1,
        deviceType: kDevFan,
        label: 'Living Room Fan',
        hasLevel: true,
        level: 3,
        levelMax: 5,
      );
      lamp.onOff = true;
      lamp.pendingValue = 3;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FanCardWidget(
              lamp: lamp,
              enabled: true,
              isDark: false,
              onToggle: () {},
              onSpeedChange: (_) {},
              onRename: () {},
            ),
          ),
        ),
      );

      // 1. Fan Name
      final nameWidget = tester.widget<Text>(find.text('Living Room Fan'));
      expect(nameWidget.style?.fontFamily, 'Segoe UI');
      // 1.7.0: the approved card - name w400, speed 38 pt w400, status in the caption style w400
      // 1.10.0: Keetronics' value (their fan name is 23)
      expect(nameWidget.style?.fontSize, 23.0);
      expect(nameWidget.style?.fontWeight, FontWeight.w400);
      expect(nameWidget.style?.color, DeviceDetailsTypography.textColor);

      // 2. Speed Number (Documented Display Size Exception: 38.0 pt at standard width)
      final speedWidget = tester.widget<Text>(find.text('3'));
      expect(speedWidget.style?.fontFamily, 'Segoe UI');
      expect(speedWidget.style?.fontSize, 38.0);
      expect(speedWidget.style?.fontWeight, FontWeight.w400);

      // 3. Status Caption ("ON")
      final statusWidget = tester.widget<Text>(find.text('ON'));
      expect(statusWidget.style?.fontFamily, 'Segoe UI');
      expect(statusWidget.style?.fontSize, DeviceDetailsTypography.captionStyle.fontSize);
      expect(statusWidget.style?.fontWeight, FontWeight.w400);
      expect(statusWidget.style?.color, AppColors.actionOrange);
    });

    testWidgets('FanCardWidget compact viewport scales speed display size to 32.0 pt', (tester) async {
      final lamp = LampElement(
        nodeUuid: 'test-node',
        nodeUnicastAddress: 1,
        elementIndex: 0,
        elementAddress: 0x0001,
        deviceNumber: 1,
        deviceType: kDevFan,
        label: 'Fan 1',
        hasLevel: true,
        level: 0,
        levelMax: 5,
      );
      lamp.onOff = false;

      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FanCardWidget(
              lamp: lamp,
              enabled: true,
              isDark: false,
              onToggle: () {},
              onSpeedChange: (_) {},
              onRename: () {},
            ),
          ),
        ),
      );

      // Speed display in compact screen
      final speedWidget = tester.widget<Text>(find.text('0'));
      expect(speedWidget.style?.fontFamily, 'Segoe UI');
      expect(speedWidget.style?.fontSize, 32.0);

      // Status Caption ("OFF")
      final statusWidget = tester.widget<Text>(find.text('OFF'));
      expect(statusWidget.style?.fontFamily, 'Segoe UI');
      expect(statusWidget.style?.fontSize, DeviceDetailsTypography.captionStyle.fontSize);
      expect(statusWidget.style?.color, DeviceDetailsTypography.secondaryColor);
    });
  });

  group('Notifications / AppToast typography', () {
    testWidgets('AppToast displays toast with Segoe UI and clamped text scale factor', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    AppToast.show(
                      context,
                      title: 'Device Update',
                      message: 'Switch 1 turned ON successfully',
                      variant: AppToastVariant.success,
                    );
                  },
                  child: const Text('Show Toast'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show Toast'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final titleWidget = tester.widget<Text>(find.text('Device Update'));
      expect(titleWidget.style?.fontFamily, 'Segoe UI');
      expect(titleWidget.style?.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(titleWidget.style?.fontSize, 13.0);
      expect(titleWidget.style?.fontWeight, FontWeight.bold);

      final msgWidget = tester.widget<Text>(find.text('Switch 1 turned ON successfully'));
      expect(msgWidget.style?.fontFamily, 'Segoe UI');
      expect(msgWidget.style?.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(msgWidget.style?.fontSize, 13.0);

      // Advance clock so toast auto-dismiss timer completes cleanly
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group('Responsive viewports and text scaling (320, 390, 600, 800)', () {
    for (final size in [
      const Size(320, 600),
      const Size(390, 844),
      const Size(600, 960),
      const Size(800, 450),
    ]) {
      testWidgets('renders cleanly on viewport ${size.width}x${size.height} with textScale 1.2', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final lamp = LampElement(
          nodeUuid: 'test-node',
          nodeUnicastAddress: 1,
          elementIndex: 1,
          elementAddress: 0x0002,
          deviceNumber: 2,
          deviceType: kDevFan,
          label: 'Bedroom Ceiling Fan',
          hasLevel: true,
          level: 4,
          levelMax: 5,
        );
        lamp.onOff = true;
        lamp.pendingValue = 4;

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.2)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      NodeHealthBanner(
                        banner: const NodeBanner(
                          'Test banner alert',
                          NodeBannerAction.none,
                        ),
                        busy: false,
                        onAction: () {},
                        textStyle: DeviceDetailsTypography.captionStyle.copyWith(color: AppColors.pureWhite),
                      ),
                      FanCardWidget(
                        lamp: lamp,
                        enabled: true,
                        isDark: false,
                        onToggle: () {},
                        onSpeedChange: (_) {},
                        onRename: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Bedroom Ceiling Fan'), findsOneWidget);
        expect(find.text('4'), findsOneWidget);
        expect(find.text('ON'), findsOneWidget);
      });
    }
  });
}
