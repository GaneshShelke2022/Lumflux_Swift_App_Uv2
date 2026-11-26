// review_lumflux_121_test.dart - Lumflux Swift 1.2.1 (18-Oct-2026): the fixes of the review
// Tests\build\session_20261018\reports\review_lumflux.md, one group per finding, against fakes: the link's
// FakeLinkBackend (mesh_link_test.dart), a scripted scan for new boards, scripted permissions and Bluetooth
// status, mocked plugin channels - in fake time where the fix is about time.
//   A1  the scan for new boards holds the proxy link from its FIRST check on (a resume / Bluetooth ready during
//       the permission dialog starts no proxy scan and no second permission request); every early return ends
//       the hold; a scan another scan replaced (onDone) restarts once, then ends with a reason; holds count
//   A2  the reasons: a network load that fails without a message ends at once; a re-add scan error is shown
//   A3  RxAndroidBle's scan-start throttle (2147483646) becomes a readable text with its retry time
//   A4  each Bluetooth status its own text (the radar banner too); a scan refused for Bluetooth runs by itself
//       when Bluetooth is ready, not after the screen closed
//   A5  later adverts of a listed board fill in its name and device UUID
//   A6  leaving the Add Board screen stops its scan
//   A9  startUp(): a storage (Hive) that does not open still loads the network, and says why
//   B1  a connect that found only the provisioning service is a stale GATT table: cache cleared while connected,
//       then retried
//   B2  the cache is cleared before the disconnect; "not connected" is reported, not swallowed
//   B3  a provisioner without a unicast address (imported network) breaks neither provisioners, ownAddress nor
//       transactionId
//   B4  no proxy in 3 scans: a 0x1827 check marks reset / reflashed nodes as left the mesh; the reconnect loop
//       stops when every node has left
//   B5  Cancel while connecting to the new board ends the connect at once
//   section 6: a delayed scan start is shown and the scan still runs its full length; resume() respects the hold
// A7 and B6 (the plugin's provisioning flow) are in plugin_kipl1_test.dart.

import 'dart:async';
import 'dart:convert';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/mesh/input_node_service.dart';
import 'package:ble_mesh_app/mesh/mesh_link.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:ble_mesh_app/mesh/node_config_store.dart';
import 'package:ble_mesh_app/models/mesh_scene_model.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/views/boards/add_board_screen.dart';
import 'package:ble_mesh_app/views/scanning/ble_scan_provision_screen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'mesh_link_test.dart' show FakeLinkBackend, LinkHarness, SessionHarness, advert, kUuid, ms, sec;

const String _ns = 'fr.dooz.nordic_nrf_mesh';
const MethodChannel _methods = MethodChannel('$_ns/mesh_manager_api/methods');
const EventChannel _events = EventChannel('$_ns/mesh_manager_api/events');

/// The Android device id of the new board (its MAC; bytes 10..15 of [kUuid]).
const String kBoardId = 'A1:B2:C3:D4:E5:F6';

List<int> uuidBytes(String uuid) {
  final hex = uuid.replaceAll('-', '');
  return [for (var i = 0; i < 32; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
}

/// An advert of the new board (0x1827); [withData] false = without the service data, [name] '' = before the
/// scan response.
DiscoveredDevice newBoard({String name = 'KIPL-2M-D4E5F6', bool withData = true, int rssi = -50}) =>
    DiscoveredDevice(
      id: kBoardId,
      name: name,
      serviceData: withData ? {Uuid.parse('1827'): Uint8List.fromList([...uuidBytes(kUuid), 0x00, 0x00])} : const {},
      manufacturerData: Uint8List(0),
      rssi: rssi,
      serviceUuids: [Uuid.parse('1827')],
    );

/// A MeshController on fakes: the link backend, the scans, the permissions, the Bluetooth status and the
/// plugin's provisioning are scripted.
class ControllerHarness {
  ControllerHarness({DateTime Function()? now}) {
    backend = FakeLinkBackend(() => clockElapsed());
    c = MeshController(
      store: NodeConfigStore(MapNodeConfigBackend()),
      inputBackend: MapInputNodeBackend(),
      meshSceneBackend: MapMeshSceneBackend(),
      linkBackend: backend,
      bleStatusStream: ble.stream,
      newBoardScan: _openScan,
      unprovisionedScan: () {
        unprovisionedScans++;
        return _openScan(count: false);
      },
      askPermissions: () async {
        asks++;
        final gate = permissionGate;
        return gate != null ? gate.future : permission;
      },
      checkPermissions: () async => permission,
      provisionNode: (device, uuid, events) async {
        provisioned.add(uuid);
        return ProvisionedMeshNode(uuid);
      },
      now: now,
    );
  }

  /// The fake time of the backend log (set by fake-time tests).
  Duration Function() clockElapsed = () => Duration.zero;

  late final FakeLinkBackend backend;
  late final MeshController c;
  final StreamController<BleStatus> ble = StreamController<BleStatus>.broadcast();

  /// What the permission check answers; [permissionGate] holds it open (the system dialog).
  String? permission;
  Completer<String?>? permissionGate;
  int asks = 0;

  int newBoardScans = 0;
  int unprovisionedScans = 0;
  int cancelledScans = 0;
  final List<String> provisioned = [];

  /// The running scan stream (new boards or re-add).
  StreamController<DiscoveredDevice>? scan;

  /// The next scan start waits this long (as the plugin's ScanStartSpacer reports it while listening).
  Duration? delayNextStart;

  Stream<DiscoveredDevice> _openScan({bool count = true}) {
    if (count) newBoardScans++;
    final ctl = StreamController<DiscoveredDevice>(onListen: () {
      final wait = delayNextStart;
      delayNextStart = null;
      if (wait != null) c.noteScanStartDelayed(wait);
    }, onCancel: () {
      cancelledScans++;
    });
    scan = ctl;
    return ctl.stream;
  }
}

/// Channels of the plugin answered by the test: everything null except what a test scripts in [answers].
final Map<String, Object? Function(MethodCall call)> answers = {};
MockStreamHandlerEventSink? nativeEvents;

void mockPluginChannels(TestDefaultBinaryMessenger messenger) {
  messenger.setMockMethodCallHandler(_methods, (call) async => answers[call.method]?.call(call));
  messenger.setMockStreamHandler(
      _events,
      MockStreamHandler.inline(
        // a block body: an arrow would return the sink as the 'listen' result (not encodable)
        onListen: (arguments, sink) {
          nativeEvents = sink;
        },
        onCancel: (arguments) {
          nativeEvents = null;
        },
      ));
  messenger.setMockMethodCallHandler(const MethodChannel('flutter_reactive_ble_method'), (call) async => null);
  // the node the provisioning hook returns
  messenger.setMockMethodCallHandler(MethodChannel('$_ns/provisioned_mesh_node/$kUuid/methods'),
      (call) async => call.method == 'unicastAddress' ? 0x0002 : null);
}

Widget app(MeshController c, Widget home) => MultiProvider(
      providers: [ChangeNotifierProvider<MeshController>.value(value: c)],
      child: MaterialApp(theme: AppTheme.theme, home: home),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ReactiveBlePlatform.instance = QuietBlePlatform();
  // the BLE singletons start here, outside every test zone (their start-up timer must not belong to a widget test)
  BleMeshManager();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final logs = <String>[];
  final printer = debugPrint;

  setUp(() {
    answers.clear();
    logs.clear();
    mockPluginChannels(messenger);
  });

  tearDown(() {
    debugPrint = printer;
    messenger.setMockMethodCallHandler(_methods, null);
    messenger.setMockStreamHandler(_events, null);
  });

  /// Captures the app log (tests that read it; widget tests may not replace debugPrint).
  void captureLog() {
    debugPrint = (String? message, {int? wrapWidth}) => logs.add(message ?? '');
  }

  /// A controller in fake time with the network loaded; [ready] = Bluetooth ready.
  ControllerHarness fakeController(FakeAsync async, {bool ready = true}) {
    final h = ControllerHarness(now: async.getClock(DateTime(2026, 10, 18, 9)).now)
      ..clockElapsed = () => async.elapsed;
    h.c.networkLoaded = true;
    if (ready) h.ble.add(BleStatus.ready);
    async.flushMicrotasks();
    return h;
  }

  // ===============================================================================================
  group('A1 the scan for new boards owns the scanner from its first check on', () {
    test('a resume and Bluetooth turning ready during the permission dialog start no proxy scan and no second '
        'permission request', () async {
      final h = ControllerHarness();
      addTearDown(h.c.dispose);
      await pumpEventQueue();
      // a network with a node: autoConnectProxy would connect (and scan for a proxy) if it did not back off
      nativeEvents!.success({'eventName': 'onNetworkLoaded', 'id': 'net-a1'});
      await pumpEventQueue();
      expect(h.c.meshManagerApi.meshNetwork, isNotNull);
      h.c.networkLoaded = true;
      h.c.provisionedNodes = [ProvisionedMeshNode(kUuid)];
      h.ble.add(BleStatus.unauthorized);
      await pumpEventQueue();

      h.permissionGate = Completer<String?>(); // the system dialog is open
      final started = h.c.startUnprovisionedScan();
      await pumpEventQueue();
      expect(h.asks, 1);
      expect(h.c.meshLink.scanHeld, isTrue, reason: 'held before the first await');
      expect(h.c.newBoardScanActive, isTrue);
      expect(h.c.isScanningUnprovisioned, isFalse, reason: 'its checks still run');

      // the dialog pauses and resumes the app (_onResume -> autoConnectProxy), Bluetooth turns ready
      await h.c.autoConnectProxy();
      h.ble.add(BleStatus.ready);
      await pumpEventQueue();
      expect(h.backend.scans, 0, reason: 'no proxy scan replaced the new-board scan');
      expect(h.asks, 1, reason: 'no second permission request ran into the first');

      h.permissionGate!.complete(null); // granted
      await started;
      expect(h.c.isScanningUnprovisioned, isTrue);
      expect(h.newBoardScans, 1);
      expect(h.backend.scans, 0);
      await h.c.stopUnprovisionedScan();
      expect(h.c.meshLink.scanHeld, isFalse);
    });

    test('a refused permission ends the hold, says why, and the reconnect that was due runs', () {
      fakeAsync((async) {
        final h = fakeController(async);
        // a proxy connect that found nothing: a reconnect is due in 6 s
        h.c.meshLink.connectTo();
        async.elapse(sec(17));
        expect(h.c.meshLink.reconnectPending, isTrue);
        final scans = h.backend.scans;

        h.permission = kPermissionDenied;
        h.c.startUnprovisionedScan();
        async.flushMicrotasks();
        expect(h.c.isScanningUnprovisioned, isFalse);
        expect(h.c.meshLink.scanHeld, isFalse);
        expect(h.c.scanProblem, blePermissionMessage(kPermissionDenied));
        async.elapse(sec(7));
        expect(h.backend.scans, scans + 1, reason: 'the reconnect the hold had stopped runs after it');
        h.c.dispose();
      });
    });

    test('a scan another scan replaced (onDone, no error) starts again once, then ends with a reason', () {
      fakeAsync((async) {
        captureLog();
        final h = fakeController(async);
        h.c.startUnprovisionedScan();
        async.flushMicrotasks();
        expect(h.newBoardScans, 1);
        h.scan!.close(); // flutter_reactive_ble: a newer scanForDevices closes the older stream
        async.flushMicrotasks();
        expect(h.c.isScanningUnprovisioned, isTrue);
        expect(h.newBoardScans, 2, reason: 'started again');
        expect(logs.any((l) => l.contains('ended by another Bluetooth scan - started again')), isTrue);
        h.scan!.close();
        async.flushMicrotasks();
        expect(h.c.isScanningUnprovisioned, isFalse);
        expect(h.newBoardScans, 2);
        expect(h.c.scanProblem, contains('interrupted twice'));
        expect(h.c.meshLink.scanHeld, isFalse);
        h.c.dispose();
      });
    });

    test('a screen that closes during the checks: the scan never starts and the hold ends', () {
      fakeAsync((async) {
        final h = fakeController(async);
        h.permissionGate = Completer<String?>();
        h.c.startUnprovisionedScan();
        async.flushMicrotasks();
        expect(h.c.scanStarting, isTrue);
        h.c.stopUnprovisionedScan();
        h.permissionGate!.complete(null);
        async.flushMicrotasks();
        expect(h.newBoardScans, 0);
        expect(h.c.isScanningUnprovisioned, isFalse);
        expect(h.c.scanStarting, isFalse);
        expect(h.c.meshLink.scanHeld, isFalse);
        h.c.dispose();
      });
    });

    test('holds count: the re-add scan and the radar may overlap - the first end does not free the scanner', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.link.holdScans();
        h.link.holdScans();
        h.link.endScanHold();
        expect(h.link.scanHeld, isTrue);
        expect(h.link.connectTo(), completion(isFalse));
        async.elapse(sec(10));
        expect(h.backend.scans, 0);
        h.link.endScanHold();
        expect(h.link.scanHeld, isFalse);
        async.elapse(sec(2));
        expect(h.backend.scans, 1, reason: 'the connect that waited runs');
      });
    });
  });

  // ===============================================================================================
  group('A2 / A3 the reasons are shown', () {
    test('A3: the throttle error of RxAndroidBle 1.16.0 (code 2147483646) reads as the 5-in-30-s limit, with the '
        'retry time', () {
      const raw = 'Exception: GenericFailure<ScanFailure>(code: ScanFailure.unknown, message: "Undocumented scan '
          'throttle (code 2147483646), suggested retry date is Sun Oct 18 14:05:31 GMT+05:30 2026")';
      final text = bleScanErrorMessage(Exception(raw));
      expect(text, contains('at most 5 Bluetooth scans in 30 s'));
      expect(text, contains('14:05:31'));
      expect(bleScanErrorMessage('Undocumented scan throttle (code $kScanThrottleCode)'), isNot(contains('again at')));
      expect(bleScanErrorMessage('Bluetooth disabled (code 1)'), contains('turned off'));
      expect(bleScanErrorMessage('Location Permission missing (code 3)'), blePermissionMessage(kPermissionDenied));
      expect(bleScanErrorMessage('Location Services disabled (code 4)'), blePermissionMessage(kPermissionLocationOff));
      expect(bleScanErrorMessage('something else'), 'The Bluetooth scan failed: something else');
    });

    test('A3: a scan that fails with the throttle stops, says so and frees the scanner', () {
      fakeAsync((async) {
        final h = fakeController(async);
        h.c.startUnprovisionedScan();
        async.flushMicrotasks();
        h.scan!.addError(Exception('GenericFailure<ScanFailure>(code: ScanFailure.unknown, message: "Undocumented '
            'scan throttle (code 2147483646), suggested retry date is Sun Oct 18 09:00:31 GMT+05:30 2026")'));
        async.flushMicrotasks();
        expect(h.c.isScanningUnprovisioned, isFalse);
        expect(h.c.scanProblem, contains('09:00:31'));
        expect(h.c.meshLink.scanHeld, isFalse);
        h.c.dispose();
      });
    });

    test('A2: a network load failure without a message ends the load at once with a reason (plugin kipl3)',
        () async {
      final h = ControllerHarness();
      addTearDown(h.c.dispose);
      await pumpEventQueue();
      answers['loadMeshNetwork'] = (call) {
        // DoozMeshManagerCallbacks.onNetworkLoadFailed(error = null)
        nativeEvents!.success({'eventName': 'onNetworkLoadFailed', 'error': null});
        return null;
      };
      await h.c.loadOrCreateNetwork().timeout(const Duration(seconds: 5));
      expect(h.c.networkLoaded, isFalse);
      expect(h.c.networkError, contains('the mesh library gave no reason'));
      expect(h.c.startupProblem, contains('could not be loaded'));
    });

    test('A2: a re-add scan that fails says why (not "the board was not found")', () {
      fakeAsync((async) {
        final h = fakeController(async);
        ReAddResult? result;
        h.c.reAddNode(kUuid, force: true).then((r) => result = r);
        async.elapse(sec(21)); // the forced removal reloads the node list (no network here: 20 s time-out)
        expect(h.unprovisionedScans, 1);
        expect(h.c.meshLink.scanHeld, isTrue, reason: 'the re-add scan holds the proxy link too');
        h.scan!.addError(Exception('Bluetooth disabled (code 1)'));
        async.flushMicrotasks();
        expect(result, ReAddResult.notFound);
        expect(h.c.provisioningStatusText, contains('could not be looked for'));
        expect(h.c.provisioningStatusText, contains('turned off'));
        expect(h.c.meshLink.scanHeld, isFalse);
        h.c.dispose();
      });
    });
  });

  // ===============================================================================================
  group('A4 Bluetooth status', () {
    test('each status has its own text; only ready has none', () {
      final texts = {for (final s in BleStatus.values) s: bleStatusMessage(s)};
      expect(texts[BleStatus.ready], isNull);
      expect(texts[BleStatus.poweredOff], contains('turned off'));
      expect(texts[BleStatus.unauthorized], contains('Nearby devices'));
      expect(texts[BleStatus.unknown], contains('starting'));
      expect(texts[BleStatus.locationServicesDisabled], contains('Location'));
      expect(texts[BleStatus.unsupported], contains('no Bluetooth Low Energy'));
      final notReady = [for (final s in BleStatus.values) if (s != BleStatus.ready) texts[s]];
      expect(notReady.toSet(), hasLength(notReady.length), reason: 'no two statuses share a text');
      for (final s in [BleStatus.unauthorized, BleStatus.unknown, BleStatus.locationServicesDisabled]) {
        expect(texts[s], isNot(contains('turned off')), reason: '$s is not "Bluetooth off"');
      }
    });

    test('a scan refused for Bluetooth starts by itself once Bluetooth is ready; not after its screen closed', () {
      fakeAsync((async) {
        final h = fakeController(async, ready: false);
        h.ble.add(BleStatus.poweredOff);
        async.flushMicrotasks();
        h.c.startUnprovisionedScan();
        async.elapse(sec(4)); // the scan waits 3 s for Bluetooth
        expect(h.c.isScanningUnprovisioned, isFalse);
        expect(h.c.scanProblem, bleStatusMessage(BleStatus.poweredOff));
        expect(h.c.meshLink.scanHeld, isFalse);
        h.ble.add(BleStatus.ready);
        async.elapse(ms(100));
        expect(h.c.isScanningUnprovisioned, isTrue, reason: 'restarted when Bluetooth came up');
        expect(h.newBoardScans, 1);

        // Bluetooth goes off during the scan: it stops with that reason; the user leaves the screen
        h.ble.add(BleStatus.poweredOff);
        async.flushMicrotasks();
        expect(h.c.isScanningUnprovisioned, isFalse);
        expect(h.c.scanProblem, bleStatusMessage(BleStatus.poweredOff));
        h.c.stopUnprovisionedScan();
        h.ble.add(BleStatus.ready);
        async.elapse(sec(5));
        expect(h.newBoardScans, 1, reason: 'no restart after the screen closed');
        h.c.dispose();
      });
    });

    testWidgets('the radar names the status (not "turned off" while unauthorized) and scans once it is ready',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.unauthorized);
      await tester.pumpWidget(app(h.c, const BleScanProvisionScreen(roomId: 'room_favorites')));
      await tester.pump(); // the post-frame start
      await tester.pump(const Duration(seconds: 4)); // the scan's Bluetooth wait runs out
      expect(find.byKey(const ValueKey('ble_status_banner')), findsOneWidget);
      expect(find.textContaining('Nearby devices'), findsWidgets);
      expect(find.textContaining('turned off'), findsNothing);
      expect(h.c.isScanningUnprovisioned, isFalse);

      h.ble.add(BleStatus.ready);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('ble_status_banner')), findsNothing);
      expect(h.c.isScanningUnprovisioned, isTrue);
      expect(h.newBoardScans, 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(h.c.isScanningUnprovisioned, isFalse, reason: 'the radar stops its scan on leaving');
      h.c.dispose();
      await tester.pump();
    });
  });

  // ===============================================================================================
  group('A5 later adverts complete a listed board', () {
    test('the scan response brings the name, a later result the device UUID; nothing is lost again', () {
      fakeAsync((async) {
        final h = fakeController(async);
        h.c.startUnprovisionedScan();
        async.flushMicrotasks();
        h.scan!.add(newBoard(name: '', withData: false, rssi: -70));
        async.flushMicrotasks();
        expect(h.c.unprovisionedDevices[kBoardId]!.name, isEmpty);
        expect(h.c.advertisedUuidOf(kBoardId), isNull);

        h.scan!.add(newBoard(rssi: -60)); // with the scan response and the service data
        async.flushMicrotasks();
        expect(h.c.unprovisionedDevices[kBoardId]!.name, 'KIPL-2M-D4E5F6');
        expect(h.c.advertisedUuidOf(kBoardId), kUuid);

        h.scan!.add(newBoard(name: '', withData: false, rssi: -55)); // a bare advert again
        async.flushMicrotasks();
        final d = h.c.unprovisionedDevices[kBoardId]!;
        expect(d.name, 'KIPL-2M-D4E5F6', reason: 'the name stays');
        expect(d.rssi, -55, reason: 'the newest RSSI');
        expect(d.serviceData, isNotEmpty);
        expect(h.c.unprovisionedDevices, hasLength(1));
        expect(h.c.advertisedUuidOf(kBoardId), kUuid);
        h.c.dispose();
      });
    });
  });

  // ===============================================================================================
  group('A6 Add Board screen', () {
    testWidgets('leaving the screen stops its scan and frees the scanner', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final h = ControllerHarness();
      h.c.networkLoaded = true;
      h.ble.add(BleStatus.ready);
      await tester.pumpWidget(app(h.c, const AddBoardScreen(roomId: 'room_favorites')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(h.c.isScanningUnprovisioned, isTrue);
      expect(h.c.meshLink.scanHeld, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(h.c.isScanningUnprovisioned, isFalse);
      expect(h.cancelledScans, 1);
      expect(h.c.meshLink.scanHeld, isFalse);
      h.c.dispose();
      await tester.pump();
    });
  });

  // ===============================================================================================
  group('A9 start-up', () {
    test('a storage that does not open: the mesh network still loads, and the reason is kept for Home', () async {
      captureLog();
      final h = ControllerHarness();
      addTearDown(h.c.dispose);
      await pumpEventQueue();
      answers['loadMeshNetwork'] = (call) {
        nativeEvents!.success({'eventName': 'onNetworkLoaded', 'id': 'net-a9'});
        return null;
      };
      // Hive is not initialised in this test: initHive throws, as a box that cannot be opened does. Hive also
      // completes its internal "opening" future with that error, which nobody awaits (uncaught in the app's
      // zone too); the guarded zone collects it, so only startUp's own handling is judged here.
      final uncaught = <Object>[];
      final done = Completer<void>();
      runZonedGuarded(() {
        h.c.startUp().then(done.complete, onError: done.completeError);
      }, (e, s) => uncaught.add(e));
      await done.future.timeout(const Duration(seconds: 10));
      expect(uncaught.every((e) => '$e'.contains('initialize Hive')), isTrue, reason: '$uncaught');
      expect(h.c.storageError, contains('initialize Hive'));
      expect(h.c.networkLoaded, isTrue, reason: '1.1.0 never loaded the network after a storage error');
      expect(h.c.networkId, 'net-a9');
      expect(h.c.startupProblem, contains('could not open its storage'));
      expect(logs.any((l) => l.contains('the app storage (Hive) did not open')), isTrue);
    });
  });

  // ===============================================================================================
  group('B1 / B2 stale GATT table, cache cleared while connected', () {
    test('B1: PluginLinkBackend refuses a link that found only the provisioning service; the link stays up for '
        'the refresh', () async {
      final ble = _ProxyBle();
      final backend = PluginLinkBackend(NordicNrfMesh(), ble: ble);
      final proxy = ProxyAdvert(id: kBoardId, name: 'KIPL-2M-D4E5F6', device: newBoard());
      await expectLater(backend.connect(proxy, sec(10)), throwsA(same(kProxyServiceMissing)));
      expect(isServiceNotFound(kProxyServiceMissing), isTrue);
      expect(ble.log, ['connect'], reason: 'no disconnect yet: MeshLink clears the cache first');
      ble.proxyFound = true;
      await backend.connect(proxy, sec(10));
      expect(ble.log, ['connect', 'connect']);
      await backend.release();
    });

    test('B1 + B2: MeshLink clears the cache BEFORE the disconnect and retries; the second connect is the link', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.backend.connectScript.add(kProxyServiceMissing);
        h.link.connectTo();
        async.elapse(ms(100));
        h.backend.advertise(advert(kBoardId));
        async.elapse(sec(6));
        expect(h.link.isConnected, isTrue);
        expect(h.backend.texts, ['scan', 'scan stop', 'connect $kBoardId', 'refresh', 'disconnect', 'connect $kBoardId']);
        expect(h.logLines.any((l) => l.contains('GATT cache of') && l.contains('cleared')), isTrue);
      });
    });

    test('B2: a refresh that could not happen (link already down) is reported, not swallowed', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.backend.refreshClears = false;
        h.backend.connectScript.add(TimeoutException('connection timed out'));
        h.link.connectTo();
        async.elapse(ms(100));
        h.backend.advertise(advert(kBoardId));
        async.elapse(sec(6));
        expect(h.logLines.any((l) => l.contains('NOT cleared: the link was already down')), isTrue);
      });
    });

    test('B2: the plugin clearGattCacheOf: true when cleared, false (logged) when not connected, else rethrown',
        () async {
      final lines = <String>[];
      expect(await clearGattCacheOf(() async {}, lines.add), isTrue);
      expect(await clearGattCacheOf(() async => throw Exception('Device is not connected'), lines.add), isFalse);
      expect(lines.single, contains('not connected'));
      await expectLater(clearGattCacheOf(() async => throw Exception('boom'), lines.add), throwsException);
    });
  });

  // ===============================================================================================
  group('B3 a provisioner without a unicast address', () {
    test('provisioners decode (address 0), ownAddress is this phone\'s, transactionId works', () async {
      final api = MeshManagerApi();
      await pumpEventQueue();
      nativeEvents!.success({'eventName': 'onNetworkLoaded', 'id': 'net-b3'});
      await pumpEventQueue();
      final network = api.meshNetwork!;
      Map<String, Object?> provisioner(String uuid, int? address, {bool selected = false}) => {
            'provisionerName': uuid,
            'provisionerUuid': uuid,
            'globalTtl': 5,
            'provisionerAddress': ?address, // Gson leaves a null Integer out
            'allocatedUnicastRanges': [
              {'lowAddress': 0x0001, 'highAddress': 0x0199}
            ],
            'allocatedGroupRanges': [
              {'lowAddress': 0xC000, 'highAddress': 0xC0FF}
            ],
            'allocatedSceneRanges': [
              {'firstScene': 1, 'lastScene': 0xFF}
            ],
            'lastSelected': selected,
          };
      var selected = 'phone';
      messenger.setMockMethodCallHandler(MethodChannel('$_ns/mesh_network/net-b3/methods'), (call) async {
        switch (call.method) {
          case 'getProvisionersAsJson':
            return jsonEncode([provisioner('nrf-mesh-import', null), provisioner('phone', 0x0199, selected: true)]);
          case 'selectedProvisionerUuid':
            return selected;
        }
        return null;
      });
      answers['getSequenceNumberForAddress'] = (call) => (call.arguments as Map)['address'] == 0x0199 ? 0x1234 : null;

      final list = await network.provisioners;
      expect([for (final p in list) p.provisionerAddress], [0, 0x0199]);
      final requests = PluginMeshRequests(api);
      expect(await requests.ownAddress(), 0x0199);
      expect(await requests.transactionId(), 0x34);

      // the phone's own provisioner without an address: no address (logged), not the other provisioner's
      selected = 'nrf-mesh-import';
      final other = PluginMeshRequests(api);
      expect(await other.ownAddress(), isNull);
      await expectLater(other.transactionId(), throwsStateError);
    });
  });

  // ===============================================================================================
  group('B4 no proxy for a while: did the nodes leave the mesh?', () {
    test('3 proxy scans without a proxy -> a 0x1827 check; the node seen there has left the mesh; the reconnect '
        'loop stops, a user connect still scans', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        final s = SessionHarness(async);
        s.session.refreshNodes();
        async.flushMicrotasks();
        h.link.session = s.session;
        h.link.connectTo();
        for (var i = 0; i < 120 && !h.backend.unprovisionedScanning; i++) {
          async.elapse(sec(1));
        }
        expect(h.backend.unprovisionedScanning, isTrue);
        expect(h.backend.scans, 3, reason: 'the check comes after the 3rd proxy scan without a proxy');
        h.backend.unprovisioned.add(kUuid); // the board was reset: it advertises as a new board
        async.elapse(sec(6));
        expect(h.backend.unprovisionedScanning, isFalse);
        expect(s.session.reachOf(kUuid), NodeReach.leftMesh);
        expect(s.session.allNodesLeftMesh, isTrue);
        expect(h.link.reconnectPending, isFalse, reason: 'no proxy can come');
        async.elapse(const Duration(minutes: 5));
        expect(h.backend.scans, 3);
        h.link.connectTo();
        async.elapse(sec(1));
        expect(h.backend.scans, 4, reason: 'a user connect / resume still tries');
        // a re-add: the node is no longer "left"
        s.session.resetReach(kUuid);
        expect(s.session.allNodesLeftMesh, isFalse);
      });
    });

    test('the check finds nothing: the loop goes on; the scan for new boards ends a running check', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        final s = SessionHarness(async);
        s.session.refreshNodes();
        async.flushMicrotasks();
        h.link.session = s.session;
        h.link.connectTo();
        for (var i = 0; i < 120 && !h.backend.unprovisionedScanning; i++) {
          async.elapse(sec(1));
        }
        expect(h.backend.unprovisionedScanning, isTrue);
        h.link.holdScans(); // the radar opens
        async.flushMicrotasks();
        expect(h.backend.unprovisionedScanning, isFalse, reason: 'the check gives the scanner up at once');
        expect(s.session.reachOf(kUuid), NodeReach.unknown);
        h.link.endScanHold();
        async.elapse(sec(40));
        expect(h.backend.scans, greaterThan(3), reason: 'the reconnect loop goes on');
      });
    });
  });

  // ===============================================================================================
  group('B5 Cancel while connecting to the new board', () {
    test('ends the connect at once; the board stays "setup not finished" and the link resumes', () {
      fakeAsync((async) {
        captureLog();
        final h = fakeController(async);
        h.c.startUnprovisionedScan();
        async.flushMicrotasks();
        h.scan!.add(newBoard());
        async.flushMicrotasks();
        final device = h.c.unprovisionedDevices.values.single;
        ProvisionResult? result;
        h.c.provision(device).then((r) => result = r);
        for (var i = 0; i < 60 && !h.backend.scanning; i++) {
          async.elapse(sec(1)); // the node list reload after provisioning waits for the network (20 s)
        }
        expect(h.provisioned, [kUuid], reason: logs.join('\n'));
        expect(h.backend.scanning, isTrue, reason: 'scanning for the new board as a proxy (up to 30 s)');
        expect(h.c.provisioningStatusText, contains('connecting to the board'));

        h.c.cancelProvisioning();
        async.elapse(ms(500));
        expect(result, ProvisionResult.incomplete, reason: '1.1.0 went on for up to 60 s');
        expect(h.backend.scanning, isFalse);
        expect(h.c.isProvisioning, isFalse);
        expect(h.c.meshLink.reconnectPending, isTrue, reason: 'the link resumes and configures the node later');
        h.c.dispose();
      });
    });
  });

  // ===============================================================================================
  group('section 6 remarks', () {
    test('a scan start delayed by the scan-start spacing is shown, and the scan still runs its full 45 s', () {
      fakeAsync((async) {
        final h = fakeController(async);
        h.delayNextStart = sec(12);
        h.c.startUnprovisionedScan();
        async.flushMicrotasks();
        expect(h.c.isScanningUnprovisioned, isTrue);
        expect(h.c.scanWaitSeconds, 12);
        expect(h.c.scanSecondsLeft, MeshController.kNewBoardScan.inSeconds);
        async.elapse(sec(12));
        expect(h.c.scanWaitSeconds, 0);
        async.elapse(sec(44));
        expect(h.c.isScanningUnprovisioned, isTrue, reason: 'counted from the real start');
        async.elapse(sec(2));
        expect(h.c.isScanningUnprovisioned, isFalse);
        expect(h.c.scanEndedEmpty, isTrue);
        // a wait of a proxy scan is not the radar's
        h.c.noteScanStartDelayed(sec(5));
        expect(h.c.scanWaitUntil, isNull);
        h.c.dispose();
      });
    });

    test('resume() after a provisioning respects the hold; the reconnect runs when the hold ends', () {
      fakeAsync((async) {
        final h = LinkHarness(async);
        h.link.release();
        async.flushMicrotasks();
        h.link.holdScans();
        h.link.resume();
        async.elapse(sec(30));
        expect(h.backend.scans, 0);
        h.link.endScanHold();
        async.elapse(sec(2));
        expect(h.backend.scans, 1);
      });
    });
  });
}

/// BleMeshManager stand-in for PluginLinkBackend.connect (B1): the connect "succeeds"; [proxyFound] decides
/// whether the GATT table had the proxy service (BleMeshManager.isProvisioningCompleted).
class _ProxyBle implements BleMeshManager<BleMeshManagerCallbacks> {
  @override
  BleMeshManagerCallbacks? callbacks;
  @override
  bool isProvisioningCompleted = false;

  bool proxyFound = false;
  final List<String> log = [];

  @override
  Future<void> connect(DiscoveredDevice discoveredDevice,
      {Duration connectionTimeout = const Duration(seconds: 30),
      List<String>? whitelist,
      bool shouldCheckDoozCustomService = false}) async {
    log.add('connect');
    isProvisioningCompleted = proxyFound;
  }

  @override
  Future<void> disconnect() async {
    log.add('disconnect');
    isProvisioningCompleted = false;
  }

  @override
  Future<bool> refreshDeviceCache() async {
    log.add('refresh');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
