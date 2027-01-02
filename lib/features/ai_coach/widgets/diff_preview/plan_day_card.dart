import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../../services/regenerate_plan_planner.dart';
import 'diff_day_header.dart';
import 'phase_note.dart';

/// One day of a new plan in the coach's previews: a day that is done already
/// stays as it is, a day with another workout says that it is replaced.
class PlanDayCard extends StatelessWidget {
  const PlanDayCard(this.day, {super.key});

  final RegeneratePlanDay day;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: day.willSkip
            ? AppColors.input.withValues(alpha: 0.5)
            : AppColors.input,
        borderRadius: BorderRadius.circular(8),
        border: day.willSkip
            ? Border.all(color: AppColors.textSecondary.withValues(alpha: 0.3))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DiffDayHeader(
            day: Text(
              phaseDayLabel(day.date),
              style: AppTypography.body.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.accent, letterSpacing: 0.5),
            ),
            name: day.workoutName,
            nameStyle: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            badge: day.willSkip
                ? DiffBadge('SKIP (DONE)', AppColors.textSecondary)
                : day.replacing
                    ? DiffBadge('REPLACES', AppColors.proGold)
                    : null,
          ),
          if (day.willSkip)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Already completed — keeping the original workout.',
                style: AppTypography.body.copyWith(fontSize: 11, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
              ),
            )
          else ...[
            const SizedBox(height: 4),
            ...day.exercises.map((ex) => Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '\u2022 ${ex.name}  ${ex.sets} \u00d7 '
                    '${ex.repsOrDuration}',
                    style: AppTypography.body.copyWith(fontSize: 11, color: AppColors.textSecondary),
                  ),
                )),
          ],
        ],
      ),
    );
  }
}
