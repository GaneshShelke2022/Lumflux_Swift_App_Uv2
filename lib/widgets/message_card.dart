import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum AppMessageVariant { success, error, warning, info, loading }

class AppMessageCard extends StatelessWidget {
  final AppMessageVariant variant;
  final String message;
  final String? title;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onClose;
  final double? progress;
  final String? progressText;
  final EdgeInsetsGeometry? margin;
  final bool compact;
  final TextStyle? titleStyle;
  final TextStyle? messageStyle;
  final TextStyle? actionStyle;

  const AppMessageCard({
    super.key,
    required this.variant,
    required this.message,
    this.title,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.onClose,
    this.progress,
    this.progressText,
    this.margin,
    this.compact = false,
    this.titleStyle,
    this.messageStyle,
    this.actionStyle,
  });

  @override
  Widget build(BuildContext context) {
    Color primaryColor;
    Color bgColor;
    Color borderColor;
    IconData defaultIcon;

    switch (variant) {
      case AppMessageVariant.success:
        primaryColor = AppColors.successGreen;
        bgColor = AppColors.statusSuccessBg;
        borderColor = AppColors.successGreen.withValues(alpha: 0.3);
        defaultIcon = Icons.check_circle_outline_rounded;
        break;
      case AppMessageVariant.error:
        primaryColor = AppColors.dangerRed;
        bgColor = AppColors.statusDisconnectedBg;
        borderColor = AppColors.dangerRed.withValues(alpha: 0.3);
        defaultIcon = Icons.error_outline_rounded;
        break;
      case AppMessageVariant.warning:
        primaryColor = AppColors.warningOrange;
        bgColor = AppColors.statusWarningBg;
        borderColor = AppColors.warningOrange.withValues(alpha: 0.3);
        defaultIcon = Icons.warning_amber_rounded;
        break;
      case AppMessageVariant.info:
        primaryColor = AppColors.infoBlue;
        bgColor = AppColors.statusInfoBg;
        borderColor = AppColors.infoBlue.withValues(alpha: 0.3);
        defaultIcon = Icons.info_outline_rounded;
        break;
      case AppMessageVariant.loading:
        primaryColor = AppColors.actionOrange;
        bgColor = AppColors.statusLoadingBg;
        borderColor = AppColors.actionOrange.withValues(alpha: 0.3);
        defaultIcon = Icons.sync_rounded;
        break;
    }

    final displayIcon = icon ?? defaultIcon;
    final paddingVertical = compact ? 10.0 : 14.0;
    final paddingHorizontal = compact ? 12.0 : 16.0;

    return Container(
      margin: margin ?? const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: primaryColor.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: paddingVertical,
                horizontal: paddingHorizontal,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Icon container
                  Container(
                    width: compact ? 32 : 38,
                    height: compact ? 32 : 38,
                    decoration: BoxDecoration(
                      color: AppColors.pureWhite,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: primaryColor.withValues(alpha: 0.12),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: variant == AppMessageVariant.loading && progress == null
                        ? Padding(
                            padding: EdgeInsets.all(compact ? 7.0 : 9.0),
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: primaryColor,
                            ),
                          )
                        : Icon(
                            displayIcon,
                            size: compact ? 18 : 22,
                            color: primaryColor,
                          ),
                  ),
                  const SizedBox(width: 12),

                  // Text content
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (title != null && title!.isNotEmpty) ...[
                          Text(
                            title!,
                            style: titleStyle ??
                                TextStyle(
                                  fontSize: compact ? 13 : 14,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.deepCharcoal,
                                ),
                          ),
                          const SizedBox(height: 2),
                        ],
                        Text(
                          message,
                          style: messageStyle ??
                              TextStyle(
                                fontSize: compact ? 12 : 13,
                                fontWeight: FontWeight.w500,
                                color: AppColors.deepCharcoal,
                                height: 1.35,
                              ),
                        ),
                      ],
                    ),
                  ),

                  // Action button
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: onAction,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: AppColors.pureWhite,
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 12 : 16,
                          vertical: compact ? 6 : 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        elevation: 0,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        actionLabel!,
                        style: actionStyle ??
                            TextStyle(
                              fontSize: compact ? 11 : 12,
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                  ],

                  // Close button
                  if (onClose != null) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      color: AppColors.mediumGray,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      onPressed: onClose,
                    ),
                  ],
                ],
              ),
            ),

            // Progress bar if present
            if (progress != null || (variant == AppMessageVariant.loading && progressText != null)) ...[
              if (progressText != null && progressText!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 16, bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        progressText!,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.mediumGray,
                        ),
                      ),
                      if (progress != null)
                        Text(
                          '${(progress! * 100).toInt()}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: primaryColor,
                          ),
                        ),
                    ],
                  ),
                ),
              LinearProgressIndicator(
                value: progress,
                backgroundColor: primaryColor.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
                minHeight: 3,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
