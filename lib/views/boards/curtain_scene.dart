// curtain_scene.dart
// Hero interactive curtain scene widget for Curtain Node Detail views.
// Mode B: Drag handles as gestures for existing Open/Stop/Close commands.
// UI-ONLY: Does NOT alter business logic, BLE/Mesh, or other device pages.
// 1.10.0 (30-Oct-2026): [CurtainScene.stopEnabled] - a tap on the picture or a handle (Stop) may stay usable while the
// drags are not (the curtain page: Stop also while its own Open / Close waits for the board).
// 1.10.0 (31-Oct-2026, review R-1): a started drag always reports its end, even when the scene got disabled meanwhile.

import 'package:flutter/material.dart';

import '../../controllers/lamp_tiles.dart';
import '../../mesh/kipl_level_map.dart';
import '../../theme/curtain_styles.dart';

/// The interactive curtain window scene with animated panels, handles, and drag gesture handling.
class CurtainScene extends StatefulWidget {
  const CurtainScene({
    super.key,
    required this.lamp,
    required this.onOpen,
    required this.onStop,
    required this.onClose,
    this.positionNotifier,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.isCompact = false,
    this.enabled = true,
    bool? stopEnabled,
  }) : stopEnabled = stopEnabled ?? enabled;

  final LampElement lamp;
  final VoidCallback onOpen;
  final VoidCallback onStop;
  final VoidCallback onClose;

  /// Optional external notifier shared with header card / percentage display
  final ValueNotifier<double>? positionNotifier;

  /// Optional drag callbacks to synchronize external movement. 1.7.0: [onDragStart] gets the position where the drag
  /// began (the curtain page sends Open / Close by the direction of the whole drag).
  final ValueChanged<double>? onDragStart;
  final ValueChanged<double>? onDragUpdate;
  final ValueChanged<double>? onDragEnd;

  final bool isCompact;
  final bool enabled;

  /// 1.10.0: the taps (Stop) - [enabled] when not given.
  final bool stopEnabled;

  @override
  State<CurtainScene> createState() => _CurtainSceneState();
}

class _CurtainSceneState extends State<CurtainScene> with SingleTickerProviderStateMixin {
  /// 0.0 = fully open (retracted to sides), 1.0 = fully closed (meeting in center).
  late ValueNotifier<double> _internalNotifier;
  ValueNotifier<double> get _effectiveNotifier => widget.positionNotifier ?? _internalNotifier;

  late final AnimationController _animController;
  Animation<double>? _curtainAnimation;

  bool _isDragging = false;

  int? _lastKnownCurtainState;
  bool? _lastKnownDisplayOn;
  int? _lastKnownPendingValue;
  int? _lastKnownLevel;

  @override
  void initState() {
    super.initState();
    final initialPos = _initialPositionForLamp(widget.lamp);
    _internalNotifier = ValueNotifier<double>(initialPos);
    _lastKnownCurtainState = widget.lamp.curtainState;
    _lastKnownDisplayOn = widget.lamp.displayOn;
    _lastKnownPendingValue = widget.lamp.pendingValue;
    _lastKnownLevel = widget.lamp.level;

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    )..addListener(() {
        if (!_isDragging && _curtainAnimation != null) {
          _effectiveNotifier.value = _curtainAnimation!.value;
        }
      });
  }

  bool _initializedDependencies = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedDependencies) {
      _initializedDependencies = true;
      if (widget.positionNotifier == null) {
        _syncAnimationWithHardwareState(widget.lamp.curtainState ?? kCurtainStop, animate: false);
      }
    }
  }

  @override
  void didUpdateWidget(covariant CurtainScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    final currentCurtainState = widget.lamp.curtainState;
    final currentDisplayOn = widget.lamp.displayOn;
    final currentPending = widget.lamp.pendingValue;
    final currentLevel = widget.lamp.level;

    final stateChanged = currentCurtainState != _lastKnownCurtainState;
    final displayOnChanged = currentDisplayOn != _lastKnownDisplayOn;
    final pendingChanged = currentPending != _lastKnownPendingValue;
    final levelChanged = currentLevel != _lastKnownLevel;

    _lastKnownCurtainState = currentCurtainState;
    _lastKnownDisplayOn = currentDisplayOn;
    _lastKnownPendingValue = currentPending;
    _lastKnownLevel = currentLevel;

    if (widget.positionNotifier == null &&
        !_isDragging &&
        (stateChanged || displayOnChanged || pendingChanged || levelChanged)) {
      _syncAnimationWithHardwareState(widget.lamp.curtainState ?? kCurtainStop, animate: true);
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    _internalNotifier.dispose();
    super.dispose();
  }

  double _initialPositionForLamp(LampElement lamp) {
    if (lamp.curtainState == kCurtainOpen) return 0.0;
    if (lamp.curtainState == kCurtainClose) return 1.0;
    return lamp.displayOn ? 0.0 : 1.0;
  }

  void _syncAnimationWithHardwareState(int curtainState, {required bool animate}) {
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    if (curtainState == kCurtainOpen) {
      if (disableAnimations || !animate) {
        _animController.stop();
        _effectiveNotifier.value = 0.0;
      } else {
        _animateTo(0.0);
      }
    } else if (curtainState == kCurtainClose) {
      if (disableAnimations || !animate) {
        _animController.stop();
        _effectiveNotifier.value = 1.0;
      } else {
        _animateTo(1.0);
      }
    } else {
      _animController.stop();
      if (!animate) {
        _effectiveNotifier.value = widget.lamp.displayOn ? 0.0 : 1.0;
      }
    }
  }

  void _animateTo(double target) {
    final current = _effectiveNotifier.value;
    if ((current - target).abs() < 0.01) return;

    final distance = (target - current).abs();
    final durationMs = (3000 * distance).clamp(600, 3000).toInt();

    _animController.stop();
    _animController.duration = Duration(milliseconds: durationMs);
    _curtainAnimation = Tween<double>(begin: current, end: target).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );
    _animController.forward(from: 0.0);
  }

  void _handleDragStart(DragStartDetails details) {
    if (!widget.enabled) return;
    _animController.stop();
    _isDragging = true;
    widget.onDragStart?.call(_effectiveNotifier.value);
  }

  void _handleLeftHandleDragUpdate(DragUpdateDetails details, double totalTravel) {
    if (!widget.enabled || !_isDragging || totalTravel <= 0) return;
    final dx = details.primaryDelta ?? details.delta.dx;
    final deltaFraction = dx / totalTravel;
    final newPos = (_effectiveNotifier.value + deltaFraction).clamp(0.0, 1.0);
    _effectiveNotifier.value = newPos;
    widget.onDragUpdate?.call(newPos);
  }

  void _handleRightHandleDragUpdate(DragUpdateDetails details, double totalTravel) {
    if (!widget.enabled || !_isDragging || totalTravel <= 0) return;
    final dx = details.primaryDelta ?? details.delta.dx;
    final deltaFraction = -dx / totalTravel;
    final newPos = (_effectiveNotifier.value + deltaFraction).clamp(0.0, 1.0);
    _effectiveNotifier.value = newPos;
    widget.onDragUpdate?.call(newPos);
  }

  void _handleDragEnd(DragEndDetails details) {
    // 1.10.0 (review R-1): a drag that was started always ends - also when [enabled] turned false under the finger
    // (the link dropped, or Stop was tapped): its owner kept "dragging" and stopped following the curtain's status
    if (!_isDragging) return;
    _isDragging = false;

    final finalPos = _effectiveNotifier.value;
    if (widget.onDragEnd != null) {
      widget.onDragEnd!(finalPos);
    } else if (widget.enabled) {
      // recheck RC-6: a disabled scene sends no Stop
      widget.onStop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final sceneHeight = widget.isCompact
        ? 195.0
        : (screenHeight * 0.38).clamp(240.0, 330.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hero Curtain Card
        GestureDetector(
          onTap: widget.stopEnabled ? widget.onStop : null,
          child: Container(
            height: sceneHeight,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(CurtainStyles.sceneRadius),
              boxShadow: CurtainStyles.sceneShadow,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(CurtainStyles.sceneRadius),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final height = constraints.maxHeight;
                  final minBunch = width * 0.15;
                  final halfWidth = width * 0.505;
                  final totalTravel = halfWidth - minBunch;

                  return RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _effectiveNotifier,
                      builder: (context, _) {
                        final pos = _effectiveNotifier.value;
                        final panelWidth = minBunch + totalTravel * pos;

                        // Left handle center: sits on inner drape edge of left panel
                        final leftHandleCenterX = (panelWidth - 10.0).clamp(24.0, width * 0.5 - 24.0);

                        // Right handle center: EXACT SYMMETRIC MIRROR across vertical midline
                        final rightHandleCenterX = width - leftHandleCenterX;

                        final handleY = height * 0.44;
                        const touchWidth = 44.0;
                        const touchHeight = 68.0;

                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // Background window and curtain panels
                            CustomPaint(
                              size: Size(width, height),
                              painter: _CurtainPainter(
                                position: pos,
                                minBunch: minBunch,
                                panelWidth: panelWidth,
                              ),
                            ),

                            // Left Handle
                            Positioned(
                              left: leftHandleCenterX - touchWidth / 2,
                              top: handleY - touchHeight / 2,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragStart: _handleDragStart,
                                onHorizontalDragUpdate: (d) => _handleLeftHandleDragUpdate(d, totalTravel),
                                onHorizontalDragEnd: _handleDragEnd,
                                onHorizontalDragCancel: () => _handleDragEnd(DragEndDetails()),
                                onTap: widget.stopEnabled ? widget.onStop : null,
                                child: Container(
                                  width: touchWidth,
                                  height: touchHeight,
                                  alignment: Alignment.center,
                                  child: const _CurtainHandleWidget(
                                    key: ValueKey('curtain-left-handle'),
                                  ),
                                ),
                              ),
                            ),

                            // Right Handle (perfectly symmetric to left handle)
                            Positioned(
                              left: rightHandleCenterX - touchWidth / 2,
                              top: handleY - touchHeight / 2,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragStart: _handleDragStart,
                                onHorizontalDragUpdate: (d) => _handleRightHandleDragUpdate(d, totalTravel),
                                onHorizontalDragEnd: _handleDragEnd,
                                onHorizontalDragCancel: () => _handleDragEnd(DragEndDetails()),
                                onTap: widget.stopEnabled ? widget.onStop : null,
                                child: Container(
                                  width: touchWidth,
                                  height: touchHeight,
                                  alignment: Alignment.center,
                                  child: const _CurtainHandleWidget(
                                    key: ValueKey('curtain-right-handle'),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Caption under the scene
        Text(
          'Drag a handle to open or close',
          textAlign: TextAlign.center,
          style: CurtainStyles.secondaryStyle.copyWith(
            fontSize: 16,
            color: CurtainStyles.secondaryColor,
          ),
        ),
      ],
    );
  }
}

/// The pill handle on the inner edge of each curtain panel (34x64 with orange vertical bar).
class _CurtainHandleWidget extends StatelessWidget {
  const _CurtainHandleWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 64,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        boxShadow: const [
          BoxShadow(
            color: Color(0x28000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
          BoxShadow(
            color: Color(0x10000000),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Container(
        width: 3.5,
        height: 24,
        decoration: BoxDecoration(
          color: CurtainStyles.primaryOrange,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// Custom painter for the sky, green rolling hills, dark top rail, and pleated curtain panels.
class _CurtainPainter extends CustomPainter {
  const _CurtainPainter({
    required this.position,
    required this.minBunch,
    required this.panelWidth,
  });

  final double position;
  final double minBunch;
  final double panelWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const railHeight = 14.0;

    // 1. Draw Sky Gradient
    final skyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFCDE2EA), // Soft daytime sky blue
          Color(0xFFE4F0F3), // Pale cyan
          Color(0xFFFBF7EA), // Warm horizon cream
        ],
        stops: [0.0, 0.55, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), skyPaint);

    // 2. Draw Rolling Green Hills (Landscape window view)
    // Far hill (sage green)
    final farHillPaint = Paint()..color = const Color(0xFF7CA987);
    final farHillPath = Path()
      ..moveTo(0, h * 0.82)
      ..quadraticBezierTo(w * 0.48, h * 0.68, w, h * 0.77)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(farHillPath, farHillPaint);

    // Near hill (rich meadow green)
    final nearHillPaint = Paint()..color = const Color(0xFF55845E);
    final nearHillPath = Path()
      ..moveTo(0, h * 0.88)
      ..quadraticBezierTo(w * 0.42, h * 0.76, w, h * 0.90)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(nearHillPath, nearHillPaint);

    // 3. Draw Curtain Panels (Left and Right)
    _drawCurtainPanel(canvas, isLeft: true, width: panelWidth, totalHeight: h, railHeight: railHeight);
    _drawCurtainPanel(canvas, isLeft: false, width: panelWidth, totalHeight: h, railHeight: railHeight, screenWidth: w);

    // 4. Draw Dark Curtain Rod / Rail at the top
    _drawCurtainRail(canvas, w, railHeight);
  }

  void _drawCurtainPanel(
    Canvas canvas, {
    required bool isLeft,
    required double width,
    required double totalHeight,
    required double railHeight,
    double screenWidth = 0.0,
  }) {
    if (width <= 0) return;

    final left = isLeft ? 0.0 : (screenWidth - width);
    final rect = Rect.fromLTWH(left, railHeight, width, totalHeight - railHeight);

    // Subtle edge drop shadow onto the window
    final shadowPaint = Paint()
      ..color = const Color(0x1A000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    if (isLeft) {
      canvas.drawRect(Rect.fromLTWH(left + width - 4, railHeight, 6, totalHeight - railHeight), shadowPaint);
    } else {
      canvas.drawRect(Rect.fromLTWH(left - 2, railHeight, 6, totalHeight - railHeight), shadowPaint);
    }

    // Fabric base gradient (warm tan / camel tone)
    final fabricPaint = Paint()
      ..shader = LinearGradient(
        begin: isLeft ? Alignment.centerLeft : Alignment.centerRight,
        end: isLeft ? Alignment.centerRight : Alignment.centerLeft,
        colors: const [
          Color(0xFFCE9B73), // deeper tan at outer drape
          Color(0xFFDAA881), // warm camel body
          Color(0xFFC58E66), // rich contour at inner drape
        ],
        stops: const [0.0, 0.6, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, fabricPaint);

    // Vertical pleats (folds)
    const numPleats = 5;
    final pleatWidth = width / numPleats;

    final highlightPaint = Paint()
      ..color = const Color(0x2EFFFFFF)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    final shadowFoldPaint = Paint()
      ..color = const Color(0x24000000)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < numPleats; i++) {
      final pleatX = left + (i + 0.5) * pleatWidth;
      // Soft vertical highlight along fold crest
      canvas.drawLine(
        Offset(pleatX - 1.5, railHeight + 2),
        Offset(pleatX - 1.5, totalHeight - 2),
        highlightPaint,
      );
      // Soft vertical shadow in fold trough
      canvas.drawLine(
        Offset(pleatX + 2.0, railHeight + 2),
        Offset(pleatX + 2.0, totalHeight - 2),
        shadowFoldPaint,
      );
    }

    // Bottom hem seam
    final hemPaint = Paint()
      ..color = const Color(0x18000000)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(left, totalHeight - 4),
      Offset(left + width, totalHeight - 4),
      hemPaint,
    );
  }

  void _drawCurtainRail(Canvas canvas, double width, double railHeight) {
    // Rail rod
    final rodPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF5A4E46), // top metallic highlight
          Color(0xFF382F2A), // dark rod body
          Color(0xFF241E1A), // bottom shadow
        ],
      ).createShader(Rect.fromLTWH(0, 0, width, railHeight));

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(2, 2, width - 4, railHeight - 2),
        const Radius.circular(3),
      ),
      rodPaint,
    );

    // Left and right mounting brackets / finials
    final finialPaint = Paint()..color = const Color(0xFF2A221E);
    canvas.drawCircle(const Offset(4, 7), 5, finialPaint);
    canvas.drawCircle(Offset(width - 4, 7), 5, finialPaint);
  }

  @override
  bool shouldRepaint(covariant _CurtainPainter oldDelegate) {
    return oldDelegate.position != position ||
        oldDelegate.panelWidth != panelWidth ||
        oldDelegate.minBunch != minBunch;
  }
}
