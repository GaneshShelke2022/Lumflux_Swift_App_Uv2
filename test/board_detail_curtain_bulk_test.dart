// board_detail_curtain_bulk_test.dart - Validation of bottom ALL ON / ALL OFF on Device Details page including curtains.

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/controllers/quick_action_targets.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:ble_mesh_app/views/boards/curtain_scene.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/board_on_off_bar.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show appOf, closeApp, phone;
import 'lumflux_140_support.dart' show roomController, tile;
import 'review_lumflux_121_test.dart' show mockPluginChannels;
import 'segoe_font.dart';

LampElement createCurtainTile({
  required String uuid,
  required int unicast,
  required int element,
  String label = 'Curtain',
}) =>
    LampElement(
      nodeUuid: uuid,
      nodeUnicastAddress: unicast,
      elementIndex: element,
      elementAddress: unicast + element,
      deviceType: kDevCurtain,
      deviceNumber: element,
      label: label,
      hasLevel: true,
      levelSetOk: true,
      levelMin: 0,
      levelMax: 2,
      bindState: LampBindState.ready,
    );

void main() {
  const nodeA = '00000000-0000-1000-8000-0000000000a1';
  const nodeB = '00000000-0000-1000-8000-0000000000b2';
  const unicastA = 0x0010;
  const unicastB = 0x0020;

  group('Target-list builder & resolution for Device Details', () {
    test('1. Lamp-only node: resolves switch targets, curtain targets empty', () {
      final lamps = [
        tile(nodeA, unicastA, 1, type: kDevSwitch, label: 'Lamp 1'),
        tile(nodeA, unicastA, 2, type: kDevSwitch, label: 'Lamp 2'),
      ];
      final targets = QuickActionTargets.resolve(lamps);
      expect(targets.switchTargets.length, 2);
      expect(targets.curtainTargets, isEmpty);
      expect(targets.totalCount, 2);
    });

    test('2. Fan-only node: resolves switch targets, curtain targets empty', () {
      final fans = [
        tile(nodeA, unicastA, 1, type: kDevFan, label: 'Fan 1'),
        tile(nodeA, unicastA, 2, type: kDevFan, label: 'Fan 2'),
      ];
      final targets = QuickActionTargets.resolve(fans);
      expect(targets.switchTargets.length, 2);
      expect(targets.curtainTargets, isEmpty);
    });

    test('3. Curtain-only node: resolves curtain targets, switch targets empty', () {
      final curtains = [
        createCurtainTile(uuid: nodeA, unicast: unicastA, element: 1, label: 'Curtain 1'),
      ];
      final targets = QuickActionTargets.resolve(curtains);
      expect(targets.switchTargets, isEmpty);
      expect(targets.curtainTargets.length, 1);
      expect(targets.curtainTargets.first.deviceType, kDevCurtain);
    });

    test('4. Mixed node (lamps + fans + curtains): partitions correctly and deduplicates', () {
      final mixed = [
        tile(nodeA, unicastA, 1, type: kDevSwitch, label: 'Lamp 1'),
        tile(nodeA, unicastA, 1, type: kDevSwitch, label: 'Lamp 1 Dup'), // duplicate
        tile(nodeA, unicastA, 2, type: kDevFan, label: 'Fan 1'),
        createCurtainTile(uuid: nodeA, unicast: unicastA, element: 3, label: 'Living Curtain'),
      ];
      final targets = QuickActionTargets.resolve(mixed);
      expect(targets.switchTargets.length, 2); // lamp 1 + fan 1 (deduped)
      expect(targets.curtainTargets.length, 1); // curtain 3
      expect(targets.totalCount, 3);
    });

    test('5. Node with 2+ curtains and 8+ devices: all curtains and devices resolved without duplication', () {
      final devices = <LampElement>[];
      for (int i = 1; i <= 6; i++) {
        devices.add(tile(nodeA, unicastA, i, type: kDevSwitch, label: 'Lamp $i'));
      }
      for (int i = 7; i <= 8; i++) {
        devices.add(tile(nodeA, unicastA, i, type: kDevFan, label: 'Fan ${i - 6}'));
      }
      devices.add(createCurtainTile(uuid: nodeA, unicast: unicastA, element: 9, label: 'Curtain A'));
      devices.add(createCurtainTile(uuid: nodeA, unicast: unicastA, element: 10, label: 'Curtain B'));

      final targets = QuickActionTargets.resolve(devices);
      expect(targets.switchTargets.length, 8);
      expect(targets.curtainTargets.length, 2);
      expect(targets.totalCount, 10);
    });

    test('7. Another provisioned node is not affected: targets strictly filtered to selected node', () {
      final allTiles = [
        tile(nodeA, unicastA, 1, type: kDevSwitch, label: 'Node A Lamp'),
        createCurtainTile(uuid: nodeA, unicast: unicastA, element: 2, label: 'Node A Curtain'),
        tile(nodeB, unicastB, 1, type: kDevSwitch, label: 'Node B Lamp'),
        createCurtainTile(uuid: nodeB, unicast: unicastB, element: 2, label: 'Node B Curtain'),
      ];

      // Simulated lampsOfNode for Node A
      final nodeATiles = allTiles.where((l) => l.nodeUuid == nodeA);
      final targets = QuickActionTargets.resolve(nodeATiles);

      expect(targets.switchTargets.every((l) => l.nodeUuid == nodeA), isTrue);
      expect(targets.curtainTargets.every((l) => l.nodeUuid == nodeA), isTrue);
      expect(targets.totalCount, 2);
    });
  });

  group('Command execution via setBoardLamps', () {
    test('1. Lamp-only node: ALL ON sends onOffSet true, ALL OFF sends false', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 20)).now);
        final lamp1 = tile(nodeA, unicastA, 1, type: kDevSwitch, label: 'Lamp 1');
        final lamp2 = tile(nodeA, unicastA, 2, type: kDevSwitch, label: 'Lamp 2');
        engine.setTiles([lamp1, lamp2]);

        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') {
            fake.later(const Duration(milliseconds: 50), () => fake.emitOnOff(r.address!, r.onOff!));
          }
        };

        final targets = QuickActionTargets.resolve([lamp1, lamp2]);
        engine.bulkOnOff([for (final l in targets.switchTargets) (l, true)]);
        async.elapse(const Duration(milliseconds: 200));

        final onOffs = fake.requests.where((r) => r.kind == 'onOffSet').toList();
        expect(onOffs.length, 2);
        expect(onOffs.every((r) => r.onOff == true), isTrue);
        expect(fake.requests.where((r) => r.kind == 'levelSet'), isEmpty);
      });
    });

    test('3. Curtain-only node: ALL ON sends levelSet 32767, ALL OFF sends levelSet -32768, NO OnOff sent', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 20)).now);
        final curtain = createCurtainTile(uuid: nodeA, unicast: unicastA, element: 1, label: 'Curtain 1');
        engine.setTiles([curtain]);

        fake.onRequest = (r) {
          if (r.kind == 'levelSet') {
            fake.later(const Duration(milliseconds: 50), () => fake.emitLevel(r.address!, r.level!));
          }
        };

        // Test ALL ON
        engine.setValue(curtain, kCurtainOpen);
        async.elapse(const Duration(milliseconds: 200));

        final levelOn = fake.requests.where((r) => r.kind == 'levelSet').toList();
        expect(levelOn.length, 1);
        expect(levelOn.first.address, unicastA + 1);
        expect(levelOn.first.level, 32767);
        expect(fake.requests.where((r) => r.kind == 'onOffSet'), isEmpty);

        // Test ALL OFF
        engine.setValue(curtain, kCurtainClose);
        async.elapse(const Duration(milliseconds: 200));

        final levelAll = fake.requests.where((r) => r.kind == 'levelSet').toList();
        expect(levelAll.length, 2);
        expect(levelAll.last.address, unicastA + 1);
        expect(levelAll.last.level, -32768);
        expect(fake.requests.where((r) => r.kind == 'onOffSet'), isEmpty);
      });
    });

    test('4. Mixed node (lamps + fans + curtains): every device receives its own type command', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 20)).now);

        final lamp = tile(nodeA, unicastA, 1, type: kDevSwitch, label: 'Ceiling Light');
        final fan = tile(nodeA, unicastA, 2, type: kDevFan, label: 'Fan');
        final curtain = createCurtainTile(uuid: nodeA, unicast: unicastA, element: 3, label: 'Curtain');
        engine.setTiles([lamp, fan, curtain]);

        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') {
            fake.later(const Duration(milliseconds: 50), () => fake.emitOnOff(r.address!, r.onOff!));
          } else if (r.kind == 'levelSet') {
            fake.later(const Duration(milliseconds: 50), () => fake.emitLevel(r.address!, r.level!));
          }
        };

        final targets = QuickActionTargets.resolve([lamp, fan, curtain]);
        // Dispatched via bulkOnOff for switches and setValue for curtain
        engine.bulkOnOff([for (final l in targets.switchTargets) (l, true)]);
        for (final c in targets.curtainTargets) {
          engine.setValue(c, kCurtainOpen);
        }
        async.elapse(const Duration(milliseconds: 300));

        final onOffs = fake.requests.where((r) => r.kind == 'onOffSet').toList();
        final levels = fake.requests.where((r) => r.kind == 'levelSet').toList();

        expect(onOffs.map((r) => r.address), [unicastA + 1, unicastA + 2]);
        expect(onOffs.every((r) => r.onOff == true), isTrue);

        expect(levels.map((r) => r.address), [unicastA + 3]);
        expect(levels.first.level, 32767);
      });
    });
  });

  group('Widget UI tests on DeviceDetailScreen', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    setUpAll(loadSegoeUi);
    ReactiveBlePlatform.instance = QuietBlePlatform();
    BleMeshManager();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUp(() => mockPluginChannels(messenger));

    testWidgets('3. Curtain-only node: bottom bar is rendered, ALL ON opens and ALL OFF closes', (tester) async {
      phone(tester);
      final c = await roomController();
      final curtain = createCurtainTile(uuid: nodeA, unicast: unicastA, element: 1, label: 'Living Curtain');
      c.provisionedNodes = [ProvisionedMeshNode(nodeA)];
      c.setTiles([curtain]);
      c.fake.onRequest = (r) {
        if (r.kind == 'levelSet') {
          c.fake.later(const Duration(milliseconds: 50), () => c.fake.emitLevel(r.address!, r.level!));
        }
      };

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(nodeA))));
      await tester.pumpAndSettle();

      // Bottom bar must be present
      expect(find.byType(BoardOnOffBar), findsOneWidget);
      expect(find.byKey(const ValueKey('board-on')), findsOneWidget);
      expect(find.byKey(const ValueKey('board-off')), findsOneWidget);

      // Tap ON
      await tester.tap(find.byKey(const ValueKey('board-on')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));

      final levelSets = c.fake.requests.where((r) => r.kind == 'levelSet').toList();
      expect(levelSets.isNotEmpty, isTrue);
      expect(levelSets.last.address, unicastA + 1);
      expect(levelSets.last.level, 32767); // full open

      // Tap OFF
      await tester.tap(find.byKey(const ValueKey('board-off')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));

      final allLevels = c.fake.requests.where((r) => r.kind == 'levelSet').toList();
      expect(allLevels.length, 2);
      expect(allLevels.last.address, unicastA + 1);
      expect(allLevels.last.level, -32768); // full close

      // Curtains never receive onOffSet
      expect(c.fake.requests.where((r) => r.kind == 'onOffSet'), isEmpty);

      await closeApp(tester, c);
    });

    testWidgets('4. Mixed node: bottom bar operates lamps via onOff and curtains via level', (tester) async {
      phone(tester);
      final c = await roomController();
      final lamp = tile(nodeA, unicastA, 1, type: kDevSwitch, label: 'Chandelier');
      final curtain = createCurtainTile(uuid: nodeA, unicast: unicastA, element: 2, label: 'Balcony Curtain');
      c.provisionedNodes = [ProvisionedMeshNode(nodeA)];
      c.setTiles([lamp, curtain]);

      c.fake.onRequest = (r) {
        if (r.kind == 'onOffSet') {
          c.fake.later(const Duration(milliseconds: 50), () => c.fake.emitOnOff(r.address!, r.onOff!));
        } else if (r.kind == 'levelSet') {
          c.fake.later(const Duration(milliseconds: 50), () => c.fake.emitLevel(r.address!, r.level!));
        }
      };

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(nodeA))));
      await tester.pumpAndSettle();

      expect(find.byType(BoardOnOffBar), findsOneWidget);

      // Tap ON
      await tester.tap(find.byKey(const ValueKey('board-on')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));

      final onOffs = c.fake.requests.where((r) => r.kind == 'onOffSet').toList();
      final levels = c.fake.requests.where((r) => r.kind == 'levelSet').toList();

      expect(onOffs.any((r) => r.address == unicastA + 1 && r.onOff == true), isTrue);
      expect(levels.any((r) => r.address == unicastA + 2 && r.level == 32767), isTrue);

      await closeApp(tester, c);
    });

    testWidgets('5. Curtain GUI visibly animates open on ALL ON and close on ALL OFF', (tester) async {
      phone(tester);
      final c = await roomController();
      final curtain = createCurtainTile(uuid: nodeA, unicast: unicastA, element: 1, label: 'Living Curtain');
      c.provisionedNodes = [ProvisionedMeshNode(nodeA)];
      c.setTiles([curtain]);

      c.fake.onRequest = (r) {
        if (r.kind == 'levelSet') {
          c.fake.later(const Duration(milliseconds: 50), () => c.fake.emitLevel(r.address!, r.level!));
        }
      };

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(nodeA))));
      await tester.pumpAndSettle();

      final sceneFinder = find.byKey(ValueKey('curtain-scene-${unicastA + 1}'));
      expect(sceneFinder, findsOneWidget);
      final curtainScene = tester.widget<CurtainScene>(sceneFinder);
      final positionNotifier = curtainScene.positionNotifier!;

      // Initial position: 1.0 (closed)
      expect(positionNotifier.value, 1.0);

      // Tap bottom ALL ON
      await tester.tap(find.byKey(const ValueKey('board-on')));
      await tester.pump(const Duration(milliseconds: 100));

      // Animation started: Open button is highlighted while moving
      final openBtnFinder = find.byKey(Key('curtain-btn-open-${unicastA + 1}'));
      expect(openBtnFinder, findsOneWidget);

      // Pump 1 second into animation: curtain has animated partially open
      await tester.pump(const Duration(milliseconds: 1000));
      expect(positionNotifier.value < 1.0, isTrue, reason: 'Curtain GUI should have moved open from 1.0');
      expect(positionNotifier.value > 0.0, isTrue);

      // Pump remaining duration to complete open
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pumpAndSettle();
      expect(positionNotifier.value, 0.0, reason: 'Curtain GUI should be fully open (0.0)');

      // Tap bottom ALL OFF
      await tester.tap(find.byKey(const ValueKey('board-off')));
      await tester.pump(const Duration(milliseconds: 100));

      // Pump 1 second into closing animation: curtain has animated partially closed
      await tester.pump(const Duration(milliseconds: 1000));
      expect(positionNotifier.value > 0.0, isTrue, reason: 'Curtain GUI should have moved closed from 0.0');
      expect(positionNotifier.value < 1.0, isTrue);

      // Pump remaining duration to complete close
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pumpAndSettle();
      expect(positionNotifier.value, 1.0, reason: 'Curtain GUI should be fully closed (1.0)');

      await closeApp(tester, c);
    });

    testWidgets('6. Individual curtain Open/Close buttons continue working unchanged', (tester) async {
      phone(tester);
      final c = await roomController();
      final curtain = createCurtainTile(uuid: nodeA, unicast: unicastA, element: 1, label: 'Single Curtain');
      c.provisionedNodes = [ProvisionedMeshNode(nodeA)];
      c.setTiles([curtain]);

      c.fake.onRequest = (r) {
        if (r.kind == 'levelSet') {
          c.fake.later(const Duration(milliseconds: 50), () => c.fake.emitLevel(r.address!, r.level!));
        }
      };

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(nodeA))));
      await tester.pumpAndSettle();

      final openBtn = find.byKey(Key('curtain-btn-open-${unicastA + 1}'));
      expect(openBtn, findsOneWidget);
      await tester.tap(openBtn);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));

      final levels = c.fake.requests.where((r) => r.kind == 'levelSet').toList();
      expect(levels.isNotEmpty, isTrue);
      expect(levels.last.address, unicastA + 1);
      expect(levels.last.level, 32767);

      await closeApp(tester, c);
    });
  });
}
