// schedules_screen.dart - Complete Schedules list and management view.
// Manages autonomous master-node schedules over BLE Mesh vendor model (0x02E50001).
// Provides list view, active/pause toggle, test run, edit, delete, and master time status.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../features/schedules/edit_schedule_screen.dart';
import '../../features/schedules/schedule_protocol.dart';
import '../../features/schedules/schedule_repository.dart';
import '../../theme/app_theme.dart';
import '../../theme/schedules_styles.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/feedback_modal.dart';
import '../components/content_width.dart';
import '../components/pressable_feedback.dart';

class SchedulesScreen extends StatefulWidget {
  final ScheduleRepository? repository;

  const SchedulesScreen({super.key, this.repository});

  @override
  State<SchedulesScreen> createState() => _SchedulesScreenState();
}

class _SchedulesScreenState extends State<SchedulesScreen> {
  ScheduleRepository? _repository;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.repository != null) {
      _repository = widget.repository;
    } else {
      final controller = context.read<MeshController>();
      if (_repository == null || _repository!.controller != controller) {
        _repository?.dispose();
        _repository = ScheduleRepository(controller: controller);
        unawaited(_repository!.refresh());
      }
    }
  }

  @override
  void dispose() {
    if (widget.repository == null) {
      _repository?.dispose();
    }
    super.dispose();
  }

  void _openCreateSchedule(BuildContext context) {
    if (_repository == null) return;
    if (_repository!.nextAvailableId == 0) {
      AppToast.show(
        context,
        message: 'Maximum limit of $kScheduleMaxCount schedules reached. Please delete a schedule first.',
        variant: AppToastVariant.warning,
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditScheduleScreen(repository: _repository),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark, bool canCreate) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Schedules',
                    style: SchedulesTypography.titleStyle.copyWith(
                      color: isDark ? Colors.white : SchedulesTypography.textColor,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Automated timers & schedules',
                    style: SchedulesTypography.subtitleStyle.copyWith(
                      color: isDark ? Colors.white70 : SchedulesTypography.secondaryColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          PressableFeedback(
            borderRadius: BorderRadius.circular(24),
            onTap: canCreate ? () => _openCreateSchedule(context) : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.add_rounded,
                size: 32,
                color: canCreate
                    ? AppColors.actionOrange
                    : AppColors.actionOrange.withValues(alpha: 0.35),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mediaQuery = MediaQuery.of(context);
    final isConnected = c.proxyState == ProxyConnectionState.connected || c.meshLink.isConnected;
    final repo = _repository!;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, child) {
        final schedules = repo.schedules;
        final hasMaster = repo.hasMaster;
        final timeStatus = repo.timeStatus;
        final isTimeSynced = timeStatus?.isNtpSynced ?? false;

          return Theme(
            data: SchedulesTypography.createScopedTheme(context),
            child: MediaQuery(
              data: mediaQuery.copyWith(
                textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: SchedulesTypography.maxTextScaleFactor),
              ),
              child: Scaffold(
                backgroundColor: isDark ? const Color(0xFF181512) : AppColors.comfortCream,
                body: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final side = contentSidePadding(constraints.maxWidth, side: AppTheme.spaceLG);

                      return Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildHeader(context, isDark, hasMaster && isConnected),
                            Expanded(
                              child: RefreshIndicator(
                                color: AppColors.actionOrange,
                                onRefresh: () => repo.refresh(),
                                child: ListView(
                                  padding: const EdgeInsets.only(top: 8, bottom: 24),
                                  children: [
                                    // 1. Connection / Master Banners
                                    if (!isConnected)
                                      _buildStatusBanner(
                                        icon: Icons.cloud_off_rounded,
                                        color: AppColors.dangerRed,
                                        title: 'Mesh Proxy Disconnected',
                                        message: 'Connect to the mesh network proxy to manage and view schedules.',
                                      )
                                    else if (!hasMaster)
                                      _buildStatusBanner(
                                        icon: Icons.warning_amber_rounded,
                                        color: AppColors.actionOrange,
                                        title: 'No Master Node Found',
                                        message: 'Provision the ESP32-C3 Master Node to configure and execute automated schedules.',
                                      )
                                    else if (hasMaster && !isTimeSynced)
                                      _buildStatusBanner(
                                        icon: Icons.access_time_rounded,
                                        color: AppColors.actionOrange,
                                        title: 'Master Time Not Synchronized',
                                        message: 'Master node is waiting for Wi-Fi NTP time synchronization. Schedules will execute once time is synced.',
                                        actionLabel: 'Check Time',
                                        onAction: () => repo.refresh(),
                                      ),

                                    const SizedBox(height: AppTheme.spaceSM),

                                    // 2. Loading Indicator (when empty)
                                    if (repo.isLoading && schedules.isEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 40),
                                        child: Center(
                                          child: Column(
                                            children: [
                                              const CircularProgressIndicator(color: AppColors.actionOrange),
                                              const SizedBox(height: 16),
                                              Text(
                                                repo.progressMessage ?? 'Fetching schedules from master node...',
                                                style: SchedulesTypography.captionStyle.copyWith(
                                                  color: SchedulesTypography.secondaryColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      )

                                    // 3. Empty State
                                    else if (schedules.isEmpty)
                                      _buildEmptyState(context, hasMaster && isConnected)

                                    // 4. Schedules List
                                    else ...[
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 12, left: 4, right: 4),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text.rich(
                                              TextSpan(
                                                children: [
                                                  const TextSpan(text: 'Active Timers (', style: SchedulesTypography.subtitleStyle),
                                                  TextSpan(text: '${schedules.length} / $kScheduleMaxCount', style: SchedulesTypography.numberStyle),
                                                  const TextSpan(text: ')', style: SchedulesTypography.subtitleStyle),
                                                ],
                                              ),
                                            ),
                                            if (repo.isLoading)
                                              const SizedBox(
                                                width: 16,
                                                height: 16,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: AppColors.actionOrange,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      ...schedules.map(
                                        (schedule) => _ScheduleCard(
                                          key: ValueKey('schedule-card-${schedule.id}'),
                                          schedule: schedule,
                                          repository: repo,
                                          isDark: isDark,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

  Widget _buildStatusBanner({
    required IconData icon,
    required Color color,
    required String title,
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.spaceMD),
      padding: const EdgeInsets.all(AppTheme.spaceMD),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: SchedulesTypography.iconSize),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: SchedulesTypography.subtitleStyle.copyWith(
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: SchedulesTypography.captionStyle.copyWith(
                    color: SchedulesTypography.textColor,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: onAction,
                    child: Text(
                      actionLabel,
                      style: SchedulesTypography.captionStyle.copyWith(
                        color: color,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, bool canCreate) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 60),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.schedule_outlined,
                size: 40,
                color: SchedulesTypography.secondaryColor,
              ),
              const SizedBox(height: 16),
              const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'No schedules configured',
                  textAlign: TextAlign.center,
                  style: SchedulesTypography.subtitleStyle,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Automated schedules stored on the master node will appear here.',
                textAlign: TextAlign.center,
                style: SchedulesTypography.captionStyle.copyWith(
                  color: SchedulesTypography.secondaryColor,
                ),
              ),
              if (canCreate) ...[
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => _openCreateSchedule(context),
                  icon: const Icon(Icons.add_rounded, color: AppColors.pureWhite, size: SchedulesTypography.iconSize),
                  label: Text(
                    'Create Schedule',
                    style: SchedulesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.actionOrange,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ScheduleCard extends StatefulWidget {
  final Schedule schedule;
  final ScheduleRepository repository;
  final bool isDark;

  const _ScheduleCard({
    super.key,
    required this.schedule,
    required this.repository,
    required this.isDark,
  });

  @override
  State<_ScheduleCard> createState() => _ScheduleCardState();
}

class _ScheduleCardState extends State<_ScheduleCard> {
  bool _isToggling = false;
  bool _isRunningTest = false;

  Schedule get schedule => widget.schedule;

  Future<void> _toggleEnabled(bool newValue) async {
    if (_isToggling) return;
    setState(() => _isToggling = true);
    try {
      await widget.repository.setScheduleEnabled(schedule.id, newValue);
      if (mounted) {
        AppToast.show(
          context,
          message: newValue ? 'Schedule enabled' : 'Schedule paused',
          variant: AppToastVariant.info,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          message: 'Failed to update schedule: $e',
          variant: AppToastVariant.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isToggling = false);
    }
  }

  Future<void> _runNow() async {
    if (_isRunningTest) return;
    setState(() => _isRunningTest = true);
    try {
      await widget.repository.runScheduleNow(schedule.id);
      if (mounted) {
        await FeedbackModalCard.show(
          context,
          variant: FeedbackVariant.success,
          heading: 'Test Triggered',
          message: 'Schedule "${schedule.name}" actions executed on the master node.',
          autoDismissDuration: const Duration(seconds: 2),
        );
      }
    } catch (e) {
      if (mounted) {
        await FeedbackModalCard.show(
          context,
          variant: FeedbackVariant.error,
          heading: 'Test Failed',
          message: e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isRunningTest = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await AppConfirmationDialog.show(
      context,
      title: 'Delete Schedule?',
      message: 'Are you sure you want to delete "${schedule.name}" from the master node?',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      isDangerous: true,
      titleStyle: SchedulesTypography.titleStyle,
      messageStyle: SchedulesTypography.subtitleStyle.copyWith(color: SchedulesTypography.secondaryColor),
      confirmStyle: SchedulesTypography.menuStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: SchedulesTypography.menuStyle.copyWith(color: SchedulesTypography.secondaryColor),
    );

    if (confirmed == true && mounted) {
      try {
        await widget.repository.deleteSchedule(schedule.id);
        if (mounted) {
          AppToast.show(
            context,
            message: 'Schedule deleted',
            variant: AppToastVariant.info,
          );
        }
      } catch (e) {
        if (mounted) {
          AppToast.show(
            context,
            message: 'Failed to delete schedule: $e',
            variant: AppToastVariant.error,
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final actionsCount = schedule.actions.length;

    return Card(
      color: isDark ? const Color(0xFF242424) : AppColors.pureWhite,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: AppTheme.spaceMD),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF383228) : const Color(0xFFEFE8DE),
          width: 0.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Bare Clock Icon (No background tile)
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 12),
                  child: Icon(
                    Icons.schedule,
                    color: isDark ? Colors.white : SchedulesTypography.textColor,
                    size: SchedulesTypography.iconSize,
                  ),
                ),

                // Schedule Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        schedule.name.isNotEmpty ? schedule.name : 'Schedule #${schedule.id}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SchedulesTypography.titleStyle.copyWith(
                          color: isDark ? Colors.white : SchedulesTypography.textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: schedule.formattedTime,
                              style: SchedulesTypography.numberStyle.copyWith(
                                color: isDark ? Colors.white70 : SchedulesTypography.secondaryColor,
                              ),
                            ),
                            TextSpan(
                              text: ' · ${schedule.repeatSummary}',
                              style: SchedulesTypography.secondaryStyle.copyWith(
                                color: isDark ? Colors.white70 : SchedulesTypography.secondaryColor,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$actionsCount ',
                              style: SchedulesTypography.numberStyle.copyWith(
                                color: isDark ? Colors.white70 : SchedulesTypography.secondaryColor,
                              ),
                            ),
                            TextSpan(
                              text: actionsCount == 1 ? 'Device' : 'Devices',
                              style: SchedulesTypography.secondaryStyle.copyWith(
                                color: isDark ? Colors.white70 : SchedulesTypography.secondaryColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Toggle & Menu
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isToggling)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.actionOrange),
                      )
                    else
                      Switch.adaptive(
                        value: schedule.enabled,
                        activeTrackColor: AppColors.actionOrange,
                        onChanged: _toggleEnabled,
                      ),
                    PopupMenuButton<String>(
                      icon: Icon(
                        Icons.more_vert,
                        size: SchedulesTypography.menuTriggerIconSize,
                        color: isDark ? Colors.white70 : SchedulesTypography.textColor,
                      ),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      onSelected: (value) {
                        if (value == 'edit') {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EditScheduleScreen(
                                schedule: schedule,
                                repository: widget.repository,
                              ),
                            ),
                          );
                        } else if (value == 'run_now') {
                          _runNow();
                        } else if (value == 'delete') {
                          _confirmDelete();
                        }
                      },
                      itemBuilder: (ctx) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(Icons.edit_outlined, size: SchedulesTypography.iconSize, color: SchedulesTypography.textColor),
                              SizedBox(width: 10),
                              Text('Edit', style: SchedulesTypography.menuStyle),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'run_now',
                          child: Row(
                            children: [
                              Icon(Icons.play_arrow_rounded, size: SchedulesTypography.iconSize, color: SchedulesTypography.textColor),
                              SizedBox(width: 10),
                              Text('Test Run Now', style: SchedulesTypography.menuStyle),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              const Icon(Icons.delete_outline, size: SchedulesTypography.iconSize, color: AppColors.dangerRed),
                              const SizedBox(width: 10),
                              Text(
                                'Delete',
                                style: SchedulesTypography.menuStyle.copyWith(color: AppColors.dangerRed),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
