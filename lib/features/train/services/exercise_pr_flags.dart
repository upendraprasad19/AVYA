// Which exercise-log rows were a personal record when they were logged, by the
// app's ONE PR rule (OI-538 Landing 4e-i-b1, plan
// docs/plans/2026-12-01-coach-parity-l4.md "4e-i-b1").
//
// The rule is the one behind `WorkoutRepository.loadAllExercisePRs`: rows are
// valued by `exercisePrValueOfRow` and dated by `exercisePrDayOfRow`, grouped
// by `exercisePrNameKey`, and on an equal value the earlier resolved day wins,
// a resolved day beats an unresolved one, and on the same day the first row
// walked wins (`exercisePrRowReplaces`). So for every name:
//   (i)  when the app's PR has a resolved day, the flagged row with the latest
//        day IS the app's PR row;
//   (ii) when it has none (or the name has no PR), no row is flagged.
// Pinned by test/contracts/pr_flag_one_rule_behavioral_test.dart.
//
// Pure: no Hive access, no Riverpod. Never throws on a malformed row: a row
// whose value, day or cardio check throws (a non-String `logging_type`, for
// one) has no value and is not flagged (the app's own PR walk would throw on
// it; round 10 seat M F5).

import 'package:icanbefitter/core/services/workout_read_service.dart';

import '../repositories/workout_repository.dart' show ExercisePR;
import 'exercise_pr_series.dart';

/// Hive key -> whether that exercise-log row was a PR when logged, for EVERY
/// key in [keyedRows] (rows in the order the box walks them, as
/// `WorkoutReadService.keyedExlogRows` yields them).
///
/// A row is flagged when it has a resolved day, a positive value, and:
/// (a) its value is strictly greater than every row of an earlier day;
/// (b) its value is at least every value of the name's undated rows;
/// (c) it is its day's best, and the first row walked among that day's rows
///     at that value.
/// Undated rows are never flagged. Values are compared raw across logging
/// types, as the app's PR list does; only cardio splits units (km when any
/// cardio row of the name has km, else seconds).
Map<String, bool> prFlagsOf(
  Iterable<MapEntry<String, Map<String, dynamic>>> keyedRows,
) {
  final run = _PrFlagsRun(keyedRows);
  for (final group in run.groups) {
    for (final _ in run.flagGroupSteps(group)) {}
  }
  return run.out;
}

/// Rows of one name group walked between two pauses of [prFlagsOfYielding].
const int kPrFlagsRowsPerStep = 250;

/// [prFlagsOf] with [yieldNow] awaited between name groups and every
/// [kPrFlagsRowsPerStep] rows inside a group, so a long history (even of one
/// exercise) never blocks the UI isolate in one piece (the exercise-log push,
/// OI-538 4e-i-b1 round 10). Same rule, same body, same result: [keyedRows]
/// must be a snapshot the caller owns (nothing here re-reads it).
Future<Map<String, bool>> prFlagsOfYielding(
  Iterable<MapEntry<String, Map<String, dynamic>>> keyedRows, {
  Future<void> Function()? yieldNow,
}) async {
  final pause = yieldNow ?? () => Future<void>.delayed(Duration.zero);
  final run = _PrFlagsRun(keyedRows);
  var first = true;
  for (final group in run.groups) {
    if (!first) await pause();
    first = false;
    for (final _ in run.flagGroupSteps(group)) {
      await pause();
    }
  }
  return run.out;
}

/// One row's PR state by the rule, with the value the walk gave it (OI-538
/// 4e-i-b2a-i): what the device readers show. [value] is null for a row the
/// walk could not value (no name, no positive value, a malformed field).
class PrFlag {
  const PrFlag({required this.isPr, this.value});

  /// A row with no PR and no value.
  static const PrFlag none = PrFlag(isPr: false);

  final bool isPr;
  final ExercisePrRowValue? value;

  /// The value as the PR list prints it (`ExercisePR.formattedValue`: "82.5
  /// kg", "12 reps", "2m 30s", a distance); `''` with no value, or when the
  /// formatter throws (a +Infinity value).
  String get text {
    final v = value;
    if (v == null) return '';
    try {
      return ExercisePR(
        exerciseName: '',
        loggingType: v.loggingType,
        bestValue: v.value,
        date: DateTime.fromMillisecondsSinceEpoch(0),
        unit: v.statedUnit,
      ).formattedValue;
    } catch (_) {
      return '';
    }
  }
}

/// [prFlagsOf] with each row's value: the SAME walk (one body, one rule), so
/// `prFlagDetailsOf(rows)[k].isPr == prFlagsOf(rows)[k]` for every key. Every
/// key of [keyedRows] is present (`PrFlag.none` for a row with no name).
Map<String, PrFlag> prFlagDetailsOf(
  Iterable<MapEntry<String, Map<String, dynamic>>> keyedRows,
) {
  final run = _PrFlagsRun(keyedRows, values: <String, ExercisePrRowValue>{});
  for (final group in run.groups) {
    for (final _ in run.flagGroupSteps(group)) {}
  }
  final values = run.values!;
  return <String, PrFlag>{
    for (final e in run.out.entries)
      e.key: e.value || values.containsKey(e.key)
          ? PrFlag(isPr: e.value, value: values[e.key])
          : PrFlag.none,
  };
}

/// One evaluation of the rule: the output (every key `false` to start) and
/// the rows grouped by name key, in walk order. [values], when given, is a
/// sink the walk fills with every valued row's value (null for the push).
class _PrFlagsRun {
  _PrFlagsRun(Iterable<MapEntry<String, Map<String, dynamic>>> keyedRows,
      {this.values}) {
    final entries = keyedRows is List<MapEntry<String, Map<String, dynamic>>>
        ? keyedRows
        : keyedRows.toList();
    out = <String, bool>{for (final e in entries) e.key: false};
    final byName = <String, List<MapEntry<String, Map<String, dynamic>>>>{};
    for (final e in entries) {
      // A non-String name is no name (the app's PR walk would throw on it;
      // this rule stays total and leaves the row unflagged).
      final rawName = e.value['exercise_name'];
      final nameKey = exercisePrNameKey(rawName is String ? rawName : '');
      if (nameKey.isEmpty) continue;
      (byName[nameKey] ??= []).add(e);
    }
    groups = byName.values.toList();
  }

  late final Map<String, bool> out;
  late final List<List<MapEntry<String, Map<String, dynamic>>>> groups;
  final Map<String, ExercisePrRowValue>? values;

  /// Flags [group] into [out]. Yields (a pause point, nothing else) every
  /// [kPrFlagsRowsPerStep] rows of the value walk; draining it without
  /// pausing is [prFlagsOf].
  Iterable<void> flagGroupSteps(
      List<MapEntry<String, Map<String, dynamic>>> group) sync* {
    // `cardioExercisesWithKm`'s membership, row by row so one malformed row
    // cannot throw out of the rule.
    var cardioHasKm = false;
    for (final e in group) {
      try {
        if (cardioExercisesWithKm([e.value]).isNotEmpty) {
          cardioHasKm = true;
          break;
        }
      } catch (_) {}
    }

    var undatedFloor = 0.0;
    // day -> the day's best value and the key of the first row walked at it.
    final dayBest = <String, ({double value, String key})>{};
    var walked = 0;
    for (final e in group) {
      if (walked > 0 && walked % kPrFlagsRowsPerStep == 0) yield null;
      walked++;
      final ExercisePrRowValue? v;
      final String? day;
      try {
        v = exercisePrValueOfRow(e.value, cardioHasKm: cardioHasKm);
        if (v == null) continue;
        day = exercisePrDayOfRow(e.value);
      } catch (_) {
        continue; // a malformed row has no value
      }
      values?[e.key] = v;
      if (day == null) {
        if (v.value > undatedFloor) undatedFloor = v.value;
        continue;
      }
      final cur = dayBest[day];
      if (cur == null || v.value > cur.value) {
        dayBest[day] = (value: v.value, key: e.key);
      }
    }

    // Walk the days oldest first; a day's best row is flagged when it beats
    // every earlier day and reaches the undated floor.
    final days = dayBest.keys.toList()..sort();
    var earlierBest = 0.0;
    for (final day in days) {
      final best = dayBest[day]!;
      if (best.value > earlierBest && best.value >= undatedFloor) {
        out[best.key] = true;
      }
      if (best.value > earlierBest) earlierBest = best.value;
    }
  }
}

/// OI-538 4e-i-b2a-ii: the reps of a weighted PR at the flag's own [value],
/// for the coach's PR summary (plan "4e-i-b2a-ii" v6 C).
///
/// `weight_reps` / `weighted_bodyweight` only (a missing `logging_type` is
/// `weight_reps`, as [exercisePrValueOfRow]): the MOST reps among the row's
/// `sets[]` entries whose `weight_kg == value` (exact double equality) and
/// `reps > 0`. With no `sets[]` (absent or empty) and a set count of at most
/// one ([WorkoutReadService.aggregateSetCount]), `reps_completed` when > 0.
/// Otherwise null, never a sum across sets. Total: a throw gives null.
int? exercisePrRepsAtValue(Map<String, dynamic> row, double value) {
  try {
    final type = row['logging_type'] as String? ?? 'weight_reps';
    if (type != 'weight_reps' && type != 'weighted_bodyweight') return null;
    final sets = row['sets'];
    if (sets is List && sets.isNotEmpty) {
      int? best;
      for (final s in sets) {
        if (s is! Map) continue;
        final w = (s['weight_kg'] as num?)?.toDouble();
        if (w != value) continue;
        final r = (s['reps'] as num?)?.toInt() ?? 0;
        if (r > 0 && (best == null || r > best)) best = r;
      }
      return best;
    }
    if (WorkoutReadService.aggregateSetCount(row) <= 1) {
      final r = (row['reps_completed'] as num?)?.toInt();
      return (r != null && r > 0) ? r : null;
    }
    return null;
  } catch (_) {
    return null;
  }
}
