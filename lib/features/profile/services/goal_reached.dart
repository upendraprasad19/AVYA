// Weight photo timeline, slice 3b (docs/plans/weight-photo-goal-reached.md,
// founder decision D14): when the Home "target reached" card shows. Pure.
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';

/// A reached target, as the card shows it.
typedef GoalReached = ({
  /// `lose_fat` or `build_muscle`.
  String goal,

  /// The weigh-in the approach started from, rounded to one decimal.
  double startKg,
  String startDayKey,

  /// The latest weigh-in, rounded to one decimal.
  double nowKg,

  /// The day the target was first reached in the current run.
  String reachedDayKey,

  /// What "seen" stores: the goal and the target in tenths of a kg.
  String marker,
});

/// How many days after the day the target was reached the card may still
/// appear (0 = that day).
const int kGoalReachedWindowDays = 6;

/// The reached target for [ins] (one weigh-in per day, sorted, as
/// `photoTimelineWeighIns` gives them), or null.
///
/// "Past" = at or past [target] in the goal's direction, in tenths of a kg
/// (a Cut: at or below; a Build: at or above). All must hold:
/// - [goal] is `lose_fat` or `build_muscle`, [target] is finite and above 0;
/// - the latest weigh-in is past. The REACHED RUN is the unbroken stretch of
///   past weigh-ins that ends at the latest; its first day is the day the
///   target was reached;
/// - that day is [todayKey] or at most [kGoalReachedWindowDays] days before
///   it (counted on calendar dates, never on elapsed time), and not after it;
/// - before the run there is an APPROACH: the unbroken stretch of not-past
///   weigh-ins. A history that begins past the target has none: no card.
///
/// The START is the approach's weigh-in farthest from the target (a Cut: the
/// heaviest; a Build: the lightest; a tie: the latest of them). The profile
/// stores no "goal set on" day, so the start is derived from the weigh-ins.
GoalReached? goalReachedFor({
  required String goal,
  required double target,
  required List<(String, double)> ins,
  required String todayKey,
}) {
  final cut = goal == 'lose_fat';
  if (!cut && goal != 'build_muscle') return null;
  if (!target.isFinite || target <= 0) return null;
  if (ins.length < 2) return null;

  bool past(double kg) {
    if (!kg.isFinite) return false;
    final gap = weightGapTenths(kg, target); // target - kg, in tenths
    return cut ? gap >= 0 : gap <= 0;
  }

  final last = ins.length - 1;
  if (!past(ins[last].$2)) return null;
  var runStart = last;
  while (runStart > 0 && past(ins[runStart - 1].$2)) {
    runStart--;
  }
  if (runStart == 0) return null;

  final today = parseDayKey(todayKey);
  final reachedDay = parseDayKey(ins[runStart].$1);
  if (today == null || reachedDay == null) return null;
  final age = today.difference(reachedDay).inDays;
  if (age < 0 || age > kGoalReachedWindowDays) return null;

  var approachStart = runStart - 1;
  while (approachStart > 0 && !past(ins[approachStart - 1].$2)) {
    approachStart--;
  }
  var start = approachStart;
  for (var i = approachStart + 1; i < runStart; i++) {
    final farther =
        cut ? ins[i].$2 >= ins[start].$2 : ins[i].$2 <= ins[start].$2;
    if (farther) start = i;
  }
  if (!ins[start].$2.isFinite) return null;

  return (
    goal: goal,
    startKg: roundChange(ins[start].$2),
    startDayKey: ins[start].$1,
    nowKg: roundChange(ins[last].$2),
    reachedDayKey: ins[runStart].$1,
    marker: '$goal:${(target * 10).round()}',
  );
}
