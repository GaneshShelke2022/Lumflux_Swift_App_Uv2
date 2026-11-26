// feedback_modal.dart - the app's outcome popup (Keetronics 1.7.0+9 copy: their popup standard,
// lib/theme/popup_styles.dart).
// 1.10.0 (30-Oct-2026): SafeArea outside the Dialog (GP-1); the card closes once - a late auto-dismiss timer or a
// second tap no longer pops the page under it (GP-6).
// 1.10.0 (31-Oct-2026, review G-4): the auto-dismiss under a page pushed over the card removes the card's route.

import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../theme/popup_styles.dart';

enum FeedbackVariant { success, error, warning, info, loading }

class FeedbackModalCard extends StatefulWidget {
  final FeedbackVariant variant;
  final String heading;
  final String message;
  final String? primaryButtonText;
  final String? secondaryButtonText;
  final VoidCallback? onDismiss;
  final VoidCallback? onSecondaryPressed;
  final Duration? autoDismissDuration;
  final TextStyle? headingStyle;
  final TextStyle? messageStyle;
  final TextStyle? primaryButtonStyle;
  final TextStyle? secondaryButtonStyle;
  final ThemeData? theme;

  const FeedbackModalCard({
    super.key,
    required this.variant,
    required this.heading,
    required this.message,
    this.primaryButtonText,
    this.secondaryButtonText,
    this.onDismiss,
    this.onSecondaryPressed,
    this.autoDismissDuration,
    this.headingStyle,
    this.messageStyle,
    this.primaryButtonStyle,
    this.secondaryButtonStyle,
    this.theme,
  });

  static Future<T?> show<T>(
    BuildContext context, {
    required FeedbackVariant variant,
    required String heading,
    required String message,
    String? primaryButtonText,
    String? secondaryButtonText,
    VoidCallback? onDismiss,
    VoidCallback? onSecondaryPressed,
    Duration? autoDismissDuration,
    bool barrierDismissible = true,
    TextStyle? headingStyle,
    TextStyle? messageStyle,
    TextStyle? primaryButtonStyle,
    TextStyle? secondaryButtonStyle,
    ThemeData? theme,
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (ctx, anim1, anim2) {
        final card = FeedbackModalCard(
          variant: variant,
          heading: heading,
          message: message,
          primaryButtonText: primaryButtonText,
          secondaryButtonText: secondaryButtonText,
          onDismiss: onDismiss,
          onSecondaryPressed: onSecondaryPressed,
          autoDismissDuration: autoDismissDuration,
          headingStyle: headingStyle,
          messageStyle: messageStyle,
          primaryButtonStyle: primaryButtonStyle,
          secondaryButtonStyle: secondaryButtonStyle,
          theme: theme,
        );
        return theme != null ? Theme(data: theme, child: card) : card;
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        final curvedValue = Curves.easeOutBack.transform(anim1.value);
        return Transform.scale(
          scale: 0.85 + (0.15 * curvedValue),
          child: Opacity(
            opacity: anim1.value.clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<FeedbackModalCard> createState() => _FeedbackModalCardState();
}

class _FeedbackModalCardState extends State<FeedbackModalCard>
    with SingleTickerProviderStateMixin {
  Timer? _dismissTimer;
  late AnimationController _progressController;
  // 1.10.0 (GP-6): set once the card closes (a button, the timer, the barrier or Back)
  bool _closed = false;
  // 1.10.0 (recheck RC-1): the card closed under another page - it is popped once it is the top route again
  bool _popWhenOnTop = false;
  Animation<double>? _routeAnimation;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(
      vsync: this,
      duration: widget.autoDismissDuration ?? const Duration(seconds: 3),
    );

    if (widget.autoDismissDuration != null && widget.variant != FeedbackVariant.loading) {
      _progressController.forward();
      _dismissTimer = Timer(widget.autoDismissDuration!, () {
        if (mounted) {
          _closeModal();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 1.10.0 (GP-6): the barrier or Back closes the route without _closeModal - its exit animation stops the timer
    final route = ModalRoute.of(context);
    final animation = route?.animation;
    if (!identical(animation, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_onRouteStatus);
      _routeAnimation = animation?..addStatusListener(_onRouteStatus);
    }
    // 1.10.0 (recheck RC-1): the page over a closed card has gone (didPopNext rebuilds the route's isCurrent)
    if (_popWhenOnTop && route != null && route.isCurrent) {
      _popWhenOnTop = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && route.isCurrent) Navigator.of(context).pop();
      });
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _dismissTimer?.cancel();
    _progressController.dispose();
    super.dispose();
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse || status == AnimationStatus.dismissed) {
      _closed = true;
      _dismissTimer?.cancel();
    }
  }

  void _closeModal() => _close(widget.onDismiss);

  /// 1.10.0 (GP-6, pre-existing since 1.7.0): closes the card once. The timer used to be cancelled only in
  /// dispose(), after the 250 ms exit animation, so Ok (or the barrier) in the last 250 ms of
  /// [FeedbackModalCard.autoDismissDuration] let the timer pop the page UNDER the card as well (the edit-scene
  /// "Great!" popped the Scenes page). A second tap during the exit animation did the same.
  void _close(VoidCallback? then) {
    if (_closed) return;
    _closed = true;
    _dismissTimer?.cancel();
    final route = ModalRoute.of(context);
    // only our own route: popped while it is the top one; 1.10.0 (review G-4): under another page it is popped once
    // that page has gone (it stayed behind it with dead Ok / secondary buttons). Recheck RC-1: not removed at once -
    // that completed the card's Future under the other page, and an awaiting caller (the edit-scene "Great!", then
    // pop) closed the page on top instead of the editor.
    if (route == null || route.isCurrent) {
      Navigator.of(context).pop();
    } else if (route.isActive) {
      _popWhenOnTop = true;
    }
    then?.call();
  }

  @override
  Widget build(BuildContext context) {
    Color iconColor;
    Color iconBgColor;
    IconData iconData;

    switch (widget.variant) {
      case FeedbackVariant.success:
        iconColor = AppColors.successGreen;
        iconBgColor = AppColors.statusSuccessBg;
        iconData = Icons.check_circle_rounded;
        break;
      case FeedbackVariant.error:
        iconColor = AppColors.dangerRed;
        iconBgColor = AppColors.statusDisconnectedBg;
        iconData = Icons.cancel_rounded;
        break;
      case FeedbackVariant.warning:
        iconColor = AppColors.warningOrange;
        iconBgColor = AppColors.statusWarningBg;
        iconData = Icons.warning_amber_rounded;
        break;
      case FeedbackVariant.info:
        iconColor = AppColors.infoBlue;
        iconBgColor = AppColors.statusInfoBg;
        iconData = Icons.info_rounded;
        break;
      case FeedbackVariant.loading:
        iconColor = AppColors.actionOrange;
        iconBgColor = AppColors.statusLoadingBg;
        iconData = Icons.sync_rounded;
        break;
    }

    final primaryBtnText = widget.primaryButtonText ?? (widget.variant == FeedbackVariant.loading ? 'Cancel' : 'Ok');

    final effectiveHeadingStyle = PopupStyles.popupTitleStyle.copyWith(
      color: widget.headingStyle?.color ??
          (widget.variant == FeedbackVariant.error ? AppColors.dangerRed : AppColors.deepCharcoal),
    );
    final effectiveMessageStyle = PopupStyles.popupSubtitleStyle.copyWith(
      color: widget.messageStyle?.color ?? AppColors.deepCharcoal,
    );
    final effectivePrimaryStyle = PopupStyles.popupButtonStyle.copyWith(
      color: widget.primaryButtonStyle?.color ?? AppColors.pureWhite,
    );
    final effectiveSecondaryStyle = PopupStyles.popupButtonStyle.copyWith(
      color: widget.secondaryButtonStyle?.color ?? AppColors.deepCharcoal,
    );

    final mediaQuery = MediaQuery.of(context);
    final clampedScaler = mediaQuery.textScaler.clamp(maxScaleFactor: PopupStyles.maxTextScale);
    final screenWidth = mediaQuery.size.width;
    final dialogWidth = (screenWidth - 48.0).clamp(0.0, PopupStyles.maxDialogWidth);
    final maxHeight = mediaQuery.size.height * PopupStyles.maxHeightFactor;

    final primaryButton = ElevatedButton(
      onPressed: _closeModal,
      style: ElevatedButton.styleFrom(
        backgroundColor: widget.variant == FeedbackVariant.error
            ? AppColors.dangerRed
            : AppColors.actionOrange,
        foregroundColor: AppColors.pureWhite,
        minimumSize: const Size(PopupStyles.buttonMinWidth, PopupStyles.buttonMinHeight),
        padding: const EdgeInsets.symmetric(
          horizontal: PopupStyles.buttonHorizontalPadding,
          vertical: PopupStyles.buttonVerticalPadding,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PopupStyles.feedbackButtonRadius),
        ),
        elevation: 2,
        shadowColor: (widget.variant == FeedbackVariant.error
                ? AppColors.dangerRed
                : AppColors.actionOrange)
            .withValues(alpha: 0.3),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          primaryBtnText,
          maxLines: 1,
          style: effectivePrimaryStyle,
        ),
      ),
    );

    // 1.10.0 (30-Oct-2026, GP-1): SafeArea OUTSIDE the Dialog, as Keetronics' own AppTextInputDialog does it.
    // The Keetronics 1.7.0+9 copy had it inside: the status bar and the navigation bar padded the white card and
    // pushed the countdown line down from the card's top edge.
    return MediaQuery(
      data: mediaQuery.copyWith(textScaler: clampedScaler),
      child: SafeArea(
        child: Dialog(
          backgroundColor: AppColors.pureWhite,
          surfaceTintColor: Colors.transparent,
          elevation: 10,
          shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(PopupStyles.cornerRadius),
          ),
          insetPadding: PopupStyles.insetPadding,
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: dialogWidth,
              maxHeight: maxHeight,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Auto-dismiss indicator line
                  if (widget.autoDismissDuration != null && widget.variant != FeedbackVariant.loading)
                    AnimatedBuilder(
                      animation: _progressController,
                      builder: (context, child) {
                        return ClipRRect(
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(PopupStyles.cornerRadius)),
                          child: LinearProgressIndicator(
                            value: 1.0 - _progressController.value,
                            backgroundColor: Colors.transparent,
                            valueColor: AlwaysStoppedAnimation<Color>(iconColor.withValues(alpha: 0.5)),
                            minHeight: 4,
                          ),
                        );
                      },
                    ),

                  Padding(
                    padding: PopupStyles.innerPadding,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Animated Top Circular Icon Header
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: iconBgColor,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: iconColor.withValues(alpha: 0.15),
                                blurRadius: 16,
                                spreadRadius: 2,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: widget.variant == FeedbackVariant.loading
                              ? Padding(
                                  padding: const EdgeInsets.all(18.0),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                    color: iconColor,
                                  ),
                                )
                              : Icon(
                                  iconData,
                                  size: 42,
                                  color: iconColor,
                                ),
                        ),
                        const SizedBox(height: PopupStyles.titleToContentGap),

                        // Heading
                        Text(
                          widget.heading,
                          textAlign: TextAlign.center,
                          style: effectiveHeadingStyle,
                        ),
                        const SizedBox(height: PopupStyles.titleToContentGap),

                        // Description Message
                        Text(
                          widget.message,
                          textAlign: TextAlign.center,
                          style: effectiveMessageStyle,
                        ),
                        const SizedBox(height: PopupStyles.contentToButtonsGap),

                        // Action Buttons
                        if (widget.secondaryButtonText == null)
                          Center(child: primaryButton)
                        else
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final fitOneLine = PopupStyles.buttonsFitOnOneLine(
                                context: context,
                                label1: widget.secondaryButtonText!,
                                label2: primaryBtnText,
                                style: PopupStyles.popupButtonStyle,
                                availableWidth: constraints.maxWidth,
                                buttonHorizontalPadding: PopupStyles.buttonHorizontalPadding,
                                minButtonWidth: PopupStyles.buttonMinWidth,
                                spacing: PopupStyles.buttonSpacing,
                              );

                              final secondaryButton = OutlinedButton(
                                // 1.10.0 (GP-6): once, like the primary button
                                onPressed: () => _close(widget.onSecondaryPressed),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.deepCharcoal,
                                  side: const BorderSide(color: Color(0xFFEFE8DE), width: 1.5),
                                  minimumSize: const Size(PopupStyles.buttonMinWidth, PopupStyles.buttonMinHeight),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: PopupStyles.buttonHorizontalPadding,
                                    vertical: PopupStyles.buttonVerticalPadding,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(PopupStyles.feedbackButtonRadius),
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    widget.secondaryButtonText!,
                                    maxLines: 1,
                                    style: effectiveSecondaryStyle,
                                  ),
                                ),
                              );

                              if (!fitOneLine) {
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    primaryButton, // primary action on top!
                                    const SizedBox(height: PopupStyles.buttonSpacing),
                                    secondaryButton,
                                  ],
                                );
                              }

                              return Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  secondaryButton,
                                  const SizedBox(width: PopupStyles.buttonSpacing),
                                  primaryButton,
                                ],
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showFeedbackModal(
  BuildContext context, {
  required FeedbackVariant variant,
  required String heading,
  required String message,
  String? primaryButtonText,
  String? secondaryButtonText,
  VoidCallback? onDismiss,
  VoidCallback? onSecondaryPressed,
  Duration? autoDismissDuration,
  TextStyle? headingStyle,
  TextStyle? messageStyle,
  TextStyle? primaryButtonStyle,
  TextStyle? secondaryButtonStyle,
  ThemeData? theme,
}) {
  return FeedbackModalCard.show(
    context,
    variant: variant,
    heading: heading,
    message: message,
    primaryButtonText: primaryButtonText,
    secondaryButtonText: secondaryButtonText,
    onDismiss: onDismiss,
    onSecondaryPressed: onSecondaryPressed,
    autoDismissDuration: autoDismissDuration,
    headingStyle: headingStyle,
    messageStyle: messageStyle,
    primaryButtonStyle: primaryButtonStyle,
    secondaryButtonStyle: secondaryButtonStyle,
    theme: theme,
  );
}
