import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/readiness.dart';

/// PURE (OI-725): the check-ins of [history] dated in the [days] IST days that
/// end with [todayKey], in the order given. A date that is not a real day, or
/// is after today, is left out.
List<ReadinessCheckin> readinessOfLastDays(
  List<ReadinessCheckin> history,
  String todayKey, {
  required int days,
}) {
  final today = parseDayKey(todayKey);
  if (today == null) return const [];
  final first = today.subtract(Duration(days: days - 1));
  return [
    for (final c in history)
      if (parseDayKey(c.date) case final day?
          when !day.isBefore(first) && !day.isAfter(today))
        c,
  ];
}

/// Reports: the readiness check-ins of the last 30 days, a coloured square for
/// each of the newest 14 and the counts. Nothing is drawn when those days hold
/// no check-in. Free for all (founder decision 2026-08-31).
class ReadinessTrendCard extends StatelessWidget {
  const ReadinessTrendCard({
    super.key,
    required this.history,
    required this.todayKey,
  });

  /// Newest first (`HealthReadService.readinessHistory`).
  final List<ReadinessCheckin> history;
  final String todayKey;

  static const int _days = 30;

  @override
  Widget build(BuildContext context) {
    final recent = readinessOfLastDays(history, todayKey, days: _days);
    if (recent.isEmpty) return const SizedBox.shrink();
    int count(ReadinessLevel level) =>
        recent.where((c) => c.level == level).length;
    final n = recent.length;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sectionGap),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.cardM),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Readiness', style: AppTypography.titleS),
          const SizedBox(height: 12),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final c in recent.take(14).toList().reversed)
                Container(
                  key: ValueKey('readiness-${c.date}'),
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: _colorOf(c.level),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '$n check-${n == 1 ? 'in' : 'ins'} · '
            '${count(ReadinessLevel.green)} green · '
            '${count(ReadinessLevel.red)} red (last $_days days)',
            style: AppTypography.bodyS.copyWith(color: AppColors.textDim),
          ),
        ],
      ),
    );
  }

  static Color _colorOf(ReadinessLevel level) => switch (level) {
        ReadinessLevel.green => AppColors.ok,
        ReadinessLevel.yellow => AppColors.warn,
        ReadinessLevel.red => AppColors.bad,
      };
}
