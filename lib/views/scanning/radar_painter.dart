import 'dart:math' as math;
import 'package:flutter/material.dart';

/// CustomPainter rendering a circular BLE radar with an outer circle,
/// an inner 55% diameter ring, a 90-degree clockwise sweep wedge gradient,
/// a 1px leading edge line, and a solid center dot.
class RadarPainter extends CustomPainter {
  final double sweepAngleRadians;
  final Color primaryColor;
  final Color backgroundColor;

  RadarPainter({
    required this.sweepAngleRadians,
    required this.primaryColor,
    this.backgroundColor = Colors.transparent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    if (radius <= 0) return;

    // 1. Optional background fill
    if (backgroundColor != Colors.transparent) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = backgroundColor
          ..style = PaintingStyle.fill,
      );
    }

    // 2. Outer circle: radial fill with primary at 3-10% opacity
    final outerRadialShader = RadialGradient(
      colors: [
        primaryColor.withValues(alpha: 0.03),
        primaryColor.withValues(alpha: 0.09),
      ],
      stops: const [0.0, 1.0],
    ).createShader(Rect.fromCircle(center: center, radius: radius));

    final outerFillPaint = Paint()
      ..shader = outerRadialShader
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, outerFillPaint);

    // Outer circle faint outline
    final outerOutlinePaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.22)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius, outerOutlinePaint);

    // 3. Inner ring at 55% of outer diameter (radius = radius * 0.55), faint outline
    final innerOutlinePaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.16)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius * 0.55, innerOutlinePaint);

    // Subtle crosshairs for radar grid aesthetic (faint 8% opacity)
    final gridPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.08)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(center.dx - radius, center.dy),
      Offset(center.dx + radius, center.dy),
      gridPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - radius),
      Offset(center.dx, center.dy + radius),
      gridPaint,
    );

    // 4. Sweep wedge: 90 degrees (pi / 2 rad), clockwise, gradient strongest
    // at the leading edge fading to transparent behind it.
    const sweepAngle = math.pi / 2; // 90 degrees
    final sweepShader = SweepGradient(
      startAngle: 0.0,
      endAngle: sweepAngle,
      colors: [
        primaryColor.withValues(alpha: 0.0),
        primaryColor.withValues(alpha: 0.28),
      ],
      stops: const [0.0, 1.0],
      transform: GradientRotation(sweepAngleRadians - sweepAngle),
    ).createShader(Rect.fromCircle(center: center, radius: radius));

    final sweepPaint = Paint()
      ..shader = sweepShader
      ..style = PaintingStyle.fill;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      sweepAngleRadians - sweepAngle,
      sweepAngle,
      true, // Connect to center to form wedge
      sweepPaint,
    );

    // 5. 1px line from center to the leading edge
    final leadingLineEnd = Offset(
      center.dx + radius * math.cos(sweepAngleRadians),
      center.dy + radius * math.sin(sweepAngleRadians),
    );
    final leadingLinePaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.85)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawLine(center, leadingLineEnd, leadingLinePaint);

    // 6. Solid primary center dot ~7px (radius = 3.5px)
    final centerDotPaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, 3.5, centerDotPaint);
  }

  @override
  bool shouldRepaint(covariant RadarPainter oldDelegate) {
    return oldDelegate.sweepAngleRadians != sweepAngleRadians ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.backgroundColor != backgroundColor;
  }
}
