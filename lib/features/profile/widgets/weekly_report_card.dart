import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart'
    show WeekOnTarget, weekOnTargetProvider;
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/weekly_report_data_provider.dart';
import 'profile_row.dart';

/// The Weekly Report row of Profile's REPORTS card: closed when the screen
/// opens; a tap shows the last 7 days in four tiles and, below them, the way to
/// the full weekly AI report.
///
/// First report is free (after Week 1 of usage).
/// Ongoing weekly reports require PRO (`weekly_ai_report`).
///
/// The tiles draw [weeklyReportDataProvider] (Hive, no network). The numbers of
/// Calories and Protein are the averages of [weekOnTargetProvider], the same as
/// in the full report behind the button.
class WeeklyReportCard extends ConsumerStatefulWidget {
  final bool isPro;
  final int usageWeeks;
  final bool hasFirstReport;
  final VoidCallback onViewReport;
  final VoidCallback onUpgradeTap;

  const WeeklyReportCard({
    super.key,
    required this.isPro,
    required this.usageWeeks,
    required this.hasFirstReport,
    required this.onViewReport,
    required this.onUpgradeTap,
  });

  @override
  ConsumerState<WeeklyReportCard> createState() => _WeeklyReportCardState();
}

class _WeeklyReportCardState extends ConsumerState<WeeklyReportCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final needsPaywall = !widget.isPro && widget.hasFirstReport;
    final ready = widget.usageWeeks >= 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: ready,
          expanded: ready ? _open : null,
          child: ProfileRow(
            icon: Icons.bar_chart_outlined,
            title: 'Weekly Report',
            subtitle: !ready
                ? 'Available after Week 1'
                : needsPaywall
                    ? (showsUpgradeAffordance()
                        ? 'Upgrade for weekly reports'
                        : PurchaseCopy.weeklyReportsLocked)
                    : 'Last 7 days at a glance',
            titleSuffix: ready && needsPaywall
                ? const WardChip(label: 'PRO', tone: WardChipTone.gold)
                : null,
            trailing: ready
                ? Icon(_open ? Icons.expand_less : Icons.expand_more,
                    size: 18, color: AppColors.textMute)
                : null,
            showBorder: !_open,
            onTap: ready ? () => setState(() => _open = !_open) : null,
          ),
        ),
        if (_open) _content(needsPaywall),
      ],
    );
  }

  Widget _content(bool needsPaywall) {
    final series = ref.watch(weeklyReportDataProvider);
    final week = ref.watch(weekOnTargetProvider);
    final fullDays = week?.completeDays ?? 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (series.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Log a workout, meal, or weight this week to see trends.',
                style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
              ),
            )
          else ...[
            _SparkGrid(series: series, week: week),
            const SizedBox(height: 10),
            Text(
              fullDays == 0
                  ? 'Calories and protein show an average after your first full day of logging.'
                  : 'Calories and protein: average of $fullDays full ${fullDays == 1 ? 'day' : 'days'}. Today counts once it is over.',
              style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
            ),
          ],
          const SizedBox(height: 12),
          // Sharp 2-px CTA slab
          WardButton(
            label: needsPaywall
                ? (showsUpgradeAffordance()
                    ? 'Upgrade for Reports'
                    : PurchaseCopy.seeWhatProIncludes)
                : 'View Full Report',
            variant: needsPaywall
                ? WardButtonVariant.primary
                : WardButtonVariant.outline,
            onPressed: needsPaywall ? widget.onUpgradeTap : widget.onViewReport,
          ),
        ],
      ),
    );
  }
}

/// 2×2 tile grid: Weight · Calories / Protein · Workouts.
class _SparkGrid extends StatelessWidget {
  const _SparkGrid({required this.series, required this.week});
  final WeeklyReportSeries series;
  final WeekOnTarget? week;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _SparkTile(
                label: 'WEIGHT',
                unit: 'KG',
                series: series.weight,
                latest: series.weight.isEmpty ? 0 : series.weight.last,
                decimals: 1,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _SparkTile(
                label: 'AVG CALORIES',
                unit: 'KCAL',
                series: series.calories,
                latest: week?.avgCalories,
                decimals: 0,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _SparkTile(
                label: 'AVG PROTEIN',
                unit: 'G',
                series: series.protein,
                latest: week?.avgProtein,
                decimals: 0,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _SparkTile(
                label: 'WORKOUTS',
                unit: '/7',
                series: series.workouts,
                // For the workouts tile, "latest" is really the weekly
                // count — more useful than "today's 0 or 1".
                latest:
                    series.workouts.fold<double>(0, (a, b) => a + b),
                decimals: 0,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SparkTile extends StatelessWidget {
  const _SparkTile({
    required this.label,
    required this.unit,
    required this.series,
    required this.latest,
    required this.decimals,
  });

  final String label;
  final String unit;
  final List<double> series;
  /// Null: no number yet, a dash.
  final double? latest;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    final hasData = series.any((v) => v > 0);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border.all(color: AppColors.line2),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The label, and the number with its unit: a line each that shrinks to
          // the tile.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: AppTypography.monoXs.copyWith(
                color: AppColors.textMute,
                letterSpacing: 2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  hasData ? latest?.toStringAsFixed(decimals) ?? '—' : '—',
                  style: AppTypography.h3.copyWith(
                    color: AppColors.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 3),
                Text(
                  unit,
                  style: AppTypography.monoXs.copyWith(
                    color: AppColors.textMute,
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 28,
            child: LayoutBuilder(builder: (context, c) {
              if (!hasData || series.length < 2) {
                return SizedBox(width: c.maxWidth, height: 28);
              }
              return WardSpark(
                data: series,
                width: c.maxWidth,
                height: 28,
                strokeWidth: 1.5,
                fillAlpha: 0.18,
              );
            }),
          ),
        ],
      ),
    );
  }
}
