// app_toast.dart - the app's bottom toast (Keetronics 1.7.0+9 copy: their look, a 2-line message).
// 1.10.0 (31-Oct-2026, review F-3 / D12 GP-8): [AppToast.show] messageMaxLines - 2 by default (their look); an Input
// Node TEST's toast passes more so its result lines are not cut.

import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum AppToastVariant { success, error, warning, info }

class AppToast {
  static OverlayEntry? _currentEntry;
  static Timer? _timer;

  static void show(
    BuildContext context, {
    required String message,
    String? title,
    AppToastVariant variant = AppToastVariant.success,
    Duration duration = const Duration(seconds: 3),
    VoidCallback? onAction,
    String? actionLabel,
    TextStyle? messageStyle,
    TextStyle? titleStyle,
    TextStyle? actionStyle,
    ThemeData? theme,
    int messageMaxLines = 2,
  }) {
    _dismissCurrent();

    final overlayState = Overlay.of(context);

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) {
        final widget = _ToastWidget(
          message: message,
          title: title,
          variant: variant,
          duration: duration,
          actionLabel: actionLabel,
          onAction: onAction,
          messageStyle: messageStyle,
          titleStyle: titleStyle,
          actionStyle: actionStyle,
          messageMaxLines: messageMaxLines,
          onDismiss: () {
            if (_currentEntry == entry) {
              _dismissCurrent();
            }
          },
        );
        return theme != null ? Theme(data: theme, child: widget) : widget;
      },
    );

    _currentEntry = entry;
    overlayState.insert(entry);

    _timer = Timer(duration + const Duration(milliseconds: 400), () {
      if (_currentEntry == entry) {
        _dismissCurrent();
      }
    });
  }

  static void _dismissCurrent() {
    _timer?.cancel();
    _timer = null;
    _currentEntry?.remove();
    _currentEntry = null;
  }
}

class _ToastWidget extends StatefulWidget {
  final String message;
  final String? title;
  final AppToastVariant variant;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onDismiss;
  final TextStyle? messageStyle;
  final TextStyle? titleStyle;
  final TextStyle? actionStyle;
  final int messageMaxLines;

  const _ToastWidget({
    required this.message,
    this.title,
    required this.variant,
    required this.duration,
    this.actionLabel,
    this.onAction,
    required this.onDismiss,
    this.messageStyle,
    this.titleStyle,
    this.actionStyle,
    this.messageMaxLines = 2,
  });

  @override
  State<_ToastWidget> createState() => _ToastWidgetState();
}

class _ToastWidgetState extends State<_ToastWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<Offset> _offsetAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _offsetAnimation = Tween<Offset>(
      begin: const Offset(0, 0.4),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

    _fadeAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeIn);

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _dismiss() async {
    await _controller.reverse();
    widget.onDismiss();
  }

  @override
  Widget build(BuildContext context) {
    Color primaryColor;
    Color bgColor;
    IconData iconData;

    switch (widget.variant) {
      case AppToastVariant.success:
        primaryColor = AppColors.successGreen;
        bgColor = AppColors.pureWhite;
        iconData = Icons.check_circle_rounded;
        break;
      case AppToastVariant.error:
        primaryColor = AppColors.dangerRed;
        bgColor = AppColors.pureWhite;
        iconData = Icons.error_rounded;
        break;
      case AppToastVariant.warning:
        primaryColor = AppColors.warningOrange;
        bgColor = AppColors.pureWhite;
        iconData = Icons.warning_rounded;
        break;
      case AppToastVariant.info:
        primaryColor = AppColors.infoBlue;
        bgColor = AppColors.pureWhite;
        iconData = Icons.info_rounded;
        break;
    }

    final mq = MediaQuery.of(context);
    final topPadding = mq.padding.top + 16.0;

    return Positioned(
      top: topPadding,
      left: 16,
      right: 16,
      child: MediaQuery(
        data: mq.copyWith(
          textScaler: mq.textScaler.clamp(maxScaleFactor: 1.2),
        ),
        child: SlideTransition(
          position: _offsetAnimation,
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: Material(
              color: Colors.transparent,
              child: Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 420),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: primaryColor.withValues(alpha: 0.3), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.deepCharcoal.withValues(alpha: 0.12),
                        blurRadius: 16,
                        spreadRadius: 2,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: primaryColor.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(iconData, color: primaryColor, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (widget.title != null) ...[
                              Text(
                                widget.title!,
                                style: widget.titleStyle ??
                                    const TextStyle(
                                      fontFamily: 'Segoe UI',
                                      fontFamilyFallback: ['Selawik', 'Roboto', 'sans-serif'],
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.deepCharcoal,
                                    ),
                              ),
                              const SizedBox(height: 2),
                            ],
                            Text(
                              widget.message,
                              maxLines: widget.messageMaxLines,
                              overflow: TextOverflow.ellipsis,
                              style: widget.messageStyle ??
                                  const TextStyle(
                                    fontFamily: 'Segoe UI',
                                    fontFamilyFallback: ['Selawik', 'Roboto', 'sans-serif'],
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.deepCharcoal,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.actionLabel != null && widget.onAction != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () {
                            _dismiss();
                            widget.onAction!();
                          },
                          child: Text(
                            widget.actionLabel!,
                            style: widget.actionStyle ??
                                TextStyle(
                                  fontFamily: 'Segoe UI',
                                  fontFamilyFallback: const ['Selawik', 'Roboto', 'sans-serif'],
                                  color: primaryColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                          ),
                        ),
                      ],
                    GestureDetector(
                      onTap: _dismiss,
                      child: const Padding(
                        padding: EdgeInsets.all(4.0),
                        child: Icon(Icons.close_rounded, size: 18, color: AppColors.mediumGray),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
}
