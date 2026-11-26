import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/services/scene_activation_service.dart';
import 'package:ble_mesh_app/services/scene_repository.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/views/scenes/edit_scene_screen.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show TestController, addBoards, openMemoryBoxes, kKitchenBoard, lampTile;
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in [
    'fr.dooz.nordic_nrf_mesh/mesh_manager_api/methods',
    'flutter_reactive_ble_method',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
  }

  group('EditSceneScreen Device Names & Dropdown Verification', () {
    late TestController c;

    setUp(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('fr.dooz.nordic_nrf_mesh/mesh_manager_api/events'),
        MockStreamHandler.inline(
          onListen: (arguments, sink) {},
          onCancel: (arguments) {},
        ),
      );
      await openMemoryBoxes();
      c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen Panel'});

      // Set up mixed devices: Switch (Lamp 1), Fan (Fan 1), Curtain (Curtain 1), and OFF-only Fan (Fan 2)
      final lamp1 = lampTile(kKitchenBoard, 1, type: kDevSwitch, number: 1, on: true);
      final fan1 = lampTile(kKitchenBoard, 2, type: kDevFan, number: 1, on: false);
      final curtain1 = lampTile(kKitchenBoard, 3, type: kDevCurtain, number: 1, on: true);
      final offOnlyFan = lampTile(kKitchenBoard, 4, type: kDevFan, number: 2, offOnly: true, on: false);

      c.setTiles([lamp1, fan1, curtain1, offOnlyFan]);
      c.answerOnOff();
    });

    Widget buildTestApp(Widget child, {double width = 390, double height = 844, double textScale = 1.0}) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshController>.value(value: c),
          ChangeNotifierProvider<SceneRepository>.value(value: c.sceneRepository),
          ChangeNotifierProvider<InputNodeService>.value(value: c.inputNodes),
          ChangeNotifierProvider<MeshSceneRepository>.value(value: c.meshScenes),
        ],
        child: MaterialApp(
          theme: AppTheme.theme,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, height),
              textScaler: TextScaler.linear(textScale),
            ),
            child: child,
          ),
        ),
      );
    }

    testWidgets('1. Default-named devices show correct fallback labels (Lamp 1, Fan 1, Curtain 1)', (tester) async {
      final scene = SceneModel(
        id: 'scene_test_1',
        name: 'Default Test',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
              SceneLamp(elementIndex: 1, deviceType: kDevFan, deviceNumber: 1, isOn: false),
              SceneLamp(elementIndex: 2, deviceType: kDevCurtain, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene)));
      await tester.pumpAndSettle();

      expect(find.text('Lamp 1'), findsOneWidget);
      expect(find.text('Fan 1'), findsOneWidget);
      expect(find.text('Curtain 1'), findsOneWidget);
    });

    testWidgets('2. Renamed devices show live names from store on initial load', (tester) async {
      Future<void> renameDevice(int type, int number, String newLabel) async {
        await c.store.setLabel(kKitchenBoard, KiplDeviceId(type, number), newLabel);
        c.notifyAppListeners();
      }

      // Rename lamp 1 to "Chandelier", fan 1 to "Ceiling Fan", curtain 1 to "Balcony Drapes"
      await renameDevice(kDevSwitch, 1, 'Chandelier');
      await renameDevice(kDevFan, 1, 'Ceiling Fan');
      await renameDevice(kDevCurtain, 1, 'Balcony Drapes');

      final scene = SceneModel(
        id: 'scene_test_2',
        name: 'Renamed Test',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
              SceneLamp(elementIndex: 1, deviceType: kDevFan, deviceNumber: 1, isOn: false),
              SceneLamp(elementIndex: 2, deviceType: kDevCurtain, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene)));
      await tester.pumpAndSettle();

      expect(find.text('Chandelier'), findsOneWidget);
      expect(find.text('Ceiling Fan'), findsOneWidget);
      expect(find.text('Balcony Drapes'), findsOneWidget);
      expect(find.text('Lamp 1'), findsNothing);
    });

    testWidgets('3. Rename while Edit Scene is open automatically updates rows without resetting checkboxes or dropdowns', (tester) async {
      final scene = SceneModel(
        id: 'scene_test_3',
        name: 'Live Rename Test',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: false),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene)));
      await tester.pumpAndSettle();

      expect(find.text('Lamp 1'), findsOneWidget);

      // Verify initial target state for Lamp 1 is OFF (from scene definition)
      // The dropdown for Lamp 1 should show OFF
      final dropdownFinder = find.byKey(ValueKey('scene-dropdown-${kKitchenBoard.replaceAll("-", "").toLowerCase()}-0'));
      expect(dropdownFinder, findsOneWidget);

      // Perform rename through store (simulating detail screen rename or event)
      await c.store.setLabel(kKitchenBoard, const KiplDeviceId(kDevSwitch, 1), 'Warm Bedside Lamp');
      c.notifyAppListeners();
      await tester.pumpAndSettle();

      // Row updates to new label
      expect(find.text('Warm Bedside Lamp'), findsOneWidget);
      expect(find.text('Lamp 1'), findsNothing);

      // Checkbox is still checked
      final checkboxFinder = find.byType(Checkbox).first;
      expect(tester.widget<Checkbox>(checkboxFinder).value, isTrue);
    });

    testWidgets('4. Scene saved before rename shows new name when opened', (tester) async {
      // 1. Create and save a scene with default name
      final preRenameScene = SceneModel(
        id: 'scene_saved_before',
        name: 'Pre-rename Scene',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );
      await c.sceneRepository.saveScene(preRenameScene);

      // 2. Later, device is renamed
      await c.store.setLabel(kKitchenBoard, const KiplDeviceId(kDevSwitch, 1), 'Modern Pendant');
      c.notifyAppListeners();

      // 3. Open Edit Scene with saved scene
      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: preRenameScene)));
      await tester.pumpAndSettle();

      // Verified: shows new name, not the pre-rename snapshot
      expect(find.text('Modern Pendant'), findsOneWidget);
      expect(find.text('Lamp 1'), findsNothing);
    });

    testWidgets('5. Dropdown toggle between ON and OFF updates scene configuration and saves correctly', (tester) async {
      final scene = SceneModel(
        id: 'scene_toggle_test',
        name: 'Toggle Scene',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene)));
      await tester.pumpAndSettle();

      final dropdownFinder = find.byKey(ValueKey('scene-dropdown-${kKitchenBoard.replaceAll("-", "").toLowerCase()}-0'));
      expect(dropdownFinder, findsOneWidget);

      // Tap the dropdown to open menu
      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle();

      // Tap "OFF" in the popup menu items
      final offMenuItem = find.widgetWithText(DropdownMenuItem<bool>, 'OFF').last;
      expect(offMenuItem, findsOneWidget);
      await tester.tap(offMenuItem, warnIfMissed: false);
      await tester.pumpAndSettle();

      // Tap "Update Scene" to save
      final saveButton = find.widgetWithText(ElevatedButton, 'Update Scene');
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      // Verify scene in repository has isOn = false
      final savedScene = c.sceneRepository.scenes.firstWhere((s) => s.id == 'scene_toggle_test');
      expect(savedScene.nodes.first.lamps.first.isOn, isFalse);

      // Verify scene targets resolve to false for this device
      final targets = SceneTargets.forScene(savedScene, SceneActivationService.tilesOf(c));
      expect(targets.targets.first.$2, isFalse);
    });

    testWidgets('6. Disabled state for unchecked devices and OFF-only devices', (tester) async {
      final scene = SceneModel(
        id: 'scene_disabled_test',
        name: 'Disabled Test',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              // Only lamp 1 is included; fan 1 (index 1) is NOT included; offOnlyFan (index 3) is included
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
              SceneLamp(elementIndex: 3, deviceType: kDevFan, deviceNumber: 2, isOn: false),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene)));
      await tester.pumpAndSettle();

      final cleanUuid = kKitchenBoard.replaceAll("-", "").toLowerCase();
      final lampDropdown = find.byKey(ValueKey('scene-dropdown-$cleanUuid-0'));
      final fanDropdown = find.byKey(ValueKey('scene-dropdown-$cleanUuid-1'));
      final offOnlyDropdown = find.byKey(ValueKey('scene-dropdown-$cleanUuid-3'));

      // Lamp 1 (included, normal): opacity 1.0, DropdownButton has onChanged != null
      final lampOpacity = tester.widget<Opacity>(find.descendant(of: lampDropdown, matching: find.byType(Opacity)).first);
      expect(lampOpacity.opacity, 1.0);
      final lampButton = tester.widget<DropdownButton<bool>>(find.descendant(of: lampDropdown, matching: find.byType(DropdownButton<bool>)));
      expect(lampButton.onChanged, isNotNull);

      // Fan 1 (unchecked): opacity 0.45, DropdownButton has onChanged == null
      final fanOpacity = tester.widget<Opacity>(find.descendant(of: fanDropdown, matching: find.byType(Opacity)).first);
      expect(fanOpacity.opacity, 0.45);
      final fanButton = tester.widget<DropdownButton<bool>>(find.descendant(of: fanDropdown, matching: find.byType(DropdownButton<bool>)));
      expect(fanButton.onChanged, isNull);

      // OFF-only Fan (included, but offOnly): forced to OFF, opacity 0.45, onChanged == null
      final offOnlyOpacity = tester.widget<Opacity>(find.descendant(of: offOnlyDropdown, matching: find.byType(Opacity)).first);
      expect(offOnlyOpacity.opacity, 0.45);
      final offOnlyButton = tester.widget<DropdownButton<bool>>(find.descendant(of: offOnlyDropdown, matching: find.byType(DropdownButton<bool>)));
      expect(offOnlyButton.onChanged, isNull);
      expect(offOnlyButton.value, isFalse);
    });

    testWidgets('7. Layout renders without overflow on narrow 320px screen and adapts dropdown width', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 700 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final scene = SceneModel(
        id: 'scene_narrow_test',
        name: 'Narrow Screen Test With Very Long Device Names',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );

      // Give a very long name to test wrapping / tooltip
      await c.store.setLabel(
        kKitchenBoard,
        const KiplDeviceId(kDevSwitch, 1),
        'Super Extra Long Luxury Living Room Chandelier Ceiling Fixture 2026',
      );
      c.notifyAppListeners();

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene), width: 320, height: 700, textScale: 1.2));
      await tester.pumpAndSettle();

      // Zero layout overflow exceptions
      expect(tester.takeException(), isNull);

      // Check dropdown width is 84 on narrow screen (<= 340)
      final cleanUuid = kKitchenBoard.replaceAll("-", "").toLowerCase();
      final dropdownFinder = find.byKey(ValueKey('scene-dropdown-$cleanUuid-0'));
      final container = tester.widget<Container>(find.descendant(of: dropdownFinder, matching: find.byType(Container)).first);
      expect(container.constraints?.maxWidth, 84.0);

      // Check "Select Devices" label style is the page's header size
      final selectDevicesText = tester.widget<Text>(find.text('Select Devices'));
      expect(selectDevicesText.style?.fontSize, 22); // 1.10.0: Keetronics' value (_selectDevicesHeaderStyle 22)
    });

    testWidgets('8. Accessibility Semantics "\$lampLabel state" is present on dropdowns', (tester) async {
      final scene = SceneModel(
        id: 'scene_semantics_test',
        name: 'Semantics Test',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene)));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Lamp 1 state',
        ),
        findsOneWidget,
      );
    });

    testWidgets('9. Node card displays user-assigned name instead of TMNode-..., and unrenamed node falls back to TMNode-...', (tester) async {
      tester.view.physicalSize = const Size(600 * 2, 2000 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      const unrenamedUuid = '11223344556677889900AABBCCDDEEFF';
      c.provisionedNodes = [...c.provisionedNodes, ProvisionedMeshNode(unrenamedUuid)];
      final unrenamedLamp = lampTile(unrenamedUuid, 1, unicast: 0x20, type: kDevSwitch, number: 1, on: true);
      c.setTiles([...c.lamps, unrenamedLamp]);

      final scene = SceneModel(
        id: 'scene_node_names_test',
        name: 'Node Names Scene',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard, // renamed to 'Kitchen Panel' in setUp
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
            ],
          ),
          SceneNode(
            nodeId: unrenamedUuid, // no rename stored
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene), height: 1400));
      await tester.pumpAndSettle();

      // Renamed node shows user-assigned name, never TMNode-...
      expect(find.text('Kitchen Panel'), findsOneWidget);
      final shortKitchen = kKitchenBoard.length > 5 ? kKitchenBoard.substring(kKitchenBoard.length - 5).toUpperCase() : kKitchenBoard;
      expect(find.text('TMNode-$shortKitchen'), findsNothing);

      // Unrenamed node falls back to TMNode-...
      final expectedFallback = c.getNodeDisplayName(unrenamedUuid);
      expect(find.text(expectedFallback), findsOneWidget);
    });

    testWidgets('10. Live rename of node while EditSceneScreen is open updates node card header without resetting selections or dropdowns', (tester) async {
      final scene = SceneModel(
        id: 'scene_live_node_rename',
        name: 'Live Node Rename',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: false),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene)));
      await tester.pumpAndSettle();

      // Initially shows 'Kitchen Panel'
      expect(find.text('Kitchen Panel'), findsOneWidget);

      // Rename board live via controller
      await c.updateNodeName(kKitchenBoard, 'Executive Master Chef Kitchen');
      await tester.pumpAndSettle();

      // Node card header updates live to new name
      expect(find.text('Executive Master Chef Kitchen'), findsOneWidget);
      expect(find.text('Kitchen Panel'), findsNothing);

      // Selection state and dropdown value (OFF) are preserved
      final checkboxFinder = find.byType(Checkbox).first;
      expect(tester.widget<Checkbox>(checkboxFinder).value, isTrue);

      final cleanUuid = kKitchenBoard.replaceAll("-", "").toLowerCase();
      final dropdownFinder = find.byKey(ValueKey('scene-dropdown-$cleanUuid-0'));
      final dropdownWidget = tester.widget<DropdownButton<bool>>(find.descendant(of: dropdownFinder, matching: find.byType(DropdownButton<bool>)));
      expect(dropdownWidget.value, isFalse);
    });

    testWidgets('11. Add Nodes to Scene bottom sheet displays user-assigned names and updates live on rename', (tester) async {
      const secondBoard = 'AABBCCDDEEFF00112233445566778899';
      await addBoards(c, {secondBoard: 'Living Room Lights'});
      c.setTiles([...c.lamps, lampTile(secondBoard, 1, type: kDevSwitch, number: 1, on: true)]);

      // Open Create Scene (empty nodes)
      await tester.pumpWidget(buildTestApp(const EditSceneScreen()));
      await tester.pumpAndSettle();

      // Open "+" Add Node Picker
      await tester.tap(find.byTooltip('Add Node'));
      await tester.pumpAndSettle();

      // Both user-assigned names are present in the sheet
      expect(find.text('Add Nodes to Scene'), findsOneWidget);
      expect(find.text('Kitchen Panel'), findsOneWidget);
      expect(find.text('Living Room Lights'), findsOneWidget);

      // Check one node in the sheet
      await tester.tap(find.text('Living Room Lights'));
      await tester.pumpAndSettle();

      // Rename living room board live while sheet is open
      await c.updateNodeName(secondBoard, 'Great Hall Chandelier Board');
      await tester.pumpAndSettle();

      // Label updates live in the sheet
      expect(find.text('Great Hall Chandelier Board'), findsOneWidget);
      expect(find.text('Living Room Lights'), findsNothing);

      // Add selected
      await tester.tap(find.text('Add Selected (1)'));
      await tester.pumpAndSettle();

      // Node card in scene shows the new name
      expect(find.text('Great Hall Chandelier Board'), findsOneWidget);
    });

    // 1.10.0: Keetronics' values - their code draws 22 / 21 (page-local styles), the test said 18 / 16
    testWidgets('12. Typography verification: Select Devices has fontSize 22, device names have fontSize 21, regular weight and Segoe UI', (tester) async {
      final scene = SceneModel(
        id: 'scene_typo_check',
        name: 'Typo Check Scene',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );

      await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene)));
      await tester.pumpAndSettle();

      // 1. "Select Devices" label
      final selectDevicesText = tester.widget<Text>(find.text('Select Devices'));
      expect(selectDevicesText.style?.fontSize, 22);
      expect(selectDevicesText.style?.fontWeight, FontWeight.w400);
      expect(selectDevicesText.style?.fontFamily, 'Segoe UI');

      // 2. Individual Device Name ("Lamp 1")
      final deviceNameText = tester.widget<Text>(find.text('Lamp 1'));
      expect(deviceNameText.style?.fontSize, 21);
      expect(deviceNameText.style?.fontWeight, FontWeight.w400);
      expect(deviceNameText.style?.fontFamily, 'Segoe UI');
    });

    testWidgets('13. Multi-viewport validation (320, 360, 411, 600, 800) with long names has zero overflows', (tester) async {
      final viewports = <(double, double, double)>[
        (320.0, 700.0, 1.2), // Narrow mobile 320 with text scale 1.2
        (360.0, 740.0, 1.1), // Standard mobile 360
        (411.0, 891.0, 1.0), // Large mobile 411
        (600.0, 960.0, 1.2), // Tablet 600
        (800.0, 480.0, 1.2), // Landscape 800
      ];

      // Board with extra long name
      await c.updateNodeName(kKitchenBoard, 'Ultra High Density Premium Smart Board Controller Room 402 North Wing');
      // Device with extra long name
      await c.store.setLabel(
        kKitchenBoard,
        const KiplDeviceId(kDevSwitch, 1),
        'Master Bedroom Recessed Accent Strip Light 2026',
      );
      c.notifyAppListeners();

      final scene = SceneModel(
        id: 'scene_multi_vp',
        name: 'Multi Viewport Scene',
        order: 1,
        nodes: [
          SceneNode(
            nodeId: kKitchenBoard,
            lamps: [
              SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 1, isOn: true),
            ],
          ),
        ],
      );

      for (final (width, height, textScale) in viewports) {
        tester.view.physicalSize = Size(width * 2, height * 2);
        tester.view.devicePixelRatio = 2.0;

        await tester.pumpWidget(buildTestApp(EditSceneScreen(scene: scene), width: width, height: height, textScale: textScale));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'Failed at viewport $width x $height scale $textScale');

        // Dropdown remains visible
        final cleanUuid = kKitchenBoard.replaceAll("-", "").toLowerCase();
        final dropdownFinder = find.byKey(ValueKey('scene-dropdown-$cleanUuid-0'));
        expect(dropdownFinder, findsOneWidget, reason: 'Dropdown visible at $width x $height');
      }

      tester.view.reset();
    });
  });
}
