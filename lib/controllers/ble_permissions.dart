// ble_permissions.dart - Lumflux Swift 1.1.0 (V0.6.0): the Bluetooth permissions a scan needs
// (design 4.9). Replaces checkAndAskPermissions of 1.0.0, which also asked for locationAlways and for
// the undeclared bluetoothAdvertise, so "all granted" was never true on some phones.
//
// Android 12+ (API 31+): BLUETOOTH_SCAN + BLUETOOTH_CONNECT ("Nearby devices"); the manifest declares
// SCAN with neverForLocation, so no location is needed.
// Android 10/11: ACCESS_FINE_LOCATION while in use, and the system Location switch must be on, or the
// OS returns no scan results.
// iOS: the Bluetooth permission (best effort; no iOS build in V0.6.0).
// An automatic connect after a refusal only reads the status (no dialog): resolveBlePermissions (R6).
// Lumflux Swift 1.2.1 (review_lumflux A3, A4): the texts for the Bluetooth status (bleStatusMessage: each
// status its own, not "Bluetooth is turned off" for all) and for a failed scan (bleScanErrorMessage: the
// RxAndroidBle reason codes, the scan-start throttle with its retry time).

import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';

/// The user said no; asking again is possible.
const String kPermissionDenied = 'denied';

/// The user said "don't ask again": only the app's system settings can grant it.
const String kPermissionBlocked = 'blocked';

/// Android 10/11: the permission is granted, but the Location switch is off.
const String kPermissionLocationOff = 'location_off';

/// BLE permissions (V0.6.0). Returns null when scanning may start, else 'denied' | 'blocked' |
/// 'location_off'.
Future<String?> ensureBlePermissions() async {
  try {
    if (Platform.isAndroid) {
      final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      if (sdk >= 31) {
        final st = await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
        if (st.values.every((s) => s.isGranted)) return null;
        return st.values.any((s) => s.isPermanentlyDenied) ? kPermissionBlocked : kPermissionDenied;
      }
      final loc = await Permission.locationWhenInUse.request();
      if (!loc.isGranted) return loc.isPermanentlyDenied ? kPermissionBlocked : kPermissionDenied;
      if (await Permission.locationWhenInUse.serviceStatus != ServiceStatus.enabled) return kPermissionLocationOff;
      return null;
    }
    if (Platform.isIOS) return (await Permission.bluetooth.request()).isGranted ? null : kPermissionDenied;
    return null;
  } catch (e) {
    debugPrint('[BLE] permission check failed: $e');
    return kPermissionDenied;
  }
}

/// What [ensureBlePermissions] would return, read without asking (`.status`, no dialog).
Future<String?> checkBlePermissions() async {
  try {
    if (Platform.isAndroid) {
      final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      if (sdk >= 31) {
        final st = [await Permission.bluetoothScan.status, await Permission.bluetoothConnect.status];
        if (st.every((s) => s.isGranted)) return null;
        return st.any((s) => s.isPermanentlyDenied) ? kPermissionBlocked : kPermissionDenied;
      }
      final loc = await Permission.locationWhenInUse.status;
      if (!loc.isGranted) return loc.isPermanentlyDenied ? kPermissionBlocked : kPermissionDenied;
      if (await Permission.locationWhenInUse.serviceStatus != ServiceStatus.enabled) return kPermissionLocationOff;
      return null;
    }
    if (Platform.isIOS) return (await Permission.bluetooth.status).isGranted ? null : kPermissionDenied;
    return null;
  } catch (e) {
    debugPrint('[BLE] permission status failed: $e');
    return kPermissionDenied;
  }
}

/// The permission check of a connect (fix_lumflux R6).
///
/// - A user action (Retry, Connect, Add board), or no problem known yet: [ask] - it may show the
///   system dialog.
/// - An automatic connect (the app came back to the foreground, Bluetooth came on, an import) after
///   a problem: only [check]. A permission dialog pauses and resumes the app, and the resume used to
///   ask again at once, so a "Deny" brought the dialog straight back (Android 10 and older until
///   "Don't ask again"). A permission granted meanwhile in the system settings is still noticed.
/// A 'blocked' problem stays 'blocked' when the status read only says 'denied' (Android cannot tell
/// "don't ask again" without asking).
Future<String?> resolveBlePermissions({
  required String? lastProblem,
  required bool userAction,
  Future<String?> Function() ask = ensureBlePermissions,
  Future<String?> Function() check = checkBlePermissions,
}) async {
  if (userAction || lastProblem == null) return ask();
  final now = await check();
  if (now == kPermissionDenied && lastProblem == kPermissionBlocked) return kPermissionBlocked;
  return now;
}

/// The text shown for a permission problem of [ensureBlePermissions].
String blePermissionMessage(String problem) {
  switch (problem) {
    case kPermissionBlocked:
      return 'Bluetooth access is switched off for Lumflux. Open the app settings and allow '
          '"Nearby devices" (Android 10/11: "Location").';
    case kPermissionLocationOff:
      return 'Android 10/11 needs Location switched on for Bluetooth scanning.';
    default:
      return 'Lumflux needs Bluetooth access ("Nearby devices"; Android 10/11: "Location") to find and '
          'control the panels.';
  }
}

/// 1.2.1 (review_lumflux A4): what the Bluetooth status means for scanning; null when it is ready. 1.1.0 showed
/// "Bluetooth is turned off" for every status but ready - also while the permission dialog was open
/// (unauthorized), at start-up (unknown) and with Location off on Android 10/11.
String? bleStatusMessage(BleStatus status) {
  switch (status) {
    case BleStatus.ready:
      return null;
    case BleStatus.poweredOff:
      return 'Bluetooth is turned off. Please turn on Bluetooth to scan.';
    case BleStatus.unauthorized:
      return 'Lumflux may not use Bluetooth yet: allow "Nearby devices" (Android 10/11: "Location") when '
          'Android asks, or in the app settings.';
    case BleStatus.locationServicesDisabled:
      return blePermissionMessage(kPermissionLocationOff);
    case BleStatus.unsupported:
      return 'This phone has no Bluetooth Low Energy - Lumflux cannot scan on it.';
    case BleStatus.unknown:
      return 'Bluetooth is starting - wait a moment.';
  }
}

/// RxAndroidBle 1.16.0 refuses the 6th scan start of an app within 30 s with BleScanException
/// UNDOCUMENTED_SCAN_THROTTLE, this code (review_lumflux A3).
const int kScanThrottleCode = 2147483646;

/// 1.2.1 (review_lumflux A2, A3): the text for a failed scan. flutter_reactive_ble passes RxAndroidBle's
/// BleScanException message on, `"<reason> (code N)[, suggested retry date is <date>]"`, inside its
/// `GenericFailure<ScanFailure>`; the reason codes are BleScanException's (0..9, 2147483646, 2147483647).
String bleScanErrorMessage(Object error) {
  final text = '$error';
  final code = int.tryParse(RegExp(r'\(code (\d+)\)').firstMatch(text)?.group(1) ?? '');
  if (code == kScanThrottleCode || text.contains('Undocumented scan throttle')) {
    final retry = RegExp(r'retry date is .*?(\d{1,2}:\d{2}:\d{2})').firstMatch(text)?.group(1);
    return 'Android refused the scan: an app may start at most 5 Bluetooth scans in 30 s, and Lumflux '
        'reached that limit${retry == null ? '' : ' (scanning is allowed again at $retry)'}. Wait 30 s, then '
        'scan again.';
  }
  switch (code) {
    case 0:
      return 'Bluetooth could not start the scan. Switch Bluetooth off and on, then scan again.';
    case 1:
      return 'Bluetooth is turned off. Please turn on Bluetooth, then scan again.';
    case 2:
      return 'Bluetooth is not available on this phone right now.';
    case 3:
      return blePermissionMessage(kPermissionDenied);
    case 4:
      return blePermissionMessage(kPermissionLocationOff);
    case 5:
      return 'Android still runs an earlier scan of Lumflux. Wait a few seconds, then scan again.';
    case 6:
    case 7:
    case 9:
      return 'The phone\'s Bluetooth refused the scan (reason $code). Switch Bluetooth off and on, then scan again.';
    case 8:
      return 'This phone\'s Bluetooth does not support this scan.';
  }
  return 'The Bluetooth scan failed: $error';
}
