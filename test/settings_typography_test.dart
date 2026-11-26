import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/models/room_model.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/settings_styles.dart';
import 'package:ble_mesh_app/views/settings/app_log_screen.dart';
import 'package:ble_mesh_app/views/settings/network_status_screen.dart';
import 'package:ble_mesh_app/views/settings/settings_screen.dart';
import 'package:ble_mesh_app/widgets/feedback_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'review_lumflux_121_test.dart' show ControllerHarness, mockPluginChannels;
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => mockPluginChannels(messenger));

  group('STEP 1 & STEP 2: SettingsTypography tokens and named styles', () {
    test('fontFamily and fallback', () {
      expect(SettingsTypography.fontFamily, 'Segoe UI');
      expect(SettingsTypography.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(SettingsTypography.defaultWeight, FontWeight.w400);
    });

    test('colors and opaque blend', () {
      expect(SettingsTypography.textColor, const Color(0xFF434242));
      expect(SettingsTypography.secondaryColor, const Color(0xFF7B7B7B));
    });

    test('named styles specifications', () {
      final styles = [
        SettingsTypography.titleStyle,
        SettingsTypography.subtitleStyle,
        SettingsTypography.bodyStyle,
        SettingsTypography.labelStyle,
        SettingsTypography.secondaryStyle,
        SettingsTypography.captionStyle,
      ];

      for (final s in styles) {
        expect(s.fontFamily, 'Segoe UI');
        expect(s.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
        expect(s.fontWeight, FontWeight.w400);
        expect(s.color, const Color(0xFF434242));
        expect(s.height, 1.3);
        expect(s.letterSpacing, 0);
      }

      expect(SettingsTypography.titleStyle.fontSize, 27);
      expect(SettingsTypography.subtitleStyle.fontSize, 20);
      expect(SettingsTypography.bodyStyle.fontSize, 18);
      expect(SettingsTypography.labelStyle.fontSize, 20);
      expect(SettingsTypography.secondaryStyle.fontSize, 18);
      expect(SettingsTypography.captionStyle.fontSize, 18);
    });
  });

  group('STEP 4 & STEP 5: Protected other pages', () {
    test('Global AppTheme is untouched and retains Roboto', () {
      final theme = AppTheme.theme;
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Roboto');
      expect(AppTheme.primaryOrange, const Color(0xFFF28C33));
    });

    testWidgets('FeedbackModalCard preserves defaults when no custom styles are passed', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showFeedbackModal(
                  ctx,
                  variant: FeedbackVariant.success,
                  heading: 'Default Modal',
                  message: 'Default message body',
                  primaryButtonText: 'OK',
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final headingText = tester.widget<Text>(find.text('Default Modal'));
      expect(headingText.style?.fontSize, 20);
      expect(headingText.style?.fontWeight, FontWeight.w400);

      final msgText = tester.widget<Text>(find.text('Default message body'));
      expect(msgText.style?.fontSize, 18);
      expect(msgText.style?.fontWeight, FontWeight.w400);

      // Close modal
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });
  });

  group('SettingsScreen typography and responsive layouts', () {
    Widget buildSettingsTestApp(MeshController c, {double width = 390, double height = 844, double textScale = 1.0}) {
      return MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, height),
            textScaler: TextScaler.linear(textScale),
          ),
          child: ChangeNotifierProvider<MeshController>.value(
            value: c,
            child: const SettingsScreen(),
          ),
        ),
      );
    }

    testWidgets('SettingsScreen renders with SettingsTypography without overflow at multiple screen sizes', (tester) async {
      final h = ControllerHarness(now: () => DateTime(2026, 10, 18, 9));
      h.c.networkLoaded = true;
      h.c.rooms.add(RoomModel(id: 'room_living', name: 'Living Room', createdAt: DateTime(2026)));

      // 1. Narrow 320 width
      tester.view.physicalSize = const Size(320 * 2, 600 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildSettingsTestApp(h.c, width: 320, height: 600, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify Page Title & Subtitle
      final titleText = tester.widget<Text>(find.text('Settings'));
      expect(titleText.style?.fontSize, 27);
      expect(titleText.style?.fontFamily, 'Segoe UI');

      final subtitleText = tester.widget<Text>(find.text('Mesh Network & System'));
      expect(subtitleText.style?.fontSize, 22);
      expect(subtitleText.style?.fontFamily, 'Segoe UI');

      // Verify Section Heading
      final connText = tester.widget<Text>(find.text('Connectivity'));
      expect(connText.style?.fontSize, 20);
      expect(connText.style?.fontFamily, 'Segoe UI');

      // Verify Status badge
      final statusBadge = tester.widget<Text>(find.text('OFFLINE'));
      expect(statusBadge.style?.fontSize, 18);
      expect(statusBadge.style?.fontFamily, 'Segoe UI');

      // Verify Overview
      final overviewText = tester.widget<Text>(find.text('Overview'));
      expect(overviewText.style?.fontSize, 20);
      expect(overviewText.style?.fontFamily, 'Segoe UI');

      // Overview counter is increased to 30
      final roomCountText = tester.widget<Text>(find.text('1'));
      expect(roomCountText.style?.fontSize, 30);
      expect(roomCountText.style?.fontFamily, 'Segoe UI');

      // Overview label
      final roomsLabel = tester.widget<Text>(find.text('Rooms'));
      expect(roomsLabel.style?.fontSize, 18);
      expect(roomsLabel.style?.fontFamily, 'Segoe UI');

      // Verify Settings Rows
      final meshRow = tester.widget<Text>(find.text('Mesh Settings'));
      expect(meshRow.style?.fontSize, 18);
      expect(meshRow.style?.fontFamily, 'Segoe UI');

      // Verify Mesh Settings icons: bare 30px icon, no circular badge container
      final meshIcon = tester.widget<Icon>(find.byIcon(Icons.tune_rounded));
      expect(meshIcon.size, 30);
      expect(meshIcon.color, AppColors.actionOrange);

      await tester.scrollUntilVisible(find.text('Device Logs'), 100);
      final logRow = tester.widget<Text>(find.text('Device Logs'));
      expect(logRow.style?.fontSize, 18);
      expect(logRow.style?.fontFamily, 'Segoe UI');

      final logIcon = tester.widget<Icon>(find.byIcon(Icons.article_outlined));
      expect(logIcon.size, 30);
      expect(logIcon.color, AppColors.actionOrange);

      await tester.scrollUntilVisible(find.text('About'), 100);
      final aboutTitle = tester.widget<Text>(find.text('About'));
      expect(aboutTitle.style?.fontSize, 20);
      expect(aboutTitle.style?.fontFamily, 'Segoe UI');

      // 2. Normal 390 width
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      await tester.pumpWidget(buildSettingsTestApp(h.c, width: 390, height: 844, textScale: 1.0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. Tablet 600 width
      tester.view.physicalSize = const Size(600 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildSettingsTestApp(h.c, width: 600, height: 900, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 4. Landscape 800 width
      tester.view.physicalSize = const Size(800 * 2, 400 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpWidget(buildSettingsTestApp(h.c, width: 800, height: 400, textScale: 1.2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      h.c.dispose();
    });
  });

  group('NetworkStatusScreen and AppLogScreen typography', () {
    testWidgets('NetworkStatusScreen renders typography correctly', (tester) async {
      final h = ControllerHarness(now: () => DateTime(2026, 10, 18, 9));
      h.c.networkLoaded = true;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 600),
              textScaler: TextScaler.linear(1.2),
            ),
            child: ChangeNotifierProvider<MeshController>.value(
              value: h.c,
              child: const NetworkStatusScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // AppBar Title
      final title = tester.widget<Text>(find.text('Mesh Network Status'));
      expect(title.style?.fontSize, 27);
      expect(title.style?.fontFamily, 'Segoe UI');

      // Proxy link header
      final proxyLink = tester.widget<Text>(find.text('Proxy link'));
      expect(proxyLink.style?.fontSize, 20);
      expect(proxyLink.style?.fontFamily, 'Segoe UI');

      // Connect button
      final connectBtn = tester.widget<Text>(find.text('Connect'));
      expect(connectBtn.style?.fontSize, 20);
      expect(connectBtn.style?.fontFamily, 'Segoe UI');
      expect(connectBtn.style?.color, const Color(0xFFFFFFFF));

      // Disconnect button
      final disconnectBtn = tester.widget<Text>(find.text('Disconnect'));
      expect(disconnectBtn.style?.fontSize, 20);
      expect(disconnectBtn.style?.fontFamily, 'Segoe UI');

      // Boards section
      final boardsHeader = tester.widget<Text>(find.text('Boards'));
      expect(boardsHeader.style?.fontSize, 20);
      expect(boardsHeader.style?.fontFamily, 'Segoe UI');

      h.c.dispose();
    });

    testWidgets('AppLogScreen renders typography correctly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(320, 600),
              textScaler: TextScaler.linear(1.2),
            ),
            child: AppLogScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // AppBar Title
      final title = tester.widget<Text>(find.text('Device Logs'));
      expect(title.style?.fontSize, 27);
      expect(title.style?.fontFamily, 'Segoe UI');

      // Empty log state or log lines
      if (find.text('The log is empty.').evaluate().isNotEmpty) {
        final emptyText = tester.widget<Text>(find.text('The log is empty.'));
        expect(emptyText.style?.fontSize, 18);
        expect(emptyText.style?.fontFamily, 'Segoe UI');
      }
    });
  });
}
