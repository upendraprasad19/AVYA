import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

import '../services/nutrition_history.dart' show dayKeyOf, parseDayKey;
import '../services/past_meals.dart';

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Picks a day from the first one with a meal up to [today]; returns its key,
/// or null when it was closed.
Future<String?> showMealDayPicker(
  BuildContext context, {
  required MealDays days,
  required String shown,
  required String today,
}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      useSafeArea: true,
      builder: (_) =>
          MealDayPickerSheet(days: days, shown: shown, today: today),
    );

class MealDayPickerSheet extends StatefulWidget {
  const MealDayPickerSheet({
    super.key,
    required this.days,
    required this.shown,
    required this.today,
  });

  final MealDays days;
  final String shown, today;

  @override
  State<MealDayPickerSheet> createState() => _MealDayPickerSheetState();
}

class _MealDayPickerSheetState extends State<MealDayPickerSheet> {
  /// The first of the month on screen; all dates here are UTC calendar dates.
  late DateTime _month = _monthOf(widget.shown);

  static DateTime _monthOf(String dayKey) {
    final d = parseDayKey(dayKey)!;
    return DateTime.utc(d.year, d.month);
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.days.firstDay ?? widget.today;
    final canGoBack = _month.isAfter(_monthOf(first));
    final canGoOn = _month.isBefore(_monthOf(widget.today));
    final length = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final cells = <int?>[
      for (var i = 1; i < _month.weekday; i++) null,
      for (var d = 1; d <= length; d++) d,
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final dim = AppTypography.bodySm.copyWith(color: AppColors.textDim);
    return SafeArea(
      child: SheetFrame(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter, 18, AppSpacing.gutter, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      liveRegion: true,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                            '${_monthNames[_month.month - 1]} ${_month.year}',
                            style: AppTypography.h2),
                      ),
                    ),
                  ),
                  _arrow('Month before', Icons.chevron_left, canGoBack, -1),
                  _arrow('Month after', Icons.chevron_right, canGoOn, 1),
                ],
              ),
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: Row(
                  children: [
                    for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                      Expanded(
                        child: Text(d,
                            textAlign: TextAlign.center,
                            style: AppTypography.mono.copyWith(
                                letterSpacing: 0, color: AppColors.textDim)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < cells.length; i += 7)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      for (final day in cells.sublist(i, i + 7))
                        Expanded(
                          child: day == null
                              ? const SizedBox(height: 44)
                              : _day(day, first),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const _Dot(on: true),
                  const SizedBox(width: 8),
                  Text('Meals logged', style: dim),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _arrow(String tooltip, IconData icon, bool enabled, int by) =>
      IconButton(
        tooltip: tooltip,
        icon: Icon(icon),
        color: AppColors.accent,
        disabledColor: AppColors.textGhost,
        onPressed: enabled
            ? () => setState(
                () => _month = DateTime.utc(_month.year, _month.month + by))
            : null,
      );

  Widget _day(int day, String first) {
    final key = dayKeyOf(DateTime.utc(_month.year, _month.month, day));
    final enabled =
        key.compareTo(first) >= 0 && key.compareTo(widget.today) <= 0;
    final logged = enabled && widget.days.logged.contains(key);
    final selected = key == widget.shown;
    final pick = enabled ? () => Navigator.of(context).pop(key) : null;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      label: '$day ${_monthNames[_month.month - 1]}'
          '${logged ? ', meals logged' : ''}',
      onTap: pick, // excludeSemantics drops the InkWell's own
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('meal_day_$key'),
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: pick,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : null,
            border: Border.all(
                color: selected ? AppColors.accent : Colors.transparent),
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$day',
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w500,
                    color: !enabled
                        ? AppColors.textGhost
                        : key == widget.today
                            ? AppColors.accent
                            : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                _Dot(on: logged),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(
          color: on ? AppColors.accent : Colors.transparent,
          shape: BoxShape.circle,
        ),
      );
}
