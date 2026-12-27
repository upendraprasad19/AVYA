// AS8b, plan docs/plans/slower-pace-card.md, section 2: when falling lifts say
// that the chosen pace of losing is too fast, and what one step slower gives.
// PURE: values in, the change or null out; it never writes.

import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/utils/target_inputs.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

import 'burn_correction.dart' show inputsOfStoredTargets;
import 'burn_proposal.dart' show kCalorieStepMinKcal;
import 'goal_change_stamp.dart' show storedGoalOf;
import 'profile_target_recompute.dart' show correctedTargetKeys;

const String kPaceKey = 'pace_preference';

/// The payload of an accepted N7 beside `kProposalValueKey`: the pace it left.
const String kWasPaceKey = 'was_pace';

/// The name of a stored pace, as Edit Profile and the card show it.
String paceNameOf(Object? pace) => switch (pace) {
      'slow' => 'Slow',
      'aggressive' => 'Aggressive',
      _ => 'Balanced',
    };

/// The stored word of each pace that has a slower one.
const Map<String, String> kSlowerPace = {
  'aggressive': 'balanced',
  'balanced': 'slow',
};

/// A deficit is one from here on: the slowest pace, as a share of the weight a
/// week.
const double kDeficitSharePerWeek = 0.0025;

/// A target that moved by this much for each kilogram of the weight was moved by
/// an answer of the user: a step of the pace is 2.75 kcal a kilogram, and what
/// losing at the fastest rate that is read moves in four weeks is under 0.8.
const double kPaceMovedKcalPerKg = 1;

/// One lift falls for its own reasons.
const int kFallenLiftsMin = 2;

/// Whether most of the lifts with a usable reading fell, and at least
/// [kFallenLiftsMin]. The counts stand on the card.
({int fell, int of})? liftsFell(Iterable<LiftProgress> lifts) {
  final moves = [
    for (final l in lifts)
      if (l.confidence.usable) l.movement,
  ];
  final fell = moves.where((m) => m == LiftMovement.down).length;
  return fell >= kFallenLiftsMin && fell * 2 > moves.length
      ? (fell: fell, of: moves.length)
      : null;
}

/// [patch] is the pace and the targets it gives.
typedef PaceProposal = ({
  String from,
  String to,
  int caloriesBefore,
  int caloriesAfter,
  Map<String, dynamic> patch,
});

/// The step for the owner of [profile] whose lifts fell, or null. [trend] is the
/// forecast's.
PaceProposal? paceProposalOf(
  Map<String, dynamic> profile, {
  required WeightTrend trend,
  required DateTime now,
  required bool bodyFatCalcDisabled,
}) {
  final goal = storedGoalOf(profile);
  if (goal == null || FitnessGoals.of(goal).deltaMult >= 0) return null;
  final rate = trend.kgPerWeek, kg = trend.nowKg;
  if (!trend.confidence.usable || rate == null || kg == null) return null;
  if (!(rate <= -kDeficitSharePerWeek * kg)) return null;
  // Faster than any pace explains: an illness or water.
  if (weightMovementOf(trend) != WeightMovement.down) return null;
  return slowerPace(profile,
      now: now, bodyFatCalcDisabled: bodyFatCalcDisabled);
}

/// The next slower pace that raises the target by [kCalorieStepMinKcal], with the
/// targets worked out as the stored ones are and on the weight they stand on; null
/// when there is none. It is the next one, but for who stands at the least the app
/// plans, where one step can change nothing and two do.
PaceProposal? slowerPace(
  Map<String, dynamic> profile, {
  required DateTime now,
  required bool bodyFatCalcDisabled,
}) {
  final from = profile[kPaceKey] ?? 'balanced';
  final stored = profile['daily_calories'];
  if (stored is! num || !stored.isFinite) return null;
  for (var to = kSlowerPace[from]; to != null; to = kSlowerPace[to]) {
    final inputs = inputsOfStoredTargets({...profile, kPaceKey: to},
        now: now, bodyFatCalcDisabled: bodyFatCalcDisabled);
    if (inputs == null) return null;
    final targets = targetsFor(inputs);
    if (targets.dailyCalories - stored.round() < kCalorieStepMinKcal) continue;
    final numbers = targets.toMap();
    return (
      from: from as String,
      to: to,
      caloriesBefore: stored.round(),
      caloriesAfter: targets.dailyCalories,
      patch: {
        kPaceKey: to,
        for (final k in correctedTargetKeys) k: numbers[k],
      },
    );
  }
  return null;
}
