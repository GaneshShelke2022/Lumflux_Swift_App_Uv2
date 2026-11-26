// plugin_ble_manager_test.dart - Lumflux Swift 1.1.0 (V0.6.0, fix_lumflux): the vendored plugin's real
// BleMeshManager (nordic_nrf_mesh 0.13.0+kipl1) on flutter_reactive_ble, with a fake BLE platform
// (no Bluetooth). Covers:
//   - review_lumflux R4: a PDU write that fails is reported by sendPduOrThrow (the DooZ _send swallowed
//     every error, so the app's PDU queue never saw one); sendPdu keeps the DooZ behaviour;
//   - MA-4 open item: an abandoned connect (its listener cancelled by disconnect()) whose timeout timer
//     fired during the NEXT connect failed that connect and cancelled its listener.
//
// The fake is installed as ReactiveBlePlatform.instance before the first use of FlutterReactiveBle (each
// test file runs in its own isolate); on a Windows host FlutterReactiveBle then takes it as its platform.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';

final Uuid proxyService = Uuid.parse('1828');
final Uuid proxyDataIn = Uuid.parse('2ADD');
final Uuid proxyDataOut = Uuid.parse('2ADE');

/// A BLE platform with one mesh proxy service per device.
class FakeBlePlatform extends ReactiveBlePlatform {
  final StreamController<ConnectionStateUpdate> _connections = StreamController.broadcast();
  final StreamController<CharacteristicValue> _values = StreamController.broadcast();
  final StreamController<BleStatus> _status = StreamController.broadcast();

  /// Device id -> how long until it reports "connected" (absent: it never does).
  final Map<String, Duration> connectAfter = {};

  /// Devices the platform was asked to disconnect, in order.
  final List<String> disconnects = [];

  /// PDUs written to Data In, in order.
  final List<List<int>> written = [];

  /// Errors the next writes throw, in order (then the writes succeed).
  final List<Object> writeErrors = [];

  void _update(String id, DeviceConnectionState state) =>
      _connections.add(ConnectionStateUpdate(deviceId: id, connectionState: state, failure: null));

  @override
  Stream<BleStatus> get bleStatusStream => _status.stream;

  @override
  Stream<ConnectionStateUpdate> get connectionUpdateStream => _connections.stream;

  @override
  Stream<CharacteristicValue> get charValueUpdateStream => _values.stream;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> deinitialize() async {}

  @override
  Stream<void> connectToDevice(String id, Map<Uuid, List<Uuid>>? servicesWithCharacteristicsToDiscover,
      Duration? connectionTimeout) {
    late final StreamController<void> controller;
    controller = StreamController<void>(onListen: () {
      controller.add(null);
      Timer(Duration.zero, () => _update(id, DeviceConnectionState.connecting));
      final after = connectAfter[id];
      if (after != null) Timer(after, () => _update(id, DeviceConnectionState.connected));
    });
    return controller.stream;
  }

  @override
  Future<void> disconnectDevice(String deviceId) async {
    disconnects.add(deviceId);
    _update(deviceId, DeviceConnectionState.disconnected);
  }

  List<DiscoveredService> _services() => [
        DiscoveredService(
          serviceId: proxyService,
          serviceInstanceId: '1',
          characteristicIds: [proxyDataIn, proxyDataOut],
          characteristics: [
            DiscoveredCharacteristic(
                characteristicId: proxyDataIn,
                characteristicInstanceId: '1',
                serviceId: proxyService,
                isReadable: false,
                isWritableWithResponse: false,
                isWritableWithoutResponse: true,
                isNotifiable: false,
                isIndicatable: false),
            DiscoveredCharacteristic(
                characteristicId: proxyDataOut,
                characteristicInstanceId: '2',
                serviceId: proxyService,
                isReadable: false,
                isWritableWithResponse: false,
                isWritableWithoutResponse: false,
                isNotifiable: true,
                isIndicatable: false),
          ],
        ),
      ];

  @override
  Future<List<DiscoveredService>> discoverServices(String deviceId) async => _services();

  @override
  Future<List<DiscoveredService>> getDiscoverServices(String deviceId) async => _services();

  @override
  Future<int> requestMtuSize(String deviceId, int? mtu) async => 69;

  // the notification subscription stays open (no data in these tests)
  @override
  Stream<void> subscribeToNotifications(Object characteristic) {
    late final StreamController<void> controller;
    controller = StreamController<void>(onListen: () => controller.add(null));
    return controller.stream;
  }

  @override
  Future<void> stopSubscribingToNotifications(Object characteristic) async {}

  @override
  Future<WriteCharacteristicInfo> writeCharacteristicWithoutResponse(Object characteristic, List<int> value) async {
    if (writeErrors.isNotEmpty) throw writeErrors.removeAt(0);
    written.add(List.of(value));
    return WriteCharacteristicInfo(characteristic: characteristic as dynamic, result: const Result.success(Unit()));
  }
}

class TestCallbacks extends BleMeshManagerCallbacks {
  TestCallbacks() {
    onDataSent.listen((e) => sent.add(e.pdu));
    onError.listen((e) => errors.add(e));
    onDeviceReady.listen((d) => ready.add(d.id));
  }

  final List<List<int>> sent = [];
  final List<Object> errors = [];
  final List<String> ready = [];

  @override
  Future<void> sendMtuToMeshManagerApi(int mtu) async {}
}

DiscoveredDevice device(String id) => DiscoveredDevice(
    id: id,
    name: 'KIPL-2M-$id',
    serviceData: const {},
    manufacturerData: Uint8List(0),
    rssi: -60,
    serviceUuids: [proxyService]);

void main() {
  final platform = FakeBlePlatform();
  ReactiveBlePlatform.instance = platform;
  final ble = BleMeshManager();

  test('MA-4 open item: an abandoned connect does not fail the next connect when its timer fires', () async {
    const x = 'AA:00:00:00:00:01';
    const y = 'AA:00:00:00:00:02';
    platform.connectAfter[y] = const Duration(milliseconds: 500); // x never connects

    ble.callbacks = TestCallbacks();
    final first = ble.connect(device(x), connectionTimeout: const Duration(milliseconds: 300));
    Object? firstError;
    final firstDone = first.then<void>((_) {}, onError: (Object e) {
      firstError = e;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await ble.disconnect(); // the app gives up on x (its listener is cancelled)

    final callbacks = TestCallbacks();
    ble.callbacks = callbacks; // the next connect (in the app: the plugin's provisioning)
    await ble.connect(device(y), connectionTimeout: const Duration(seconds: 3)); // x's timer fires at 300 ms
    await Future<void>.delayed(Duration.zero); // the "ready" event follows the connect's completion

    expect(callbacks.ready, [y]);
    expect(platform.disconnects, [x], reason: "x's old timer must not cancel y's connection");
    await firstDone.timeout(const Duration(seconds: 2));
    expect(firstError, isA<TimeoutException>(), reason: 'the abandoned connect still ends');
    expect(ble.device?.id, y);
  });

  test('R4: a write that fails throws from sendPduOrThrow (after the retries of a PlatformException); '
      'sendPdu keeps the DooZ behaviour (logged, skipped)', () async {
    const z = 'AA:00:00:00:00:03';
    platform.connectAfter[z] = const Duration(milliseconds: 10);
    await ble.disconnect();
    final callbacks = TestCallbacks();
    ble.callbacks = callbacks;
    await ble.connect(device(z), connectionTimeout: const Duration(seconds: 3));
    expect(ble.isProvisioningCompleted, isTrue, reason: 'a mesh proxy (0x1828)');

    // a working write: written and reported as sent
    await ble.sendPduOrThrow(const [1, 2, 3]);
    expect(platform.written.last, [1, 2, 3]);
    await Future<void>.delayed(Duration.zero);
    expect(callbacks.sent.last, [1, 2, 3]);

    // a GATT failure that is not retried: the app's queue sees it
    platform.writeErrors.add(Exception('GATT 133'));
    await expectLater(ble.sendPduOrThrow(const [4]), throwsA(isA<Exception>()));
    expect(platform.written.last, [1, 2, 3], reason: 'nothing written');

    // the same failure through sendPdu: swallowed (the plugin's own provisioning flow relies on it)
    platform.writeErrors.add(Exception('GATT 133'));
    await ble.sendPdu(const [5]);
    expect(platform.written.last, [1, 2, 3]);

    // a PlatformException is retried by the plugin, then the write goes through
    platform.writeErrors.add(PlatformException(code: 'write', message: 'busy'));
    await ble.sendPduOrThrow(const [6]);
    expect(platform.written.last, [6]);

    // callbacks released (provisioning, MeshLink.release): a write that worked does not throw
    ble.callbacks = null;
    await ble.sendPduOrThrow(const [7]);
    expect(platform.written.last, [7]);
    ble.callbacks = callbacks;
    await ble.disconnect();
  });
}
