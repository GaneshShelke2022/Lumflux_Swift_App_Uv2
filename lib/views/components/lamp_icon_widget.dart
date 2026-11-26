import 'dart:ui';
import 'package:flutter/material.dart';

class LampIconWidget extends StatelessWidget {
  final bool isOn;
  final double size;

  const LampIconWidget({
    super.key,
    required this.isOn,
    this.size = 24.0,
  });

  @override
  Widget build(BuildContext context) {
    if (!isOn) {
      return Image.asset(
        'assets/icons/LampOFF.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
      );
    }

    // ON state: Shape-following glow using stacked blurred & tinted alpha copies of LampON.png
    // Glow uses exact toggle ON color (AppColors.actionOrange) tightly hugging only the lamp shape.
   const Color darkOrange = Color(0xFFF28C33);

return SizedBox(
  width: size,
  height: size,
  child: Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      // Outer soft ambient glow
      ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 2.8, sigmaY: 2.8),
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(
            darkOrange.withValues(alpha: 0.0),
            BlendMode.srcIn,
          ),
          child: Image.asset(
            'assets/icons/LampON.png',
            width: size * 1.08,
            height: size * 1.08,
            fit: BoxFit.contain,
          ),
        ),
      ),

      // Inner focused glow
      ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 0.1, sigmaY: 0.1),
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(
            darkOrange.withValues(alpha: 0.9),
            BlendMode.srcIn,
          ),
          child: Image.asset(
            'assets/icons/LampON.png',
            width: size * 1.02,
            height: size * 1.02,
            fit: BoxFit.contain,
          ),
        ),
      ),

      // Crisp foreground lamp
      ColorFiltered(
        colorFilter: const ColorFilter.mode(
          Color(0xFFF28C33), // this color is for the center of the lamp where it glow more bright  
          BlendMode.srcIn,
        ),
        child: Image.asset(
          'assets/icons/LampON.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
        ),
      ),
    ],
  ),
);
  }
}
