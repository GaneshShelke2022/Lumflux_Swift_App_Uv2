// kipl_plugin_channel_test.dart - Lumflux Swift 1.1.0 (V0.6.0): the app side of the plugin channel
// contract C-11 (nordic_nrf_mesh 0.13.0+kipl1), checked against MA-3's contract constants and decoders.
//
// The method channel and the event channel are mocked: nothing talks to a phone or to native code.

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_device_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

import 'kipl_test_support.dart';

const MethodChannel _methods = MethodChannel('fr.dooz.nordic_nrf_mesh/mesh_manager_api/methods');
const EventChannel _events = EventChannel('fr.dooz.nordic_nrf_mesh/mesh_manager_api/events');

/// C-8.2: MAP STATUS page 0 of bench_mesh4, provisioned (bench step B4: state 0x19).
final List<int> benchMesh4MapProv = hexBytes('01 00 01 04 04 19 37 a2 64 aa 37 a2 64 aa 6e 14 7d 47 00 06 00 04 '
    '01 00 01 05 00 00 00 01 02 00 02 05 00 00 00 01 03 00 03 05 00 00 00 01 04 00 04 05 00 00 00 01');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final calls = <MethodCall>[];
  MockStreamHandlerEventSink? nativeEvents;
  late KiplMeshCommands kipl;

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(_methods, (call) async {
      calls.add(call);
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

  /// Sends one event map as the native side would, and lets it travel through the channel.
  Future<void> nativeEvent(Map<String, Object?> event) async {
    await pumpEventQueue();
    expect(nativeEvents, isNotNull, reason: 'the plugin listens to its event channel');
    nativeEvents!.success(event);
    await pumpEventQueue();
  }

  group('C-11 sends', () {
    test('vendorSend(2, 0xC5, [0]) -> the exact sendVendorModelMessage map', () async {
      await kipl.vendorSend(2, kOpMapGet, mapGetParams(0));
      expect(calls, hasLength(1));
      expect(calls.single.method, 'sendVendorModelMessage');
      final args = calls.single.arguments as Map;
      expect(args, {
        'address': 2,
        'companyId': kKiplCompanyId,
        'modelId': kKiplVendorModelId,
        'opcode': 0xC5,
        'parameters': [0],
        'acknowledged': true,
        'keyIndex': 0,
      });
      expect(args['parameters'], isA<Uint8List>());
    });

    // 1.9.0 (L-3): the app passes the count (0 for the boards); the plugin's default stays 1 (byte 0x01, as before)
    test('Publication Set carries the C-10.1 parameters', () async {
      await kipl.modelPublicationSet(0x0011, 0x7FFF, kSigGenericOnOffServer);
      expect((calls.single.arguments as Map)['retransmitCount'], 1, reason: 'the plugin default, as before 1.9.0');
      calls.clear();
      await kipl.modelPublicationSet(0x0011, 0x7FFF, kSigGenericOnOffServer,
          retransmitCount: kPublishRetransmitCount, retransmitIntervalSteps: kPublishRetransmitIntervalSteps);
      final args = calls.single.arguments as Map;
      expect(calls.single.method, 'sendConfigModelPublicationSet');
      expect(args['elementAddress'], 0x0011);
      expect(args['publishAddress'], 0x7FFF);
      expect(args['modelIdentifier'], kSigGenericOnOffServer);
      expect(args['appKeyIndex'], kPublishAppKeyIndex);
      expect(args['credentialFlag'], kPublishCredentialFlag);
      expect(args['publishTtl'], kPublishTtl);
      expect(args['publicationSteps'], kPublishPeriodSteps);
      expect(args['publicationResolution'], kPublishPeriodResolution);
      expect(args['retransmitCount'], kPublishRetransmitCount);
      expect(args['retransmitIntervalSteps'], kPublishRetransmitIntervalSteps);
    });

    test('Model App Bind of the vendor DP model on element 0', () async {
      await kipl.modelAppBind(0x0010, 0x0010, kKiplVendorModelId);
      expect(calls.single.method, 'sendConfigModelAppBind');
      expect(calls.single.arguments,
          {'nodeId': 0x0010, 'elementId': 0x0010, 'modelId': 0x02E50001, 'appKeyIndex': 0});
    });
  });

  group('C-11 onVendorModelMessage', () {
    test('a raw event -> KiplVendorMessage(0xC6, 0x02E5, golden), which decodes as the C-8.2 MAP', () async {
      final received = <KiplVendorMessage>[];
      final sub = kipl.onVendorMessage.listen(received.add);
      await nativeEvent({
        'eventName': 'onVendorModelMessage',
        'source': 0x0010,
        'destination': 0x7FFF,
        'accessPayload': Uint8List.fromList([0xC6, 0xE5, 0x02, ...benchMesh4MapProv]),
      });
      await sub.cancel();

      expect(received, hasLength(1));
      final m = received.single;
      expect(m.opcode, kOpMapStatus);
      expect(m.companyId, kKiplCompanyId);
      expect(m.source, 0x0010);
      expect(m.destination, 0x7FFF);
      expect(m.parameters, benchMesh4MapProv);
      expect(m, KiplVendorMessage(0x0010, 0x7FFF, 0xC6, 0x02E5, benchMesh4MapProv));

      final map = KiplDeviceMap.fromPages([m.parameters])!;
      expect(map.header.state, 0x19);
      expect(map.header.provisioned, isTrue);
      expect(map.header.runningHash, 0xAA64A237);
      expect(map.header.mapCrc, 0x477D146E);
      expect(map.devices, hasLength(4));
    });

    test('the unknown-PDU path (no destination) and a DP STATUS publication', () async {
      final received = <KiplVendorMessage>[];
      final sub = kipl.onVendorMessage.listen(received.add);
      await nativeEvent({
        'eventName': 'onVendorModelMessage',
        'source': 0x0010,
        'destination': -1,
        'accessPayload': Uint8List.fromList([0xC4, 0xE5, 0x02, ...hexBytes('01 52 02 00 00 00 01')]),
      });
      await sub.cancel();

      expect(received.single.destination, -1);
      expect(received.single.opcode, kOpDpStatus);
      expect(KiplDpStatus.decode(received.single.parameters), const KiplDpStatus(0x5201, 2, true));
    });

    test('payloads that are not vendor messages are dropped', () async {
      final received = <KiplVendorMessage>[];
      final sub = kipl.onVendorMessage.listen(received.add);
      await nativeEvent({
        'eventName': 'onVendorModelMessage',
        'source': 0x0010,
        'destination': -1,
        'accessPayload': Uint8List.fromList([0x82, 0x04, 0x01]), // Generic OnOff Status
      });
      await nativeEvent({
        'eventName': 'onVendorModelMessage',
        'source': 0x0010,
        'destination': -1,
        'accessPayload': Uint8List.fromList([0xC6, 0xE5]), // too short
      });
      await sub.cancel();
      expect(received, isEmpty);
    });
  });
}
