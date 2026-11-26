import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// Display modes for the icon badge widget
enum AppIconBadgeDisplayMode { badge, bare, dot }

/// Reusable icon badge widget matching the brand style guide
/// Supports display modes: badge (with background), bare (icon only), or status dot
class AppIconBadge extends StatelessWidget {
  final IconData icon;
  final Widget? child;
  final bool isActive;
  final double size;
  final double iconSize;
  final Color? backgroundColor;
  final Color? iconColor;
  final BoxShape shape;
  final double borderRadius;
  final AppIconBadgeDisplayMode displayMode;

  const AppIconBadge({
    super.key,
    this.icon = Icons.circle,
    this.child,
    this.isActive = false,
    this.size = 40,
    this.iconSize = 20,
    this.backgroundColor,
    this.iconColor,
    this.shape = BoxShape.circle,
    this.borderRadius = 12,
    this.displayMode = AppIconBadgeDisplayMode.badge,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveIconColor = iconColor ??
        (isActive ? AppColors.actionOrange : AppColors.deepCharcoal);

    // For bare mode, just render the icon
    if (displayMode == AppIconBadgeDisplayMode.bare) {
      return Icon(
        icon,
        size: iconSize,
        color: effectiveIconColor,
      );
    }

    // For dot mode, render a tiny circular status indicator
    if (displayMode == AppIconBadgeDisplayMode.dot) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: isActive ? AppColors.actionOrange : AppColors.mediumGray,
          shape: BoxShape.circle,
        ),
      );
    }

    // Default badge mode: icon with background container
    final effectiveBgColor = backgroundColor ??
        (isActive ? AppColors.softShield : const Color(0xFFF3EDE4));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: effectiveBgColor,
        shape: shape,
        borderRadius: shape == BoxShape.rectangle ? BorderRadius.circular(borderRadius) : null,
        border: Border.all(
          color: isActive ? AppColors.actionOrange.withValues(alpha: 0.3) : const Color(0xFFE5DDD0),
          width: 1,
        ),
      ),
      child: Center(
        child: child ??
            Icon(
              icon,
              size: iconSize,
              color: effectiveIconColor,
            ),
      ),
    );
  }
}
