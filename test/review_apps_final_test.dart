// review_apps_final_test.dart - Lumflux Swift 1.2.1 (18-Oct-2026): the Lumflux findings 1-5 of the review
// Tests\build\session_20261018\reports\review_apps_final.md, one group per finding ("final-1" .. "final-5"),
// against the fakes of the earlier review tests (FakeMeshRequests + FakeNode, the MeshController test hooks).
//   final-1  a board provisioned under V0.6.x and flashed to V0.7.0 (same node, same layout hash): the
//            composition is read again once, the Scene models are bound, the Scene Server joins the groups of the
//            OnOff Servers; a V0.6.x board gets no Composition Data Get at its connects
//   final-2  the radar closed during its checks while Bluetooth is off: no 45-s scan without a screen later
//   final-3  a radar reopened while the previous one's start is still in its checks gets the scan
//   final-4  after a failed add the radar stands still (no scan runs) and offers "Scan again"
//   final-5  an add that fails because the board's UUID was not seen keeps the reconnect the hold had kept

import 'dart:async';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/mesh_scene_service.dart';
import 'package:ble_mesh_app/mesh/node_configurator.dart';
import 'package:ble_mesh_app/views/scanning/ble_scan_provision_screen.dart';
import 'package:ble_mesh_app/views/scanning/radar_painter.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'mesh_link_test.dart' show ms, sec;
import 'node_configurator_test.dart' as nc;
import 'review_lumflux_121_test.dart' show ControllerHarness, app, mockPluginChannels, newBoard;
import 'segoe_font.dart';

/// The elements of bench_mesh4 as a V0.7.0 panel (the twin-written fixture: Scene Server + Scene Setup Server on
/// element 0) - what the board answers to a Composition Data Get after its wire flash.
List<Map<String, dynamic>> v070Elements() => nc.benchMesh4().elements;

/// True while the radar's sweep turns (the AnimatedBuilder around the RadarPainter).
bool radarTurning(WidgetTester tester) {
  final paint = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is RadarPainter);
  final builder = tester.widget<AnimatedBuilder>(find.ancestor(of: paint, matching: find.byType(AnimatedBuilder)).first);
  return (builder.animation as AnimationController).isAnimating;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 1.10.0: Keetronics' scanning fonts (label 20, caption 18) are measured in the app's Segoe UI - the test font's
  // one-em glyphs squeezed final-4's "Scan again" card to a 61 px text column (no phone draws it so)
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => mockPluginChannels(messenger));

  /// A controller in fake time with the network loaded; [ready] = Bluetooth ready.
  ControllerHarness fakeController(FakeAsync async, {bool ready = true}) {
    final h = ControllerHarness(now: async.getClock(DateTime(2026, 10, 18, 9)).now)..clockElapsed = () => async.elapsed;
    h.c.networkLoaded = true;
    if (ready) h.ble.add(BleStatus.ready);
    async.flushMicrotasks();
    return h;
  }

  // ===============================================================================================
  group('final-1 a board flashed from V0.6.x to V0.7.0 (still in the network) gets its Scene models', () {
    test('the MAP says 0.7.0 where 0.6.2 was recorded: one Composition Data Get, Scene Server + Scene Setup Server '
        'bound, the Scene Server joins the groups of the OnOff Servers; nothing bound is sent again; the next '
        'connect is MAP page 0 only', () {
      fakeAsync((async) {
        final h = nc.Harness(async, node: nc.benchMesh4V06x());
        final node = h.fake.nodeAt(nc.kNode)!;
        final first = h.run();
        expect(first.complete, isTrue);
        expect(h.fake.texts({'compositionGet'}), isEmpty);
        expect(h.record.notes[kNoteFirmware], '0.6.2', reason: 'the firmware is recorded with the configuration');
        expect(first.models.where((m) => m.modelId == kSigSceneServer), isEmpty);
        // the user had the board's switches follow two groups (Input Node default group: subscribeNodeToGroup)
        node.subscribe(1, kSigGenericOnOffServer, 0xC000);
        node.subscribe(2, kSigGenericOnOffServer, 0xC000);
        node.subscribe(3, kSigGenericOnOffServer, 0xC001);
        // the wire flash to V0.7.0 (no erase): same node, same device layout; element 0 gains 0x1203 / 0x1204
        node.setMapFirmware(const [0, 7, 0]);
        node.compositionOnGet = v070Elements();

        final from = h.fake.requests.length;
        final again = h.run(readStates: false); // MeshLinkSession.onConnected re-checks a complete node so
        expect(h.fake.textsFrom(from), [
          'mapGet 0010 p0',
          'compositionGet 0010',
          'bind 0010 1203',
          'bind 0010 1204',
          'subscribe 0010 1203 + c000',
          'subscribe 0010 1203 + c001',
        ], reason: 'no AppKey Add, no bind or publication of a model that was already done');
        expect(again.ok, isTrue);
        expect(again.health, NodeHealth.ok);
        expect(again.stepsDone, again.stepsTotal);
        expect(again.composition!.elements[0].sigModels, containsAll([kSigSceneServer, kSigSceneSetupServer]));
        expect(sceneElementsOf(again.composition!, nc.kNode).canStore, isTrue, reason: 'mesh scenes can use it');
        final rec = h.record;
        expect(rec.isBound(0, kSigSceneServer), isTrue);
        expect(rec.isBound(0, kSigSceneSetupServer), isTrue);
        expect(rec.notes[kNoteFirmware], '0.7.0');
        expect(rec.notes.containsKey(kNoteSceneGroupsDue), isFalse);
        expect(node.subscriptions[0]?[kSigSceneServer], [0xC000, 0xC001]);
        expect(h.log.any((l) => l.contains('[CONFIG]') && l.contains('firmware 0.6.2 -> 0.7.0: composition read again, '
            'Scene models bound') && l.contains('Scene Server subscribed to 0xC000, 0xC001')), isTrue, reason: h.log.join('\n'));

        // once per firmware change: the next connects send MAP page 0 only
        for (var i = 0; i < 2; i++) {
          final next = h.fake.requests.length;
          expect(h.run(readStates: false).ok, isTrue);
          expect(h.fake.textsFrom(next), ['mapGet 0010 p0']);
        }
      });
    });

    test('a V0.6.x board never gets a Composition Data Get at its connects; a record of an earlier build (no firmware '
        'noted) reads it again only when the MAP says 0.7.0 or later and the composition has no Scene Server', () {
      // V0.6.2 board: connect after connect, MAP page 0 only - also for a record without the firmware
      fakeAsync((async) {
        final h = nc.Harness(async, node: nc.benchMesh4V06x());
        expect(h.run().complete, isTrue);
        h.record.notes.remove(kNoteFirmware); // a record written by 1.2.1 before final-1
        for (var i = 0; i < 3; i++) {
          final from = h.fake.requests.length;
          expect(h.run(readStates: false).ok, isTrue);
          expect(h.fake.textsFrom(from), ['mapGet 0010 p0']);
        }
        expect(h.fake.texts({'compositionGet'}), isEmpty);
        expect(h.record.notes[kNoteFirmware], '0.6.2');
      });

      // a board provisioned under V0.7.0 or later (its composition has the Scene Server), record without the
      // firmware (1.4.0: the twin's fixture is a V0.8.0 board now - it was 0.7.0)
      fakeAsync((async) {
        final h = nc.Harness(async);
        expect(h.run().complete, isTrue);
        h.record.notes.remove(kNoteFirmware);
        final from = h.fake.requests.length;
        expect(h.run(readStates: false).ok, isTrue);
        expect(h.fake.textsFrom(from), ['mapGet 0010 p0']);
        expect(h.record.notes[kNoteFirmware], '0.8.0');
      });

      // record without the firmware, V0.6.x composition, MAP 0.7.0 (flashed before this build): read again once; a
      // firmware whose page 0 still has no Scene Server is not asked again
      fakeAsync((async) {
        final h = nc.Harness(async, node: nc.benchMesh4V06x());
        expect(h.run().complete, isTrue);
        h.record.notes.remove(kNoteFirmware);
        h.fake.nodeAt(nc.kNode)!.setMapFirmware(const [0, 7, 0]); // the node answers its old page 0
        var from = h.fake.requests.length;
        expect(h.run(readStates: false).ok, isTrue);
        expect(h.fake.textsFrom(from), ['mapGet 0010 p0', 'compositionGet 0010']);
        expect(h.record.notes[kNoteFirmware], '0.7.0');
        expect(h.log.any((l) => l.contains('firmware unknown -> 0.7.0') && l.contains('no new model')), isTrue);
        from = h.fake.requests.length;
        expect(h.run(readStates: false).ok, isTrue);
        expect(h.fake.textsFrom(from), ['mapGet 0010 p0']);
      });

      // a node just provisioned: step 1 read the composition, nothing is read twice
      fakeAsync((async) {
        final h = nc.Harness(async, node: nc.benchMesh4V06x()..compositionKnown = false);
        h.fake.nodeAt(nc.kNode)!.setMapFirmware(const [0, 7, 0]);
        expect(h.run().complete, isTrue);
        expect(h.fake.texts({'compositionGet'}), ['compositionGet 0010']);
        expect(h.record.notes[kNoteFirmware], '0.7.0');
      });
    });

    test('no answer: the Composition Data Get is asked again at the next connect; a Scene Server subscription '
        'without an answer is sent at the next connect, without another Get', () {
      fakeAsync((async) {
        final h = nc.Harness(async, node: nc.benchMesh4V06x());
        final node = h.fake.nodeAt(nc.kNode)!;
        expect(h.run().complete, isTrue);
        node.subscribe(1, kSigGenericOnOffServer, 0xC000);
        node.setMapFirmware(const [0, 7, 0]);
        node.compositionOnGet = v070Elements();

        h.fake.script('compositionGet 0010', [null, null]);
        var from = h.fake.requests.length;
        final noGet = h.run(readStates: false);
        expect(h.fake.textsFrom(from), ['mapGet 0010 p0', 'compositionGet 0010', 'compositionGet 0010']);
        expect(noGet.complete, isTrue, reason: 'the board works on with what it had');
        expect(h.record.notes[kNoteFirmware], '0.6.2', reason: 'not recorded: the next connect asks again');

        h.fake.script('subscribe 0010 1203 + c000', [null, null, null]);
        from = h.fake.requests.length;
        expect(h.run(readStates: false).ok, isTrue);
        expect(h.fake.textsFrom(from), [
          'mapGet 0010 p0',
          'compositionGet 0010',
          'bind 0010 1203',
          'bind 0010 1204',
          'subscribe 0010 1203 + c000',
          'subscribe 0010 1203 + c000',
          'subscribe 0010 1203 + c000',
        ]);
        expect(h.record.notes[kNoteFirmware], '0.7.0');
        expect(h.record.notes[kNoteSceneGroupsDue], ['0/c000'], reason: 'the group is taken before the Get: the '
            'library forgets the subscriptions with it');
        expect(node.subscriptions, isEmpty, reason: 'the fake plays the library');

        from = h.fake.requests.length;
        expect(h.run(readStates: false).ok, isTrue);
        expect(h.fake.textsFrom(from), ['mapGet 0010 p0', 'subscribe 0010 1203 + c000']);
        expect(h.record.notes.containsKey(kNoteSceneGroupsDue), isFalse);
        from = h.fake.requests.length;
        h.run(readStates: false);
        expect(h.fake.textsFrom(from), ['mapGet 0010 p0']);
      });
    });
  });

  // ===============================================================================================
  group('final-2 the radar closed during its checks', () {
    test('Bluetooth off, Back within the 3-s Bluetooth wait: no 45-s scan starts when Bluetooth comes on', () {
      fakeAsync((async) {
        final h = fakeController(async, ready: false);
        h.ble.add(BleStatus.poweredOff);
        async.flushMicrotasks();
        h.c.startUnprovisionedScan();
        async.elapse(ms(500));
        expect(h.c.scanStarting, isTrue, reason: '"Preparing the scan..."');
        h.c.stopUnprovisionedScan(); // Back
        async.elapse(sec(4)); // the checks end with "Bluetooth not ready"
        expect(h.c.scanStarting, isFalse);
        expect(h.c.meshLink.scanHeld, isFalse);
        h.ble.add(BleStatus.ready);
        async.elapse(sec(5));
        expect(h.newBoardScans, 0, reason: 'before the fix a scan with no screen started here');
        expect(h.c.isScanningUnprovisioned, isFalse);
        expect(h.c.meshLink.scanHeld, isFalse);
        h.c.dispose();
      });
    });
  });

  // ===============================================================================================
  group('final-3 a radar reopened during the previous one\'s checks', () {
    test('radar B joins the start of radar A (one hold, one permission request) and gets the scan', () {
      fakeAsync((async) {
        final h = fakeController(async);
        h.permissionGate = Completer<String?>(); // radar A's checks wait (the permission dialog)
        var aDone = false;
        var bDone = false;
        h.c.startUnprovisionedScan().then((_) => aDone = true);
        async.flushMicrotasks();
        expect(h.c.scanStarting, isTrue);
        h.c.stopUnprovisionedScan(); // radar A: Back
        h.c.startUnprovisionedScan().then((_) => bDone = true); // radar B at once
        async.flushMicrotasks();
        expect(bDone, isFalse, reason: 'B waits for the start it joined');
        h.permissionGate!.complete(null);
        async.flushMicrotasks();
        expect(h.c.isScanningUnprovisioned, isTrue, reason: 'before the fix: "Search finished", no scan, no hint');
        expect(h.newBoardScans, 1);
        expect(h.asks, 1);
        expect(aDone && bDone, isTrue);
        expect(h.c.meshLink.scanHeld, isTrue);
        h.c.stopUnprovisionedScan();
        expect(h.c.meshLink.scanHeld, isFalse, reason: 'one hold, ended once');
        h.c.dispose();
      });
    });
  });

  // ===============================================================================================
  group('final-4 after a failed add', () {
    testWidgets('the radar stands still while no scan runs, and offers "Scan again"', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await tester.pumpWidget(app(h.c, const BleScanProvisionScreen(roomId: 'room_favorites')));
      await tester.pump(); // the post-frame start
      await tester.pump(const Duration(milliseconds: 10));
      expect(h.c.isScanningUnprovisioned, isTrue);
      expect(radarTurning(tester), isTrue);

      h.scan!.add(newBoard(withData: false)); // listed, but its device UUID never came: the add fails
      await tester.pump(); // the board's tile is built (its scale-in starts at 0)
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('KIPL-2M-D4E5F6'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the error dialog opens
      expect(find.text('Provisioning Failed'), findsOneWidget);
      expect(h.c.isScanningUnprovisioned, isFalse, reason: 'provision() stopped the scan');
      expect(radarTurning(tester), isFalse, reason: 'before the fix the sweep turned again with no scan running');

      await tester.tap(find.text('OK'));
      await tester.pump(const Duration(seconds: 1));
      expect(radarTurning(tester), isFalse);
      expect(find.byKey(const ValueKey('scan_again')), findsOneWidget);
      await tester.tap(find.text('Scan again'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(h.c.isScanningUnprovisioned, isTrue);
      expect(h.newBoardScans, 2);
      expect(radarTurning(tester), isTrue, reason: 'the sweep turns with the scan');
      expect(find.byKey(const ValueKey('scan_again')), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      h.c.dispose();
      await tester.pump();
    });
  });

  // ===============================================================================================
  group('final-5 an add that fails at the UUID look-up', () {
    test('the board was not seen with its UUID: the add fails, and the reconnect the hold had kept runs', () {
      fakeAsync((async) {
        final h = fakeController(async);
        // a proxy connect that found nothing: a reconnect is due in 6 s
        h.c.meshLink.connectTo();
        async.elapse(sec(17));
        expect(h.c.meshLink.reconnectPending, isTrue);
        final scans = h.backend.scans;
        h.c.startUnprovisionedScan(); // the hold keeps the reconnect for later
        async.flushMicrotasks();
        expect(h.c.meshLink.reconnectPending, isFalse);
        h.scan!.add(newBoard(withData: false)); // no 0x1827 service data in its adverts
        async.flushMicrotasks();
        ProvisionResult? result;
        h.c.provision(h.c.unprovisionedDevices.values.single).then((r) => result = r);
        async.flushMicrotasks();
        expect(result, ProvisionResult.failed);
        expect(h.c.provisioningStatusText, contains('not seen in the last scan'));
        expect(h.provisioned, isEmpty);
        expect(h.c.meshLink.scanHeld, isFalse);
        expect(h.c.meshLink.reconnectPending, isTrue, reason: 'before the fix the hold ended without it');
        async.elapse(sec(7));
        expect(h.backend.scans, scans + 1, reason: 'the reconnect ran');
        h.c.dispose();
      });
    });
  });
}
