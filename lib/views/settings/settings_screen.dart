// settings_screen.dart - Lumflux Swift 1.1.0 (V0.6.0): connection, overview, export / import, the
// network status page, the debug log (view and "Share debug log", design D12) and the About line (C-0).

import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app_version.dart';
import '../../controllers/mesh_controller.dart';
import '../../theme/app_theme.dart';
import '../../theme/settings_styles.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/feedback_modal.dart';
import 'app_log_screen.dart';
import 'network_status_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _showSettingsFeedback(
    BuildContext context, {
    required FeedbackVariant variant,
    required String heading,
    required String message,
    String? primaryButtonText,
    String? secondaryButtonText,
    VoidCallback? onSecondaryPressed,
  }) {
    return showFeedbackModal(
      context,
      variant: variant,
      heading: heading,
      message: message,
      primaryButtonText: primaryButtonText,
      secondaryButtonText: secondaryButtonText,
      onSecondaryPressed: onSecondaryPressed,
      theme: SettingsTypography.createScopedTheme(context),
      headingStyle: SettingsTypography.titleStyle,
      messageStyle: SettingsTypography.secondaryStyle.copyWith(
        color: SettingsTypography.secondaryColor,
      ),
      primaryButtonStyle: SettingsTypography.labelStyle.copyWith(
        color: AppColors.pureWhite,
      ),
      secondaryButtonStyle: SettingsTypography.labelStyle.copyWith(
        color: SettingsTypography.secondaryColor,
      ),
    );
  }

  Future<void> _handleExport(BuildContext context, MeshController c) async {
    final filePath = await c.exportMeshAndAppData();
    if (!context.mounted) return;

    if (filePath != null) {
      await Share.shareXFiles(
        [XFile(filePath)],
        subject: 'Touchmatik BLE Mesh Backup',
        text: 'Mesh Network & App Setup Backup file',
      );
      if (!context.mounted) return;
      await _showSettingsFeedback(
        context,
        variant: FeedbackVariant.success,
        heading: 'Backup Exported',
        message: 'Mesh network and room configuration exported successfully.',
        primaryButtonText: 'Done',
      );
    } else {
      await _showSettingsFeedback(
        context,
        variant: FeedbackVariant.error,
        heading: 'Export Failed',
        message: 'Failed to generate backup file. Please try again.',
        primaryButtonText: 'Close',
        secondaryButtonText: 'Retry',
        onSecondaryPressed: () => _handleExport(context, c),
      );
    }
  }

  Future<void> _handleImport(BuildContext context, MeshController c) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
      );

      if (result == null || result.files.single.path == null) return;
      final filePath = result.files.single.path!;
      final file = File(filePath);

      if (!file.existsSync()) {
        if (!context.mounted) return;
        await _showSettingsFeedback(
          context,
          variant: FeedbackVariant.error,
          heading: 'File Not Found',
          message: 'Selected database backup file does not exist.',
        );
        return;
      }

      final content = await file.readAsString();

      if (!context.mounted) return;
      final confirmed = await AppConfirmationDialog.show(
        context,
        title: 'Confirm Database Import',
        message: 'Importing will replace your current BLE mesh network configuration and room setup on this device. Continue?',
        confirmLabel: 'Import Data',
        isDangerous: true,
        icon: Icons.download_for_offline_rounded,
        theme: SettingsTypography.createScopedTheme(context),
        titleStyle: SettingsTypography.subtitleStyle,
        messageStyle: SettingsTypography.secondaryStyle.copyWith(
          color: SettingsTypography.secondaryColor,
        ),
        cancelStyle: SettingsTypography.labelStyle.copyWith(
          color: SettingsTypography.secondaryColor,
        ),
        confirmStyle: SettingsTypography.labelStyle.copyWith(
          color: AppColors.pureWhite,
        ),
      );

      if (confirmed != true || !context.mounted) return;

      final success = await c.importMeshAndAppData(content);
      if (!context.mounted) return;

      if (success) {
        await _showSettingsFeedback(
          context,
          variant: FeedbackVariant.success,
          heading: 'Import Successful',
          message: 'Mesh & room configuration imported successfully. Reconnecting proxy...',
          primaryButtonText: 'Great!',
        );
      } else {
        await _showSettingsFeedback(
          context,
          variant: FeedbackVariant.error,
          heading: 'Import Failed',
          message: 'Selected file format is invalid or corrupted.',
          primaryButtonText: 'Close',
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      await _showSettingsFeedback(
        context,
        variant: FeedbackVariant.error,
        heading: 'Import Error',
        message: 'An unexpected error occurred during import: $e',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final isConnected = c.proxyState == ProxyConnectionState.connected;
    final isConnecting = c.proxyState == ProxyConnectionState.connecting || c.isAutoConnectingProxy;

    final String proxyName = isConnected
        ? c.getConnectedProxyDisplayName()
        : (isConnecting ? 'Connecting...' : (c.linkMessage ?? 'Not connected'));

    final Color statusColor = isConnected
        ? AppColors.actionOrange
        : (isConnecting ? AppColors.actionOrange : AppColors.mediumGray);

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
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Settings',
                    style: SettingsTypography.titleStyle,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Mesh Network & System',
                    style: SettingsTypography.subtitleStyles.copyWith(
                      color: SettingsTypography.secondaryColor,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              // Feature 1: 3-Dot Menu (Export & Import)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: SettingsTypography.textColor),
                onSelected: (value) async {
                  if (value == 'export') {
                    await _handleExport(context, c);
                  } else if (value == 'import') {
                    await _handleImport(context, c);
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                    value: 'export',
                    child: Row(
                      children: [
                        Icon(Icons.upload_file_outlined, size: 20, color: SettingsTypography.textColor),
                        SizedBox(width: 10),
                        Text('Export', style: SettingsTypography.labelStyle),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'import',
                    child: Row(
                      children: [
                        Icon(Icons.download_for_offline_outlined, size: 20, color: AppColors.actionOrange),
                        SizedBox(width: 10),
                        Text('Import', style: SettingsTypography.labelStyle),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        // 1. Connectivity Section (Moved from Home)
                        const Text(
                          'Connectivity',
                          style: SettingsTypography.subtitleStyle,
                        ),
                        const SizedBox(height: 10),
                        _buildConnectionStatusCard(
                          isConnected,
                          isConnecting,
                          proxyName,
                          statusColor,
                        ),
                        const SizedBox(height: 12),
                        _buildOverviewCard(c),
                        const SizedBox(height: 20),

                        // 2. Settings Rows (Mesh Settings + 3 New Sections)
                        _buildSettingsRow(
                          context: context,
                          icon: Icons.tune_rounded,
                          title: 'Mesh Settings',
                          onTap: () => _navigateToPlaceholder(context, 'Mesh Settings'),
                        ),
                        // V0.6.0: proxy connect / disconnect and every board's health live here
                        _buildSettingsRow(
                          context: context,
                          icon: Icons.hub_outlined,
                          title: 'Mesh Network Status',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const NetworkStatusScreen()),
                          ),
                        ),
                        _buildSettingsRow(
                          context: context,
                          icon: Icons.bluetooth_searching,
                          title: 'Proxy Connection',
                          // 1.7.0: the page with Connect / Disconnect (V2 opened an empty placeholder page)
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const NetworkStatusScreen()),
                          ),
                        ),
                        _buildSettingsRow(
                          context: context,
                          icon: Icons.article_outlined,
                          title: 'Device Logs',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const AppLogScreen()),
                          ),
                        ),
                        // design D12 / bench D15
                        _buildSettingsRow(
                          context: context,
                          icon: Icons.share_outlined,
                          title: 'Share debug log',
                          onTap: () => shareDebugLog(context),
                        ),
                        const SizedBox(height: 12),
                        _buildAboutCard(),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // Connection Status Card (Reused from Home Header)
  Widget _buildConnectionStatusCard(
    bool isConnected,
    bool isConnecting,
    String proxyName,
    Color statusColor,
  ) {
    return Card(
      color: AppColors.pureWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 1,
      shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            if (isConnecting && !isConnected)
              const SizedBox(
                width: 32,
                height: 32,
                child: Padding(
                  padding: EdgeInsets.all(4),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.actionOrange,
                  ),
                ),
              )
            else
              Icon(
                isConnected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
                size: 32,
                color: statusColor,
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isConnected ? 'CONNECTED' : (isConnecting ? 'CONNECTING' : 'OFFLINE'),
                    style: SettingsTypography.captionStyle.copyWith(
                      color: statusColor,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    proxyName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SettingsTypography.bodyStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // About (contract C-0)
  // About (contract C-0)
  Widget _buildAboutCard() {
    return Card(
      color: AppColors.pureWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 1,
      shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('About', style: SettingsTypography.subtitleStyle),
            const SizedBox(height: 6),
            Text(
              kAppAbout,
              key: const Key('about-text'),
              style: SettingsTypography.captionStyle.copyWith(
                color: SettingsTypography.secondaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Overview Card (Moved from Home Screen)
  Widget _buildOverviewCard(MeshController c) {
    return Card(
      color: AppColors.pureWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 1,
      shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceXL),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Overview',
              style: SettingsTypography.subtitleStyle,
            ),
            const SizedBox(height: AppTheme.spaceLG),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildOverviewStat('${c.rooms.length}', 'Rooms'),
                _buildOverviewStat('${c.provisionedNodes.length}', 'Devices'),
                _buildOverviewStat('${c.lamps.length}', 'Elements'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewStat(String value, String label) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: SettingsTypography.titleStyle.copyWith(
                fontSize: 30,
                color: AppColors.actionOrange,
              ),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: SettingsTypography.captionStyle.copyWith(
                color: SettingsTypography.secondaryColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Settings Row Item with trailing chevron
  Widget _buildSettingsRow({
    required BuildContext context,
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      color: AppColors.pureWhite,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 1,
      shadowColor: AppColors.deepCharcoal.withValues(alpha: 0.06),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: Icon(
                    icon,
                    size: 30,
                    color: AppColors.actionOrange,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: SettingsTypography.bodyStyle,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: SettingsTypography.captionStyle.copyWith(
                          color: SettingsTypography.secondaryColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                color: AppColors.mediumGray,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _navigateToPlaceholder(BuildContext context, String title) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _SettingsDetailPlaceholderScreen(title: title),
      ),
    );
  }
}

/// Simple placeholder screen for settings items without existing sub-pages
class _SettingsDetailPlaceholderScreen extends StatelessWidget {
  final String title;
  const _SettingsDetailPlaceholderScreen({required this.title});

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
            elevation: 0,
            title: Text(
              title,
              style: SettingsTypography.titleStyle,
            ),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: SettingsTypography.textColor),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );
  }
}
