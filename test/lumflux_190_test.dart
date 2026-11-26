// lumflux_190_test.dart - Lumflux Swift 1.9.0 (30-Oct-2026, site fixes): GWE_V094_site_design.md L-1 .. L-9 (the
// version, L-10, is pinned by app_version_test.dart and build_unblock_test.dart):
//   1 L-1 the weather card - one fetch per 15 minutes, a failure kept too, a build starts none, the permission on a tap;
//   2 L-2 command verdicts - the leading edge, 1200 ms, the answered mismatch (no retry), the refused DND at once;
//   3 L-3 fewer phone PDUs - count 0 in new configurations, the paced and idempotent upgrade, the page STATES GET, the
//     STATES snapshot that no longer overwrites a newer status;
//   4 L-4 the link - the remembered proxy at once, the 1 s window, the high connection priority, the link box;
//   5 L-5 the Master tile - DP 0x0205 bit 0 / bit 1, "going off..." until the lights follow or 3 s pass;
//   6 L-6 key-only tiles - the board's own report, "out of step", the tap target, scenes, the AD IO picker;
//   7 L-7 the AD IO pages - the 15 s poll of the channels shown, the gap poll, the recipes' flags and debounce;
//   8 L-8 rebuild scoping - the owner index, the pending look after 300 ms, the 120 ms cross-fade;
//   9 L-9 MMR / laundry with the card out, the KTH page's notes.
// The controller tests run a RoomTestController (test/lumflux_140_support.dart) on FakeMeshRequests whose engine gets
// the PRODUCTION hooks (onEngineTileChanged, noteReported) and whose clock is the test's.
// 1.9.0 review fixes (30-Oct-2026, review lumflux_190; the new rules are tested in test/lumflux_190_review_test.dart):
//   - L190-1 / L190-8: the L-2 group models the board's TWO statuses per Set (its publication, then its answer) - a tap
//     right after another one is not ended by the first one's second copy; a refusal is still found (by the retry);
//   - L190-5: a DND tap in a room the phone believes vacant is SENT - the board refuses it, and its answer gives the
//     "refused - no key card" text (the test expected nothing sent: 1.9.0 refused it from the phone's belief);
//   - L190-2: the out-of-step tests' owner board answers STATES too (the check asks both boards now);
//   - L190-3 / L190-8: the fallback route's tile shows its own element's answer; the diagnostics row and the KTH /
//     corridor row's note are rendered (the test checked only a constant); the 2M cell's cross-fade is 120 ms itself.

import 'dart:async';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/command_engine.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:ble_mesh_app/mesh/kipl_hotel.dart' show kMasterAllOffText;
import 'package:ble_mesh_app/mesh/mesh_groups.dart';
import 'package:ble_mesh_app/mesh/mesh_link.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:ble_mesh_app/mesh/publication_upgrade.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/models/room_model.dart';
import 'package:ble_mesh_app/models/scene_model.dart';
import 'package:ble_mesh_app/services/scene_activation_service.dart';
import 'package:ble_mesh_app/services/weather_service.dart';
import 'package:ble_mesh_app/views/boards/device_detail_screen.dart';
import 'package:ble_mesh_app/views/boards/node_diagnostics_screen.dart';
import 'package:ble_mesh_app/views/components/device_tile.dart' show kTileIconSwitch;
import 'package:ble_mesh_app/views/components/hotel_status.dart';
import 'package:ble_mesh_app/views/home/home_screen.dart';
import 'package:ble_mesh_app/views/rooms/room_detail_screen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart' show BleMeshManager, ProvisionedMeshNode;

import 'fake_input_node.dart';
import 'fake_mesh_requests.dart';
import 'input_node_test.dart' show InHarness, kIn, kInUuid;
import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show addRoom, appOf, closeApp, openMemoryBoxes, phone;
import 'lumflux_140_support.dart';
import 'lumflux_150_test.dart' show DpFirmware, dpRequests, dpSets, kD, kK, kP, kUD, kUK, kUP;
import 'lumflux_180_test.dart' show v093Board;
import 'mesh_link_test.dart' show FakeLinkBackend, LinkHarness, SessionHarness, advert, kNode, kUuid, ms, sec;
import 'node_configurator_test.dart' show Harness;
import 'review_lumflux_121_test.dart' show answers, mockPluginChannels;

const String kGuest = 'room_g1';

/// Board A's key-only lamp 9 (element 5) and board B's owner of it (element 1) - tilesA() / tilesB().
const int kMirror = kUA + 5;
const int kOwnerEl = kUB + 1;

/// A RoomTestController with the production engine hooks, the test's clock, and its own reachability / page hooks.
class SiteController extends RoomTestController {
  SiteController({super.now});

  /// The reachability each board reports (default active).
  final Map<String, NodeReach> reach = {};

  @override
  NodeReach reachOf(String nodeUuid) => reach[normalizeNodeUuid(nodeUuid)] ?? NodeReach.active;

  /// The page refreshes asked (with [recordPages]; else the production one runs).
  bool recordPages = false;
  final List<List<String>> pages = [];

  @override
  Future<int> refreshStatesOnOpen(Iterable<String> nodeUuids) async {
    if (!recordPages) return super.refreshStatesOnOpen(nodeUuids);
    pages.add([for (final u in nodeUuids) normalizeNodeUuid(u)]);
    return 0;
  }

  /// Review fix L190-8: the diagnostics page's composition and address come from the fake (its Commands section needs
  /// the address).
  @override
  Future<KiplComposition?> compositionOf(String nodeUuid) => loadNodeComposition(fake, nodeUuid);

  @override
  Future<int?> nodeUnicastOf(String nodeUuid) => fake.nodeUnicast(nodeUuid);
}

Future<SiteController> siteController(WidgetTester tester) async {
  await openMemoryBoxes();
  final c = SiteController(now: () => tester.binding.clock.now());
  await c.initHive();
  c.engine
    ..onTileChanged = c.onEngineTileChanged
    ..onReported = c.noteReported;
  return c;
}

/// Board A (lamps 1..4, lamp 9 key-only at element 5) and board B (lamp 9's relay, element 1; scene 1) in Guest 101.
Future<SiteController> keyOnlyRoom(WidgetTester tester) async {
  final c = await siteController(tester);
  await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0), (kDevSwitch, 3, 1), (kDevSwitch, 4, 1),
    (kDevSwitch, 9, kMapModuleNoRelay)]), 'Living left');
  await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 9, 0), (kDevScene, 1, 7)]), 'Living right');
  await addRoom(c, kGuest, 'Guest 101', boards: [kA, kB]);
  c.setTiles([...tilesA(), ...tilesB()]);
  return c;
}

LampElement tileAt(MeshController c, int address) => c.lamps.firstWhere((t) => t.elementAddress == address);

/// The Publish Retransmit count of every model board [h]'s phone publishes ([modelsToPublish]; the Scene Servers have no
/// publication).
List<int?> publishCounts(Harness h) {
  final rec = h.store.record(kUuid)!;
  return [for (final m in modelsToPublish(loadComp(h))) rec.retransmitOf(m.elementIndex, m.modelId, h.fake.own!)];
}

/// STATES page 0 of board A (elements 1..5) with lamp 9 (element 5) [on]; lamps 1..4 off.
List<int> statesA({required bool on}) => [
      0, 1, 1, 5, //
      for (var e = 1; e <= 5; e++) ...[(e == 5 && on) ? 0x03 : 0x02, 0, 0],
    ];

/// Review fix L190-2: STATES page 0 of board B (elements 1..2) with lamp 9's relay (element 1) [on]; scene 1 off.
List<int> statesB({required bool on}) => [
      0, 1, 1, 2, //
      on ? 0x03 : 0x02, 0, 0, //
      0x02, 0, 0,
    ];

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

  // ===============================================================================================================
  group('1 L-1 the weather card', () {
    late int fetched;
    late List<bool> asked;
    var clockNow = DateTime(2026, 10, 30, 21);
    WeatherData denied() => WeatherData(
        tempC: 28, condition: 'Enable location for local weather', icon: Icons.wb_sunny_outlined, humidity: 45,
        windSpeedKmH: 12, locationName: 'Default Region', isPermissionDenied: true);

    setUp(() {
      WeatherService.resetForTest();
      fetched = 0;
      asked = [];
      clockNow = DateTime(2026, 10, 30, 21);
      WeatherService.now = () => clockNow;
      WeatherService.fetcher = ({required bool askPermission}) async {
        fetched++;
        asked.add(askPermission);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        throw StateError('no internet'); // a hotel phone indoors
      };
    });
    tearDown(WeatherService.resetForTest);

    test('a failed fetch is kept for 15 minutes too; calls while one runs join it; then one new fetch', () {
      fakeAsync((async) {
        final results = <WeatherData>[];
        for (var i = 0; i < 20; i++) {
          WeatherService.fetchCurrentWeather().then(results.add);
        }
        async.elapse(const Duration(milliseconds: 200));
        expect(fetched, 1, reason: '20 calls while it runs: one fetch');
        expect(results, hasLength(20));
        expect(results.first.condition, 'Weather offline');
        for (var i = 0; i < 20; i++) {
          WeatherService.fetchCurrentWeather().then(results.add);
        }
        async.flushMicrotasks();
        expect(fetched, 1, reason: 'the failure is kept: no new attempt (1.8.0 kept only a success)');
        clockNow = clockNow.add(const Duration(minutes: 15));
        WeatherService.fetchCurrentWeather();
        async.elapse(const Duration(milliseconds: 200));
        expect(fetched, 2, reason: 'after 15 minutes one new fetch');
        expect(asked, [false, false], reason: 'never the permission dialog from these calls');
      });
    });

    test('the permission is asked only when the caller says so (the card\'s tap), and that fetches again at once', () {
      fakeAsync((async) {
        WeatherService.fetchCurrentWeather();
        async.elapse(const Duration(milliseconds: 200));
        WeatherService.fetchCurrentWeather(askPermission: true, force: true);
        async.elapse(const Duration(milliseconds: 200));
        expect(asked, [false, true]);
      });
    });

    testWidgets('Home rebuilt at every mesh status starts no fetch; a tap on the card asks for the permission',
        (tester) async {
      WeatherService.fetcher = ({required bool askPermission}) async {
        fetched++;
        asked.add(askPermission);
        return denied();
      };
      final c = await roomController();
      phone(tester);
      await tester.pumpWidget(appOf(c, const HomeScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fetched, 1);
      final callsBefore = WeatherService.calls;
      for (var i = 0; i < 30; i++) {
        c.notifyAppListeners(); // a status of every lamp of a Room OFF
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(WeatherService.calls, callsBefore, reason: 'a build only shows the State\'s Future (1.8.0: a call per build)');
      expect(fetched, 1);
      await tester.tap(find.byKey(const ValueKey('home-weather-card')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(asked, [false, true], reason: 'the permission only from the tap on the card');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('2 L-2 command verdicts', () {
    CommandEngine engineOf(FakeAsync async, FakeMeshRequests fake, {Duration tapDebounce = Duration.zero}) =>
        CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 30)).now, tapDebounce: tapDebounce);
    BasicCommandTile lamp({bool? on = false}) => BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x11, onOff: on);

    test('the 1.9.0 waits: 1200 ms per attempt, one retry; a mismatch is an answer from 100 ms on, it ends the attempt '
        '250 ms later', () {
      expect(kSetStatusWait, const Duration(milliseconds: 1200));
      expect(kSetRetries, 1);
      expect(kSetAnswerAfter, const Duration(milliseconds: 100));
      expect(kSetMismatchEnd, const Duration(milliseconds: 250));
      expect(kTapDebounce, const Duration(milliseconds: 60));
    });

    test('a Set answered with another state (300 ms) -> notApplied at 550 ms, NOT sent again (1.8.0: 4 s, two sends)',
        () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') fake.later(ms(300), () => fake.emitOnOff(0x11, false)); // refused: the old state
        };
        CommandResult? result;
        engine.setOnOff(t, true).then((r) => result = r);
        async.elapse(ms(549));
        expect(result, isNull, reason: 'the target may still follow for 250 ms');
        async.elapse(ms(1));
        expect(result, isNotNull, reason: 'the verdict at 550 ms - no retry, no wait of 1200 ms');
        expect(result!.outcome, CommandOutcome.notApplied);
        expect(result!.attempts, 1);
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on'], reason: 'answered: no retry');
        expect(t.pendingOnOff, isNull);
        expect(t.onOff, isFalse, reason: 'the truth is what the node said');
      });
    });

    test('a mismatch, then the target within 250 ms -> ok (the board answered the old state first)', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        fake.later(ms(200), () => fake.emitOnOff(0x11, false));
        fake.later(ms(400), () => fake.emitOnOff(0x11, true));
        CommandResult? result;
        engine.setOnOff(t, true).then((r) => result = r);
        async.elapse(ms(1000));
        expect(result!.outcome, CommandOutcome.ok);
        expect(result!.latency, ms(400));
      });
    });

    // review fix L190-1: the board's two statuses per Set (net_mesh.c publish_element, then answer_pending)
    void answerTwice(FakeMeshRequests fake, {required Duration on, required Duration off, bool refuseOff = false}) {
      fake.onRequest = (r) {
        if (r.kind != 'onOffSet') return;
        final state = refuseOff && !r.onOff! ? true : r.onOff!;
        final first = r.onOff! ? on : off;
        // a refused Set changes nothing: no publication, only the answer (the old state)
        if (!(refuseOff && !r.onOff!)) fake.later(first, () => fake.emitOnOff(0x11, state));
        fake.later(first + ms(150), () => fake.emitOnOff(0x11, state));
      };
    }

    test('two statuses per Set: ON (its publication at 100 ms, its answer at 250 ms), OFF tapped at 120 ms and '
        'reported at 600 ms -> both ok, one Set each (the ON answer is not the OFF Set\'s answer)', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake, tapDebounce: kTapDebounce);
        final t = lamp();
        engine.setTiles([t]);
        answerTwice(fake, on: ms(100), off: ms(480));
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(120));
        engine.setOnOff(t, false).then(results.add);
        async.elapse(ms(3000));
        expect(results.map((r) => r.outcome), [CommandOutcome.ok, CommandOutcome.ok],
            reason: '1.9.0 ended the OFF at 500 ms as notApplied - a false "did not switch"');
        expect(results.map((r) => r.attempts), [1, 1]);
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off']);
        expect(results.last.latency, ms(480));
        expect(t.onOff, isFalse);
        expect(t.pendingOnOff, isNull);
      });
    });

    test('two statuses per Set: a refusal right after a confirmation is still found - by the retry, whose answer comes '
        'after the echo window', () {
      expect(kSetEchoWindow, const Duration(milliseconds: 1000));
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake, tapDebounce: kTapDebounce);
        final t = lamp();
        engine.setTiles([t]);
        answerTwice(fake, on: ms(100), off: ms(0), refuseOff: true);
        final results = <CommandResult>[];
        engine.setOnOff(t, true).then(results.add);
        async.elapse(ms(120));
        engine.setOnOff(t, false).then(results.add);
        async.elapse(ms(5000));
        expect(results.last.outcome, CommandOutcome.notApplied, reason: 'the board said ON to both OFF Sets');
        expect(results.last.attempts, 2);
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off', 'onOffSet 0011 off']);
      });
    });

    test('leading edge: the first tap on an idle element goes at once; a tap 20 ms later is merged and sent after it; a '
        'tap later than 60 ms after the last one on an idle element goes at once again', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake, tapDebounce: kTapDebounce);
        final t = lamp();
        engine.setTiles([t]);
        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') fake.later(ms(100), () => fake.emitOnOff(0x11, r.onOff!));
        };
        engine.setOnOff(t, true);
        async.flushMicrotasks();
        expect(fake.requests.map((r) => r.at), [Duration.zero], reason: 'no 60 ms wait for the first tap');
        async.elapse(ms(20));
        engine.setOnOff(t, false);
        async.elapse(ms(500));
        expect(fake.texts({'onOffSet'}), ['onOffSet 0011 on', 'onOffSet 0011 off']);
        expect(fake.requests[1].at, ms(100), reason: 'after the first one\'s answer');
        expect(engine.isIdle, isTrue);
        final from = fake.requests.length;
        async.elapse(ms(200));
        engine.setOnOff(t, true);
        async.flushMicrotasks();
        expect(fake.requests.skip(from).map((r) => r.at), [ms(720)], reason: 'idle and not within 60 ms: at once');
        async.elapse(ms(500));
      });
    });

    test('idleFor: zero while a command runs, then the time since it ended', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        expect(engine.idleFor(), greaterThan(const Duration(hours: 1)), reason: 'nothing ever ran');
        fake.onRequest = (r) {
          if (r.kind == 'onOffSet') fake.later(ms(100), () => fake.emitOnOff(0x11, true));
        };
        engine.setOnOff(t, true);
        async.elapse(ms(50));
        expect(engine.idleFor(), Duration.zero);
        async.elapse(ms(550));
        expect(engine.idleFor(), ms(500));
      });
    });

    test('dispose ends a RUNNING command as noLink and sends it no more', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = engineOf(async, fake);
        final t = lamp();
        engine.setTiles([t]);
        CommandResult? result;
        engine.setOnOff(t, true).then((r) => result = r);
        async.elapse(ms(100));
        expect(fake.texts({'onOffSet'}), hasLength(1));
        engine.dispose();
        async.elapse(ms(10));
        expect(result?.outcome, CommandOutcome.noLink, reason: 'its wait ends at once');
        async.elapse(ms(5000));
        expect(fake.texts({'onOffSet'}), hasLength(1), reason: 'no retry after dispose');
      });
    });

    test('the texts: a DND not carried out is "refused - no key card", MMR and laundry the loads\' text (S-5)', () {
      final dnd = LampElement(nodeUuid: kK, nodeUnicastAddress: kUK, elementIndex: 1, elementAddress: kUK + 1,
          deviceType: kDevDoNotDisturb, deviceNumber: 1, label: 'Do not disturb');
      final mmr = LampElement(nodeUuid: kK, nodeUnicastAddress: kUK, elementIndex: 2, elementAddress: kUK + 2,
          deviceType: kDevMakeMyRoom, deviceNumber: 1, label: 'Make my room');
      expect(commandProblemText(CommandResult(dnd, CommandOutcome.notApplied), dnd.label),
          'Do not disturb: refused - no key card in the room.');
      expect(commandProblemText(CommandResult(mmr, CommandOutcome.notApplied), mmr.label),
          'Make my room did not switch (the panel refused or the load did not change).');
    });

    testWidgets('DND on while the room\'s KTH reports no card: sent - the board refuses it, and its answer says '
        '"refused - no key card" within 400 ms and asks the occupancy again; DND off and MMR on are sent (L-9)',
        (tester) async {
      final c = await siteController(tester);
      final fw = DpFirmware(c.fake);
      await c.addBoard(v093Board(kK, kUK, const [(kDevDoNotDisturb, 1, 7), (kDevMakeMyRoom, 1, 7)]), 'KIPL-KTH-A1B2C3');
      await addRoom(c, kGuest, 'Guest 101', boards: [kK]);
      final dnd = tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: false, label: 'Do not disturb');
      final mmr = tile(kK, kUK, 2, type: kDevMakeMyRoom, number: 1, module: 7, on: false, label: 'Make my room');
      c.setTiles([dnd, mmr]);
      // the KTH as S-5.2 has it: DND = 1 refused while vacant (answered at once with the old state), the rest taken
      c.fake.onRequest = (r) {
        if (r.kind != 'onOffSet') return;
        final refused = r.address == kUK + 1 && r.onOff! && fw.shows[kUK]![kDpOccupancy] == 0;
        c.fake.later(const Duration(milliseconds: 150), () => c.fake.emitOnOff(r.address!, refused ? false : r.onOff!));
      };
      fw.shows[kUK] = {kDpKeyCard: kKeyCardNone, kDpOccupancy: 0};
      unawaited(c.readHotelStates(kK));
      await settle(tester, seconds: 2);
      expect(c.roomVacantFor(kK), isTrue);
      final problems = <String>[];
      final from = c.fake.requests.length;
      unawaited(c.setLampOnOff(dnd, true, onProblem: problems.add));
      await tester.pump();
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kUK + 1)} on'],
          reason: 'review L190-5: sent - the board decides (S-5.2), a stale "vacant" must not refuse a DND');
      await tester.pump(const Duration(milliseconds: 420));
      expect(problems, ['Do not disturb: refused - no key card in the room.'],
          reason: 'the board\'s answer (the old state) ends it 250 ms later (L-2)');
      expect(dnd.displayOn, isFalse);
      await settle(tester, seconds: 2);
      expect(c.fake.texts({'onOffSet'}), hasLength(1), reason: 'answered: not sent again');
      expect(dpRequests(c.fake, from: from), contains('GET ${h4(kUK)} 0x0301'), reason: 'the occupancy asked again');
      unawaited(c.setLampOnOff(mmr, true, onProblem: problems.add));
      await settle(tester, seconds: 1);
      expect(c.fake.texts({'onOffSet'}).last, 'onOffSet ${h4(kUK + 2)} on', reason: 'MMR works without the card');
      dnd.onOff = true;
      unawaited(c.setLampOnOff(dnd, false, onProblem: problems.add));
      await settle(tester, seconds: 1);
      expect(c.fake.texts({'onOffSet'}).last, 'onOffSet ${h4(kUK + 1)} off', reason: 'DND = 0 is always taken');
      expect(problems, hasLength(1));
      fw.publish(kUK, kDpOccupancy, 1); // a card went in
      await tester.pump();
      expect(c.roomVacantFor(kK), isFalse);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('3 L-3 fewer phone PDUs', () {
    test('new configurations publish with count 0 (vendor DP model and elements) and record it; an input node keeps 1',
        () {
      fakeAsync((async) {
        final h = Harness(async);
        h.run();
        final publishes = h.fake.requests.where((r) => r.kind == 'publish').toList();
        expect(publishes, hasLength(5));
        expect(publishes.map((r) => r.params), everyElement([0]));
        final rec = h.store.record(kUuid)!;
        expect(publishCounts(h), [0, 0, 0, 0, 0]);
        expect(rec.retransmitOf(0, kKiplVendorModelId, h.fake.own!), 0);
        expect(retransmitUpgradeDue(rec, loadComp(h), h.fake.own!), isEmpty);
        final io = Harness(async, node: inputFakeNode(uuid: kInUuid, unicast: kIn));
        io.run(uuid: kInUuid);
        expect([for (final r in io.fake.requests) if (r.kind == 'publish') r.params], [
          [kInputPublishRetransmitCount],
        ]);
      });
    });

    test('a record of an earlier build has no count (count 1); the count survives the store; another address forgets it',
        () {
      final old = PublicationRecord.fromMap({'address': 1, 'status': 0, 'confirmed': true});
      expect(old.retransmit, isNull);
      expect(old.toMap().containsKey('retransmit'), isFalse, reason: 'an old record is written back as it was');
      final rec = NodeConfigRecord(uuid: kUuid, unicast: kNode)..notePublicationStatus(1, kSigGenericOnOffServer, 0,
          publishAddress: 1);
      expect(rec.retransmitOf(1, kSigGenericOnOffServer, 1), kPublishRetransmitCountBefore190);
      rec.notePublicationStatus(1, kSigGenericOnOffServer, 0, publishAddress: 1, retransmit: 0);
      final back = NodeConfigRecord.fromMap(rec.toMap())!;
      expect(back.retransmitOf(1, kSigGenericOnOffServer, 1), 0);
      back.notePublicationSeen(1, kSigGenericOnOffServer, 0x7777);
      expect(back.publication(1, kSigGenericOnOffServer)!.retransmit, isNull);
      expect(back.retransmitOf(1, kSigGenericOnOffServer, 1), isNull, reason: 'not ours any more');
    });

    (Harness, PublicationUpgradeService) upgradeRig(FakeAsync async, {Duration Function()? idleFor}) {
      final h = Harness(async);
      h.run();
      // the board as Lumflux 1.8.0 left it: complete, every publication ours, no count recorded (= 1)
      for (final p in h.store.record(kUuid)!.publications.values) {
        p.retransmit = null;
      }
      final service = PublicationUpgradeService(
        requests: h.fake,
        store: h.store,
        loadComposition: (uuid) => loadNodeComposition(h.fake, uuid),
        idleFor: idleFor,
      );
      return (h, service);
    }

    test('the upgrade: every publication of a complete board once, with count 0, paced 400 ms, recorded; a second run '
        'sends nothing', () {
      fakeAsync((async) {
        final (h, service) = upgradeRig(async);
        final from = h.fake.requests.length;
        PublicationUpgradeOutcome? outcome;
        service.upgrade(kUuid).then((o) => outcome = o);
        async.elapse(ms(1499));
        expect(h.fake.requests.skip(from), isEmpty, reason: 'the connect\'s own messages go first (1.5 s)');
        async.elapse(sec(10));
        expect(outcome, PublicationUpgradeOutcome.done);
        final sets = [for (final r in h.fake.requests.skip(from)) if (r.kind == 'publish') r];
        expect(sets.map((r) => r.text), [
          'publish 0010 02e50001 -> 0001',
          'publish 0011 1000 -> 0001',
          'publish 0012 1000 -> 0001',
          'publish 0013 1000 -> 0001',
          'publish 0014 1000 -> 0001',
        ]);
        expect(sets.map((r) => r.params), everyElement([0]));
        for (var i = 1; i < sets.length; i++) {
          expect(sets[i].at - sets[i - 1].at, greaterThanOrEqualTo(ms(400 + 40)), reason: 'one at a time, 400 ms apart');
        }
        expect(publishCounts(h), [0, 0, 0, 0, 0]);
        expect(h.fake.nodes.values.first.retransmits.values, everyElement(0));
        final again = h.fake.requests.length;
        service.upgrade(kUuid).then((o) => outcome = o);
        async.elapse(sec(10));
        expect(outcome, PublicationUpgradeOutcome.none);
        expect(h.fake.requests.skip(again), isEmpty, reason: 'idempotent');
      });
    });

    test('the upgrade never goes while the user\'s commands run (idle < 1.5 s)', () {
      fakeAsync((async) {
        var idle = Duration.zero;
        final (h, service) = upgradeRig(async, idleFor: () => idle);
        final from = h.fake.requests.length;
        service.upgrade(kUuid);
        async.elapse(sec(20));
        expect(h.fake.requests.skip(from), isEmpty, reason: 'a tap is never queued behind a configuration message');
        idle = const Duration(seconds: 2);
        async.elapse(sec(10));
        expect([for (final r in h.fake.requests.skip(from)) if (r.kind == 'publish') r], hasLength(5));
      });
    });

    test('the upgrade skips a board whose publications go to another phone; no answer ends it - the next run resumes',
        () {
      fakeAsync((async) {
        final (h, service) = upgradeRig(async);
        final rec = h.store.record(kUuid)!;
        rec.notePublicationSeen(2, kSigGenericOnOffServer, 0x7777); // another phone owns element 2's
        expect(retransmitUpgradeDue(rec, loadComp(h), h.fake.own!), isEmpty);
        final from = h.fake.requests.length;
        PublicationUpgradeOutcome? outcome;
        service.upgrade(kUuid).then((o) => outcome = o);
        async.elapse(sec(10));
        expect(outcome, PublicationUpgradeOutcome.none);
        expect(h.fake.requests.skip(from), isEmpty, reason: 'that phone\'s publications are not taken over');
        rec.notePublicationSeen(2, kSigGenericOnOffServer, h.fake.own!);
        h.fake.script('publish 0012 1000 -> 0001', [null, null, null]);
        service.upgrade(kUuid).then((o) => outcome = o);
        async.elapse(sec(30));
        expect(outcome, PublicationUpgradeOutcome.incomplete);
        expect(rec.retransmitOf(2, kSigGenericOnOffServer, h.fake.own!), 1, reason: 'no answer: no trace');
        expect(rec.retransmitOf(3, kSigGenericOnOffServer, h.fake.own!), 1, reason: 'the rest waits');
        service.upgrade(kUuid).then((o) => outcome = o);
        async.elapse(sec(30));
        expect(outcome, PublicationUpgradeOutcome.done);
        expect(retransmitUpgradeDue(rec, loadComp(h), h.fake.own!), isEmpty);
      });
    });

    testWidgets('the controller runs the upgrade after the connect\'s configuration of a complete board', (tester) async {
      final c = await siteController(tester);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Living left');
      final rec = c.store.record(kA)!;
      final comp = (await loadNodeComposition(c.fake, kA))!;
      for (final m in modelsToPublish(comp)) {
        rec.noteBind(m.elementIndex, m.modelId, 0);
        rec.notePublicationStatus(m.elementIndex, m.modelId, 0, publishAddress: c.fake.own!);
      }
      rec.configComplete = true;
      await c.store.save(rec);
      c.session.onConfigured!(kA, configured(kA, kUA));
      await settle(tester, seconds: 6);
      expect([for (final r in c.fake.requests) if (r.kind == 'publish') '${r.text} ${r.params}'], [
        'publish 0010 02e50001 -> 0001 [0]',
        'publish 0011 1000 -> 0001 [0]',
      ]);
      await closeApp(tester, c);
    });

    test('a page STATES GET: none within 10 s of the connect\'s own, then one; none without a link', () {
      fakeAsync((async) {
        final h = SessionHarness(async);
        final asked = <int>[];
        h.session.onStatesAsked = asked.add;
        int? sent;
        h.session.askStatesOf([kUuid]).then((n) => sent = n);
        async.flushMicrotasks();
        expect(sent, 0, reason: 'not connected');
        h.session.onConnected();
        async.elapse(sec(1));
        expect(asked, [kNode], reason: 'the connect\'s STATES GET is told');
        h.session.askStatesOf([kUuid]).then((n) => sent = n);
        async.elapse(ms(10));
        expect(sent, 0, reason: 'within 10 s of the connect\'s');
        async.elapse(sec(10));
        final from = h.fake.requests.length;
        h.session.askStatesOf([kUuid, '99999999-9999-9999-9999-999999999999']).then((n) => sent = n);
        async.elapse(ms(10));
        expect(sent, 1);
        expect(h.fake.requests.skip(from).map((r) => r.text), contains('sendStatesGet 0010 p0'));
        h.session.askStatesOf([kUuid]).then((n) => sent = n);
        async.elapse(ms(10));
        expect(sent, 0, reason: 'one per 10 s');
        h.session.onDisconnected();
      });
    });

    test('a STATES snapshot asked before a newer element status keeps that status (the page GET made it likely)', () {
      fakeAsync((async) {
        final fake = FakeMeshRequests(elapsed: () => async.elapsed);
        final engine = CommandEngine(requests: fake, now: async.getClock(DateTime(2026, 10, 30)).now);
        final t = BasicCommandTile(nodeUnicastAddress: 0x10, elementAddress: 0x11, onOff: false);
        engine.setTiles([t]);
        engine.noteStatesAsked(0x10);
        async.elapse(ms(50));
        fake.emitOnOff(0x11, true); // a key press while the segmented STATES answer travels
        async.elapse(ms(200));
        fake.emitVendor(0x10, kOpStatesStatus, [0, 1, 1, 1, 0x02, 0, 0]); // the snapshot: off
        async.flushMicrotasks();
        expect(t.onOff, isTrue, reason: 'the newer status stays');
        async.elapse(sec(1));
        fake.emitVendor(0x10, kOpStatesStatus, [0, 1, 1, 1, 0x02, 0, 0]); // not asked: applied as before
        async.flushMicrotasks();
        expect(t.onOff, isFalse);
      });
    });

    testWidgets('the board page and the room page ask their boards\' STATES once when they open', (tester) async {
      final c = await keyOnlyRoom(tester);
      c.recordPages = true;
      phone(tester);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await settle(tester, seconds: 1);
      expect(c.pages, [
        [normalizeNodeUuid(kA)],
      ]);
      final room = c.rooms.firstWhere((r) => r.id == kGuest);
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: room)));
      await settle(tester, seconds: 1);
      expect(c.pages.last, unorderedEquals([normalizeNodeUuid(kA), normalizeNodeUuid(kB)]));
      c.notifyAppListeners();
      await settle(tester, seconds: 1);
      expect(c.pages, hasLength(2), reason: 'once per open, not per build');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('4 L-4 the link', () {
    test('the remembered proxy is connected the moment it is seen at -80 dBm or better; the window is 1 s', () {
      expect(kProxyChoiceWindow, const Duration(seconds: 1));
      expect(kRememberedProxyRssi, -80);
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.link.rememberedProxyId = 'aa:00:00:00:00:07';
        h.link.connectTo(maxScan: sec(30));
        async.elapse(ms(100));
        h.backend.advertise(advert('AA:00:00:00:00:01', rssi: -30));
        async.elapse(ms(200));
        h.backend.advertise(advert('AA:00:00:00:00:07', rssi: -75));
        async.elapse(ms(1));
        expect(h.backend.scanning, isFalse, reason: 'no window for the remembered proxy');
        async.elapse(sec(1));
        expect(h.link.proxy!.id, 'AA:00:00:00:00:07', reason: 'it wins over a stronger one');
      });
    });

    test('a weak advert of the remembered proxy waits the 1 s window (the strongest wins); a strong one meanwhile ends it',
        () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.link.rememberedProxyId = 'AA:00:00:00:00:07';
        h.link.connectTo();
        async.elapse(ms(100));
        h.backend.advertise(advert('AA:00:00:00:00:07', rssi: -90));
        h.backend.advertise(advert('AA:00:00:00:00:01', rssi: -50));
        async.elapse(ms(999));
        expect(h.backend.scanning, isTrue);
        async.elapse(ms(2));
        expect(h.backend.scanning, isFalse);
        async.elapse(sec(1));
        expect(h.link.proxy!.id, 'AA:00:00:00:00:01', reason: 'a weak remembered proxy is a candidate like any other');
        h.link.disconnect();
        async.elapse(ms(100));
        h.link.rememberedProxyId = 'AA:00:00:00:00:07';
        h.link.connectTo();
        async.elapse(ms(100));
        h.backend.advertise(advert('AA:00:00:00:00:07', rssi: -90));
        async.elapse(ms(300));
        expect(h.backend.scanning, isTrue);
        h.backend.advertise(advert('AA:00:00:00:00:07', rssi: -70)); // closer now
        async.elapse(ms(1));
        expect(h.backend.scanning, isFalse, reason: 'strong enough now: at once');
        async.elapse(sec(1));
        expect(h.link.proxy!.id, 'AA:00:00:00:00:07');
      });
    });

    test('every connect remembers its proxy, tells the app, and asks for a high-priority connection; an error of that '
        'is only logged', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        final worked = <String>[];
        h.link.onProxyWorked = (p) => worked.add(p.id);
        h.backend.priorityError = StateError('not on this phone');
        h.connect(id: 'AA:00:00:00:00:03');
        expect(h.link.rememberedProxyId, 'AA:00:00:00:00:03');
        expect(worked, ['AA:00:00:00:00:03']);
        expect(h.backend.priorityRequests, ['AA:00:00:00:00:03']);
        expect(h.link.isConnected, isTrue, reason: 'a refused priority costs only the faster interval');
        expect(h.logLines.where((l) => l.contains('high connection priority not set')), hasLength(1));
      });
    });

    testWidgets('the link box: the last proxy of an earlier start is the one the first connect takes; a new one is '
        'stored', (tester) async {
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
      expect(c.meshLink.rememberedProxyId, 'AA:00:00:00:00:42');
      c.meshLink.onProxyWorked!(const ProxyAdvert(id: 'AA:00:00:00:00:43'));
      await tester.pump();
      expect(box.get('lastProxy'), {'id': 'AA:00:00:00:00:43'});
      await closeApp(tester, c, wait: Duration.zero);
    });
  });

  // ===============================================================================================================
  group('5 L-5 the Master tile', () {
    HotelDp dp(int value) => HotelDp(exposed: true, value: value);

    test('bit 0 is the lights, bit 1 the master\'s hold; the texts', () {
      expect([for (final v in [0, 1, 2, 3]) masterLightsText(dp(v))],
          ['Lights: off', 'Lights: on', 'Lights: off', 'Lights: on']);
      expect([for (final v in [0, 1, 2, 3]) masterHeld(dp(v))], [false, false, true, true]);
      expect(hotelMasterTile(dp(2), online: true).caption, 'Master: holding the room off - tap: every light on');
      expect(hotelMasterTile(dp(1), online: true).caption, 'Tap: every light off');
      expect(hotelMasterTile(dp(0), online: true).caption, 'Tap: every light on');
      expect(hotelMasterTile(dp(1), online: true, going: false).value, 'Lights: going off...');
      expect(hotelMasterTile(dp(0), online: true, going: true).value, 'Lights: going on...');
      expect(kMasterHelpText, contains('Any other key releases the master'));
    });

    Future<(SiteController, DpFirmware)> masterRoom(WidgetTester tester, int lights) async {
      final c = await siteController(tester);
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

    testWidgets('a press in a lit room: "going off..." and disabled until DP 0x0205 says dark (an answer with the old lit '
        'bit is not the result)', (tester) async {
      final (c, fw) = await masterRoom(tester, 1);
      (String, bool)? result;
      unawaited(c.pressRoomMaster(kGuest).then((r) => result = r));
      await settle(tester, seconds: 1);
      expect(result, (kMasterAllOffText, true));
      expect(dpSets(c.fake), [(kDpMasterLights, 1)]);
      expect(c.masterGoingOf(kK), isFalse, reason: 'going off');
      expect(c.isMasterPressing(kK), isTrue, reason: 'no second press meanwhile');
      fw.publish(kUK, kDpMasterLights, 3); // held, but a light is still on (the chain runs)
      await tester.pump();
      expect(c.masterGoingOf(kK), isFalse, reason: 'still lit: not the result');
      fw.publish(kUK, kDpMasterLights, 2); // dark, held
      await tester.pump();
      expect(c.masterGoingOf(kK), isNull);
      expect(c.isMasterPressing(kK), isFalse);
      expect(hotelMasterTile(c.masterLightsOf(kK), online: true).caption, startsWith(kMasterHeldText));
      await closeApp(tester, c);
    });

    testWidgets('a press in a dark room: "going on..."; without the lights the wait ends after 3 s', (tester) async {
      final (c, _) = await masterRoom(tester, 0);
      unawaited(c.pressRoomMaster(kGuest));
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.masterGoingOf(kK), isTrue);
      await tester.pump(const Duration(milliseconds: 2400));
      expect(c.masterGoingOf(kK), isTrue);
      await tester.pump(const Duration(milliseconds: 200));
      expect(c.masterGoingOf(kK), isNull, reason: 'kMasterPressSettle');
      await closeApp(tester, c);
    });

    testWidgets('the KTH page: "Lights: going off..." after its tap, a second tap sends nothing; the note says what the '
        'master does', (tester) async {
      final (c, _) = await masterRoom(tester, 1);
      phone(tester);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester, seconds: 2);
      final note = tester.widget<Text>(find.byKey(const ValueKey('kth-note')));
      expect(note.data, contains(kMasterHelpText));
      await tester.tap(find.byKey(const ValueKey('kth-master-tile')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Lights: going off...'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kth-master-tile')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(dpSets(c.fake), [(kDpMasterLights, 1)], reason: 'one press');
      await closeApp(tester, c);
    });

    testWidgets('the room page\'s master line has the help text', (tester) async {
      final (c, _) = await masterRoom(tester, 0);
      phone(tester);
      final room = c.rooms.firstWhere((r) => r.id == kGuest);
      await tester.pumpWidget(appOf(c, RoomDetailScreen(room: room)));
      await settle(tester, seconds: 2);
      expect(find.byKey(const ValueKey('room-master-help')), findsOneWidget);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('6 L-6 key-only tiles', () {
    testWidgets('the key-only tile keeps its board\'s own report while it shows the owner\'s truth', (tester) async {
      final c = await keyOnlyRoom(tester);
      final mirror = tileAt(c, kMirror);
      c.fake.emitOnOff(kOwnerEl, true);
      await tester.pump();
      expect(mirror.onOff, isTrue);
      c.fake.emitOnOff(kMirror, false); // the key-only board says off
      await tester.pump();
      expect(mirror.onOff, isTrue, reason: 'the owner\'s truth is shown');
      expect(mirror.reportedOnOff, isFalse, reason: 'its own report is kept');
      expect(c.outOfStepAt(mirror), isNotNull);
      c.fake.emitOnOff(kMirror, true);
      await tester.pump();
      expect(c.outOfStepAt(mirror), isNull, reason: 'in step again before 1.5 s: nothing');
      await tester.pump(const Duration(seconds: 3));
      expect(mirror.outOfStep, isFalse);
      expect(c.fake.texts({'statesGet'}), isEmpty);
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('out of step for 1.5 s and confirmed by the board\'s STATES: marked, counted, the cell shows it; a report '
        'in step clears it', (tester) async {
      final c = await keyOnlyRoom(tester);
      c.fake.nodes[normalizeNodeUuid(kA)]!.statesPage = statesA(on: false);
      c.fake.nodes[normalizeNodeUuid(kB)]!.statesPage = statesB(on: true);
      final mirror = tileAt(c, kMirror);
      c.fake.emitOnOff(kOwnerEl, true);
      c.fake.emitOnOff(kMirror, false);
      await tester.pump(const Duration(milliseconds: 1400));
      expect(c.fake.texts({'statesGet'}), isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      expect(c.fake.texts({'statesGet'}), ['statesGet ${h4(kUA)} p0', 'statesGet ${h4(kUB)} p0'],
          reason: 'the board itself and (review L190-2) the owner\'s board are asked once');
      await tester.pump(const Duration(milliseconds: 100));
      expect(mirror.outOfStep, isTrue);
      expect(c.outOfStepCount(kA), 1);
      expect(c.outOfStepOf(kA)!.$2, mirror.label);
      phone(tester);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await settle(tester, seconds: 1);
      expect(find.byKey(ValueKey('out-of-step-$kMirror')), findsOneWidget);
      c.fake.emitOnOff(kMirror, true);
      await tester.pump();
      expect(mirror.outOfStep, isFalse);
      await tester.pump();
      expect(find.byKey(ValueKey('out-of-step-$kMirror')), findsNothing);
      expect(c.outOfStepCount(kA), 1, reason: 'the count stays for the diagnostics page');
      await closeApp(tester, c);
    });

    testWidgets('a report that was only lost on its way: the board\'s STATES says in step - no mark, no count',
        (tester) async {
      final c = await keyOnlyRoom(tester);
      c.fake.nodes[normalizeNodeUuid(kA)]!.statesPage = statesA(on: true);
      c.fake.nodes[normalizeNodeUuid(kB)]!.statesPage = statesB(on: true);
      final mirror = tileAt(c, kMirror);
      c.fake.emitOnOff(kOwnerEl, true);
      c.fake.emitOnOff(kMirror, false);
      await tester.pump(const Duration(seconds: 3));
      expect(c.fake.texts({'statesGet'}), hasLength(2), reason: 'one check: each board once');
      expect(mirror.outOfStep, isFalse);
      expect(c.outOfStepCount(kA), 0);
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('a key-only tap goes to the owner only while the owner is ready and not unreachable', (tester) async {
      final c = await keyOnlyRoom(tester);
      final mirror = tileAt(c, kMirror);
      final owner = tileAt(c, kOwnerEl);
      expect(c.commandTargetOf(mirror), same(owner));
      c.reach[normalizeNodeUuid(kB)] = NodeReach.unreachable;
      expect(c.commandTargetOf(mirror), same(mirror));
      c.answerOnOff();
      unawaited(c.setLampOnOff(mirror, true));
      await settle(tester, seconds: 1);
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kMirror)} on'], reason: 'its board asks the owner (room link)');
      // review fix L190-3: its own element's answer is what it shows - the absent owner's unknown truth is not copied
      expect(mirror.displayOn, isTrue);
      expect(mirror.onOff, isTrue);
      expect(c.outOfStepAt(mirror), isNull, reason: 'no comparison with an owner that does not serve it');
      c.reach[normalizeNodeUuid(kB)] = NodeReach.active;
      owner.bindState = LampBindState.binding;
      expect(c.commandTargetOf(mirror), same(mirror), reason: 'an owner that is not ready');
      owner.bindState = LampBindState.ready;
      expect(c.commandTargetOf(owner), same(owner), reason: 'an owner is its own target');
      await closeApp(tester, c, wait: Duration.zero);
    });

    testWidgets('a phone scene with the key-only and the owner entry of one lamp sends ONE Set, to the owner, as the '
        'first entry says', (tester) async {
      final c = await keyOnlyRoom(tester);
      c.answerOnOff();
      final scene = SceneModel(id: 's1', name: 'Bed', nodes: [
        SceneNode(nodeId: kA, lamps: [SceneLamp(elementIndex: 4, deviceType: kDevSwitch, deviceNumber: 9)]),
        SceneNode(nodeId: kB, lamps: [SceneLamp(elementIndex: 0, deviceType: kDevSwitch, deviceNumber: 9, isOn: false)]),
      ]);
      final resolved = SceneTargets.resolve(scene, SceneActivationService.commandTilesOf(c));
      expect([for (final t in resolved.commands) (t.$1.elementAddress, t.$2)], [(kOwnerEl, true)]);
      unawaited(SceneActivationService.activateScene(scene, c));
      await settle(tester, seconds: 1);
      expect(c.fake.texts({'onOffSet'}), ['onOffSet ${h4(kOwnerEl)} on']);
      final all = SceneTargets.all(SceneActivationService.commandTilesOf(c), true);
      expect(all.commands.where((t) => t.$1.elementAddress == kOwnerEl), hasLength(1), reason: 'All ON: once too');
      await closeApp(tester, c);
    });

    testWidgets('the AD IO room-device picker names a device with relays on two boards', (tester) async {
      final c = await siteController(tester);
      await c.addBoard(v080Board(kA, kUA, [(kDevSwitch, 1, 0)]), 'Bed left');
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 1, 0), (kDevSwitch, 2, 0)]), 'Bed right');
      await addRoom(c, kGuest, 'Guest 101', boards: [kA, kB]);
      c.setTiles([tile(kA, kUA, 1, module: 0), tile(kB, kUB, 1, module: 0), tile(kB, kUB, 2, number: 2, module: 0)]);
      final choices = c.roomDeviceChoices(kA);
      expect(choices, [
        (0x0001, 'Lamp 1 (Bed left) (relay on 2 boards)'),
        (0x0002, 'Lamp 2 (Bed right)'),
      ]);
      await closeApp(tester, c, wait: Duration.zero);
    });

    // review fix L190-8: the diagnostics row and the KTH / corridor rows are rendered (the test checked a constant only)
    testWidgets('the diagnostics row: "never" before, the count and the tile after a confirmed mark; the KTH page and the '
        'corridor page say "This panel is out of step" on the marked key-only row', (tester) async {
      final c = await siteController(tester);
      final fw = DpFirmware(c.fake);
      await c.addBoard(v093Board(kK, kUK, const [(kDevSwitch, 9, kMapModuleNoRelay)]), 'KIPL-KTH-A1B2C3');
      await c.addBoard(v093Board(kD, kUD, const [(kDevSwitch, 9, kMapModuleNoRelay)]), 'Room 101 door');
      await c.addBoard(v080Board(kB, kUB, [(kDevSwitch, 9, 0), (kDevScene, 1, 7)]), 'Living right');
      await addRoom(c, kGuest, 'Guest 101', boards: [kK, kD, kB]);
      fw.shows[kUK] = {kDpKeyCard: kKeyCardIn, kDpOccupancy: 1};
      fw.shows[kUD] = {kDpCorridorLock: kCorridorFree};
      final kth = tile(kK, kUK, 1, number: 9, module: kMapModuleNoRelay);
      final door = tile(kD, kUD, 1, number: 9, module: kMapModuleNoRelay);
      c.setTiles([kth, door, ...tilesB()]);
      phone(tester);
      tester.view.physicalSize = const Size(1600, 8000); // the diagnostics list down to its Commands section
      await tester.pumpWidget(appOf(c, NodeDiagnosticsScreen(nodeUuid: kK)));
      await settle(tester, seconds: 1);
      expect(c.outOfStepOf(kK), isNull);
      expect(find.textContaining('never (a key-only device of this panel always followed its relay board)'),
          findsOneWidget);
      // lamp 9's relay on, both panels' key LEDs off - and the boards' STATES say so
      c.fake.nodes[normalizeNodeUuid(kK)]!.statesPage = const [0, 1, 1, 1, 0x02, 0, 0];
      c.fake.nodes[normalizeNodeUuid(kD)]!.statesPage = const [0, 1, 1, 1, 0x02, 0, 0];
      c.fake.nodes[normalizeNodeUuid(kB)]!.statesPage = statesB(on: true);
      c.fake.emitOnOff(kOwnerEl, true);
      c.fake.emitOnOff(kUK + 1, false);
      c.fake.emitOnOff(kUD + 1, false);
      await settle(tester, seconds: 3);
      expect([kth.outOfStep, door.outOfStep], [true, true]);
      expect(find.textContaining('1 time(s), last: ${kth.label} at '), findsOneWidget, reason: 'the diagnostics row');
      expect(kOutOfStepText, 'This panel is out of step');
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester, seconds: 2);
      expect(find.text(kOutOfStepText), findsOneWidget, reason: 'the KTH page\'s row');
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kD))));
      await settle(tester, seconds: 2);
      expect(c.isCorridorPanel(kD), isTrue);
      expect(find.text(kOutOfStepText), findsOneWidget, reason: 'the corridor page\'s row');
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('7 L-7 the AD IO pages', () {
    test('the poll every 15 s asks the channels of the page on top; the module page under a channel page waits', () {
      expect(kInputLivePollEvery, const Duration(seconds: 15));
      fakeAsync((async) {
        final h = InHarness(async);
        h.service.startLive(kInUuid); // the module page
        async.elapse(ms(100));
        h.service.startLive(kInUuid, first: 3, count: 1); // Input 4's page on top
        async.elapse(sec(15));
        h.service.stopLive(kInUuid, first: 3, count: 1);
        async.elapse(sec(15));
        final polls = [for (final r in h.fake.requests) if (r.text == 'vendor 0040 d9') '${r.at.inMilliseconds} ${r.params}'];
        expect(polls, ['0 [0, 0]', '100 [3, 1]', '15000 [3, 1]', '30000 [0, 0]']);
        h.service.stopLive(kInUuid);
        expect(h.service.isPolling, isFalse);
      });
    });

    test('an EVENT_NOTIFY gap polls at once while a page shows the module', () {
      fakeAsync((async) {
        final h = InHarness(async);
        h.service.startLive(kInUuid);
        async.elapse(sec(1));
        final from = h.fake.requests.length;
        InputEventNotify n(int seq) =>
            InputEventNotify(source: 0, event: kInEventOnEdge, seq: seq, action: 0, result: 0, scene: 0);
        h.fake.emitVendor(kIn, kOpInEventNotify, n(10).toBytes());
        async.elapse(ms(100));
        expect(h.fake.requests.skip(from).where((r) => r.text == 'vendor 0040 d9'), isEmpty, reason: 'the first seq');
        h.fake.emitVendor(kIn, kOpInEventNotify, n(11).toBytes());
        async.elapse(ms(100));
        expect(h.fake.requests.skip(from).where((r) => r.text == 'vendor 0040 d9'), isEmpty, reason: 'no gap');
        h.fake.emitVendor(kIn, kOpInEventNotify, n(14).toBytes()); // 12 and 13 were lost
        async.elapse(ms(10));
        expect(h.fake.requests.skip(from).where((r) => r.text == 'vendor 0040 d9'), hasLength(1));
        h.service.stopLive(kInUuid);
      });
    });

    test('the recipes: no SENSOR_PUB; the two-way switch 30 ms (an own debounce other than 50 kept), the door and the '
        'balcony 50 ms', () {
      expect(kTwoWayDebounceMs, 30);
      InputChannelConfig digital(int debounce) =>
          InputChannelConfig(type: kInTypeDigital, switchType: kInSwitchLatching, debounceMs: debounce);
      expect(roomInputDebounceOf(null, kind: RoomInputKind.twoWay), 30);
      expect(roomInputDebounceOf(digital(50), kind: RoomInputKind.twoWay), 30);
      expect(roomInputDebounceOf(digital(200), kind: RoomInputKind.twoWay), 200);
      expect(roomInputDebounceOf(null, kind: RoomInputKind.door), 50);
      expect(roomInputDebounceOf(digital(20), kind: RoomInputKind.balcony), 20);
      expect(twoWayRecipe(channel: 0, lamp: 3).config.debounceMs, 30);
      for (final r in [
        twoWayRecipe(channel: 0, lamp: 3),
        doorRecipe(channel: 0, normallyClosed: true),
        balconyRecipe(channel: 1, lights: const [5]),
      ]) {
        expect(r.config.hasFlag(kInFlagSensorPub), isFalse, reason: '${r.kind}');
        expect(r.config.hasFlag(kInFlagNotify), isTrue);
      }
      expect(doorRecipe(channel: 0, normallyClosed: true).config.debounceMs, 50);
    });
  });

  // ===============================================================================================================
  group('8 L-8 rebuild scoping', () {
    test('the owner index answers as the 1.8.0 walk: one owner of the same room, none with two, none in Favorites', () {
      bool fav(RoomModel r) => r.id == kFav;
      final a = tilesA();
      final b = tilesB();
      final rooms = [
        RoomModel(id: kFav, name: 'Favorites', boardUuids: const []),
        RoomModel(id: kGuest, name: 'Guest 101', boardUuids: [kA, kB]),
      ];
      final index = OwnerIndex.build([...a, ...b], rooms, isFavorites: fav);
      expect(index.ownerOf(a[4]), same(b[0]));
      expect(index.ownerOf(b[0]), isNull);
      expect(index.mirrorsOf(b[0]), [a[4]]);
      final c3 = tile(kC, kUC, 1, number: 9, module: 0);
      final two = OwnerIndex.build([...a, ...b, c3], [rooms[0], RoomModel(id: kGuest, name: 'G', boardUuids: [kA, kB, kC])],
          isFavorites: fav);
      expect(two.ownerOf(a[4]), isNull, reason: 'two boards hold the relay');
      expect(two.mirrorsOf(b[0]), isEmpty);
      final inFav = OwnerIndex.build([...a, ...b], [RoomModel(id: kFav, name: 'Favorites', boardUuids: [kA, kB])],
          isFavorites: fav);
      expect(inFav.ownerOf(a[4]), isNull, reason: 'Favorites is no room');
    });

    testWidgets('the controller\'s owner map follows a room change and a direct change of its lists', (tester) async {
      final c = await keyOnlyRoom(tester);
      final mirror = tileAt(c, kMirror);
      expect(c.ownerTileOf(mirror), same(tileAt(c, kOwnerEl)));
      await c.assignBoardToRoom(kB, kFav);
      expect(c.ownerTileOf(mirror), isNull, reason: 'its relay board left the room');
      c.rooms.firstWhere((r) => r.id == kGuest).boardUuids.add(kB); // straight into the lists, as the tests do
      c.rooms.firstWhere((r) => r.id == kFav).boardUuids.remove(kB);
      await tester.pump();
      expect(c.ownerTileOf(mirror), same(tileAt(c, kOwnerEl)), reason: 'the next event builds the map again');
      await closeApp(tester, c); // the room link job of the move runs out
    });

    testWidgets('the pending look only when a command still runs after 300 ms', (tester) async {
      final c = await keyOnlyRoom(tester);
      final lamp1 = tileAt(c, kUA + 1);
      c.fake.onRequest = (r) {
        if (r.kind == 'onOffSet' && r.address == kUA + 1) {
          c.fake.later(const Duration(milliseconds: 150), () => c.fake.emitOnOff(r.address!, r.onOff!));
        }
      };
      unawaited(c.setLampOnOff(lamp1, true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(lamp1.pendingOnOff, isTrue);
      expect(c.showsPending(lamp1), isFalse, reason: 'a quick answer never flashes the look');
      await tester.pump(const Duration(milliseconds: 100));
      expect(lamp1.pendingOnOff, isNull);
      c.fake.onRequest = null; // the next Set gets no answer
      unawaited(c.setLampOnOff(lamp1, false));
      await tester.pump(const Duration(milliseconds: 299));
      expect(c.showsPending(lamp1), isFalse);
      await tester.pump(const Duration(milliseconds: 2));
      expect(c.showsPending(lamp1), isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(c.showsPending(lamp1), isFalse);
      await closeApp(tester, c, wait: Duration.zero);
    });

    // review fix L190-8: the 2M lamp cell itself is checked (a literal 250 ms there passed the constant's check)
    testWidgets('the cross-fades take 120 ms - the device tile\'s constant and the 2M lamp cell\'s icon and bar',
        (tester) async {
      expect(kTileIconSwitch, const Duration(milliseconds: 120));
      expect(kPendingLookAfter, const Duration(milliseconds: 300));
      final c = await keyOnlyRoom(tester);
      phone(tester);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kA))));
      await settle(tester, seconds: 1);
      final cell = find.byKey(ValueKey('lamp-cell-${kUA + 1}'));
      final icon = tester.widgetList<AnimatedSwitcher>(find.descendant(of: cell, matching: find.byType(AnimatedSwitcher)));
      final bar = tester.widgetList<AnimatedContainer>(find.descendant(of: cell, matching: find.byType(AnimatedContainer)));
      expect(icon.map((w) => w.duration), [const Duration(milliseconds: 120)]);
      expect(bar.map((w) => w.duration), [const Duration(milliseconds: 120)]);
      await closeApp(tester, c);
    });
  });

  // ===============================================================================================================
  group('9 L-9 the services with the card out', () {
    testWidgets('the KTH page says DND needs the card, MMR / laundry do not', (tester) async {
      final c = await siteController(tester);
      final fw = DpFirmware(c.fake);
      await c.addBoard(v093Board(kK, kUK, const [(kDevDoNotDisturb, 1, 7), (kDevMakeMyRoom, 1, 7)]), 'KIPL-KTH-A1B2C3');
      fw.shows[kUK] = {kDpKeyCard: kKeyCardNone, kDpOccupancy: 0, kDpMasterLights: 0};
      c.setTiles([
        tile(kK, kUK, 1, type: kDevDoNotDisturb, number: 1, module: 7, on: false),
        tile(kK, kUK, 2, type: kDevMakeMyRoom, number: 1, module: 7, on: false),
      ]);
      phone(tester);
      await tester.pumpWidget(appOf(c, DeviceDetailScreen(node: ProvisionedMeshNode(kK))));
      await settle(tester, seconds: 2);
      expect(find.byKey(const ValueKey('kth-services-note')), findsOneWidget);
      expect(find.text(kServicesCardNoteText), findsOneWidget);
      await closeApp(tester, c);
    });
  });
}

KiplComposition loadComp(Harness h) {
  final node = h.fake.nodes.values.first;
  return KiplComposition.fromPlugin(header: node.header, elements: node.elements);
}
