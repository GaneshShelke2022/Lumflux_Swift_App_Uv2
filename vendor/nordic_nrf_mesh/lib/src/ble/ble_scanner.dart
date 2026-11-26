import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:nordic_nrf_mesh/src/constants.dart';

import 'ble_manager.dart'; // for mesh guid constants

/// {@template ble_scanner_error}
/// A data class used to hold some data when an ble scan error occur
/// {@endtemplate}
class BleScannerError {
  final String message;
  final Object error;

  /// {@macro ble_scanner_error}
  const BleScannerError(this.message, this.error);
}

/// {@template ble_scanner}
/// This singleton is used to wrap the Bluetooth scanning features of [FlutterReactiveBle].
/// {@endtemplate}
class BleScanner {
  static final BleScanner _instance = BleScanner._();

  BleScanner._();

  /// {@macro ble_scanner}
  factory BleScanner() => _instance;

  /// The entry point for BLE library
  final FlutterReactiveBle _flutterReactiveBle = FlutterReactiveBle();

  /// {@macro ble_status_stream}
  Stream<BleStatus> get bleStatusStream => _flutterReactiveBle.statusStream;

  /// {@macro ble_status}
  BleStatus get bleStatus => _flutterReactiveBle.status;

  /// A [Stream] providing any [BleScannerError] that could occur when using (un)provisionedNodesInRange methods
  Stream<BleScannerError> get onScanErrorStream => _onScanErrorController.stream;
  late final StreamController<BleScannerError> _onScanErrorController = StreamController<BleScannerError>.broadcast();

  /// Used to close the [onScanErrorStream]
  ///
  /// KIPL 0.13.0+kipl3 (review_lumflux A7): this is a singleton, so after this call [onScanErrorStream] stays
  /// closed for the rest of the app's life. The provisioning clean-up no longer calls it.
  void dispose() {
    _onScanErrorController.close();
  }

  /// Will begin a ble scan with the given parameters or defaults and wait for [timeoutDuration].
  ///
  /// Returns a List of [ScanResult] that may be empty if no device is in range.
  ///
  /// Throws an [UnsupportedError] if the current OS is not supported.
  Future<List<DiscoveredDevice>> _scanWithParamsAsFuture({
    ScanMode scanMode = ScanMode.lowLatency,
    List<Uuid> withServices = const [],
    Duration timeoutDuration = kDefaultScanDuration,
  }) async {
    if (Platform.isIOS || Platform.isAndroid) {
      final scanResults = <DiscoveredDevice>[];
      final streamSub = _flutterReactiveBle
          .scanForDevices(
        withServices: withServices,
        scanMode: scanMode,
      )
          .listen((device) => scanResults.add(device), onError: (onError) {
        if (!_onScanErrorController.isClosed && _onScanErrorController.hasListener) {
          _onScanErrorController.add(BleScannerError('Scanner Error', onError));
        }
      });
      await Future.delayed(timeoutDuration, () => streamSub.cancel());
      return scanResults;
    } else {
      throw UnsupportedError('Platform ${Platform.operatingSystem} is not supported');
    }
  }

  /// Will begin a ble scan with the given parameters or defaults.
  ///
  /// Returns a [Stream] of [DiscoveredDevice].
  ///
  /// To stop the scan, make sure to cancel any subscription to this [Stream].
  ///
  /// Throws an [UnsupportedError] if the current OS is not supported.
  Stream<DiscoveredDevice> _scanWithParamsAsStream({
    ScanMode scanMode = ScanMode.lowLatency,
    List<Uuid> withServices = const [],
  }) {
    if (Platform.isIOS || Platform.isAndroid) {
      if (!Platform.isAndroid) {
        return _flutterReactiveBle.scanForDevices(withServices: withServices, scanMode: scanMode);
      }
      return _spacer.spaced(() => _flutterReactiveBle.scanForDevices(withServices: withServices, scanMode: scanMode));
    } else {
      throw UnsupportedError('Platform ${Platform.operatingSystem} is not supported');
    }
  }

  // KIPL 0.13.0+kipl3: every scan start of the app is spaced (ScanStartSpacer, below)
  final ScanStartSpacer _spacer = ScanStartSpacer();

  /// Told when a scan start had to wait (the app may show "waiting N s").
  set onScanDelayed(void Function(Duration wait)? f) => _spacer.onDelayed = f;

  /// [start] subscribed once the spacing allows it (ScanStartSpacer.spaced).
  Stream<DiscoveredDevice> spacedScan(Stream<DiscoveredDevice> Function() start) => _spacer.spaced(start);

  /// {@macro get_specific_node}
  Future<DiscoveredDevice?> searchForSpecificNode(
    String deviceNameOrId,
    Duration scanTimeout,
    bool forProxy,
  ) async {
    DiscoveredDevice? result;
    try {
      result = await _scanWithParamsAsStream(
        withServices: [forProxy ? meshProxyUuid : meshProvisioningUuid],
      ).firstWhere((s) => s.name == deviceNameOrId || s.id == deviceNameOrId).timeout(scanTimeout);
    } on StateError catch (e) {
      debugPrint('[NordicNrfMesh] no device found with given deviceNameOrId : $deviceNameOrId\n$e');
    } on TimeoutException catch (e) {
      debugPrint('[NordicNrfMesh] no device found with given deviceNameOrId : $deviceNameOrId\n$e');
    }
    return result;
  }

  /// {@macro get_unprovisioned}
  Future<List<DiscoveredDevice>> unprovisionedNodesInRange({
    Duration timeoutDuration = kDefaultScanDuration,
  }) =>
      _scanWithParamsAsFuture(
        withServices: [meshProvisioningUuid],
        timeoutDuration: timeoutDuration,
      );

  /// {@macro scan_unprovisioned}
  Stream<DiscoveredDevice> scanForUnprovisionedNodes() => _scanWithParamsAsStream(withServices: [meshProvisioningUuid]);

  /// {@macro get_provisioned}
  Future<List<DiscoveredDevice>> provisionedNodesInRange({
    Duration timeoutDuration = kDefaultScanDuration,
  }) =>
      _scanWithParamsAsFuture(
        withServices: [meshProxyUuid],
        timeoutDuration: timeoutDuration,
      );

  /// {@macro scan_provisioned}
  Stream<DiscoveredDevice> scanForProxy() => _scanWithParamsAsStream(withServices: [meshProxyUuid]);

  /// {@macro custom_scan}
  Stream<DiscoveredDevice> scanWithServices(List<Uuid> services) => _scanWithParamsAsStream(withServices: services);
}

// ---- KIPL 0.13.0+kipl3 (Lumflux Swift 1.2.1, 18-Oct-2026): scan-start spacing --------------------------------
// RxAndroidBle 1.16.0 (the Android side of flutter_reactive_ble) counts the app's scan starts itself
// (ScanPreconditionsVerifierApi24: 5 starts per 30 s) and refuses the 6th start within 30 s AT ONCE with
// BleScanException UNDOCUMENTED_SCAN_THROTTLE (code 2147483646, "Undocumented scan throttle (code 2147483646),
// suggested retry date is ..."); flutter_reactive_ble passes it on as a scan error, so the scan stream ends with
// that error (review_lumflux A3). Without RxAndroidBle, Android 7+ would let such a scan run and deliver nothing
// ("App is scanning too frequently" in the system log only). Every scan of the app (new boards, proxies, the
// re-add and left-the-mesh checks) goes through BleScanner, so the starts are spaced: at most [maxStarts] in
// any [window]; a later one starts when the window allows it, and [onDelayed] tells the app how long it waits
// (NordicNrfMesh.onScanDelayed). A cancel before that starts nothing. The app still turns the throttle error
// into a readable text, for a start this spacing did not see (the plugin's DooZ scans, another app).
class ScanStartSpacer {
  ScanStartSpacer({this.maxStarts = 4, this.window = const Duration(seconds: 30), DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  /// Starts allowed in [window] (RxAndroidBle allows 5; one is kept in reserve).
  final int maxStarts;
  final Duration window;
  final DateTime Function() _clock;
  final List<DateTime> _starts = [];

  /// Told when a start had to wait.
  void Function(Duration wait)? onDelayed;

  /// How long a start at [now] must wait (zero = at once).
  Duration delayAt(DateTime now) {
    _starts.removeWhere((t) => now.difference(t) >= window);
    if (_starts.length < maxStarts) return Duration.zero;
    return window - now.difference(_starts.first) + const Duration(milliseconds: 250);
  }

  /// [start] subscribed once the spacing allows it.
  Stream<T> spaced<T>(Stream<T> Function() start) {
    StreamSubscription<T>? sub;
    Timer? timer;
    var cancelled = false;
    late final StreamController<T> out;
    void begin() {
      if (cancelled) return;
      _starts.add(_clock());
      sub = start().listen(out.add, onError: out.addError, onDone: () {
        if (!out.isClosed) out.close();
      });
    }

    out = StreamController<T>(
      onListen: () {
        final wait = delayAt(_clock());
        if (wait == Duration.zero) {
          begin();
        } else {
          debugPrint('[BLE] scan start waits ${wait.inMilliseconds} ms (RxAndroidBle: at most 5 scan starts in 30 s)');
          onDelayed?.call(wait);
          timer = Timer(wait, begin);
        }
      },
      onCancel: () async {
        cancelled = true;
        timer?.cancel();
        await sub?.cancel();
      },
    );
    return out.stream;
  }
}
