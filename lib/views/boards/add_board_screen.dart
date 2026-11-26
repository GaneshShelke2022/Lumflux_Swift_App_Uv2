// add_board_screen.dart - Lumflux Swift 1.2.1: add a board to a room. V0.6.0: provisioning
// then setup (design 4.5) with a Cancel button; "provisioned, setup not finished" is not a failure.
// 1.2.1: ScanStatusPanel (as on the radar screen) says why a scan could not run, what was heard and why a
// board of ours cannot be added; it replaces the permission and "Scanning BLE Mesh" cards. Leaving the screen
// stops its scan (review_lumflux A6).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../theme/ble_scanning_styles.dart';
import '../../widgets/feedback_modal.dart';
import '../../widgets/message_card.dart';
import '../components/icon_badge.dart';
import '../scanning/scan_status_panel.dart';

class AddBoardScreen extends StatefulWidget {
  final String roomId;
  const AddBoardScreen({super.key, required this.roomId});

  @override
  State<AddBoardScreen> createState() => _AddBoardScreenState();
}

class _AddBoardScreenState extends State<AddBoardScreen> {
  /// Kept for dispose (the context may not be used there).
  MeshController? _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = context.read<MeshController>();
      _controller = c;
      c.activeRoomIdForProvisioning = widget.roomId;
      c.startUnprovisionedScan();
    });
  }

  @override
  void dispose() {
    // 1.2.1 (review_lumflux A6): leaving the screen ends its scan (it ran on for up to 45 s, held the proxy link
    // off and cost a scan start against the 5-in-30-s limit)
    unawaited(_controller?.stopUnprovisionedScan());
    super.dispose();
  }

  void _onProvision(DiscoveredDevice device) async {
    final c = context.read<MeshController>();
    c.activeRoomIdForProvisioning = widget.roomId;

    // V0.6.0 (design 4.5): provisioned but not fully set up is not a failure
    final result = await c.provision(device, roomId: widget.roomId);

    if (!mounted) return;
    if (result != ProvisionResult.failed) {
      await showFeedbackModal(
        context,
        variant: result == ProvisionResult.ok ? FeedbackVariant.success : FeedbackVariant.warning,
        heading: 'Provisioned!',
        message: result == ProvisionResult.ok ? 'Node provisioned successfully into room.' : c.provisioningStatusText,
        primaryButtonText: 'View Room',
        headingStyle: BleScanningTypography.subtitleStyle,
        messageStyle: BleScanningTypography.secondaryStyle.copyWith(
          color: BleScanningTypography.secondaryColor,
          fontSize: 15,
        ),
        primaryButtonStyle: BleScanningTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      );
      // Automatically navigate back into the room detail page
      if (mounted) {
        Navigator.pop(context);
      }
    } else {
      await showFeedbackModal(
        context,
        variant: FeedbackVariant.error,
        heading: 'Provisioning Failed',
        message: c.provisioningStatusText.isNotEmpty
            ? c.provisioningStatusText
            : 'Failed to provision node. Please verify device is powered on and try again.',
        primaryButtonText: 'Close',
        secondaryButtonText: 'Retry',
        onSecondaryPressed: () => _onProvision(device),
        headingStyle: BleScanningTypography.subtitleStyle,
        messageStyle: BleScanningTypography.secondaryStyle.copyWith(
          color: BleScanningTypography.secondaryColor,
          fontSize: 15,
        ),
        primaryButtonStyle: BleScanningTypography.labelStyle.copyWith(color: AppColors.pureWhite),
        secondaryButtonStyle: BleScanningTypography.labelStyle.copyWith(color: AppColors.actionOrange),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final devices = c.unprovisionedDevices.values.toList();
    final mediaQuery = MediaQuery.of(context);

    return Theme(
      data: BleScanningTypography.createScopedTheme(context),
      child: MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: BleScanningTypography.maxTextScaleFactor),
        ),
        child: Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            backgroundColor: AppColors.comfortCream,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: AppColors.deepCharcoal),
              onPressed: () => Navigator.pop(context),
            ),
            title: const Text(
              'Add Board',
              style: BleScanningTypography.titleStyle,
            ),
            actions: [
              IconButton(
                icon: Icon(
                  Icons.refresh,
                  color: c.isScanningUnprovisioned ? AppColors.actionOrange : AppColors.deepCharcoal,
                ),
                onPressed: c.isScanningUnprovisioned ? null : c.startUnprovisionedScan,
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (!c.isProvisioning)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.4),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: ScanStatusPanel(
                        controller: c,
                        onScan: c.startUnprovisionedScan,
                        statusStyle: BleScanningTypography.captionStyle.copyWith(
                          color: BleScanningTypography.secondaryColor,
                        ),
                        messageTitleStyle: BleScanningTypography.bodyStyle,
                        messageBodyStyle: BleScanningTypography.captionStyle.copyWith(
                          color: BleScanningTypography.secondaryColor,
                        ),
                        messageActionStyle: BleScanningTypography.labelStyle,
                      ),
                    ),
                  ),

                if (c.isProvisioning)
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: AppMessageCard(
                          variant: AppMessageVariant.loading,
                          title: 'Provisioning Board...',
                          message: c.provisioningStatusText.isNotEmpty
                              ? c.provisioningStatusText
                              : 'Exchange network credentials and binding elements...',
                          actionLabel: 'Cancel',
                          onAction: c.cancelProvisioning,
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          titleStyle: BleScanningTypography.titleStyle,
                          messageStyle: BleScanningTypography.secondaryStyle,
                          actionStyle: BleScanningTypography.labelStyle.copyWith(color: AppColors.dangerRed),
                        ),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: devices.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const AppIconBadge(
                                  icon: Icons.bluetooth_searching,
                                  size: 56,
                                  iconSize: 28,
                                  isActive: true,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  c.isScanningUnprovisioned
                                      ? 'Searching for new boards...'
                                      : 'No new board found',
                                  textAlign: TextAlign.center,
                                  style: BleScanningTypography.titleStyle,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Its status LED must blink fast - see the hints above',
                                  textAlign: TextAlign.center,
                                  style: BleScanningTypography.secondaryStyle.copyWith(
                                    color: BleScanningTypography.secondaryColor,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                ElevatedButton.icon(
                                  onPressed: c.startUnprovisionedScan,
                                  icon: const Icon(Icons.refresh, size: 18),
                                  label: Text(
                                    'Scan Again',
                                    style: BleScanningTypography.labelStyle.copyWith(color: AppColors.pureWhite),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.actionOrange,
                                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: devices.length,
                            itemBuilder: (context, i) {
                              final device = devices[i];
                              return _buildDeviceCard(context, c, device);
                            },
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceCard(BuildContext context, MeshController c, DiscoveredDevice device) {
    final titleName = device.name.isEmpty ? 'Unknown Device' : device.name;
    final macAddress = device.id;
    final rssi = device.rssi;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.pureWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEFE8DE), width: 1),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepCharcoal.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const AppIconBadge(
            icon: Icons.developer_board,
            isActive: true,
            size: 44,
            iconSize: 22,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titleName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BleScanningTypography.deviceNameStyle,
                ),
                const SizedBox(height: 4),
                Text(
                  'MAC: $macAddress',
                  style: BleScanningTypography.secondaryStyle.copyWith(
                    color: BleScanningTypography.secondaryColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'RSSI: $rssi dBm',
                  style: BleScanningTypography.captionStyle.copyWith(
                    color: BleScanningTypography.secondaryColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () => _onProvision(device),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.actionOrange,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              'Provision',
              style: BleScanningTypography.labelStyle.copyWith(
                color: AppColors.pureWhite,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
