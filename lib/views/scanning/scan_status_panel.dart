// scan_status_panel.dart - Lumflux Swift 1.2.1 (18-Oct-2026): what the scan for new boards is doing, for
// the radar screen (Home '+') and the room's Add Board screen.
//
// Keetronics' app test of 18-Oct-2026: the radar kept "searching" with no word, although the scan had
// stopped after 10 s (or never started: no mesh network, a permission, Bluetooth off). The panel says:
//   - why a scan could not run (MeshController.scanProblem) with Retry / Settings;
//   - while it runs: the seconds left and how many Bluetooth devices were heard (the phone's scanner works);
//   - our boards that were heard but cannot be added now, each with what to do (nearby_board.dart);
//   - after a scan without a new board: the checklist and Scan again.
// review_lumflux fixes (1.2.1): "preparing" while the scan's checks run (A1), "starts in N s" while a start
// waits for the scan-start limit (section 6); the seconds come from the controller's clock.
// review_apps_final 4 ("final-4"): a scan that stopped while boards are listed (a board was tapped - also after a
// failed add -, or its time ran out) says so and offers "Scan again".
// 1.4.0: the boards of this phone's network (Network ID / Node Identity) are listed first as "In your network:
// <board name>" - no SW3 + SW4 advice for them.
// 1.5.0 (V090_design.md C-90.4): "No new board found" also names a KTH's keys (SW1 + SW3) for leaving a network.
// 1.6.0 (ADIO_V020_design.md C-IO.5): ... and the AD IO Module's power-cycle reset (it has no keys).

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/message_card.dart';

class ScanStatusPanel extends StatelessWidget {
  const ScanStatusPanel({
    super.key,
    required this.controller,
    required this.onScan,
    this.statusStyle,
    this.messageTitleStyle,
    this.messageBodyStyle,
    this.messageActionStyle,
  });

  final MeshController controller;

  /// Starts a new scan (the screen's own start, so it keeps its room).
  final VoidCallback onScan;

  final TextStyle? statusStyle;
  final TextStyle? messageTitleStyle;
  final TextStyle? messageBodyStyle;
  final TextStyle? messageActionStyle;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final children = <Widget>[];

    final problem = c.scanProblem;
    if (problem != null && !c.isScanningUnprovisioned) {
      final blocked = c.permissionProblem == kPermissionBlocked;
      children.add(AppMessageCard(
        key: const ValueKey('scan_problem'),
        variant: AppMessageVariant.warning,
        title: 'Cannot scan',
        message: problem,
        actionLabel: blocked ? 'Settings' : 'Retry',
        onAction: blocked ? openAppSettings : onScan,
        compact: true,
        titleStyle: messageTitleStyle,
        messageStyle: messageBodyStyle,
        actionStyle: messageActionStyle,
      ));
    }

    if (c.scanStarting) {
      // 1.2.1 (review_lumflux A1): the checks before the scan (network, the permission dialog, Bluetooth)
      children.add(Text(
        'Preparing the scan - mesh network, Bluetooth permission, Bluetooth...',
        key: const ValueKey('scan_starting'),
        textAlign: TextAlign.center,
        style: statusStyle ??
            const TextStyle(fontSize: 12.5, color: AppColors.mediumGray, fontWeight: FontWeight.w500),
      ));
    }

    if (c.isScanningUnprovisioned) {
      // 1.2.1 (review_lumflux section 6): a start delayed by the scan-start limit says so - it looked like a
      // scan that runs and hears nothing
      final wait = c.scanWaitSeconds;
      children.add(Text(
        wait > 0
            ? 'The scan starts in ${wait}s - Android allows an app 5 Bluetooth scan starts in 30 s'
            : 'Scanning for new boards - ${c.scanSecondsLeft}s left - ${c.scanDevicesHeard} Bluetooth device'
                '${c.scanDevicesHeard == 1 ? '' : 's'} heard',
        key: ValueKey(wait > 0 ? 'scan_waiting' : 'scan_running'),
        textAlign: TextAlign.center,
        style: statusStyle ??
            const TextStyle(fontSize: 12.5, color: AppColors.mediumGray, fontWeight: FontWeight.w500),
      ));
    }

    // 1.4.0 (V080_design.md C-80.7): this network's own boards first, as "In your network: <name>" without reset
    // advice; only a board of an unknown network keeps 1.2.1's "belongs to a mesh network ... SW3 + SW4"
    final others = [
      for (final b in c.otherBoards.values)
        if (b.state == BoardAdvertState.ownNetwork) b,
      for (final b in c.otherBoards.values)
        if (b.state != BoardAdvertState.ownNetwork) b,
    ];
    for (final b in others) {
      final own = b.state == BoardAdvertState.ownNetwork;
      children.add(AppMessageCard(
        key: ValueKey('other_${b.id}'),
        variant: own ? AppMessageVariant.success : AppMessageVariant.info,
        title: b.title,
        message: '${b.name} ${b.hint}',
        compact: true,
        titleStyle: messageTitleStyle,
        messageStyle: messageBodyStyle,
        actionStyle: messageActionStyle,
      ));
    }

    final nothing = !c.isScanningUnprovisioned && c.scanEndedEmpty && c.unprovisionedDevices.isEmpty;
    if (nothing) {
      children.add(AppMessageCard(
        key: const ValueKey('scan_nothing'),
        variant: AppMessageVariant.warning,
        title: 'No new board found',
        message: '${c.scanDevicesHeard == 0 ? 'The phone heard NO Bluetooth device at all - switch Bluetooth off and on, '
                'and allow "Nearby devices" for Lumflux. ' : ''}'
            'On the panel: the status LED must blink FAST (waiting to be added). LED dark: its program has no '
            'BLE Mesh - make the file in Touchmatik Glide 1.2.0 with Connectivity "BLE Mesh" and upload it. '
            'Double flash: the configuration window is open - finish or exit it. Steady: it is already in a '
            'network - hold SW3 + SW4 for 8 s (a KTH key tag holder: SW1 + SW3; an AD IO Module: switch it on for '
            '2-5 s, then off for at least 1 s - 4 times - then on again). Keep the phone within 5 m.',
        actionLabel: 'Scan again',
        onAction: onScan,
        compact: true,
        titleStyle: messageTitleStyle,
        messageStyle: messageBodyStyle,
        actionStyle: messageActionStyle,
      ));
    }

    // final-4: the scan stopped with boards listed (no other card says so) - the list is that of the last scan
    final stopped = c.scanStopped &&
        !c.isScanningUnprovisioned &&
        !c.scanStarting &&
        problem == null &&
        c.unprovisionedDevices.isNotEmpty;
    if (stopped) {
      children.add(AppMessageCard(
        key: const ValueKey('scan_again'),
        variant: AppMessageVariant.info,
        title: 'The scan has stopped',
        message: 'The boards listed were heard by the last scan. Tap one to add it, or scan again.',
        actionLabel: 'Scan again',
        onAction: onScan,
        compact: true,
        titleStyle: messageTitleStyle,
        messageStyle: messageBodyStyle,
        actionStyle: messageActionStyle,
      ));
    }

    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final w in children) Padding(padding: const EdgeInsets.only(bottom: 8), child: w),
      ],
    );
  }
}
