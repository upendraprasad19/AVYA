// Batch 12-A (W3.5 plateau escalation) — shared exlog_* → e1RM-by-date history.
//
// Extracted VERBATIM from the two hand-rolled copies in `DeloadE1rmScan.scan`
// (W2.4) and `VolumeTitration.resolveDeltas` (W2.7) — and consumed by the new
// W3.5 `PlateauScan` — so ONE loop builds the per-exercise, per-day max-Epley
// e1RM map instead of three (the #1 writer/reader-drift bug class; the same
// rationale that extracted `e1rm.dart`'s `sessionMaxE1rm`). The ONLY per-caller
// difference was the recency `cutoff` (deload/titration 35d, plateau 63d) — now a
// required param. `e1rm.dart` stays a pure math util (no Hive); this
// Hive-Box-reading helper lives separately so that purity is preserved.

import 'package:hive_flutter/hive_flutter.dart';

import 'package:icanbefitter/core/utils/assisted_lift.dart';
import 'package:icanbefitter/core/utils/e1rm.dart';

/// Builds `exerciseName → (istDate → the day's best set)` from the user's
/// `exlog_*` rows in [workoutBox], counting only rows whose IST `date` is on/after
/// [cutoff] (a `YYYY-MM-DD` string; lexical `>=`). A row with no positive load
/// (bodyweight / timed) contributes nothing (`sessionBestSet` returns null), nor
/// does an assisted lift (OI-731: its kilos are help, so an estimate from them
/// rises when the user gets weaker) or a row [where] refuses. Pure read — never mutates the box; crash-safe for a
/// well-formed box.
Map<String, Map<String, BestSet>> buildBestSetByDate(
  Box workoutBox, {
  required String cutoff,
  bool Function(Map row, BestSet best)? where,
}) {
  final byExercise = <String, Map<String, BestSet>>{};
  for (final key in workoutBox.keys) {
    final k = key.toString();
    if (!k.startsWith('exlog_')) continue;
    final log = workoutBox.get(key);
    if (log is! Map) continue;
    final dateStr = log['date'] as String?;
    if (dateStr == null || dateStr.compareTo(cutoff) < 0) continue;
    final name = log['exercise_name'] as String?;
    if (name == null || isAssistedLift(name)) continue;
    final best = sessionBestSet(log);
    if (best == null) continue;
    if (where != null && !where(log, best)) continue;
    final dated = byExercise[name] ??= <String, BestSet>{};
    final prev = dated[dateStr];
    if (prev == null || best.e1rm > prev.e1rm) dated[dateStr] = best;
  }
  return byExercise;
}

/// [buildBestSetByDate] as the bare estimates: `exerciseName → (istDate → MAX
/// Epley e1RM logged that day)`. What the plan's three scans read.
Map<String, Map<String, double>> buildE1rmByDate(
  Box workoutBox, {
  required String cutoff,
}) =>
    {
      for (final lift in buildBestSetByDate(workoutBox, cutoff: cutoff).entries)
        lift.key: {
          for (final day in lift.value.entries) day.key: day.value.e1rm,
        },
    };
