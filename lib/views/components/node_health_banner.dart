// node_health_banner.dart - Lumflux Swift 1.1.0 (V0.6.0): the banner a board shows when its health is
// not ok (design 4.8): Re-add for stale / mismatch / left the mesh, Finish setup for an incomplete
// configuration, information only for dropped devices and key presses that go to another phone.

import 'package:flutter/material.dart';

import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';

class NodeHealthBanner extends StatelessWidget {
  const NodeHealthBanner({
    super.key,
    required this.banner,
    this.onAction,
    this.busy = false,
    this.textStyle,
    this.actionStyle,
  });

  final NodeBanner banner;

  /// Re-add / Finish setup was pressed (the button is hidden for an information banner).
  final VoidCallback? onAction;

  /// A re-add or setup is running: the button is disabled.
  final bool busy;

  final TextStyle? textStyle;
  final TextStyle? actionStyle;

  String? get _actionText {
    switch (banner.action) {
      case NodeBannerAction.reAdd:
        return 'Re-add';
      case NodeBannerAction.finishSetup:
        return 'Finish setup';
      case NodeBannerAction.none:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final warning = banner.warning;
    final action = _actionText;
    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.spaceMD),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: warning ? AppColors.statusWarningBg : AppColors.statusInfoBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: warning ? const Color(0xFFFFB74D) : const Color(0xFF90CAF9)),
      ),
      child: Row(
        children: [
          Icon(warning ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
              color: warning ? AppColors.warningOrange : AppColors.infoBlue, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              banner.text,
              style: textStyle ??
                  const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppColors.deepCharcoal),
            ),
          ),
          if (action != null && onAction != null)
            TextButton(
              onPressed: busy ? null : onAction,
              child: Text(action, style: actionStyle ?? const TextStyle(fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );
  }
}
