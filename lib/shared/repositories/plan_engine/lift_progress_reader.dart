// Captain's Log (athlete state), AS5a-2: which logged rows are a lift's progress,
// and the one read of them. Plan docs/plans/athlete-state-as5a2-lift-progress.md,
// D3. The rule itself: lift_progress.dart.

import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/utils/day_key.dart';

import 'e1rm_history.dart';
import 'lift_progress.dart';
import 'plateau_scan.dart';

/// The number logged for an assisted machine is its help, not the load: more is
/// easier. OI-731 brings the rule for every reader of a load.
bool isAssistedLift(String name) =>
    RegExp(r'\bassisted\b', caseSensitive: false).hasMatch(name);

/// The progress of every weighted lift logged in the window that ends on
/// [todayKey], by its stored name. A lift without enough days is in it with
/// `notEnoughData`. Throws on a closed box: the caller wraps it.
Map<String, LiftProgress> liftsProgress(Box workoutBox, String todayKey) {
  final today = parseDayKey(todayKey);
  if (today == null) throw StateError('lift progress: no today');
  final lifts = buildBestSetByDate(
    workoutBox,
    cutoff: dayKeyOf(
        today.subtract(const Duration(days: 2 * kLiftHalfDays - 1))),
    where: (row, best) {
      // The row's own type, so custom lifts count; a missing one reads as
      // weighted, as in the PR rule.
      final type = row['logging_type'];
      if (type != null &&
          type != 'weight_reps' &&
          type != 'weighted_bodyweight') {
        return false;
      }
      // Without its sets a restored row holds the SUM of its reps.
      return best.fromSets && !isAssistedLift('${row['exercise_name']}');
    },
  );
  LiftProgress of(String name, {required bool plateaued}) =>
      liftProgressOf(lifts[name]!, todayKey, plateaued: plateaued);

  final out = <String, LiftProgress>{};
  Set<String>? flat;
  for (final name in lifts.keys) {
    var lift = of(name, plateaued: false);
    if (lift.loggedDays == 0) continue; // logged ahead of today only
    if (lift.confidence.usable) {
      flat ??= {for (final l in PlateauScan.flatCompoundLifts()) l.name};
      if (flat.contains(name)) lift = of(name, plateaued: true);
    }
    out[name] = lift;
  }
  return out;
}
