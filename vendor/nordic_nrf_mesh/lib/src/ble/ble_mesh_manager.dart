import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:nordic_nrf_mesh/src/constants.dart';
import 'package:retry/retry.dart';

/// {@template ble_mesh_manager}
/// A Singleton that should be used to handle **BLE Mesh** connectivity features.
///
/// It implements the methods to init GATT layer, subscribe to notifications and send PDUs for **BLE Mesh** nodes.
/// {@endtemplate}
class BleMeshManager<T extends BleMeshManagerCallbacks> extends BleManager<T> {
  static final BleMeshManager _instance = BleMeshManager._(FlutterReactiveBle());

  /// The list of [DiscoveredService] that were discovered during the last connection process
  late List<DiscoveredService> _discoveredServices;

  /// The subscription for data when the connected node is a mesh proxy (ie. already provisioned in a network)
  StreamSubscription<List<int>>? _meshProxyDataOutSubscription;

  /// The subscription for data when the connected node is a free mesh node (ie. waiting to be provisioned in a network)
  StreamSubscription<List<int>>? _meshProvisioningDataOutSubscription;

  BleMeshManager._(FlutterReactiveBle bleInstance) : super(bleInstance);

  /// {@macro ble_mesh_manager}
  factory BleMeshManager() => _instance as BleMeshManager<T>;

  void _log(String msg) => debugPrint('[NordicNrfMesh] $msg');

  /// A method to clear some resources when the device should be disconnected
  void _onDeviceDisconnected() async {
    isProvisioningCompleted = false;
    await _meshProxyDataOutSubscription?.cancel();
    _meshProxyDataOutSubscription = null;
    await _meshProvisioningDataOutSubscription?.cancel();
    _meshProvisioningDataOutSubscription = null;
  }

  @override
  Future<void> disconnect() {
    _onDeviceDisconnected();
    return super.disconnect();
  }

  /// A method to read the connected device's MAC address via [doozCustomServiceUuid]
  ///
  /// _(DooZ specific API)_
  Future<String?> getServiceMacId() async {
    String? macId;
    if (_hasExpectedService(doozCustomServiceUuid)) {
      final service = _discoveredServices.firstWhere((service) => service.serviceId == doozCustomServiceUuid);
      if (_hasExpectedCharacteristicUuid(service, doozCustomCharacteristicUuid)) {
        macId = await getMacId();
      }
    }
    return macId;
  }

  @override
  Future<DiscoveredService?> isRequiredServiceSupported(bool shouldCheckDoozCustomService) async {
    // In the case of a mesh node, the advertised service should be either 0x1827 or 0x1828
    _discoveredServices = await bleInstance.discoverServices(device!.id);
    _log('services $_discoveredServices');
    isProvisioningCompleted = false;
    if (_hasExpectedService(meshProxyUuid)) {
      isProvisioningCompleted = true;
      // check for meshProxy characs
      final service = _discoveredServices.firstWhere((service) => service.serviceId == meshProxyUuid);
      if (_hasExpectedCharacteristicUuid(service, meshProxyDataIn) &&
          _hasExpectedCharacteristicUuid(service, meshProxyDataOut)) {
        // if shouldCheckDoozCustomService is true, will also check for the existence of doozCustomServiceUuid
        // that has been introduced in firmwares v1.1.0 so we can get the mac address even on iOS devices
        if (shouldCheckDoozCustomService) {
          if (_hasExpectedService(doozCustomServiceUuid)) {
            final service = _discoveredServices.firstWhere((service) => service.serviceId == doozCustomServiceUuid);
            if (_hasExpectedCharacteristicUuid(service, doozCustomCharacteristicUuid)) {
              return service;
            }
          }
          throw const BleManagerException(
            BleManagerFailureCode.doozServiceNotFound,
            'plz update the firmware to v1.1.x',
          );
        } else {
          return service;
        }
      }
      return null;
    } else {
      if (_hasExpectedService(meshProvisioningUuid)) {
        final service = _discoveredServices.firstWhere((service) => service.serviceId == meshProvisioningUuid);
        if (_hasExpectedCharacteristicUuid(service, meshProvisioningDataIn) &&
            _hasExpectedCharacteristicUuid(service, meshProvisioningDataOut)) {
          return service;
        }
      }
      return null;
    }
  }

  @override
  Future<void> initGatt() async {
    // request highest MTU (only useful on Android)
    final negotiatedMtu = await bleInstance.requestMtu(deviceId: device!.id, mtu: mtuSizeMax);
    if (Platform.isAndroid) {
      mtuSize = negotiatedMtu - 3;
    } else if (Platform.isIOS) {
      mtuSize = negotiatedMtu;
    }
    // notify about negociated MTU size
    await callbacks!.sendMtuToMeshManagerApi(mtuSize);
    // subscribe to notifications from the proper BLE service (proxy/provisioning)
    DiscoveredService? discoveredService;
    if (isProvisioningCompleted) {
      discoveredService = _discoveredServices.firstWhere((service) => service.serviceId == meshProxyUuid);
      await _meshProxyDataOutSubscription?.cancel();
      _meshProxyDataOutSubscription =
          _getDataOutSubscription(_getQualifiedCharacteristic(meshProxyDataOut, discoveredService.serviceId));
    } else {
      discoveredService = _discoveredServices.firstWhere((service) => service.serviceId == meshProvisioningUuid);
      await _meshProvisioningDataOutSubscription?.cancel();
      _meshProvisioningDataOutSubscription =
          _getDataOutSubscription(_getQualifiedCharacteristic(meshProvisioningDataOut, discoveredService.serviceId));
    }
  }

  bool _hasExpectedService(Uuid serviceUuid) => _discoveredServices.any((service) => service.serviceId == serviceUuid);

  bool _hasExpectedCharacteristicUuid(DiscoveredService discoveredService, Uuid expectedCharacteristicId) =>
      discoveredService.characteristicIds.any((uuid) => uuid == expectedCharacteristicId);

  QualifiedCharacteristic _getQualifiedCharacteristic(Uuid characteristicId, Uuid serviceId) => QualifiedCharacteristic(
        characteristicId: characteristicId,
        serviceId: serviceId,
        deviceId: device!.id,
      );

  StreamSubscription<List<int>> _getDataOutSubscription(QualifiedCharacteristic qCharacteristic) =>
      bleInstance.subscribeToCharacteristic(qCharacteristic).where((data) => data.isNotEmpty == true).listen((data) {
        // KIPL 0.13.0+kipl1: callbacks may be null now (provisioning and the app release them); the DooZ
        // test `!(callbacks?.x.isClosed == true) && callbacks!.x` threw a null-check error in that case
        final cb = callbacks;
        if (cb != null && !cb.onDataReceivedController.isClosed && cb.onDataReceivedController.hasListener) {
          cb.onDataReceivedController.add(BleMeshManagerCallbacksDataReceived(device!, mtuSize, data));
        } else {
          if (!connectCompleter.isCompleted) {
            const msg = 'no callback ready to receive data event';
            _log(msg);
            connectCompleter.completeError(const BleManagerException(BleManagerFailureCode.callbacks, msg));
          }
        }
      }, onError: (e, s) {
        const msg = 'error in device data stream';
        _log('$msg : $e\n$s');
        final cb = callbacks;
        if (cb != null && !cb.onErrorController.isClosed && cb.onErrorController.hasListener) {
          cb.onErrorController.add(BleManagerCallbacksError(device, msg, e));
        }
        if (!connectCompleter.isCompleted) {
          // will notify for error as the connection could not be properly established
          connectCompleter.completeError(e);
        }
      });

  /// This method will send the given PDU.
  ///
  /// It may split the data in chunks based on the current [mtuSize]. A write that still fails after
  /// its retries is logged and skipped (the DooZ behaviour, kept for the plugin's own provisioning
  /// flow); [sendPduOrThrow] reports it instead.
  Future<void> sendPdu(final List<int> pdu) => _sendPdu(pdu, rethrowErrors: false);

  /// KIPL 0.13.0+kipl1 (Lumflux 1.1.0, fix_lumflux R4): [sendPdu] for the app's own PDU queue. A
  /// write that still fails after its retries throws, so the queue counts it and the link can react;
  /// the remaining chunks of that PDU are not written.
  Future<void> sendPduOrThrow(final List<int> pdu) => _sendPdu(pdu, rethrowErrors: true);

  Future<void> _sendPdu(final List<int> pdu, {required bool rethrowErrors}) async {
    final chunks = ((pdu.length / (mtuSize - 1)) + 1).floor();
    var srcOffset = 0;
    if (chunks > 1) {
      for (var i = 0; i < chunks; i++) {
        final length = math.min(pdu.length - srcOffset, mtuSize);
        final sublist = pdu.sublist(srcOffset, srcOffset + length);
        final segmentedBuffer = sublist;
        await _send(segmentedBuffer, rethrowErrors: rethrowErrors);
        srcOffset += length;
      }
    } else {
      await _send(pdu, rethrowErrors: rethrowErrors);
    }
  }

  // KIPL 0.13.0+kipl1 (fix_lumflux R4): the DooZ version swallowed every error here with
  // `catch (_) {}`, including a null-check error of `callbacks!` after a successful write once the
  // callbacks were released. A failed write is now logged (and rethrown for sendPduOrThrow), and the
  // "data sent" event is only added while the callbacks are there.
  Future<void> _send(final List<int> data, {required bool rethrowErrors}) async {
    if (data.isEmpty) {
      return;
    }
    final serviceUuid = isProvisioningCompleted ? meshProxyUuid : meshProvisioningUuid;
    final dataIn = isProvisioningCompleted ? meshProxyDataIn : meshProvisioningDataIn;
    try {
      await retry(
        () async {
          final service = _discoveredServices.firstWhere((service) => service.serviceId == serviceUuid);
          await bleInstance.writeCharacteristicWithoutResponse(_getQualifiedCharacteristic(dataIn, service.serviceId),
              value: data);
        },
        retryIf: (e) => e is PlatformException,
      );
    } catch (e) {
      _log('write of ${data.length} B failed: $e');
      if (rethrowErrors) rethrow;
      return;
    }
    final cb = callbacks;
    final d = device;
    if (cb != null && d != null && !cb.onDataSentController.isClosed) {
      cb.onDataSentController.add(BleMeshManagerCallbacksDataSent(d, mtuSize, data));
    }
  }

  /// A method to clear GATT cache (only useful in some cases in **Android**)
  ///
  /// KIPL 0.13.0+kipl3 (Lumflux Swift 1.2.1, review_lumflux B2): returns true when the cache was cleared.
  /// Android clears it only while the device is still connected; the DooZ version returned normally when it
  /// was not (a debug line only), so a caller that had disconnected first believed the cache was gone and a
  /// stale GATT table was never repaired. Not Android, or no device: false (nothing to clear). Any other error
  /// is rethrown, as before.
  Future<bool> refreshDeviceCache() async {
    if (!Platform.isAndroid) return false;
    final d = device;
    if (d == null) {
      _log('GATT cache not cleared: no device');
      return false;
    }
    return clearGattCacheOf(() => bleInstance.clearGattCache(d.id), _log);
  }
}

/// KIPL 0.13.0+kipl3 (review_lumflux B2): runs [clear] (FlutterReactiveBle.clearGattCache). True when it
/// worked; false when the device was not connected (reactive_ble refuses that: "Device is not connected"),
/// which is logged; any other error is rethrown.
@visibleForTesting
Future<bool> clearGattCacheOf(Future<void> Function() clear, void Function(String msg) log) async {
  try {
    await clear();
    return true;
  } on Exception catch (e) {
    if (e.toString().toLowerCase().contains('not connected')) {
      log('GATT cache not cleared: the device is not connected any more');
      return false;
    }
    rethrow;
  }
}
