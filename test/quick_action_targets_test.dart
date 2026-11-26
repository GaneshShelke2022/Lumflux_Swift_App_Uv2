// quick_action_targets_test.dart - Tests for QuickActionTargets and global Home Quick Actions.
// 1.10.0: Keetronics' CommandEngine.bulkMixed is replaced by our bulkOnOff + bulkValues (queued in one turn, as
// MeshController.setAllLamps / setBoardLamps do); test 5's OnOff-only curtain now switches (K-m16), so its broken
// curtain has no OnOff.

import 'package:ble_mesh_app/controllers/quick_action_targets.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/theme/home_styles.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show appOf, closeApp, phone;
import 'lumflux_140_support.dart' show roomController;
import 'review_lumflux_121_test.dart' show mockPluginChannels;
import 'segoe_font.dart';

LampElement createLamp({
  required String uuid,
  required int nodeAddress,
  required int elementIndex,
  required String label,
  int deviceType = kDevSwitch,
  bool hasOnOff = true,
  bool hasLevel = false,
  bool levelSetOk = false,
  LampBindState bindState = LampBindState.ready,
  int? module,
}) {
  return LampElement(
    nodeUuid: uuid,
    nodeUnicastAddress: nodeAddress,
    elementIndex: elementIndex,
    elementAddress: nodeAddress + elementIndex,
    deviceType: deviceType,
    label: label,
    hasOnOff: hasOnOff,
    hasLevel: hasLevel,
    levelSetOk: levelSetOk,
    bindState: bindState,
    module: module,
  );
}

/// 1.10.0: Keetronics' bulkMixed call, on our engine - [CommandEngine.bulkOnOff] and [CommandEngine.bulkValues] queued in
/// the same turn (the OnOff jobs first), one result.
Future<BulkResult> bulkBoth(
  CommandEngine engine, {
  List<(CommandTile, bool)> onOffTargets = const [],
  List<(CommandTile, int)> valueTargets = const [],
}) async {
  final done = await Future.wait([engine.bulkOnOff(onOffTargets), engine.bulkValues(valueTargets)]);
  return BulkResult([...done[0].results, ...done[1].results]);
}

void main() {
  group('QuickActionTargets resolver', () {
    test('1. Selected room has no devices, another room has devices: targets are resolved globally', () {
      // Room 1 (e.g. Living) has no devices.
      // Room 2 (e.g. Bedroom) has Lamp 1 and Fan 1.
      final bedroomLamp = createLamp(uuid: 'node-b', nodeAddress: 0x0020, elementIndex: 1, label: 'Bedroom Lamp');
      final bedroomFan = createLamp(
        uuid: 'node-b',
        nodeAddress: 0x0020,
        elementIndex: 2,
        deviceType: kDevFan,
        hasLevel: true,
        levelSetOk: true,
        label: 'Bedroom Fan',
      );

      final targets = QuickActionTargets.resolve([bedroomLamp, bedroomFan]);
      expect(targets.isEmpty, isFalse);
      expect(targets.totalCount, 2);
      expect(targets.switchTargets, [bedroomLamp, bedroomFan]);
      expect(targets.curtainTargets, isEmpty);
    });

    test('2. Deduplication by (nodeUnicastAddress, elementIndex) across multiple collections', () {
      final lampA1 = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Lamp A1');
      final lampA1Duplicate = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Lamp A1 Dup');
      final lampA2 = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 2, label: 'Lamp A2');

      // Provide duplicate device entries as if gathered from Favorites and Room collections
      final targets = QuickActionTargets.resolve([lampA1, lampA1Duplicate, lampA2]);
      expect(targets.totalCount, 2);
      expect(targets.switchTargets.length, 2);
      expect(targets.switchTargets.first.elementAddress, 0x0011);
      expect(targets.switchTargets.last.elementAddress, 0x0012);
    });

    test('3. Eligibility filtering: skips unready, key-only, and non-load (service/scene) devices', () {
      final readyLamp = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Ready Lamp');
      final bindingLamp = createLamp(
        uuid: 'node-a',
        nodeAddress: 0x0010,
        elementIndex: 2,
        label: 'Binding Lamp',
        bindState: LampBindState.binding,
      );
      final keyOnlyLamp = createLamp(
        uuid: 'node-a',
        nodeAddress: 0x0010,
        elementIndex: 3,
        label: 'Key Only Lamp',
        module: kMapModuleNoRelay,
      );
      final dndService = createLamp(
        uuid: 'node-a',
        nodeAddress: 0x0010,
        elementIndex: 4,
        deviceType: kDevDoNotDisturb,
        label: 'DND Service',
        module: kMapModuleNoRelay,
      );

      final targets = QuickActionTargets.resolve([readyLamp, bindingLamp, keyOnlyLamp, dndService]);
      expect(targets.totalCount, 1);
      expect(targets.switchTargets, [readyLamp]);
    });

    test('4. Separates lamps/fans into switchTargets and curtains into curtainTargets', () {
      final lamp = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Lamp 1');
      final fan = createLamp(
        uuid: 'node-a',
        nodeAddress: 0x0010,
        elementIndex: 2,
        deviceType: kDevFan,
        hasLevel: true,
        levelSetOk: true,
        label: 'Fan 1',
      );
      final curtain = createLamp(
        uuid: 'node-b',
        nodeAddress: 0x0020,
        elementIndex: 1,
        deviceType: kDevCurtain,
        hasLevel: true,
        levelSetOk: true,
        label: 'Curtain 1',
      );

      final targets = QuickActionTargets.resolve([lamp, fan, curtain]);
      expect(targets.totalCount, 3);
      expect(targets.switchTargets, [lamp, fan]);
      expect(targets.curtainTargets, [curtain]);
    });

    test('5. Curtains without hasLevel or with levelSetOk = false are skipped', () {
      final brokenCurtain1 = createLamp(
        uuid: 'node-a',
        nodeAddress: 0x0010,
        elementIndex: 1,
        deviceType: kDevCurtain,
        hasOnOff: false, // 1.10.0: an OnOff-only curtain is a switch target (K-m16) - this one has neither
        hasLevel: false,
        levelSetOk: false,
        label: 'Broken Curtain 1',
      );
      final brokenCurtain2 = createLamp(
        uuid: 'node-a',
        nodeAddress: 0x0010,
        elementIndex: 2,
        deviceType: kDevCurtain,
        hasLevel: true,
        levelSetOk: false,
        label: 'Broken Curtain 2',
      );
      final goodCurtain = createLamp(
        uuid: 'node-a',
        nodeAddress: 0x0010,
        elementIndex: 3,
        deviceType: kDevCurtain,
        hasLevel: true,
        levelSetOk: true,
        label: 'Good Curtain',
      );

      final targets = QuickActionTargets.resolve([brokenCurtain1, brokenCurtain2, goodCurtain]);
      expect(targets.totalCount, 1);
      expect(targets.curtainTargets, [goodCurtain]);
      expect(targets.switchTargets, isEmpty);
    });

    test('6. Empty state: returns isEmpty = true when no eligible devices exist anywhere', () {
      final targets = QuickActionTargets.resolve([]);
      expect(targets.isEmpty, isTrue);
      expect(targets.isNotEmpty, isFalse);
      expect(targets.totalCount, 0);
    });
  });

  // 1.10.0: Keetronics' bulkMixed -> our bulkOnOff + bulkValues
  group('CommandEngine bulkOnOff + bulkValues execution for All ON / All OFF', () {
    // 1.10.0 (review R-7): "in stable order" left the title - the check is on the set of commands, not their order
    test('All ON: sends onOffSet to lamps/fans and levelSet 32767 (full open) to curtains', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(
          requests: fake,
          now: async.getClock(DateTime(2026, 10, 15)).now,
          tapDebounce: Duration.zero,
        );

        final lamp = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Lamp 1');
        final curtain = createLamp(
          uuid: 'node-a',
          nodeAddress: 0x0010,
          elementIndex: 2,
          deviceType: kDevCurtain,
          hasLevel: true,
          levelSetOk: true,
          label: 'Curtain 1',
        );
        final fan = createLamp(
          uuid: 'node-b',
          nodeAddress: 0x0020,
          elementIndex: 1,
          deviceType: kDevFan,
          hasLevel: true,
          levelSetOk: true,
          label: 'Fan 1',
        );

        engine.setTiles([lamp, curtain, fan]);

        final sentCommands = <String>[];
        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') {
            sentCommands.add('onOffSet ${r.address!.toRadixString(16).padLeft(4, '0')} ${r.onOff! ? 'on' : 'off'}');
            fake.later(const Duration(milliseconds: 50), () => fake.emitOnOff(r.address!, r.onOff!));
          } else if (r.kind == 'levelSet') {
            sentCommands.add('levelSet ${r.address!.toRadixString(16).padLeft(4, '0')} ${r.level}');
            fake.later(const Duration(milliseconds: 50), () => fake.emitLevel(r.address!, r.level!));
          }
        };

        final targets = QuickActionTargets.resolve([lamp, curtain, fan]);
        BulkResult? result;
        bulkBoth(
              engine,
              onOffTargets: [for (final l in targets.switchTargets) (l, true)],
              valueTargets: [for (final c in targets.curtainTargets) (c, kCurtainOpen)],
            )
            .then((r) => result = r);

        async.elapse(const Duration(milliseconds: 500));

        expect(result, isNotNull);
        expect(result!.allOk, isTrue);
        expect(result!.total, 3);

        // Verify sent commands:
        // Lamps and fans get onOffSet on, curtain gets levelSet 32767 (full open).
        // No onOffSet sent to curtain!
        expect(sentCommands.contains('onOffSet 0011 on'), isTrue);
        expect(sentCommands.contains('levelSet 0012 32767'), isTrue);
        expect(sentCommands.contains('onOffSet 0021 on'), isTrue);
        expect(sentCommands.any((c) => c.startsWith('onOffSet 0012')), isFalse);
      });
    });

    test('All OFF: sends onOffSet off to lamps/fans and levelSet -32768 (full close) to curtains', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(
          requests: fake,
          now: async.getClock(DateTime(2026, 10, 15)).now,
          tapDebounce: Duration.zero,
        );

        final lamp = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Lamp 1');
        final curtain = createLamp(
          uuid: 'node-a',
          nodeAddress: 0x0010,
          elementIndex: 2,
          deviceType: kDevCurtain,
          hasLevel: true,
          levelSetOk: true,
          label: 'Curtain 1',
        );

        engine.setTiles([lamp, curtain]);

        final sentCommands = <String>[];
        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') {
            sentCommands.add('onOffSet ${r.address!.toRadixString(16).padLeft(4, '0')} ${r.onOff! ? 'on' : 'off'}');
            fake.later(const Duration(milliseconds: 50), () => fake.emitOnOff(r.address!, r.onOff!));
          } else if (r.kind == 'levelSet') {
            sentCommands.add('levelSet ${r.address!.toRadixString(16).padLeft(4, '0')} ${r.level}');
            fake.later(const Duration(milliseconds: 50), () => fake.emitLevel(r.address!, r.level!));
          }
        };

        final targets = QuickActionTargets.resolve([lamp, curtain]);
        BulkResult? result;
        bulkBoth(
              engine,
              onOffTargets: [for (final l in targets.switchTargets) (l, false)],
              valueTargets: [for (final c in targets.curtainTargets) (c, kCurtainClose)],
            )
            .then((r) => result = r);

        async.elapse(const Duration(milliseconds: 500));

        expect(result, isNotNull);
        expect(result!.allOk, isTrue);
        expect(sentCommands.contains('onOffSet 0011 off'), isTrue);
        expect(sentCommands.contains('levelSet 0012 -32768'), isTrue);
      });
    });

    test('Honest failure reporting: failing curtain command reports error and not allOk', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(
          requests: fake,
          now: async.getClock(DateTime(2026, 10, 15)).now,
          tapDebounce: Duration.zero,
        );

        final lamp = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Living Lamp');
        final curtain = createLamp(
          uuid: 'node-a',
          nodeAddress: 0x0010,
          elementIndex: 2,
          deviceType: kDevCurtain,
          hasLevel: true,
          levelSetOk: true,
          label: 'Living Curtain',
        );

        engine.setTiles([lamp, curtain]);

        // Lamp answers, but curtain does not answer
        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') {
            fake.later(const Duration(milliseconds: 50), () => fake.emitOnOff(r.address!, r.onOff!));
          }
          // curtain levelSet gets silence (no answer)
        };

        final targets = QuickActionTargets.resolve([lamp, curtain]);
        BulkResult? result;
        bulkBoth(
              engine,
              onOffTargets: [for (final l in targets.switchTargets) (l, true)],
              valueTargets: [for (final c in targets.curtainTargets) (c, kCurtainOpen)],
            )
            .then((r) => result = r);

        // Elapse past retries (status wait + retries ~ 4.5 seconds)
        async.elapse(const Duration(seconds: 5));

        expect(result, isNotNull);
        expect(result!.allOk, isFalse);
        expect(result!.count(CommandOutcome.noAnswer), 1);

        final problemText = bulkProblemText(result!, (t) => (t as LampElement).label);
        expect(problemText, contains('No answer: Living Curtain'));
      });
    });
  });

  group('PART 3: Notification text size and empty state', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    setUpAll(loadSegoeUi);
    ReactiveBlePlatform.instance = QuietBlePlatform();
    BleMeshManager();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUp(() => mockPluginChannels(messenger));

    testWidgets('Quick Action notification displays 16px w400 text, Segoe UI, #434242', (tester) async {
      phone(tester);
      final c = await roomController();
      final lamp = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Lamp 1');
      c.setTiles([lamp]);
      c.answerOnOff();

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.text('All ON'));
      await tester.pump(const Duration(milliseconds: 100));

      final toastFinder = find.text('Turning ON all lights');
      expect(toastFinder, findsOneWidget);
      final toastText = tester.widget<Text>(toastFinder);

      expect(toastText.style?.fontSize, 16.0);
      expect(toastText.style?.fontWeight, FontWeight.w400);
      expect(toastText.style?.fontFamily, 'Segoe UI');
      expect(toastText.style?.color, HomeTypography.textColor);
      expect(toastText.maxLines, 2);
      expect(toastText.overflow, TextOverflow.ellipsis);

      await tester.pump(const Duration(seconds: 4));
      await closeApp(tester, c);
    });

    testWidgets('Quick Action notification on narrow 320px screen does not overflow', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final c = await roomController();
      final lamp = createLamp(uuid: 'node-a', nodeAddress: 0x0010, elementIndex: 1, label: 'Lamp 1');
      c.setTiles([lamp]);
      c.answerOnOff();

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.text('All ON'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Turning ON all lights'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pump(const Duration(seconds: 4));
      await closeApp(tester, c);
    });

    testWidgets('Empty state toast: shows "No devices to switch" when no eligible devices anywhere', (tester) async {
      phone(tester);
      final c = await roomController();
      c.setTiles([]); // No devices

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));

      await tester.tap(find.text('All ON'));
      await tester.pump(const Duration(milliseconds: 100));

      final toastFinder = find.text('No devices to switch');
      expect(toastFinder, findsOneWidget);
      final toastText = tester.widget<Text>(toastFinder);

      expect(toastText.style?.fontSize, 16.0);
      expect(toastText.style?.fontWeight, FontWeight.w400);
      expect(toastText.style?.fontFamily, 'Segoe UI');
      expect(toastText.style?.color, HomeTypography.textColor);

      await closeApp(tester, c);
    });
  });
}

