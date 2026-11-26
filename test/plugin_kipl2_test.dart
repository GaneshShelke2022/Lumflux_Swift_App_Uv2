// plugin_kipl2_test.dart - Lumflux Swift 1.2.0: the plugin channel additions of nordic_nrf_mesh
// 0.13.0+kipl2 (Scene / Sensor messages through sendSigModelMessage, the onSigModelStatus event, the
// subscription status code) and PluginMeshRequests on top of them, with mocked platform channels.

import 'package:ble_mesh_app/mesh/input_node_contract.dart';
import 'package:ble_mesh_app/mesh/mesh_requests.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'kipl_test_support.dart';

const MethodChannel _methods = MethodChannel('fr.dooz.nordic_nrf_mesh/mesh_manager_api/methods');
const EventChannel _events = EventChannel('fr.dooz.nordic_nrf_mesh/mesh_manager_api/events');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final calls = <MethodCall>[];
  MockStreamHandlerEventSink? nativeEvents;
  late KiplMeshCommands kipl;
  void Function(MethodCall call)? onCall;

  setUp(() {
    calls.clear();
    onCall = null;
    messenger.setMockMethodCallHandler(_methods, (call) async {
      calls.add(call);
      onCall?.call(call);
      return null;
    });
    messenger.setMockStreamHandler(
        _events,
        MockStreamHandler.inline(
          onListen: (arguments, sink) => nativeEvents = sink,
          onCancel: (arguments) => nativeEvents = null,
        ));
    kipl = KiplMeshCommands(MeshManagerApi());
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_methods, null);
    messenger.setMockStreamHandler(_events, null);
  });

  Future<void> nativeEvent(Map<String, Object?> event) async {
    await pumpEventQueue();
    expect(nativeEvents, isNotNull);
    nativeEvents!.success(event);
    await pumpEventQueue();
  }

  Map args() => calls.single.arguments as Map;

  group('sendSigModelMessage (Scene, Sensor)', () {
    test('Scene Store 0x1234 to element 0x0011: opcode 0x8246, parameters 34 12', () async {
      await kipl.sceneStore(0x0011, 0x1234);
      expect(calls.single.method, 'sendSigModelMessage');
      expect(args(), {'address': 0x0011, 'opcode': 0x8246, 'parameters': [0x34, 0x12], 'keyIndex': 0});
      expect(args()['parameters'], isA<Uint8List>());
    });

    test('unacknowledged Store / Delete / Recall use their own opcodes', () async {
      await kipl.sceneStore(0x11, 1, acknowledged: false);
      await kipl.sceneDelete(0x11, 1);
      await kipl.sceneDelete(0x11, 1, acknowledged: false);
      await kipl.sceneRecall(0xC000, 1, 7, acknowledged: false);
      expect([for (final c in calls) (c.arguments as Map)['opcode']], [0x8247, 0x829E, 0x829F, 0x8243]);
    });

    test('Scene Recall with TID, transition and delay: 34 12 05 41 0A', () async {
      await kipl.sceneRecall(0x0011, 0x1234, 5, transitionTime: 0x41, delay: 10);
      expect(args()['opcode'], 0x8242);
      expect(args()['parameters'], hexBytes('34 12 05 41 0A'));
      calls.clear();
      await kipl.sceneRecall(0x0011, 0x1234, 5);
      expect(args()['parameters'], hexBytes('34 12 05'));
    });

    test('Scene Get / Register Get have no parameters', () async {
      await kipl.sceneGet(0x11);
      await kipl.sceneRegisterGet(0x11);
      expect([for (final c in calls) (c.arguments as Map)['opcode']], [0x8241, 0x8244]);
      expect([for (final c in calls) (c.arguments as Map)['parameters']], [isEmpty, isEmpty]);
    });

    test('scene number 0 is refused before anything is sent', () {
      expect(() => kipl.sceneStore(0x11, 0), throwsArgumentError);
      expect(calls, isEmpty);
    });

    test('Sensor Get / Descriptor Get / Cadence Get / Cadence Set with vendor property ids', () async {
      await kipl.sensorGet(0x12, 0xFF04);
      await kipl.sensorGet(0x12);
      await kipl.sensorDescriptorGet(0x12);
      await kipl.sensorCadenceGet(0x12, 0xFF05);
      await kipl.sensorCadenceSet(0x12, hexBytes('75 00 02 0A 00 0A 00 04 D0 07 C4 09'));
      await kipl.sensorCadenceSet(0x12, hexBytes('75 00 02 0A 00 0A 00 04 D0 07 C4 09'), acknowledged: false);
      await kipl.sensorSettingsGet(0x12, 0xFF04);
      expect([for (final c in calls) (c.arguments as Map)['opcode']], [0x8231, 0x8231, 0x8230, 0x8234, 0x55, 0x56, 0x8235]);
      expect([for (final c in calls) List<int>.of((c.arguments as Map)['parameters'] as List<int>)], [
        [0x04, 0xFF],
        <int>[],
        <int>[],
        [0x05, 0xFF],
        hexBytes('75 00 02 0A 00 0A 00 04 D0 07 C4 09'),
        hexBytes('75 00 02 0A 00 0A 00 04 D0 07 C4 09'),
        [0x04, 0xFF],
      ]);
    });

    test('an opcode the library cannot encode is refused (0x7F, 3 octets, 0x8400..)', () async {
      await expectLater(kipl.sigSend(0x11, 0x7F, const []), throwsArgumentError);
      await expectLater(kipl.sigSend(0x11, 0x8400, const []), throwsArgumentError);
      await expectLater(kipl.sigSend(0x11, 0xC00001, const []), throwsArgumentError);
      expect(calls, isEmpty);
      expect(KiplSigOpcodes.isSendable(0x829F), isTrue);
    });

    test('Subscription Add map and its status code', () async {
      await kipl.modelSubscriptionAdd(0x0011, 0xC001, 0x1203);
      expect(calls.single.method, 'sendConfigModelSubscriptionAdd');
      expect(args(), {'elementAddress': 0x0011, 'subscriptionAddress': 0xC001, 'modelIdentifier': 0x1203});
      final got = <KiplSubscriptionStatus>[];
      final sub = kipl.onSubscriptionStatus.listen(got.add);
      await nativeEvent({
        'eventName': 'onConfigModelSubscriptionStatus',
        'source': 0x0010,
        'destination': 0x0001,
        'elementAddress': 0x0011,
        'subscriptionAddress': 0xC001,
        'modelIdentifier': 0x1203,
        'isSuccessful': true,
        'statusCode': 0,
      });
      await sub.cancel();
      expect(got.single.isSuccess, isTrue);
      expect(got.single.subscriptionAddress, 0xC001);
    });
  });

  group('onSigModelStatus', () {
    test('a Sensor Status event -> KiplSigStatus with the raw parameters', () async {
      final got = <KiplSigStatus>[];
      final sub = kipl.onSigStatus.listen(got.add);
      await nativeEvent({
        'eventName': 'onSigModelStatus',
        'source': 0x0013,
        'destination': 0x0001,
        'opcode': 0x52,
        'parameters': Uint8List.fromList(hexBytes('01 04 FF 01')),
      });
      await nativeEvent({'eventName': 'onSigModelStatus', 'source': 0x13}); // no opcode: dropped
      await sub.cancel();
      expect(got, [KiplSigStatus(0x0013, 0x0001, 0x52, hexBytes('01 04 FF 01'))]);
    });
  });

  group('PluginMeshRequests (1.2.0)', () {
    test('vendorRequest subscribes first, matches opcode + source + index, returns the parameters', () async {
      final requests = PluginMeshRequests(MeshManagerApi(), ownAddressLookup: () async => 1);
      onCall = (call) {
        if (call.method != 'sendVendorModelMessage') return;
        final a = call.arguments as Map;
        expect(a['opcode'], kOpInCfgGet);
        expect(a['modelId'], kInputVendorModelId);
        // a STATUS of another channel first (ignored), then the right one, both before the send returns
        Future<void>.microtask(() {
          nativeEvents!.success({
            'eventName': 'onVendorModelMessage',
            'source': 0x0020,
            'destination': 1,
            'accessPayload': Uint8List.fromList([0xD2, 0xE5, 0x02, 0x00, 0x05, ...List.filled(48, 0)]),
          });
          nativeEvents!.success({
            'eventName': 'onVendorModelMessage',
            'source': 0x0020,
            'destination': 1,
            'accessPayload': Uint8List.fromList([0xD2, 0xE5, 0x02, 0x00, 0x03, ...List.filled(48, 0)]),
          });
        });
      };
      await pumpEventQueue();
      final p = await requests.vendorRequest(0x0020, kOpInCfgGet, [3],
          answerOpcode: kOpInCfgStatus, match: (p) => p[1] == 3, timeout: const Duration(seconds: 2));
      expect(p, isNotNull);
      expect(p![1], 3);
      expect(p, hasLength(50));
    });

    test('sigRequest matches the status opcode from the element', () async {
      final requests = PluginMeshRequests(MeshManagerApi(), ownAddressLookup: () async => 1);
      onCall = (call) {
        if (call.method != 'sendSigModelMessage') return;
        Future<void>.microtask(() => nativeEvents!.success({
              'eventName': 'onSigModelStatus',
              'source': 0x0011,
              'destination': 1,
              'opcode': 0x8245,
              'parameters': Uint8List.fromList(hexBytes('00 34 12 34 12')),
            }));
      };
      await pumpEventQueue();
      final s = await requests.sigRequest(0x0011, 0x8246, const [0x34, 0x12],
          answerOpcode: 0x8245, timeout: const Duration(seconds: 2));
      expect(s, isNotNull);
      expect(s!.opcode, 0x8245);
      expect(s.parameters, hexBytes('00 34 12 34 12'));
      expect((calls.last.arguments as Map)['parameters'], [0x34, 0x12]);
    });

    test('no link: nothing is sent', () async {
      final requests = PluginMeshRequests(MeshManagerApi(), linkUp: () => false);
      await expectLater(requests.sendSig(0x11, 0x8241, const []), throwsA(isA<MeshLinkDownException>()));
      await expectLater(
          requests.vendorRequest(0x20, kOpInInfoGet, const [], answerOpcode: kOpInInfoStatus, timeout: Duration.zero),
          throwsA(isA<MeshLinkDownException>()));
      expect(calls, isEmpty);
    });
  });
}
