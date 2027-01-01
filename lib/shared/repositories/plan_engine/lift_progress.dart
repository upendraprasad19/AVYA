// Captain's Log (athlete state), AS5a-2: the ONE rule for how a lift moves. Pure:
// values in, values out. Plan docs/plans/athlete-state-as5a2-lift-progress.md, D2;
// registry docs/architecture/athlete-state.md. The rows come from
// lift_progress_reader.dart.
//
// The rule in one line: the best set of the last four weeks beside the best set
// of the four weeks before. The BEST of a half, so a deload week, a light day or
// a bad day cannot win. The numbers are proposals (OQ-AS2); the simulation behind
// them is in the plan.

import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/e1rm.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';

/// Half the window, in IST days: one phase of the plan.
const int kLiftHalfDays = 28;

/// Days with the lift each half needs for a usable reading, and for `high`.
const int kLiftUsableDaysPerHalf = 2;
const int kLiftHighDaysPerHalf = 4;

/// One half may hold at most this many times the days of the other: the best of
/// many days beats the best of few by chance alone.
const int kLiftMaxDayRatio = 2;

/// The change of the estimate that counts as movement, and the bar when the two
/// day counts are more than one apart.
const double kLiftMoveShare = 0.04;
const double kLiftMoveShareUneven = 0.06;

enum LiftMovement { up, steady, down }

/// [early] and [late] are the best sets of the two halves, null for a half
/// without a day. [movement] and [change] (a share: 0.05 is 5% up) are null
/// unless the reading is usable. [loggedDays] counts both halves.
typedef LiftProgress = ({
  FactConfidence confidence,
  BestSet? early,
  BestSet? late,
  LiftMovement? movement,
  double? change,
  int loggedDays,
  String? lastDay,
});

/// How a lift moved up to [todayKey], from its best set of each day. A key that
/// is no day, or outside the window (the future too), is skipped. [plateaued]:
/// the plateau rule calls this lift flat, and then it is steady here too.
LiftProgress liftProgressOf(
  Map<String, BestSet> bestByDay,
  String todayKey, {
  required bool plateaued,
}) {
  final today = parseDayKey(todayKey);
  BestSet? early, late;
  var earlyDays = 0, lateDays = 0;
  var earlyHeaviest = 0.0, lateHeaviest = 0.0;
  String? lastDay;
  for (final MapEntry(key: key, value: best) in bestByDay.entries) {
    final day = parseDayKey(key);
    if (today == null || day == null) continue;
    final ago = today.difference(day).inDays;
    if (ago < 0 || ago >= 2 * kLiftHalfDays) continue;
    if (lastDay == null || key.compareTo(lastDay) > 0) lastDay = key;
    if (ago < kLiftHalfDays) {
      lateDays++;
      if (best.heaviest > lateHeaviest) lateHeaviest = best.heaviest;
      if (late == null || _beats(best, late)) late = best;
    } else {
      earlyDays++;
      if (best.heaviest > earlyHeaviest) earlyHeaviest = best.heaviest;
      if (early == null || _beats(best, early)) early = best;
    }
  }
  final fewer = earlyDays < lateDays ? earlyDays : lateDays;
  final more = earlyDays < lateDays ? lateDays : earlyDays;
  if (early == null ||
      late == null ||
      fewer < kLiftUsableDaysPerHalf ||
      more > kLiftMaxDayRatio * fewer) {
    return (
      confidence: FactConfidence.notEnoughData,
      early: early,
      late: late,
      movement: null,
      change: null,
      loggedDays: earlyDays + lateDays,
      lastDay: lastDay,
    );
  }
  final bar = more - fewer > 1 ? kLiftMoveShareUneven : kLiftMoveShare;
  final LiftMovement movement;
  if (plateaued) {
    movement = LiftMovement.steady;
  } else if (late.e1rm > early.e1rm * (1 + bar) && late.weight >= early.weight) {
    movement = LiftMovement.up;
  } else if (late.e1rm < early.e1rm * (1 - bar) &&
      lateHeaviest <= earlyHeaviest) {
    // A heavier set in the late half is a weight record beside this line.
    movement = LiftMovement.down;
  } else {
    movement = LiftMovement.steady;
  }
  return (
    confidence: fewer >= kLiftHighDaysPerHalf
        ? FactConfidence.high
        : FactConfidence.medium,
    early: early,
    late: late,
    movement: movement,
    change: late.e1rm / early.e1rm - 1,
    loggedDays: earlyDays + lateDays,
    lastDay: lastDay,
  );
}

/// The higher estimate; the heavier set when equal.
bool _beats(BestSet a, BestSet b) =>
    a.e1rm > b.e1rm || (a.e1rm == b.e1rm && a.weight > b.weight);
