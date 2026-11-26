// schedule_repeat_screen.dart - Repeat recurrence selection screen.
// Supports Once, Daily, Weekdays, Weekend, and Custom (Weekly, Monthly, Yearly).

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/schedules_styles.dart';
import '../../views/components/content_width.dart';
import 'schedule_protocol.dart';

class ScheduleRepeatResult {
  const ScheduleRepeatResult({
    required this.repeatType,
    required this.repeatDays,
    required this.customFrequency,
    required this.onceDay,
    required this.onceMonth,
    required this.onceYear,
  });

  final ScheduleRepeatType repeatType;
  final int repeatDays; // Bitmask (bit 0 = Sun..bit 6 = Sat)
  final CustomRepeatFrequency customFrequency;
  final int onceDay;
  final int onceMonth;
  final int onceYear;
}

class ScheduleRepeatScreen extends StatefulWidget {
  const ScheduleRepeatScreen({
    super.key,
    required this.initialRepeatType,
    required this.initialRepeatDays,
    required this.initialCustomFrequency,
    required this.initialOnceDay,
    required this.initialOnceMonth,
    required this.initialOnceYear,
  });

  final ScheduleRepeatType initialRepeatType;
  final int initialRepeatDays;
  final CustomRepeatFrequency initialCustomFrequency;
  final int initialOnceDay;
  final int initialOnceMonth;
  final int initialOnceYear;

  @override
  State<ScheduleRepeatScreen> createState() => _ScheduleRepeatScreenState();
}

class _ScheduleRepeatScreenState extends State<ScheduleRepeatScreen> {
  late ScheduleRepeatType _selectedType;
  late int _repeatDays;
  late CustomRepeatFrequency _customFrequency;
  late int _onceDay;
  late int _onceMonth;
  late int _onceYear;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.initialRepeatType;
    _repeatDays = widget.initialRepeatDays == 0 ? 0x7F : widget.initialRepeatDays;
    _customFrequency = widget.initialCustomFrequency;

    // Calculate current IST date as fallback
    final nowUtc = DateTime.now().toUtc();
    final nowIst = nowUtc.add(const Duration(minutes: 330));

    _onceDay = widget.initialOnceDay > 0 ? widget.initialOnceDay : nowIst.day;
    _onceMonth = widget.initialOnceMonth > 0 ? widget.initialOnceMonth : nowIst.month;
    _onceYear = widget.initialOnceYear > 0 ? widget.initialOnceYear : nowIst.year;
  }

  void _popResult() {
    Navigator.pop(
      context,
      ScheduleRepeatResult(
        repeatType: _selectedType,
        repeatDays: _repeatDays,
        customFrequency: _customFrequency,
        onceDay: _onceDay,
        onceMonth: _onceMonth,
        onceYear: _onceYear,
      ),
    );
  }

  Future<void> _showFrequencyPicker(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF242424) : AppColors.pureWhite;
    final textColor = isDark ? Colors.white : SchedulesTypography.textColor;

    final selected = await showDialog<CustomRepeatFrequency>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Center(
          child: Text(
            'Repeat Frequency',
            style: SchedulesTypography.titleStyle.copyWith(
              color: textColor,
            ),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildDialogFrequencyOption(ctx, 'Weekly', CustomRepeatFrequency.weekly, textColor),
            const Divider(height: 1, color: Color(0xFFEFE8DE)),
            _buildDialogFrequencyOption(ctx, 'Monthly', CustomRepeatFrequency.monthly, textColor),
            const Divider(height: 1, color: Color(0xFFEFE8DE)),
            _buildDialogFrequencyOption(ctx, 'Yearly', CustomRepeatFrequency.yearly, textColor),
          ],
        ),
        actions: [
          Center(
            child: TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'Cancel',
                style: SchedulesTypography.menuStyle.copyWith(
                  color: SchedulesTypography.secondaryColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (selected != null) {
      setState(() => _customFrequency = selected);
    }
  }

  Widget _buildDialogFrequencyOption(
    BuildContext context,
    String label,
    CustomRepeatFrequency freq,
    Color textColor,
  ) {
    final isSelected = _customFrequency == freq;
    return InkWell(
      onTap: () => Navigator.pop(context, freq),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: SchedulesTypography.subtitleStyle.copyWith(
                color: isSelected ? AppColors.actionOrange : textColor,
              ),
            ),
            if (isSelected) const Icon(Icons.check, color: AppColors.actionOrange, size: SchedulesTypography.iconSize),
          ],
        ),
      ),
    );
  }

  int _daysInMonth(int year, int month) {
    if (month == 2) {
      final isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
      return isLeap ? 29 : 28;
    }
    const days = [0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    return days[month];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF242424) : AppColors.pureWhite;
    final textColor = isDark ? Colors.white : SchedulesTypography.textColor;
    final isWeeklyValid = _selectedType != ScheduleRepeatType.custom ||
        _customFrequency != CustomRepeatFrequency.weekly ||
        (_repeatDays & 0x7F) != 0;

    return Theme(
      data: SchedulesTypography.createScopedTheme(context),
      child: Scaffold(
        backgroundColor: AppColors.comfortCream,
        appBar: AppBar(
          backgroundColor: AppColors.comfortCream,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: SchedulesTypography.textColor),
            onPressed: isWeeklyValid ? _popResult : null,
          ),
          title: const Text(
            'Repeat',
            style: SchedulesTypography.titleStyle,
          ),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final side = contentSidePadding(constraints.maxWidth, side: AppTheme.spaceLG);
              return ListView(
                padding: EdgeInsets.fromLTRB(side, AppTheme.spaceLG, side, AppTheme.spaceLG),
              children: [
                // Primary Options Card
                Card(
                  color: cardBg,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: isDark ? const Color(0xFF383228) : const Color(0xFFEFE8DE),
                      width: 0.5,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        _buildPrimaryOptionRow('Once only', ScheduleRepeatType.once, textColor),
                        const Divider(height: 1, indent: 16, endIndent: 16, color: Color(0xFFEFE8DE)),
                        _buildPrimaryOptionRow('Every day', ScheduleRepeatType.daily, textColor),
                        const Divider(height: 1, indent: 16, endIndent: 16, color: Color(0xFFEFE8DE)),
                        _buildPrimaryOptionRow('Monday to Friday', ScheduleRepeatType.weekdays, textColor),
                        const Divider(height: 1, indent: 16, endIndent: 16, color: Color(0xFFEFE8DE)),
                        _buildPrimaryOptionRow('Weekend', ScheduleRepeatType.weekends, textColor),
                        const Divider(height: 1, indent: 16, endIndent: 16, color: Color(0xFFEFE8DE)),
                        _buildPrimaryOptionRow('Custom', ScheduleRepeatType.custom, textColor),
                      ],
                    ),
                  ),
                ),

                // Custom Configuration Blocks (When Custom selected)
                if (_selectedType == ScheduleRepeatType.custom) ...[
                  const SizedBox(height: AppTheme.spaceLG),

                  // Repeat Frequency Selection Card
                  Card(
                    color: cardBg,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: isDark ? const Color(0xFF383228) : const Color(0xFFEFE8DE),
                        width: 0.5,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _showFrequencyPicker(context),
                      child: Padding(
                        padding: const EdgeInsets.all(AppTheme.spaceLG),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Repeat',
                              style: SchedulesTypography.subtitleStyle.copyWith(color: textColor),
                            ),
                            Row(
                              children: [
                                Text(
                                  _customFrequency == CustomRepeatFrequency.weekly
                                      ? 'Weekly'
                                      : _customFrequency == CustomRepeatFrequency.monthly
                                          ? 'Monthly'
                                          : 'Yearly',
                                  style: SchedulesTypography.secondaryStyle.copyWith(
                                    color: SchedulesTypography.secondaryColor,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.chevron_right, size: SchedulesTypography.iconSize, color: SchedulesTypography.textColor),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: AppTheme.spaceLG),

                  // Frequency-Specific Detailed Card
                  if (_customFrequency == CustomRepeatFrequency.weekly)
                    _buildWeeklyCustomCard(cardBg, textColor)
                  else if (_customFrequency == CustomRepeatFrequency.monthly)
                    _buildMonthlyCustomCard(cardBg, textColor)
                  else
                    _buildYearlyCustomCard(cardBg, textColor),
                ],

                const SizedBox(height: AppTheme.spaceXL),
              ],
            );
          },
        ),
      ),
    ),
  );
}

  Widget _buildPrimaryOptionRow(String label, ScheduleRepeatType type, Color textColor) {
    final isSelected = _selectedType == type;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedType = type;
        });
        if (type != ScheduleRepeatType.custom) {
          _popResult();
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: SchedulesTypography.subtitleStyle.copyWith(
                color: isSelected ? AppColors.actionOrange : textColor,
              ),
            ),
            if (isSelected) const Icon(Icons.check, color: AppColors.actionOrange, size: SchedulesTypography.iconSize),
          ],
        ),
      ),
    );
  }

  // ---- Weekly Custom Card ---------------------------------------------------

  Widget _buildWeeklyCustomCard(Color cardBg, Color textColor) {
    const dayNames = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
    final isNoneSelected = (_repeatDays & 0x7F) == 0;

    return Card(
      color: cardBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFEFE8DE), width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Select Week to Repeat',
              style: SchedulesTypography.subtitleStyle.copyWith(color: textColor),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(7, (index) {
                final isSelected = (_repeatDays & (1 << index)) != 0;
                return FilterChip(
                  label: Text(dayNames[index]),
                  selected: isSelected,
                  selectedColor: AppColors.actionOrange.withValues(alpha: 0.15),
                  checkmarkColor: AppColors.actionOrange,
                  labelStyle: TextStyle(
                    fontFamily: SchedulesTypography.fontFamily,
                    fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                    fontSize: SchedulesTypography.fontSizeSubtitle,
                    color: isSelected ? AppColors.actionOrange : textColor,
                    fontWeight: SchedulesTypography.defaultWeight,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: isSelected ? AppColors.actionOrange : const Color(0xFFEFE8DE),
                    ),
                  ),
                  onSelected: (val) {
                    setState(() {
                      if (val) {
                        _repeatDays |= (1 << index);
                      } else {
                        _repeatDays &= ~(1 << index);
                      }
                    });
                  },
                );
              }),
            ),
            if (isNoneSelected) ...[
              const SizedBox(height: 8),
              Text(
                'Please select at least one day.',
                style: SchedulesTypography.captionStyle.copyWith(
                  color: AppColors.dangerRed,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---- Monthly Custom Card --------------------------------------------------

  Widget _buildMonthlyCustomCard(Color cardBg, Color textColor) {
    return Card(
      color: cardBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFEFE8DE), width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Select day of month',
              style: SchedulesTypography.subtitleStyle.copyWith(color: textColor),
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: 31,
              itemBuilder: (context, index) {
                final day = index + 1;
                final isSelected = day == _onceDay;
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _onceDay = day),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSelected ? AppColors.actionOrange : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected ? AppColors.actionOrange : const Color(0xFFEFE8DE),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$day',
                      style: TextStyle(
                        fontFamily: SchedulesTypography.fontFamily,
                        fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                        fontSize: SchedulesTypography.fontSizeNumbers,
                        color: isSelected ? AppColors.pureWhite : textColor,
                        fontWeight: SchedulesTypography.defaultWeight,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Text(
              'Note: On shorter months the schedule runs on the last day.',
              style: SchedulesTypography.captionStyle.copyWith(
                color: SchedulesTypography.secondaryColor,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Yearly Custom Card ---------------------------------------------------

  Widget _buildYearlyCustomCard(Color cardBg, Color textColor) {
    const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final maxDays = _daysInMonth(_onceYear, _onceMonth);
    if (_onceDay > maxDays) _onceDay = maxDays;

    return Card(
      color: cardBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFEFE8DE), width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Select date',
              style: SchedulesTypography.subtitleStyle.copyWith(color: textColor),
            ),
            const SizedBox(height: 12),

            // Month Selector Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: List.generate(12, (index) {
                  final m = index + 1;
                  final isSelected = m == _onceMonth;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(monthNames[index]),
                      selected: isSelected,
                      selectedColor: AppColors.actionOrange,
                      labelStyle: TextStyle(
                        fontFamily: SchedulesTypography.fontFamily,
                        fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                        fontSize: SchedulesTypography.fontSizeSubtitle,
                        color: isSelected ? AppColors.pureWhite : textColor,
                        fontWeight: SchedulesTypography.defaultWeight,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: isSelected ? AppColors.actionOrange : const Color(0xFFEFE8DE),
                        ),
                      ),
                      onSelected: (val) {
                        if (val) setState(() => _onceMonth = m);
                      },
                    ),
                  );
                }),
              ),
            ),

            const SizedBox(height: 16),

            // Day Selector Grid
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: maxDays,
              itemBuilder: (context, index) {
                final day = index + 1;
                final isSelected = day == _onceDay;
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _onceDay = day),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSelected ? AppColors.actionOrange : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected ? AppColors.actionOrange : const Color(0xFFEFE8DE),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$day',
                      style: TextStyle(
                        fontFamily: SchedulesTypography.fontFamily,
                        fontFamilyFallback: SchedulesTypography.fontFamilyFallback,
                        fontSize: SchedulesTypography.fontSizeNumbers,
                        color: isSelected ? AppColors.pureWhite : textColor,
                        fontWeight: SchedulesTypography.defaultWeight,
                      ),
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 12),
            if (_onceMonth == 2 && _onceDay == 29)
              Text(
                'Note: Runs on Feb 28 in non-leap years.',
                style: SchedulesTypography.captionStyle.copyWith(
                  color: SchedulesTypography.secondaryColor,
                  fontStyle: FontStyle.italic,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
