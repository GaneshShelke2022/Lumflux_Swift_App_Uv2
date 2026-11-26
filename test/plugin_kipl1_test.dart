// plugin_kipl1_test.dart - Lumflux Swift 1.1.0 (V0.6.0), work package MA-2.
//
// The plugin side of contract C-11 (nordic_nrf_mesh 0.13.0+kipl1), checked on the host with mocked
// platform channels (no Bluetooth, no phone). kipl_plugin_channel_test.dart (MA-3) checks the same
// contract against the app's decoders; this file checks the plugin itself:
//  - every KiplMeshCommands send produces exactly the method call and argument map of C-11 / C-10;
//  - raw native events decode into the KIPL status classes (status codes, vendor messages);
//  - the node channel additions (compositionHeader, publishAddress in the elements);
//  - waitFor() subscribes before the send, times out with null and always cancels;
//  - the provisioning flow: reconnectAndConfigure false returns right after Provisioning Complete,
//    the overall guard, cancelProvisioning, and "never touch callbacks it did not create" (D3, D4).
// The event maps below are written exactly as the Kotlin side sends them (DoozMeshStatusCallbacks.kt,
// DoozMeshProvisioningStatusCallbacks.kt), so a change there that breaks the Dart side shows up here.

// The provisioning flow and the BLE scanner are plugin internals (src/), reachable for tests only.
// ignore_for_file: implementation_imports

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:nordic_nrf_mesh/src/ble/ble_scanner.dart';
import 'package:nordic_nrf_mesh/src/utils/provisioning.dart';

const String _ns = 'fr.dooz.nordic_nrf_mesh';
const MethodChannel _methods = MethodChannel('$_ns/mesh_manager_api/methods');
const EventChannel _events = EventChannel('$_ns/mesh_manager_api/events');

// bench_mesh MAP STATUS page 0 parameters, unprovisioned (design C-8.2 golden, 46 B)
const List<int> _benchMeshMapGolden = [
  0x01, 0x00, 0x01, 0x03, 0x03, 0x18, 0x69, 0xf3, 0x0f, 0x4d, 0x69, 0xf3, 0x0f, 0x4d, 0x3b, 0x5a, //
  0x3a, 0x07, 0x00, 0x06, 0x00, 0x03, //
  0x01, 0x00, 0x01, 0x05, 0x00, 0x00, 0x00, 0x01, //
  0x02, 0x51, 0x01, 0x0f, 0x01, 0x52, 0x00, 0x04, //
  0x03, 0x81, 0x01, 0x05, 0x00, 0x00, 0x00, 0x01,
];

const String _nodeUuid = '00000000-0000-1000-8000-a1b2c3d4e5f6';

TestDefaultBinaryMessenger get _messenger => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

/// The app's own proxy callbacks (stand-in for MeshLink's).
class _AppCallbacks extends BleMeshManagerCallbacks {
  @override
  Future<void> sendMtuToMeshManagerApi(int mtu) async {}
}

/// BleMeshManager stand-in: a connect "succeeds" at once and reports the device ready, as the real
/// manager does once GATT is set up. The second connect of a run is the proxy reconnect.
class _FakeBleMeshManager implements BleMeshManager<BleMeshManagerCallbacks> {
  @override
  BleMeshManagerCallbacks? callbacks;
  @override
  bool isProvisioningCompleted = false;
  @override
  int mtuSize = 20;

  final List<String> log = [];
  int connects = 0;

  /// The callbacks set when the first connect happened (the provisioning run's own callbacks).
  BleMeshManagerCallbacks? callbacksAtConnect;

  @override
  Future<void> connect(DiscoveredDevice discoveredDevice,
      {Duration connectionTimeout = const Duration(seconds: 30),
      List<String>? whitelist,
      bool shouldCheckDoozCustomService = false}) async {
    connects++;
    log.add('connect');
    final cb = callbacks;
    callbacksAtConnect ??= cb;
    if (connects > 1) isProvisioningCompleted = true; // reconnect = proxy service found
    scheduleMicrotask(() {
      if (cb != null && !cb.onDeviceReadyController.isClosed && cb.onDeviceReadyController.hasListener) {
        cb.onDeviceReadyController.add(discoveredDevice);
      }
    });
  }

  @override
  Future<void> disconnect() async => log.add('disconnect');

  /// 1.2.1 (review_lumflux B6): every refreshDeviceCache from now on throws this.
  Object? refreshError;

  // plugin 0.13.0+kipl3: refreshDeviceCache answers whether the cache was cleared (review_lumflux B2)
  @override
  Future<bool> refreshDeviceCache() async {
    log.add('refreshDeviceCache');
    final error = refreshError;
    if (error != null) throw error;
    return true;
  }

  @override
  Future<void> sendPdu(List<int> pdu) async => log.add('sendPdu');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBleScanner implements BleScanner {
  int disposed = 0;
  int proxyScans = 0;
  List<DiscoveredDevice> proxies = [];

  @override
  Stream<BleScannerError> get onScanErrorStream => const Stream<BleScannerError>.empty();

  @override
  void dispose() => disposed++;

  @override
  Future<List<DiscoveredDevice>> provisionedNodesInRange(
      {Duration timeoutDuration = const Duration(seconds: 5)}) async {
    proxyScans++;
    return proxies;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final DiscoveredDevice _device = DiscoveredDevice(
  id: 'A1:B2:C3:D4:E5:F6',
  name: 'KIPL-2M-D4E5F6',
  serviceData: const {},
  manufacturerData: Uint8List(0),
  rssi: -50,
  serviceUuids: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MeshManagerApi api;
  late KiplMeshCommands kipl;
  MockStreamHandlerEventSink? sink;
  final calls = <MethodCall>[];

  /// Per-test hook: return a non-null value to answer a method call yourself.
  Object? Function(MethodCall call)? onCall;

  void emit(Map<String, Object?> event) => sink!.success(event);

  Iterable<MethodCall> callsNamed(String method) => calls.where((c) => c.method == method);

  Future<void> until(bool Function() condition, String what) async {
    for (var i = 0; i < 400 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(condition(), isTrue, reason: 'never reached: $what');
  }

  setUpAll(() async {
    _messenger.setMockStreamHandler(_events, MockStreamHandler.inline(onListen: (args, s) => sink = s));
    _messenger.setMockMethodCallHandler(_methods, (call) async {
      calls.add(call);
      final hook = onCall;
      if (hook != null) {
        final answer = hook(call);
        if (answer != null) return answer;
      }
      return call.method == 'deprovision' ? true : null;
    });
    // the node channels the tests use
    _messenger.setMockMethodCallHandler(const MethodChannel('$_ns/unprovisioned_mesh_node/$_nodeUuid/methods'),
        (call) async => call.method == 'getNumberOfElements' ? 5 : null);
    _messenger.setMockMethodCallHandler(const MethodChannel('$_ns/unprovisioned_mesh_node/zero-elements/methods'),
        (call) async => call.method == 'getNumberOfElements' ? 0 : null);
    _messenger.setMockMethodCallHandler(const MethodChannel('$_ns/provisioned_mesh_node/$_nodeUuid/methods'),
        (call) async {
      switch (call.method) {
        case 'unicastAddress':
          return 0x0002;
        case 'compositionHeader':
          return {'cid': 0x02E5, 'pid': 0x0201, 'vid': 0x0001, 'crpl': 32, 'elementCount': 5};
        case 'elements':
          return [
            {
              'key': 0,
              'address': 0x0002,
              'name': 'Element: 0x0002',
              'locationDescriptor': 0,
              'models': [
                {'key': 0, 'modelId': 0x0000, 'subscribedAddresses': <int>[], 'boundAppKey': <int>[], 'publishAddress': 0},
                {
                  'key': 0x02E50001,
                  'modelId': 0x02E50001,
                  'subscribedAddresses': <int>[],
                  'boundAppKey': [0],
                  'publishAddress': 0x0001,
                },
              ],
            },
            {
              'key': 1,
              'address': 0x0003,
              'name': 'Element: 0x0003',
              'locationDescriptor': 1,
              'models': [
                {'key': 0x1000, 'modelId': 0x1000, 'subscribedAddresses': <int>[], 'boundAppKey': <int>[], 'publishAddress': 0},
              ],
            },
          ];
        default:
          return null;
      }
    });
    _messenger.setMockMethodCallHandler(const MethodChannel('$_ns/provisioned_mesh_node/no-composition/methods'),
        (call) async => call.method == 'compositionHeader'
            ? {'cid': null, 'pid': null, 'vid': null, 'crpl': null, 'elementCount': 0}
            : null);

    api = MeshManagerApi();
    kipl = KiplMeshCommands(api);
    await pumpEventQueue();
    expect(sink, isNotNull, reason: 'MeshManagerApi listens to the event channel');
    // a loaded network (the provisioning flow refuses to run without one)
    emit({'eventName': 'onNetworkLoaded', 'id': 'kipl-test-network'});
    await pumpEventQueue();
    expect(api.meshNetwork, isNotNull);
  });

  setUp(() {
    calls.clear();
    onCall = null;
  });

  // ------------------------------------------------------------------------------------------------
  group('C-11 sends (fire-only, exact method maps)', () {
    test('vendorSend(2, 0xC5, [0]) -> sendVendorModelMessage with the C-11 map', () async {
      await kipl.vendorSend(2, 0xC5, [0]);
      expect(calls, hasLength(1));
      final call = calls.single;
      expect(call.method, 'sendVendorModelMessage');
      expect(call.arguments, {
        'address': 2,
        'companyId': 0x02E5,
        'modelId': 0x02E50001,
        'opcode': 0xC5,
        'parameters': [0],
        'acknowledged': true,
        'keyIndex': 0,
      });
      // a Uint8List reaches Kotlin as a ByteArray (call.argument<ByteArray>)
      expect((call.arguments as Map)['parameters'], isA<Uint8List>());
    });

    test('vendorSend unacknowledged, other company / model', () async {
      await kipl.vendorSend(0x0010, 0xC7, [0x00], acknowledged: false, companyId: 0x0059, modelId: 0x00590002);
      expect(calls.single.arguments, {
        'address': 0x0010,
        'companyId': 0x0059,
        'modelId': 0x00590002,
        'opcode': 0xC7,
        'parameters': [0],
        'acknowledged': false,
        'keyIndex': 0,
      });
    });

    test('vendorSend refuses an opcode outside 0xC0..0xFF and sends nothing', () async {
      await expectLater(kipl.vendorSend(2, 0x05, [0]), throwsArgumentError);
      await expectLater(kipl.vendorSend(2, 0x100, [0]), throwsArgumentError);
      expect(calls, isEmpty);
    });

    test('configuration sends: composition, AppKey, bind, publication (C-10.1 values), node reset', () async {
      await kipl.compositionDataGet(0x0002);
      await kipl.appKeyAdd(0x0002);
      await kipl.modelAppBind(0x0002, 0x0003, 0x1000);
      await kipl.modelPublicationSet(0x0003, 0x0001, 0x1002);
      await kipl.nodeReset(0x0002);
      expect(calls.map((c) => c.method).toList(), [
        'sendConfigCompositionDataGet',
        'sendConfigAppKeyAdd',
        'sendConfigModelAppBind',
        'sendConfigModelPublicationSet',
        'deprovision',
      ]);
      expect(calls[0].arguments, {'dest': 0x0002});
      expect(calls[1].arguments, {'dest': 0x0002});
      expect(calls[2].arguments, {'nodeId': 0x0002, 'elementId': 0x0003, 'modelId': 0x1000, 'appKeyIndex': 0});
      expect(calls[3].arguments, {
        'elementAddress': 0x0003,
        'publishAddress': 0x0001,
        'appKeyIndex': 0,
        'credentialFlag': false,
        'publishTtl': 0xFF,
        'publicationSteps': 0,
        'publicationResolution': 0,
        'retransmitCount': 1, // retransmit byte 0x01: count 1, interval steps 0 (50 ms)
        'retransmitIntervalSteps': 0,
        'modelIdentifier': 0x1002,
      });
      expect(calls[4].arguments, {'unicastAddress': 0x0002});
    });

    test('the vendor DP model bind uses the 32-bit model id', () async {
      await kipl.modelAppBind(0x0002, 0x0002, KiplMeshCommands.kiplVendorModelId);
      expect(calls.single.arguments, {'nodeId': 0x0002, 'elementId': 0x0002, 'modelId': 0x02E50001, 'appKeyIndex': 0});
    });

    test('nodeReset: NOT_FOUND from the native side reaches the caller', () async {
      onCall = (call) => call.method == 'deprovision'
          ? throw PlatformException(code: 'NOT_FOUND', message: "MeshNode with unicastAddress 9 doesn't exist")
          : null;
      await expectLater(
          kipl.nodeReset(9), throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'NOT_FOUND')));
    });

    test('control sends: OnOff Set/Get, Level Set/Get', () async {
      await kipl.onOffSet(0x0003, true, 0x2A);
      await kipl.onOffGet(0x0003);
      await kipl.levelSet(0x0004, -16385);
      await kipl.levelGet(0x0004);
      expect(calls[0].method, 'sendGenericOnOffSet');
      expect(calls[0].arguments, {
        'address': 0x0003,
        'value': true,
        'sequenceNumber': 0x2A, // the TID
        'keyIndex': 0,
        'transitionStep': 0,
        'transitionResolution': 0,
        'delay': 0,
      });
      expect(calls[1].method, 'sendGenericOnOffGet');
      expect(calls[1].arguments, {'address': 0x0003, 'keyIndex': 0});
      expect(calls[2].method, 'sendGenericLevelSet');
      expect(calls[2].arguments, {
        'address': 0x0004,
        'level': -16385,
        'keyIndex': 0,
        'transitionStep': 0,
        'transitionResolution': 0,
        'delay': 0,
      });
      expect(calls[3].method, 'sendGenericLevelGet');
      expect(calls[3].arguments, {'address': 0x0004, 'keyIndex': 0});
    });
  });

  // ------------------------------------------------------------------------------------------------
  group('C-11 node channel', () {
    test('compositionHeader -> {cid, pid, vid, crpl, elementCount}', () async {
      expect(await kipl.compositionHeader(_nodeUuid),
          {'cid': 0x02E5, 'pid': 0x0201, 'vid': 0x0001, 'crpl': 32, 'elementCount': 5});
    });

    test('compositionHeader without a composition -> nulls', () async {
      expect(await kipl.compositionHeader('no-composition'),
          {'cid': null, 'pid': null, 'vid': null, 'crpl': null, 'elementCount': 0});
    });

    test('rawElements: String-keyed maps, models carry publishAddress', () async {
      final elements = await kipl.rawElements(_nodeUuid);
      expect(elements, hasLength(2));
      expect(elements[0], isA<Map<String, dynamic>>());
      expect(elements[0]['address'], 0x0002);
      final models0 = (elements[0]['models'] as List).cast<Map>();
      expect(models0[1]['modelId'], 0x02E50001);
      expect(models0[1]['publishAddress'], 0x0001);
      expect(models0[1]['boundAppKey'], [0]);
      final models1 = (elements[1]['models'] as List).cast<Map>();
      expect(models1.single['publishAddress'], 0);
    });
  });

  // ------------------------------------------------------------------------------------------------
  group('C-11 events', () {
    test('rawEvents is a broadcast stream of every event map', () async {
      final a = <String>[];
      final b = <String>[];
      final subA = api.rawEvents.listen((e) => a.add(e['eventName'] as String));
      final subB = api.rawEvents.listen((e) => b.add(e['eventName'] as String));
      emit({'eventName': 'onConfigNodeResetStatus', 'source': 2, 'destination': 1, 'success': true});
      await pumpEventQueue();
      await subA.cancel();
      await subB.cancel();
      expect(a, ['onConfigNodeResetStatus']);
      expect(b, ['onConfigNodeResetStatus']);
    });

    test('raw vendor event -> KiplVendorMessage(0xC6, 0x02E5, bench_mesh MAP golden)', () async {
      final got = kipl.onVendorMessage.first;
      emit({
        'eventName': 'onVendorModelMessage',
        'source': 0x0002,
        'destination': 0x0001,
        'accessPayload': Uint8List.fromList([0xC6, 0xE5, 0x02, ..._benchMeshMapGolden]),
      });
      final m = await got.timeout(const Duration(seconds: 2));
      expect(m.opcode, 0xC6);
      expect(m.companyId, 0x02E5);
      expect(m.parameters, _benchMeshMapGolden);
      expect(m.parameters, hasLength(46));
      expect(m.source, 0x0002);
      expect(m.destination, 0x0001);
      expect(m, const KiplVendorMessage(0x0002, 0x0001, 0xC6, 0x02E5, _benchMeshMapGolden));
      expect(m.hashCode, const KiplVendorMessage(0x0002, 0x0001, 0xC6, 0x02E5, _benchMeshMapGolden).hashCode);
    });

    test('unknown-PDU path (destination -1) and non-vendor payloads', () async {
      final got = <KiplVendorMessage>[];
      final sub = kipl.onVendorMessage.listen(got.add);
      // DP STATUS publication (C-8.1): param 0x5201, value 2, known
      emit({
        'eventName': 'onVendorModelMessage',
        'source': 0x0002,
        'destination': -1,
        'accessPayload': Uint8List.fromList([0xC4, 0xE5, 0x02, 0x01, 0x52, 0x02, 0x00, 0x00, 0x00, 0x01]),
      });
      // not vendor (SIG 2-byte opcode), too short, no payload: dropped
      emit({
        'eventName': 'onVendorModelMessage',
        'source': 2,
        'destination': -1,
        'accessPayload': Uint8List.fromList([0x82, 0x04, 0x01]),
      });
      emit({
        'eventName': 'onVendorModelMessage',
        'source': 2,
        'destination': -1,
        'accessPayload': Uint8List.fromList([0xC6, 0xE5]),
      });
      emit({'eventName': 'onVendorModelMessage', 'source': 2, 'destination': -1});
      await pumpEventQueue();
      await sub.cancel();
      expect(got, hasLength(1));
      expect(got.single.opcode, 0xC4);
      expect(got.single.destination, -1);
      expect(got.single.parameters, [0x01, 0x52, 0x02, 0x00, 0x00, 0x00, 0x01]);
    });

    test('KiplVendorMessage.fromEvent on its own', () {
      expect(
          KiplVendorMessage.fromEvent({
            'source': 5,
            'accessPayload': [0xFF, 0x59, 0x00],
          }),
          const KiplVendorMessage(5, -1, 0xFF, 0x0059, []));
      expect(
          KiplVendorMessage.fromEvent({
            'source': 5,
            'accessPayload': [0x80, 0x59, 0x00],
          }),
          isNull);
      expect(KiplVendorMessage.fromEvent({'source': 5}), isNull);
    });

    test('onConfigModelAppStatus carries the status code (a failed bind is not a success)', () async {
      final got = kipl.onModelAppStatus.first;
      emit({
        'eventName': 'onConfigModelAppStatus',
        'elementAddress': 0x0003,
        'modelId': 0x1000,
        'appKeyIndex': 0,
        'source': 0x0002,
        'statusCode': 0x02,
        'isSuccessful': false,
      });
      final s = await got.timeout(const Duration(seconds: 2));
      expect([s.source, s.statusCode, s.elementAddress, s.modelId, s.appKeyIndex], [0x0002, 0x02, 0x0003, 0x1000, 0]);
      expect(s.isSuccess, isFalse);
    });

    test('a bind status without statusCode (old native side) is never a success', () {
      final s = KiplModelAppStatus.fromEvent({'elementAddress': 3, 'modelId': 0x1000, 'appKeyIndex': 0});
      expect(s.statusCode, kiplStatusUnknown);
      expect(s.isSuccess, isFalse);
      expect(s.source, -1);
      final ok =
          KiplModelAppStatus.fromEvent({'elementAddress': 3, 'modelId': 0x1000, 'appKeyIndex': 0, 'isSuccessful': true});
      expect(ok.isSuccess, isTrue);
    });

    test('onConfigAppKeyStatus: source, statusCode, appKeyIndex', () async {
      final got = kipl.onAppKeyStatus.first;
      emit({
        'eventName': 'onConfigAppKeyStatus',
        'source': 0x0002,
        'meshMessage': {'source': 0x0002, 'destination': 0x0001},
        'statusCode': 0x00,
        'appKeyIndex': 0,
      });
      final s = await got.timeout(const Duration(seconds: 2));
      expect([s.source, s.statusCode, s.appKeyIndex], [0x0002, 0, 0]);
      expect(s.isSuccess, isTrue);
    });

    test('onConfigModelPublicationStatus: source, statusCode, element, publish address, model', () async {
      final got = kipl.onPublicationStatus.first;
      emit({
        'eventName': 'onConfigModelPublicationStatus',
        'elementAddress': 0x0003,
        'publishAddress': 0x0001,
        'appKeyIndex': 0,
        'credentialFlag': false,
        'publishTtl': 0xFF,
        'publicationSteps': 0,
        'publicationResolution': 0,
        'retransmitCount': 1,
        'retransmitIntervalSteps': 0,
        'modelIdentifier': 0x02E50001,
        'isSuccessful': true,
        'source': 0x0002,
        'statusCode': 0x00,
      });
      final s = await got.timeout(const Duration(seconds: 2));
      expect([s.source, s.statusCode, s.elementAddress, s.publishAddress, s.modelId],
          [0x0002, 0, 0x0003, 0x0001, 0x02E50001]);
      expect(s.isSuccess, isTrue);
    });

    test('onConfigNodeResetStatus, Composition Data Status and the OnOff / Level pass-throughs', () async {
      final reset = kipl.onNodeResetStatus.first;
      final composition = kipl.onCompositionDataStatus.first;
      final onOff = kipl.onOnOffStatus.first;
      final level = kipl.onLevelStatus.first;
      emit({'eventName': 'onConfigNodeResetStatus', 'source': 0x0002, 'destination': 0x0001, 'success': true});
      emit({
        'eventName': 'onConfigCompositionDataStatus',
        'source': 0x0002,
        'meshMessage': {'source': 0x0002, 'destination': 0x0001},
      });
      emit({
        'eventName': 'onGenericOnOffStatus',
        'source': 0x0003,
        'presentState': true,
        'targetState': null,
        'transitionResolution': 0,
        'transitionSteps': 0,
      });
      emit({
        'eventName': 'onGenericLevelStatus',
        'level': -1,
        'targetLevel': null,
        'source': 0x0004,
        'destination': 0x0001,
        'transitionResolution': null,
        'transitionSteps': null,
      });
      expect((await reset.timeout(const Duration(seconds: 2))).source, 0x0002);
      expect((await composition.timeout(const Duration(seconds: 2))).source, 0x0002);
      final o = await onOff.timeout(const Duration(seconds: 2));
      expect([o.source, o.presentState], [0x0003, true]);
      final l = await level.timeout(const Duration(seconds: 2));
      expect([l.source, l.level], [0x0004, -1]);
    });
  });

  // ------------------------------------------------------------------------------------------------
  group('waitFor (subscribe before sending)', () {
    test('a status emitted while the request is being sent is caught', () async {
      onCall = (call) {
        if (call.method == 'sendConfigModelAppBind') {
          // the node answers before the method call has even returned
          emit({
            'eventName': 'onConfigModelAppStatus',
            'elementAddress': 0x0003,
            'modelId': 0x1002,
            'appKeyIndex': 0,
            'source': 0x0002,
            'statusCode': 0,
            'isSuccessful': true,
          });
        }
        return null;
      };
      final reply = KiplMeshCommands.waitFor<KiplModelAppStatus>(
          kipl.onModelAppStatus, (s) => s.elementAddress == 0x0003 && s.modelId == 0x1002, const Duration(seconds: 2));
      await kipl.modelAppBind(0x0002, 0x0003, 0x1002);
      final s = await reply;
      expect(s, isNotNull);
      expect(s!.isSuccess, isTrue);
    });

    test('match, timeout (null), cancel, errors ignored', () async {
      final ctrl = StreamController<int>.broadcast();
      final hit = KiplMeshCommands.waitFor<int>(ctrl.stream, (v) => v == 7, const Duration(seconds: 2));
      expect(ctrl.hasListener, isTrue, reason: 'subscribed as soon as waitFor is called');
      ctrl.add(1);
      ctrl.addError(StateError('ignored'));
      ctrl.add(7);
      ctrl.add(7);
      expect(await hit, 7);
      expect(ctrl.hasListener, isFalse, reason: 'subscription cancelled after a match');

      final watch = Stopwatch()..start();
      final miss = await KiplMeshCommands.waitFor<int>(ctrl.stream, (v) => v == 9, const Duration(milliseconds: 80));
      expect(miss, isNull);
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(70));
      expect(ctrl.hasListener, isFalse, reason: 'subscription cancelled after the timeout');
      await ctrl.close();
    });
  });

  // ------------------------------------------------------------------------------------------------
  group('provisioning flow (design 4.3, D3/D4)', () {
    late _FakeBleMeshManager ble;
    late _FakeBleScanner scanner;

    setUp(() {
      ble = _FakeBleMeshManager();
      scanner = _FakeBleScanner()..proxies = [_device];
    });

    Future<void> capabilities() async {
      await until(() => callsNamed('identifyNode').isNotEmpty, 'identifyNode after connect');
      emit({
        'eventName': 'onProvisioningStateChanged',
        'state': 'PROVISIONING_CAPABILITIES',
        'data': <int>[],
        'meshNode': {'uuid': _nodeUuid, 'provisionerPublicKeyXY': <int>[1, 2, 3]},
      });
      await until(() => callsNamed('provisioning').isNotEmpty, 'provisioning start');
    }

    void complete() => emit({
          'eventName': 'onProvisioningCompleted',
          'state': 'PROVISIONING_COMPLETE',
          'data': <int>[],
          'meshNode': {'uuid': _nodeUuid},
        });

    test('default guards: 90 s with the reconnect, 60 s without', () {
      expect(defaultProvisioningTimeout(true), const Duration(seconds: 90));
      expect(defaultProvisioningTimeout(false), const Duration(seconds: 60));
    });

    test('reconnectAndConfigure false: returns right after Provisioning Complete', () async {
      final run = provisioningFlow(api, ble, scanner, _device, _nodeUuid,
          reconnectAndConfigure: false, timeout: const Duration(seconds: 5));
      await capabilities();
      complete();
      final node = await run.timeout(const Duration(seconds: 5));
      expect(node.uuid, _nodeUuid);
      // PB-GATT only: no proxy scan, no reconnect, no Composition Get, no AppKey Add
      expect(scanner.proxyScans, 0);
      expect(ble.connects, 1);
      expect(callsNamed('sendConfigCompositionDataGet'), isEmpty);
      expect(callsNamed('sendConfigAppKeyAdd'), isEmpty);
      expect(callsNamed('cleanProvisioningData'), hasLength(1));
      expect(ble.log.last, 'disconnect');
      // its own callbacks released
      expect(ble.callbacks, isNull);
      expect(ble.callbacksAtConnect, isA<BleMeshManagerProvisioningCallbacks>());
      expect(ble.callbacksAtConnect!.onDeviceReadyController.isClosed, isTrue);
    });

    test('never disposes callbacks it did not create (the app took the link meanwhile)', () async {
      final app = _AppCallbacks();
      final run = provisioningFlow(api, ble, scanner, _device, _nodeUuid,
          reconnectAndConfigure: false, timeout: const Duration(seconds: 5));
      await capabilities();
      ble.callbacks = app; // e.g. the app's proxy callbacks set while the plugin still runs
      complete();
      await run.timeout(const Duration(seconds: 5));
      expect(identical(ble.callbacks, app), isTrue, reason: 'the app callbacks stay set');
      expect(app.onDeviceReadyController.isClosed, isFalse, reason: 'the app callbacks are not disposed');
      expect(app.onDataReceivedController.isClosed, isFalse);
      expect(ble.callbacksAtConnect!.onDeviceReadyController.isClosed, isTrue, reason: 'its own are disposed');
    });

    test('overall guard: no Provisioning Complete -> NrfMeshProvisioningException(timeout)', () async {
      final watch = Stopwatch()..start();
      final run = provisioningFlow(api, ble, scanner, _device, _nodeUuid,
          reconnectAndConfigure: false, timeout: const Duration(milliseconds: 300));
      await expectLater(
          run,
          throwsA(isA<NrfMeshProvisioningException>()
              .having((e) => e.code, 'code', ProvisioningFailureCode.timeout)));
      expect(watch.elapsedMilliseconds, lessThan(3000));
      expect(callsNamed('cleanProvisioningData'), hasLength(1));
      expect(ble.callbacks, isNull);
      expect(ble.callbacksAtConnect!.onDeviceReadyController.isClosed, isTrue);
    });

    test('cancelProvisioning ends a running provisioning at once and cleans up once', () async {
      final run = provisioningFlow(api, ble, scanner, _device, _nodeUuid,
          reconnectAndConfigure: false, timeout: const Duration(seconds: 30));
      await capabilities();
      // the caller is waiting for the run when it cancels (as the app does)
      final ended = expectLater(
          run,
          throwsA(isA<NrfMeshProvisioningException>()
              .having((e) => e.code, 'code', ProvisioningFailureCode.unknown)
              .having((e) => e.message, 'message', 'cancelled')));
      final watch = Stopwatch()..start();
      expect(await cancelProvisioningFlow(api, scanner, ble), isTrue);
      await ended;
      expect(watch.elapsedMilliseconds, lessThan(3000));
      await pumpEventQueue();
      expect(callsNamed('cleanProvisioningData'), hasLength(1), reason: 'the flow leaves the clean-up to cancel');
      expect(ble.callbacks, isNull);
      expect(ble.callbacksAtConnect!.onDeviceReadyController.isClosed, isTrue);
    });

    test('cancelProvisioning with no provisioning running leaves the app callbacks alone', () async {
      final app = _AppCallbacks();
      ble.callbacks = app;
      expect(await cancelProvisioningFlow(api, scanner, ble), isTrue);
      expect(identical(ble.callbacks, app), isTrue);
      expect(app.onDeviceReadyController.isClosed, isFalse);
    });

    // 0.13.0+kipl3 (Lumflux 1.2.1, review_lumflux A7): BleScanner is a singleton; dispose() closed its scan
    // error stream for the rest of the app's life after the first failed or cancelled provisioning
    test('A7: a failed or a cancelled run leaves the BleScanner singleton alone', () async {
      final failed = provisioningFlow(api, ble, scanner, _device, _nodeUuid,
          reconnectAndConfigure: false, timeout: const Duration(milliseconds: 300));
      await expectLater(failed, throwsA(isA<NrfMeshProvisioningException>()));
      final run = provisioningFlow(api, ble, scanner, _device, _nodeUuid,
          reconnectAndConfigure: false, timeout: const Duration(seconds: 30));
      await capabilities();
      final ended = expectLater(run, throwsA(isA<NrfMeshProvisioningException>()));
      expect(await cancelProvisioningFlow(api, scanner, ble), isTrue);
      await ended;
      expect(scanner.disposed, 0, reason: 'neither the failure nor the cancel disposed the scanner');
    });

    // 0.13.0+kipl3 (review_lumflux B6): the node is in the network once Provisioning Complete arrived; an error
    // of the clean-up after it reported "Provisioning failed"
    test('B6: a clean-up error after Provisioning Complete does not fail the provisioned node', () async {
      final run = provisioningFlow(api, ble, scanner, _device, _nodeUuid,
          reconnectAndConfigure: false, timeout: const Duration(seconds: 5));
      await capabilities();
      ble.refreshError = Exception('GATT refresh refused');
      onCall = (call) => call.method == 'cleanProvisioningData' ? throw PlatformException(code: 'x') : null;
      complete();
      final node = await run.timeout(const Duration(seconds: 5));
      expect(node.uuid, _nodeUuid);
      expect(ble.log.last, 'disconnect', reason: 'each clean-up step still runs');
      expect(ble.callbacks, isNull);
    });

    test('a node reporting 0 elements fails with nodeComposition', () async {
      final run = provisioningFlow(api, ble, scanner, _device, 'zero-elements',
          reconnectAndConfigure: false, timeout: const Duration(seconds: 5));
      final ended = expectLater(
          run,
          throwsA(isA<NrfMeshProvisioningException>()
              .having((e) => e.code, 'code', ProvisioningFailureCode.nodeComposition)));
      await until(() => callsNamed('identifyNode').isNotEmpty, 'identifyNode after connect');
      emit({
        'eventName': 'onProvisioningStateChanged',
        'state': 'PROVISIONING_CAPABILITIES',
        'data': <int>[],
        'meshNode': {'uuid': 'zero-elements', 'provisionerPublicKeyXY': <int>[1]},
      });
      await ended;
      expect(callsNamed('provisioning'), isEmpty);
    });

    test('reconnectAndConfigure true (DooZ flow) still reconnects, gets the composition, adds the AppKey', () async {
      final run = provisioningFlow(api, ble, scanner, _device, _nodeUuid, timeout: const Duration(seconds: 10));
      await capabilities();
      complete();
      // reconnect to the proxy: identifyNode again (it writes an invite the proxy ignores)
      await until(() => callsNamed('identifyNode').length >= 2, 'proxy reconnect');
      expect(scanner.proxyScans, 1);
      expect(ble.connects, 2);
      emit({'eventName': 'onProvisioningStateChanged', 'state': 'PROVISIONING_INVITE', 'data': <int>[], 'meshNode': null});
      await until(() => callsNamed('sendConfigCompositionDataGet').isNotEmpty, 'Composition Data Get');
      expect(callsNamed('sendConfigCompositionDataGet').single.arguments, {'dest': 0x0002});
      emit({
        'eventName': 'onConfigCompositionDataStatus',
        'source': 0x0002,
        'meshMessage': {'source': 0x0002, 'destination': 0x0001},
      });
      await until(() => callsNamed('sendConfigAppKeyAdd').isNotEmpty, 'AppKey Add');
      emit({
        'eventName': 'onConfigAppKeyStatus',
        'source': 0x0002,
        'meshMessage': {'source': 0x0002, 'destination': 0x0001},
        'statusCode': 0,
        'appKeyIndex': 0,
      });
      final node = await run.timeout(const Duration(seconds: 5));
      expect(node.uuid, _nodeUuid);
      expect(ble.callbacks, isNull);
    });
  });
}
