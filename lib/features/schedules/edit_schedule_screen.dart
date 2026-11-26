// edit_schedule_screen.dart - Create or Edit a Schedule screen.
// Configures time (in IST), recurrence, enable/disable toggle, and up to 8 device actions.
// Communicates with the Master Node via ScheduleRepository over BLE Mesh.

import 'package:flutter/material.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../mesh/kipl_contract.dart';
import '../../models/room_model.dart';
import '../../models/scene_model.dart';
import '../../services/scene_activation_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/schedules_styles.dart';
import '../../views/boards/curtain_node_view.dart';
import '../../views/components/content_width.dart';
import '../../views/components/pressable_feedback.dart';
import '../../widgets/confirmation_dialog.dart';
import '../../widgets/feedback_modal.dart';
import 'schedule_protocol.dart';
import 'schedule_repeat_screen.dart';
import 'schedule_repository.dart';
import 'schedule_time_picker_sheet.dart';

class EditScheduleScreen extends StatefulWidget {
  final Schedule? schedule;
  final ScheduleRepository? repository;

  const EditScheduleScreen({
    super.key,
    this.schedule,
    this.repository,
  });

  @override
  State<EditScheduleScreen> createState() => _EditScheduleScreenState();
}

class _EditScheduleScreenState extends State<EditScheduleScreen> {
  late bool _isEditing;
  late int _scheduleId;
  late TextEditingController _nameController;
  late bool _enabled;
  late int _hour;
  late int _minute;
  late ScheduleRepeatType _repeatType;
  late int _repeatDays;
  late CustomRepeatFrequency _customFrequency;
  late int _onceDay;
  late int _onceMonth;
  late int _onceYear;

  // Selected device actions: Map of target elementAddress -> isOn state
  final Map<int, bool> _selectedActions = {};

  // Track added node UUIDs (normalised) to display their cards
  final Set<String> _includedNodeUuids = {};

  String? _nameError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _isEditing = widget.schedule != null;

    final nowUtc = DateTime.now().toUtc();
    final nowIst = nowUtc.add(const Duration(minutes: 330));
    final defaultTime = nowIst.add(const Duration(minutes: 2));

    if (_isEditing) {
      final s = widget.schedule!;
      _scheduleId = s.id;
      _nameController = TextEditingController(text: s.name);
      _enabled = s.enabled;
      _hour = s.hour;
      _minute = s.minute;
      _repeatType = s.repeatType;
      _repeatDays = s.repeatDays;
      _customFrequency = s.customFrequency;
      _onceDay = s.onceDay;
      _onceMonth = s.onceMonth;
      _onceYear = s.onceYear;

      for (final a in s.actions) {
        _selectedActions[a.target] = a.value;
      }
    } else {
      _scheduleId = widget.repository?.nextAvailableId ?? 0;
      _nameController = TextEditingController();
      _enabled = true;
      _hour = defaultTime.hour;
      _minute = defaultTime.minute;
      _repeatType = ScheduleRepeatType.once;
      _repeatDays = 0;
      _customFrequency = CustomRepeatFrequency.weekly;
      _onceDay = defaultTime.day;
      _onceMonth = defaultTime.month;
      _onceYear = defaultTime.year;
    }
  }

  bool _didResolveNodes = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isEditing && (_scheduleId < 1 || _scheduleId > kScheduleMaxCount)) {
      try {
        final repo = _resolveRepo();
        final nextId = repo.nextAvailableId;
        if (nextId > 0) {
          _scheduleId = nextId;
        }
      } catch (_) {}
    }
    if (!_didResolveNodes) {
      _didResolveNodes = true;
      final c = context.read<MeshController>();
      if (_isEditing) {
        for (final lamp in c.lamps) {
          if (_selectedActions.containsKey(lamp.elementAddress)) {
            _includedNodeUuids.add(RoomModel.normalizeUuid(lamp.nodeUuid));
          }
        }
      } else {
        if (c.provisionedNodes.isNotEmpty) {
          _includedNodeUuids.add(RoomModel.normalizeUuid(c.provisionedNodes.first.uuid));
        }
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  ScheduleRepository _resolveRepo() {
    return widget.repository ?? context.read<ScheduleRepository>();
  }

  bool _validateName() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Schedule name cannot be empty');
      return false;
    }
    if (name.length > kScheduleNameMaxLen) {
      setState(() => _nameError = 'Name cannot exceed $kScheduleNameMaxLen characters');
      return false;
    }
    setState(() => _nameError = null);
    return true;
  }

  String get _repeatSummaryText {
    final s = Schedule(
      id: _scheduleId,
      hour: _hour,
      minute: _minute,
      repeatType: _repeatType,
      repeatDays: _repeatDays,
      customFrequency: _customFrequency,
      onceDay: _onceDay,
      onceMonth: _onceMonth,
      onceYear: _onceYear,
    );
    return s.repeatSummary;
  }

  String get _formattedTimeText {
    final h12 = _hour == 0 ? 12 : (_hour > 12 ? _hour - 12 : _hour);
    final amPm = _hour >= 12 ? 'PM' : 'AM';
    final mStr = _minute.toString().padLeft(2, '0');
    return '$h12:$mStr $amPm';
  }

  Future<void> _pickTime() async {
    final res = await ScheduleTimePickerSheet.show(
      context,
      initialHour: _hour,
      initialMinute: _minute,
    );
    if (res != null && mounted) {
      setState(() {
        _hour = res.$1;
        _minute = res.$2;
      });
    }
  }

  Future<void> _pickRepeat() async {
    final res = await Navigator.push<ScheduleRepeatResult>(
      context,
      MaterialPageRoute(
        builder: (_) => ScheduleRepeatScreen(
          initialRepeatType: _repeatType,
          initialRepeatDays: _repeatDays,
          initialCustomFrequency: _customFrequency,
          initialOnceDay: _onceDay,
          initialOnceMonth: _onceMonth,
          initialOnceYear: _onceYear,
        ),
      ),
    );

    if (res != null && mounted) {
      setState(() {
        _repeatType = res.repeatType;
        _repeatDays = res.repeatDays;
        _customFrequency = res.customFrequency;
        _onceDay = res.onceDay;
        _onceMonth = res.onceMonth;
        _onceYear = res.onceYear;
      });
    }
  }

  void _showAddNodePicker(MeshController c) {
    final provNodes = c.provisionedNodes;
    final availableNodes = provNodes
        .where((n) => !_includedNodeUuids.contains(RoomModel.normalizeUuid(n.uuid)))
        .toList();

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.pureWhite,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        return Theme(
          data: SchedulesTypography.createScopedTheme(ctx),
          child: MediaQuery(
            data: mq.copyWith(
              textScaler: mq.textScaler.clamp(maxScaleFactor: SchedulesTypography.maxTextScaleFactor),
            ),
            child: _ScheduleNodePickerBottomSheet(
              availableNodes: availableNodes,
              controller: c,
              onAddSelected: (selectedNodes) {
                setState(() {
                  for (final node in selectedNodes) {
                    _includedNodeUuids.add(RoomModel.normalizeUuid(node.uuid));
                  }
                });
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> _saveSchedule() async {
    if (!_validateName()) return;

    if (_selectedActions.isEmpty) {
      await FeedbackModalCard.show(
        context,
        variant: FeedbackVariant.error,
        heading: 'No Devices Selected',
        message: 'Please select at least one device for this schedule to control.',
      );
      return;
    }

    if (_selectedActions.length > kScheduleMaxActions) {
      await FeedbackModalCard.show(
        context,
        variant: FeedbackVariant.error,
        heading: 'Too Many Devices',
        message: 'A schedule can control up to $kScheduleMaxActions devices. Please deselect ${(_selectedActions.length - kScheduleMaxActions)} device(s).',
      );
      return;
    }

    setState(() => _isSaving = true);
    final repo = _resolveRepo();

    int saveId = _scheduleId;
    if (saveId < 1 || saveId > kScheduleMaxCount) {
      saveId = repo.nextAvailableId;
      if (saveId == 0) {
        setState(() => _isSaving = false);
        await FeedbackModalCard.show(
          context,
          variant: FeedbackVariant.error,
          heading: 'Schedule Limit Reached',
          message: 'The master node supports up to $kScheduleMaxCount schedules. Please delete an unused schedule before adding a new one.',
        );
        return;
      }
      _scheduleId = saveId;
    }

    final actionsList = _selectedActions.entries
        .map((e) => ScheduleAction(target: e.key, value: e.value))
        .toList();

    final scheduleToSave = Schedule(
      id: saveId,
      name: _nameController.text.trim(),
      enabled: _enabled,
      hour: _hour,
      minute: _minute,
      repeatType: _repeatType,
      repeatDays: _repeatDays,
      customFrequency: _customFrequency,
      onceDay: _onceDay,
      onceMonth: _onceMonth,
      onceYear: _onceYear,
      actions: actionsList,
    );

    try {
      await repo.saveSchedule(scheduleToSave);
      if (!mounted) return;

      await FeedbackModalCard.show(
        context,
        variant: FeedbackVariant.success,
        heading: 'Great!',
        message: _isEditing ? 'Schedule updated on the master node.' : 'Schedule saved on the master node.',
        autoDismissDuration: const Duration(seconds: 2),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      await FeedbackModalCard.show(
        context,
        variant: FeedbackVariant.error,
        heading: 'Save Failed',
        message: e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await AppConfirmationDialog.show(
      context,
      title: 'Delete Schedule?',
      message: 'Are you sure you want to delete "${_nameController.text}"? This action cannot be undone.',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      isDangerous: true,
      titleStyle: SchedulesTypography.titleStyle,
      messageStyle: SchedulesTypography.subtitleStyle.copyWith(color: SchedulesTypography.secondaryColor),
      confirmStyle: SchedulesTypography.menuStyle.copyWith(color: AppColors.pureWhite),
      cancelStyle: SchedulesTypography.menuStyle.copyWith(color: SchedulesTypography.secondaryColor),
    );

    if (confirmed == true && mounted) {
      final repo = _resolveRepo();
      try {
        await repo.deleteSchedule(_scheduleId);
        if (!mounted) return;
        await FeedbackModalCard.show(
          context,
          variant: FeedbackVariant.success,
          heading: 'Deleted',
          message: 'Schedule deleted from master node.',
          autoDismissDuration: const Duration(seconds: 2),
        );
        if (mounted) Navigator.of(context).pop();
      } catch (e) {
        if (!mounted) return;
        await FeedbackModalCard.show(
          context,
          variant: FeedbackVariant.error,
          heading: 'Delete Failed',
          message: e.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mediaQuery = MediaQuery.of(context);

    final isOutsideIst = DateTime.now().timeZoneOffset.inMinutes != 330;
    final actionsCount = _selectedActions.length;
    final isFormValid = _nameController.text.trim().isNotEmpty &&
        _nameError == null &&
        actionsCount > 0 &&
        actionsCount <= kScheduleMaxActions &&
        !_isSaving;

    return Theme(
      data: SchedulesTypography.createScopedTheme(context),
      child: MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: mediaQuery.textScaler.clamp(maxScaleFactor: SchedulesTypography.maxTextScaleFactor),
        ),
        child: Scaffold(
          backgroundColor: AppColors.comfortCream,
          appBar: AppBar(
            backgroundColor: AppColors.comfortCream,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: SchedulesTypography.textColor),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(
              _isEditing ? 'Edit Schedule' : 'Create Schedule',
              style: SchedulesTypography.titleStyle,
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.add_rounded, size: 28, color: AppColors.actionOrange),
                onPressed: () => _showAddNodePicker(c),
                tooltip: 'Add Board',
              ),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = contentSidePadding(constraints.maxWidth, side: AppTheme.spaceLG);

                return Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(side, AppTheme.spaceLG, side, AppTheme.spaceLG),
                        children: [
                          // 1. Schedule Name Card
                          _buildNameCard(),
                          const SizedBox(height: AppTheme.spaceMD),

                          // 2. Schedule Time & Recurrence Card
                          _buildTimeCard(isOutsideIst),
                          const SizedBox(height: AppTheme.spaceMD),

                          // 3. Devices Header & Node Cards
                          _buildDevicesSectionHeader(actionsCount),
                          const SizedBox(height: AppTheme.spaceSM),

                          if (_includedNodeUuids.isEmpty)
                            _buildEmptyDevicesCard()
                          else
                            ..._includedNodeUuids.map((uuid) => _buildNodeCard(c, uuid, isDark)),

                          // 4. Delete Schedule Button (Editing only)
                          if (_isEditing) ...[
                            const SizedBox(height: AppTheme.spaceXL),
                            Center(
                              child: TextButton.icon(
                                onPressed: _confirmDelete,
                                icon: const Icon(Icons.delete_outline, size: SchedulesTypography.iconSize, color: AppColors.dangerRed),
                                label: Text(
                                  'Delete Schedule',
                                  style: SchedulesTypography.menuStyle.copyWith(color: AppColors.dangerRed),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Bottom Save Button
                    _buildBottomSaveBar(side, isFormValid),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNameCard() {
    return Card(
      color: AppColors.pureWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Schedule Name', style: SchedulesTypography.subtitleStyle),
            const SizedBox(height: AppTheme.spaceSM),
            TextField(
              controller: _nameController,
              maxLength: kScheduleNameMaxLen,
              style: SchedulesTypography.subtitleStyle,
              onChanged: (_) => _validateName(),
              decoration: InputDecoration(
                hintText: 'e.g. Morning Routine, Garden Lights',
                hintStyle: SchedulesTypography.captionStyle.copyWith(color: SchedulesTypography.secondaryColor),
                errorText: _nameError,
                errorStyle: SchedulesTypography.captionStyle.copyWith(color: AppColors.dangerRed),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                counterText: '',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFEFE8DE)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFEFE8DE)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppColors.actionOrange, width: 1.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeCard(bool isOutsideIst) {
    return Card(
      color: AppColors.pureWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Execution Time
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _pickTime,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.schedule, color: SchedulesTypography.textColor, size: SchedulesTypography.iconSize),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Execution Time', style: SchedulesTypography.subtitleStyle),
                          const SizedBox(height: 2),
                          Text(
                            _formattedTimeText,
                            style: SchedulesTypography.numberStyle.copyWith(
                              color: SchedulesTypography.textColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, size: SchedulesTypography.iconSize, color: SchedulesTypography.textColor),
                  ],
                ),
              ),
            ),
            const Divider(height: 16, color: Color(0xFFEFE8DE)),

            // Row 2: Repeat Recurrence
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _pickRepeat,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.repeat_rounded, color: SchedulesTypography.textColor, size: SchedulesTypography.iconSize),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Repeat', style: SchedulesTypography.subtitleStyle),
                          const SizedBox(height: 2),
                          Text(
                            _repeatSummaryText,
                            style: SchedulesTypography.secondaryStyle.copyWith(
                              color: SchedulesTypography.secondaryColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, size: SchedulesTypography.iconSize, color: SchedulesTypography.textColor),
                  ],
                ),
              ),
            ),
            const Divider(height: 16, color: Color(0xFFEFE8DE)),

            // Row 3: Enable Toggle
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Enable Schedule', style: SchedulesTypography.subtitleStyle),
                    Text(
                      _enabled ? 'Active on master node' : 'Paused',
                      style: SchedulesTypography.secondaryStyle.copyWith(color: SchedulesTypography.secondaryColor),
                    ),
                  ],
                ),
                Switch.adaptive(
                  value: _enabled,
                  activeTrackColor: AppColors.actionOrange,
                  onChanged: (val) => setState(() => _enabled = val),
                ),
              ],
            ),

            // Timezone note
            const SizedBox(height: AppTheme.spaceSM),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF9F7F2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: SchedulesTypography.iconSize,
                    color: SchedulesTypography.secondaryColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isOutsideIst
                          ? 'Note: Master runs strictly in India Standard Time (IST, UTC+5:30). Schedule triggers at the chosen time in IST.'
                          : 'Schedules are executed automatically by the master in IST (UTC+5:30).',
                      style: SchedulesTypography.captionStyle.copyWith(
                        color: SchedulesTypography.secondaryColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDevicesSectionHeader(int actionsCount) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            'Target Devices',
            style: SchedulesTypography.titleStyle,
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: actionsCount > kScheduleMaxActions
                  ? AppColors.dangerRed.withValues(alpha: 0.15)
                  : const Color(0xFFF4F0E8),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$actionsCount / $kScheduleMaxActions ',
                    style: SchedulesTypography.numberStyle.copyWith(
                      color: actionsCount > kScheduleMaxActions ? AppColors.dangerRed : SchedulesTypography.textColor,
                    ),
                  ),
                  TextSpan(
                    text: 'actions',
                    style: SchedulesTypography.subtitleStyle.copyWith(
                      color: actionsCount > kScheduleMaxActions ? AppColors.dangerRed : SchedulesTypography.secondaryColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyDevicesCard() {
    return Container(
      padding: const EdgeInsets.all(AppTheme.spaceXXL),
      decoration: BoxDecoration(
        color: AppColors.pureWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEFE8DE)),
      ),
      child: Column(
        children: [
          const Icon(Icons.developer_board_outlined, size: 40, color: SchedulesTypography.secondaryColor),
          const SizedBox(height: AppTheme.spaceMD),
          const Text('No boards added to this schedule', style: SchedulesTypography.subtitleStyle),
          const SizedBox(height: 4),
          Text(
            'Tap "+" in the top right to select boards',
            style: SchedulesTypography.captionStyle.copyWith(color: SchedulesTypography.secondaryColor),
          ),
        ],
      ),
    );
  }

  String _resolveDeviceLabel(MeshController c, String nodeUuid, SceneTile tile, int position) {
    final deviceId = KiplDeviceId(tile.deviceType, tile.deviceNumber);
    final storeLabel = c.store.labelOf(nodeUuid, deviceId)?.trim();
    if (storeLabel != null && storeLabel.isNotEmpty && !storeLabel.contains('(@0x')) {
      return storeLabel;
    }
    final liveLamp = c.findTile(
      nodeUuid,
      deviceType: tile.deviceType,
      deviceNumber: tile.deviceNumber,
      elementIndex: tile.tile is LampElement ? (tile.tile as LampElement).elementIndex : null,
    );
    if (liveLamp != null) {
      final lampLabel = liveLamp.label.trim();
      if (lampLabel.isNotEmpty && !lampLabel.contains('(@0x')) {
        return lampLabel;
      }
    }
    final tileLabel = tile.label.trim();
    if (tileLabel.isNotEmpty && !tileLabel.contains('(@0x')) {
      return tileLabel;
    }
    if (tile.hasDevice) {
      return defaultLabel(tile.deviceType, tile.deviceNumber);
    }
    return 'Switch ${position + 1}';
  }

  Widget _buildNodeCard(MeshController c, String nodeUuid, bool isDark) {
    final cleanNodeUuid = RoomModel.normalizeUuid(nodeUuid);
    final nodeDisplayName = c.getNodeDisplayName(nodeUuid);
    final nodeTiles = SceneActivationService.nodeTilesOf(c, nodeUuid);

    return Card(
      color: AppColors.pureWhite,
      margin: const EdgeInsets.only(bottom: AppTheme.spaceMD),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Node Header (Bare board icon, no background tile)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2, right: 12),
                        child: Icon(
                          Icons.developer_board,
                          color: SchedulesTypography.textColor,
                          size: SchedulesTypography.iconSize,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              nodeDisplayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: SchedulesTypography.titleStyle.copyWith(
                                color: isDark ? Colors.white : SchedulesTypography.textColor,
                              ),
                            ),
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${nodeTiles.length} ',
                                    style: SchedulesTypography.numberStyle.copyWith(
                                      color: isDark ? Colors.white70 : SchedulesTypography.secondaryColor,
                                    ),
                                  ),
                                  TextSpan(
                                    text: 'Device(s) on board',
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
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: SchedulesTypography.iconSize, color: AppColors.dangerRed),
                  onPressed: () {
                    setState(() {
                      _includedNodeUuids.remove(cleanNodeUuid);
                      // Remove selected actions belonging to this node
                      for (final t in nodeTiles) {
                        _selectedActions.remove(t.tile.elementAddress);
                      }
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: AppTheme.spaceSM),
            const Divider(height: 1, color: Color(0xFFEFE8DE)),
            const SizedBox(height: 8),

            if (nodeTiles.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No devices found on this node.',
                  style: SchedulesTypography.captionStyle.copyWith(color: SchedulesTypography.secondaryColor),
                ),
              )
            else
              ...nodeTiles.asMap().entries.map((entry) {
                final position = entry.key;
                final tile = entry.value;
                final addr = tile.tile.elementAddress;

                final isFan = tile.deviceType == kDevFan;
                final isCurtain = isCurtainTile(tile.tile as LampElement) || tile.deviceType == kDevCurtain;
                final isSupported = tile.canSwitch && !isCurtain && !isFan;

                final isIncluded = _selectedActions.containsKey(addr);
                final targetState = _selectedActions[addr] ?? true;
                final label = _resolveDeviceLabel(c, nodeUuid, tile, position);

                void toggleIncluded(bool value) {
                  if (value) {
                    if (_selectedActions.length >= kScheduleMaxActions) {
                      FeedbackModalCard.show(
                        context,
                        variant: FeedbackVariant.warning,
                        heading: 'Action Limit Reached',
                        message: 'The master node supports up to 8 actions per schedule. Deselect another device first.',
                        autoDismissDuration: const Duration(seconds: 3),
                      );
                      return;
                    }
                    setState(() => _selectedActions[addr] = true);
                  } else {
                    setState(() => _selectedActions.remove(addr));
                  }
                }

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Row(
                      children: [
                        // Checkbox + Label tap target
                        Expanded(
                          child: PressableFeedback(
                            button: false,
                            pressedScale: 0.98,
                            borderRadius: BorderRadius.circular(10),
                            onTap: isSupported ? () => toggleIncluded(!isIncluded) : null,
                            child: Row(
                              children: [
                                Checkbox(
                                  value: isIncluded,
                                  activeColor: AppColors.actionOrange,
                                  onChanged: isSupported ? (val) => toggleIncluded(val == true) : null,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: SchedulesTypography.subtitleStyle.copyWith(
                                          color: isSupported ? SchedulesTypography.textColor : SchedulesTypography.secondaryColor,
                                        ),
                                      ),
                                      if (!isSupported)
                                        Text(
                                          'Not supported in schedules yet',
                                          style: SchedulesTypography.captionStyle.copyWith(
                                            color: SchedulesTypography.secondaryColor,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // ON / OFF State Dropdown
                        const SizedBox(width: 8),
                        _ScheduleDeviceDropdown(
                          isIncluded: isIncluded,
                          isSupported: isSupported,
                          value: targetState,
                          isDark: isDark,
                          onChanged: (isIncluded && isSupported)
                              ? (bool newVal) => setState(() => _selectedActions[addr] = newVal)
                              : null,
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSaveBar(double side, bool isFormValid) {
    return Container(
      padding: EdgeInsets.fromLTRB(side, AppTheme.spaceLG, side, AppTheme.spaceLG),
      decoration: const BoxDecoration(
        color: AppColors.pureWhite,
        boxShadow: [
          BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, -2)),
        ],
      ),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: isFormValid ? _saveSchedule : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.actionOrange,
            disabledBackgroundColor: AppColors.actionOrange.withValues(alpha: 0.4),
            foregroundColor: AppColors.pureWhite,
            disabledForegroundColor: AppColors.pureWhite.withValues(alpha: 0.7),
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            elevation: isFormValid ? 2 : 0,
          ),
          child: _isSaving
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.pureWhite),
                )
              : Text(
                  _isEditing ? 'Update Schedule' : 'Save Schedule',
                  style: SchedulesTypography.labelStyle.copyWith(color: AppColors.pureWhite),
                ),
        ),
      ),
    );
  }
}

class _ScheduleDeviceDropdown extends StatelessWidget {
  const _ScheduleDeviceDropdown({
    required this.isIncluded,
    required this.isSupported,
    required this.value,
    required this.isDark,
    required this.onChanged,
  });

  final bool isIncluded;
  final bool isSupported;
  final bool value;
  final bool isDark;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = isIncluded && isSupported && onChanged != null;
    final surfaceColor = isDark ? const Color(0xFF24201D) : AppColors.pureWhite;
    final borderColor = isDark ? const Color(0xFF3A3530) : const Color(0xFFEFE8DE);

    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Container(
        width: 112,
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor, width: 1.0),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<bool>(
            value: isIncluded ? value : null,
            isExpanded: true,
            isDense: true,
            icon: isIncluded
                ? const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: SchedulesTypography.secondaryColor)
                : const SizedBox.shrink(),
            disabledHint: const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'OFF',
                style: TextStyle(
                  fontFamily: SchedulesTypography.fontFamily,
                  fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                  fontSize: SchedulesTypography.fontSizeDropdown,
                  fontWeight: SchedulesTypography.defaultWeight,
                  color: SchedulesTypography.secondaryColor,
                ),
              ),
            ),
            dropdownColor: surfaceColor,
            borderRadius: BorderRadius.circular(10),
            selectedItemBuilder: (BuildContext context) {
              return [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'ON',
                    style: TextStyle(
                      fontFamily: SchedulesTypography.fontFamily,
                      fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                      fontSize: SchedulesTypography.fontSizeDropdown,
                      fontWeight: SchedulesTypography.defaultWeight,
                      color: AppColors.actionOrange,
                    ),
                  ),
                ),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'OFF',
                    style: TextStyle(
                      fontFamily: SchedulesTypography.fontFamily,
                      fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                      fontSize: SchedulesTypography.fontSizeDropdown,
                      fontWeight: SchedulesTypography.defaultWeight,
                      color: SchedulesTypography.secondaryColor,
                    ),
                  ),
                ),
              ];
            },
            items: const [
              DropdownMenuItem(
                value: true,
                child: Text(
                  'ON',
                  style: TextStyle(
                    fontFamily: SchedulesTypography.fontFamily,
                    fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                    fontSize: SchedulesTypography.fontSizeDropdown,
                    fontWeight: SchedulesTypography.defaultWeight,
                    color: AppColors.actionOrange,
                  ),
                ),
              ),
              DropdownMenuItem(
                value: false,
                child: Text(
                  'OFF',
                  style: TextStyle(
                    fontFamily: SchedulesTypography.fontFamily,
                    fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                    fontSize: SchedulesTypography.fontSizeDropdown,
                    fontWeight: SchedulesTypography.defaultWeight,
                    color: SchedulesTypography.secondaryColor,
                  ),
                ),
              ),
            ],
            onChanged: enabled ? (v) => v != null ? onChanged!(v) : null : null,
          ),
        ),
      ),
    );
  }
}

class _ScheduleNodePickerBottomSheet extends StatefulWidget {
  final List<ProvisionedMeshNode> availableNodes;
  final MeshController controller;
  final ValueChanged<List<ProvisionedMeshNode>> onAddSelected;

  const _ScheduleNodePickerBottomSheet({
    required this.availableNodes,
    required this.controller,
    required this.onAddSelected,
  });

  @override
  State<_ScheduleNodePickerBottomSheet> createState() => _ScheduleNodePickerBottomSheetState();
}

class _ScheduleNodePickerBottomSheetState extends State<_ScheduleNodePickerBottomSheet> {
  final Set<String> _selectedUuids = {};

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Add Boards to Schedule',
                  style: SchedulesTypography.titleStyle,
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: SchedulesTypography.iconSize, color: SchedulesTypography.textColor),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.spaceSM),

            if (widget.availableNodes.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppTheme.spaceXXL),
                child: Center(
                  child: Text(
                    'All available boards are added',
                    style: SchedulesTypography.subtitleStyle.copyWith(color: SchedulesTypography.secondaryColor),
                  ),
                ),
              )
            else ...[
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.availableNodes.length,
                  separatorBuilder: (context, index) => const Divider(height: 1, color: Color(0xFFEFE8DE)),
                  itemBuilder: (context, index) {
                    final node = widget.availableNodes[index];
                    final nodeUuid = node.uuid;
                    final displayName = c.getNodeDisplayName(nodeUuid);
                    final isChecked = _selectedUuids.contains(nodeUuid);

                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        setState(() {
                          if (isChecked) {
                            _selectedUuids.remove(nodeUuid);
                          } else {
                            _selectedUuids.add(nodeUuid);
                          }
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        child: Row(
                          children: [
                            Checkbox(
                              value: isChecked,
                              activeColor: AppColors.actionOrange,
                              onChanged: (_) {
                                setState(() {
                                  if (isChecked) {
                                    _selectedUuids.remove(nodeUuid);
                                  } else {
                                    _selectedUuids.add(nodeUuid);
                                  }
                                });
                              },
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(displayName, style: SchedulesTypography.titleStyle),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: AppTheme.spaceLG),

              PressableFeedback(
                pressedScale: _selectedUuids.isNotEmpty ? 0.96 : 1.0,
                borderRadius: BorderRadius.circular(14),
                onTap: _selectedUuids.isNotEmpty
                    ? () {
                        final selectedNodes = widget.availableNodes
                            .where((n) => _selectedUuids.contains(n.uuid))
                            .toList();
                        Navigator.pop(context);
                        widget.onAddSelected(selectedNodes);
                      }
                    : null,
                child: Container(
                  width: double.infinity,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _selectedUuids.isNotEmpty
                        ? AppColors.actionOrange
                        : AppColors.actionOrange.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Add Selected ('),
                        TextSpan(
                          text: '${_selectedUuids.length}',
                          style: SchedulesTypography.numberStyle.copyWith(
                            color: _selectedUuids.isNotEmpty
                                ? AppColors.pureWhite
                                : AppColors.pureWhite.withValues(alpha: 0.85),
                          ),
                        ),
                        const TextSpan(text: ')'),
                      ],
                      style: SchedulesTypography.labelStyle.copyWith(
                        color: _selectedUuids.isNotEmpty
                            ? AppColors.pureWhite
                            : AppColors.pureWhite.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
