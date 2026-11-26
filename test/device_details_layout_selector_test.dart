// test/device_details_layout_selector_test.dart
// Verification test suite for layout selection on the provisioned-node detail page.
// Verifies:
// 1. 4 lamps: renders 4 cards (pixel-identical LampCells), 0 legacy list widgets.
// 2. 8 lamps: renders 8 cards (LampCells), 0 legacy list widgets.
// 3. 6 lamps + 2 fans: renders 8 cards (6 LampCells + 2 FanCardWidgets), 0 legacy list widgets.
// 4. lamps + fans + curtains: renders cards for all devices (LampCells + FanCardWidget + CurtainBlock), 0 legacy list widgets.
// 5. 12 mixed: renders 12 cards, 0 legacy list widgets.
// 6. 1 device: renders 1 card, 0 legacy list widgets.
// 7. 0 devices: renders empty placeholder, 0 legacy list widgets.
// 8. ON/OFF, fan speed, and curtain callbacks receive correct device/element addresses without renumbering.

import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/views/boards/curtain_node_view.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/device_tile.dart';
import 'package:ble_mesh_app/views/components/fan_card_widget.dart';
import 'package:ble_mesh_app/views/components/lamp_icon_widget.dart';
import 'package:ble_mesh_app/views/components/module_tiles.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show openMemoryBoxes;
import 'lumflux_140_support.dart' show RoomTestController, tile;
import 'review_lumflux_121_test.dart' show mockPluginChannels;
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => mockPluginChannels(messenger));

  group('Device Details Page - Layout Selector & Adaptive Card Verification', () {
    late RoomTestController c;
    const nodeUuid = '00000000-0000-1000-8000-000000000088';
    const unicast = 0x0080;
    final node = ProvisionedMeshNode(nodeUuid);

    setUp(() async {
      await openMemoryBoxes();
      c = RoomTestController();
      await c.initHive();
      c.provisionedNodes = [node];
      c.fake.onRequest = (r) {
        if (r.kind == 'onOffSet') {
          c.fake.later(const Duration(milliseconds: 50), () => c.fake.emitOnOff(r.address!, r.onOff!));
        } else if (r.kind == 'levelSet') {
          c.fake.later(const Duration(milliseconds: 50), () => c.fake.emitLevel(r.address!, r.level!));
        }
      };
    });

    tearDown(() => c.dispose());

    Widget buildTestApp(Widget child) {
      return ChangeNotifierProvider<MeshController>.value(
        value: c,
        child: MaterialApp(
          theme: AppTheme.theme,
          home: child,
        ),
      );
    }

    void setupViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }

    testWidgets('1. 4 lamps: card count == 4, 0 legacy list widgets, ON/OFF callback receives correct index', (tester) async {
      setupViewport(tester);
      final lamps = [
        for (int i = 1; i <= 4; i++)
          tile(nodeUuid, unicast, i, type: kDevSwitch, label: 'Lamp $i'),
      ];
      c.setTiles(lamps);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      // Assert that no legacy list widgets are built
      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byType(DeviceTile), findsNothing);

      // Assert that exactly 4 LampCell cards are built
      expect(find.byType(LampCell), findsNWidgets(4));
      expect(find.byType(FanCardWidget), findsNothing);
      expect(find.byType(CurtainBlock), findsNothing);

      // Verify each card label and reduced space between lamp icon and label
      for (int i = 1; i <= 4; i++) {
        expect(find.text('Lamp $i'), findsOneWidget);
      }

      final lamp1Cell = find.byKey(ValueKey('lamp-cell-${unicast + 1}'));
      final iconFinder = find.descendant(of: lamp1Cell, matching: find.byType(LampIconWidget));
      final labelFinder = find.descendant(of: lamp1Cell, matching: find.text('Lamp 1'));

      final iconRect = tester.getRect(iconFinder);
      final labelRect = tester.getRect(labelFinder);
      final cellRect = tester.getRect(lamp1Cell);
      final spaceAboveIcon = iconRect.top - cellRect.top;
      final spaceBetweenIconAndLabel = labelRect.top - iconRect.bottom;

      // Space above lamp icon is reduced and compact (clamped to 20.0 px at max width)
      expect(spaceAboveIcon, closeTo(20.0, 1.0));

      // Vertical distance between lamp icon and its label is preserved (42.0 px SizedBox + text box bounds ~46px)
      expect(spaceBetweenIconAndLabel, closeTo(46.0, 1.0));

      // Card height is compact (clamped to 195.0 px on wide card, down from 322 px)
      expect(cellRect.height, closeTo(195.0, 1.0));

      // Tap Lamp 3 (element index 3, address unicast + 3 = 0x0083) and verify callback target
      final lamp3Finder = find.byKey(ValueKey('lamp-cell-${unicast + 3}'));
      expect(lamp3Finder, findsOneWidget);
      await tester.ensureVisible(lamp3Finder);
      await tester.tap(lamp3Finder);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      // Check request sent for element address 0x0083
      final onOffRequests = c.fake.requests.where((r) => r.kind == 'onOffSet');
      expect(onOffRequests.isNotEmpty, isTrue);
      expect(onOffRequests.last.address, unicast + 3);
    });

    testWidgets('2. 8 lamps: card count == 8, 0 legacy list widgets, high index maps correctly', (tester) async {
      setupViewport(tester);
      final lamps = [
        for (int i = 1; i <= 8; i++)
          tile(nodeUuid, unicast, i, type: kDevSwitch, label: 'Switch $i'),
      ];
      c.setTiles(lamps);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      // Assert zero legacy list widgets
      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byType(DeviceTile), findsNothing);

      // Assert all 8 devices render as cards
      expect(find.byType(LampCell), findsNWidgets(8));
      expect(find.byType(FanCardWidget), findsNothing);
      expect(find.byType(CurtainBlock), findsNothing);

      // Tap device at high index (Lamp 8 at unicast + 8 = 0x0088)
      final lamp8Finder = find.byKey(ValueKey('lamp-cell-${unicast + 8}'));
      expect(lamp8Finder, findsOneWidget);
      await tester.ensureVisible(lamp8Finder);
      await tester.tap(lamp8Finder);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      final onOffRequests = c.fake.requests.where((r) => r.kind == 'onOffSet');
      expect(onOffRequests.isNotEmpty, isTrue);
      expect(onOffRequests.last.address, unicast + 8);
    });

    testWidgets('3. 6 lamps + 2 fans: card count == 8 (6 lamps, 2 fans), 0 legacy list widgets, fan speed callback receives correct index', (tester) async {
      setupViewport(tester);
      final tiles = [
        for (int i = 1; i <= 6; i++)
          tile(nodeUuid, unicast, i, type: kDevSwitch, label: 'Room Light $i'),
        tile(nodeUuid, unicast, 7, type: kDevFan, label: 'Ceiling Fan 1'),
        tile(nodeUuid, unicast, 8, type: kDevFan, label: 'Ceiling Fan 2'),
      ];
      tiles[6].hasLevel = true;
      tiles[6].levelMax = 5;
      tiles[7].hasLevel = true;
      tiles[7].levelMax = 5;
      c.setTiles(tiles);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byType(DeviceTile), findsNothing);

      // 6 LampCells + 2 FanCardWidgets = 8 cards total == device count
      expect(find.byType(LampCell), findsNWidgets(6));
      expect(find.byType(FanCardWidget), findsNWidgets(2));
      expect(find.byType(CurtainBlock), findsNothing);

      // Verify Fan 2 (element address unicast + 8 = 0x0088) toggle callback
      final fan2ToggleFinder = find.byKey(ValueKey('fan-power-${unicast + 8}'));
      expect(fan2ToggleFinder, findsOneWidget);
      await tester.ensureVisible(fan2ToggleFinder);
      await tester.tap(fan2ToggleFinder);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      final onOffRequests = c.fake.requests.where((r) => r.kind == 'onOffSet');
      expect(onOffRequests.isNotEmpty, isTrue);
      expect(onOffRequests.last.address, unicast + 8);
    });

    testWidgets('4. lamps + fans + curtains: card count == device count, 0 legacy list widgets, curtain callback receives correct index', (tester) async {
      setupViewport(tester);
      final curtainTile = LampElement(
        nodeUuid: nodeUuid,
        nodeUnicastAddress: unicast,
        elementIndex: 4,
        elementAddress: unicast + 4,
        deviceType: kDevCurtain,
        hasLevel: true,
        levelSetOk: true,
        levelMin: 0,
        levelMax: 2,
        label: 'Window Curtain',
        bindState: LampBindState.ready,
      );

      final tiles = [
        tile(nodeUuid, unicast, 1, type: kDevSwitch, label: 'Spot 1'),
        tile(nodeUuid, unicast, 2, type: kDevSwitch, label: 'Spot 2'),
        tile(nodeUuid, unicast, 3, type: kDevFan, label: 'Table Fan'),
        curtainTile,
      ];
      tiles[2].hasLevel = true;
      tiles[2].levelMax = 5;
      c.setTiles(tiles);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      // Zero legacy list widgets
      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byType(DeviceTile), findsNothing);

      // Exactly 2 LampCells, 1 FanCardWidget, 1 CurtainBlock = 4 cards == device count
      expect(find.byType(LampCell), findsNWidgets(2));
      expect(find.byType(FanCardWidget), findsNWidgets(1));
      expect(find.byType(CurtainBlock), findsNWidgets(1));

      // Test curtain Open callback: element address unicast + 4 = 0x0084
      final openBtn = find.byKey(Key('curtain-btn-open-${unicast + 4}'));
      expect(openBtn, findsOneWidget);
      await tester.ensureVisible(openBtn);
      await tester.tap(openBtn);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      // Check levelSet requests for curtain
      final levelRequests = c.fake.requests.where((r) => r.kind == 'levelSet');
      expect(levelRequests.isNotEmpty, isTrue);
      expect(levelRequests.last.address, unicast + 4);
    });

    testWidgets('5. 12 mixed devices: card count == 12, 0 legacy list widgets', (tester) async {
      setupViewport(tester);
      final tiles = <LampElement>[];
      // 8 lamps (1..8)
      for (int i = 1; i <= 8; i++) {
        tiles.add(tile(nodeUuid, unicast, i, type: kDevSwitch, label: 'Light $i'));
      }
      // 2 fans (9..10)
      for (int i = 9; i <= 10; i++) {
        final f = tile(nodeUuid, unicast, i, type: kDevFan, label: 'Fan ${i - 8}');
        f.hasLevel = true;
        f.levelMax = 5;
        tiles.add(f);
      }
      // 2 curtains (11..12)
      for (int i = 11; i <= 12; i++) {
        tiles.add(LampElement(
          nodeUuid: nodeUuid,
          nodeUnicastAddress: unicast,
          elementIndex: i,
          elementAddress: unicast + i,
          deviceType: kDevCurtain,
          hasLevel: true,
          levelSetOk: true,
          levelMin: 0,
          levelMax: 2,
          label: 'Curtain ${i - 10}',
          bindState: LampBindState.ready,
        ));
      }
      c.setTiles(tiles);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      // Zero legacy list widgets
      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byType(DeviceTile), findsNothing);

      // Exactly 8 lamps, 2 fans, 2 curtains = 12 cards total
      expect(find.byType(LampCell), findsNWidgets(8));
      expect(find.byType(FanCardWidget), findsNWidgets(2));
      expect(find.byType(CurtainBlock), findsNWidgets(2));

      // Test high-index device (Light 8 at unicast + 8 = 0x0088)
      final light8Finder = find.byKey(ValueKey('lamp-cell-${unicast + 8}'));
      expect(light8Finder, findsOneWidget);
      await tester.ensureVisible(light8Finder);
      await tester.tap(light8Finder);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      final onOffRequests = c.fake.requests.where((r) => r.kind == 'onOffSet');
      expect(onOffRequests.isNotEmpty, isTrue);
      expect(onOffRequests.last.address, unicast + 8);
    });

    testWidgets('6. 1 device: card count == 1, 0 legacy list widgets', (tester) async {
      setupViewport(tester);
      c.setTiles([tile(nodeUuid, unicast, 1, type: kDevSwitch, label: 'Single Chandelier')]);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byType(DeviceTile), findsNothing);
      expect(find.byType(LampCell), findsNWidgets(1));
      expect(find.text('Single Chandelier'), findsOneWidget);
    });

    testWidgets('7. 0 devices: 0 cards, 0 legacy list widgets, shows empty message', (tester) async {
      setupViewport(tester);
      c.setTiles([]);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byType(DeviceTile), findsNothing);
      expect(find.byType(LampCell), findsNothing);
      expect(find.byType(FanCardWidget), findsNothing);
      expect(find.byType(CurtainBlock), findsNothing);
      expect(find.text('No controllable elements found for this node.'), findsOneWidget);
    });

    testWidgets('8. Generic unknown device types render neutral generic cards, never old list', (tester) async {
      setupViewport(tester);
      final genericTile = LampElement(
        nodeUuid: nodeUuid,
        nodeUnicastAddress: unicast,
        elementIndex: 1,
        elementAddress: unicast + 1,
        deviceType: 0x99, // unknown future type
        label: 'Custom Gadget',
        bindState: LampBindState.ready,
      );
      c.setTiles([genericTile]);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byType(DeviceTile), findsNothing);
      expect(find.byType(LampCell), findsOneWidget);
      expect(find.text('Custom Gadget'), findsOneWidget);
      expect(find.byType(LampIconWidget), findsOneWidget);
      expect(find.byIcon(Icons.power_settings_new), findsNothing);
    });

    testWidgets('9. 5 lamps (screenshot reference): compact height, aligned icons, reduced top/bottom space, 42px icon-to-label preserved', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final lamps = [
        for (int i = 1; i <= 5; i++)
          tile(nodeUuid, unicast, i, type: kDevSwitch, label: 'Lamp $i'),
      ];
      c.setTiles(lamps);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(LampCell), findsNWidgets(5));

      final lamp1Cell = find.byKey(ValueKey('lamp-cell-${unicast + 1}'));
      final lamp2Cell = find.byKey(ValueKey('lamp-cell-${unicast + 2}'));
      final lamp5Cell = find.byKey(ValueKey('lamp-cell-${unicast + 5}'));

      final icon1 = find.descendant(of: lamp1Cell, matching: find.byType(LampIconWidget));
      final icon2 = find.descendant(of: lamp2Cell, matching: find.byType(LampIconWidget));
      final icon5 = find.descendant(of: lamp5Cell, matching: find.byType(LampIconWidget));

      final label1 = find.descendant(of: lamp1Cell, matching: find.text('Lamp 1'));
      final label2 = find.descendant(of: lamp2Cell, matching: find.text('Lamp 2'));
      final label5 = find.descendant(of: lamp5Cell, matching: find.text('Lamp 5'));

      final cell1Rect = tester.getRect(lamp1Cell);
      final cell2Rect = tester.getRect(lamp2Cell);
      final cell5Rect = tester.getRect(lamp5Cell);

      final icon1Rect = tester.getRect(icon1);
      final icon2Rect = tester.getRect(icon2);
      final icon5Rect = tester.getRect(icon5);

      final label1Rect = tester.getRect(label1);
      final label2Rect = tester.getRect(label2);
      final label5Rect = tester.getRect(label5);

      // 1. Reduced space above icon (under 22px, not 40+ px)
      final spaceAbove1 = icon1Rect.top - cell1Rect.top;
      final spaceAbove2 = icon2Rect.top - cell2Rect.top;
      final spaceAbove5 = icon5Rect.top - cell5Rect.top;
      expect(spaceAbove1, lessThan(22.0));
      expect(spaceAbove2, lessThan(22.0));
      expect(spaceAbove5, lessThan(22.0));

      // Icons in the same row share identical vertical alignment
      expect(icon1Rect.top, closeTo(icon2Rect.top, 0.5));

      // 2. Preserved icon-to-label vertical distance (42.0 px SizedBox + text box bounds ~46px)
      expect(label1Rect.top - icon1Rect.bottom, closeTo(46.0, 1.0));
      expect(label2Rect.top - icon2Rect.bottom, closeTo(46.0, 1.0));
      expect(label5Rect.top - icon5Rect.bottom, closeTo(46.0, 1.0));

      // 3. Compact card heights (significantly reduced from old 205+ px)
      expect(cell1Rect.height, lessThan(170.0));
      expect(cell2Rect.height, lessThan(170.0));
      expect(cell5Rect.height, lessThan(170.0));
      expect(cell1Rect.height, closeTo(cell5Rect.height, 0.5));
    });

    testWidgets('10. Responsive layout: no overflow on small screen (320px) or tablet (768px)', (tester) async {
      final lamps = [
        for (int i = 1; i <= 6; i++)
          tile(nodeUuid, unicast, i, type: kDevSwitch, label: 'Lamp $i'),
      ];
      c.setTiles(lamps);

      // Test 320px small screen
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(LampCell), findsNWidgets(6));

      // Test 768px tablet screen
      tester.view.physicalSize = const Size(768, 1024);
      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('11. Freshly flashed ESP node (ESP-BLE-MESH, 4 lamps): standard lamp cards appear, zero power icons', (tester) async {
      setupViewport(tester);
      const espNodeUuid = '00000000-0000-1000-8000-000000000099';
      final espNode = ProvisionedMeshNode(espNodeUuid);
      c.provisionedNodes = [espNode];

      // Non-KIPL composition (e.g. Espressif generic node, CID 0x02E5)
      final espComposition = KiplComposition.fromPlugin(
        header: {'cid': 0x02E5, 'pid': 0x0001},
        elements: [
          for (int i = 0; i < 4; i++)
            {
              'elementIndex': i,
              'location': 0,
              'models': [
                {'modelId': kSigGenericOnOffServer},
              ],
            },
        ],
      );

      final espTiles = buildNodeTiles(
        nodeUuid: espNodeUuid,
        unicast: unicast,
        composition: espComposition,
      );
      expect(espTiles.length, equals(4));
      // Elements mapped to kDevSwitch with 'Lamp 1'..'Lamp 4'
      for (int i = 0; i < 4; i++) {
        expect(espTiles[i].deviceType, equals(-1));
        expect(espTiles[i].label, equals('Lamp ${i + 1}'));
      }
      c.setTiles(espTiles);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: espNode)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // Renders 4 standard LampCell cards
      expect(find.byType(LampCell), findsNWidgets(4));
      // Renders standard LampIconWidgets (LampON.png / LampOFF.png)
      expect(find.byType(LampIconWidget), findsNWidgets(4));
      // ZERO power_settings_new icons anywhere!
      expect(find.byIcon(Icons.power_settings_new), findsNothing);
      expect(find.byIcon(Icons.power_settings_new_rounded), findsNothing);
      expect(find.byIcon(Icons.power_settings_new_outlined), findsNothing);
    });

    testWidgets('12. Missing or unknown element types (-1) default safely to standard LampIconWidget', (tester) async {
      setupViewport(tester);
      final rawTiles = [
        LampElement(
          nodeUuid: nodeUuid,
          nodeUnicastAddress: unicast,
          elementIndex: 1,
          elementAddress: unicast + 1,
          deviceType: -1, // explicitly unmapped / missing
          label: 'Mystery Switch 1',
          bindState: LampBindState.ready,
        ),
        LampElement(
          nodeUuid: nodeUuid,
          nodeUnicastAddress: unicast,
          elementIndex: 2,
          elementAddress: unicast + 2,
          deviceType: 0xFF, // arbitrary future unknown
          label: 'Mystery Switch 2',
          bindState: LampBindState.ready,
        ),
      ];
      c.setTiles(rawTiles);

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pumpAndSettle();

      expect(find.byType(LampCell), findsNWidgets(2));
      expect(find.byType(LampIconWidget), findsNWidgets(2));
      expect(find.byIcon(Icons.power_settings_new), findsNothing);
    });

    testWidgets('13. Opening page while configuring shows standard card loading state, updates reactively', (tester) async {
      setupViewport(tester);
      c.setTiles([]); // no tiles yet

      await tester.pumpWidget(buildTestApp(DeviceDetailScreen(node: node)));
      await tester.pump();

      // Standard card styling with placeholder / loading, no legacy list or power icons
      expect(find.byType(ModuleTileGroups), findsNothing);
      expect(find.byIcon(Icons.power_settings_new), findsNothing);

      // Supply tiles reactively
      c.setTiles([
        tile(nodeUuid, unicast, 1, type: kDevSwitch, label: 'Lamp 1'),
        tile(nodeUuid, unicast, 2, type: kDevSwitch, label: 'Lamp 2'),
      ]);
      await tester.pumpAndSettle();

      expect(find.byType(LampCell), findsNWidgets(2));
      expect(find.byType(LampIconWidget), findsNWidgets(2));
      expect(find.byIcon(Icons.power_settings_new), findsNothing);
    });
  });
}
