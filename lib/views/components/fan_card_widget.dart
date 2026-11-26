// fan_card_widget.dart - Fan control card for the Board Details page (Touchmatik app).
// Follows the Touchmatik Fan reference design with full-width surface, rotating fan icon,
// power button, round +/- speed adjustment, and speed indicator dashes.

import 'package:flutter/material.dart';

import '../../controllers/lamp_tiles.dart';
import '../../theme/app_theme.dart';
import '../../theme/device_details_styles.dart';
import 'pressable_feedback.dart';

/// Fixed visual spin rate for the fan animation (3 seconds per full rotation, matching Speed 1).
const Duration kFanSpinDuration = Duration(seconds: 3);

class FanCardWidget extends StatefulWidget {
  const FanCardWidget({
    super.key,
    required this.lamp,
    required this.enabled,
    required this.isDark,
    required this.onToggle,
    required this.onSpeedChange,
    required this.onRename,
  });

  final LampElement lamp;
  final bool enabled;
  final bool isDark;
  final VoidCallback onToggle;
  final ValueChanged<int> onSpeedChange;
  final VoidCallback onRename;

  @override
  State<FanCardWidget> createState() => _FanCardWidgetState();
}

class _FanCardWidgetState extends State<FanCardWidget> {
  late Widget _rotatingFanIcon;
  late bool _lastKnownIsOn;
  late bool _lastKnownIsDark;
  late int _lastKnownAddress;

  @override
  void initState() {
    super.initState();
    _lastKnownIsOn = widget.lamp.displayOn;
    _lastKnownIsDark = widget.isDark;
    _lastKnownAddress = widget.lamp.elementAddress;
    _updateRotatingIcon();
  }

  void _updateRotatingIcon() {
    final cardColor = widget.isDark ? const Color(0xFF242424) : AppColors.pureWhite;
    _rotatingFanIcon = _RotatingFanIcon(
      key: ValueKey('fan-icon-${widget.lamp.elementAddress}'),
      isOn: widget.lamp.displayOn,
      size: 45.0,
      cardColor: cardColor,
      isDark: widget.isDark,
    );
  }

  @override
  void didUpdateWidget(covariant FanCardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final currentIsOn = widget.lamp.displayOn;
    if (_lastKnownIsOn != currentIsOn ||
        _lastKnownIsDark != widget.isDark ||
        _lastKnownAddress != widget.lamp.elementAddress) {
      _lastKnownIsOn = currentIsOn;
      _lastKnownIsDark = widget.isDark;
      _lastKnownAddress = widget.lamp.elementAddress;
      _updateRotatingIcon();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textColor = widget.isDark ? Colors.white : AppColors.deepCharcoal;
    final isFanOn = widget.lamp.displayOn;
    final maxSpeed = widget.lamp.levelMax > 1 ? widget.lamp.levelMax : 5;
    const minSpeed = 1;

    // Current real speed from lamp state: 1..maxSpeed when ON, 0 when OFF
    final currentSpeed = isFanOn ? (widget.lamp.displayValue ?? 1).clamp(minSpeed, maxSpeed) : 0;
    // 1.7.0: the steps are Level Sets - only for a fan whose MAP has a speed the node accepts (else the command
    // engine refused every press); "+" on a fan that is off starts it at speed 1 (1.4.0: slider 0 -> 1), so a
    // lone-value fan (it accepts only OFF on its switch) can be switched on from the card again
    final canStep = widget.enabled && widget.lamp.hasSlider && widget.lamp.levelSetOk;
    final canDecrement = canStep && isFanOn && currentSpeed > minSpeed;
    final canIncrement = canStep && (!isFanOn || currentSpeed < maxSpeed);

    final rawLabel = widget.lamp.label.trim();
    final fanName = (rawLabel.isNotEmpty && !rawLabel.contains('(@0x'))
        ? rawLabel
        : 'Fan ${widget.lamp.deviceNumber > 0 ? widget.lamp.deviceNumber : 1}';

    final powerActive = widget.enabled && isFanOn;
    final powerBgColor = powerActive
        ? AppColors.actionOrange
        : (widget.isDark ? const Color(0xFF383228) : const Color(0xFFF3EDE4));
    final powerIconColor = powerActive
        ? AppColors.pureWhite
        : (widget.isDark ? Colors.white70 : AppColors.deepCharcoal);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        // Responsive scaling for narrow screens (320px)
        final isCompact = availableWidth < 360.0;
        final speedFontSize = isCompact ? 32.0 : 38.0;
        final speedNumberPadding = isCompact ? 16.0 : 28.0;
        final dashWidth = isCompact ? 20.0 : 26.0;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. Top Row: Rotating Icon + Fan Name + Power Button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        _rotatingFanIcon,
                        const SizedBox(width: 12.0),
                        Flexible(
                          child: GestureDetector(
                            onLongPress: widget.onRename,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                fanName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DeviceDetailsTypography.bodyStyle.copyWith(
                                  fontSize: 23, // this font size for the name of the fan
                                  fontWeight: FontWeight.w400,
                                  color: textColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 58.0,
                    height: 58.0,
                    child: Center(
                      child: PressableFeedback(
                        key: ValueKey('fan-power-${widget.lamp.elementAddress}'),
                        semanticLabel: '$fanName, ${isFanOn ? 'on' : 'off'}',
                        pressedScale: 0.94,
                        borderRadius: BorderRadius.circular(27.0),
                        // 1.7.0: a lone-value fan that is off is started at speed 1 (its switch takes only OFF)
                        onTap: widget.enabled
                            ? (!isFanOn && widget.lamp.offOnly && canStep ? () => widget.onSpeedChange(1) : widget.onToggle)
                            : null,
                        child: Container(
                          width: 54.0,
                          height: 54.0,
                          decoration: BoxDecoration(
                            color: powerBgColor,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Icon(
                              Icons.power_settings_new_rounded,
                              size: 28.0,
                              color: powerIconColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14.0),

              // 2. Middle Row: Centered '-' button, speed number, '+' button
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _circleStepButton(
                    icon: Icons.remove,
                    canPress: canDecrement,
                    onPressed: () => widget.onSpeedChange(currentSpeed - 1),
                    keyId: 'minus',
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: speedNumberPadding),
                    child: SizedBox(
                      width: 46.0,
                      child: Text(
                        isFanOn ? '$currentSpeed' : '0',
                        textAlign: TextAlign.center,
                        style: DeviceDetailsTypography.titleStyle.copyWith(
                          fontSize: speedFontSize,
                          fontWeight: FontWeight.w400,
                          color: textColor,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                  _circleStepButton(
                    icon: Icons.add,
                    canPress: canIncrement,
                    onPressed: () => widget.onSpeedChange(isFanOn ? currentSpeed + 1 : minSpeed),
                    keyId: 'plus',
                  ),
                ],
              ),

              const SizedBox(height: 12.0),

              // 3. Bottom Indicator: speed dashes & ON/OFF caption
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int i = 0; i < maxSpeed; i++) ...[
                          if (i > 0) const SizedBox(width: 5.0),
                          Container(
                            width: dashWidth,
                            height: 4.0,
                            decoration: BoxDecoration(
                              color: (isFanOn && i < currentSpeed)
                                  ? AppColors.actionOrange
                                  : (widget.isDark ? const Color(0xFF48443F) : const Color(0xFFE5DDD0)),
                              borderRadius: BorderRadius.circular(2.0),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 7.0),
                    Text(
                      isFanOn ? 'ON' : 'OFF', // this is for the ON/OFF text
                      style: DeviceDetailsTypography.captionStyle.copyWith(
                        fontWeight: FontWeight.w400,
                        letterSpacing: 0.6,
                        color: isFanOn ? AppColors.actionOrange : DeviceDetailsTypography.secondaryColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// R2-11: the name the card shows (never a raw "(@0x0012)" label) - for TalkBack too.
  String get _fanName {
    final raw = widget.lamp.label.trim();
    return (raw.isNotEmpty && !raw.contains('(@0x'))
        ? raw
        : 'Fan ${widget.lamp.deviceNumber > 0 ? widget.lamp.deviceNumber : 1}';
  }

  Widget _circleStepButton({
    required IconData icon,
    required bool canPress,
    required VoidCallback onPressed,
    required String keyId,
  }) {
    final btn = PressableFeedback(
      key: ValueKey('fan-$keyId-${widget.lamp.elementAddress}'),
      // 1.7.0: TalkBack names the button (V2 read only "button")
      semanticLabel: '${keyId == 'plus' ? 'Faster' : 'Slower'}: $_fanName',
      pressedScale: 0.94,
      borderRadius: BorderRadius.circular(22.0),
      onTap: canPress ? onPressed : null,
      child: Container(
        width: 44.0,
        height: 44.0,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: canPress
                ? AppColors.actionOrange
                : (widget.isDark ? const Color(0xFF555555) : const Color(0xFFD6D6D6)),
            width: 1.5,
          ),
        ),
        child: Center(
          child: Icon(
            icon,
            size: 22.0,
            color: canPress
                ? AppColors.actionOrange
                : (widget.isDark ? const Color(0xFF555555) : const Color(0xFFD6D6D6)),
          ),
        ),
      ),
    );

    return Opacity(
      opacity: canPress ? 1.0 : 0.45,
      child: SizedBox(
        width: 48.0,
        height: 48.0,
        child: Center(child: btn),
      ),
    );
  }
}

/// Rotating fan icon using transparent fan_blades.png with stationary center hub.
class _RotatingFanIcon extends StatefulWidget {
  const _RotatingFanIcon({
    super.key,
    required this.isOn,
    required this.size,
    required this.cardColor,
    required this.isDark,
  });

  final bool isOn;
  final double size;
  final Color cardColor;
  final bool isDark;

  @override
  State<_RotatingFanIcon> createState() => _RotatingFanIconState();
}

class _RotatingFanIconState extends State<_RotatingFanIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Widget? _cachedBlades;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: kFanSpinDuration,
    );
    if (widget.isOn) {
      _controller.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      precacheImage(const AssetImage('assets/icons/fan_blades.png'), context);
    }
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reducedMotion && _controller.isAnimating) {
      _controller.stop();
    } else if (!reducedMotion && widget.isOn && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _RotatingFanIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.isOn != oldWidget.isOn) {
      if (widget.isOn) {
        if (!reducedMotion) {
          _controller.repeat();
        }
      } else {
        if (_controller.isAnimating) {
          // Stop with a short ease-out rather than snapping
          _controller.animateTo(
            _controller.value,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
          );
        }
      }
    }
    if (widget.size != oldWidget.size || widget.isDark != oldWidget.isDark) {
      _cachedBlades = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildBlades() {
    final int cacheSize = (widget.size * 3).round();
    final fanColor = widget.isDark ? Colors.white : Colors.black;
    return Image.asset(
      'assets/icons/fan_blades.png',
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      color: fanColor,
      cacheWidth: cacheSize,
      cacheHeight: cacheSize,
      filterQuality: FilterQuality.high,
      excludeFromSemantics: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _cachedBlades ??= _buildBlades();

    final hubSize = (widget.size * 0.14).clamp(5.0, 7.0);
    final fanColor = widget.isDark ? Colors.white : Colors.black;

    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 1. Transparent fan blades: ONLY the blades rotate around center axis
            reducedMotion
                ? _cachedBlades!
                : RotationTransition(
                    turns: _controller,
                    child: _cachedBlades!,
                  ),
            // 2. Stationary central fan hub (fixed in center)
            Container(
              width: hubSize,
              height: hubSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fanColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
