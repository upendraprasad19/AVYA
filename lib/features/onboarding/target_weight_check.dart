// lib/features/onboarding/target_weight_check.dart
//
// Pure rules for the Stats-screen TARGET weight (founder call 2026-11-01):
//   Cut      (lose_fat)        -> target strictly BELOW current weight
//   Build    (build_muscle)    -> target strictly ABOVE current weight
//   Maintain (general_fitness) -> target within +-3.0 kg of current (inclusive)
// Any other goal key (`recomp`, `strength`, unknown — no longer offered, but they
// can still arrive from legacy extras) has no rule and passes.
//
// Comparisons run in integer TENTHS of a kg. The Stats fields are one-decimal
// text, and plain double subtraction is not exact (78.3 - 75.3 is 2.9999999999999...
// or 3.0000000000000004 depending on the pair), which would make the inclusive
// 3.0 boundary flaky.
//
// OI-191: this file is also the ONE home of the goal / target agreement rules every
// door and every projection reader shares: [goalTargetAgree] (direction only),
// [canProjectGoalDate] (the plan-date gate of the one goal forecast,
// `goal_forecast.dart`). A target <= 0 is `missing`
// (an Edit Profile save used to store an empty field as 0.0, which passed Cut as
// "0 is below current").
//
// OI-518: a Maintain goal is judged by its DISTANCE to the target (the same +-3.0 kg
// window), never by trend direction, and never gets a date. [weightGapTenths] is the
// ONE expression of the gap in integer tenths, shared by [validateTargetWeight] and by
// the Maintain words of the forecast.
library;

import 'package:icanbefitter/core/utils/weight_entries.dart';

/// Result of [validateTargetWeight].
enum TargetWeightCheck {
  ok,

  /// Blank / unparseable / non-finite target (or current) for a validated goal.
  missing,

  /// Cut with a target at or above the current weight.
  mustBeBelowCurrent,

  /// Build with a target at or below the current weight.
  mustBeAboveCurrent,

  /// Maintain with a target more than 3.0 kg from the current weight.
  outsideMaintainWindow,
}

/// The Maintain window half-width, in kg.
const double kMaintainWindowKg = 3.0;

bool _finite(double? v) => v != null && v.isFinite;

/// The gap `target - current` in integer TENTHS of a kg, rounded (half away from
/// zero). Negative = [current] is above [target]. The ONE expression of the gap:
/// [validateTargetWeight] judges the Maintain window with it and the callout's copy
/// prints it, so the kind and the printed distance cannot disagree.
///
/// Precondition: both weights are finite (`round()` throws on NaN / infinity).
int weightGapTenths(double current, double target) =>
    ((target - current) * 10).round();

/// Validates [target] against [current] for [goal]. Uses the RAW parsed values
/// (never the 40-250 clamp the screen applies afterwards).
TargetWeightCheck validateTargetWeight({
  required String goal,
  required double? current,
  required double? target,
}) {
  if (goal != 'lose_fat' &&
      goal != 'build_muscle' &&
      goal != 'general_fitness') {
    return TargetWeightCheck.ok;
  }
  if (!_finite(current) || !_finite(target)) return TargetWeightCheck.missing;
  if (current! <= 0 || target! <= 0) return TargetWeightCheck.missing;
  final tenths = weightGapTenths(current, target);
  switch (goal) {
    case 'lose_fat':
      return tenths < 0
          ? TargetWeightCheck.ok
          : TargetWeightCheck.mustBeBelowCurrent;
    case 'build_muscle':
      return tenths > 0
          ? TargetWeightCheck.ok
          : TargetWeightCheck.mustBeAboveCurrent;
    default: // general_fitness
      return tenths.abs() <= (kMaintainWindowKg * 10).round()
          ? TargetWeightCheck.ok
          : TargetWeightCheck.outsideMaintainWindow;
  }
}

/// How close to the target counts as reached, in kg (founder 2026-12-07, OI-638).
const double kTargetReachedWindowKg = 0.5;

/// The ONE rule of "the target weight is reached" (OI-638): the Home chart's
/// footer, the Weekly Report callout, the Home "Target reached" card and the
/// date gate ([canProjectGoalDate]) all ask it.
///
/// [latest] is within [kTargetReachedWindowKg] short of [target], or anywhere
/// past it, in the goal's direction: a Cut (`lose_fat`) at or under the target
/// plus the window, a Build (`build_muscle`) at or over the target minus it.
/// Any other goal key has no direction: within the window on either side.
/// Inclusive, in integer tenths ([weightGapTenths]). Never reached: a target
/// that is not finite or not above 0, a [latest] that is not finite.
bool targetReached({
  required String goal,
  required double latest,
  required double target,
}) {
  if (!latest.isFinite || !target.isFinite || target <= 0) return false;
  final gap = weightGapTenths(latest, target);
  final window = (kTargetReachedWindowKg * 10).round();
  if (goal == 'lose_fat') return gap >= -window;
  if (goal == 'build_muscle') return gap <= window;
  return gap.abs() <= window;
}

/// True when the goal and the target weight point the same way (direction only,
/// no gap rule): [validateTargetWeight] is `ok`. A goal with no rule agrees.
bool goalTargetAgree({
  required String goal,
  required double? current,
  required double? target,
}) =>
    validateTargetWeight(goal: goal, current: current, target: target) ==
    TargetWeightCheck.ok;

/// The ONE gate of every "you'll reach X on a date" surface that projects from
/// the profile's own pair (Nutrition, Profile MY TARGETS, the pace sheet's tap):
/// a Cut or Build goal, both weights present and positive, more than 0.1 kg apart,
/// the target not yet reached ([targetReached], OI-638), and the target on the
/// side of the current weight the goal needs.
bool canProjectGoalDate({
  required String goal,
  required double? current,
  required double? target,
}) {
  if (goal != 'lose_fat' && goal != 'build_muscle') return false;
  if (!_finite(current) || !_finite(target)) return false;
  if ((current! - target!).abs() <= 0.1) return false;
  // OI-638: no date to a target that already counts as reached.
  if (targetReached(goal: goal, latest: current, target: target)) return false;
  return goalTargetAgree(goal: goal, current: current, target: target);
}

/// The Journey card's one line about the weight, from the FIRST and LAST
/// weigh-in (`(day, kg)`): "Lost 2.0kg in 4 weeks". It says what has happened;
/// what is to come is the one forecast sentence, on MY TARGETS.
///
/// Null without a target, with less than four days between the ends, or with a
/// rate of 0.05 kg a week or less.
String? journeyChangeSoFar({
  required double target,
  required (DateTime, double) first,
  required (DateTime, double) last,
}) {
  if (!(target > 0)) return null;
  final weeksDiff = last.$1.difference(first.$1).inDays / 7.0;
  if (!(weeksDiff > 0.5)) return null;
  final totalChange = last.$2 - first.$2;
  final weeklyRate = totalChange / weeksDiff;
  if (!(weeklyRate.abs() > 0.05) || weeklyRate.isNaN || weeklyRate.isInfinite) {
    return null;
  }
  final changeStr = totalChange.abs().toStringAsFixed(1);
  final verb = totalChange < 0 ? 'Lost' : 'Gained';
  final weeks = weeksDiff.toStringAsFixed(0);
  return '$verb ${changeStr}kg in $weeks ${weeks == '1' ? 'week' : 'weeks'}';
}

/// The first and last weigh-in of [weighIns] (the shared list, `weightEntriesOf`)
/// as [journeyChangeSoFar] takes them, or null with fewer than two entries whose
/// date parses. The day is parsed as the card always parsed it
/// (`DateTime.tryParse`, device-local for a plain day key). Ordered by that
/// parsed date; entries on one date keep their list order (the later row last).
({(DateTime, double) first, (DateTime, double) last})? journeyEndsOf(
    List<WeightEntryData> weighIns) {
  (DateTime, double)? first;
  (DateTime, double)? last;
  var count = 0;
  for (final e in weighIns) {
    final d = DateTime.tryParse(e.date);
    if (d == null) continue;
    count++;
    if (first == null || d.isBefore(first.$1)) first = (d, e.weight);
    if (last == null || !d.isBefore(last.$1)) last = (d, e.weight);
  }
  if (count < 2 || first == null || last == null) return null;
  return (first: first, last: last);
}

String _kg(double v) => v.toStringAsFixed(1);

/// Pounds per kilogram, the factor the Edit Profile form has always used.
const double _lbsPerKg = 2.20462;

/// Popup copy for a failed check. [current] is the user's current weight, in kg.
/// [editing] swaps only the closing words for Edit Profile ("save" instead of
/// "continue"); the onboarding strings are unchanged. [metric] false prints the
/// weights in whole pounds, the unit the Edit Profile fields show (onboarding is
/// always metric).
String targetWeightMessage(TargetWeightCheck check, double current,
    {bool editing = false, bool metric = true}) {
  final to = editing ? 'save' : 'continue';
  String w(double kg) => metric
      ? '${_kg(kg)} kg'
      : '${(kg * _lbsPerKg).toStringAsFixed(0)} lbs';
  final window = metric
      ? kMaintainWindowKg.toStringAsFixed(0)
      : (kMaintainWindowKg * _lbsPerKg).toStringAsFixed(0);
  final windowUnit = metric ? 'kg' : 'lbs';
  switch (check) {
    case TargetWeightCheck.ok:
      return '';
    case TargetWeightCheck.missing:
      return 'Enter your target weight to $to.';
    case TargetWeightCheck.mustBeBelowCurrent:
      return 'For a Cut your target has to be lower than your current weight '
          '(${w(current)}). Adjust it and $to.';
    case TargetWeightCheck.mustBeAboveCurrent:
      return 'For a Build your target has to be higher than your current '
          'weight (${w(current)}). Adjust it and $to.';
    case TargetWeightCheck.outsideMaintainWindow:
      final low = metric
          ? _kg(current - kMaintainWindowKg)
          : (((current - kMaintainWindowKg) * _lbsPerKg)).toStringAsFixed(0);
      final high = metric
          ? _kg(current + kMaintainWindowKg)
          : (((current + kMaintainWindowKg) * _lbsPerKg)).toStringAsFixed(0);
      return 'To maintain, keep your target within $window $windowUnit '
          'of your current weight ($low–$high $windowUnit). Adjust it and $to.';
  }
}

/// Default target shown when Stats opens.
///
/// Reseeds from the goal delta when there is no stored target OR the stored one
/// was seeded for a DIFFERENT goal (`seededForGoal` != [goal]): a Cut target kept
/// across Stats -> BACK -> Goal(Build) -> Stats would otherwise fail the Build
/// rule on an untouched CONTINUE. A same-goal BACK keeps the user's edit; extras
/// with no `seeded_for_goal` key (legacy) keep a stored target as before.
double seedTargetWeight({
  required String goal,
  required double currentKg,
  required Object? storedTarget,
  required Object? seededForGoal,
}) {
  final stored = storedTarget is num ? storedTarget.toDouble() : null;
  final sameGoalOrLegacy = seededForGoal == null || seededForGoal == goal;
  if (stored != null && sameGoalOrLegacy) return stored;
  final delta = switch (goal) {
    'lose_fat' => -5.0,
    'recomp' => -2.0,
    'build_muscle' => 3.0,
    _ => 0.0,
  };
  return (currentKg + delta).clamp(40.0, 250.0);
}
