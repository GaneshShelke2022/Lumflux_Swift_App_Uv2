// lumflux_1100_logic_test.dart - Lumflux Swift 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 merged): the logic of the
// Quick Actions and the board bar on OUR rules (CONTRACT_1100 D2 / D3 / D11; impl/L.md L-1 .. L-10).
//
// Keetronics' features kept: All ON / All OFF are global and move the curtains too, the board bar opens / closes the
// board's curtains (a curtain-only board has it). Our rules kept: the key-only / owner rules (L-93.3, L180-2, L-6), the
// 1.9.0 bulk path (bulk waits, the app told after the job is queued), one toast per action.

import 'dart:async';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/controllers/quick_action_targets.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/board_on_off_bar.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show BleMeshManager, ProvisionedMeshNode;

import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show addRoom, appOf, closeApp, phone;
import 'lumflux_140_support.dart';
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;
import 'segoe_font.dart';

const String kGuest = 'room_g1';
const String kD = '00000000-0000-1000-8000-0000000000d4'; // a board in no room (commissioning)
const int kUD = 0x0040;

/// A curtain tile with Open / Stop / Close (a Level; its node accepts Level Set unless [levelSet] is false).
LampElement curtainTile(String uuid, int unicast, int element, {int? number, int? module, bool levelSet = true}) =>
    tile(uuid, unicast, element, type: kDevCurtain, number: number, module: module)
      ..hasLevel = true
      ..levelSetOk = levelSet
      ..levelMax = 2;

/// Every Set is answered with its target after [after].
void answerAll(RoomTestController c, {Duration after = const Duration(milliseconds: 100)}) {
  c.fake.onRequest = (r) {
    if (r.kind == 'onOffSet') c.fake.later(after, () => c.fake.emitOnOff(r.address!, r.onOff!));
    if (r.kind == 'levelSet') c.fake.later(after, () => c.fake.emitLevel(r.address!, r.level!));
  };
}

/// Guest 101: board A (Lamp 1-2, key-only Lamp 9 and Curtain 1, its own Curtain 2), board B (Lamp 9 and Curtain 1 - the
/// relays), board C (only a key-only Lamp 9, like a KTH); board D in no room (a key-only Lamp 9 - no owner known, and
/// a curtain).
Future<RoomTestController> guestRoom() async {
  final c = await roomController();
  await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0), (kDevSwitch, 9, kMapModuleNoRelay),
    (kDevCurtain, 1, kMapModuleNoRelay), (kDevCurtain, 2, 0)]), 'Living left');
  await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 9, 0), (kDevCurtain, 1, 0)]), 'Living right');
  await c.addBoard(v080Board(kC, kUC, [(kDevSwitch, 9, kMapModuleNoRelay)]), 'Hall');
  await c.addBoard(v080Board(kD, kUD, [(kDevSwitch, 9, kMapModuleNoRelay), (kDevCurtain, 3, 0)]), 'Spare');
  await addRoom(c, kGuest, 'Guest 101', boards: [kA, kB, kC]);
  c.setTiles([
    tile(kA, kUA, 1, module: 0, on: false),
    tile(kA, kUA, 2, module: 0, on: false),
    tile(kA, kUA, 3, number: 9, module: kMapModuleNoRelay, on: false),
    curtainTile(kA, kUA, 4, number: 1, module: kMapModuleNoRelay),
    curtainTile(kA, kUA, 5, number: 2, module: 0),
    tile(kB, kUB, 1, number: 9, module: 0, on: false),
    curtainTile(kB, kUB, 2, number: 1, module: 0),
    tile(kC, kUC, 1, number: 9, module: kMapModuleNoRelay, on: false),
    tile(kD, kUD, 1, number: 9, module: kMapModuleNoRelay, on: false),
    curtainTile(kD, kUD, 2, number: 3, module: 0),
  ]);
  return c;
}

List<String> addrs(Iterable<LampElement> tiles) => [for (final t in tiles) h4(t.elementAddress)];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(loadSegoeUi);
  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });
  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // =============================================================================================================
  group('1.10.0 L-1 QuickActionTargets: our key-only rule (B2 / OF-2 / K-M5)', () {
    test('with the owner lookup a key-only tile is left out only when its owner is known; without it, every one', () {
      final lamp = tile(kA, kUA, 1, module: 0);
      final mirror = tile(kA, kUA, 2, number: 9, module: kMapModuleNoRelay);
      final orphan = tile(kD, kUD, 1, number: 9, module: kMapModuleNoRelay);
      final owner = tile(kB, kUB, 1, number: 9, module: 0);
      final all = [lamp, mirror, orphan, owner];
      final withOwners = QuickActionTargets.resolve(all, ownerOf: (t) => identical(t, mirror) ? owner : null);
      expect(addrs(withOwners.switchTargets), addrs([lamp, owner, orphan]), reason: 'the orphan is switched (L-93.3)');
      expect(withOwners.switchTargets.contains(mirror), isFalse, reason: 'its owner is in the list');
      expect(QuickActionTargets.resolve(all).switchTargets, [lamp, owner], reason: 'a pure caller: no key-only tile');
    });
  });

  // =============================================================================================================
  group('1.10.0 L-2 curtains: with a Level they move, without one they switch (B9 / K-m16)', () {
    test('an OnOff-only curtain is a switch target; a curtain whose node refuses Level Set is in neither list', () {
      final onOffCurtain = tile(kA, kUA, 1, type: kDevCurtain, number: 1)..hasOnOff = true;
      final moving = curtainTile(kA, kUA, 2, number: 2);
      final refusing = curtainTile(kA, kUA, 3, number: 3, levelSet: false);
      expect(onOffCurtain.hasSwitch, isTrue, reason: 'the fixture: no Level, a switch (OnOff 1 = open, C-7)');
      final t = QuickActionTargets.resolve([onOffCurtain, moving, refusing]);
      expect(t.switchTargets, [onOffCurtain]);
      expect(t.curtainTargets, [moving]);
    });
  });

  // =============================================================================================================
  group('1.10.0 L-3 All ON / All OFF send OUR switch targets (B2 / OF-2)', () {
    testWidgets('quickActionTargets\' switches are switchableLamps: lamp 9 once at its owner, the orphan of the board '
        'in no room at its own element; All ON sends exactly those and the curtains', (tester) async {
      final c = await guestRoom();
      answerAll(c);
      final t = c.quickActionTargets;
      expect(t.switchTargets.toSet(), c.switchableLamps.toSet());
      expect(addrs(t.switchTargets), [h4(kUA + 1), h4(kUA + 2), h4(kUB + 1), h4(kUD + 1)]);
      expect(addrs(t.curtainTargets), [h4(kUA + 5), h4(kUB + 2), h4(kUD + 2)],
          reason: 'A\'s key-only Curtain 1 is moved at its owner B (in the list)');
      unawaited(c.setAllLamps(true));
      await tester.pump(const Duration(milliseconds: 10));
      expect(tileAt(c, kUD + 1).pendingOnOff, isTrue, reason: 'the orphan is an entry of the bulk (recheck-lumflux-1)');
      await settle(tester, seconds: 2);
      expect(c.fake.texts({'onOffSet'}).toSet(),
          {for (final e in [kUA + 1, kUA + 2, kUB + 1, kUD + 1]) 'onOffSet ${h4(e)} on'});
      expect(c.fake.texts({'levelSet'}).toSet(),
          {for (final e in [kUA + 5, kUB + 2, kUD + 2]) 'levelSet ${h4(e)} ${curtainLevel(kCurtainOpen)}'});
      expect(c.fake.texts({'onOffSet', 'levelSet'}).any((s) => s.contains(h4(kUA + 3)) || s.contains(h4(kUC + 1))),
          isFalse, reason: 'no key-only element whose owner is known');
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });
  });

  // =============================================================================================================
  group('1.10.0 L-4 the curtains of All ON are BULK jobs (B4 / B9 / L190-13)', () {
    testWidgets('a curtain whose board answers 1.5 s after the Set: ok, ONE Level Set, no toast (a tap job waits 1.2 s '
        'and sends it again)', (tester) async {
      final c = await roomController();
      c.setTiles([tile(kA, kUA, 1, module: 0, on: false), curtainTile(kA, kUA, 2, number: 1, module: 0)]);
      answerAll(c, after: const Duration(milliseconds: 1500));
      final toasts = <String>[];
      BulkResult? result;
      unawaited(c.setAllLamps(true, onErrorToast: toasts.add).then((r) => result = r));
      await settle(tester, seconds: 3);
      expect(result, isNotNull);
      expect(result!.allOk, isTrue);
      expect(c.fake.texts({'levelSet'}), ['levelSet ${h4(kUA + 2)} ${curtainLevel(kCurtainOpen)}']);
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUA + 1)} on']);
      final sent = c.fake.texts({'onOffSet', 'levelSet'});
      expect(sent.first.startsWith('onOffSet'), isTrue, reason: 'the OnOff jobs are queued first');
      expect(toasts, isEmpty);
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });
  });

  // =============================================================================================================
  group('1.10.0 L-5 ONE toast per action (D3)', () {
    testWidgets('All OFF where a lamp and a curtain do not answer: exactly one toast naming both', (tester) async {
      final c = await roomController();
      c.setTiles([
        tile(kA, kUA, 1, module: 0, on: true, label: 'Lamp 1'),
        curtainTile(kA, kUA, 2, number: 1, module: 0), // 'Curtain 1'
      ]);
      c.fake.onRequest = (_) {}; // nothing answers
      final toasts = <String>[];
      unawaited(c.setAllLamps(false, onErrorToast: toasts.add));
      await settle(tester, seconds: 6);
      expect(toasts, ['No answer: Lamp 1, Curtain 1.']);
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });
  });

  // =============================================================================================================
  group('1.10.0 L-6 the board bar on OUR targets with Keetronics\' curtains (B3 / OF-1 / K-M5 / D3)', () {
    testWidgets('board A\'s ON: its lamps, lamp 9 at its owner B once, its own curtain and the key-only curtain at its '
        'owner; a board of key-only loads only (a KTH) and a curtain-only board keep the bar', (tester) async {
      final c = await guestRoom();
      answerAll(c);
      expect(addrs([for (final (t, _) in c.boardSwitchPairs(kA, true)) t]), [h4(kUA + 1), h4(kUA + 2), h4(kUB + 1)]);
      expect(addrs(c.boardCurtains(kA)), [h4(kUB + 2), h4(kUA + 5)]);
      expect(hasBoardOnOffBar(c, kC), isTrue, reason: 'L180-2: the KTH-like board keeps its bar');
      expect(addrs([for (final (t, _) in boardOnOffTargets(c, kC, true)) t]), [h4(kUB + 1)]);
      c.setTiles([...c.lamps.where((l) => l.nodeUuid != kD), curtainTile(kD, kUD, 2, number: 3, module: 0)]);
      expect(hasBoardOnOffBar(c, kD), isTrue, reason: 'Keetronics 1.7.0+9: a curtain-only board has the bar');

      final toasts = <String>[];
      unawaited(c.setBoardLamps(kA, true, onErrorToast: toasts.add));
      await settle(tester, seconds: 2);
      // (nodes are served in turn: A, B, A)
      expect(c.fake.texts({'onOffSet'}).toSet(), {for (final e in [kUA + 1, kUA + 2, kUB + 1]) 'onOffSet ${h4(e)} on'});
      expect(c.fake.texts({'onOffSet'}), hasLength(3), reason: 'lamp 9 once, at its owner');
      expect(c.fake.texts({'levelSet'}).toSet(),
          {for (final e in [kUB + 2, kUA + 5]) 'levelSet ${h4(e)} ${curtainLevel(kCurtainOpen)}'});
      expect(c.fake.texts({'levelSet'}), hasLength(2), reason: 'each curtain once');
      expect(toasts, isEmpty);
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    testWidgets('the bar\'s OFF on the board page sends the switches and closes the curtains through ONE bulk', (tester) async {
      phone(tester);
      final c = await guestRoom();
      answerAll(c);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump(const Duration(milliseconds: 900));
      final before = c.bulkCalls.length;
      await tester.tap(find.byKey(const ValueKey('board-off')));
      await settle(tester, seconds: 2);
      expect(c.bulkCalls.length - before, 1, reason: 'one bulk of the switches');
      expect(addrs([for (final (t, _) in c.bulkCalls.last) t]), [h4(kUA + 1), h4(kUA + 2), h4(kUB + 1)]);
      expect(c.fake.texts({'levelSet'}).toSet(),
          {for (final e in [kUB + 2, kUA + 5]) 'levelSet ${h4(e)} ${curtainLevel(kCurtainClose)}'});
      await closeApp(tester, c);
    });
  });

  // =============================================================================================================
  group('1.10.0 L-7 CommandEngine.bulkValues on our bulk path (B5 / OF-7 / K-m10)', () {
    test('the app is told with the element busy; bulk waits (2 x 2 s); a node that refuses Level Set gets nothing', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 30)).now);
        final curtain = curtainTile(kA, kUA, 1, number: 1, module: 0);
        final refusing = curtainTile(kA, kUA, 2, number: 2, module: 0, levelSet: false);
        engine.setTiles([curtain, refusing]);
        final told = <(bool, Duration)>[];
        engine.onTileChanged = (t) {
          if (t.pendingValue != null) told.add((engine.isBusy(t.elementAddress), engine.idleFor()));
        };
        BulkResult? result;
        engine.bulkValues([(curtain, kCurtainOpen), (refusing, kCurtainOpen)]).then((r) => result = r);
        expect(told, [(true, Duration.zero)], reason: 'recheck-lumflux-1: told once the job is queued');
        expect(curtain.pendingValue, kCurtainOpen);
        async.elapse(const Duration(seconds: 3));
        expect(result, isNull, reason: 'a bulk attempt waits 2 s (a tap 1.2 s: done by 2.4 s)');
        async.elapse(const Duration(seconds: 2));
        expect(result, isNotNull);
        expect(result!.count(CommandOutcome.noAnswer), 1);
        expect(result!.count(CommandOutcome.refused), 1);
        expect(fake.texts({'levelSet'}), List.filled(2, 'levelSet ${h4(kUA + 1)} ${curtainLevel(kCurtainOpen)}'));
        engine.dispose();
      });
    });
  });

  // =============================================================================================================
  group('1.10.0 L-8 Party with an empty scene: the lights only (D2 / K-m3)', () {
    testWidgets('an empty Party scene switches every switchable load on and leaves the curtains alone', (tester) async {
      final c = await guestRoom();
      answerAll(c);
      expect(c.sceneRepository.getSceneById(SceneModel.idPartyMode)?.lampCount ?? 0, 0, reason: 'the fixture');
      unawaited(c.setPartyMode());
      await settle(tester, seconds: 2);
      expect(c.fake.texts({'onOffSet'}).toSet(),
          {for (final e in [kUA + 1, kUA + 2, kUB + 1, kUD + 1]) 'onOffSet ${h4(e)} on'});
      expect(c.fake.texts({'levelSet'}), isEmpty, reason: 'no curtain opens for a party');
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });
  });

  // =============================================================================================================
  group('1.10.0 L-9 Night is global: no "nothing in this room" outcome (D2 / K-M6)', () {
    testWidgets('the outcomes are ran / notSetUp; a Night scene of a board in no room runs', (tester) async {
      expect(NightModeOutcome.values, [NightModeOutcome.ran, NightModeOutcome.notSetUp]);
      final c = await guestRoom();
      answerAll(c);
      expect(c.nightModeReadiness(), NightModeOutcome.notSetUp);
      final night = c.sceneRepository.getSceneById(SceneModel.idNightMode)!.clone()
        ..nodes = [
          SceneNode(nodeId: kD, lamps: [SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 9)]),
        ];
      await c.sceneRepository.saveScene(night);
      expect(c.nightModeReadiness(), NightModeOutcome.ran);
      NightModeOutcome? outcome;
      unawaited(c.setNightMode().then((o) => outcome = o));
      await settle(tester, seconds: 2);
      expect(outcome, NightModeOutcome.ran);
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUD + 1)} on']);
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });
  });

  // =============================================================================================================
  group('1.10.0 L-10 the board bar\'s TalkBack names the curtains (B10 / K-m3)', () {
    testWidgets('lamps only, lamps and curtains, curtains only', (tester) async {
      phone(tester);
      final c = await guestRoom();
      c.setTiles([...c.lamps.where((l) => l.nodeUuid != kD), curtainTile(kD, kUD, 2, number: 3, module: 0)]);
      expect(boardOnOffSemantics(c, kC, true), 'Switch every light and appliance of this board on');
      expect(boardOnOffSemantics(c, kA, false), 'Switch every light and appliance of this board off and close its curtains');
      expect(boardOnOffSemantics(c, kD, true), 'Open every curtain of this board');
      expect(boardOnOffSemantics(c, kD, false), 'Close every curtain of this board');
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.bySemanticsLabel('Switch every light and appliance of this board on and open its curtains'),
          findsOneWidget);
      semantics.dispose();
      await closeApp(tester, c);
    });
  });
}

/// The tile of element [address].
LampElement tileAt(MeshController c, int address) => c.lamps.firstWhere((l) => l.elementAddress == address);
