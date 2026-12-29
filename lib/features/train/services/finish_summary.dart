// What one FINISH saved, for the finish screen (first month 1b). Pure.

import 'finish_moments.dart';
import 'finish_pr_lines.dart';

/// The save-time summary: counted from the sets that FINISH actually wrote,
/// so nothing typed afterwards in REVIEW WORKOUT shows as done.
class FinishSummary {
  const FinishSummary({
    required this.sessionDate,
    required this.sets,
    required this.time,
    required this.volumeKg,
    required this.reps,
    required this.seconds,
    this.records = const [],
    this.firstWorkout = false,
    this.fourWeeks,
  });

  /// The day the session was saved under.
  final DateTime sessionDate;
  final int sets;

  /// The session timer as it read at FINISH.
  final String time;
  final double volumeKg;

  /// Cardio and distance slots are not counted (a carry can hold reps).
  final int reps;
  final int seconds;

  /// The records this session raised (`finishPrRecords`).
  final List<FinishPrRecord> records;

  /// This FINISH was the user's first workout ever (first month 1c).
  final bool firstWorkout;

  /// Set when this FINISH closed week 4 of phase 1; null otherwise.
  final FourWeeks? fourWeeks;
}

/// The one rule for the box that says how much was done: kilos; with no kilos
/// the total reps; with neither the total time (the caller formats it). Null =
/// nothing to show. Used by the share card and the finish screen.
({double kg, int reps, int seconds, String kind})? headlineStatOf({
  required double volumeKg,
  required int reps,
  required int seconds,
}) {
  // Under half a kilo would print "0 kg".
  if (volumeKg >= 0.5) {
    return (kg: volumeKg, reps: 0, seconds: 0, kind: 'VOLUME');
  }
  if (reps > 0) return (kg: 0, reps: reps, seconds: 0, kind: 'REPS');
  if (seconds > 0) return (kg: 0, reps: 0, seconds: seconds, kind: 'TIME');
  return null;
}
