// KIPL 0.13.0+kipl1 (Lumflux Swift 1.1.0, Touchmatik 2M V0.6.0, design 4.3 / decisions D3 and D4):
//  - `reconnectAndConfigure: false` returns right after Provisioning Complete (PB-GATT only); the app
//    then configures the node itself over its own proxy link. `true` keeps the DooZ flow (reconnect,
//    Composition Data Get, AppKey Add);
//  - one overall guard (`timeout`, default 90 s with the reconnect, 60 s without) that ends in
//    NrfMeshProvisioningException(timeout);
//  - the flow disposes only the callbacks it created, and cancelProvisioning only provisioning callbacks:
//    the app's proxy callbacks on the BleMeshManager singleton are never disposed or replaced by null;
//  - cancelProvisioning ends a running provisioning at once with NrfMeshProvisioningException(unknown,
//    'cancelled') instead of leaving it waiting for events that will not come.
// KIPL 0.13.0+kipl3 (Lumflux Swift 1.2.1, review_lumflux A7 / B6): a failed or cancelled run no longer disposes
// the BleScanner singleton; the clean-up after Provisioning Complete cannot turn a provisioned node into a
// failure.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:nordic_nrf_mesh/src/ble/ble_scanner.dart';

/// {@template provisioning_events}
/// A class that may be used to listen to provisioning progress.
///
/// When the provisioning method is running, if the caller passed a [ProvisioningEvent] instance, events will be streamed to notify about the current state.
/// {@endtemplate}
class ProvisioningEvent {
  /// A [Stream] that will contain the [DiscoveredDevice] when the main part of the provisioning is about to begin
  Stream<DiscoveredDevice> get onProvisioning => _provisioningController.stream;
  final _provisioningController = StreamController<DiscoveredDevice>();

  /// A [Stream] that will contain the [DiscoveredDevice] when the provisioning capabilities have been received
  Stream<DiscoveredDevice> get onProvisioningCapabilities => _provisioningCapabilitiesController.stream;
  final _provisioningCapabilitiesController = StreamController<DiscoveredDevice>();

  /// A [Stream] that will contain the [DiscoveredDevice] when the provisioning invite has been sent
  Stream<DiscoveredDevice> get onProvisioningInvitation => _provisioningInvitationController.stream;
  final _provisioningInvitationController = StreamController<DiscoveredDevice>();

  /// A [Stream] that will contain the [DiscoveredDevice] when provisioning is completed and we try to reconnect to the new node
  Stream<DiscoveredDevice> get onProvisioningReconnect => _provisioningReconnectController.stream;
  final _provisioningReconnectController = StreamController<DiscoveredDevice>();

  /// A [Stream] that will contain the [DiscoveredDevice] when the mesh composition data has been received
  Stream<DiscoveredDevice> get onConfigCompositionDataStatus => _onConfigCompositionDataStatusController.stream;
  final _onConfigCompositionDataStatusController = StreamController<DiscoveredDevice>();

  /// A [Stream] that will contain the [DiscoveredDevice] when the app key has been received by the new node
  Stream<DiscoveredDevice> get onConfigAppKeyStatus => _onConfigAppKeyStatusController.stream;
  final _onConfigAppKeyStatusController = StreamController<DiscoveredDevice>();

  /// A [Stream] that will contain a [BleManagerCallbacksError] (unexpected error that should be handled by plugin user)
  Stream<BleManagerCallbacksError> get onProvisioningGattError => _provisioningGattErrorController.stream;
  final _provisioningGattErrorController = StreamController<BleManagerCallbacksError>();

  /// Will clear used resources
  Future<void> dispose() => Future.wait([
        _provisioningController.close(),
        _provisioningCapabilitiesController.close(),
        _provisioningInvitationController.close(),
        _provisioningReconnectController.close(),
        _onConfigCompositionDataStatusController.close(),
        _onConfigAppKeyStatusController.close(),
        _provisioningGattErrorController.close(),
      ]);
}

// necessary subcriptions to handle the whole provisioning process
StreamSubscription? _onBleScannerError;
StreamSubscription? _onProvisioningCompletedSubscription;
StreamSubscription? _onProvisioningStateChangedSubscription;
StreamSubscription? _onProvisioningFailedSubscription;
StreamSubscription? _sendProvisioningPduSubscription;
StreamSubscription? _onConfigCompositionDataStatusSubscription;
StreamSubscription? _onConfigAppKeyStatusSubscription;
StreamSubscription? _onDeviceReadySubscription;
StreamSubscription? _onDataReceivedSubscription;
StreamSubscription? _onMeshPduCreatedSubscription;
StreamSubscription? _onGattErrorSubscription;
StreamSubscription? _onDataSentSubscription;

/// KIPL: the completer of the provisioning run in progress (null when none), so that
/// [cancelProvisioning] can end it at once.
Completer<ProvisionedMeshNode>? _activeCompleter;

/// KIPL: the error a running provisioning ends with when [cancelProvisioning] is called.
/// It is an [NrfMeshProvisioningException] (code unknown, message 'cancelled') for the caller.
class _ProvisioningCancelled extends NrfMeshProvisioningException {
  _ProvisioningCancelled() : super(ProvisioningFailureCode.unknown, 'cancelled');
}

/// KIPL: the overall guard of [provisioning] when the caller gives no timeout:
/// 90 s with the reconnect and configuration, 60 s for PB-GATT provisioning only.
@visibleForTesting
Duration defaultProvisioningTimeout(bool reconnectAndConfigure) =>
    reconnectAndConfigure ? const Duration(seconds: 90) : const Duration(seconds: 60);

/// {@macro provisioning}
Future<ProvisionedMeshNode> provisioning(MeshManagerApi meshManagerApi, BleMeshManager bleMeshManager,
    BleScanner bleScanner, DiscoveredDevice device, String serviceDataUuid,
    {ProvisioningEvent? events, bool reconnectAndConfigure = true, Duration? timeout}) async {
  if (Platform.isIOS || Platform.isAndroid) {
    return provisioningFlow(meshManagerApi, bleMeshManager, bleScanner, device, serviceDataUuid,
        events: events, reconnectAndConfigure: reconnectAndConfigure, timeout: timeout);
  } else {
    throw UnsupportedError('Platform ${Platform.operatingSystem} is not supported');
  }
}

/// {@macro provisioning}
///
/// The platform-independent part of [provisioning] (KIPL: reachable from host unit tests).
@visibleForTesting
Future<ProvisionedMeshNode> provisioningFlow(
  MeshManagerApi meshManagerApi,
  BleMeshManager bleMeshManager,
  BleScanner bleScanner,
  DiscoveredDevice deviceToProvision,
  String serviceDataUuid, {
  ProvisioningEvent? events,
  bool reconnectAndConfigure = true,
  Duration? timeout,
}) async {
  if (meshManagerApi.meshNetwork == null) {
    throw NrfMeshProvisioningException(ProvisioningFailureCode.meshConfiguration,
        'You need to load a meshNetwork before being able to provision a device');
  }
  final guard = timeout ?? defaultProvisioningTimeout(reconnectAndConfigure);
  // this completer will help providing a Future that corresponds to the process ending
  final completer = Completer<ProvisionedMeshNode>();
  // KIPL: an error that arrives after the run already ended (timeout, cancel) must not surface as an
  // unhandled async error
  completer.future.ignore();
  _activeCompleter = completer;
  // when this boll is false, it will notify errors via _onGattErrorSubscription
  var isHandlingConnectErrors = false;
  // the node that will be returned after the provisioning process ends
  late final ProvisionedMeshNode provisionedMeshNode;
  //'Undocumented scan throttle' error caught here
  _onBleScannerError = bleScanner.onScanErrorStream.listen((event) {
    _log('Scanner Error : ${event.error}');
  });
  // override callbacks so we can react to BLE events
  // (KIPL: the caller released its own callbacks before; only these are disposed at the end)
  final provisioningCallbacks = BleMeshManagerProvisioningCallbacks(meshManagerApi);
  bleMeshManager.callbacks = provisioningCallbacks;
  // define listeners to handle the provisioning process asynchronously
  _onProvisioningCompletedSubscription = meshManagerApi.onProvisioningCompleted.listen((event) async {
    if (!reconnectAndConfigure) {
      // KIPL (D3): PB-GATT provisioning only. The keys are in the node and the node is in the local
      // network; the caller connects to the proxy and configures the node itself.
      if (completer.isCompleted) return;
      final uuid = event.meshNode?.uuid;
      if (uuid == null) {
        completer.completeError(NrfMeshProvisioningException(
            ProvisioningFailureCode.provisioningCompleted, 'provisioning completed without a node'));
        return;
      }
      provisionedMeshNode = ProvisionedMeshNode(uuid);
      completer.complete(provisionedMeshNode);
      return;
    }
    // upon provisioning completion, we disconnect from the device,
    // scan to check whether it advertises the proper services,
    // and then reconnect to it
    try {
      await bleMeshManager.refreshDeviceCache();
      await bleMeshManager.disconnect();
      DiscoveredDevice? device;
      var scanTries = 0;
      while (device == null && scanTries < 6 && !completer.isCompleted) {
        scanTries++;
        _log('attempt #$scanTries to scan for ${deviceToProvision.id}');
        final scanResults = await bleScanner.provisionedNodesInRange(
          // increase in time between two scans reduces 'Undocumented scan throttle' error (on Android)
          timeoutDuration: const Duration(seconds: 5),
        );
        try {
          device = scanResults.firstWhere((device) => device.id == deviceToProvision.id);
        } on StateError catch (e) {
          _log('not found in scan results\n$e');
        }
        if (device != null) break;
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      if (device == null) {
        if (!completer.isCompleted) {
          completer.completeError(NrfMeshProvisioningException(ProvisioningFailureCode.notFound, 'Didn\'t find module'));
        }
        return;
      }
      if (events != null && !events._provisioningReconnectController.isClosed) {
        try {
          events._provisioningReconnectController.add(deviceToProvision);
        } catch (_) {}
      }
      try {
        _connectRetryCount = 0;
        isHandlingConnectErrors = true;
        await _connect(bleMeshManager, device);
        isHandlingConnectErrors = false;
        provisionedMeshNode = ProvisionedMeshNode(event.meshNode!.uuid);
      } catch (e) {
        const msg = 'Error in connection during provisioning process';
        _log('$msg $e');
        if (!completer.isCompleted) {
          completer.completeError(NrfMeshProvisioningException(ProvisioningFailureCode.reconnection, msg));
        }
      }
    } catch (e) {
      const msg = 'unexpected error during provisioning completed listener';
      _log('$msg $e');
      if (!completer.isCompleted) {
        completer.completeError(NrfMeshProvisioningException(ProvisioningFailureCode.provisioningCompleted, msg));
      }
    }
  });
  // If provisioning failed, stop process and notify caller by throwing an error
  _onProvisioningFailedSubscription = meshManagerApi.onProvisioningFailed.listen((event) async {
    if (!completer.isCompleted) {
      completer.completeError(NrfMeshProvisioningException(
          ProvisioningFailureCode.provisioningFailed, 'Failed to provision device ${deviceToProvision.id}'));
    }
  });
  // define what should be done when receiving some events from the native side
  _onProvisioningStateChangedSubscription = meshManagerApi.onProvisioningStateChanged.listen((event) async {
    if (event.state == 'PROVISIONING_CAPABILITIES') {
      if (events != null && !events._provisioningCapabilitiesController.isClosed) {
        try {
          events._provisioningCapabilitiesController.add(deviceToProvision);
        } catch (_) {}
      }
      final unprovisionedMeshNode =
          UnprovisionedMeshNode(event.meshNode!.uuid, event.meshNode!.provisionerPublicKeyXY!);
      final elementSize = await unprovisionedMeshNode.getNumberOfElements();
      if (elementSize == 0) {
        if (!completer.isCompleted) {
          completer.completeError(NrfMeshProvisioningException(
              ProvisioningFailureCode.nodeComposition, 'Provisioning is failed. Module does not have any elements.'));
        }
        return;
      }
      if (Platform.isAndroid) {
        var assigned = false;
        final meshnw = meshManagerApi.meshNetwork!;
        final maxAddress = await meshnw.highestAllocatableAddress;
        var unicast = await meshnw.nextAvailableUnicastAddress(elementSize);
        while (!assigned && unicast < maxAddress && unicast > 0) {
          try {
            await meshnw.assignUnicastAddress(unicast);
            assigned = true;
          } catch (e) {
            unicast += 1;
            _log('error, incrementing unicast to $unicast');
            _log('$e');
          }
        }
        _log('successfully assigned $unicast to node !');
      }
      if (events != null && !events._provisioningController.isClosed) {
        try {
          events._provisioningController.add(deviceToProvision);
        } catch (_) {}
      }
      await meshManagerApi.provisioning(unprovisionedMeshNode);
    } else if (event.state == 'PROVISIONING_INVITE') {
      if (!bleMeshManager.isProvisioningCompleted) {
        if (events != null && !events._provisioningInvitationController.isClosed) {
          try {
            events._provisioningInvitationController.add(deviceToProvision);
          } catch (_) {}
        }
      } else if (bleMeshManager.isProvisioningCompleted && reconnectAndConfigure) {
        final unicast = await provisionedMeshNode.unicastAddress;
        await meshManagerApi.sendConfigCompositionDataGet(unicast);
      }
    }
  });
  // when connected to device, need to identify it in order to start the provisioning process
  _onDeviceReadySubscription = provisioningCallbacks.onDeviceReady.listen((event) async {
    if (Platform.isIOS && bleMeshManager.isProvisioningCompleted) {
      // this case is here because the 'PROVISIONING_INVITE' is not on iOS native code (for now?)
      if (reconnectAndConfigure) {
        final unicast = await provisionedMeshNode.unicastAddress;
        await meshManagerApi.sendConfigCompositionDataGet(unicast);
      }
    } else {
      await meshManagerApi.identifyNode(serviceDataUuid);
    }
  });
  // handle sending PDUs
  _sendProvisioningPduSubscription = meshManagerApi.sendProvisioningPdu.listen((event) async {
    await bleMeshManager.sendPdu(event.pdu);
  });
  _onMeshPduCreatedSubscription = meshManagerApi.onMeshPduCreated.listen((event) async {
    await bleMeshManager.sendPdu(event);
  });
  if (Platform.isAndroid) {
    // on Android need to call Nordic Semiconductor's library to handle sent data parsing
    _onDataSentSubscription = provisioningCallbacks.onDataSent.listen((event) async {
      await meshManagerApi.handleWriteCallbacks(event.mtu, event.pdu);
    });
  }
  // handle received data parsing
  _onDataReceivedSubscription = provisioningCallbacks.onDataReceived.listen((event) async {
    await meshManagerApi.handleNotifications(event.mtu, event.pdu);
  });
  // will notify call and stop process in case of unexpected GATT error
  _onGattErrorSubscription = provisioningCallbacks.onError.listen((event) {
    _log('received error event : $event');
    if (!isHandlingConnectErrors) {
      // if not in a connection phase where auto retry are implemented, we should notify gatt errors
      if (events != null && !events._provisioningGattErrorController.isClosed) {
        try {
          events._provisioningGattErrorController.add(event);
        } catch (_) {}
      }
      if (!completer.isCompleted) {
        completer.completeError(
          NrfMeshProvisioningException(
            ProvisioningFailureCode.unexpectedGattError,
            'received a gatt error event outside connection phases',
          ),
        );
      }
    }
  });
  // when we received the mesh composition data from the newly provisioned node, we should bind to the network using ConfigAppKey msg
  _onConfigCompositionDataStatusSubscription = meshManagerApi.onConfigCompositionDataStatus.listen((event) async {
    if (!reconnectAndConfigure) return; // KIPL: the app configures the node itself
    if (events != null && !events._onConfigCompositionDataStatusController.isClosed) {
      try {
        events._onConfigCompositionDataStatusController.add(deviceToProvision);
      } catch (_) {}
    }
    await meshManagerApi.sendConfigAppKeyAdd(await provisionedMeshNode.unicastAddress);
  });
  // when ConfigAppKey has been received, the provisioning is successful !
  _onConfigAppKeyStatusSubscription = meshManagerApi.onConfigAppKeyStatus.listen((event) async {
    if (!reconnectAndConfigure) return; // KIPL: the app configures the node itself
    if (events != null && !events._onConfigAppKeyStatusController.isClosed) {
      try {
        events._onConfigAppKeyStatusController.add(deviceToProvision);
      } catch (_) {}
    }
    if (!completer.isCompleted) {
      completer.complete(provisionedMeshNode);
    }
  });
  try {
    // disconnect from device if any
    await bleMeshManager.refreshDeviceCache();
    await bleMeshManager.disconnect();
    // auto retry connect to the target device
    _connectRetryCount = 0;
    isHandlingConnectErrors = true;
    await _connect(bleMeshManager, deviceToProvision);
    isHandlingConnectErrors = false;
    // wait for listeners to do their job (KIPL: within the overall guard)
    final node = await completer.future.timeout(guard,
        onTimeout: () => throw NrfMeshProvisioningException(
            ProvisioningFailureCode.timeout, 'provisioning did not complete within ${guard.inMilliseconds} ms'));
    // cleanup resources
    // KIPL 0.13.0+kipl3 (Lumflux Swift 1.2.1, review_lumflux B6): the node is in the network now. A clean-up
    // step that throws (refreshDeviceCache rethrows anything but "not connected") made the caught error a
    // "Provisioning failed" for a provisioned node; each step is tried on its own and only logged.
    await _afterCompleteStep('cleanProvisioningData', meshManagerApi.cleanProvisioningData);
    // still connected: this clears the provisioning-time GATT table (0x1827) before the proxy connect
    await _afterCompleteStep('refreshDeviceCache', bleMeshManager.refreshDeviceCache);
    await _afterCompleteStep('disconnect', bleMeshManager.disconnect);
    _log('provisioning success !');
    return node;
  } catch (e) {
    _log('caught error during provisioning... $e');
    // need to clean up data/resources and properly cancel the provisioning process
    // (KIPL: after cancelProvisioning that call does the clean-up itself)
    if (e is! _ProvisioningCancelled) {
      await _cancelProvisioningResources(meshManagerApi, bleScanner, bleMeshManager);
    }
    // depending on the error, always try to throw a NrfMeshProvisioningException to ease downstream error handling
    if (e is NrfMeshProvisioningException) {
      rethrow;
    } else if (e is GenericFailure || e is BleManagerException || e is TimeoutException) {
      String? message;
      if (e is GenericFailure) {
        message = e.message;
      } else if (e is BleManagerException) {
        message = e.message;
      } else if (e is TimeoutException) {
        message = e.message;
      }
      throw NrfMeshProvisioningException(ProvisioningFailureCode.initialConnection, message);
    } else {
      // unknown error that should be diagnosed (please file an issue)
      throw NrfMeshProvisioningException(ProvisioningFailureCode.unknown, '$e');
    }
  } finally {
    if (identical(_activeCompleter, completer)) {
      _cancelProvisioningCallbackSubscription(bleMeshManager, own: provisioningCallbacks);
      _activeCompleter = null;
    } else {
      // KIPL: a newer provisioning run owns the shared subscriptions now; release only our callbacks
      _releaseProvisioningCallbacks(bleMeshManager, provisioningCallbacks);
    }
  }
}

/// KIPL 0.13.0+kipl3 (review_lumflux B6): one clean-up step after Provisioning Complete; an error is logged,
/// never thrown (the provisioning itself succeeded).
Future<void> _afterCompleteStep(String what, Future<Object?> Function() step) async {
  try {
    await step();
  } catch (e) {
    _log('$what after provisioning failed (the node is provisioned): $e');
  }
}

late int _connectRetryCount;

/// A method to handle the connections.
/// It may auto retry depending on the failures that could occur.
Future<void> _connect(BleMeshManager bleMeshManager, DiscoveredDevice deviceToConnect) async {
  _connectRetryCount++;
  await bleMeshManager
      .connect(deviceToConnect, connectionTimeout: const Duration(seconds: 10))
      .catchError((e) async => await _onConnectError(e, bleMeshManager, deviceToConnect));
}

/// The method that implements the error handling for BLE connection.
///
/// Some errors can be overcome by a simple retry,
/// others are considered unhandled and this method will rethrow them.
Future<void> _onConnectError(Object e, BleMeshManager bleMeshManager, DiscoveredDevice deviceToConnect) async {
  _log('caught error during connect $e');
  if (e is GenericFailure) {
    if (_connectRetryCount < 3 &&
        e.code == ConnectionError.failedToConnect &&
        e.message.contains('status') &&
        e.message.contains('133')) {
      _log('will retry to connect after $_connectRetryCount tries');
      await Future.delayed(const Duration(milliseconds: 500));
      await _connect(bleMeshManager, deviceToConnect);
    } else {
      _log(_connectRetryCount >= 3
          ? 'connect to ${deviceToConnect.id} failed after $_connectRetryCount tries'
          : 'unhandled GenericFailure $e');
      throw e;
    }
  } else if (e is BleManagerException) {
    if (_connectRetryCount < 3 &&
        e.code != BleManagerFailureCode.callbacks &&
        e.code != BleManagerFailureCode.proxyWhitelist &&
        e.code != BleManagerFailureCode.doozServiceNotFound) {
      _log('will retry to connect after $_connectRetryCount tries');
      await Future.delayed(const Duration(milliseconds: 500));
      await _connect(bleMeshManager, deviceToConnect);
    } else {
      _log(_connectRetryCount >= 3
          ? 'connect to ${deviceToConnect.id} failed after $_connectRetryCount tries'
          : 'unhandled BleManagerException $e');
      throw e;
    }
  } else if (e is TimeoutException) {
    if (_connectRetryCount < 2) {
      _log('timeout ! will retry to connect after $_connectRetryCount tries');
      await _connect(bleMeshManager, deviceToConnect);
    } else {
      _log('connect to ${deviceToConnect.id} failed after $_connectRetryCount tries');
      throw e;
    }
  } else if (e is Exception && e.toString().contains('GenericFailure<CharacteristicValueUpdateError>')) {
    if (_connectRetryCount < 3) {
      _log('will retry to connect after $_connectRetryCount tries');
      await Future.delayed(const Duration(milliseconds: 500));
      await _connect(bleMeshManager, deviceToConnect);
    } else {
      _log('connect to ${deviceToConnect.id} failed after $_connectRetryCount tries');
      throw e;
    }
  } else {
    _log('unhandled error $e');
    throw e;
  }
}

/// Will clear stream subscriptions used for the provisioning process.
///
/// KIPL: and dispose provisioning callbacks only: [own] (the ones a provisioning run created) or, without
/// it, whatever [BleMeshManager.callbacks] holds if it is a [BleMeshManagerProvisioningCallbacks].
/// The DooZ code disposed any callbacks, which could be the app's proxy callbacks.
void _cancelProvisioningCallbackSubscription(BleMeshManager bleMeshManager,
    {BleMeshManagerProvisioningCallbacks? own}) {
  _onProvisioningCompletedSubscription?.cancel();
  _onProvisioningCompletedSubscription = null;
  _onProvisioningStateChangedSubscription?.cancel();
  _onProvisioningStateChangedSubscription = null;
  _onProvisioningFailedSubscription?.cancel();
  _onProvisioningFailedSubscription = null;
  _sendProvisioningPduSubscription?.cancel();
  _sendProvisioningPduSubscription = null;
  _onConfigCompositionDataStatusSubscription?.cancel();
  _onConfigCompositionDataStatusSubscription = null;
  _onConfigAppKeyStatusSubscription?.cancel();
  _onConfigAppKeyStatusSubscription = null;
  _onDeviceReadySubscription?.cancel();
  _onDeviceReadySubscription = null;
  _onDataReceivedSubscription?.cancel();
  _onDataReceivedSubscription = null;
  _onMeshPduCreatedSubscription?.cancel();
  _onMeshPduCreatedSubscription = null;
  _onGattErrorSubscription?.cancel();
  _onGattErrorSubscription = null;
  _onBleScannerError?.cancel();
  _onBleScannerError = null;
  _onDataSentSubscription?.cancel();
  _onDataSentSubscription = null;
  final current = bleMeshManager.callbacks;
  final mine = own ?? (current is BleMeshManagerProvisioningCallbacks ? current : null);
  if (mine != null) _releaseProvisioningCallbacks(bleMeshManager, mine);
}

/// KIPL: disposes [mine] and clears [BleMeshManager.callbacks] only while it still holds [mine].
void _releaseProvisioningCallbacks(BleMeshManager bleMeshManager, BleMeshManagerProvisioningCallbacks mine) {
  if (identical(bleMeshManager.callbacks, mine)) bleMeshManager.callbacks = null;
  unawaited(mine.dispose());
}

/// {@macro cancel_provisioning}
Future<bool> cancelProvisioning(
    MeshManagerApi meshManagerApi, BleScanner bleScanner, BleMeshManager bleMeshManager) async {
  if (Platform.isIOS || Platform.isAndroid) {
    return cancelProvisioningFlow(meshManagerApi, bleScanner, bleMeshManager);
  } else {
    throw UnsupportedError('Platform ${Platform.operatingSystem} is not supported');
  }
}

/// {@macro cancel_provisioning}
///
/// The platform-independent part of [cancelProvisioning] (KIPL: reachable from host unit tests).
@visibleForTesting
Future<bool> cancelProvisioningFlow(
    MeshManagerApi meshManagerApi, BleScanner bleScanner, BleMeshManager bleMeshManager) async {
  _log('should cancel provisioning');
  // KIPL: end a running provisioning now; it leaves the clean-up below to this call
  final active = _activeCompleter;
  if (active != null && !active.isCompleted) {
    active.completeError(_ProvisioningCancelled());
  }
  return _cancelProvisioningResources(meshManagerApi, bleScanner, bleMeshManager);
}

/// The DooZ clean-up of a cancelled or failed provisioning: forget a half-added node, clear the native
/// provisioning data, disconnect and release the provisioning subscriptions and callbacks.
Future<bool> _cancelProvisioningResources(
    MeshManagerApi meshManagerApi, BleScanner bleScanner, BleMeshManager bleMeshManager) async {
  // try to dispose any resources used by provisioning process
  try {
    // KIPL 0.13.0+kipl3 (review_lumflux A7): no bleScanner.dispose() here any more. BleScanner is a singleton;
    // dispose() closed its scan error stream for the rest of the app's life after the first failed or
    // cancelled provisioning. The run's own listener (_onBleScannerError) is cancelled below.
    final cachedProvisionedMeshNodeUuid = await meshManagerApi.cachedProvisionedMeshNodeUuid();
    if (bleMeshManager.isProvisioningCompleted && cachedProvisionedMeshNodeUuid != null) {
      // a node has been added to the network, but we want to cancel

      // get the unwanted node
      final nodes = await meshManagerApi.meshNetwork!.nodes;
      ProvisionedMeshNode? nodeToDelete;
      try {
        nodeToDelete = nodes.firstWhere((element) => element.uuid == cachedProvisionedMeshNodeUuid);
      } on StateError catch (e) {
        _log('node not found in network\n$e');
      }
      // if found, try first to send a ConfigNodeReset
      if (nodeToDelete != null) {
        final status = await meshManagerApi.deprovision(nodeToDelete);
        if (status.success == false) {
          // manually delete node from network (WARNING: the device may still be in provisioned state)
          await meshManagerApi.meshNetwork!.deleteNode(cachedProvisionedMeshNodeUuid);
        }
      }
    }
    // remove any data in native side
    await meshManagerApi.cleanProvisioningData();
    // disconnect
    await bleMeshManager.refreshDeviceCache();
    await bleMeshManager.disconnect();
    _cancelProvisioningCallbackSubscription(bleMeshManager);
    return true;
  } catch (e) {
    _log('ERROR - $e');
    // KIPL: still release the provisioning subscriptions and callbacks
    _cancelProvisioningCallbackSubscription(bleMeshManager);
    return false;
  }
}

/// {@template prov_ble_manager}
/// A minimal implementation of [BleMeshManagerCallbacks]
/// {@endtemplate}
class BleMeshManagerProvisioningCallbacks extends BleMeshManagerCallbacks {
  final MeshManagerApi meshManagerApi;

  /// {@macro prov_ble_manager}
  BleMeshManagerProvisioningCallbacks(this.meshManagerApi);

  @override
  Future<void> sendMtuToMeshManagerApi(int mtu) => meshManagerApi.setMtu(mtu);
}

void _log(String msg) => debugPrint('[NordicNrfMesh] $msg');
