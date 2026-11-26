// lumflux_150_test.dart - Lumflux Swift 1.5.0 (19-Oct-2026): the hotel boards of TPF01-ESP-PANEL 0.9.0 - the KTH key
// tag holder and the corridor panel (V090_design.md C-90.4, C-90.7, C-90.9 L-90.1 .. L-90.4). One group per item of
// APP_CHANGES_V1.5.0_Lumflux.txt:
//   1  names (L-90.1): KIPL-KTH-XXYYZZ wherever KIPL-2M-XXYYZZ is accepted - the radar's list and its advice (SW1 + SW3),
//      the name a new board keeps, the board kind (a KTH by its name until its key card answered), "KTH" as its size,
//      the leave-the-mesh texts of a KTH
//   2  key card (L-90.2): DP STATUS 0xA401 / 0x0301 into the page state (known = 0 too), the DP GETs when the board page
//      and the room page open, every publication followed, report only
//   3  corridor lock (L-90.3): DP STATUS 0xA501 into the page state, the release request bytes, the confirmation, the
//      answer / one DP GET / no answer, SET 1 never sent
//   4  no request storm: nothing asked of a V0.8.0 board, a "not shown" answer kept per board (other page opens, a
//      reconnect) until its MAP changes or the board publishes the DP, a KTH's values read again after a reconnect, no
//      answer not taken for "not shown", the refresh
// HotelBoards runs on FakeMeshRequests in fake time; the widget tests run a real MeshController (RoomTestController of
// lumflux_140_support.dart: its requests on FakeMeshRequests, the link state chosen). The firmware's vendor DP model is
// played by [DpFirmware]; the Hive boxes are in memory.

import 'dart:async';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/kipl_hotel.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:ble_mesh_app/mesh/nearby_board.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/boards/node_detail_widgets.dart' show NodeStatusTile;
import 'package:ble_mesh_app/views/components/node_actions.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:ble_mesh_app/views/rooms/room_detail_screen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'fake_mesh_requests.dart';
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'kipl_test_support.dart';
import 'lumflux_130_test.dart' show appOf, closeApp, openMemoryBoxes, phone;
import 'lumflux_140_support.dart';
import 'mesh_link_test.dart' show kUuid;
import 'review_lumflux_121_test.dart' show ControllerHarness, answers, kBoardId, mockPluginChannels, newBoard;

// ---- the boards of the tests ------------------------------------------------------------------------------------

const String kK = '00000000-0000-1000-8000-0000000000d4'; // the KTH of room 101
const String kD = '00000000-0000-1000-8000-0000000000e5'; // room 101's corridor panel (a 2M programmed as corridor)
const String kP = '00000000-0000-1000-8000-0000000000f6'; // a 2M room panel with V0.9.0
const int kUK = 0x0040;
const int kUD = 0x0050;
const int kUP = 0x0060;

/// A V0.9.0 board: a [v080Board] whose MAP says firmware 0.9.0 (C-90.4: nothing else of its layout is new).
FakeNode v090Board(String uuid, int unicast, [List<(int, int, int)> devices = const [(kDevSwitch, 1, 0)]]) =>
    v080Board(uuid, unicast, devices)..setMapFirmware(kKiplFirmwareHotel);

/// The vendor DP model of V0.9.0 boards as the firmware runs it (net_mesh.c send_dp_status / handle_event, net_manager.c
/// net_command, net_room.c net_room_unlock): DP GET -> DP STATUS {param, value, known}, known = 0 for a DP the board does
/// not show; DP SET 0xA501 = 0 frees the lock and is answered with the lock as it is then; IDENTIFY as the fake answers
/// it. [shows]: per board (unicast) the DPs it shows and their values.
class DpFirmware {
  DpFirmware(this.fake) {
    fake.onVendorRequest = _answer;
  }

  final FakeMeshRequests fake;
  final Map<int, Map<int, int>> shows = {};

  /// Boards whose vendor DP model answers nothing (switched off, out of range).
  final Set<int> silent = {};

  /// The next DP SET is acted on, but its DP STATUS is lost on the way.
  bool loseSetAnswer = false;

  /// The corridor panel is held again at once (its KTH claimed it): a SET 0xA501 = 0 leaves it locked.
  bool relock = false;

  List<int>? _answer(int node, int opcode, List<int> params) {
    if (opcode == kOpIdentify) return fake.nodeAt(node)?.identifyAnswer(params);
    if ((opcode != kOpDpGet && opcode != kOpDpSet) || silent.contains(node) || params.length < 2) return null;
    final shown = shows.putIfAbsent(node, () => {});
    final param = params[0] | params[1] << 8;
    if (opcode == kOpDpSet) {
      final value = params[2] | params[3] << 8 | params[4] << 16 | params[5] << 24;
      if (param == kDpCorridorLock && shown.containsKey(param) && value == kCorridorFree && !relock) {
        shown[param] = kCorridorFree;
      }
      if (loseSetAnswer) {
        loseSetAnswer = false;
        return null;
      }
    }
    final value = shown[param];
    return KiplDpStatus(param, value ?? 0, value != null).toBytes();
  }

  /// Board [node] publishes DP [dp] = [value] (its vendor DP model publishes to this phone, C-10.1 step 6).
  void publish(int node, int dp, int value) {
    shows.putIfAbsent(node, () => {})[dp] = value;
    fake.emitVendor(node, kOpDpStatus, KiplDpStatus(dp, value, true).toBytes());
  }
}

/// A DP GET / SET of the fake's log as 'GET 0040 0xA401' / 'SET 0050 0xA501 = 0'.
String dpRequestText(FakeRequest r) {
  final p = r.params!;
  final word = meshHex(p[0] | p[1] << 8);
  if (r.opcode == kOpDpGet) return 'GET ${h4(r.address!)} $word';
  return 'SET ${h4(r.address!)} $word = ${p[2] | p[3] << 8 | p[4] << 16 | p[5] << 24}';
}

/// The DP GETs and SETs [fake] logged from index [from] (of the board at [unicast] only, when given).
List<String> dpRequests(FakeMeshRequests fake, {int from = 0, int? unicast}) => [
      for (final r in fake.requests.skip(from))
        if (r.kind == 'vendor' &&
            (r.opcode == kOpDpGet || r.opcode == kOpDpSet) &&
            (unicast == null || r.address == unicast))
          dpRequestText(r),
    ];

/// Every DP SET the fake logged: param and value.
List<(int, int)> dpSets(FakeMeshRequests fake) => [
      for (final r in fake.requests)
        if (r.kind == 'vendor' && r.opcode == kOpDpSet)
          (r.params![0] | r.params![1] << 8, r.params![2] | r.params![3] << 8 | r.params![4] << 16 | r.params![5] << 24),
    ];

/// A FakeMeshRequests that also records the vendor model id of every vendor request (the KIPL board's DP model is
/// 0x02E50001; PluginMeshRequests' default would be the Input Node's 0x02E50002).
class RecordingRequests extends FakeMeshRequests {
  RecordingRequests({required super.elapsed});

  final List<int> modelIds = [];

  @override
  Future<List<int>?> vendorRequest(int node, int opcode, List<int> params,
      {required int answerOpcode, bool Function(List<int> params)? match, required Duration timeout, int modelId = 0}) {
    modelIds.add(modelId);
    return super.vendorRequest(node, opcode, params,
        answerOpcode: answerOpcode, match: match, timeout: timeout, modelId: modelId);
  }
}

/// [HotelBoards] on [RecordingRequests] in fake time: the boards kK / kD / kP at kUK / kUD / kUP, every MAP stamp
/// 'map-1' unless [stamps] says otherwise; every vendor message reaches the service as the controller passes it on.
class HotelRig {
  HotelRig(this.async) {
    fake = RecordingRequests(elapsed: () => async.elapsed);
    fw = DpFirmware(fake);
    hotel = HotelBoards(
      requests: fake,
      nodeAt: (unicast) => nodes[unicast],
      stampOf: (uuid) => stamps[normalizeNodeUuid(uuid)] ?? 'map-1',
      log: (tag, message) => log.add('[$tag] $message'),
    )..onChanged = (_) => changes++;
    fake.vendorMessages.listen(hotel.onVendorMessage);
  }

  final FakeAsync async;
  late final RecordingRequests fake;
  late final DpFirmware fw;
  late final HotelBoards hotel;
  final Map<int, String> nodes = {kUK: kK, kUD: kD, kUP: kP};
  final Map<String, String> stamps = {};
  final List<String> log = [];
  int changes = 0;

  void read(String uuid, int unicast, {bool kthName = false, bool refresh = false}) {
    unawaited(hotel.read(uuid, unicast, kthName: kthName, refresh: refresh));
    async.elapse(const Duration(seconds: 30));
  }

  CorridorReleaseResult release(String uuid, int unicast) {
    CorridorReleaseResult? result;
    hotel.release(uuid, unicast).then((r) => result = r);
    async.elapse(const Duration(seconds: 30));
    return result!;
  }

  /// A DP STATUS [hex] heard from [node] (an answer or a publication).
  void heard(int node, String hex) {
    fake.emitVendor(node, kOpDpStatus, hexBytes(hex));
    async.flushMicrotasks();
  }

  HotelBoardView view(String uuid, {bool kthName = false}) => hotel.viewOf(uuid, kthName: kthName);

  List<String> dp({int from = 0}) => dpRequests(fake, from: from);
}

/// A controller on fakes (lumflux_140_support.dart [roomController]) whose boards' vendor DP model is a [DpFirmware].
Future<(RoomTestController, DpFirmware)> hotelController() async {
  final c = await roomController();
  return (c, DpFirmware(c.fake));
}

/// Pumps [ms] milliseconds in 100 ms steps (a toast stays 3 s: [settle] would outlast it).
Future<void> pumpFor(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Opens the board page of [uuid], lets its reads run ([seconds]), then closes it again.
Future<void> openBoardPage(WidgetTester tester, RoomTestController c, String uuid, {int seconds = 3}) async {
  await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(uuid))));
  await settle(tester, seconds: seconds);
  await tester.pumpWidget(appOf(c, const SizedBox()));
  await tester.pump();
}

/// 1.7.0: the value V2's KTH / corridor page shows in its status tile [label] ("Key card", "Main power", "Corridor
/// lock"), or null when the page has no such tile.
String? tileValue(WidgetTester tester, String label) {
  final tile = find.ancestor(of: find.text(label), matching: find.byType(NodeStatusTile));
  if (tile.evaluate().isEmpty) return null;
  final texts = [
    for (final e in find.descendant(of: tile.first, matching: find.byType(Text)).evaluate()) (e.widget as Text).data,
  ];
  // label, value, caption - while V2's tile cross-fades a new value the old one is still there before it: the last
  // value is the one shown
  return texts.length > 2 ? texts[texts.length - 2] : null;
}

/// 1.7.0: V2's pages read again on a pull (RefreshIndicator) - the 1.5.0 card had a refresh button.
Future<void> pullToRefresh(WidgetTester tester) async {
  await tester.fling(find.byType(SingleChildScrollView).first, const Offset(0, 400), 1500);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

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
  group('1 names (L-90.1)', () {
    test('KIPL-KTH-XXYYZZ is a KIPL name like KIPL-2M-XXYYZZ; isKiplKthName tells a KTH (any case, spaces around); '
        'the keys that make a board leave the mesh: SW3 + SW4, a KTH SW1 + SW3', () {
      expect(isKiplName('KIPL-KTH-A1B2C3'), isTrue, reason: 'the radar lists it');
      expect(isKiplName('KIPL-2M-D4E5F6'), isTrue);
      expect(isKiplKthName('KIPL-KTH-A1B2C3'), isTrue);
      expect(isKiplKthName(' kipl-kth-a1b2c3 '), isTrue);
      expect(isKiplKthName('KIPL-2M-D4E5F6'), isFalse);
      expect(isKiplKthName('Room 101 holder'), isFalse, reason: 'a name the user gave');
      expect(isKiplKthName(null), isFalse);
      expect(isKiplKthName('KIPL-KTH'), isFalse, reason: 'the prefix is KIPL-KTH-');
      expect(isKipl2mName('KIPL-2M-D4E5F6'), isTrue);
      expect(isKipl2mName('KIPL-KTH-A1B2C3'), isFalse);
      expect(kKiplNameKthPrefix, 'KIPL-KTH-');
      expect(kKiplName2mPrefix, 'KIPL-2M-');
      expect(leaveMeshKeys(), 'SW3+SW4');
      expect(leaveMeshKeys(kth: true), 'SW1+SW3');
      expect(leaveMeshKeys(spaced: true), 'SW3 + SW4');
      expect(leaveMeshKeys(kth: true, spaced: true), 'SW1 + SW3');
      // the banner of a board that left the mesh, the hints of a board this phone could not reset
      expect(nodeBanner(NodeHealth.leftMesh)!.text, 'This panel has left the mesh (SW3+SW4 or a firmware update).',
          reason: 'a 2M: unchanged');
      expect(nodeBanner(NodeHealth.leftMesh, kth: true)!.text,
          'This panel has left the mesh (SW1+SW3 or a firmware update).');
      expect(leaveMeshHint(), kLeaveMeshHint);
      expect(leaveMeshHint(kth: true), 'On the board, hold SW1+SW3 for 8 s: it leaves the mesh and can be added again.');
    });

    test('the radar: a KTH waiting to be added is a new board like a 2M; a KTH of another network is told to hold '
        'SW1 + SW3 (it has no SW4); a 2M keeps 1.2.1\'s SW3 + SW4', () {
      DiscoveredDevice advert(String name, String service, List<int> data) => DiscoveredDevice(
            id: kBoardId,
            name: name,
            serviceData: {Uuid.parse(service): Uint8List.fromList(data)},
            manufacturerData: Uint8List(0),
            rssi: -50,
            serviceUuids: [Uuid.parse(service)],
          );
      expect(classifyAdvert(advert('KIPL-KTH-D4E5F6', '1827', List.filled(18, 0))), BoardAdvertState.unprovisioned);
      expect(classifyAdvert(advert('KIPL-KTH-D4E5F6', '1828', [0x00, 1, 2, 3, 4, 5, 6, 7, 8])),
          BoardAdvertState.inMesh);
      const kth = NearbyBoard(id: kBoardId, name: 'KIPL-KTH-D4E5F6', rssi: -50, state: BoardAdvertState.inMesh);
      expect(kth.isKth, isTrue);
      expect(kth.title, 'KIPL-KTH-D4E5F6 (-50 dBm)');
      expect(kth.hint, contains('hold SW1 + SW3 for 8 s'));
      expect(kth.hint, isNot(contains('SW4')));
      const ownKth = NearbyBoard(id: kBoardId, name: 'KIPL-KTH-D4E5F6', rssi: -50, state: BoardAdvertState.ownNetwork);
      expect(ownKth.hint, contains('hold SW1 + SW3 for 8 s on the panel to reset it'));
      const twoM = NearbyBoard(id: 'x', name: 'KIPL-2M-000001', rssi: -60, state: BoardAdvertState.inMesh);
      expect(twoM.isKth, isFalse);
      expect(twoM.hint, contains('hold SW3 + SW4 for 8 s'), reason: 'unchanged for a 2M');
    });

    testWidgets('a new KTH keeps its advertised name KIPL-KTH-XXYYZZ, as a 2M keeps KIPL-2M-XXYYZZ (1.4.0 L6)',
        (tester) async {
      phone(tester);
      await openMemoryBoxes();
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await h.c.initHive();
      unawaited(h.c.startUnprovisionedScan());
      await tester.pump(const Duration(milliseconds: 10));
      h.scan!.add(newBoard(name: 'KIPL-KTH-D4E5F6'));
      await tester.pump();
      expect(h.c.unprovisionedDevices.values.single.name, 'KIPL-KTH-D4E5F6', reason: 'listed as a new board');
      ProvisionResult? result;
      unawaited(h.c.provision(h.c.unprovisionedDevices.values.single).then((r) => result = r));
      for (var i = 0; i < 60 && !h.backend.scanning; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await h.c.cancelProvisioning();
      for (var i = 0; i < 60 && result == null; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(h.c.getNodeDisplayName(kUuid), 'KIPL-KTH-D4E5F6');
      await tester.pump(const Duration(seconds: 25));
      h.c.dispose();
      await tester.pump();
      await Hive.close();
    });

    testWidgets('the board kind: a KTH by its name until its key card answered, then by the DP - the DP wins over the '
        'name both ways; "KTH" as its size on Home and the room page, no 2M size on its board page', (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1};
      await c.addBoard(v090Board(kP, kUP), 'KIPL-2M-0000F6');
      fw.shows[kUP] = {};
      c.setTiles([tile(kK, kUK, 1, module: 0), tile(kP, kUP, 1, module: 0)]); // one module each
      // before any answer: by the name
      expect(c.boardKindOf(kK), KiplBoardKind.kth);
      expect(c.isKthBoard(kK), isTrue);
      expect(c.boardSizeOf(kK), 'KTH');
      expect(c.boardKindOf(kP), KiplBoardKind.panel);
      expect(c.boardSizeOf(kP), '2M');
      expect(c.boardKindOf(kC), isNull, reason: 'not a KIPL board of this network');
      expect(dpRequests(c.fake), isEmpty, reason: 'nothing is asked without a page');

      await c.assignBoardToRoom(kK, kLiving);
      await settle(tester);
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('home-tab-$kLiving')));
      await tester.pump(const Duration(milliseconds: 400));
      // 1.10.0: Keetronics' card has no second line - the card says it for TalkBack
      expect(find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').contains('Living · KTH')), findsOneWidget,
          reason: 'the Home card: no "2M" for a KTH');
      expect(dpRequests(c.fake), isEmpty, reason: 'Home asks nothing');

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester);
      expect(find.byKey(const ValueKey('board-size')), findsNothing, reason: 'a KTH is no 2M');
      expect(find.text('KEY TAG HOLDER'), findsOneWidget, reason: "1.7.0: V2's KTH page");

      // renamed by the user: a KTH by its DP now (it answered known = 1)
      await c.updateNodeName(kK, 'Room 101 holder');
      expect(c.boardKindOf(kK), KiplBoardKind.kth);
      // a board named like a KTH whose firmware says it has no key card (known = 0): no KTH
      await c.updateNodeName(kP, 'KIPL-KTH-0000F6');
      expect(c.boardKindOf(kP), KiplBoardKind.kth, reason: 'by the name, before its answer');
      await openBoardPage(tester, c, kP);
      expect(c.boardKindOf(kP), KiplBoardKind.panel, reason: 'the firmware is the authority');
      expect(c.boardSizeOf(kP), '2M');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('2 key card (L-90.2)', () {
    test('DP STATUS 0xA401 / 0x0301 / 0xA501 into the page state - 1 / 0 / 2, on / off, locked / free, known = 0; '
        'other DPs, malformed statuses and unknown boards are left out', () {
      fakeAsync((async) {
        final rig = HotelRig(async);
        rig.heard(kUK, '01 a4 01 00 00 00 01');
        rig.heard(kUK, '01 03 01 00 00 00 01');
        var v = rig.view(kK);
        expect(v.kind, KiplBoardKind.kth);
        expect(v.isHotel, isTrue);
        expect((v.keyCardText, v.mainPowerText, v.lockText), ('Key card: in', 'Main power: on', null));
        rig.heard(kUK, '01 a4 00 00 00 00 01');
        rig.heard(kUK, '01 03 00 00 00 00 01');
        v = rig.view(kK);
        expect((v.keyCardText, v.mainPowerText), ('Key card: no card', 'Main power: off'));
        rig.heard(kUK, '01 a4 02 00 00 00 01');
        expect(rig.view(kK).keyCardText, 'Key card: refused');
        // a KTH whose program does not show the occupancy (known = 0)
        rig.heard(kUK, '01 03 00 00 00 00 00');
        expect(rig.view(kK).mainPowerText, 'Main power: not reported by this board');
        expect(rig.hotel.dpOf(kK, kDpOccupancy).exposed, isFalse);

        rig.heard(kUD, '01 a5 01 00 00 00 01');
        v = rig.view(kD);
        expect(v.kind, KiplBoardKind.corridor);
        expect(v.locked, isTrue);
        expect(v.lockText, 'Corridor lock: locked to the room\'s KTH');
        expect((v.keyCardText, v.mainPowerText), (null, null), reason: 'a corridor panel has no key card');
        rig.heard(kUD, '01 a5 00 00 00 00 01');
        expect((rig.view(kD).lockText, rig.view(kD).locked), ('Corridor lock: free', false));

        // known = 0 for both: neither a KTH nor a corridor panel - whatever its name says
        rig.heard(kUP, '01 a4 00 00 00 00 00');
        rig.heard(kUP, '01 a5 00 00 00 00 00');
        expect(rig.view(kP).kind, KiplBoardKind.panel);
        expect(rig.view(kP, kthName: true).kind, KiplBoardKind.panel);
        expect(rig.view(kP).isHotel, isFalse);
        expect(rig.hotel.dpOf(kP, kDpKeyCard).exposed, isFalse);
        expect(rig.view(kP).keyCardText, isNull);

        // left out: a status of 6 bytes, a switch's DP, a node this phone does not list
        final changes = rig.changes;
        rig.heard(kUP, '01 a4 01 00 00 00');
        rig.heard(kUP, '01 00 01 00 00 00 01');
        rig.heard(0x0777, '01 a4 01 00 00 00 01');
        expect(rig.changes, changes);
        expect(rig.view(kP).kind, KiplBoardKind.panel);
        expect(rig.hotel.dpOf(kP, 0x0001), HotelDp.unknown);
        expect(rig.fake.requests, isEmpty, reason: 'statuses heard need no request');
      });
    });

    test('the texts before an answer: not read yet / reading / no answer; a KTH by its name with a firmware older than '
        '0.9.0 needs V0.9.0; a value out of the contract is named', () {
      const unknown = HotelBoardView(kind: KiplBoardKind.kth);
      expect((unknown.keyCardText, unknown.mainPowerText), ('Key card: not read yet', 'Main power: not read yet'));
      const reading = HotelBoardView(kind: KiplBoardKind.kth, reading: true);
      expect(reading.keyCardText, 'Key card: reading...');
      const silent = HotelBoardView(kind: KiplBoardKind.kth, keyCard: HotelDp(noAnswer: true));
      expect(silent.keyCardText, 'Key card: no answer from the board');
      const old = HotelBoardView(kind: KiplBoardKind.kth, needsFirmware: true);
      expect(old.keyCardText, 'Key card: needs panel firmware V0.9.0');
      const odd = HotelBoardView(kind: KiplBoardKind.kth, keyCard: HotelDp(exposed: true, value: 7));
      expect(odd.keyCardText, 'Key card: unknown value 7');
      const oddLock = HotelBoardView(kind: KiplBoardKind.corridor, lock: HotelDp(exposed: true, value: 5));
      expect((oddLock.lockText, oddLock.locked), ('Corridor lock: unknown value 5', false),
          reason: 'no Release for a value the contract does not have');
      expect(HotelBoardView.none.isHotel, isFalse);
      expect(hotelKindOf(keyCard: HotelDp.unknown, lock: HotelDp.unknown, kthName: true), KiplBoardKind.kth);
      expect(hotelKindOf(keyCard: const HotelDp(exposed: false), lock: HotelDp.unknown, kthName: true),
          KiplBoardKind.panel);
      expect(isHotelDp(kDpKeyCard) && isHotelDp(kDpCorridorLock) && isHotelDp(kDpOccupancy), isTrue);
      expect(isHotelDp(0x0401), isFalse);
      expect([kDpKeyCard, kDpCorridorLock, kDpOccupancy], [0xA401, 0xA501, 0x0301]);
      expect([kKeyCardNone, kKeyCardIn, kKeyCardRefused, kCorridorFree, kCorridorLocked], [0, 1, 2, 0, 1]);
      expect(hasHotelFirmware(const [0, 9, 0]), isTrue);
      expect(hasHotelFirmware(const [0, 8, 9]), isFalse);
      expect(hasHotelFirmware(const [1, 0, 0]), isTrue);
    });

    test('a read asks what is not known - the key card first, then the main power of a KTH (by the DP or its name) or '
        'the lock of a board without a key card - with DP GET (C1) to the vendor DP model; nothing more once all is known', () {
      fakeAsync((async) {
        final rig = HotelRig(async);
        rig.fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1};
        rig.fw.shows[kUD] = {kDpCorridorLock: kCorridorLocked};
        rig.fw.shows[kUP] = {};
        expect(rig.hotel.wanted(kK), [kDpKeyCard, kDpCorridorLock], reason: 'nothing known: no KTH yet');
        expect(rig.hotel.wanted(kK, kthName: true), [kDpKeyCard, kDpOccupancy, kDpCorridorLock]);
        rig.read(kK, kUK);
        expect(rig.dp(), ['GET 0040 0xA401', 'GET 0040 0x0301'], reason: 'a KTH has no lock: not asked');
        expect(rig.fake.requests.first.params, [0x01, 0xA4], reason: 'param 0xA401 LE');
        expect(vendorOpcodeBytes(kOpDpGet), [0xC1, 0xE5, 0x02]);
        rig.read(kD, kUD);
        expect(rig.dp(from: 2), ['GET 0050 0xA401', 'GET 0050 0xA501']);
        rig.read(kP, kUP);
        expect(rig.dp(from: 4), ['GET 0060 0xA401', 'GET 0060 0xA501']);
        expect(rig.fake.modelIds, everyElement(kKiplVendorModelId));
        expect(rig.view(kK).keyCardText, 'Key card: in');
        expect(rig.view(kD).locked, isTrue);
        expect(rig.view(kP).kind, KiplBoardKind.panel);
        // all known now
        rig.read(kK, kUK);
        rig.read(kD, kUD);
        rig.read(kP, kUP);
        expect(rig.fake.requests.length, 6);
        for (final b in [kK, kD, kP]) {
          expect(rig.hotel.needsRead(b), isFalse);
        }
        // a KTH by its name whose key card is not known yet: its main power is asked in the same read
        rig.nodes[0x0070] = 'kth-2';
        rig.fw.shows[0x0070] = {kDpKeyCard: kKeyCardNone, kDpOccupancy: 0};
        rig.read('kth-2', 0x0070, kthName: true);
        expect(rig.dp(from: 6), ['GET 0070 0xA401', 'GET 0070 0x0301']);
        expect((rig.view('kth-2').keyCardText, rig.view('kth-2').mainPowerText), ('Key card: no card', 'Main power: off'));
      });
    });

    testWidgets('the board page of a KTH: asked when it opens (key card, then main power), "Key card: in" and "Main '
        'power: on", every publication followed (no card, off, refused); report only - nothing to switch', (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1};
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester);
      expect(dpRequests(c.fake), ['GET 0040 0xA401', 'GET 0040 0x0301']);
      // 1.7.0: V2's KTH page, its two status tiles from the DPs
      expect(find.text('KEY TAG HOLDER'), findsOneWidget);
      expect(tileValue(tester, 'Key card'), 'Card in');
      expect(tileValue(tester, 'Main power'), 'On');
      expect(find.byKey(const ValueKey('corridor-release')), findsNothing, reason: 'report only - nothing to release');

      fw.publish(kUK, kDpKeyCard, kKeyCardNone);
      fw.publish(kUK, kDpOccupancy, 0);
      await pumpFor(tester, 200);
      expect(tileValue(tester, 'Key card'), 'No card');
      expect(tileValue(tester, 'Main power'), 'Off');
      fw.publish(kUK, kDpKeyCard, kKeyCardRefused);
      await pumpFor(tester, 200);
      expect(tileValue(tester, 'Key card'), 'Refused');
      fw.publish(kUK, kDpKeyCard, kKeyCardIn);
      fw.publish(kUK, kDpOccupancy, 1);
      await pumpFor(tester, 200);
      expect(tileValue(tester, 'Key card'), 'Card in');
      expect(tileValue(tester, 'Main power'), 'On');
      expect(dpRequests(c.fake).length, 2, reason: 'a publication needs no request');
      expect(dpSets(c.fake), isEmpty, reason: 'nothing is ever set on a KTH');
      await closeApp(tester, c);
    });

    testWidgets('the room page: the KTH\'s card says "Key card: in · Main power: on", the corridor panel\'s its lock, a '
        '2M nothing new; each board asked once when the page opens; its board page then asks nothing more',
        (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      await c.addBoard(v090Board(kD, kUD), 'Room 101 door');
      await c.addBoard(v090Board(kP, kUP), 'Room 101 lights');
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1};
      fw.shows[kUD] = {kDpCorridorLock: kCorridorLocked};
      fw.shows[kUP] = {};
      for (final b in [kK, kD, kP]) {
        await c.assignBoardToRoom(b, kLiving);
      }
      await settle(tester);
      c.setTiles([tile(kK, kUK, 1, module: 0), tile(kD, kUD, 1, module: 0), tile(kP, kUP, 1, module: 0)]);
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: c.rooms.firstWhere((r) => r.id == kLiving))));
      await settle(tester);
      expect(dpRequests(c.fake, unicast: kUK), ['GET 0040 0xA401', 'GET 0040 0x0301']);
      expect(dpRequests(c.fake, unicast: kUD), ['GET 0050 0xA401', 'GET 0050 0xA501']);
      expect(dpRequests(c.fake, unicast: kUP), ['GET 0060 0xA401', 'GET 0060 0xA501']);
      expect(tester.widget<Text>(find.byKey(const ValueKey('room-board-hotel-$kK'))).data,
          'Key card: in · Main power: on');
      expect(tester.widget<Text>(find.byKey(const ValueKey('room-board-hotel-$kD'))).data,
          'Corridor lock: locked to the room\'s KTH');
      expect(find.byKey(const ValueKey('room-board-hotel-$kP')), findsNothing);
      expect(find.text('KIPL-KTH-A1B2C3 · KTH'), findsOneWidget);
      expect(find.text('Room 101 lights · 2M'), findsOneWidget);
      expect(find.byKey(const ValueKey('corridor-release')), findsNothing, reason: 'Release is on the board page');

      fw.publish(kUK, kDpKeyCard, kKeyCardNone);
      await pumpFor(tester, 200);
      expect(tester.widget<Text>(find.byKey(const ValueKey('room-board-hotel-$kK'))).data,
          'Key card: no card · Main power: on');

      final asked = dpRequests(c.fake).length;
      await tester.tap(find.text('KIPL-KTH-A1B2C3 · KTH'));
      await settle(tester);
      expect(find.byType(DeviceDetailScreen), findsOneWidget);
      expect(tileValue(tester, 'Key card'), 'No card');
      expect(dpRequests(c.fake).length, asked, reason: 'known in this connect: nothing asked again');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('3 corridor lock (L-90.3)', () {
    test('the release request: DP SET (C2) param 0xA501 LE, value 0 LE32 = C2 E5 02 | 01 A5 00 00 00 00; a SET of 1 '
        'cannot be built', () {
      expect(kOpDpSet, 0xC2);
      expect(corridorReleaseParams(), [0x01, 0xA5, 0x00, 0x00, 0x00, 0x00]);
      expect([...vendorOpcodeBytes(kOpDpSet), ...corridorReleaseParams()], hexBytes('c2 e5 02 01 a5 00 00 00 00'));
      expect(corridorLockSetParams(kCorridorFree), corridorReleaseParams());
      expect(() => corridorLockSetParams(kCorridorLocked), throwsArgumentError, reason: 'SET 1 is never sent');
      expect(() => corridorLockSetParams(2), throwsArgumentError);
      expect(dpStatusOf(hexBytes('01 a5 00 00 00 00 01'), kDpCorridorLock), const KiplDpStatus(0xA501, 0, true));
      expect(dpStatusOf(hexBytes('01 a4 00 00 00 00 01'), kDpCorridorLock), isNull);
    });

    test('the release: DP SET 0xA501 = 0 to the vendor DP model; its answer 0 = free (no DP GET); without it ONE DP GET '
        '1.5 s later - free, still locked (its KTH took it at once), no such lock, or no answer; never a SET of 1', () {
      fakeAsync((async) {
        final rig = HotelRig(async);
        rig.fw.shows[kUD] = {kDpCorridorLock: kCorridorLocked};
        rig.heard(kUD, '01 a5 01 00 00 00 01');
        expect(rig.view(kD).locked, isTrue);
        var r = rig.release(kD, kUD);
        expect(r.outcome, CorridorReleaseOutcome.released);
        expect(r.released, isTrue);
        expect(rig.dp(), ['SET 0050 0xA501 = 0'], reason: 'answered within 1 s: no DP GET');
        expect(rig.fake.requests.single.params, hexBytes('01 a5 00 00 00 00'));
        expect(rig.view(kD).lockText, 'Corridor lock: free');

        // the SET's answer is lost: one DP GET, 1.5 s after the SET
        rig.fw.shows[kUD]![kDpCorridorLock] = kCorridorLocked;
        rig.fw.loseSetAnswer = true;
        var from = rig.fake.requests.length;
        r = rig.release(kD, kUD);
        expect(r.outcome, CorridorReleaseOutcome.released);
        expect(rig.dp(from: from), ['SET 0050 0xA501 = 0', 'GET 0050 0xA501']);
        expect(rig.fake.requests[from + 1].at - rig.fake.requests[from].at, kCorridorReleaseWait);
        expect(kCorridorReleaseWait, const Duration(milliseconds: 1500));

        // the KTH held it again at once: the 1 is no answer to wait for - the DP GET says still locked
        rig.fw.shows[kUD]![kDpCorridorLock] = kCorridorLocked;
        rig.fw.relock = true;
        from = rig.fake.requests.length;
        r = rig.release(kD, kUD);
        expect(r.outcome, CorridorReleaseOutcome.stillLocked);
        expect(rig.dp(from: from), ['SET 0050 0xA501 = 0', 'GET 0050 0xA501']);
        expect(rig.view(kD).locked, isTrue);
        rig.fw.relock = false;

        // a board without the lock (its program is no corridor panel any more): known = 0
        rig.fw.shows[kUD] = {};
        from = rig.fake.requests.length;
        r = rig.release(kD, kUD);
        expect(r.outcome, CorridorReleaseOutcome.notCorridor);
        expect(rig.dp(from: from), ['SET 0050 0xA501 = 0'], reason: 'known = 0 is an answer');
        expect(rig.view(kD).kind, KiplBoardKind.panel);

        // no answer at all: the SET, one DP GET, then "not known" - nothing changes, nothing is sent again
        rig.fw.shows[kUD] = {kDpCorridorLock: kCorridorLocked};
        rig.heard(kUD, '01 a5 01 00 00 00 01');
        rig.fw.silent.add(kUD);
        from = rig.fake.requests.length;
        r = rig.release(kD, kUD);
        expect(r.outcome, CorridorReleaseOutcome.noAnswer);
        expect(rig.dp(from: from), ['SET 0050 0xA501 = 0', 'GET 0050 0xA501']);
        expect(rig.view(kD).locked, isTrue, reason: 'what was known stays');
        rig.fw.silent.clear();

        // no link: nothing sent
        rig.fake.linkUp = false;
        from = rig.fake.requests.length;
        r = rig.release(kD, kUD);
        expect(r.outcome, CorridorReleaseOutcome.noLink);
        expect(rig.fake.requests.length, from);
        rig.fake.linkUp = true;

        expect(dpSets(rig.fake), everyElement((kDpCorridorLock, kCorridorFree)), reason: 'SET 1 never sent');
        expect(rig.fake.modelIds, everyElement(kKiplVendorModelId));
        expect(rig.hotel.isReleasing(kD), isFalse);
      });
    });

    testWidgets('the corridor panel\'s page: "Corridor lock: locked to the room\'s KTH" with "Release lock"; the '
        'confirmation first - Cancel sends nothing; Release sends DP SET 0xA501 = 0, the answer shows "free" and the '
        'button goes; the KTH taking it again brings it back', (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kD, kUD), 'Room 101 door');
      fw.shows[kUD] = {kDpCorridorLock: kCorridorLocked};
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kD))));
      await settle(tester);
      expect(dpRequests(c.fake), ['GET 0050 0xA401', 'GET 0050 0xA501']);
      // 1.7.0: V2's corridor page (chosen by the 0xA501 answer - the name "Room 101 door" decides nothing)
      expect(find.text('STATUS'), findsOneWidget);
      expect(tileValue(tester, 'Corridor lock'), 'Locked');
      expect(find.byKey(const ValueKey('corridor-release')), findsOneWidget);
      expect(find.text('Release lock'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('corridor-release')));
      await pumpFor(tester, 400);
      expect(find.text('Release the corridor lock?'), findsOneWidget);
      expect(find.text(kCorridorReleaseConfirmText), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await pumpFor(tester, 400);
      expect(find.text('Release the corridor lock?'), findsNothing);
      expect(dpRequests(c.fake).length, 2, reason: 'Cancel: nothing sent');

      await tester.tap(find.byKey(const ValueKey('corridor-release')));
      await pumpFor(tester, 400);
      await tester.tap(find.text('Release'));
      await pumpFor(tester, 500);
      final set = c.fake.requests.lastWhere((r) => r.opcode == kOpDpSet);
      expect(set.address, kUD, reason: 'to that node (element 0)');
      expect(set.params, [0x01, 0xA5, 0x00, 0x00, 0x00, 0x00]);
      expect(dpRequests(c.fake).sublist(2), ['SET 0050 0xA501 = 0']);
      expect(tileValue(tester, 'Corridor lock'), 'Free');
      expect(find.byKey(const ValueKey('corridor-release')), findsNothing, reason: 'free: nothing to release');
      expect(find.text('Room 101 door: the corridor lock is released - its own keys can open its configuration window '
          'now.'), findsOneWidget);

      // its KTH takes it again (its claim after the 10 minutes): the page follows the publication
      fw.publish(kUD, kDpCorridorLock, kCorridorLocked);
      await pumpFor(tester, 200);
      expect(tileValue(tester, 'Corridor lock'), 'Locked');
      expect(find.byKey(const ValueKey('corridor-release')), findsOneWidget);
      expect(dpSets(c.fake), [(kDpCorridorLock, kCorridorFree)], reason: 'one SET, of 0');
      await closeApp(tester, c);
    });

    testWidgets('a release without any answer: the SET, one DP GET, an error toast - the page stays as it was, no crash; '
        'without a link Release is disabled; a board not known as a corridor panel gets nothing', (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kD, kUD), 'Room 101 door');
      await c.addBoard(v090Board(kP, kUP), 'Room 101 lights');
      fw.shows[kUD] = {kDpCorridorLock: kCorridorLocked};
      fw.shows[kUP] = {};
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kD))));
      await settle(tester);
      fw.silent.add(kUD);
      await tester.tap(find.byKey(const ValueKey('corridor-release')));
      await pumpFor(tester, 400);
      await tester.tap(find.text('Release'));
      await pumpFor(tester, 300);
      expect(find.text('Releasing...'), findsOneWidget);
      await pumpFor(tester, 4800);
      expect(dpRequests(c.fake).sublist(2), ['SET 0050 0xA501 = 0', 'GET 0050 0xA501']);
      expect(find.text('Room 101 door did not answer - its corridor lock is not known. Try again.'), findsOneWidget);
      expect(tileValue(tester, 'Corridor lock'), 'Locked');
      expect(find.text('Release lock'), findsOneWidget, reason: 'it can be tried again');
      expect(tester.takeException(), isNull);

      c.link = ProxyConnectionState.disconnected;
      c.notifyAppListeners();
      await tester.pump();
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('corridor-release'))).onPressed, isNull);
      c.link = ProxyConnectionState.connected;

      // the controller sends nothing to a board it does not know as a corridor panel
      await openBoardPage(tester, c, kP);
      final before = c.fake.requests.length;
      final result = await c.releaseCorridorLock(kP);
      expect(result.outcome, CorridorReleaseOutcome.notCorridor);
      expect(c.fake.requests.length, before);
      expect(dpSets(c.fake), everyElement((kDpCorridorLock, kCorridorFree)), reason: 'SET 1 never sent');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================
  group('4 no request storm', () {
    testWidgets('a board older than 0.9.0 is asked nothing; a 2M with 0.9.0 once - its "not shown" answers are kept '
        '(another page open, a reconnect) until its MAP changes; a KTH\'s values are read again after a reconnect '
        '(never its lock)', (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      final p = v090Board(kP, kUP);
      await c.addBoard(p, 'Room 101 lights');
      await c.addBoard(v090Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      fw.shows[kUP] = {};
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1};

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await settle(tester);
      expect(find.byKey(const ValueKey('hotel-card')), findsNothing, reason: 'the page of 1.4.0');
      expect(dpRequests(c.fake), isEmpty, reason: 'V0.8.0: nothing asked');

      await openBoardPage(tester, c, kP);
      expect(dpRequests(c.fake), ['GET 0060 0xA401', 'GET 0060 0xA501']);
      expect(c.hotelViewOf(kP).isHotel, isFalse);
      await openBoardPage(tester, c, kP);
      expect(dpRequests(c.fake).length, 2, reason: 'the "not shown" answers are kept');
      c.hotel.linkEpoch++; // a reconnect
      await openBoardPage(tester, c, kP);
      expect(dpRequests(c.fake).length, 2, reason: 'across connects too');
      // a new program or firmware (the MAP the configurator stores at the next connect): asked again
      p.setMapFirmware(const [0, 9, 1]);
      await c.store.noteMap(kP, KiplDeviceMap.fromPages(p.mapPages)!);
      await openBoardPage(tester, c, kP);
      expect(dpRequests(c.fake).sublist(2), ['GET 0060 0xA401', 'GET 0060 0xA501']);

      await openBoardPage(tester, c, kK);
      expect(dpRequests(c.fake).sublist(4), ['GET 0040 0xA401', 'GET 0040 0x0301']);
      await openBoardPage(tester, c, kK);
      expect(dpRequests(c.fake).length, 6, reason: 'known in this connect');
      c.hotel.linkEpoch++; // a reconnect: statuses may have been missed meanwhile
      await openBoardPage(tester, c, kK);
      expect(dpRequests(c.fake).sublist(6), ['GET 0040 0xA401', 'GET 0040 0x0301']);
      expect(dpRequests(c.fake), isNot(contains('GET 0040 0xA501')), reason: 'a KTH has no corridor lock');

      // a page that stays open asks once more after a reconnect - not at every redraw
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester);
      for (var i = 0; i < 5; i++) {
        c.notifyAppListeners();
        await tester.pump();
      }
      expect(dpRequests(c.fake).length, 8);
      c.hotel.linkEpoch++;
      c.notifyAppListeners();
      await settle(tester);
      expect(dpRequests(c.fake).sublist(8), ['GET 0040 0xA401', 'GET 0040 0x0301']);
      await closeApp(tester, c);
    });

    testWidgets('no answer is no "not shown": 2 attempts of 3 s, nothing more asked of that board in the same read, '
        '"no answer" on the page - and asked again at the next page open; nothing without a link', (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1};
      fw.silent.add(kUK);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester, seconds: 8);
      expect(dpRequests(c.fake), ['GET 0040 0xA401', 'GET 0040 0xA401'], reason: '2 attempts, then nothing more');
      expect(tileValue(tester, 'Key card'), 'No answer');
      // (not asked after the key card got no answer; the silent board is offline on V2's page)
      expect(tileValue(tester, 'Main power'), 'Unknown');
      await tester.pumpWidget(appOf(c, const SizedBox()));
      fw.silent.clear();
      await openBoardPage(tester, c, kK);
      expect(dpRequests(c.fake).sublist(2), ['GET 0040 0xA401', 'GET 0040 0x0301']);
      expect(c.hotelViewOf(kK).keyCardText, 'Key card: in');

      c.link = ProxyConnectionState.disconnected;
      c.hotel.linkEpoch++;
      final before = c.fake.requests.length;
      await openBoardPage(tester, c, kK);
      await c.readHotelStates(kK, refresh: true);
      expect(c.fake.requests.length, before, reason: 'no link: nothing');
      expect(c.mayReadHotel(kK), isFalse);
      await closeApp(tester, c);
    });

    testWidgets('the refresh of the card reads everything again (the KTH: key card + main power; the corridor panel: '
        'key card + lock); a board that publishes a DP it answered "not shown" before is taken at once - no request',
        (tester) async {
      phone(tester);
      final (c, fw) = await hotelController();
      await c.addBoard(v090Board(kK, kUK), 'KIPL-KTH-A1B2C3');
      await c.addBoard(v090Board(kD, kUD), 'Room 101 door');
      await c.addBoard(v090Board(kP, kUP), 'Room 101 lights');
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1};
      fw.shows[kUD] = {kDpCorridorLock: kCorridorFree};
      fw.shows[kUP] = {};

      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester);
      expect(dpRequests(c.fake).length, 2);
      fw.shows[kUK]![kDpKeyCard] = kKeyCardNone; // (a change this phone did not hear)
      await pullToRefresh(tester); // 1.7.0: V2's page - pull down (the 1.5.0 card had a refresh button)
      await settle(tester);
      expect(dpRequests(c.fake).sublist(2), ['GET 0040 0xA401', 'GET 0040 0x0301']);
      expect(tileValue(tester, 'Key card'), 'No card');

      // (the page of another board in the same place of the tree: the card's state is the KTH's - it asks for this one)
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kD))));
      await settle(tester);
      expect(dpRequests(c.fake).sublist(4), ['GET 0050 0xA401', 'GET 0050 0xA501']);
      expect(tileValue(tester, 'Corridor lock'), 'Free');
      expect(find.byKey(const ValueKey('corridor-release')), findsNothing, reason: 'free: no Release');
      await pullToRefresh(tester);
      await settle(tester);
      expect(dpRequests(c.fake).sublist(6), ['GET 0050 0xA401', 'GET 0050 0xA501']);

      // the 2M is programmed as a corridor panel (Glide): it restarts and publishes its lock - taken without a request
      await openBoardPage(tester, c, kP);
      expect(c.hotelViewOf(kP).isHotel, isFalse);
      final asked = dpRequests(c.fake).length;
      fw.publish(kUP, kDpCorridorLock, kCorridorLocked);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kP))));
      await settle(tester);
      expect(tileValue(tester, 'Corridor lock'), 'Locked');
      expect(c.isCorridorPanel(kP), isTrue);
      expect(dpRequests(c.fake).length, asked, reason: 'the publication is the answer');
      expect(dpSets(c.fake), isEmpty, reason: 'nothing was released: no SET at all');
      await closeApp(tester, c);
    });
  });
}
