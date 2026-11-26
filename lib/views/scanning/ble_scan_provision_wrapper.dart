// ble_scan_provision_wrapper.dart - Lumflux Swift 1.2.1: the scan-and-provision screen's link
// to the MeshController: permissions (design 4.9), the scan for new boards, provisioning (4.5).
// 1.2.1 (review_lumflux A1, A2): startScan no longer asks for the permissions itself before the controller does.
// That first dialog paused and resumed the app BEFORE the scan held the proxy link, so the resume started a
// proxy scan (and a second permission request); the controller now asks once, under the hold, and its
// scanProblem (shown by ScanStatusPanel) carries the reason.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../controllers/mesh_controller.dart';

/// Thin integration wrapper on top of MeshController.
class BleScanProvisionWrapper {
  final MeshController controller;
  final String targetRoomId;

  final void Function(String id, String name, DiscoveredDevice device)? onDeviceFound;
  final void Function(String message, {bool isError})? onStatusMessage;
  final void Function(bool isScanning)? onScanStateChanged;

  final Set<String> _notifiedDeviceIds = {};
  VoidCallback? _meshListener;

  BleScanProvisionWrapper({
    required this.controller,
    required this.targetRoomId,
    this.onDeviceFound,
    this.onStatusMessage,
    this.onScanStateChanged,
  }) {
    _meshListener = () {
      for (final device in controller.unprovisionedDevices.values) {
        if (_notifiedDeviceIds.add(device.id)) {
          onDeviceFound?.call(device.id, displayNameOf(device), device);
        }
      }
      onScanStateChanged?.call(controller.isScanningUnprovisioned);
    };
    controller.addListener(_meshListener!);
  }

  static String displayNameOf(DiscoveredDevice device) => device.name.isNotEmpty
      ? device.name
      : 'TMNode-${device.id.substring(device.id.length > 4 ? device.id.length - 4 : 0)}';

  bool get isScanning => controller.isScanningUnprovisioned;
  bool get isProvisioning => controller.isProvisioning;
  bool get isBluetoothReady => controller.bleReady;

  /// The last permission problem ('denied' | 'blocked' | 'location_off'), or null.
  String? permissionProblem;

  /// Bluetooth permissions (design 4.9). False when scanning cannot start; the reason is in
  /// [permissionProblem] and was passed to [onStatusMessage].
  Future<bool> checkPermissions() async {
    permissionProblem = await ensureBlePermissions();
    final problem = permissionProblem;
    if (problem != null) {
      onStatusMessage?.call(blePermissionMessage(problem), isError: true);
      return false;
    }
    return true;
  }

  bool checkBluetoothEnabled() => controller.bleReady;

  /// Opens the app's system settings ('blocked' permissions).
  Future<void> openSettings() async {
    await openAppSettings();
  }

  /// Starts the scan for new boards. The controller checks the network, the permissions and Bluetooth (in that
  /// order, holding the proxy link's scans from the start); why it could not run is its scanProblem.
  Future<void> startScan() async {
    controller.activeRoomIdForProvisioning = targetRoomId;
    _notifiedDeviceIds.clear();
    await controller.startUnprovisionedScan();
    permissionProblem = controller.permissionProblem;
  }

  Future<void> stopScan() async {
    await controller.stopUnprovisionedScan();
  }

  /// Provisions [device] into the target room and configures it (design 4.5).
  Future<ProvisionResult> provisionDevice(DiscoveredDevice device) async {
    controller.activeRoomIdForProvisioning = targetRoomId;
    return controller.provision(device, roomId: targetRoomId);
  }

  /// Back to the Home screen (it shows the board's room).
  void goToFavoriteRoom(BuildContext context) {
    if (Navigator.canPop(context)) Navigator.pop(context, true);
  }

  void dispose() {
    if (_meshListener != null) {
      controller.removeListener(_meshListener!);
      _meshListener = null;
    }
    _notifiedDeviceIds.clear();
    unawaited(controller.stopUnprovisionedScan());
  }
}
