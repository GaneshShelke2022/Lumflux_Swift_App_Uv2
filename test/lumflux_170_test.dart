// lumflux_170_test.dart - Lumflux Swift 1.7.0 (24-Oct-2026): Keetronics' approved V2 look with the 1.5.0 KTH and 1.6.0
// AD IO logic in it, and the fixes of the V2 review (APP_CHANGES_V1.7.0_Lumflux.txt). Each test fails on V2 as
// delivered:
//   1  the board page is chosen from the board's own data - V2 sent every KIPL-2M-XXYYZZ (and "COR", "DOOR" ... names)
//      to its corridor page and a TRF-02 node named "Door input" lost its input entry; KTH / corridor by their DPs
//   2  V2's KTH page shows the KTH's DPs - no "No card" when nothing was heard, no dead DND / MMR rows, no made-up
//      address or group (the DP traffic itself: lumflux_150_test.dart)
//   3  Home: the room page's entry is back; a board card fits at 360 dp (the app's own Segoe UI)
//   4  the 2M page: two fans side by side on a wide page; a lone-value fan starts with "+" / power (Level Set)
//   5  the curtain page: a drag opens / closes the way it was dragged (V2: always Stop); Stop goes out while an Open
//      still waits for its answer (V2: dropped)
//   6  Settings: "Proxy Connection" opens the network page (V2: an empty page)

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/views/boards/curtain_node_view.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/boards/kth_corridor_node_views.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:ble_mesh_app/views/rooms/room_detail_screen.dart';
import 'package:ble_mesh_app/views/settings/network_status_screen.dart';
import 'package:ble_mesh_app/views/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart'
    show TestController, addBoards, appOf, closeApp, kBedBoard, kDoorInput, kKitchenBoard, lampTile, openMemoryBoxes, phone;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show dpRequests, hotelController, kK, kP, kUK, kUP, tileValue, v090Board;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;
import 'segoe_font.dart';

/// A curtain with Open / Stop / Close (Level), as the 1.3.0 tests make one.
LampElement curtainTile() => LampElement(
      nodeUuid: kBedBoard,
      nodeUnicastAddress: 0x20,
      elementIndex: 1,
      elementAddress: 0x21,
      deviceType: kDevCurtain,
      deviceNumber: 1,
      label: 'Curtain 1',
      hasLevel: true,
      levelSetOk: true,
      levelMin: 0,
      levelMax: 2,
      bindState: LampBindState.ready,
    );

/// A fan with a speed 0..4 the node takes by Level Set.
LampElement fanTile(int element, {bool? on}) => LampElement(
      nodeUuid: kKitchenBoard,
      nodeUnicastAddress: 0x10,
      elementIndex: element,
      elementAddress: 0x10 + element,
      deviceType: kDevFan,
      deviceNumber: element,
      label: 'Fan $element',
      hasLevel: true,
      levelSetOk: true,
      levelMin: 0,
      levelMax: 4,
      onOff: on,
      level: on == true ? 20000 : null,
      bindState: LampBindState.ready,
    );

/// A board page of a TestController (the 1.3.0 rig): boards kKitchenBoard, kBedBoard, kDoorInput (an Input Node).
Future<TestController> boardPage(WidgetTester tester, List<LampElement> tiles, {required String uuid}) async {
  phone(tester);
  await openMemoryBoxes();
  final c = TestController();
  await c.initHive();
  await addBoards(c, {kKitchenBoard: 'Kitchen panel', kBedBoard: 'Bed panel', kDoorInput: 'Door input'});
  c.inputNodes.setNodes([(kDoorInput, 0x0040)]);
  c.setTiles(tiles);
  await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(uuid))));
  await tester.pump();
  return c;
}

/// Pumps [ms] milliseconds in 100 ms frames (one long pump is one frame: an animation would not move).
Future<void> pumpSteps(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The Level Sets the fake logged ("levelSet 0021 32767").
List<String> levelSets(TestController c) => c.fake.texts({'levelSet'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(loadSegoeUi);

  setUp(() {
    answers.clear();
    mockPluginChannels(messenger);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  // ===============================================================================================
  group('1 the board page is chosen from the board\'s own data', () {
    testWidgets('a KIPL-2M-XXYYZZ board (V0.9.0, no hotel DP) gets the 2M page with its lamp cells - also when its '
        'name holds "COR" / "DOOR"; its DPs are asked once', (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kP, kUP, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0)]), 'KIPL-2M-0000F6');
      fw.shows[kUP] = {};
      c.setTiles([tile(kP, kUP, 1, module: 0), tile(kP, kUP, 2, module: 0)]);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kP))));
      await settle(tester);
      expect(dpRequests(c.fake), ['GET 0060 0xA401', 'GET 0060 0xA501']);
      expect(find.byType(CorridorNodeDetailView), findsNothing, reason: 'V2: every name with "2M" went there');
      expect(find.byType(KthNodeDetailView), findsNothing);
      expect(find.byKey(ValueKey('lamp-cell-${kUP + 1}')), findsOneWidget);
      expect(find.byKey(ValueKey('lamp-cell-${kUP + 2}')), findsOneWidget);

      await c.updateNodeName(kP, 'Corridor door service panel');
      await tester.pump();
      await settle(tester);
      expect(find.byType(CorridorNodeDetailView), findsNothing, reason: 'a name decides nothing');
      expect(find.byKey(ValueKey('lamp-cell-${kUP + 1}')), findsOneWidget);
      expect(dpRequests(c.fake).length, 2, reason: '"not shown" is kept: nothing asked again');
      await closeApp(tester, c);
    });

    testWidgets('a TRF-02 node named "Door input" keeps its input entry; a KIPL-IO- node is an "AD IO Module"',
        (tester) async {
      final c = await boardPage(tester, const [], uuid: kDoorInput);
      expect(find.byType(CorridorNodeDetailView), findsNothing, reason: 'V2: "DOOR" in the name');
      expect(find.text('Input module'), findsOneWidget);
      expect(find.text('Inputs, RF keys, mappings, rules and the event log'), findsOneWidget);
      await c.updateNodeName(kDoorInput, 'KIPL-IO-460B36');
      await tester.pump();
      expect(find.text('AD IO Module'), findsOneWidget, reason: '1.6.0 C-IO.1: by its name until the firmware answers');
      expect(find.text('Inputs, presence set-up, mappings, rules and the event log'), findsOneWidget);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('2 V2\'s KTH page shows the KTH', () {
    testWidgets('only its real keys (no dead "Do not disturb" / "Make my room" rows), no made-up address or group, '
        'nothing heard = no "No card"', (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      fw.silent.add(kUK);
      c.setTiles([tile(kK, kUK, 1, module: 0, label: 'Key 1')]);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await tester.pump();
      expect(find.byType(KthNodeDetailView), findsOneWidget, reason: 'by its name until the key card answers');
      expect(tileValue(tester, 'Key card'), isNot('No card'), reason: 'V2: "No card - Reported by KTH" always');
      expect(find.text('Key 1'), findsOneWidget);
      expect(find.text('Do not disturb'), findsNothing, reason: 'the KTH has no such device');
      expect(find.text('Make my room'), findsNothing);
      expect(find.textContaining('0x5b'), findsNothing, reason: 'V2: a made-up address');
      expect(find.textContaining('0xC000'), findsNothing, reason: 'in no room: no group (V2: 0xC000)');
      await settle(tester, seconds: 8);
      expect(tileValue(tester, 'Key card'), 'No answer');

      fw.silent.clear();
      fw.publish(kUK, kDpKeyCard, kKeyCardIn);
      fw.publish(kUK, kDpOccupancy, 1);
      await settle(tester);
      expect(tileValue(tester, 'Key card'), 'Card in');
      expect(tileValue(tester, 'Main power'), 'On');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('3 Home', () {
    testWidgets('the room page\'s entry is back and opens the room page; a board card with a two-line name fits at '
        '360 dp', (tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final c = await roomController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'KIPL-2M-D4E5F6 hall panel');
      await c.assignBoardToRoom(kA, kLiving);
      c.setTiles([tile(kA, kUA, 1, module: 0)]);
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 600));
      FlutterError.onError = previous;
      expect(errors.where((e) => e.contains('overflowed')), isEmpty, reason: 'V2: the card overflowed by 11-37 px');
      // 1.10.0: Keetronics' card is the picture and the name (no status line - TalkBack reads it); their Home has no
      // "All devices of" row - the selected room tab opens the room page
      final card = tester.getRect(find.byKey(ValueKey('home-board-$kA')));
      final name = tester.getRect(find.text('KIPL-2M-D4E5F6 hall panel'));
      expect(name.bottom, lessThanOrEqualTo(card.bottom), reason: 'the name stays inside its card');
      expect(find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').contains('Living · 2M')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(RoomDetailScreen), findsOneWidget);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('4 the 2M page', () {
    testWidgets('two fans side by side on a wide page: no layout error (V2: IntrinsicHeight around a LayoutBuilder)',
        (tester) async {
      final c = await boardPage(tester, [fanTile(1, on: true), fanTile(2, on: false)], uuid: kKitchenBoard);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('fan-power-17')), findsOneWidget);
      expect(find.byKey(const ValueKey('fan-power-18')), findsOneWidget);
      await closeApp(tester, c);
    });

    testWidgets('a lone-value fan that is off: "+" and its power button start it at speed 1 with a Level Set (its '
        'switch takes only OFF)', (tester) async {
      final fan = lampTile(kKitchenBoard, 1, offOnly: true, on: false);
      final c = await boardPage(tester, [fan], uuid: kKitchenBoard);
      c.fake.onRequest = (r) {
        if (r.kind == 'levelSet') c.fake.later(const Duration(milliseconds: 100), () => c.fake.emitLevel(r.address!, r.level!));
      };
      await tester.tap(find.byKey(const ValueKey('fan-plus-17')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(levelSets(c), hasLength(1), reason: 'V2: "+" was disabled while off - the fan could not be started');
      expect(c.fake.texts({'onOffSet'}), isEmpty);
      await tester.pump(const Duration(seconds: 5));
      fan
        ..pendingValue = null
        ..onOff = false;
      c.notifyAppListeners();
      await tester.pump();
      final before = levelSets(c).length;
      await tester.tap(find.byKey(const ValueKey('fan-power-17')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(levelSets(c), hasLength(before + 1), reason: 'the power button of a lone-value fan sends speed 1');
      expect(c.fake.texts({'onOffSet'}), isEmpty, reason: 'an OnOff ON would be refused');
      await tester.pump(const Duration(seconds: 5));
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('5 the curtain page', () {
    testWidgets('a drag opens the curtain the way it was dragged (the Level of Open, never Stop)', (tester) async {
      final curtain = curtainTile();
      final c = await boardPage(tester, [curtain], uuid: kBedBoard);
      c.fake.onRequest = (r) {
        if (r.kind == 'levelSet') c.fake.later(const Duration(milliseconds: 100), () => c.fake.emitLevel(r.address!, r.level!));
      };
      expect(find.byType(CurtainNodeDetailView), findsOneWidget);
      // the curtain is closed (its state not known: off = closed): drag the left handle to the left - it opens
      await tester.drag(find.byKey(const ValueKey('curtain-left-handle')), const Offset(-160, 0));
      await pumpSteps(tester, 500);
      expect(levelSets(c), hasLength(1), reason: 'one command for the drag');
      final dragged = levelSets(c).last;
      await pumpSteps(tester, 4000);
      // the Level of Open and of Stop, from the buttons
      await tester.tap(find.byKey(const ValueKey('curtain-btn-open-33')));
      await pumpSteps(tester, 500);
      expect(levelSets(c).last, dragged, reason: 'the drag sent Open - V2 sent Stop: the motor did nothing');
      await pumpSteps(tester, 4000);
      await tester.tap(find.byKey(const ValueKey('curtain-btn-stop-33')));
      await pumpSteps(tester, 500);
      expect(levelSets(c).last, isNot(dragged), reason: 'Stop is another Level');
      // (a tap on a handle is Stop - V2's design, kept)
      await pumpSteps(tester, 4000);
      await closeApp(tester, c);
    });

    testWidgets('Stop goes out while an Open still waits for its answer (V2 dropped it for up to 4 s)', (tester) async {
      final c = await boardPage(tester, [curtainTile()], uuid: kBedBoard);
      c.fake.onRequest = null; // the node does not answer the Open
      await tester.tap(find.byKey(const ValueKey('curtain-btn-open-33')));
      await pumpSteps(tester, 200);
      expect(levelSets(c), hasLength(1));
      final open = levelSets(c).single;
      await tester.tap(find.byKey(const ValueKey('curtain-btn-stop-33')));
      await pumpSteps(tester, 300);
      // review R2-1: the Stop goes out at once - the engine ends the Open's wait (V2: Stop ignored; the first fix:
      // the Stop waited behind the Open's 2 x 2 s and the Open was sent again)
      expect(levelSets(c), hasLength(2), reason: 'the Stop right after the Open');
      expect(levelSets(c).last, isNot(open));
      await pumpSteps(tester, 6000);
      expect(levelSets(c).where((l) => l == open), hasLength(1), reason: 'the Open is not sent again');
      await pumpSteps(tester, 6000);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('6 Settings', () {
    testWidgets('"Proxy Connection" opens the network page with Connect / Disconnect (V2: an empty page)',
        (tester) async {
      phone(tester);
      await openMemoryBoxes();
      final c = TestController();
      await c.initHive();
      await tester.pumpWidget(appOf(c, const SettingsScreen()));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.scrollUntilVisible(find.text('Proxy Connection'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Proxy Connection'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(NetworkStatusScreen), findsOneWidget);
      expect(find.text('Connect'), findsOneWidget);
      await closeApp(tester, c);
    });
  });
}
