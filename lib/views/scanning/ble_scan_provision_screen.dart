// ble_scan_provision_screen.dart - Lumflux Swift 1.2.1: scan for new boards and add one.
// V0.6.0: permission problems are explained (design 4.9), the status line shows the provisioning and
// setup progress ("Provisioned - finishing setup (9/14)", design 4.5), and Cancel stops either part.
// 1.2.1 (Keetronics' app test, 18-Oct-2026: the radar searched for ever and listed nothing): the radar turns
// only while the scan really runs; under it ScanStatusPanel says why a scan could not run, what was heard,
// which of our boards cannot be added and why, and what to check when nothing was found. The Bluetooth banner
// names the real status (review_lumflux A4).
// review_apps_final 4 ("final-4"): after a failed add the sweep turned again with no scan running (the
// controller's last notification came while the screen still showed "provisioning") - Keetronics' "radar turns,
// nothing found". The sweep now follows the scan state ([_syncRadar]); ScanStatusPanel offers "Scan again".
// 1.3.0 (P8, Keetronics' 17-Oct delivery B8): while a board is being added, the other boards on the radar fade to
// 45 % and leave TalkBack (taps on them were already ignored - unchanged).
// 1.4.0 (V080_design.md C-80.7, "several boards can be added in one radar session"): after an add the radar stays
// open - "Add another" scans again for the next board, "Done" goes back to Home (as OK did); a count of the boards
// added and a Done button in the top bar follow. More than 10 boards: 1.2.1 put board n on slot n % 10 (the 11th
// covered the 1st); now the first ten keep the 10 slots and every further board is listed in a row under the radar
// (radar_layout.dart; review fix L-9: nothing moves when the 11th board comes - the radar's size does not depend on
// the number of boards, on a short screen it leaves the row its height from the start). The boards already in this
// network are named by ScanStatusPanel ("In your network").
// 1.10.0 (30-Oct-2026, GP-3 / K-M4): the Keetronics 1.7.0+9 copy's bigger scanning fonts stay; the header with the
// Bluetooth banner and the bottom box (boards-found line + ScanStatusPanel) are capped to shares of the page and
// scroll inside, so the page no longer overflows and "Scan again" stays on the screen (393x873 / 360x640 / 320x600).

import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../theme/ble_scanning_styles.dart';
import '../../widgets/feedback_modal.dart';
import 'ble_scan_provision_wrapper.dart';
import 'radar_layout.dart';
import 'radar_painter.dart';
import 'scan_status_panel.dart';

/// Radar rotation duration: 3.5s per rotation for smooth sweep motion (~40% slower than 2.5s).
const Duration kRadarRotationDuration = Duration(milliseconds: 5500);

/// Reduced-motion duration scaled by the same factor (2.5s -> 3.5s => 8s -> 11s).
const Duration kRadarReducedMotionDuration = Duration(seconds: 11);

class BleScanProvisionScreen extends StatefulWidget {
  final String roomId;
  const BleScanProvisionScreen({super.key, required this.roomId});

  @override
  State<BleScanProvisionScreen> createState() => _BleScanProvisionScreenState();
}

class _BleScanProvisionScreenState extends State<BleScanProvisionScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _radarController;
  late final TapGestureRecognizer _pairingModeRecognizer;
  BleScanProvisionWrapper? _wrapper;

  // Provisioning state
  DiscoveredDevice? _provisioningDevice;
  bool _isProvisioning = false;

  // 1.7.0: the provisioning card (with its Cancel) is scrolled into view when an add starts - on a phone up to about
  // 700 dp tall V2 left it below the radar, off screen, while Back was blocked
  final GlobalKey _provisioningCardKey = GlobalKey();
  bool _provisioningCardShown = false;
  bool _isSuccess = false;
  String? _successDeviceId;
  String? _errorMessage;
  bool _hasShownSuccessModal = false;

  /// 1.4.0: boards added since the radar opened ("Add another" keeps it open).
  int _added = 0;

  @override
  void initState() {
    super.initState();

    // 1. Setup pairing mode gesture recognizer
    _pairingModeRecognizer = TapGestureRecognizer()..onTap = _showPairingHelpDialog;

    // 2. Setup radar sweep animation controller: 3.5s per rotation for smooth sweep motion.
    //    final-4: it turns only while the scan runs ([_syncRadar]), not from the first frame on
    _radarController = AnimationController(
      vsync: this,
      duration: kRadarRotationDuration,
    );

    // 3. Initialize wrapper & start scan on post-frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = context.read<MeshController>();
      _wrapper = BleScanProvisionWrapper(
        controller: c,
        targetRoomId: widget.roomId,
        onStatusMessage: (msg, {isError = false}) {
          if (mounted && isError) {
            setState(() {
              _errorMessage = msg;
            });
          }
        },
        // 1.2.1: the radar turns only while a scan runs
        onScanStateChanged: (_) => _syncRadar(),
      );

      // Check disableAnimations setting (a slower sweep, still only while the scan runs)
      final disableAnimations = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (disableAnimations) {
        _radarController.duration = kRadarReducedMotionDuration;
      }

      _wrapper?.startScan();
    });
  }

  /// final-4: the sweep turns while the scan for new boards runs - not while a board is being added (it stops at
  /// the tap) and not after an add ended (provision() stopped the scan).
  void _syncRadar() {
    if (!mounted) return;
    final scanning = (_wrapper?.isScanning ?? false) && !_isProvisioning;
    if (scanning && !_radarController.isAnimating) {
      _radarController.repeat();
    } else if (!scanning && _radarController.isAnimating) {
      _radarController.stop();
    }
  }

  @override
  void dispose() {
    _radarController.dispose();
    _pairingModeRecognizer.dispose();
    _wrapper?.dispose();
    super.dispose();
  }

  void _showPairingHelpDialog() {
    final primary = Theme.of(context).colorScheme.primary;

    showDialog(
      context: context,
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        return Theme(
          data: BleScanningTypography.createScopedTheme(ctx),
          child: MediaQuery(
            data: mq.copyWith(
              textScaler: mq.textScaler.clamp(maxScaleFactor: BleScanningTypography.maxTextScaleFactor),
            ),
            child: AlertDialog(
              backgroundColor: AppColors.pureWhite,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Icon(Icons.info_outline_rounded, color: primary),
                  const SizedBox(width: 8),
                  const Text(
                    'Pairing Instructions',
                    style: BleScanningTypography.subtitleStyle,
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'How to enter pairing mode:',
                    style: BleScanningTypography.bodyStyle,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '1. Ensure the Touchmatik device is powered ON.\n'
                    '2. Press and hold the pairing button/switch until the status LED starts blinking.\n'
                    '3. Keep your phone near the device while scanning.',
                    style: BleScanningTypography.secondaryStyle.copyWith(
                      color: BleScanningTypography.secondaryColor,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    'Got it',
                    style: BleScanningTypography.labelStyle.copyWith(
                      color: primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// [complete] false: provisioned, but the setup is not finished (design 4.5: not a failure; it
  /// resumes on the next connect and the board shows "Finish setup").
  Future<void> _onProvisioningSuccess(String deviceId, {bool complete = true}) async {
    if (_hasShownSuccessModal) return;
    _hasShownSuccessModal = true;

    if (!mounted) return;

    setState(() {
      _isProvisioning = false;
      _provisioningDevice = null;
      _isSuccess = true;
      _successDeviceId = deviceId;
      _errorMessage = null;
    });

    // Ensure sweep is paused
    _radarController.stop();

    // Brief display of checkmark on the device icon
    await Future.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    _added++;

    // 1.4.0: "Add another" keeps the radar open for the next board; "Done" (and a tap outside, as OK before) goes
    // back to Home, which shows the room the boards went into (G2)
    var another = false;
    await showFeedbackModal(
      context,
      variant: complete ? FeedbackVariant.success : FeedbackVariant.warning,
      heading: 'Device Provisioned',
      message: complete
          ? 'Device provisioned and set up successfully!'
          : context.read<MeshController>().provisioningStatusText,
      primaryButtonText: 'Done',
      secondaryButtonText: 'Add another',
      headingStyle: BleScanningTypography.subtitleStyle,
      messageStyle: BleScanningTypography.secondaryStyle.copyWith(color: BleScanningTypography.secondaryColor),
      primaryButtonStyle: BleScanningTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      secondaryButtonStyle: BleScanningTypography.labelStyle.copyWith(color: AppColors.actionOrange),
      onSecondaryPressed: () => another = true,
    );
    if (!mounted) return;
    if (another) {
      _nextBoard();
      return;
    }
    _wrapper?.goToFavoriteRoom(context);
  }

  /// 1.4.0: the radar waits for the next board - the added one's tick goes, the scan starts again (the board just
  /// added advertises as this network's proxy now: ScanStatusPanel lists it "In your network").
  void _nextBoard() {
    setState(() {
      _isSuccess = false;
      _successDeviceId = null;
      _hasShownSuccessModal = false;
      _errorMessage = null;
    });
    _wrapper?.startScan();
    _syncRadar();
  }

  /// 1.4.0: back to Home; true once a board was added (Home then shows its room, G2).
  void _leave() => Navigator.pop(context, _added > 0 ? true : null);

  Future<void> _handleDeviceTap(DiscoveredDevice device) async {
    if (_isProvisioning || _hasShownSuccessModal || _wrapper == null) return;

    final deviceName = device.name.isNotEmpty
        ? device.name
        : 'TMNode-${device.id.substring(device.id.length > 4 ? device.id.length - 4 : 0)}';

    setState(() {
      _isProvisioning = true;
      _provisioningCardShown = false;
      _provisioningDevice = device;
      _errorMessage = null;
      _isSuccess = false;
      _successDeviceId = null;
    });

    // Pause radar sweep during provisioning
    _radarController.stop();

    var result = ProvisionResult.failed;
    try {
      result = await _wrapper!.provisionDevice(device);
    } catch (_) {
      result = ProvisionResult.failed;
    }

    if (!mounted) return;

    if (result != ProvisionResult.failed) {
      await _onProvisioningSuccess(device.id, complete: result == ProvisionResult.ok);
    } else {
      // If success modal was already triggered via event, don't show failure
      if (_hasShownSuccessModal) return;

      setState(() {
        _isProvisioning = false;
        _provisioningDevice = null;
        _errorMessage = 'Failed to provision $deviceName. Tap it to retry, or scan again.';
      });
      // final-4: the sweep follows the scan, which provision() stopped (it turned again here with no scan)
      _syncRadar();

      await showFeedbackModal(
        context,
        variant: FeedbackVariant.error,
        heading: 'Provisioning Failed',
        message: _wrapper?.controller.provisioningStatusText.isNotEmpty == true
            ? _wrapper!.controller.provisioningStatusText
            : 'Failed to provision device. Please ensure it is powered on and in pairing mode.',
        primaryButtonText: 'OK',
        headingStyle: BleScanningTypography.subtitleStyle,
        messageStyle: BleScanningTypography.secondaryStyle.copyWith(color: BleScanningTypography.secondaryColor),
        primaryButtonStyle: BleScanningTypography.labelStyle.copyWith(color: AppColors.pureWhite),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final devices = c.unprovisionedDevices.values.toList();
    final primary = Theme.of(context).colorScheme.primary;
    final errorColor = Theme.of(context).colorScheme.error;

    final mediaQuery = MediaQuery.of(context);
    return Theme(
      data: BleScanningTypography.createScopedTheme(context),
      child: MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: BleScanningTypography.maxTextScaleFactor),
        ),
        child: PopScope(
          canPop: !_isProvisioning,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            // 1.7.0: Back while a board is being added offers the way out (V2: "Please wait" only); R2-6: the
            // controller is taken now (the SnackBar can outlive this screen), one SnackBar at a time
            final mesh = context.read<MeshController>();
            final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  'Provisioning in progress. Please wait.',
                  style: BleScanningTypography.captionStyle.copyWith(color: AppColors.pureWhite),
                ),
                duration: const Duration(seconds: 4),
                behavior: SnackBarBehavior.floating,
                action: SnackBarAction(
                  label: 'Cancel',
                  textColor: AppColors.pureWhite,
                  onPressed: mesh.cancelProvisioning,
                ),
              ),
            );
          },
          child: Scaffold(
            backgroundColor: AppColors.comfortCream,
            body: SafeArea(
              // 1.10.0 (GP-3 / K-M4): the page's height, for the caps of the header and the bottom panel
              child: LayoutBuilder(
                builder: (_, page) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top Navigation Bar
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 2.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: _isProvisioning
                                ? AppColors.mediumGray.withValues(alpha: 0.35)
                                : AppColors.deepCharcoal,
                          ),
                          onPressed: _isProvisioning ? null : _leave,
                          tooltip: 'Back',
                        ),
                        const Spacer(),
                        // 1.4.0: once a board was added, Done goes back to Home with it (not while its dialog is open)
                        if (!_isProvisioning && !_isSuccess && _added > 0)
                          TextButton(
                            key: const ValueKey('radar-done'),
                            onPressed: _leave,
                            child: Text(
                              'Done',
                              style: BleScanningTypography.labelStyle.copyWith(color: AppColors.actionOrange),
                            ),
                          ),
                        if (!_isProvisioning)
                          IconButton(
                            icon: Icon(
                              Icons.refresh_rounded,
                              color: c.isScanningUnprovisioned ? primary : AppColors.deepCharcoal,
                            ),
                            onPressed: c.isScanningUnprovisioned
                                ? null
                                : () {
                                    setState(() {
                                      _errorMessage = null;
                                    });
                                    _wrapper?.startScan();
                                  },
                            tooltip: 'Rescan',
                          ),
                      ],
                    ),
                  ),

                  // 1.10.0 (30-Oct-2026, GP-3 / K-M4): Keetronics' bigger scanning fonts (title 26, caption 18) made
                  // the fixed part of this page taller than a phone: 61 px overflow at 393x873 with the Bluetooth
                  // banner, and after a failed add "Scan again" lay below the screen. Their sizes stay; the header and
                  // the banner take at most this share of the page and scroll inside it (no change while they fit).
                  ConstrainedBox(
                    key: const ValueKey('radar-header'),
                    constraints: BoxConstraints(maxHeight: page.maxHeight * _kHeaderMaxShare),
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Top Header & Subtitle
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24.0),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                return Column(
                                  children: [
                                    // a) Title "Searching for nearby devices..." bold, ~24 (clamp 20-24)
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        _isProvisioning
                                            ? 'Provisioning device...'
                                            : (_isSuccess
                                                ? 'Device Provisioned!'
                                                : (c.isScanningUnprovisioned
                                                    ? 'Searching for new boards...'
                                                    : (c.scanStarting
                                                        ? 'Preparing the scan...'
                                                        : (devices.isEmpty ? 'Search finished' : 'Tap a board to add it')))),
                                        textAlign: TextAlign.center,
                                        style: BleScanningTypography.titleStyle,
                                      ),
                                    ),
                                    const SizedBox(height: 8.0),

                                    // b) Subtitle with tappable "pairing mode" or live status
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(minHeight: 40.0),
                                      child: Align(
                                        alignment: Alignment.topCenter,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (_errorMessage != null)
                                              Column(
                                                children: [
                                                  Text(
                                                    _errorMessage!,
                                                    textAlign: TextAlign.center,
                                                    style: BleScanningTypography.captionStyle.copyWith(
                                                      color: errorColor,
                                                    ),
                                                  ),
                                                  // design 4.9: 'blocked' -> the app's system settings
                                                  if (_wrapper?.permissionProblem == kPermissionBlocked)
                                                    TextButton(
                                                      onPressed: () => _wrapper?.openSettings(),
                                                      child: Text(
                                                        'Open settings',
                                                        style: BleScanningTypography.labelStyle.copyWith(color: primary),
                                                      ),
                                                    ),
                                                ],
                                              )
                                            else if (_isProvisioning)
                                              Text(
                                                'Connecting and configuring device...',
                                                textAlign: TextAlign.center,
                                                style: BleScanningTypography.captionStyle.copyWith(
                                                  color: primary,
                                                ),
                                              )
                                            else if (_isSuccess)
                                              Text(
                                                'Device provisioned successfully!',
                                                textAlign: TextAlign.center,
                                                style: BleScanningTypography.captionStyle.copyWith(
                                                  color: AppColors.successGreen,
                                                ),
                                              )
                                            else
                                              Text.rich(
                                                TextSpan(
                                                  text: 'Make sure the device is powered on and in ',
                                                  style: BleScanningTypography.captionStyle.copyWith(
                                                    color: BleScanningTypography.secondaryColor,
                                                    height: 1.35,
                                                  ),
                                                  children: [
                                                    TextSpan(
                                                      text: 'pairing mode',
                                                      style: BleScanningTypography.captionStyle.copyWith(
                                                        color: primary,
                                                        decoration: TextDecoration.underline,
                                                        decorationColor: primary,
                                                      ),
                                                      recognizer: _pairingModeRecognizer,
                                                    ),
                                                    const TextSpan(text: '.'),
                                                  ],
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            // 1.4.0: the boards added in this session (Add another)
                                            if (_added > 0 && !_isProvisioning && !_isSuccess)
                                              Padding(
                                                padding: const EdgeInsets.only(top: 4),
                                                child: Text(
                                                  '$_added board${_added == 1 ? '' : 's'} added - tap the next one, or Done',
                                                  key: const ValueKey('radar-added-count'),
                                                  textAlign: TextAlign.center,
                                                  style: BleScanningTypography.captionStyle.copyWith(
                                                    color: AppColors.successGreen,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),

                          // Bluetooth not ready: 1.2.1 (review_lumflux A4) says which status - "turned off" was shown for
                          // all of them, also while the permission dialog was open (unauthorized) and at start-up (unknown)
                          if (c.bleStatusText != null)
                            Container(
                              margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF3E0),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFFFB74D), width: 1),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.bluetooth_disabled_rounded, color: AppColors.actionOrange, size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      c.bleStatusText ?? '',
                                      key: const ValueKey('ble_status_banner'),
                                      style: BleScanningTypography.captionStyle,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      _wrapper?.startScan();
                                    },
                                    child: Text(
                                      'Retry',
                                      style: BleScanningTypography.labelStyle.copyWith(color: AppColors.actionOrange),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

            // Comfortable breathing space between title/subtitle and radar
            const SizedBox(height: 28.0),

            // c) Large centered radar with comfortable top gap
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12.0),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final media = MediaQuery.of(context);
                      // Diameter = min(0.78 * screenWidth, 0.52 * screenHeight, 360)
                      final diameter = math.min(
                        0.78 * media.size.width,
                        math.min(0.52 * media.size.height, 360.0),
                      );
                      final slots = radarSlots(devices.length, diameter);
                      final overflow = [
                        for (var i = 0; i < devices.length; i++)
                          if (slots[i] == null) devices[i],
                      ];

                      final radar = SizedBox(
                        width: diameter,
                        height: diameter,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            // Radar CustomPainter driven by single AnimationController
                            AnimatedBuilder(
                              animation: _radarController,
                              builder: (context, _) {
                                final currentAngle = _radarController.value * 2 * math.pi;
                                return CustomPaint(
                                  size: Size(diameter, diameter),
                                  painter: RadarPainter(
                                    sweepAngleRadians: currentAngle,
                                    primaryColor: primary,
                                  ),
                                );
                              },
                            ),

                            // Discovered Devices placed on non-overlapping radar slots
                            for (int i = 0; i < devices.length; i++)
                              if (slots[i] != null)
                                _buildDeviceSlot(
                                  device: devices[i],
                                  slot: slots[i]!,
                                  primaryColor: primary,
                                ),
                          ],
                        ),
                      );

                      return SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            radar,
                            if (overflow.isNotEmpty)
                              SizedBox(height: _kOverflowListHeight, child: _buildOverflowList(overflow, primary)),
                            const SizedBox(height: 14.0),
                            ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: _kProvisioningMessageSlotHeight),
                              child: _isProvisioning
                                  ? _buildProvisioningCard(
                                      context: context,
                                      controller: c,
                                      primary: primary,
                                      isDark: Theme.of(context).brightness == Brightness.dark,
                                      maxWidth: math.min(480.0, diameter + 40.0),
                                    )
                                  : const SizedBox(height: _kProvisioningMessageSlotHeight),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),

            // Bottom: Provisioning Card, Failure Card, or ScanStatusPanel
            // 1.10.0 (GP-3 / K-M4): the count line moved into the panel's capped box (it could push the panel down
            // with the larger caption font); the cap is a share of the page, not of the screen with its bars
            if (!_isProvisioning) ...[
              ConstrainedBox(
                key: const ValueKey('radar-bottom'),
                constraints: BoxConstraints(maxHeight: page.maxHeight * _kBottomMaxShare),
                child: SingleChildScrollView(
                  child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  if (devices.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: Center(
                        child: Text(
                          '${devices.length} board${devices.length > 1 ? 's' : ''} found - tap one to add it',
                          textAlign: TextAlign.center,
                          style: BleScanningTypography.captionStyle.copyWith(
                            color: BleScanningTypography.secondaryColor,
                          ),
                        ),
                      ),
                    ),
                  Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: ScanStatusPanel(
                    controller: c,
                    onScan: () {
                      setState(() => _errorMessage = null);
                      _wrapper?.startScan();
                    },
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
                  ],
                  ),
                ),
              ),
            ],
          ],
        ),
              ),
      ),
    ),
  ),
),
);
}

  /// Provisioning message panel displayed directly below the radar
  Widget _buildProvisioningCard({
    required BuildContext context,
    required MeshController controller,
    required Color primary,
    required bool isDark,
    double? maxWidth,
  }) {
    final deviceName = _provisioningDevice?.name.isNotEmpty == true
        ? _provisioningDevice!.name
        : (_provisioningDevice != null
            ? 'Lumflux-${_provisioningDevice!.id.substring(_provisioningDevice!.id.length > 4 ? _provisioningDevice!.id.length - 4 : 0)}'
            : 'Device');

    // 1.7.0: the controller's live status as it is (V2 put "Exchanging provisioning data" over a failure text)
    final rawStatus = controller.provisioningStatusText.trim();
    final statusText = rawStatus.isNotEmpty ? rawStatus : 'Exchanging provisioning data';

    // 1.7.0: once per add, the card (and its Cancel) is scrolled into view
    if (!_provisioningCardShown) {
      _provisioningCardShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final cardContext = _provisioningCardKey.currentContext;
        if (!mounted || cardContext == null) return;
        Scrollable.ensureVisible(cardContext,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut, alignment: 1.0);
      });
    }

    return Container(
      key: _provisioningCardKey,
      width: double.infinity,
      constraints: BoxConstraints(maxWidth: maxWidth ?? 480),
      margin: const EdgeInsets.fromLTRB(16.0, 0, 16.0, 8.0),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF26221D) : AppColors.pureWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF383228) : const Color(0xFFEFE8DE),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepCharcoal.withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Heading (no loading spinner in panel)
          Text(
            'Provisioning your device...',
            textAlign: TextAlign.center,
            style: BleScanningTypography.titleStyle.copyWith(
              color: isDark ? Colors.white : BleScanningTypography.textColor,
            ),
          ),
          const SizedBox(height: 6),

          // Device Name & Live Status line
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ExcludeSemantics(
                  child: Text(
                    deviceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BleScanningTypography.bodyStyle.copyWith(
                      color: isDark ? const Color(0xFFDCD2C4) : BleScanningTypography.textColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '•',
                style: BleScanningTypography.bodyStyle.copyWith(
                  color: isDark ? Colors.white54 : BleScanningTypography.secondaryColor,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BleScanningTypography.bodyStyle.copyWith(
                    color: primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Emphasized warning container with subtle primary-tinted background
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: isDark ? 0.14 : 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: primary.withValues(alpha: isDark ? 0.30 : 0.20),
                width: 1,
              ),
            ),
            child: Text.rich(
              TextSpan(
                style: BleScanningTypography.secondaryStyle.copyWith(
                  height: 1.4,
                  color: isDark ? const Color(0xFFE0D8CE) : BleScanningTypography.textColor,
                ),
                children: [
                  TextSpan(
                    text: 'Please wait a few moments.....\n',
                    style: BleScanningTypography.secondaryStyle.copyWith(
                      color: primary,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  TextSpan(
                    text: 'Do not leave this screen or close the app until the process is complete.',
                    style: BleScanningTypography.secondaryStyle.copyWith(
                      color: isDark ? const Color(0xFFB8ADA0) : BleScanningTypography.textColor,
                    ),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: controller.cancelProvisioning,
            child: Text(
              'Cancel',
              style: BleScanningTypography.labelStyle.copyWith(
                color: AppColors.dangerRed,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The board's name on the radar (its advertised name, else "TMNode-" and the end of its id).
  static String _nameOf(DiscoveredDevice device) => device.name.isNotEmpty
      ? device.name
      : 'TMNode-${device.id.substring(device.id.length > 4 ? device.id.length - 4 : 0)}';

  Widget _buildDeviceSlot({
    required DiscoveredDevice device,
    required RadarSlot slot,
    required Color primaryColor,
  }) {
    final isThisProvisioning = _isProvisioning && _provisioningDevice?.id == device.id;
    final isThisSuccess = _isSuccess && _successDeviceId == device.id;

    // 1.4.0: the slot comes from radar_layout.dart (1.2.1's 140-px slots, the first ten boards); Clip.none still lets
    // a long name reach beyond the radar
    return Positioned(
      key: ValueKey('radar-board-${device.id}'),
      left: slot.box.left,
      top: slot.box.top,
      width: slot.box.width,
      child: _RadarDeviceWidget(
        displayName: _nameOf(device),
        isProvisioning: isThisProvisioning,
        isSuccess: isThisSuccess,
        // P8: another board is being added (or was just added): this one waits
        isDimmed: (_isProvisioning || _isSuccess) && !isThisProvisioning && !isThisSuccess,
        primaryColor: primaryColor,
        onTap: () => _handleDeviceTap(device),
      ),
    );
  }

  /// 1.4.0: the boards the radar has no room for, in one scrolling row under it (tap = add, as on the radar).
  Widget _buildOverflowList(List<DiscoveredDevice> boards, Color primaryColor) {
    return Semantics(
      container: true,
      label: '${boards.length} more board${boards.length == 1 ? '' : 's'} found',
      child: ListView(
        key: const ValueKey('radar-overflow'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        children: [
          for (final d in boards)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                key: ValueKey('radar-overflow-${d.id}'),
                avatar: Icon(Icons.bluetooth_rounded, size: 16, color: primaryColor),
                label: Text(_nameOf(d), style: BleScanningTypography.captionStyle),
                onPressed: _isProvisioning || _isSuccess ? null : () => _handleDeviceTap(d),
              ),
            ),
        ],
      ),
    );
  }
}

/// 1.4.0: the height of the row of boards under a crowded radar.
const double _kOverflowListHeight = 52;

/// 1.10.0 (GP-3 / K-M4): the most of the page the header (title, subtitle / error) and the Bluetooth banner take;
/// more scrolls inside. With [_kBottomMaxShare] it leaves the radar 36 % of the page less the top bar and the gap.
const double _kHeaderMaxShare = 0.30;

/// 1.10.0 (GP-3 / K-M4): the most of the page the bottom box (the boards-found line and ScanStatusPanel) takes
/// (1.2.1 capped the panel alone at 34 % of the screen).
const double _kBottomMaxShare = 0.34;

/// Reserved space below the radar for provisioning messages to prevent layout shift.
const double _kProvisioningMessageSlotHeight = 216.0;

/// Discovered device widget featuring scale-in entry animation, ~26px circular icon
/// with primary fill and soft halo, spinning progress ring on tap, checkmark on success,
/// and complete device name display without truncation.
class _RadarDeviceWidget extends StatefulWidget {
  final String displayName;
  final bool isProvisioning;
  final bool isSuccess;

  /// P8: another board is being added - 45 % and out of TalkBack.
  final bool isDimmed;
  final Color primaryColor;
  final VoidCallback onTap;

  const _RadarDeviceWidget({
    required this.displayName,
    required this.isProvisioning,
    required this.isSuccess,
    this.isDimmed = false,
    required this.primaryColor,
    required this.onTap,
  });

  @override
  State<_RadarDeviceWidget> createState() => _RadarDeviceWidgetState();
}

class _RadarDeviceWidgetState extends State<_RadarDeviceWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleController;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _scaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _scaleAnimation = CurvedAnimation(
      parent: _scaleController,
      curve: Curves.easeOutBack,
    );
    _scaleController.forward();
  }

  @override
  void dispose() {
    _scaleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ExcludeSemantics(
      excluding: widget.isDimmed,
      child: AnimatedOpacity(
        key: const ValueKey('radar-board-opacity'),
        opacity: widget.isDimmed ? 0.45 : 1.0,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 250),
        child: _buildBoard(),
      ),
    );
  }

  Widget _buildBoard() {
    return ScaleTransition(
      scale: _scaleAnimation,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Icon container with soft halo and optional spinning progress ring
            SizedBox(
              width: 36,
              height: 36,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Spinning progress ring when provisioning
                  if (widget.isProvisioning)
                    Positioned.fill(
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation<Color>(widget.primaryColor),
                      ),
                    ),

                  // Circular ~26px icon with soft primary halo/glow
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.isSuccess ? const Color(0xFF2E7D32) : widget.primaryColor,
                      boxShadow: [
                        BoxShadow(
                          color: (widget.isSuccess
                                  ? const Color(0xFF2E7D32)
                                  : widget.primaryColor)
                              .withValues(alpha: 0.35),
                          blurRadius: 8,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        widget.isSuccess ? Icons.check_rounded : Icons.bluetooth_rounded,
                        size: 15,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 3),

            // Device Name Label: Complete name without truncation or clipping
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 136),
              child: Text(
                widget.displayName,
                textAlign: TextAlign.center,
                softWrap: true,
                style: BleScanningTypography.captionStyle.copyWith(
                  fontSize: 13,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
