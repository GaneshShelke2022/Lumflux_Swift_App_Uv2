// schedule_time_picker_sheet.dart - Bottom-anchored 12-hour AM/PM Time Picker wheel
// matching the app's visual style, Cupertino wheel physics, and haptic feedback.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';
import '../../theme/schedules_styles.dart';
import '../../views/components/pressable_feedback.dart';

class ScheduleTimePickerSheet extends StatefulWidget {
  const ScheduleTimePickerSheet({
    super.key,
    required this.initialHour,
    required this.initialMinute,
  });

  /// 24-hour format initial hour (0..23).
  final int initialHour;

  /// Initial minute (0..59).
  final int initialMinute;

  /// Shows the bottom-sheet picker and returns a tuple of `(hour24, minute)` on confirm, or null on cancel.
  static Future<(int hour, int minute)?> show(
    BuildContext context, {
    required int initialHour,
    required int initialMinute,
  }) {
    return showModalBottomSheet<(int, int)>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => ScheduleTimePickerSheet(
        initialHour: initialHour,
        initialMinute: initialMinute,
      ),
    );
  }

  @override
  State<ScheduleTimePickerSheet> createState() => _ScheduleTimePickerSheetState();
}

class _ScheduleTimePickerSheetState extends State<ScheduleTimePickerSheet> {
  late int _selectedHour12; // 1..12
  late int _selectedMinute; // 0..59
  late bool _isPm; // true = PM, false = AM

  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;
  late final FixedExtentScrollController _periodController;

  @override
  void initState() {
    super.initState();
    final h24 = widget.initialHour;
    _isPm = h24 >= 12;
    _selectedHour12 = h24 == 0 ? 12 : (h24 > 12 ? h24 - 12 : h24);
    _selectedMinute = widget.initialMinute.clamp(0, 59);

    _hourController = FixedExtentScrollController(initialItem: _selectedHour12 - 1);
    _minuteController = FixedExtentScrollController(initialItem: _selectedMinute);
    _periodController = FixedExtentScrollController(initialItem: _isPm ? 1 : 0);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    _periodController.dispose();
    super.dispose();
  }

  int get _selectedHour24 {
    if (_isPm) {
      return _selectedHour12 == 12 ? 12 : _selectedHour12 + 12;
    } else {
      return _selectedHour12 == 12 ? 0 : _selectedHour12;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF242424) : AppColors.pureWhite;
    final textColor = isDark ? Colors.white : SchedulesTypography.textColor;

    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title
              Text(
                'Time',
                style: SchedulesTypography.titleStyle.copyWith(color: textColor),
              ),
              const SizedBox(height: 16),

              // Wheel Pickers Container
              SizedBox(
                height: 180,
                child: Row(
                  children: [
                    // Hours column (1..12)
                    Expanded(
                      child: CupertinoPicker(
                        scrollController: _hourController,
                        itemExtent: 44,
                        selectionOverlay: Container(
                          decoration: BoxDecoration(
                            border: Border.symmetric(
                              horizontal: BorderSide(
                                color: AppColors.actionOrange.withValues(alpha: 0.35),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                        onSelectedItemChanged: (index) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedHour12 = index + 1);
                        },
                        children: List.generate(12, (index) {
                          final val = index + 1;
                          final isSelected = val == _selectedHour12;
                          return Center(
                            child: Text(
                              '$val',
                              style: TextStyle(
                                fontFamily: SchedulesTypography.fontFamily,
                                fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                                fontSize: 21,
                                fontWeight: SchedulesTypography.defaultWeight,
                                color: isSelected ? textColor : textColor.withValues(alpha: 0.35),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),

                    // Colon separator
                    Text(
                      ':',
                      style: TextStyle(
                        fontFamily: SchedulesTypography.fontFamily,
                        fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                        fontSize: 21,
                        fontWeight: SchedulesTypography.defaultWeight,
                        color: textColor,
                      ),
                    ),

                    // Minutes column (00..59)
                    Expanded(
                      child: CupertinoPicker(
                        scrollController: _minuteController,
                        itemExtent: 44,
                        selectionOverlay: Container(
                          decoration: BoxDecoration(
                            border: Border.symmetric(
                              horizontal: BorderSide(
                                color: AppColors.actionOrange.withValues(alpha: 0.35),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                        onSelectedItemChanged: (index) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedMinute = index);
                        },
                        children: List.generate(60, (index) {
                          final isSelected = index == _selectedMinute;
                          return Center(
                            child: Text(
                              index.toString().padLeft(2, '0'),
                              style: TextStyle(
                                fontFamily: SchedulesTypography.fontFamily,
                                fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                                fontSize: 21,
                                fontWeight: SchedulesTypography.defaultWeight,
                                color: isSelected ? textColor : textColor.withValues(alpha: 0.35),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),

                    // AM / PM column
                    Expanded(
                      child: CupertinoPicker(
                        scrollController: _periodController,
                        itemExtent: 44,
                        selectionOverlay: Container(
                          decoration: BoxDecoration(
                            border: Border.symmetric(
                              horizontal: BorderSide(
                                color: AppColors.actionOrange.withValues(alpha: 0.35),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                        onSelectedItemChanged: (index) {
                          HapticFeedback.selectionClick();
                          setState(() => _isPm = index == 1);
                        },
                        children: [
                          Center(
                            child: Text(
                              'AM',
                              style: TextStyle(
                                fontFamily: SchedulesTypography.fontFamily,
                                fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                                fontSize: 21,
                                fontWeight: SchedulesTypography.defaultWeight,
                                color: !_isPm ? textColor : textColor.withValues(alpha: 0.35),
                              ),
                            ),
                          ),
                          Center(
                            child: Text(
                              'PM',
                              style: TextStyle(
                                fontFamily: SchedulesTypography.fontFamily,
                                fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                                fontSize: 21,
                                fontWeight: SchedulesTypography.defaultWeight,
                                color: _isPm ? textColor : textColor.withValues(alpha: 0.35),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),
              const Divider(height: 1, color: Color(0xFFEFE8DE)),
              const SizedBox(height: 12),

              // Action Buttons: Cancel (Left) and Confirm (Right)
              Row(
                children: [
                  Expanded(
                    child: PressableFeedback(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        alignment: Alignment.center,
                        child: Text(
                          'Cancel',
                          style: SchedulesTypography.titleStyle.copyWith(
                            fontSize: 21,
                            color: SchedulesTypography.secondaryColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PressableFeedback(
                      onTap: () {
                        Navigator.pop(context, (_selectedHour24, _selectedMinute));
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.actionOrange,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Confirm',
                          style: SchedulesTypography.titleStyle.copyWith(
                            fontSize: 21,
                            color: AppColors.pureWhite,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
