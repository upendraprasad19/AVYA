// "Nutrition on target" on the Reports screen (OI-538 Landing 4c, founder
// decision 3, 2026-12-01): on-target days over judged days, judged by the
// Nutrition History rule (calories within 10 % of that day's target AND
// protein at least 90 % of it; today and a partial day are never judged).
//
// Two cards, plain values in, no provider or Hive read inside:
//  * [NutritionOnTargetCard]: the app's own count over the last seven IST
//    days (`weekOnTarget`, nutrition_history_provider.dart);
//  * [NutritionOnTargetGauge]: the weekly AI report's figures (the server's
//    port of the same rule, `weekly-report/nutrition_block.ts`).
// Nothing here is a fallback: no target says so, nothing judged says so, and
// a missing number is left out, never printed as 0 or "null".

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/text_room.dart';

const String kNutritionOnTargetTitle = 'Nutrition on target';
const String kNotJudgedYet = 'Not judged yet';
const String kNoTargetSet = 'Not set';
const String kNotAvailable = 'Not available';

/// The colour of a share of on-target days (the gauge's old bands).
Color onTargetShareColor(double share) => share >= 0.70
    ? AppColors.ok
    : share >= 0.40
        ? AppColors.warn
        : AppColors.bad;

String _days(int n) => n == 1 ? '1 day' : '$n days';

class _CardFrame extends StatelessWidget {
  final List<Widget> children;
  const _CardFrame({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.cardM),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class _ShareBar extends StatelessWidget {
  final double share;
  const _ShareBar(this.share);

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('nutrition_on_target_bar'),
      height: 6,
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.input,
        borderRadius: BorderRadius.circular(3),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: share.clamp(0.0, 1.0),
        child: Container(
          decoration: BoxDecoration(
            color: onTargetShareColor(share),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }
}

Widget _headline(BuildContext context, String big, Color color, String label,
    {double size = 28}) {
  final number = Text(
    big,
    key: const ValueKey('nutrition_on_target_headline'),
    style: AppTypography.body.copyWith(
        fontSize: size, fontWeight: FontWeight.w900, color: color),
  );
  final words = Text(
    label,
    style: AppTypography.bodyM.copyWith(color: AppColors.textSecondary),
  );
  // With large text on a narrow phone "Not judged yet" is as wide as the card
  // (OI-715): the sentence stands under it.
  if (textRoomIsTight(context)) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [number, const SizedBox(height: 4), words],
    );
  }
  return Row(children: [number, const SizedBox(width: 10), Expanded(child: words)]);
}

Widget _line(String text) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(text,
          style: AppTypography.bodyS.copyWith(color: AppColors.textSecondary)),
    );

/// The app's own count over the last seven IST days. [onTarget] of [judged]
/// complete days with a target; [hasTarget] false = no target on any of them.
class NutritionOnTargetCard extends StatelessWidget {
  final int daysLogged;
  final int onTarget;
  final int judged;
  final bool hasTarget;

  const NutritionOnTargetCard({
    super.key,
    required this.daysLogged,
    required this.onTarget,
    required this.judged,
    required this.hasTarget,
  });

  @override
  Widget build(BuildContext context) {
    final logged = '${_days(daysLogged)} logged in the last 7';
    if (judged == 0) {
      return _CardFrame(children: [
        Text(kNutritionOnTargetTitle, style: AppTypography.titleS),
        const SizedBox(height: 14),
        _headline(
          context,
          hasTarget ? kNotJudgedYet : kNoTargetSet,
          AppColors.textSecondary,
          hasTarget
              ? 'A day is judged once it is a full day of eating. Today counts from tomorrow.'
              : 'Set a calorie target to see which days hit it.',
          size: 20,
        ),
        const SizedBox(height: 8),
        _line(logged),
      ]);
    }
    final share = onTarget / judged;
    return _CardFrame(children: [
      Text(kNutritionOnTargetTitle, style: AppTypography.titleS),
      const SizedBox(height: 14),
      _headline(context, '$onTarget/$judged', onTargetShareColor(share),
          'full days on target'),
      const SizedBox(height: 10),
      _ShareBar(share),
      const SizedBox(height: 8),
      _line('On target: calories within 10% and protein at least 90% of that day\'s target.'),
      _line(logged),
    ]);
  }
}

/// The weekly AI report's nutrition figures. Every value may be null (a
/// report written before 4c has no judged days; a failed read has nothing).
class NutritionOnTargetGauge extends StatelessWidget {
  final int? compliancePercent;
  final int? onTargetDays;
  final int? judgedDays;
  final int? daysLogged;
  final num? avgCalories;
  final num? calorieTarget;
  final num? avgProtein;
  final num? proteinTarget;

  /// A report saved before the on-target rule (no `complete_days` key): its percent
  /// is days logged near the target, and its averages are over every logged day.
  final bool earlierRule;

  /// The report could not read the food log (`days_logged` null) or the targets
  /// (`complete_days` null): it judged nothing, which is not "nothing judged".
  final bool readFailed;

  const NutritionOnTargetGauge({
    super.key,
    this.compliancePercent,
    this.onTargetDays,
    this.judgedDays,
    this.daysLogged,
    this.avgCalories,
    this.calorieTarget,
    this.avgProtein,
    this.proteinTarget,
    this.earlierRule = false,
    this.readFailed = false,
  });

  /// From the report's `compliance_percent` and `nutrition_summary`.
  factory NutritionOnTargetGauge.fromReport(Map<String, dynamic> report) {
    final s = report['nutrition_summary'];
    final m = s is Map ? s : const {};
    int? i(Object? v) => v is num ? v.round() : null;
    num? n(Object? v) => v is num ? v : null;
    final earlier = s is! Map || !m.containsKey('complete_days');
    return NutritionOnTargetGauge(
      earlierRule: earlier,
      readFailed: !earlier && (m['days_logged'] == null || m['complete_days'] == null),
      compliancePercent: i(report['compliance_percent']),
      onTargetDays: i(m['on_target_days']),
      judgedDays: i(m['judged_days']),
      daysLogged: i(m['days_logged']),
      avgCalories: n(m['avg_calories']),
      calorieTarget: n(m['calorie_target']),
      avgProtein: n(m['avg_protein']),
      proteinTarget: n(m['protein_target']),
    );
  }

  @override
  Widget build(BuildContext context) {
    final on = earlierRule ? 'on logged days' : 'on full days';
    final lines = <Widget>[
      if (onTargetDays != null && judgedDays != null)
        _line('${_days(onTargetDays!)} on target of $judgedDays judged'),
      if (avgCalories != null)
        _line(calorieTarget != null
            ? '${avgCalories!.round()} / ${calorieTarget!.round()} kcal avg $on'
            : '${avgCalories!.round()} kcal avg $on'),
      if (avgProtein != null)
        _line(proteinTarget != null
            ? '${avgProtein!.round()}g / ${proteinTarget!.round()}g protein avg $on'
            : '${avgProtein!.round()}g protein avg $on'),
      if (daysLogged != null) _line('$daysLogged/7 days logged'),
    ];
    // A failed read draws no percent even if one is present (B-pass seat B F5).
    final pct = readFailed ? null : compliancePercent;
    return _CardFrame(children: [
      Text(kNutritionOnTargetTitle, style: AppTypography.titleS),
      const SizedBox(height: 10),
      if (readFailed)
        _headline(context, kNotAvailable, AppColors.textSecondary,
            daysLogged == null
                ? 'The food log could not be read for this report.'
                : 'Your targets could not be read for this report.',
            size: 20)
      else if (pct == null)
        _headline(context, kNotJudgedYet, AppColors.textSecondary,
            'No full day with a target this week.',
            size: 20)
      else
        _headline(context, '$pct%', onTargetShareColor(pct / 100),
            earlierRule ? 'of logged days (earlier rule)' : 'of judged days',
            size: 32),
      if (lines.isNotEmpty) ...[const SizedBox(height: 6), ...lines],
      if (pct != null) ...[const SizedBox(height: 8), _ShareBar(pct / 100)],
    ]);
  }
}
