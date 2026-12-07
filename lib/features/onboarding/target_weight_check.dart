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
// [canProjectGoalDate] (the date-projection gate of the Nutrition, Profile and pace
// surfaces), [projectionCalloutKind] / [journeyEtaAllowed] (the two trend-based
// readers, extracted so their branch order is testable). A target <= 0 is `missing`
// (an Edit Profile save used to store an empty field as 0.0, which passed Cut as
// "0 is below current").
//
// OI-518: the Weekly Report callout judges a Maintain goal by its DISTANCE to the
// target (the same +-3.0 kg window), never by trend direction: [projectionCalloutKind]
// returns `onTarget` inside the window and `offTarget` beyond it, and never a date.
// [weightGapTenths] is the ONE expression of the gap in integer tenths, shared by
// [validateTargetWeight] and by the callout's words. A Maintain goal also skips the
// half-week history rule (founder 2026-11-19): a distance needs no span of time, so
// two weigh-ins a day apart already draw the line; Cut and Build keep the rule.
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

/// What the Weekly Report's weight callout shows. `onTarget` / `offTarget` are the
/// Maintain kinds (OI-518): inside / beyond the +-3.0 kg window around the target.
enum ProjectionCalloutKind { adjust, reached, eta, onTarget, offTarget, none }

/// The callout's decision, in its original branch order (OI-191 gates only the
/// date sentence): too little history (under half a week between the first and the
/// last weigh-in; NOT for Maintain, which has no trend to wait for) -> none;
/// Maintain -> onTarget / offTarget by
/// the window around the target, judged on the LAST weigh-in (OI-518); the target
/// reached by the app's one rule ([targetReached], OI-638) -> reached, BEFORE the
/// trend is looked at; not moving the right way -> adjust; a flat series -> none
/// (see the line); otherwise the date sentence, but only when the goal and the
/// target agree (judged on the LAST weigh-in, the callout's own "current").
ProjectionCalloutKind projectionCalloutKind({
  required String goal,
  required double firstW,
  required double lastW,
  required double weeksDiff,
  required double target,
}) {
  // Maintain skips the history rule (founder 2026-11-19): its answer is a distance
  // on the LAST weigh-in, which exists from the first reading. The span rule stays
  // for Cut and Build, whose trend and date need time to mean anything.
  if (weeksDiff < 0.5 && goal != 'general_fitness') {
    return ProjectionCalloutKind.none;
  }
  if (goal == 'general_fitness') {
    // OI-518: a maintainer has no date to reach and no direction to move in; the
    // card says how far the last weigh-in is from the target. No default arm: a new
    // check value is an analyzer error here.
    switch (validateTargetWeight(goal: goal, current: lastW, target: target)) {
      case TargetWeightCheck.ok:
        return ProjectionCalloutKind.onTarget;
      case TargetWeightCheck.outsideMaintainWindow:
        return ProjectionCalloutKind.offTarget;
      case TargetWeightCheck.missing:
      case TargetWeightCheck.mustBeBelowCurrent:
      case TargetWeightCheck.mustBeAboveCurrent:
        return ProjectionCalloutKind.none;
    }
  }
  // OI-638: reached is asked first, so a user past the target is never told to
  // adjust and never gets a date.
  if (targetReached(goal: goal, latest: lastW, target: target)) {
    return ProjectionCalloutKind.reached;
  }
  final weeklyRate = (lastW - firstW) / weeksDiff;
  final remaining = target - lastW;
  final wantsLose = goal.contains('lose');
  final movingRight =
      (wantsLose && weeklyRate < 0) || (!wantsLose && weeklyRate > 0);
  if (!movingRight && remaining.abs() > 0.5) return ProjectionCalloutKind.adjust;
  // A flat series never reaches the date sentence (no divide by a zero rate).
  // Since OI-638 a flat series gets here only without a real target (0 or
  // less with a weigh-in within 0.5 kg of it, or NaN): with a real target,
  // not reached means over 0.5 kg away, and a flat series is not moving
  // right, so `adjust` returned above.
  if (weeklyRate == 0) return ProjectionCalloutKind.none;
  return goalTargetAgree(goal: goal, current: lastW, target: target)
      ? ProjectionCalloutKind.eta
      : ProjectionCalloutKind.none;
}

/// The Journey card's "~N weeks to goal" line is allowed only when the goal and
/// the target agree, judged on the last weigh-in. The "Lost / Gained" line is not
/// routed through this.
bool journeyEtaAllowed({
  required String goal,
  required double lastValue,
  required double target,
}) =>
    goalTargetAgree(goal: goal, current: lastValue, target: target);

/// The Journey card's two trend lines, from the FIRST and LAST weigh-in
/// (`(day, kg)`): "Lost 2.0kg in 4 weeks" and "At this rate: ~6 weeks to goal".
/// The ONE home of this rule (weight photo timeline, slice 2b-ii PR B): the
/// Profile Journey card and the photo viewer both call it. Extracted from the
/// card unchanged, and held to the card's old inline block by
/// `test/contracts/journey_trajectory_test.dart`.
///
/// Both null without a target, with less than four days between the ends, or
/// with a rate of 0.05 kg a week or less. The ETA only when the weight moves
/// towards the goal (or the target is within 0.5 kg), more than 0.5 kg remains
/// and [journeyEtaAllowed] agrees.
({String? trajectoryText, String? etaText}) journeyTrajectory({
  required String goal,
  required double target,
  required (DateTime, double) first,
  required (DateTime, double) last,
}) {
  String? trajectoryText;
  String? etaText;
  if (target > 0) {
    final weeksDiff = last.$1.difference(first.$1).inDays / 7.0;
    if (weeksDiff > 0.5) {
      final totalChange = last.$2 - first.$2;
      final weeklyRate = totalChange / weeksDiff;
      final remaining = target - last.$2;

      if (weeklyRate.abs() > 0.05 &&
          !weeklyRate.isNaN &&
          !weeklyRate.isInfinite) {
        final changeStr = totalChange.abs().toStringAsFixed(1);
        final verb = totalChange < 0 ? 'Lost' : 'Gained';
        trajectoryText =
            '$verb ${changeStr}kg in ${weeksDiff.toStringAsFixed(0)} weeks';

        // ETA: if moving in the right direction
        final movingRight = (goal.contains('lose') && weeklyRate < 0) ||
            (goal.contains('build') && weeklyRate > 0) ||
            (remaining.abs() < 0.5);
        // OI-191: the date line is allowed only when the goal and the target
        // agree (judged on the last weigh-in); "Lost / Gained" is not gated.
        if (movingRight &&
            remaining.abs() > 0.5 &&
            weeklyRate != 0 &&
            journeyEtaAllowed(goal: goal, lastValue: last.$2, target: target)) {
          final weeksToGo = (remaining / weeklyRate).abs().ceil();
          etaText = 'At this rate: ~$weeksToGo weeks to goal';
        }
      }
    }
  }
  return (trajectoryText: trajectoryText, etaText: etaText);
}

/// The first and last weigh-in of [weighIns] (the shared list, `weightEntriesOf`)
/// as [journeyTrajectory] takes them, or null with fewer than two entries whose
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
