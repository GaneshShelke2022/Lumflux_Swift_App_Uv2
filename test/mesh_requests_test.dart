// mesh_requests_test.dart - Lumflux Swift 1.1.0 (V0.6.0): PluginMeshRequests and MeshLinkCallbacks on
// nordic_nrf_mesh 0.13.0+kipl1 with mocked platform channels (contract C-11; design 4.6, 4.7).
//
// No Bluetooth and no phone: the method channel records every call, and the tests play the node's
// answers on the event channel with the maps the Kotlin side sends - also DURING the method call
// (a fast node), an answer that must not be missed.

import 'dart:async';

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/mesh_link.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'kipl_test_support.dart';

const String _ns = 'fr.dooz.nordic_nrf_mesh';
const MethodChannel _methods = MethodChannel('$_ns/mesh_manager_api/methods');
const EventChannel _events = EventChannel('$_ns/mesh_manager_api/events');

TestDefaultBinaryMessenger get _messenger => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

Duration ms(int n) => Duration(milliseconds: n);

// bench_mesh MAP STATUS page 0 parameters (design C-8.2 golden)
final List<int> _mapPage0 = hexBytes('01 00 01 03 03 18 69 f3 0f 4d 69 f3 0f 4d 3b 5a 3a 07 00 06 00 03 | '
    '01 00 01 05 00 00 00 01 | 02 51 01 0f 01 52 00 04 | 03 81 01 05 00 00 00 01');

Map<String, Object?> _appStatus(int source, int element, int model, int status) => {
      'eventName': 'onConfigModelAppStatus',
      'elementAddress': element,
      'modelId': model,
      'appKeyIndex': 0,
      'source': source,
      'statusCode': status,
      'isSuccessful': status == 0,
    };

Map<String, Object?> _vendor(int source, List<int> accessPayload) => {
      'eventName': 'onVendorModelMessage',
      'source': source,
      'destination': 0x0001,
      'accessPayload': Uint8List.fromList(accessPayload),
    };

final DiscoveredDevice _device = DiscoveredDevice(
  id: 'A1:B2:C3:D4:E5:F6',
  name: 'KIPL-2M-D4E5F6',
  serviceData: const {},
  manufacturerData: Uint8List(0),
  rssi: -50,
  serviceUuids: const [],
);

/// The plugin's callbacks with no listener at all (the control case for the dispose test).
class _BareCallbacks extends BleMeshManagerCallbacks {
  @override
  Future<void> sendMtuToMeshManagerApi(int mtu) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MeshManagerApi api;
  late PluginMeshRequests requests;
  MockStreamHandlerEventSink? sink;
  final calls = <MethodCall>[];
  final log = <String>[];
  var linkUp = true;

  /// Per-test hook: answers a method call (its return value is the native reply) and may emit events.
  Object? Function(MethodCall call)? onCall;

  void emit(Map<String, Object?> event) => sink!.success(event);

  List<Object?> argsOf(String method, String key) => [
        for (final c in calls)
          if (c.method == method) (c.arguments as Map)[key],
      ];

  setUpAll(() async {
    _messenger.setMockStreamHandler(_events, MockStreamHandler.inline(onListen: (args, s) => sink = s));
    _messenger.setMockMethodCallHandler(_methods, (call) async {
      calls.add(call);
      final hook = onCall;
      return hook == null ? null : hook(call);
    });
    api = MeshManagerApi();
    await pumpEventQueue();
    expect(sink, isNotNull, reason: 'MeshManagerApi listens to the event channel');
    requests = PluginMeshRequests(
      api,
      log: (tag, message) => log.add(message),
      linkUp: () => linkUp,
      ownAddressLookup: () async => 0x0001,
    );
  });

  setUp(() {
    calls.clear();
    log.clear();
    linkUp = true;
    onCall = null;
  });

  group('single attempts (design 4.6: subscribe first, then send)', () {
    test('Model App Bind: a status that arrives during the send is caught; matched by element + model', () async {
      onCall = (call) {
        if (call.method == 'sendConfigModelAppBind') {
          emit(_appStatus(0x0010, 0x0011, kSigGenericLevelServer, 0x00)); // another model of the element
          emit(_appStatus(0x0010, 0x0012, kSigGenericOnOffServer, 0x00)); // another element
          emit(_appStatus(0x0010, 0x0011, kSigGenericOnOffServer, 0x05));
        }
        return null;
      };
      final status = await requests.modelAppBind(0x0010, 0x0011, kSigGenericOnOffServer, const Duration(seconds: 2));
      expect(status, 0x05);
      expect(calls.single.method, 'sendConfigModelAppBind');
      expect(calls.single.arguments, {'nodeId': 0x0010, 'elementId': 0x0011, 'modelId': 0x1000, 'appKeyIndex': 0});
    });

    test('no answer: null after the timeout, and logged', () async {
      final watch = Stopwatch()..start();
      expect(await requests.appKeyAdd(0x0010, ms(150)), isNull);
      expect(watch.elapsed, greaterThanOrEqualTo(ms(150)));
      expect(argsOf('sendConfigAppKeyAdd', 'dest'), [0x0010]);
      expect(log.single, contains('no answer within 150 ms'));
    });

    test('the link is down: MeshLinkDownException and nothing is handed to the library', () async {
      linkUp = false;
      await expectLater(requests.appKeyAdd(0x0010, ms(100)), throwsA(isA<MeshLinkDownException>()));
      await expectLater(requests.mapGet(0x0010, 0, ms(100)), throwsA(isA<MeshLinkDownException>()));
      await expectLater(requests.sendOnOffSet(0x0011, true, 5), throwsA(isA<MeshLinkDownException>()));
      await expectLater(requests.sendStatesGet(0x0010, 0), throwsA(isA<MeshLinkDownException>()));
      expect(calls, isEmpty);
    });

    test('a send the plugin refuses counts as "no answer" at once', () async {
      onCall = (call) => throw PlatformException(code: 'NO_APP_KEY', message: 'no AppKey 0');
      final watch = Stopwatch()..start();
      expect(await requests.appKeyAdd(0x0010, const Duration(seconds: 5)), isNull);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
      expect(log.single, contains('not sent'));
    });

    test('requests to one node run one at a time; another node is not held up', () async {
      onCall = (call) {
        if (call.method == 'sendConfigModelAppBind') {
          final a = call.arguments as Map;
          Timer(ms(100), () => emit(_appStatus(a['nodeId'] as int, a['elementId'] as int, a['modelId'] as int, 0)));
        }
        return null;
      };
      final done = <int>[];
      final first = requests.modelAppBind(0x0010, 0x0011, 0x1000, const Duration(seconds: 2)).then((_) => done.add(1));
      final second = requests.modelAppBind(0x0010, 0x0012, 0x1000, const Duration(seconds: 2)).then((_) => done.add(2));
      final other = requests.modelAppBind(0x0020, 0x0021, 0x1000, const Duration(seconds: 2)).then((_) => done.add(3));
      await pumpEventQueue();
      expect(argsOf('sendConfigModelAppBind', 'elementId'), [0x0011, 0x0021], reason: 'the 2nd bind waits for the 1st');
      await Future.wait([first, second, other]);
      expect(argsOf('sendConfigModelAppBind', 'elementId'), [0x0011, 0x0021, 0x0012]);
      expect(done.last, 2);
    });

    test('MAP GET: vendor 0xC5 [page] (C-11 map); the MAP STATUS of that node and page is the answer', () async {
      onCall = (call) {
        if (call.method == 'sendVendorModelMessage') {
          emit(_vendor(0x0030, [0xC6, 0xE5, 0x02, ..._mapPage0])); // another node
          emit(_vendor(0x0010, [0xC6, 0xE5, 0x02, 0x01, 0x01, 0x01, 0x00])); // another page
          emit(_vendor(0x0010, [0xC4, 0xE5, 0x02, 0x01, 0x52, 0x02, 0x00, 0x00, 0x00, 0x01])); // DP STATUS
          emit(_vendor(0x0010, [0xC6, 0x59, 0x00, ..._mapPage0])); // another company
          emit(_vendor(0x0010, [0xC6, 0xE5, 0x02, ..._mapPage0]));
        }
        return null;
      };
      final params = await requests.mapGet(0x0010, 0, const Duration(seconds: 2));
      expect(params, _mapPage0);
      expect(calls.single.method, 'sendVendorModelMessage');
      expect(calls.single.arguments, {
        'address': 0x0010,
        'companyId': 0x02E5,
        'modelId': 0x02E50001,
        'opcode': 0xC5,
        'parameters': [0],
        'acknowledged': true,
        'keyIndex': 0,
      });
    });

    test('Publication Set: the C-10.1 values; the status code and the echoed publish address come back', () async {
      onCall = (call) {
        if (call.method == 'sendConfigModelPublicationSet') {
          emit({
            'eventName': 'onConfigModelPublicationStatus',
            'elementAddress': 0x0011,
            'publishAddress': 0x0001,
            'appKeyIndex': 0,
            'credentialFlag': false,
            'publishTtl': 0xFF,
            'publicationSteps': 0,
            'publicationResolution': 0,
            'retransmitCount': 1,
            'retransmitIntervalSteps': 0,
            'modelIdentifier': 0x1000,
            'isSuccessful': true,
            'source': 0x0010,
            'statusCode': 0,
          });
        }
        return null;
      };
      final reply = await requests.publicationSet(0x0010, 0x0011, 0x1000, 0x0001, const Duration(seconds: 2));
      expect(reply!.isSuccess, isTrue);
      expect(reply.publishAddress, 0x0001);
      expect(reply.retransmitCount, 1, reason: '1.9.0: the count the node echoed');
      // 1.9.0 (GWE_V094_site_design.md L-3): Publish Retransmit count 0 by default (was 1)
      expect(calls.single.arguments, {
        'elementAddress': 0x0011,
        'publishAddress': 0x0001,
        'appKeyIndex': 0,
        'credentialFlag': false,
        'publishTtl': 0xFF,
        'publicationSteps': 0,
        'publicationResolution': 0,
        'retransmitCount': 0,
        'retransmitIntervalSteps': 0,
        'modelIdentifier': 0x1000,
      });
    });

    test('Node Reset: native false = not sent, null at once; true + Node Reset Status = true (C-11)', () async {
      onCall = (call) => call.method == 'deprovision' ? false : null;
      final watch = Stopwatch()..start();
      expect(await requests.nodeReset(0x0010, const Duration(seconds: 5)), isNull);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));

      onCall = (call) {
        if (call.method != 'deprovision') return null;
        emit({'eventName': 'onConfigNodeResetStatus', 'source': 0x0010, 'destination': 0x0001, 'success': true});
        return true;
      };
      expect(await requests.nodeReset(0x0010, const Duration(seconds: 2)), isTrue);
      expect(calls.last.arguments, {'unicastAddress': 0x0010});
    });
  });

  group('fire-only sends and node data', () {
    test('OnOff Set carries the TID given (low byte); Level Set is clamped to int16; STATES GET is 0xC7',
        () async {
      await requests.sendOnOffSet(0x0011, true, 0x1A5);
      await requests.sendLevelSet(0x0012, 40000);
      await requests.sendStatesGet(0x0010, 0);
      await requests.sendOnOffGet(0x0011);
      expect(calls.map((c) => c.method),
          ['sendGenericOnOffSet', 'sendGenericLevelSet', 'sendVendorModelMessage', 'sendGenericOnOffGet']);
      expect((calls[0].arguments as Map)['sequenceNumber'], 0xA5);
      expect((calls[0].arguments as Map)['value'], true);
      expect((calls[1].arguments as Map)['level'], 32767);
      expect((calls[2].arguments as Map)['opcode'], kOpStatesGet);
      expect((calls[2].arguments as Map)['parameters'], [0]);
    });

    test('transactionId = low byte of the provisioner\'s sequence number (C-10.2)', () async {
      onCall = (call) => call.method == 'getSequenceNumberForAddress' ? 0x1234 : null;
      expect(await requests.transactionId(), 0x34);
      expect(calls.single.arguments, {'address': 0x0001});
    });

    test('node data of a node the phone does not know: empty, nothing thrown', () async {
      expect(await requests.nodeUnicast('00000000-0000-1000-8000-a1b2c3d4e5f6'), isNull);
      expect(await requests.rawElements('00000000-0000-1000-8000-a1b2c3d4e5f6'), isEmpty);
      final header = await requests.compositionHeader('00000000-0000-1000-8000-a1b2c3d4e5f6');
      expect(header['cid'], isNull);
    });
  });

  group('streams', () {
    test('elementStatuses: OnOff and Level statuses; a level sent unsigned becomes int16', () async {
      final got = <String>[];
      final sub = requests.elementStatuses.listen((s) => got.add('$s'));
      emit({
        'eventName': 'onGenericOnOffStatus',
        'source': 0x0011,
        'presentState': true,
        'targetState': null,
        'transitionResolution': 0,
        'transitionSteps': 0,
      });
      for (final level in [65535, -32768, 16383]) {
        emit({
          'eventName': 'onGenericLevelStatus',
          'level': level,
          'targetLevel': null,
          'source': 0x0012,
          'destination': 0x0001,
          'transitionResolution': null,
          'transitionSteps': null,
        });
      }
      await pumpEventQueue();
      await sub.cancel();
      expect(got, [
        'OnOff Status from 0x0011: ON',
        'Level Status from 0x0012: -1',
        'Level Status from 0x0012: -32768',
        'Level Status from 0x0012: 16383',
      ]);
    });

    test('vendorMessages: KIPL company only, opcode and parameters split', () async {
      final got = <MeshVendorMessage>[];
      final sub = requests.vendorMessages.listen(got.add);
      emit(_vendor(0x0010, [0xC4, 0x59, 0x00, 1, 2])); // another company
      emit(_vendor(0x0010, [0xC4, 0xE5, 0x02, 0x01, 0x52, 0x02, 0x00, 0x00, 0x00, 0x01]));
      await pumpEventQueue();
      await sub.cancel();
      expect(got, hasLength(1));
      expect(got.single.source, 0x0010);
      expect(got.single.opcode, kOpDpStatus);
      expect(got.single.parameters, [0x01, 0x52, 0x02, 0x00, 0x00, 0x00, 0x01]);
    });
  });

  group('MeshLinkCallbacks (D4)', () {
    test('a BLE error is a drop; received data goes to the library; dispose() completes, twice too', () async {
      final drops = <String>[];
      final callbacks = MeshLinkCallbacks(api, onDrop: (d) => drops.add(d.reason));
      callbacks.onErrorController.add(const BleManagerCallbacksError(null, 'GATT 8', null));
      callbacks.onDataReceivedController.add(BleMeshManagerCallbacksDataReceived(_device, 23, const [1, 2, 3]));
      await pumpEventQueue();
      expect(drops, ['BLE error: GATT 8']);
      expect(calls.single.method, 'handleNotifications');
      expect(calls.single.arguments, {'mtu': 23, 'pdu': [1, 2, 3]});
      await callbacks.dispose().timeout(const Duration(seconds: 1));
      await callbacks.dispose().timeout(const Duration(seconds: 1));
    });

    test('control: the plugin\'s callbacks without listeners never finish dispose() (why every stream '
        'is listened to)', () async {
      var done = false;
      unawaited(_BareCallbacks().dispose().then((_) => done = true));
      await Future<void>.delayed(ms(200));
      expect(done, isFalse);
    });
  });
}
