// lumflux_140_review_test.dart - Lumflux Swift 1.4.0 (19-Oct-2026): one test (or more) per finding of the independent
// app review (Tests/build/session_20261018_chain/reports/review_apps_080.md, L-1 .. L-13) - each fails on the code
// before its fix. The file uses nothing the first 1.4.0 build did not have (new enum values by their name, new texts
// by their words), so it was also run once against that code: Tests/build/session_20261018_chain/lumflux/
// lumflux_140_review_before.log (18 of 20 fail, each for its finding; the 2 tests of the fakes pass there too) and
// lumflux_140_review_after.log (all 20 pass on the fixed code), besides the full suite's logs.
//
//   L-1   no room link for a board older than V0.8.0; the room page promises nothing for it
//   L-2   the vendor DP model holds the room group alone (Overwrite / Delete All): a lost status and a move, a group
//         of an earlier installation, a board leaving every room
//   L-3   the Scene Server second and best effort: its 0x05 leaves the room link on, its silence does not stop the
//         vendor model, "Recall for <room>" names the boards without room scenes
//   L-4   no scene and no service in All ON / OFF (Favorites too), Room ON / OFF and the All ON / OFF scenes
//   L-5   the board size from IDENTIFY {0, 0} (a chain module without any relay in the program counts)
//   L-6   a scene is not room-wide (C-80.5)
//   L-7   the fakes: ESP-IDF's 3 subscription slots, the firmware's room group, the identify answers
//   L-8   identify: a board older than V0.8.0 is answered at once; a module out of range is refused
//   L-9   the radar keeps the first ten boards in their slots when the 11th comes
//   L-11  iOS: "set up from an Android phone"
//   L-13  identify: the status LED blinks fast, the backlight wakes up (no "full for 6 s")
// L-10 (a late status filed by the next message's type) needs no change of its own: the vendor model no longer
// depends on what the library recorded (L-2), and a Scene Server group the library recorded wrongly is deleted again
// at the next run. L-12 (a room recall also reaches non-member boards of the room) is left as the review rates it
// (low): see APP_CHANGES_V1.4.0_Lumflux.txt.

import 'dart:async';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/kipl_identify.dart';
import 'package:ble_mesh_app/mesh/mesh_scene_service.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/identify_action.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:ble_mesh_app/views/rooms/room_detail_screen.dart';
import 'package:ble_mesh_app/views/scanning/ble_scan_provision_screen.dart';
import 'package:ble_mesh_app/views/scanning/radar_layout.dart';
import 'package:ble_mesh_app/views/scenes/mesh_scene_widgets.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show appOf, closeApp, phone;
import 'lumflux_140_support.dart';
import 'review_lumflux_121_test.dart' show ControllerHarness, answers, mockPluginChannels;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // ===============================================================================================
  group('L-1 the room link only for boards with V0.8.0', () {
    test('a V0.7.0 board in a room gets no subscription at all (neither the vendor model nor the Scene Server) and '
        'says it needs V0.8.0', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kC, kUC, [(kDevSwitch, 1, 0)], moduleBits: false)]);
        j.want(kC, 0xC000);
        final status = j.run(kC);
        expect(j.fake.texts(), isEmpty, reason: 'it works exactly as with 1.3.0');
        expect(status.text, 'Room link: needs panel firmware V0.8.0');
        expect(status.isOn, isFalse);
        expect(j.node(kC).groupsOf(0, kSigSceneServer), isEmpty, reason: 'no Scene Server slot taken from the Input Node');
      });
    });

    testWidgets('the room page and Home: a V0.7.0 board is not counted as linked, and no keys are promised across the '
        'boards for it', (tester) async {
      phone(tester);
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      await c.addBoard(v080Board(kC, kUC, [(kDevSwitch, 1, 0)], moduleBits: false), 'Hall');
      await c.assignBoardToRoom(kA, kLiving);
      await c.assignBoardToRoom(kC, kLiving);
      await settle(tester);
      expect(c.roomLinkStatusOf(kC).text, 'Room link: needs panel firmware V0.8.0');
      c.setTiles([tile(kA, kUA, 1, module: 0), tile(kC, kUC, 1)]);
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: c.rooms.firstWhere((r) => r.id == kLiving))));
      await tester.pump();
      final line = tester.widget<Text>(find.byKey(const ValueKey('room-summary-link'))).data!;
      expect(line, isNot(contains('their keys work across the boards')));
      expect(line, 'Room link on for 1 of 2 boards (group 0xC000) - Hall needs panel firmware V0.8.0: its keys and '
          'devices work on that board only.');

      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 400));
      // 1.10.0: Keetronics' Home has no summary row - the selected tab opens the room page, which says it
      expect(c.roomLinkSummaryOf(kLiving).short, 'room link 1 of 2');
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(RoomDetailScreen), findsOneWidget);
      expect(find.text('2 boards · 2 devices'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('room-summary-link'))).data, line);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('L-2 the vendor DP model holds nothing but the room group', () {
    test('a lost status, then a move: the firmware\'s room group (its first slot) is the new room\'s', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        // the message reaches the board, its status is lost and the link drops (review L-2's scenario)
        j.fake.loseSubscriptionStatus = (op, element, model, group) {
          if (model != kVendor || group != 0xC000 || op == 'delete') return false;
          j.fake.linkUp = false;
          return true;
        };
        expect(j.run(kA).isOn, isFalse);
        expect(j.node(kA).firmwareRoomGroup, 0xC000, reason: 'the board did take it');
        // the user moves the board before the next connect
        j.fake
          ..loseSubscriptionStatus = null
          ..linkUp = true;
        j.want(kA, 0xC001);
        final status = j.run(kA);
        expect(j.node(kA).firmwareRoomGroup, 0xC001, reason: 'the board is in the new room, as the app says');
        expect(j.node(kA).groupsOf(0, kVendor), [0xC001]);
        expect(status.text, 'Room link: on (group 0xC001)');
      });
    });

    test('a group of an earlier installation on the vendor model (not a room group of this phone) does not stay '
        'first', () {
      fakeAsync((async) {
        final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)])..subscribe(0, kVendor, 0xC009);
        final j = LinkJob(async, [node]);
        j.want(kA, 0xC000);
        expect(j.run(kA).isOn, isTrue);
        expect(node.firmwareRoomGroup, 0xC000);
        expect(node.groupsOf(0, kVendor), [0xC000]);
      });
    });

    test('leaving every room after a lost status: the vendor model is emptied - the board leaves the old room', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        j.fake.loseSubscriptionStatus = (op, element, model, group) {
          if (model != kVendor || group != 0xC000) return false;
          j.fake.linkUp = false;
          return true;
        };
        j.run(kA);
        j.fake
          ..loseSubscriptionStatus = null
          ..linkUp = true;
        j.want(kA, null); // Favorites (its room deleted, or moved there)
        expect(j.run(kA).phase.name, 'off');
        expect(j.node(kA).firmwareRoomGroup, isNull, reason: 'no room link left on the board');
      });
    });
  });

  // ===============================================================================================
  group('L-3 the Scene Server: second, best effort, shown on its own', () {
    test('its 3 slots hold Input Node groups (0x05): the room link is still on - the vendor model has the group', () {
      fakeAsync((async) {
        final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0)])
          ..subscribe(0, kSigSceneServer, 0xC005)
          ..subscribe(0, kSigSceneServer, 0xC006)
          ..subscribe(0, kSigSceneServer, 0xC007);
        final j = LinkJob(async, [node]);
        j.want(kA, 0xC000);
        final status = j.run(kA);
        expect(status.text, 'Room link: on (group 0xC000)');
        expect(status.isOn, isTrue);
        expect(node.firmwareRoomGroup, 0xC000);
        expect(node.groupsOf(0, kSigSceneServer), [0xC005, 0xC006, 0xC007], reason: 'the Input Node groups stay');
      });
    });

    test('a move whose Scene Server Delete gets no answer: the vendor model is in the new room all the same', () {
      fakeAsync((async) {
        final j = LinkJob(async, [v080Board(kA, kUA, [(kDevSwitch, 1, 0)])]);
        j.want(kA, 0xC000);
        expect(j.run(kA).isOn, isTrue);
        j.fake.script('unsubscribe 0010 1203 - c000', [null, null, null]);
        j.want(kA, 0xC001);
        final status = j.run(kA);
        expect(j.node(kA).firmwareRoomGroup, 0xC001, reason: 'not "no group at all until the next connect"');
        expect(status.text, 'Room link: on (group 0xC001)');
      });
    });

    testWidgets('"Recall for <room>" names the member board whose Scene Server does not hold the room group',
        (tester) async {
      phone(tester);
      final c = await roomController();
      final a = v080Board(kA, kUA, [(kDevSwitch, 1, 0)])
        ..subscribe(0, kSigSceneServer, 0xC005)
        ..subscribe(0, kSigSceneServer, 0xC006)
        ..subscribe(0, kSigSceneServer, 0xC007);
      await c.addBoard(a, 'Living left');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      c.sceneOverride = MeshSceneService(
        ops: MeshSceneOps(c.fake),
        repository: c.meshScenes,
        nodeOf: (_) async => null,
        applyStates: (_) async => null,
      );
      final scene = MeshSceneModel(id: 'mesh_evening', number: 0x0012, name: 'Evening', members: [SceneNode(nodeId: kA)]);
      await c.meshScenes.save(scene);
      await tester.pumpWidget(appOf(c, Scaffold(body: MeshSceneCard(scene: scene))));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // the menu opens
      await tester.tap(find.text('Recall for Living'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('"Evening" sent to every board of Living.'), findsNothing);
      expect(find.text('"Evening" sent to Living - Living left does not get it (room scenes are not on that board).'),
          findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('L-4 All ON / OFF and Room ON / OFF switch loads only', () {
    List<LampElement> mixed(String uuid, int unicast) => [
          tile(uuid, unicast, 1, label: 'Lamp 1'),
          tile(uuid, unicast, 2, type: kDevDoNotDisturb, number: 1, module: kMapModuleNoRelay),
          tile(uuid, unicast, 3, type: kDevMakeMyRoom, number: 1, module: kMapModuleNoRelay),
          tile(uuid, unicast, 4, type: kDevLaundry, number: 1, module: kMapModuleNoRelay),
          tile(uuid, unicast, 5, type: kDevScene, number: 1, module: kMapModuleNoRelay),
          tile(uuid, unicast, 6, type: kDevScene, number: 2),
          tile(uuid, unicast, 7, type: kDevFan, number: 1),
        ];

    testWidgets('no DND, MMR, laundry or scene in All ON (Favorites and a room tab) and Room ON - a change from 1.3.0',
        (tester) async {
      final c = await roomController();
      c.provisionedNodes = [ProvisionedMeshNode(kA)];
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      c.setTiles(mixed(kA, kUA));
      c.answerOnOff();
      expect([for (final t in c.switchableLamps) t.elementAddress], [0x11, 0x17], reason: 'the lamp and the fan');
      unawaited(c.setRoomLamps(null, true)); // Favorites: every board
      unawaited(c.setRoomLamps(kLiving, true)); // the room tab
      await tester.pump(const Duration(seconds: 5));
      expect(c.bulkCalls, hasLength(2));
      for (final call in c.bulkCalls) {
        expect([for (final p in call) p.$1.elementAddress], [0x11, 0x17]);
      }
      expect([for (final p in c.roomOnOffPairs(kLiving, false)) p.$1.elementAddress], [0x11, 0x17]);
      await closeApp(tester, c, wait: const Duration(seconds: 1));
    });

    test('the All ON / All OFF scenes: the same loads', () {
      final tiles = [for (final t in mixed(kA, kUA)) SceneTile(nodeUuid: kA, tile: t, label: t.label)];
      expect([for (final p in SceneTargets.all(tiles, true).targets) p.$1.tile.elementAddress], [0x11, 0x17]);
    });
  });

  // ===============================================================================================
  group('L-5 the board size from the chain', () {
    testWidgets('a V0.8.0 board says after a connect that its chain has 3 modules, though the program drives only '
        'modules 0 and 1: a 6M, not a 4M', (tester) async {
      phone(tester);
      final c = await roomController();
      final node = v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 1)], chain: 3);
      await c.addBoard(node, 'Living left');
      c.session.onConfigured!(kA, configured(kA, kUA));
      await settle(tester, seconds: 8);
      expect(c.fake.texts({'vendor'}), contains('vendor 0010 cc'));
      expect(c.fake.requests.where((r) => r.kind == 'vendor').last.params, [0, 0], reason: 'nothing blinks');
      c.setTiles([tile(kA, kUA, 1, module: 0), tile(kA, kUA, 2, module: 1)]);
      // 1.7.0: the size shows on V2's Home card ("<room> · 6M | ...")
      expect(c.boardSizeOf(kA), '6M');
      expect(c.boardModulesOf(kA), 3);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('L-6 a scene is not room-wide', () {
    test('C-80.5: room-wide are the services; a scene 0x81 is each board\'s own', () {
      expect(isRoomWideDeviceType(kDevScene), isFalse);
      for (final service in [0x03, kDevDoNotDisturb, kDevMakeMyRoom, kDevLaundry]) {
        expect(isRoomWideDeviceType(service), isTrue, reason: 'service 0x${service.toRadixString(16)}');
      }
      expect(isRoomWideDeviceType(kDevSwitch), isFalse);
      // still: no relay on any master, so not key-only, and shown per board under "Scenes and services"
      final scene = tile(kB, kUB, 2, type: kDevScene, number: 1, module: kMapModuleNoRelay);
      expect(scene.keyOnly, isFalse);
      expect([for (final g in groupTilesByModule([tile(kB, kUB, 1, module: 0), scene])) g.title],
          ['Board 1 (master)', 'Scenes and services']);
    });
  });

  // ===============================================================================================
  group('L-7 the fakes behave like the firmware', () {
    test('ESP-IDF\'s 3 slots per model: Add into the first free slot, 0x05 when none is free, Delete zeroes its slot, '
        'Overwrite = [g] in slot 0, Delete All = empty; the firmware\'s room group is the first in-range slot', () {
      final n = v080Board(kA, kUA, [(kDevSwitch, 1, 0)]);
      expect(n.nodeSubscription('add', 0, kVendor, 0xC001), kStatusSuccess);
      expect(n.nodeSubscription('add', 0, kVendor, 0xC002), kStatusSuccess);
      expect(n.nodeSubscription('add', 0, kVendor, 0xC001), kStatusSuccess, reason: 'already there: no change');
      expect(n.nodeSubscription('add', 0, kVendor, 0xC003), kStatusSuccess);
      expect(n.nodeSubscription('add', 0, kVendor, 0xC004), kStatusInsufficientResources);
      expect(n.slotsOf(0, kVendor), [0xC001, 0xC002, 0xC003]);
      expect(n.nodeSubscription('delete', 0, kVendor, 0xC001), kStatusSuccess);
      expect(n.slotsOf(0, kVendor), [0, 0xC002, 0xC003]);
      expect(n.firmwareRoomGroup, 0xC002, reason: 'the first slot holding a group');
      expect(n.nodeSubscription('add', 0, kVendor, 0xC009), kStatusSuccess);
      expect(n.slotsOf(0, kVendor), [0xC009, 0xC002, 0xC003], reason: 'the first free slot');
      expect(n.firmwareRoomGroup, 0xC009);
      expect(n.nodeSubscription('overwrite', 0, kVendor, 0xC00A), kStatusSuccess);
      expect(n.slotsOf(0, kVendor), [0xC00A, 0, 0]);
      expect(n.nodeSubscription('deleteAll', 0, kVendor, 0), kStatusSuccess);
      expect(n.slotsOf(0, kVendor), [0, 0, 0]);
      expect(n.firmwareRoomGroup, isNull);
    });

    test('a lost status: the node acted, the phone\'s database knows nothing; IDENTIFY: module 0 = the chain\'s '
        'modules, one module 1 (or 0 when it is not in the chain), a V0.7.0 board nothing', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final n = v080Board(kA, kUA, [(kDevSwitch, 1, 0)], chain: 2);
        fake.addNode(n);
        fake.loseSubscriptionStatus = (op, element, model, group) => true;
        int? status = -1;
        fake.subscriptionAdd(kUA, kUA, kVendor, 0xC000, const Duration(seconds: 4)).then((v) => status = v);
        async.elapse(const Duration(seconds: 5));
        expect(status, isNull);
        expect(n.groupsOf(0, kVendor), [0xC000]);
        expect(n.subscriptions[0]?[kVendor] ?? const [], isEmpty);
        expect(n.identifyAnswer([6, 0]), [6, 0, 2]);
        expect(n.identifyAnswer([6, 2]), [6, 2, 1]);
        expect(n.identifyAnswer([6, 3]), [6, 3, 0]);
        expect(v080Board(kC, kUC, [(kDevSwitch, 1, 0)], moduleBits: false).identifyAnswer([6, 0]), isNull);
      });
    });
  });

  // ===============================================================================================
  group('L-8 identify', () {
    test('a module out of range is refused, nothing sent (it was clamped: module 9 blinked module 7)', () {
      expect(() => identifyParams(kIdentifySeconds, 9), throwsRangeError);
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed)..addNode(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]));
        IdentifyResult? r;
        identifyKiplBoard(fake, kUA, module: 9).then((v) => r = v);
        async.elapse(const Duration(seconds: 10));
        expect(r!.outcome.name, 'notSupported');
        expect(fake.requests, isEmpty);
      });
    });

    testWidgets('a board whose MAP says V0.7.0: "needs V0.8.0" at once - no 2 x 3 s without an answer', (tester) async {
      final c = await roomController();
      await c.addBoard(v080Board(kC, kUC, [(kDevSwitch, 1, 0)], moduleBits: false), 'Hall');
      IdentifyResult? r;
      unawaited(c.identifyBoard(kC).then((v) => r = v));
      await tester.pump(const Duration(milliseconds: 100));
      expect(r, isNotNull, reason: 'answered at once');
      expect(r!.outcome.name, 'needsFirmware');
      expect(c.fake.texts({'vendor'}), isEmpty);
      await closeApp(tester, c, wait: const Duration(seconds: 7));
    });
  });

  // ===============================================================================================
  group('L-9 the radar', () {
    test('the 11th board leaves the first ten in their slots', () {
      for (final diameter in [240.0, 304.0, 360.0]) {
        final ten = radarSlots(10, diameter);
        final eleven = radarSlots(11, diameter);
        for (var i = 0; i < 10; i++) {
          expect(eleven[i]?.box, ten[i]!.box, reason: 'board $i on $diameter');
        }
      }
    });

    testWidgets('on screen: the first ten labels do not move when four more boards are heard', (tester) async {
      tester.view.physicalSize = const Size(1080, 1900); // a small phone: 393 x 691 dp
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await tester.pumpWidget(appOf(h.c, const BleScanProvisionScreen(roomId: kFav)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      String id(int i) => 'A1:B2:C3:00:01:${(0x10 + i).toRadixString(16).toUpperCase().padLeft(2, '0')}';
      void hear(int i) => h.scan!.add(DiscoveredDevice(
            id: id(i),
            name: 'KIPL-2M-0001${(0x10 + i).toRadixString(16).toUpperCase()}',
            serviceData: const {},
            manufacturerData: Uint8List(0),
            rssi: -60,
            serviceUuids: [Uuid.parse('1827')],
          ));
      for (var i = 0; i < 10; i++) {
        hear(i);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final before = [for (var i = 0; i < 10; i++) tester.getRect(find.byKey(ValueKey('radar-board-${id(i)}')))];
      for (var i = 10; i < 14; i++) {
        hear(i);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 10; i++) {
        expect(tester.getRect(find.byKey(ValueKey('radar-board-${id(i)}'))), before[i], reason: 'board $i');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      h.c.dispose();
      await tester.pump();
    });
  });

  // ===============================================================================================
  group('L-11 iOS', () {
    testWidgets('the board page, the room page and Home say the room link is set up from an Android phone',
        (tester) async {
      phone(tester);
      final c = await roomController(supported: false);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      await c.assignBoardToRoom(kA, kLiving);
      await settle(tester);
      expect(c.sent(), isEmpty);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump();
      expect(find.text('Room link: set up from an Android phone'), findsOneWidget);
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: c.rooms.firstWhere((r) => r.id == kLiving))));
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const ValueKey('room-summary-link'))).data,
          'The room link is set up from an Android phone.');
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 400));
      // 1.10.0: Keetronics' Home has no summary row - the selected tab opens the room page, which says it
      expect(c.roomLinkSummaryOf(kLiving).short, 'room link from an Android phone');
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(RoomDetailScreen), findsOneWidget);
      expect(find.text('1 board · 1 device'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('room-summary-link'))).data,
          'The room link is set up from an Android phone.');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('L-13 the identify texts', () {
    testWidgets('the status LED blinks fast, the backlight wakes up - nothing "at full for 6 s"', (tester) async {
      phone(tester);
      final semantics = tester.ensureSemantics();
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      c.setTiles([tile(kA, kUA, 1, module: 0)]);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await tester.pump();
      expect(tester.getSemantics(find.byKey(const ValueKey('identify-$kA-0'))).tooltip,
          'Identify Living left: its status LED blinks fast for 6 s and its backlight wakes up');
      semantics.dispose();
      expect(
          identifyResultText(const IdentifyResult(IdentifyOutcome.ok, status: KiplIdentifyStatus(6, 0, 1)), 'Hall'),
          'Hall: its status LED blinks fast for 6 s.');
      expect(
          identifyResultText(const IdentifyResult(IdentifyOutcome.ok, status: KiplIdentifyStatus(6, 0, 3)), 'Hall'),
          'Hall: the status LEDs of its 3 modules blink fast for 6 s.');
      await closeApp(tester, c);
    });
  });
}
