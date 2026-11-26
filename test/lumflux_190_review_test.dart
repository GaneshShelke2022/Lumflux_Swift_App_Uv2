// lumflux_190_review_test.dart - Lumflux Swift 1.9.0 review fixes (30-Oct-2026, review lumflux_190 of the GreatWhite site
// release, GWE_V094_site_design.md L-1 .. L-8):
//   1 L190-1 the board's two statuses per Set - a tap right after another one gets no false "did not switch";
//   2 L190-2 / L190-4 the out-of-step check: the owner's board asked too, one check per key-only board, a fresh board
//     not asked again, put off while a command runs, its GETs told to the session;
//   3 L190-3 / L190-9 a key-only tile whose owner does not serve it (unreachable, gone from the room) shows its own
//     board's report, unmarked; it follows the owner again when the owner is back;
//   4 L190-5 a DND tap in a room the phone believes vacant is sent (the card is in: it switches);
//   5 L190-6 a master press whose lights did not report asks DP 0x0205 again;
//   6 L190-7 a remembered proxy that cannot be connected is forgotten (the link and the link box);
//   7 L190-10 / L190-11 / L190-12 / L190-13 the AD IO publications' count, the weather refresh, the Master caption at
//     360 dp, the bulk Set's wait;
//   8 the re-check fixes (FIX_lumflux_2): recheck-lumflux-1 a key-only tile keeps its own command's target (no owner,
//     an owner that does not serve it; tap, slider, All ON) - the engine tells it with the element busy;
//     recheck-lumflux-2 the late statuses of a Set that ended unanswered (superseded, no answer) are not the next Set's
//     answer - within that Set's wait + 1 s, until a later Set is confirmed; FIX_lumflux_3 (recheck2-lumflux-1): the
//     window is held through the next Set's first wait and 1 s past each status it excused (a tap ON then an OFF
//     tapped within ON's first wait, every status up to 2.4 s late), an ended window stays closed, the retry still
//     judges a refusal answered as late; FIX_lumflux_4 (recheck3-lumflux-1): a Set confirmed on its retry keeps that
//     window too (its retry's answer comes after the 1 s copy window: a tap OFF after ON's first wait, after a Room ON
//     entry), not longer; recheck3-lumflux-n1: the 1 s hold for the other copy is kept (a pass spreads a pair);
//     FIX_lumflux_5 (recheck4-lumflux-1): a bulk Set confirmed on its retry keeps it its latency + 1 s after its retry
//     (Room ON, then Room OFF with every status 2.6 .. 3.95 s late, or a tap OFF) - more than a tap's 2.2 s.
// The changed expectations of test/lumflux_190_test.dart (L190-1, -2, -3, -5, -8) are listed in its header. Proved by
// the mutations of Tests/build/session_20261030_gwe/work_lumflux/mutate_190.py (rows R* and RC*: each undoes one fix in
// one source spot; this file - or lumflux_190_test.dart - must then fail on an assertion).

import 'dart:async';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_level_map.dart' show kCurtainOpen, kCurtainStop, levelForDevice;
import 'package:ble_mesh_app/mesh/mesh_groups.dart';
import 'package:ble_mesh_app/mesh/mesh_link.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/services/weather_service.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/components/hotel_status.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show BleMeshManager, ProvisionedMeshNode;

import 'fake_mesh_requests.dart';
import 'input_node_test.dart' show InHarness, kIn, kInUuid;
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show addRoom, appOf, closeApp, openMemoryBoxes, phone;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show DpFirmware, dpRequests, kK, kP, kUK, kUP;
import 'lumflux_180_test.dart' show v093Board;
import 'lumflux_190_test.dart' show SiteController, kGuest, kMirror, kOwnerEl, statesA, statesB, tileAt;
import 'mesh_link_test.dart' show FakeLinkBackend, LinkHarness, SessionHarness, advert, kUuid, ms, sec;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;
import 'segoe_font.dart';

/// Review fix L190-4: a session whose STATES notes are recorded (the out-of-step check tells it its GETs).
class SpySession extends MeshLinkSession {
  SpySession({required super.requests, required super.configurator, required super.nodeUuids});

  final List<String> noted = [];

  @override
  void noteStatesAsked(String uuid) {
    noted.add(normalizeNodeUuid(uuid));
    super.noteStatesAsked(uuid);
  }
}

/// [SiteController] whose session is a [SpySession] on the fakes.
class ReviewSite extends SiteController {
  ReviewSite({super.now});

  @override
  MeshLinkSession createSession() => SpySession(
        requests: fake,
        configurator: NodeConfigurator(requests: fake, store: store),
        nodeUuids: () async => [for (final n in provisionedNodes) n.uuid],
      );

  SpySession get spy => session as SpySession;
}

Future<ReviewSite> reviewSite(WidgetTester tester) async {
  await openMemoryBoxes();
  final c = ReviewSite(now: () => tester.binding.clock.now());
  await c.initHive();
  c.engine
    ..onTileChanged = c.onEngineTileChanged
    ..onReported = c.noteReported;
  return c;
}

/// Board A (lamps 1..4, lamp 9 key-only at element 5) and board B (lamp 9's relay, element 1; scene 1) in Guest 101 -
/// lumflux_190_test.dart's keyOnlyRoom on a [ReviewSite].
Future<ReviewSite> keyOnlyRoom(WidgetTester tester) async {
  final c = await reviewSite(tester);
  await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0), (kDevSwitch, 3, 1), (kDevSwitch, 4, 1),
    (kDevSwitch, 9, kMapModuleNoRelay)]), 'Living left');
  await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 9, 0), (kDevScene, 1, 7)]), 'Living right');
  await addRoom(c, kGuest, 'Guest 101', boards: [kA, kB]);
  c.setTiles([...tilesA(), ...tilesB()]);
  return c;
}

/// A KTH (master lights [lights]) and a 2M in Guest 101 (lumflux_190_test.dart's masterRoom).
Future<(ReviewSite, DpFirmware)> masterRoom(WidgetTester tester, int lights) async {
  final c = await reviewSite(tester);
  final fw = DpFirmware(c.fake);
  await c.addBoard(v093Board(kK, kUK), 'KIPL-KTH-A1B2C3');
  await c.addBoard(v093Board(kP, kUP), 'KIPL-2M-0000F6');
  await addRoom(c, kGuest, 'Guest 101', boards: [kK, kP]);
  fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1, kDpMasterLights: lights};
  unawaited(c.readHotelStates(kK));
  unawaited(c.readMasterLights(kK));
  await settle(tester, seconds: 2);
  return (c, fw);
}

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

  // ===============================================================================================================
  group('1 L190-1 the board\'s two statuses per Set', () {
    testWidgets('lamp ON, then OFF 120 ms later: no problem text, both sent once, the tile off (1.9.0: "Lamp 1 did not '
        'switch")', (tester) async {
      final c = await keyOnlyRoom(tester);
      final lamp1 = tileAt(c, kUA + 1);
      // the board publishes the change, then answers the Set 150 ms later; OFF comes late (the room messages go first)
      c.fake.onRequest = (r) {
        if (r.kind != 'onOffSet') return;
        final first = Duration(milliseconds: r.onOff! ? 100 : 480);
        c.fake.later(first, () => c.fake.emitOnOff(r.address!, r.onOff!));
        c.fake.later(first + const Duration(milliseconds: 150), () => c.fake.emitOnOff(r.address!, r.onOff!));
      };
      final problems = <String>[];
      unawaited(c.setLampOnOff(lamp1, true, onProblem: problems.add));
      await tester.pump(const Duration(milliseconds: 120));
      unawaited(c.setLampOnOff(lamp1, false, onProblem: problems.add));
      await settle(tester, seconds: 2);
      expect(problems, isEmpty, reason: 'the ON answer at 250 ms is the ON Set\'s second copy, not the OFF Set\'s answer');
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUA + 1)} on', 'onOffSet ${h4(kUA + 1)} off']);
      expect(lamp1.displayOn, isFalse);
      await closeApp(tester, c, wait: Duration.zero);
    });
  });

  // ===============================================================================================================
  group('2 L190-2 / L190-4 the out-of-step check', () {
    testWidgets('the owner\'s publication was lost (the phone has its relay off), the key-only board reports on, both '
        'boards\' STATES say on: no mark, no count, the owner healed; the GETs told to the session', (tester) async {
      final c = await keyOnlyRoom(tester);
      c.fake.nodes[normalizeNodeUuid(kA)]!.statesPage = statesA(on: true);
      c.fake.nodes[normalizeNodeUuid(kB)]!.statesPage = statesB(on: true);
      final mirror = tileAt(c, kMirror);
      final owner = tileAt(c, kOwnerEl);
      c.fake.emitOnOff(kOwnerEl, false); // what the phone last heard of the relay
      await tester.pump();
      c.fake.emitOnOff(kMirror, true); // a key press on B switched it on - B's publication lost, A followed (S-1 / S-2)
      await tester.pump();
      expect(c.outOfStepAt(mirror), isNotNull);
      await settle(tester, seconds: 3);
      expect(c.fake.texts({'statesGet'}), ['statesGet ${h4(kUA)} p0', 'statesGet ${h4(kUB)} p0'],
          reason: 'the key-only board and the owner\'s board');
      expect(mirror.outOfStep, isFalse, reason: '1.9.0 asked A only and marked the panel that was right');
      expect(c.outOfStepCount(kA), 0);
      expect(owner.onOff, isTrue, reason: 'the owner\'s answer healed the phone\'s stale truth');
      expect(mirror.displayOn, isTrue);
      expect(c.spy.noted, [normalizeNodeUuid(kA), normalizeNodeUuid(kB)], reason: 'the page GET\'s 10 s counts them');
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('two key-only lamps of one board out of step 300 ms apart: ONE STATES GET of it and one of the owners\' '
        'board decide both (1.9.0: a GET per tile), both marked and counted', (tester) async {
      final c = await reviewSite(tester);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 8, kMapModuleNoRelay),
        (kDevSwitch, 9, kMapModuleNoRelay)]), 'Bed left');
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 8, 0), (kDevSwitch, 9, 0)]), 'Bed right');
      await addRoom(c, kGuest, 'Guest 101', boards: [kA, kB]);
      final k8 = tile(kA, kUA, 2, number: 8, module: kMapModuleNoRelay);
      final k9 = tile(kA, kUA, 3, number: 9, module: kMapModuleNoRelay);
      c.setTiles([
        tile(kA, kUA, 1, module: 0), k8, k9, //
        tile(kB, kUB, 1, number: 8, module: 0), tile(kB, kUB, 2, number: 9, module: 0),
      ]);
      c.fake.nodes[normalizeNodeUuid(kA)]!.statesPage = const [0, 1, 1, 3, 0x02, 0, 0, 0x02, 0, 0, 0x02, 0, 0];
      c.fake.nodes[normalizeNodeUuid(kB)]!.statesPage = const [0, 1, 1, 2, 0x03, 0, 0, 0x03, 0, 0];
      c.fake.emitOnOff(kUB + 1, true);
      c.fake.emitOnOff(kUB + 2, true);
      c.fake.emitOnOff(kUA + 2, false);
      await tester.pump(const Duration(milliseconds: 300));
      c.fake.emitOnOff(kUA + 3, false);
      await tester.pump(const Duration(milliseconds: 1100));
      expect(c.fake.texts({'statesGet'}), isEmpty);
      await settle(tester, seconds: 3);
      expect(c.fake.texts({'statesGet'}), ['statesGet ${h4(kUA)} p0', 'statesGet ${h4(kUB)} p0'],
          reason: 'lamp 9 (300 ms later) is decided by the same, fresh answers');
      expect([k8.outOfStep, k9.outOfStep], [true, true]);
      expect(c.outOfStepCount(kA), 2);
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('a board whose element reported after the tile began to differ (a page\'s STATES) is not asked again',
        (tester) async {
      final c = await keyOnlyRoom(tester);
      c.fake.nodes[normalizeNodeUuid(kA)]!.statesPage = statesA(on: false);
      final mirror = tileAt(c, kMirror);
      c.fake.emitOnOff(kOwnerEl, true);
      c.fake.emitOnOff(kMirror, false);
      await tester.pump(const Duration(milliseconds: 500));
      c.fake.emitVendor(kUB, kOpStatesStatus, statesB(on: true)); // the room page's STATES of B came meanwhile
      await settle(tester, seconds: 2);
      expect(c.fake.texts({'statesGet'}), ['statesGet ${h4(kUA)} p0'], reason: 'B\'s snapshot is fresh');
      expect(mirror.outOfStep, isTrue);
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('the check is put off while a command runs (the boards differ for a moment by design), then made',
        (tester) async {
      final c = await keyOnlyRoom(tester);
      c.fake.nodes[normalizeNodeUuid(kA)]!.statesPage = statesA(on: false);
      c.fake.nodes[normalizeNodeUuid(kB)]!.statesPage = statesB(on: true);
      final mirror = tileAt(c, kMirror);
      c.fake.emitOnOff(kOwnerEl, true);
      c.fake.emitOnOff(kMirror, false);
      await tester.pump(const Duration(milliseconds: 1000));
      unawaited(c.setLampOnOff(tileAt(c, kUA + 1), true)); // no answer: it runs 2 x 1.2 s
      await tester.pump(const Duration(milliseconds: 1000));
      expect(c.fake.texts({'statesGet'}), isEmpty, reason: 'no GET into the air of a running command');
      expect(mirror.outOfStep, isFalse);
      await settle(tester, seconds: 3);
      expect(c.fake.texts({'statesGet'}), hasLength(2), reason: 'once the command ended');
      expect(mirror.outOfStep, isTrue);
      await closeApp(tester, c, wait: Duration.zero);
    });

    test('the session counts a STATES GET the app sent itself for the page GET\'s 10 s', () {
      fakeAsync((async) {
        final h = SessionHarness(async);
        h.session.onConnected();
        async.elapse(sec(11));
        h.session.noteStatesAsked(kUuid);
        int? sent;
        h.session.askStatesOf([kUuid]).then((n) => sent = n);
        async.elapse(ms(10));
        expect(sent, 0, reason: 'asked a moment ago');
        async.elapse(sec(10));
        h.session.askStatesOf([kUuid]).then((n) => sent = n);
        async.elapse(ms(10));
        expect(sent, 1);
        h.session.onDisconnected();
      });
    });
  });

  // ===============================================================================================================
  group('3 L190-3 / L190-9 a key-only tile whose owner does not serve it', () {
    testWidgets('its owner becomes unreachable: it shows its own board\'s report, its copied pending target goes; the '
        'owner back: it follows the owner again', (tester) async {
      final c = await keyOnlyRoom(tester);
      final mirror = tileAt(c, kMirror);
      final owner = tileAt(c, kOwnerEl);
      c.fake.emitOnOff(kOwnerEl, false);
      c.fake.emitOnOff(kMirror, true);
      await tester.pump();
      expect(mirror.onOff, isFalse, reason: 'the owner\'s truth while it serves');
      unawaited(c.setLampOnOff(owner, true)); // no answer: the owner's command runs, its target copied to the mirror
      await tester.pump(const Duration(milliseconds: 100));
      expect(mirror.pendingOnOff, isTrue);
      c.reach[normalizeNodeUuid(kB)] = NodeReach.unreachable;
      c.session.onReachChanged!(kB, NodeReach.unreachable);
      expect(mirror.displayOn, isTrue, reason: 'its own board\'s report');
      expect(mirror.pendingOnOff, isNull, reason: 'the owner\'s target is not its own');
      expect(c.outOfStepAt(mirror), isNull);
      c.reach[normalizeNodeUuid(kB)] = NodeReach.active;
      c.session.onReachChanged!(kB, NodeReach.active);
      expect(mirror.onOff, owner.onOff, reason: 'the owner serves it again');
      await closeApp(tester, c);
    });

    testWidgets('its owner\'s board leaves the room: the mark goes at once and it shows its own report', (tester) async {
      final c = await keyOnlyRoom(tester);
      c.fake.nodes[normalizeNodeUuid(kA)]!.statesPage = statesA(on: false);
      c.fake.nodes[normalizeNodeUuid(kB)]!.statesPage = statesB(on: true);
      final mirror = tileAt(c, kMirror);
      c.fake.emitOnOff(kOwnerEl, true);
      c.fake.emitOnOff(kMirror, false);
      await settle(tester, seconds: 2);
      expect(mirror.outOfStep, isTrue);
      expect(mirror.onOff, isTrue, reason: 'the owner\'s truth');
      await c.assignBoardToRoom(kB, kFav);
      expect(mirror.outOfStep, isFalse, reason: '1.9.0 kept the mark until the tile\'s own board reported again');
      expect(mirror.onOff, isFalse, reason: 'its own report');
      expect(c.outOfStepAt(mirror), isNull);
      await closeApp(tester, c); // the room link job of the move runs out
    });
  });

  // ===============================================================================================================
  group('4 L190-5 DND', () {
    testWidgets('the phone heard "vacant" last but the card is in (that publication was lost): the DND tap is sent and '
        'switches, no problem text (1.9.0 refused it without sending)', (tester) async {
      final c = await reviewSite(tester);
      final fw = DpFirmware(c.fake);
      await c.addBoard(v093Board(kK, kUK, const [(kDevDoNotDisturb, 1, 7)]), 'KIPL-KTH-A1B2C3');
      await addRoom(c, kGuest, 'Guest 101', boards: [kK]);
      final dnd = tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: false, label: 'Do not disturb');
      c.setTiles([dnd]);
      c.answerOnOff(); // the KTH takes it: its room is occupied
      fw.shows[kUK] = {kDpKeyCard: kKeyCardNone, kDpOccupancy: 0};
      unawaited(c.readHotelStates(kK));
      await settle(tester, seconds: 2);
      expect(c.roomVacantFor(kK), isTrue, reason: 'what the phone heard last');
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1}; // the guest came in; that publication was lost
      final problems = <String>[];
      bool? ok;
      unawaited(c.setLampOnOff(dnd, true, onProblem: problems.add).then((r) => ok = r));
      await settle(tester, seconds: 1);
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUK + 1)} on']);
      expect(ok, isTrue);
      expect(problems, isEmpty);
      expect(dnd.displayOn, isTrue);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('5 L190-6 the master press without its lights', () {
    testWidgets('the 0x0205 publication of the press was lost: after 3 s DP 0x0205 is asked again and the tile shows the '
        'board\'s lights (1.9.0 kept "Lights: on" and predicted the next press from it)', (tester) async {
      final (c, fw) = await masterRoom(tester, 1);
      unawaited(c.pressRoomMaster(kGuest));
      await settle(tester, seconds: 1);
      expect(c.masterGoingOf(kK), isFalse, reason: 'going off');
      fw.shows[kUK]![kDpMasterLights] = 2; // dark and held - published, but lost on the way (count 0)
      final from = c.fake.requests.length;
      await settle(tester, seconds: 3);
      expect(c.masterGoingOf(kK), isNull);
      expect(dpRequests(c.fake, from: from), contains('GET ${h4(kUK)} 0x0205'));
      expect(c.masterLightsOf(kK).value, 2);
      expect(hotelMasterTile(c.masterLightsOf(kK), online: true).caption, startsWith(kMasterHeldText));
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('6 L190-7 the remembered proxy', () {
    test('every connect to the remembered proxy failed: it is forgotten and told; the next scan takes the strongest board',
        () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        final failed = <String>[];
        h.link.onProxyFailed = (p) => failed.add(p.id);
        h.link.rememberedProxyId = 'aa:00:00:00:00:07';
        h.backend.connectScript.addAll([StateError('133'), StateError('133'), StateError('133')]);
        h.link.connectTo(maxScan: sec(30));
        async.elapse(ms(100));
        h.backend.advertise(advert('AA:00:00:00:00:07', rssi: -75));
        async.elapse(sec(10));
        expect(h.link.isConnected, isFalse);
        expect(h.link.rememberedProxyId, isNull);
        expect(failed, ['AA:00:00:00:00:07']);
        h.link.connectTo(maxScan: sec(30));
        async.elapse(ms(100));
        h.backend.advertise(advert('AA:00:00:00:00:07', rssi: -75));
        h.backend.advertise(advert('AA:00:00:00:00:01', rssi: -50));
        async.elapse(sec(5));
        expect(h.link.proxy!.id, 'AA:00:00:00:00:01', reason: '1.9.0 ended every scan at the remembered board');
        expect(h.link.rememberedProxyId, 'AA:00:00:00:00:01');
      });
    });

    testWidgets('the link box forgets a stored proxy that failed (another one stays)', (tester) async {
      await openMemoryBoxes();
      final box = await Hive.openBox<Map>(kLinkBoxName, bytes: Uint8List(0));
      await box.put('lastProxy', {'id': 'AA:00:00:00:00:42'});
      final c = MeshController(
        store: NodeConfigStore(MapNodeConfigBackend()),
        inputBackend: MapInputNodeBackend(),
        meshSceneBackend: MapMeshSceneBackend(),
        linkBackend: FakeLinkBackend(() => Duration.zero),
        bleStatusStream: const Stream<BleStatus>.empty(),
        groupBackend: MapGroupBackend(),
        linkBox: box,
      );
      expect(c.meshLink.onProxyFailed, isNotNull, reason: 'the controller listens');
      c.meshLink.onProxyFailed!(const ProxyAdvert(id: 'AA:00:00:00:00:43'));
      await tester.pump();
      expect(box.get('lastProxy'), {'id': 'AA:00:00:00:00:42'}, reason: 'not the stored one');
      c.meshLink.onProxyFailed!(const ProxyAdvert(id: 'aa:00:00:00:00:42'));
      await tester.pump();
      expect(box.get('lastProxy'), isNull);
      await closeApp(tester, c, wait: Duration.zero);
    });
  });

  // ===============================================================================================================
  group('7 L190-10 .. L190-13', () {
    test('L190-10: the AD IO Module\'s client and sensor publications record their count (1) - the diagnostics no longer '
        'say "before 1.9.0"', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.run(() => h.store.ensureGeneration(kInUuid, kIn));
        expect(h.run(() => h.service.setDefaultGroup(kInUuid, 0xC005)), isEmpty);
        expect(h.run(() => h.service.setSensorPublication(kInUuid, true)), isEmpty);
        final rec = h.store.record(kInUuid)!;
        expect(rec.publication(0, kSigGenericOnOffClient)!.retransmit, kInputPublishRetransmitCount);
        expect(rec.publication(0, kSigSceneClient)!.retransmit, kInputPublishRetransmitCount);
        expect([for (var e = 1; e <= 12; e++) rec.publication(e, kSigSensorServer)!.retransmit],
            everyElement(kInputPublishRetransmitCount));
      });
    });

    testWidgets('L190-11: Home\'s 15-minute refresh fetches anew although the kept result is 5 s younger (1.9.0: every 30 '
        'minutes)', (tester) async {
      WeatherService.resetForTest();
      addTearDown(WeatherService.resetForTest);
      var fetched = 0;
      WeatherService.now = () => tester.binding.clock.now();
      WeatherService.fetcher = ({required bool askPermission}) async {
        fetched++;
        await Future<void>.delayed(const Duration(seconds: 5)); // GPS and HTTP
        return WeatherData(
            tempC: 24, condition: 'Clear', icon: Icons.wb_sunny_outlined, humidity: 50, windSpeedKmH: 8,
            locationName: 'Bhubaneswar');
      };
      final c = await roomController();
      phone(tester);
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(seconds: 6));
      expect(fetched, 1);
      await tester.pump(WeatherService.cacheFor - const Duration(seconds: 6) + const Duration(milliseconds: 10));
      expect(fetched, 2, reason: 'the tick at 15:00 - the result kept since 0:05 must not keep the card for 15 more min');
      await closeApp(tester, c);
    });

    testWidgets('L190-12: the KTH\'s Master caption "holding the room off - tap: every light on" is whole on a 360 dp '
        'phone at text scale 1.2', (tester) async {
      final (c, _) = await masterRoom(tester, 2);
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester, seconds: 2);
      const caption = '$kMasterHeldText - tap: every light on';
      expect(find.text(caption), findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(find.text(caption));
      expect(paragraph.didExceedMaxLines, isFalse, reason: 'one line cut it to "... tap: every light o..."');
      await closeApp(tester, c);
    });

    test('L190-13: a bulk Set waits 2000 ms per attempt (its board\'s queue is long), a tap 1200 ms', () {
      expect(kBulkStatusWait, const Duration(milliseconds: 2000));
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 30)).now);
        final a = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x11, onOff: false);
        final b = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x12, onOff: false);
        engine.setTiles([a, b]);
        // the first status comes 1.5 s after the Set (8 lamps' PDUs ahead of it in the board's radio queue)
        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') fake.later(ms(1500), () => fake.emitOnOff(r.address!, r.onOff!));
        };
        BulkResult? bulk;
        engine.bulkOnOff([(a, true)]).then((r) => bulk = r);
        async.elapse(ms(3000));
        expect(bulk!.results.single.outcome, CommandOutcome.ok);
        expect(bulk!.results.single.attempts, 1, reason: '1.9.0 retried it at 1200 ms - one more Set into that air');
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on']);
        CommandResult? tap;
        engine.setOnOff(b, true).then((r) => tap = r);
        async.elapse(ms(4000));
        expect(tap!.attempts, 2, reason: 'a tap keeps kSetStatusWait');
      });
    });
  });

  // ===============================================================================================================
  group('8 the re-check fixes (FIX_lumflux_2 .. FIX_lumflux_5)', () {
    CommandEngine engineOf(FakeAsync async, FakeMeshRequests fake) =>
        CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 30)).now);
    BasicCommandTile lamp() => BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x11, onOff: false);

    // ---- recheck-lumflux-1: a key-only tile's own command keeps its target
    test('recheck-lumflux-1: the engine tells a command\'s target with its element busy - a tap, a slider, a bulk entry '
        '(the app keeps that target; it drops only one it copied to an idle tile)', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final dimmer = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x12, deviceType: kDevDimmer,
            hasLevel: true, levelSetOk: true, levelMax: 10, onOff: false);
        final other = BasicCommandTile(nodeUnicastAddress: 0x20, elementAddress: 0x21, onOff: false);
        final t = lamp();
        engine.setTiles([t, dimmer, other]);
        final told = <String>[];
        engine.onTileChanged = (tile) {
          if (tile.pendingOnOff != null || tile.pendingValue != null) {
            told.add('${h4(tile.elementAddress)} busy ${engine.isBusy(tile.elementAddress)}');
          }
        };
        engine.setOnOff(t, true);
        engine.setValue(dimmer, 7);
        engine.bulkOnOff([(other, true)]);
        expect(told, ['0011 busy true', '0012 busy true', '0021 busy true'],
            reason: 'FIX_lumflux_1 told each target before its job existed - the app dropped a key-only tile\'s own');
        async.elapse(sec(6));
      });
    });

    testWidgets('recheck-lumflux-1: a key-only lamp and dimmer of a board in no room (commissioning) - the tap, the '
        'slider and All ON keep their own target and show the pending look after 300 ms while the board does not answer',
        (tester) async {
      final c = await reviewSite(tester);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0), (kDevSwitch, 3, 1), (kDevSwitch, 4, 1),
        (kDevSwitch, 9, kMapModuleNoRelay), (kDevDimmer, 1, kMapModuleNoRelay)]), 'Living left');
      final dimmer = tile(kA, kUA, 6, type: kDevDimmer, number: 1, module: kMapModuleNoRelay, on: true)
        ..hasLevel = true
        ..levelSetOk = true
        ..levelMax = 10
        ..level = levelForDevice(kDevDimmer, 0, 10, 3);
      c.setTiles([...tilesA(), dimmer]);
      final k = tileAt(c, kMirror);
      expect([k.keyOnly, dimmer.keyOnly], [true, true]);
      expect([c.ownerTileOf(k), c.ownerTileOf(dimmer)], [null, null], reason: 'their board is in no room');
      // no answers: each command runs 2 x 1.2 s
      unawaited(c.setLampOnOff(k, true));
      unawaited(c.setLampValue(dimmer, 7));
      await tester.pump(const Duration(milliseconds: 10));
      expect(k.pendingOnOff, isTrue, reason: 'the tap\'s own target (FIX_lumflux_1 dropped it at the tap)');
      expect(k.displayOn, isTrue);
      expect(dimmer.pendingValue, 7);
      expect(dimmer.displayValue, 7, reason: 'the slider stays where it was let go (it snapped back to 3)');
      await tester.pump(const Duration(milliseconds: 300));
      expect([c.showsPending(k), c.showsPending(dimmer)], [true, true]);
      await tester.pump(const Duration(seconds: 3));
      expect([k.pendingOnOff, dimmer.pendingValue], [null, null], reason: 'no answer: the commands ended');
      expect(c.fake.texts({'onOffSet', 'levelSet'}), [
        'onOffSet ${h4(kMirror)} on', 'levelSet ${h4(kUA + 6)} ${levelForDevice(kDevDimmer, 0, 10, 7)}', //
        'onOffSet ${h4(kMirror)} on', 'levelSet ${h4(kUA + 6)} ${levelForDevice(kDevDimmer, 0, 10, 7)}',
      ]);
      // All ON (Favorites' Quick Actions): an entry of the bulk
      unawaited(c.setAllLamps(true));
      await tester.pump(const Duration(milliseconds: 10));
      expect(k.pendingOnOff, isTrue, reason: 'the bulk entry\'s own target');
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.showsPending(k), isTrue);
      await closeApp(tester, c);
    });

    testWidgets('recheck-lumflux-1: a key-only lamp whose owner is unreachable (the fallback route): its tap keeps its '
        'target and the pending look until its own board answers, then it shows that answer', (tester) async {
      final c = await keyOnlyRoom(tester);
      final mirror = tileAt(c, kMirror);
      c.reach[normalizeNodeUuid(kB)] = NodeReach.unreachable;
      c.fake.onRequest = (r) {
        if (r.kind == 'onOffSet') c.fake.later(const Duration(milliseconds: 600), () => c.fake.emitOnOff(r.address!, r.onOff!));
      };
      unawaited(c.setLampOnOff(mirror, true));
      await tester.pump(const Duration(milliseconds: 10));
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kMirror)} on'], reason: 'to its own element');
      expect(mirror.pendingOnOff, isTrue, reason: 'its own command\'s target (FIX_lumflux_1 copied the absent owner\'s none)');
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.showsPending(mirror), isTrue);
      await tester.pump(const Duration(milliseconds: 400));
      expect(mirror.pendingOnOff, isNull);
      expect(mirror.displayOn, isTrue, reason: 'its own board\'s answer');
      await closeApp(tester, c);
    });

    // ---- recheck-lumflux-2: the late statuses of a Set that ended unanswered
    // the board's two statuses of each OnOff Set - its publication, then its answer 150 ms later - the n-th send's
    // [delays] after it (null: none, the Set or its statuses lost); [state]: what they show (default the target)
    void answerSends(FakeMeshRequests fake, List<Duration?> delays, {bool Function(bool target)? state}) {
      var n = 0;
      fake.onRequest = (r) {
        if (r.kind != 'onOffSet') return;
        final first = n < delays.length ? delays[n] : null;
        n++;
        if (first == null) return;
        final shows = state?.call(r.onOff!) ?? r.onOff!;
        fake.later(first, () => fake.emitOnOff(0x11, shows));
        fake.later(first + ms(150), () => fake.emitOnOff(0x11, shows));
      };
    }

    test('recheck-lumflux-2: ON whose statuses come late (1350 / 1500 ms, a loaded radio queue), OFF tapped at 500 ms and '
        'reported 600 ms after its send -> ON superseded, OFF ok with one Set, no problem text (FIX_lumflux_1: OFF '
        'notApplied, "did not switch" while it did)', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        answerSends(fake, [ms(1350), ms(600)]);
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(500));
        engine.setOnOff(t, false).then(results.add);
        async.elapse(sec(6));
        expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.ok]);
        expect(results.map((r) => r.attempts), [1, 1]);
        expect(results.last.latency, ms(600));
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off']);
        expect(t.onOff, isFalse);
        expect(commandProblemText(results.last, 'Lamp 1'), isNull);
      });
    });

    test('recheck-lumflux-2: ON without an answer (two sends; the retry\'s statuses come 1.4 s late), OFF tapped right '
        'after its end -> OFF ok', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        answerSends(fake, [null, ms(1400), ms(600)]);
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(2450));
        expect(results.single.outcome, CommandOutcome.noAnswer);
        engine.setOnOff(t, false).then(results.add); // sent at once; ON's statuses at 150 and 300 ms after it
        async.elapse(sec(5));
        expect(results.map((r) => r.outcome), [CommandOutcome.noAnswer, CommandOutcome.ok],
            reason: 'FIX_lumflux_1: OFF notApplied at 2850 ms');
        expect(results.last.attempts, 1);
        expect(t.onOff, isFalse);
      });
    });

    test('recheck-lumflux-2: a Room ON entry (a bulk Set, 2 s wait) superseded by a tap OFF: its statuses 2.15 / 2.3 s '
        'late are its own up to its 2 s wait + 1 s, not the OFF Set\'s answer', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        answerSends(fake, [ms(2150), ms(600)]);
        BulkResult? bulk;
        final results = <CommandResult>[];
        engine.bulkOnOff([(t, true)]).then((r) => bulk = r);
        async.elapse(ms(500));
        engine.setOnOff(t, false).then(results.add); // sent when the bulk entry's 2 s end (superseded)
        async.elapse(sec(5));
        expect(bulk!.results.single.outcome, CommandOutcome.superseded);
        expect(results.single.outcome, CommandOutcome.ok, reason: 'the ON status at 2300 ms is the bulk Set\'s own');
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off']);
      });
    });

    test('recheck-lumflux-2: a curtain\'s Open whose statuses come late, its Stop sent at once (R2-1): the Open\'s status '
        'is not the Stop\'s answer', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final curtain = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x13, deviceType: kDevCurtain,
            hasLevel: true, levelSetOk: true, levelDp: 0x4101, levelMax: 2);
        engine.setTiles([curtain]);
        fake.onRequest = (r) {
          if (r.kind != 'levelSet') return;
          final first = r.level! > 0 ? ms(500) : ms(600);
          fake.later(first, () => fake.emitLevel(0x13, r.level!));
          fake.later(first + ms(150), () => fake.emitLevel(0x13, r.level!));
        };
        final results = <CommandResult>[];
        engine.setValue(curtain, kCurtainOpen).then(results.add);
        async.elapse(ms(300));
        engine.setValue(curtain, kCurtainStop).then(results.add);
        async.elapse(sec(4));
        expect(fake.texts({'levelSet'}), ['levelSet 0013 32767', 'levelSet 0013 0']);
        expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.ok],
            reason: 'FIX_lumflux_1: the Open\'s status 200 ms after the Stop went out ended it as notApplied');
        expect(results.last.attempts, 1);
      });
    });

    test('recheck-lumflux-2: the window ends - a status showing the unanswered ON after its wait + 1 s (FIX_lumflux_3: '
        'and after the next Set\'s first wait) is the next Set\'s answer again (here the retry\'s: notApplied, attempts 2)',
        () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        // ON lost; both OFF Sets answered with ON (refused): the first at 1350 ms (ON's window, to 2200 ms - held to
        // 2400 ms through OFF's first wait), the retry's at 2550 ms (after it)
        answerSends(fake, [null, ms(150), ms(150)], state: (_) => true);
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(500));
        engine.setOnOff(t, false).then(results.add);
        async.elapse(sec(6));
        expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.notApplied]);
        expect(results.last.attempts, 2, reason: 'found by the retry, as a refusal within L190-1\'s window');
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0011 off']);
      });
    });

    test('recheck-lumflux-2: a later Set of the element confirmed - the unanswered ON is forgotten (the board answers in '
        'order): a status ON after that is an answer again', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        var n = 0;
        fake.onRequest = (r) {
          if (r.kind != 'onOffSet') return;
          n++;
          if (n == 2) fake.later(ms(100), () => fake.emitOnOff(0x11, false)); // the OFF: confirmed at 1300 ms
          if (n == 3) fake.later(ms(150), () => fake.emitOnOff(0x11, true)); // the next OFF: the board says ON
        };
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add); // lost
        async.elapse(ms(500));
        engine.setOnOff(t, false).then(results.add);
        async.elapse(ms(900));
        engine.setOnOff(t, false).then(results.add); // 1400 ms: within ON's window (to 2200 ms)
        async.elapse(sec(4));
        expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.ok, CommandOutcome.notApplied]);
        expect(results.last.attempts, 1, reason: 'an answer: not retried');
      });
    });

    // ---- recheck2-lumflux-1 (FIX_lumflux_3): the window is held through the next Set's first wait, and for the other
    // copy of a status it excused; every Set's statuses equally late, as the radio queue makes them (latency.md: 1-3 s).
    // 2380 ms: ON's first copy comes inside OFF's first wait (to 2400 ms), its second one 130 ms into OFF's retry -
    // excused only by the hold for the other copy
    for (final late in [1700, 2100, 2300, 2380]) {
      test('recheck2-lumflux-1: ON and OFF whose statuses all come $late ms late, OFF tapped at 500 ms -> ON '
          'superseded, OFF ok on its retry, no problem text (FIX_lumflux_2 from 2.1 s: OFF notApplied - ON\'s second '
          'copy came after the window)', () {
        fakeAsync((async) {
          final fake = FakeMeshRequests(elapsed: () => async.elapsed);
          final engine = engineOf(async, fake);
          final t = lamp();
          engine.setTiles([t]);
          answerSends(fake, [ms(late), ms(late), ms(late)]);
          final results = <CommandResult>[];
          engine.setOnOff(t, true).then(results.add);
          async.elapse(ms(500));
          engine.setOnOff(t, false).then(results.add); // sent at 1200 ms, when ON's wait ends (superseded)
          async.elapse(sec(6));
          expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.ok]);
          expect(results.map((r) => r.attempts), [1, 2], reason: 'OFF\'s own status comes after its first 1.2 s');
          expect(results.last.latency, ms(late));
          expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0011 off']);
          expect(t.onOff, isFalse);
          expect(commandProblemText(results.last, 'Lamp 1'), isNull);
        });
      });
    }

    test('recheck2-lumflux-1: the band\'s end - statuses 2.6 s late: ON\'s copies come after OFF\'s first wait (to '
        '2400 ms) and are its retry\'s answer, as a refusal would be (OFF\'s own status cannot come within its 2 x 1.2 s '
        'anyway) -> notApplied, attempts 2', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        answerSends(fake, [ms(2600), ms(2600), ms(2600)]);
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(500));
        engine.setOnOff(t, false).then(results.add);
        async.elapse(sec(6));
        expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.notApplied]);
        expect(results.last.attempts, 2, reason: 'the retry judges what comes after the first wait');
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0011 off']);
        expect(t.onOff, isFalse, reason: 'OFF\'s own statuses (3800 ms) still set the truth');
      });
    });

    test('recheck2-lumflux-1: the retry still judges a refusal - ON lost, the board answers each OFF Set with ON '
        '1.15 s after it: the first is excused (inside OFF\'s first wait), the retry\'s comes after the 1 s held for its '
        'other copy -> notApplied, attempts 2', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        var n = 0;
        fake.onRequest = (r) {
          if (r.kind != 'onOffSet') return;
          n++;
          // the ON lost; each OFF refused - the board's one answer (nothing changed, nothing published) shows ON
          if (n > 1) fake.later(ms(1150), () => fake.emitOnOff(0x11, true));
        };
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(500));
        engine.setOnOff(t, false).then(results.add);
        async.elapse(sec(6));
        expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.notApplied]);
        expect(results.last.attempts, 2, reason: 'the retry\'s answer at 3550 ms is judged (the window held to 3350)');
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0011 off']);
      });
    });

    test('recheck2-lumflux-1: a window that has ended is not opened again by the next Set - ON without any answer (its '
        'window to 3400 ms), OFF tapped at 4 s and answered ON (refused): notApplied at once, not retried', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        answerSends(fake, [null, null, ms(150), ms(150)], state: (_) => true);
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(sec(4));
        expect(results.single.outcome, CommandOutcome.noAnswer);
        engine.setOnOff(t, false).then(results.add);
        async.elapse(sec(4));
        expect(results.map((r) => r.outcome), [CommandOutcome.noAnswer, CommandOutcome.notApplied]);
        expect(results.last.attempts, 1, reason: 'the board\'s answer - an ended window must not excuse it');
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 on', 'onOffSet 0011 off']);
      });
    });

    test('recheck2-lumflux-1: a Room ON entry without an answer (two sends; its retry\'s statuses 2.45 s late), a tap '
        'OFF 300 ms after it ended: the entry\'s own window (its 2 s wait + 1 s after its retry, to 5000 ms) is still '
        'open at the OFF\'s send - OFF ok', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        answerSends(fake, [null, ms(2450), ms(600)]);
        BulkResult? bulk;
        final results = <CommandResult>[];
        engine.bulkOnOff([(t, true)]).then((r) => bulk = r);
        async.elapse(ms(4300));
        expect(bulk!.results.single.outcome, CommandOutcome.noAnswer);
        engine.setOnOff(t, false).then(results.add); // sent at once; the entry's statuses at 4450 / 4600 ms
        async.elapse(sec(4));
        expect(results.single.outcome, CommandOutcome.ok, reason: 'its own status at 4900 ms');
        expect(results.single.attempts, 1);
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 on', 'onOffSet 0011 off']);
      });
    });

    test('recheck2-lumflux-1: the next Set\'s first wait never shortens the window - a curtain\'s Open and its Stop (sent '
        'at once) whose statuses come 1.7 s late: the Open\'s (1700 / 1850 ms) are its own up to 2200 ms, although the '
        'Stop\'s first wait ended at 1500 ms', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final curtain = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x13, deviceType: kDevCurtain,
            hasLevel: true, levelSetOk: true, levelDp: 0x4101, levelMax: 2);
        engine.setTiles([curtain]);
        fake.onRequest = (r) {
          if (r.kind != 'levelSet') return;
          fake.later(ms(1700), () => fake.emitLevel(0x13, r.level!));
          fake.later(ms(1850), () => fake.emitLevel(0x13, r.level!));
        };
        final results = <CommandResult>[];
        engine.setValue(curtain, kCurtainOpen).then(results.add);
        async.elapse(ms(300));
        engine.setValue(curtain, kCurtainStop).then(results.add);
        async.elapse(sec(5));
        expect(fake.texts({'levelSet'}), ['levelSet 0013 32767', 'levelSet 0013 0', 'levelSet 0013 0']);
        expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.ok],
            reason: 'the Stop\'s own status (2000 ms) answers its retry');
        expect(results.last.attempts, 2);
      });
    });

    // ---- recheck3-lumflux-1 (FIX_lumflux_4): a Set confirmed on its retry - the status that confirmed it may be its
    // first send's, late; the retry's answer then still comes, 1.2 s after that status (past the 1 s copy window of the
    // confirmation). The board as its firmware sends: a Set that changes the state gets its publication L after it and
    // its answer 150 ms later, a Set that changes nothing (the retry of a Set the board got) only its answer, L late
    void lateBoard(FakeMeshRequests fake, int late) {
      var state = false;
      fake.onRequest = (r) {
        if (r.kind != 'onOffSet') return;
        final target = r.onOff!;
        final changes = target != state;
        state = target;
        fake.later(ms(late), () => fake.emitOnOff(0x11, target));
        if (changes) fake.later(ms(late + 150), () => fake.emitOnOff(0x11, target));
      };
    }

    for (final (late, tapOff) in [(1500, 1300), (1500, 2000), (2200, 1300), (2200, 2000)]) {
      test('recheck3-lumflux-1: ON confirmed on its retry by its first send\'s status ($late ms late), OFF tapped at '
          '$tapOff ms -> both ok, no problem text (FIX_lumflux_3: OFF notApplied, "did not switch" - the ON retry\'s '
          'answer at ${1200 + late} ms was taken for OFF\'s)', () {
        fakeAsync((async) {
          final fake = FakeMeshRequests(elapsed: () => async.elapsed);
          final engine = engineOf(async, fake);
          final t = lamp();
          engine.setTiles([t]);
          lateBoard(fake, late);
          final results = <CommandResult>[];
          engine.setOnOff(t, true).then(results.add);
          async.elapse(ms(tapOff));
          engine.setOnOff(t, false).then(results.add); // sent when ON is confirmed, or at once if it was
          async.elapse(sec(8));
          expect(results.map((r) => r.outcome), [CommandOutcome.ok, CommandOutcome.ok]);
          expect(results.map((r) => r.attempts), [2, 2], reason: 'each Set\'s status comes after its first 1.2 s');
          expect(results.map((r) => r.latency), [ms(late), ms(late)]);
          expect(fake.texts({'onOffSet'}),
              ['onOffSet 0011 on', 'onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0011 off']);
          expect(t.onOff, isFalse);
          expect(commandProblemText(results.last, 'Lamp 1'), isNull);
        });
      });
    }

    for (final tapOff in [2500, 3000]) {
      test('recheck3-lumflux-1: a Room ON entry (2 s wait) confirmed on its retry by its first send\'s status (2.2 s '
          'late), a tap OFF at $tapOff ms -> OFF ok, no problem text (FIX_lumflux_3: notApplied - the entry\'s retry '
          'answered at 4200 ms)', () {
        fakeAsync((async) {
          final fake = FakeMeshRequests(elapsed: () => async.elapsed);
          final engine = engineOf(async, fake);
          final t = lamp();
          engine.setTiles([t]);
          lateBoard(fake, 2200);
          BulkResult? bulk;
          final results = <CommandResult>[];
          engine.bulkOnOff([(t, true)]).then((r) => bulk = r);
          async.elapse(ms(tapOff));
          engine.setOnOff(t, false).then(results.add); // sent at once
          async.elapse(sec(8));
          expect(bulk!.results.single.outcome, CommandOutcome.ok);
          expect(bulk!.results.single.attempts, 2);
          expect(results.single.outcome, CommandOutcome.ok,
              reason: 'its own status (${tapOff + 2200} ms) answers its retry');
          expect(results.single.attempts, 2);
          expect(fake.texts({'onOffSet'}),
              ['onOffSet 0011 on', 'onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0011 off']);
          expect(t.onOff, isFalse);
          expect(commandProblemText(results.single, 'Lamp 1'), isNull);
        });
      });
    }

    test('recheck3-lumflux-1: the window of a Set confirmed on its retry is an unanswered Set\'s - its wait + 1 s after '
        'its last send (to 3400 ms), not longer: ON lost, its retry answered at 1400 ms; OFF tapped at 3.5 s and '
        'answered ON (refused) -> notApplied at once, not retried', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        answerSends(fake, [null, ms(200), ms(150)], state: (_) => true);
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(3500));
        expect(results.single.outcome, CommandOutcome.ok);
        engine.setOnOff(t, false).then(results.add);
        async.elapse(sec(4));
        expect(results.map((r) => r.outcome), [CommandOutcome.ok, CommandOutcome.notApplied]);
        expect(results.map((r) => r.attempts), [2, 1], reason: 'the board\'s answer at 3650 ms - an ended window');
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 on', 'onOffSet 0011 off']);
      });
    });

    // recheck3-lumflux-n1: the hold for an excused status's other copy stays [kSetEchoWindow] (1 s). One Set's pair is
    // 90 .. 270 ms apart, but the board's pass sends up to 4 publications (each up to 3 PDUs of 90 ms) and a DP STATUS
    // before its answers, and answers before it publishes when the pass's publication budget is spent
    test('recheck3-lumflux-n1: ON and OFF whose publications come 2.3 s late and their answers 450 ms after them, OFF '
        'tapped at 500 ms -> OFF ok on its retry (a hold of 300 ms judged ON\'s answer at 2750 ms: notApplied)', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        fake.onRequest = (r) {
          if (r.kind != 'onOffSet') return;
          final target = r.onOff!;
          fake.later(ms(2300), () => fake.emitOnOff(0x11, target));
          fake.later(ms(2750), () => fake.emitOnOff(0x11, target));
        };
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(500));
        engine.setOnOff(t, false).then(results.add); // sent at 1200 ms, when ON's wait ends (superseded)
        async.elapse(sec(6));
        expect(results.map((r) => r.outcome), [CommandOutcome.superseded, CommandOutcome.ok]);
        expect(results.map((r) => r.attempts), [1, 2]);
        expect(t.onOff, isFalse);
        expect(commandProblemText(results.last, 'Lamp 1'), isNull);
      });
    });

    // ---- recheck4-lumflux-1 (FIX_lumflux_5): a bulk Set's own band runs to 2 x its 2 s wait, so the answer to the retry
    // of a bulk Set confirmed on it can come after the retry + 3 s that a tap's rule gives - the window now runs its
    // latency (from its first send) + 1 s after its retry. The OFF comes as a bulk (Room OFF, All OFF, a scene) or a
    // tap; 2600 / 4300 and the tap pin that window above a tap's 2.2 s
    for (final (late, at, bulkOff) in [(3600, 5300, true), (3950, 5700, true), (2600, 4300, true), (2350, 3000, false)]) {
      test('recheck4-lumflux-1: Room ON confirmed on its retry by its first send\'s status ($late ms late), '
          '${bulkOff ? 'Room OFF' : 'a tap OFF'} at $at ms -> OFF ok, no problem text (the ON retry\'s answer at '
          '${2000 + late} ms is excused; FIX_lumflux_4 ${late > 3000 ? 'ended its window at 5000 ms' : 'passes, a tap\'s '
          '2.2 s window (to 4200 ms) fails'})', () {
        fakeAsync((async) {
          final fake = FakeMeshRequests(elapsed: () => async.elapsed);
          final engine = engineOf(async, fake);
          final t = lamp();
          engine.setTiles([t]);
          lateBoard(fake, late);
          BulkResult? on;
          CommandResult? off;
          engine.bulkOnOff([(t, true)]).then((r) => on = r);
          async.elapse(ms(at));
          if (bulkOff) {
            engine.bulkOnOff([(t, false)]).then((r) => off = r.results.single);
          } else {
            engine.setOnOff(t, false).then((r) => off = r);
          }
          async.elapse(sec(12));
          expect(on!.results.single.outcome, CommandOutcome.ok);
          expect(on!.results.single.attempts, 2);
          expect(off!.outcome, CommandOutcome.ok, reason: 'its own status (${at + late} ms) answers its retry');
          expect(off!.attempts, 2);
          expect(fake.texts({'onOffSet'}),
              ['onOffSet 0011 on', 'onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0011 off']);
          expect(t.onOff, isFalse);
          expect(commandProblemText(off!, 'Lamp 1'), isNull);
        });
      });
    }

    testWidgets('recheck-lumflux-2: the controller - a lamp\'s ON with late statuses, OFF tapped 500 ms later: no problem '
        'text, one Set each, the tile off', (tester) async {
      final c = await keyOnlyRoom(tester);
      final lamp1 = tileAt(c, kUA + 1);
      c.fake.onRequest = (r) {
        if (r.kind != 'onOffSet') return;
        final first = Duration(milliseconds: r.onOff! ? 1350 : 600);
        c.fake.later(first, () => c.fake.emitOnOff(r.address!, r.onOff!));
        c.fake.later(first + const Duration(milliseconds: 150), () => c.fake.emitOnOff(r.address!, r.onOff!));
      };
      final problems = <String>[];
      unawaited(c.setLampOnOff(lamp1, true, onProblem: problems.add));
      await tester.pump(const Duration(milliseconds: 500));
      unawaited(c.setLampOnOff(lamp1, false, onProblem: problems.add));
      await settle(tester, seconds: 4);
      expect(problems, isEmpty, reason: 'FIX_lumflux_1: "Lamp 1 did not switch"');
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUA + 1)} on', 'onOffSet ${h4(kUA + 1)} off']);
      expect(lamp1.displayOn, isFalse);
      await closeApp(tester, c, wait: Duration.zero);
    });
  });
}
