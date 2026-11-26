// confirmation_dialog.dart - the app's confirmation and text-input popups (Keetronics 1.7.0+9 copy: their popup
// standard, lib/theme/popup_styles.dart).
// 1.10.0 (30-Oct-2026): AppConfirmationDialog's SafeArea moved outside the Dialog, as their AppTextInputDialog has
// it (GP-1); the rename field saves on the keyboard's Done key (GP-12).

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../theme/popup_styles.dart';

class AppConfirmationDialog extends StatelessWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool isDangerous;
  final IconData? icon;
  final TextStyle? titleStyle;
  final TextStyle? messageStyle;
  final TextStyle? cancelStyle;
  final TextStyle? confirmStyle;
  final ThemeData? theme;

  const AppConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Confirm',
    this.cancelLabel = 'Cancel',
    this.isDangerous = false,
    this.icon,
    this.titleStyle,
    this.messageStyle,
    this.cancelStyle,
    this.confirmStyle,
    this.theme,
  });

  static Future<bool?> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool isDangerous = false,
    IconData? icon,
    TextStyle? titleStyle,
    TextStyle? messageStyle,
    TextStyle? cancelStyle,
    TextStyle? confirmStyle,
    ThemeData? theme,
  }) {
    return showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) {
        return AppConfirmationDialog(
          title: title,
          message: message,
          confirmLabel: confirmLabel,
          cancelLabel: cancelLabel,
          isDangerous: isDangerous,
          icon: icon,
          titleStyle: titleStyle,
          messageStyle: messageStyle,
          cancelStyle: cancelStyle,
          confirmStyle: confirmStyle,
          theme: theme,
        );
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        final curvedValue = Curves.easeOutCubic.transform(anim1.value);
        return Transform.scale(
          scale: 0.88 + (0.12 * curvedValue),
          child: Opacity(
            opacity: anim1.value.clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final actionColor = isDangerous ? AppColors.dangerRed : AppColors.actionOrange;
    final displayIcon = icon ?? (isDangerous ? Icons.warning_amber_rounded : Icons.help_outline_rounded);

    final effectiveTitleStyle = PopupStyles.popupTitleStyle.copyWith(
      color: titleStyle?.color ?? AppColors.deepCharcoal,
    );
    final effectiveMessageStyle = PopupStyles.popupSubtitleStyle.copyWith(
      color: messageStyle?.color ?? AppColors.deepCharcoal,
    );
    final effectiveCancelStyle = PopupStyles.popupButtonStyle.copyWith(
      color: cancelStyle?.color ?? AppColors.mediumGray,
    );
    final effectiveConfirmStyle = PopupStyles.popupButtonStyle.copyWith(
      color: confirmStyle?.color ?? AppColors.pureWhite,
    );

    final mediaQuery = MediaQuery.of(context);
    final clampedScaler = mediaQuery.textScaler.clamp(maxScaleFactor: PopupStyles.maxTextScale);
    final screenWidth = mediaQuery.size.width;
    final dialogWidth = (screenWidth - 48.0).clamp(0.0, PopupStyles.maxDialogWidth);
    final maxHeight = mediaQuery.size.height * PopupStyles.maxHeightFactor;

    // 1.10.0 (30-Oct-2026, GP-1): SafeArea OUTSIDE the Dialog, the order of Keetronics' own AppTextInputDialog.
    // The Keetronics 1.7.0+9 copy had it inside: a Dialog keeps the padding, so the status bar and the navigation
    // bar were added inside the white card, above the title and below the buttons.
    final dialog = MediaQuery(
      data: mediaQuery.copyWith(textScaler: clampedScaler),
      child: SafeArea(
        child: Dialog(
          backgroundColor: AppColors.pureWhite,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PopupStyles.cornerRadius)),
          insetPadding: PopupStyles.insetPadding,
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: dialogWidth,
              maxHeight: maxHeight,
            ),
            child: SingleChildScrollView(
              padding: PopupStyles.innerPadding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: actionColor.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(displayIcon, color: actionColor, size: 24),
                      ),
                      const SizedBox(width: 14),
                      Flexible(
                        child: Text(
                          title,
                          style: effectiveTitleStyle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: PopupStyles.titleToContentGap),
                  Text(
                    message,
                    style: effectiveMessageStyle,
                  ),
                  const SizedBox(height: PopupStyles.contentToButtonsGap),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final fitOneLine = PopupStyles.buttonsFitOnOneLine(
                        context: context,
                        label1: cancelLabel,
                        label2: confirmLabel,
                        style: PopupStyles.popupButtonStyle,
                        availableWidth: constraints.maxWidth,
                        buttonHorizontalPadding: PopupStyles.buttonHorizontalPadding,
                        minButtonWidth: PopupStyles.buttonMinWidth,
                        spacing: PopupStyles.buttonSpacing,
                      );

                      final cancelButton = TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.mediumGray,
                          minimumSize: const Size(PopupStyles.buttonMinWidth, PopupStyles.buttonMinHeight),
                          padding: const EdgeInsets.symmetric(
                            horizontal: PopupStyles.buttonHorizontalPadding,
                            vertical: PopupStyles.buttonVerticalPadding,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(PopupStyles.buttonRadius),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            cancelLabel,
                            maxLines: 1,
                            style: effectiveCancelStyle,
                          ),
                        ),
                      );

                      final confirmButton = ElevatedButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: actionColor,
                          foregroundColor: AppColors.pureWhite,
                          minimumSize: const Size(PopupStyles.buttonMinWidth, PopupStyles.buttonMinHeight),
                          padding: const EdgeInsets.symmetric(
                            horizontal: PopupStyles.buttonHorizontalPadding,
                            vertical: PopupStyles.buttonVerticalPadding,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(PopupStyles.buttonRadius),
                          ),
                          elevation: 0,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            confirmLabel,
                            maxLines: 1,
                            style: effectiveConfirmStyle,
                          ),
                        ),
                      );

                      if (!fitOneLine) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            confirmButton, // primary action on top!
                            const SizedBox(height: PopupStyles.buttonSpacing),
                            cancelButton,
                          ],
                        );
                      }

                      return Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          cancelButton,
                          const SizedBox(width: PopupStyles.buttonSpacing),
                          confirmButton,
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return theme != null ? Theme(data: theme!, child: dialog) : dialog;
  }
}

class AppTextInputDialog extends StatefulWidget {
  final String title;
  final String? initialText;
  final String labelText;
  final String confirmLabel;
  final String cancelLabel;
  final TextStyle? titleStyle;
  final TextStyle? confirmStyle;
  final TextStyle? cancelStyle;
  final ThemeData? theme;

  const AppTextInputDialog({
    super.key,
    required this.title,
    this.initialText,
    required this.labelText,
    this.confirmLabel = 'Save',
    this.cancelLabel = 'Cancel',
    this.titleStyle,
    this.confirmStyle,
    this.cancelStyle,
    this.theme,
  });

  static Future<String?> show(
    BuildContext context, {
    required String title,
    String? initialText,
    required String labelText,
    String confirmLabel = 'Save',
    String cancelLabel = 'Cancel',
    TextStyle? titleStyle,
    TextStyle? confirmStyle,
    TextStyle? cancelStyle,
    ThemeData? theme,
  }) {
    return showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) {
        return AppTextInputDialog(
          title: title,
          initialText: initialText,
          labelText: labelText,
          confirmLabel: confirmLabel,
          cancelLabel: cancelLabel,
          titleStyle: titleStyle,
          confirmStyle: confirmStyle,
          cancelStyle: cancelStyle,
          theme: theme,
        );
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        final curvedValue = Curves.easeOutCubic.transform(anim1.value);
        return Transform.scale(
          scale: 0.88 + (0.12 * curvedValue),
          child: Opacity(
            opacity: anim1.value.clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<AppTextInputDialog> createState() => _AppTextInputDialogState();
}

class _AppTextInputDialogState extends State<AppTextInputDialog> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Save (the button or the keyboard's Done): the trimmed name; an empty one is ignored.
  void _save(BuildContext context) {
    final trimmed = _controller.text.trim();
    if (trimmed.isNotEmpty) {
      Navigator.pop(context, trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveTitleStyle = PopupStyles.popupTitleStyle.copyWith(
      color: widget.titleStyle?.color ?? AppColors.deepCharcoal,
    );
    final effectiveCancelStyle = PopupStyles.popupButtonStyle.copyWith(
      color: widget.cancelStyle?.color ?? AppColors.mediumGray,
    );
    final effectiveConfirmStyle = PopupStyles.popupButtonStyle.copyWith(
      color: widget.confirmStyle?.color ?? AppColors.pureWhite,
    );

    final mediaQuery = MediaQuery.of(context);
    final clampedScaler = mediaQuery.textScaler.clamp(maxScaleFactor: PopupStyles.maxTextScale);
    final screenWidth = mediaQuery.size.width;
    final dialogWidth = (screenWidth - 48.0).clamp(0.0, PopupStyles.maxDialogWidth);
    final viewInsetsBottom = mediaQuery.viewInsets.bottom;
    final availableHeight = mediaQuery.size.height - viewInsetsBottom;
    final maxHeight = availableHeight * PopupStyles.maxHeightFactor;

    final dialog = MediaQuery(
      data: mediaQuery.copyWith(textScaler: clampedScaler),
      child: SafeArea(
        child: Dialog(
          backgroundColor: AppColors.pureWhite,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PopupStyles.cornerRadius)),
          insetPadding: PopupStyles.insetPadding,
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: dialogWidth,
              maxHeight: maxHeight,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: effectiveTitleStyle,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _controller,
                    autofocus: true,
                    // 1.10.0 (GP-12): the keyboard's Done key saves, as the Save button does
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(context),
                    cursorColor: AppColors.actionOrange,
                    style: PopupStyles.popupSubtitleStyle.copyWith(
                      color: AppColors.deepCharcoal,
                    ),
                    decoration: InputDecoration(
                      labelText: widget.labelText,
                      labelStyle: PopupStyles.popupLabelStyle.copyWith(
                        color: AppColors.mediumGray,
                      ),
                      floatingLabelStyle: PopupStyles.popupLabelStyle.copyWith(
                        color: AppColors.actionOrange,
                      ),
                      focusedBorder: const UnderlineInputBorder(
                        borderSide: BorderSide(color: AppColors.actionOrange, width: 2),
                      ),
                      enabledBorder: const UnderlineInputBorder(
                        borderSide: BorderSide(color: Color(0xFFEFE8DE)),
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
                    ),
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                      builder: (context, constraints) {
                        final fitOneLine = PopupStyles.buttonsFitOnOneLine(
                          context: context,
                          label1: widget.cancelLabel,
                          label2: widget.confirmLabel,
                          style: PopupStyles.popupButtonStyle,
                          availableWidth: constraints.maxWidth,
                          buttonHorizontalPadding: PopupStyles.buttonHorizontalPadding,
                          minButtonWidth: PopupStyles.buttonMinWidth,
                          spacing: PopupStyles.buttonSpacing,
                        );

                        final cancelButton = TextButton(
                          onPressed: () => Navigator.pop(context),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.mediumGray,
                            minimumSize: const Size(PopupStyles.buttonMinWidth, PopupStyles.buttonMinHeight),
                            padding: const EdgeInsets.symmetric(
                              horizontal: PopupStyles.buttonHorizontalPadding,
                              vertical: PopupStyles.buttonVerticalPadding,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(PopupStyles.buttonRadius),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.cancelLabel,
                              maxLines: 1,
                              style: effectiveCancelStyle,
                            ),
                          ),
                        );

                        final confirmButton = ElevatedButton(
                          onPressed: () => _save(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.actionOrange,
                            foregroundColor: AppColors.pureWhite,
                            minimumSize: const Size(PopupStyles.buttonMinWidth, PopupStyles.buttonMinHeight),
                            padding: const EdgeInsets.symmetric(
                              horizontal: PopupStyles.buttonHorizontalPadding,
                              vertical: PopupStyles.buttonVerticalPadding,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(PopupStyles.buttonRadius),
                            ),
                            elevation: 0,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.confirmLabel,
                              maxLines: 1,
                              style: effectiveConfirmStyle,
                            ),
                          ),
                        );

                        if (!fitOneLine) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              confirmButton, // primary action on top!
                              const SizedBox(height: PopupStyles.buttonSpacing),
                              cancelButton,
                            ],
                          );
                        }

                        return Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            cancelButton,
                            const SizedBox(width: PopupStyles.buttonSpacing),
                            confirmButton,
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

    return widget.theme != null ? Theme(data: widget.theme!, child: dialog) : dialog;
  }
}
