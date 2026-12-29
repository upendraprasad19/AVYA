import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import '../providers/home_provider.dart';

/// Horizontal 7-day calendar strip synced with workout plan from Hive.
///
/// Draws [calendarWeekProvider]'s days: each day's state comes from the one
/// strip rule `calendarDayStatusOf` (shared with the coach snapshot, OI-538
/// Landing 3a). The schedule row is read only for the tap callbacks and the
/// pre-onboarding mark.
///
/// States (Wardroom):
///   - today: sharp 2-px gold outline, accent day initial
///   - completed: accent tint bg + gold tick
///   - planned: sharp outline, small dumbbell
///   - rest: muted, em-dash
///   - missed: bad-tinted, minus glyph
///   - moved (a day swap, done or not): the day's own state above plus a small
///     gold swap mark in the top-right corner (7eebe2; kept on a done day, 3e8b5d)
class WeeklyCalendar extends ConsumerWidget {
  final void Function(DateTime date, Map<String, dynamic>? schedule)? onDayTap;
  final void Function(DateTime date, Map<String, dynamic>? schedule)?
      onDayLongPress;

  const WeeklyCalendar({super.key, this.onDayTap, this.onDayLongPress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // OI-538 Landing 3a: the strip DRAWS the provider's seven days, each
    // already classified by the ONE rule `calendarDayStatusOf`
    // (lib/core/utils/calendar_day_status.dart), which the coach snapshot
    // calls too. Before this the widget re-derived each day and checked
    // "planned" before "missed", so a past workout that was never done (its
    // row keeps status `planned`) was never drawn as missed, and a past rest
    // hybrid (workout type, status `rest`) was. The row is still read for the
    // tap callbacks and the pre-onboarding mark.
    final week = ref.watch(calendarWeekProvider);
    final service = ref.read(workoutScheduleReadServiceProvider);

    return Row(
      children: List.generate(week.length, (index) {
        final cell = week[index];
        final day = cell.date;
        final schedule = service.getScheduleForDate(day);
        final isToday = cell.isToday;
        final reason = schedule?['reason'] as String? ?? '';
        final isSwapped = cell.isSwapped;

        final isCompleted = cell.status == CalendarDayStatus.completed;
        final isPlanned = cell.status == CalendarDayStatus.planned;
        final isMissed = cell.status == CalendarDayStatus.missed;
        final isRest = cell.status == CalendarDayStatus.rest;
        // APK Test #6 obs #7 — pre-onboarding days (joined later in
        // the calendar week) render distinctly: light-grey 'Joined later'
        // glyph, NOT the standard rest em-dash. Distinct from isMissed
        // (which uses bad-tinted minus glyph) because the user wasn't
        // on the platform — it's not a failure.
        final isPreOnboarding = isRest && reason == 'pre_onboarding';
        // First month 3b: a sick day, protected (rest) or not, is never red.
        final isSick = !isCompleted && reason == kSickReason;

        Color bgColor;
        Color borderColor;
        Color labelColor;
        Color dateColor;

        if (isToday) {
          // Sharp 2-px gold outline — today marker
          bgColor = AppColors.accentSoft;
          borderColor = AppColors.accent;
          labelColor = AppColors.accent;
          dateColor = AppColors.accent;
        } else if (isCompleted) {
          bgColor = AppColors.accentSoft;
          borderColor = AppColors.accent.withValues(alpha: 0.33);
          labelColor = AppColors.accent.withValues(alpha: 0.8);
          dateColor = AppColors.textPrimary;
        } else if (isSick) {
          bgColor = Colors.transparent;
          borderColor = AppColors.info.withValues(alpha: 0.33);
          labelColor = AppColors.textMute;
          dateColor = AppColors.textDim;
        } else if (isPlanned) {
          bgColor = Colors.transparent;
          borderColor = AppColors.line2;
          labelColor = AppColors.textMute;
          dateColor = AppColors.textPrimary;
        } else if (isPreOnboarding) {
          // Light-grey 'Joined later' treatment — visually de-emphasised
          // since the user wasn't on the platform. Border slightly fainter
          // than line2.
          bgColor = Colors.transparent;
          borderColor = AppColors.line2.withValues(alpha: 0.5);
          labelColor = AppColors.textGhost;
          dateColor = AppColors.textGhost;
        } else if (isMissed) {
          bgColor = AppColors.bad.withValues(alpha: 0.08);
          borderColor = AppColors.bad.withValues(alpha: 0.25);
          labelColor = AppColors.bad.withValues(alpha: 0.7);
          dateColor = AppColors.textDim;
        } else {
          // Rest or no plan
          bgColor = Colors.transparent;
          borderColor = AppColors.line2;
          labelColor = AppColors.textMute;
          dateColor = AppColors.textDim;
        }

        return Expanded(
          child: GestureDetector(
            onTap: () => onDayTap?.call(day, schedule),
            onLongPress: () => onDayLongPress?.call(day, schedule),
            child: Container(
              margin: EdgeInsets.only(
                left: index == 0 ? 0 : 2,
                right: index == 6 ? 0 : 2,
              ),
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(AppRadius.sharp),
                border: Border.all(
                  color: borderColor,
                  width: isToday ? 1.5 : 1,
                ),
              ),
              // Founder 2026-12-08 (diagnose 7eebe2): a moved day keeps its own
              // symbol; the swap is a small gold mark in the corner. passthrough
              // hands the Column the Container's own constraints, so the cell
              // lays out exactly as it did without the Stack.
              child: Stack(
                fit: StackFit.passthrough,
                alignment: Alignment.topCenter,
                children: [
                  Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    cell.dayName,
                    style: AppTypography.monoXs.copyWith(
                      color: labelColor,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${day.day}',
                    style: AppTypography.body.copyWith(
                      color: dateColor,
                      fontWeight: FontWeight.w800,
                      height: 1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  SizedBox(
                    height: 13,
                    child: _buildIndicator(
                      isToday: isToday,
                      isCompleted: isCompleted,
                      isPlanned: isPlanned,
                      isRest: isRest,
                      isMissed: isMissed,
                      isPreOnboarding: isPreOnboarding,
                      isSick: isSick,
                    ),
                  ),
                ],
              ),
                  // `cell.isSwapped` is the row's raw `is_swapped`. A day that
                  // was moved and then finished keeps the mark beside its tick
                  // (founder 2026-12-09, diagnose 3e8b5d; this replaces D8).
                  if (isSwapped)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Semantics(
                        label: 'Moved',
                        child: Icon(
                          Icons.swap_horiz,
                          key: ValueKey('swap_mark_${istDateStr(day)}'),
                          size: 9,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildIndicator({
    required bool isToday,
    required bool isCompleted,
    required bool isPlanned,
    required bool isRest,
    required bool isMissed,
    required bool isPreOnboarding,
    required bool isSick,
  }) {
    if (isSick) {
      return Semantics(
        label: 'Sick day',
        excludeSemantics: true,
        child: Text('S',
            style: AppTypography.monoXs.copyWith(
                color: AppColors.info, fontWeight: FontWeight.w700)),
      );
    }
    // Bug a9f3d2 (APK Test #13): when both isToday and isCompleted are true,
    // the full-gold today-border makes a gold checkmark invisible. Use
    // AppColors.ok (green) so the two signals are visually independent:
    //   gold border = "this is today"
    //   green check = "workout completed"
    if (isCompleted && isToday) {
      return const Icon(Icons.check, size: 10, color: AppColors.ok);
    }
    if (isCompleted) {
      return const Icon(Icons.check, size: 10, color: AppColors.accent);
    }
    // A moved day draws its own indicator below; the swap is the corner mark
    // in the cell, never an indicator (7eebe2).
    if (isToday && isPlanned) {
      return const Icon(
        Icons.fitness_center,
        size: 9,
        color: AppColors.accent,
      );
    }
    if (isToday) {
      return Text(
        '\u2014',
        style: AppTypography.monoXs.copyWith(
          color: AppColors.accent,
        ),
      );
    }
    if (isPlanned) {
      return Icon(
        Icons.fitness_center,
        size: 9,
        color: AppColors.textMute,
      );
    }
    if (isPreOnboarding) {
      // 'Joined later' glyph \u2014 small dot in textGhost so the cell reads
      // as 'no activity, but not a failure'. Tooltip-equivalent surfaces
      // via the day-detail sheet on tap.
      return Icon(
        Icons.circle,
        size: 4,
        color: AppColors.textGhost,
      );
    }
    if (isMissed) {
      return Icon(
        Icons.remove,
        size: 8,
        color: AppColors.bad.withValues(alpha: 0.6),
      );
    }
    if (isRest) {
      return Text(
        '\u2014',
        style: AppTypography.monoXs.copyWith(
          color: AppColors.textDisabled,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
