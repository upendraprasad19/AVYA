import '../../../core/utils/assisted_lift.dart';
import 'models.dart';

/// AS5a-1a (`docs/plans/athlete-state-as5a1a-next-load-rule.md`): the ONE rule
/// for the next load of a lift, from the user's own logged sessions. No clock and
/// no box here, the caller passes them in; only [topSetOf] asks one switch
/// (`isAssistedLift`), and [nextLoad] reads its stamp.
/// Callers: `ProgressionResolver.resolve` (a new phase's starting weights) and
/// the Train screen's TRY line (`train_provider.dart`, AS5a-1b, behind
/// `enable_learned_next_load`).

/// The words that make a lift a lower-body one (its full step: [kFullLegStepFromKg]).
const _lowerBodyKeywords = {
  'legs',
  'leg',
  'quad',
  'hamstring',
  'glute',
  'calf',
  'calves',
  'squat',
  'deadlift',
  'lunge',
  'hip thrust',
  'leg press',
  'romanian deadlift',
  'leg curl',
  'leg extension',
};

/// From this weight a lower-body lift's full step is 5 kg, a tenth of it; below,
/// 2.5 kg: 5 kg more on a 10 kg lunge is half as much again.
const double kFullLegStepFromKg = 50;

/// Logging types that use bodyweight (no weight suggestion).
const _bodyweightTypes = {
  'bodyweight_reps',
  'timed',
  'cardio',
  'distance',
  'reps_only',
};

/// One logged session's hardest set: the heaviest, or on an assisted lift the
/// one with the least help. [date] is the row's `date` parsed with
/// `DateTime.tryParse`; the distinct-day step reads its year, month and day.
class LoggedTopSet {
  const LoggedTopSet({
    required this.date,
    required this.weight,
    required this.reps,
    this.lowReps,
    this.assisted = false,
  });

  final DateTime date;
  final double weight;

  /// Of the first set at [weight].
  final int reps;

  /// The fewest reps of any set at [weight]; null for a row without its sets
  /// (its reps are a sum).
  final int? lowReps;

  /// OI-731: [weight] is the machine's help, so less is harder.
  final bool assisted;
}

/// What the rule did. Set by the branch that ran, never read back from the
/// weight: a floored back-off, the one-rep-max cap and the decay can each leave
/// a weight that looks like another step.
enum NextLoadStep { progress, hold, backOff }

typedef NextLoad = ({double weight, NextLoadStep step});

/// The heaviest set in a logged exercise entry + the reps achieved at it; on an
/// assisted lift (OI-731) the set with the least help above 0.
/// Returns null for bodyweight/timed/cardio types (no load progression) or
/// when no positive weight is found. [date] is the row's own day, parsed by the
/// caller.
LoggedTopSet? topSetOf(Map log, DateTime date) {
  final loggingType = log['logging_type'] as String?;
  if (loggingType != null && _bodyweightTypes.contains(loggingType)) {
    return null;
  }

  final assisted = isAssistedLift('${log['exercise_name']}');
  double bestW = 0;
  int bestReps = 0;
  int? lowReps;
  final setsRaw = log['sets'];
  if (setsRaw is List) {
    for (final s in setsRaw) {
      if (s is! Map) continue;
      final w = _toDouble(s['weight_kg']);
      if (w == null || !w.isFinite || w <= 0) continue;
      final harder = bestW <= 0 || (assisted ? w < bestW : w > bestW);
      if (!harder && w != bestW) continue;
      final reps = _toInt(s['reps_completed'] ?? s['reps']) ?? 0;
      if (harder) {
        bestW = w;
        bestReps = reps;
        lowReps = reps;
      } else if (reps < lowReps!) {
        lowReps = reps;
      }
    }
  }

  if (bestW <= 0) {
    // The one number of a row without its sets is the MOST help: not usable.
    if (assisted) return null;
    // Older rows without a `sets` array — fall back to top-level fields.
    final w = _toDouble(log['weight_kg']);
    if (w == null || !w.isFinite || w <= 0) return null;
    bestW = w;
    // `reps_completed` here is cumulative (Σ set reps); a rough proxy.
    bestReps = _toInt(log['reps_completed']) ?? 0;
  }

  return LoggedTopSet(
      date: date,
      weight: bestW,
      reps: bestReps,
      lowReps: lowReps,
      assisted: assisted);
}

double? _toDouble(Object? v) {
  if (v is double) return v;
  if (v is int) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

int? _toInt(Object? v) {
  if (v is int) return v;
  if (v is double) return v.round();
  if (v is String) return int.tryParse(v);
  return null;
}

/// True in a beginner's first 120 days: RAW `fitness_experience` (NOT
/// effectiveExp, which widens at phase≥3, silently closing the window) and the
/// training age from `onboarding_completed_at`. A null or malformed date is not
/// linear. A value of another type throws: the caller owns that.
bool beginnerLinearOf(Map? profile, DateTime now) {
  final exp = (profile?['fitness_experience'] as String?) ?? '';
  final onboardedAt = DateTime.tryParse(
    (profile?['onboarding_completed_at'] as String?) ?? '',
  );
  if (exp != 'beginner' || onboardedAt == null) return false;
  return now.difference(onboardedAt).inDays < 120;
}

/// The next load for [exerciseName] in kg, rounded to 0.1, from its [last]
/// session's top set. [sessions] (any order, [last] included) feed only the
/// two-bad-days back-off. [decayFactor] scales the start, never the cap.
/// [beginnerNeedsReps] (founder, 2026-12-22): a beginner adds weight only from
/// the bottom of the range (5 with no range), else holds; false adds always.
/// [askedReps] (OI-730): what the plan asked for in the [last] session
/// (`askedRepsOf`); null, or not [graded], is the rule without it.
NextLoad nextLoad({
  required String exerciseName,
  required LoggedTopSet last,
  required List<LoggedTopSet> sessions,
  required String? repRange,
  required bool beginnerLinear,
  required bool beginnerNeedsReps,
  required bool graded,
  required double decayFactor,
  int? askedReps,
}) {
  // est-1RM (Epley) — safety ceiling on the LAST-DEMONSTRATED top set,
  // computed from the ORIGINAL (pre-decay) weight: detraining decay lowers
  // the STARTING weight, never the true single-rep-max cap.
  final est1rm = last.reps > 0
      ? last.weight * (1 + last.reps / 30.0)
      : last.weight;

  // The decayed `base` REPLACES the logged weight in EVERY branch below —
  // INCLUDING the <=0 floor — so decay only ever reduces (a floor reset to the
  // ORIGINAL weight would invert "reduce-only").
  final base = last.weight * decayFactor;

  // W2.1 (Batch 3b-ii): rep-range-aware graded rule when [graded]; else the
  // fixed 10/5 rule.
  final (start, step) = graded
      ? _gradedSuggestion(
          exerciseName,
          base: base,
          reps: last.reps,
          lowReps: last.lowReps,
          askedReps: askedReps,
          repRange: repRange,
          beginnerLinear: beginnerLinear,
          beginnerNeedsReps: beginnerNeedsReps,
          sessions: sessions,
        )
      : _fixedSuggestion(exerciseName,
          base: base,
          reps: last.reps,
          step: _isLowerBody(exerciseName) ? 5.0 : 2.5);

  // OI-731: the reps judge the session as on any lift; the kilos turn round.
  if (last.assisted) {
    return _nextHelp(last.weight, step, afterBreak: decayFactor < 1);
  }

  // Never exceed est-1RM (the pre-decay demonstrated max).
  final weight = est1rm > 0 && start > est1rm ? est1rm : start;

  return (weight: double.parse(weight.toStringAsFixed(1)), step: step);
}

/// OI-731: the next help. Progress takes one step away, or holds at the last step
/// a machine has; a back-off gives one step back; after a break the help stays.
NextLoad _nextHelp(double help, NextLoadStep step, {required bool afterBreak}) {
  final less = lessHelp(help);
  final (weight, done) = switch (step) {
    _ when afterBreak => (help, NextLoadStep.hold),
    NextLoadStep.progress when less != null => (less, step),
    NextLoadStep.backOff => (help + kAssistStepKg, step),
    _ => (help, NextLoadStep.hold),
  };
  return (weight: double.parse(weight.toStringAsFixed(1)), step: done);
}

/// The fixed 10/5 rule: 10 reps or more → progress; 5 to 9 → hold (consolidate
/// before adding load); below 5 → a small back-off to rebuild quality.
(double, NextLoadStep) _fixedSuggestion(
  String exerciseName, {
  required double base,
  required int reps,
  required double step,
}) {
  if (reps >= 10) return (base + step, NextLoadStep.progress);
  if (reps >= 5) return (base, NextLoadStep.hold);
  return (_backOff(exerciseName, base), NextLoadStep.backOff);
}

/// W2.1 rep-range-aware graded rule (ON-branch only), from the ⑦a [base]:
/// beginner-linear → progress (see [nextLoad]); else a small step when the plan's
/// own reps were done (OI-730); else parse the range and progress at
/// `hi`, hold within, and back off ONLY on 2 consecutive distinct days below
/// `lo`. No/invalid range → the fixed 10/5 rule. The Epley clamp is applied by
/// [nextLoad].
(double, NextLoadStep) _gradedSuggestion(
  String exerciseName, {
  required double base,
  required int reps,
  required int? lowReps,
  required int? askedReps,
  required String? repRange,
  required bool beginnerLinear,
  required bool beginnerNeedsReps,
  required List<LoggedTopSet> sessions,
}) {
  final increment =
      _isLowerBody(exerciseName) && base >= kFullLegStepFromKg ? 5.0 : 2.5;
  final parsed = parseRepRange(repRange);
  if (beginnerLinear) {
    // Linear ramp for true newbies.
    return beginnerNeedsReps && reps < (parsed?.$1 ?? 5)
        ? (base, NextLoadStep.hold)
        : (base + increment, NextLoadStep.progress);
  }

  // OI-730 (founder, 2026-12-23): every set at the heaviest weight reached the
  // reps the plan asked for, held inside the range. The top of the range keeps
  // the full step below.
  final (barLo, barHi) = parsed ?? (5, 10);
  if (askedReps != null &&
      lowReps != null &&
      reps < barHi &&
      lowReps >= askedReps.clamp(barLo, barHi)) {
    return (base + _smallStep(base, increment), NextLoadStep.progress);
  }

  if (parsed == null) {
    // No/invalid range → the fixed 10/5 bars.
    return _fixedSuggestion(exerciseName,
        base: base, reps: reps, step: increment);
  }

  final (lo, hi) = parsed;
  // Hit the top of the range → progress.
  if (reps >= hi) return (base + increment, NextLoadStep.progress);
  if (reps >= lo) return (base, NextLoadStep.hold); // within range → hold
  // Below the range → back off ONLY if the top-2 most-recent DISTINCT days are
  // BOTH below `lo` (2-consecutive) — one off day never backs off.
  final recent = _top2DistinctDays(sessions);
  final twoConsecutiveBelow =
      recent.length == 2 && recent.every((s) => s.reps < lo);
  return twoConsecutiveBelow
      ? (_backOff(exerciseName, base), NextLoadStep.backOff)
      : (base, NextLoadStep.hold);
}

/// 10% of [base], rounded up to 0.5 kg, never more than the full [increment]: a
/// full step every phase would take a 4 kg lateral raise to 30 kg in a year.
double _smallStep(double base, double increment) {
  final step = (base * 0.1 / 0.5).ceil() * 0.5;
  return step < increment ? step : increment;
}

/// Back-off magnitude (same as today's fixed rule): −2.5 lower / −1.25 upper,
/// floored to the (decayed) [base] so it never resets upward.
double _backOff(String exerciseName, double base) {
  final backoff = _isLowerBody(exerciseName) ? 2.5 : 1.25;
  final s = base - backoff;
  return s <= 0 ? base : s;
}

/// The 2 most-recent DISTINCT CALENDAR DAYS' top sets (heaviest per day),
/// newest first — for W2.1's 2-consecutive gate. De-dupes by (y,m,d), NOT
/// instant, so a same-day re-log (or a legacy full-timestamp row) can't fill
/// both slots and trip the gate on ONE bad day.
List<LoggedTopSet> _top2DistinctDays(List<LoggedTopSet> sessions) {
  final byDay = <String, LoggedTopSet>{};
  for (final s in sessions) {
    final ymd = '${s.date.year}-${s.date.month}-${s.date.day}';
    final ex = byDay[ymd];
    if (ex == null ||
        (s.assisted ? s.weight < ex.weight : s.weight > ex.weight)) {
      byDay[ymd] = s;
    }
  }
  final days = byDay.values.toList()..sort((a, b) => b.date.compareTo(a.date));
  return days.take(2).toList();
}

/// Whether the lift is a lower-body one, by its name (the size of a step).
bool _isLowerBody(String exerciseName) {
  final lower = exerciseName.toLowerCase();
  return _lowerBodyKeywords.any((kw) => lower.contains(kw));
}
