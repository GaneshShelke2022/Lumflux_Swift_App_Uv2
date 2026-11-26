// app_log_screen.dart - Lumflux Swift 1.1.0 (V0.6.0): the app's debug log on screen, and "Share debug
// log" (design D12, bench D15): the log is written to a file and handed to the share sheet.

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../app_version.dart';
import '../../services/app_log.dart';
import '../../theme/app_theme.dart';
import '../../theme/settings_styles.dart';
import '../../widgets/feedback_modal.dart';

/// Writes the debug log to a file and opens the share sheet with it.
Future<void> shareDebugLog(BuildContext context) async {
  try {
    final path = await writeAppLog();
    await Share.shareXFiles([XFile(path)], subject: '$kAppName debug log', text: kAppAbout);
  } catch (e) {
    if (!context.mounted) return;
    await showFeedbackModal(
      context,
      variant: FeedbackVariant.error,
      heading: 'Log not shared',
      message: 'The debug log could not be written: $e',
      theme: SettingsTypography.createScopedTheme(context),
      headingStyle: SettingsTypography.titleStyle,
      messageStyle: SettingsTypography.secondaryStyle.copyWith(
        color: SettingsTypography.secondaryColor,
      ),
      primaryButtonStyle: SettingsTypography.labelStyle.copyWith(
        color: AppColors.pureWhite,
      ),
    );
  }
}

class AppLogScreen extends StatefulWidget {
  const AppLogScreen({super.key});

  @override
  State<AppLogScreen> createState() => _AppLogScreenState();
}

class _AppLogScreenState extends State<AppLogScreen> {
  late List<String> _lines;

  @override
  void initState() {
    super.initState();
    _lines = appLogLines();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);

    return Theme(
      data: SettingsTypography.createScopedTheme(context),
      child: MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: SettingsTypography.maxTextScaleFactor),
        ),
        child: Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            backgroundColor: AppColors.comfortCream,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: SettingsTypography.textColor),
              onPressed: () => Navigator.pop(context),
            ),
            title: const FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'Device Logs',
                style: SettingsTypography.titleStyle,
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh, color: SettingsTypography.textColor),
                tooltip: 'Refresh',
                onPressed: () => setState(() => _lines = appLogLines()),
              ),
              IconButton(
                icon: const Icon(Icons.share_outlined, color: AppColors.actionOrange),
                tooltip: 'Share debug log',
                onPressed: () => shareDebugLog(context),
              ),
            ],
          ),
          body: SafeArea(
            child: _lines.isEmpty
                ? Center(
                    child: Text(
                      'The log is empty.',
                      style: SettingsTypography.secondaryStyle.copyWith(
                        color: SettingsTypography.secondaryColor,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(AppTheme.spaceMD),
                    itemCount: _lines.length,
                    // newest first
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Text(
                        _lines[_lines.length - 1 - i],
                        style: SettingsTypography.captionStyle.copyWith(
                          fontFamily: 'monospace',
                          fontFamilyFallback: const ['monospace'],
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
