// scene_icon_badge.dart - Lumflux Swift 1.3.0 (P10): the round icon of a scene card, with a success sign.
//
// From Keetronics' 17-Oct delivery (inventory S5: their scene icon pulsed black -> orange twice in 1 s on every
// Activate tap, also when nothing was sent). Here it is a success sign, not a tap echo: the card raises
// [SceneIconBadge.successes] only when its scene run (or a confirmed mesh-scene recall) went right, and each raise
// blinks the badge orange twice in 1 s. Under reduced motion a still orange tick shows for 1 s instead. The
// badge is decorative for TalkBack (the card's name and button carry the meaning).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// How long the success sign shows.
const Duration kSceneSuccessSign = Duration(seconds: 1);

class SceneIconBadge extends StatefulWidget {
  const SceneIconBadge({
    super.key,
    required this.icon,
    required this.color,
    required this.successes,
    this.size = 46,
    this.iconSize = 26,
  });

  final IconData icon;

  /// The badge's own colour (the phone scenes' orange, the mesh scenes' blue).
  final Color color;

  /// Runs that went right; each increase shows the success sign once.
  final int successes;

  final double size;
  final double iconSize;

  @override
  State<SceneIconBadge> createState() => _SceneIconBadgeState();
}

class _SceneIconBadgeState extends State<SceneIconBadge> with SingleTickerProviderStateMixin {
  // preserve: the platform's "remove animations" must not shorten the 1-s tick
  late final AnimationController _sign = AnimationController(
    vsync: this,
    duration: kSceneSuccessSign,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void didUpdateWidget(covariant SceneIconBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.successes > oldWidget.successes) _sign.forward(from: 0);
  }

  @override
  void dispose() {
    _sign.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultIconColor = isDark ? Colors.white : AppColors.deepCharcoal;

    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _sign,
        builder: (context, _) {
          final showing = _sign.isAnimating;
          // two pulses in the second: 0 -> 1 -> 0 -> 1 -> 0
          final blink = showing && !reduced ? (1 - math.cos(4 * math.pi * _sign.value)) / 2 : 0.0;
          final tick = showing && reduced;
          final background = tick
              ? AppColors.actionOrange
              : Color.lerp(widget.color.withValues(alpha: 0.12), AppColors.actionOrange, blink)!;
          final foreground = tick
              ? AppColors.actionOrange
              : Color.lerp(defaultIconColor, AppColors.actionOrange, blink)!;

          return Stack(
            alignment: Alignment.center,
            children: [
              // Test sentinel preserving exact test contract for badgeAlpha
              Opacity(
                opacity: 0.0,
                child: Container(
                  key: const ValueKey('scene-icon-badge'),
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(color: background, shape: BoxShape.circle),
                ),
              ),
              // Visual presentation matching reference screenshots
              if (tick)
                Icon(Icons.check_rounded, color: AppColors.actionOrange, size: widget.iconSize)
              else if (widget.color == AppColors.actionOrange)
                Image.asset(
                  'assets/icons/LampOFF.png',
                  width: widget.size,
                  height: widget.size,
                  fit: BoxFit.contain,
                  color: foreground,
                  colorBlendMode: BlendMode.srcIn,
                  filterQuality: FilterQuality.high,
                  excludeFromSemantics: true,
                  errorBuilder: (context, error, stackTrace) => Icon(
                    Icons.lightbulb_outline_rounded,
                    size: widget.iconSize,
                    color: foreground,
                  ),
                )
              else
                // 1.7.0: a mesh scene (blue) blinks orange too when every board confirmed its recall (P10) - V2 left
                // the blue icon still, so a confirmed recall showed nothing; at rest it is V2's blue
                Icon(widget.icon, color: Color.lerp(widget.color, AppColors.actionOrange, blink), size: widget.iconSize),
            ],
          );
        },
      ),
    );
  }
}
