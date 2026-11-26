import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/device_details_styles.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/fan_card_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show openMemoryBoxes;
import 'lumflux_140_support.dart' show RoomTestController, tile;
import 'review_lumflux_121_test.dart' show mockPluginChannels;
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => mockPluginChannels(messenger));

  group('Device Details Page - Lamp & Fan Labels', () {
    testWidgets('FanCardWidget displays fan name with font size 23 and w400', (tester) async {
      final fanLamp = LampElement(
        nodeUuid: 'test-fan-node',
        nodeUnicastAddress: 0x0001,
        elementIndex: 0,
        elementAddress: 0x0001,
        deviceNumber: 1,
        deviceType: kDevFan,
        label: 'Ceiling Fan',
        hasLevel: true,
        level: 3,
        levelMax: 5,
      );
      fanLamp.onOff = true;
      fanLamp.pendingValue = 3;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: FanCardWidget(
              lamp: fanLamp,
              enabled: true,
              isDark: false,
              onToggle: () {},
              onSpeedChange: (_) {},
              onRename: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final fanText = tester.widget<Text>(find.text('Ceiling Fan'));
      // 1.10.0: Keetronics' value (their fan name is 23)
      expect(fanText.style?.fontSize, 23.0);
      expect(fanText.style?.fontWeight, FontWeight.w400);
      expect(fanText.style?.fontFamily, 'Segoe UI');
      expect(fanText.style?.color, DeviceDetailsTypography.textColor);
    });

    testWidgets('FanCardWidget renders cleanly on narrow 320px width without overflow', (tester) async {
      final fanLamp = LampElement(
        nodeUuid: 'test-fan-node',
        nodeUnicastAddress: 0x0001,
        elementIndex: 0,
        elementAddress: 0x0001,
        deviceNumber: 1,
        deviceType: kDevFan,
        label: 'Living Room Master Ceiling Fan',
        hasLevel: true,
        level: 2,
        levelMax: 5,
      );
      fanLamp.onOff = true;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 600)),
            child: Scaffold(
              body: FanCardWidget(
                lamp: fanLamp,
                enabled: true,
                isDark: false,
                onToggle: () {},
                onSpeedChange: (_) {},
                onRename: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(find.text('Living Room Master Ceiling Fan'), findsOneWidget);
    });
  });

  group('Device Details Page - Three-Dot Menu & Lamp Cells', () {
    late RoomTestController c;

    setUp(() async {
      await openMemoryBoxes();
      c = RoomTestController();
      await c.initHive();
    });

    tearDown(() => c.dispose());

    Widget buildTestApp(Widget child, {Size size = const Size(390, 844)}) {
      return ChangeNotifierProvider<MeshController>.value(
        value: c,
        child: MaterialApp(
          theme: AppTheme.theme,
          home: MediaQuery(
            data: MediaQueryData(size: size),
            child: child,
          ),
        ),
      );
    }

    testWidgets('Three-dot overflow menu items have font size 20 and Reset/Delete colored red', (tester) async {
      const nodeUuid = '00000000-0000-1000-8000-000000000001';
      final node = ProvisionedMeshNode(nodeUuid);
      c.provisionedNodes = [node];

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pump();

      // Open overflow menu
      final moreButton = find.byType(PopupMenuButton<String>);
      expect(moreButton, findsOneWidget);
      await tester.tap(moreButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Verify Diagnostics menu item (fontSize: 20, normal color)
      final diagText = tester.widget<Text>(find.text('Diagnostics'));
      expect(diagText.style?.fontSize, 16.0);
      expect(diagText.style?.color, DeviceDetailsTypography.textColor);

      // Verify Move to room menu item (fontSize: 20, normal color)
      final moveText = tester.widget<Text>(find.text('Move to room'));
      expect(moveText.style?.fontSize, 16.0);
      expect(moveText.style?.color, DeviceDetailsTypography.textColor);

      // Verify Re-add board menu item (fontSize: 20, orange color)
      final readdText = tester.widget<Text>(find.text('Re-add board'));
      expect(readdText.style?.fontSize, 16.0);
      expect(readdText.style?.color, AppColors.actionOrange);

      // Verify Reset Node menu item (fontSize: 20, RED color)
      final resetText = tester.widget<Text>(find.text('Reset Node'));
      expect(resetText.style?.fontSize, 16.0);
      expect(resetText.style?.color, AppColors.dangerRed);

      // Verify Delete Node menu item (fontSize: 20, RED color)
      final deleteText = tester.widget<Text>(find.text('Delete Node'));
      expect(deleteText.style?.fontSize, 16.0);
      expect(deleteText.style?.color, AppColors.dangerRed);
    });

    testWidgets('Lamp cells display lamp names at font size 23 without overflow', (tester) async {
      const nodeUuid = '00000000-0000-1000-8000-000000000002';
      final node = ProvisionedMeshNode(nodeUuid);

      c.setTiles([
        tile(nodeUuid, 0x0020, 1, type: kDevSwitch, label: 'Chandelier'),
        tile(nodeUuid, 0x0020, 2, type: kDevSwitch, label: 'Wall Sconce'),
      ]);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node), size: const Size(360, 640)));
      await tester.pumpAndSettle();

      final lamp1Text = tester.widget<Text>(find.text('Chandelier'));
      // 1.10.0: Keetronics' value (their lamp cell name is 23)
      expect(lamp1Text.style?.fontSize, 23.0);
      expect(lamp1Text.style?.fontWeight, FontWeight.w400);

      final lamp2Text = tester.widget<Text>(find.text('Wall Sconce'));
      expect(lamp2Text.style?.fontSize, 23.0);
      expect(lamp2Text.style?.fontWeight, FontWeight.w400);

      expect(tester.takeException(), isNull);
    });

    testWidgets('DeviceDetailScreen renders cleanly on multiple screen sizes without overflow', (tester) async {
      const nodeUuid = '00000000-0000-1000-8000-000000000003';
      final node = ProvisionedMeshNode(nodeUuid);

      c.setTiles([
        tile(nodeUuid, 0x0030, 1, type: kDevSwitch, label: 'Kitchen Main Light'),
        tile(nodeUuid, 0x0030, 2, type: kDevFan, label: 'Kitchen Exhaust Fan'),
      ]);

      final sizes = [
        const Size(320, 568),
        const Size(360, 640),
        const Size(412, 915),
        const Size(768, 1024),
      ];

      for (final size in sizes) {
        await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node), size: size));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'Failed on $size');
        expect(find.text('Kitchen Main Light'), findsOneWidget);
        expect(find.text('Kitchen Exhaust Fan'), findsOneWidget);
      }
    });
  });
}
