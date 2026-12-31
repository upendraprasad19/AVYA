import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:uuid/uuid.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/services/badge_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/shared/models/achievement_badge.dart';
import 'package:icanbefitter/core/utils/assisted_lift.dart';
import 'package:icanbefitter/core/utils/exercise_volume.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/services/rating_ask.dart';
import 'package:icanbefitter/core/services/seed_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/swap_service.dart' show SwapService;
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart' show utcInstantStamp;
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/exercise_display.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/phase_completion.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/detraining.dart';
import 'package:icanbefitter/core/utils/done_day_numbers.dart';
import 'package:icanbefitter/core/utils/readiness.dart';
import 'package:icanbefitter/core/utils/week_mode_label.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/asked_reps_reader.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_safety.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_show_context.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/warmup_cooldown.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/next_load.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/progression_resolver.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_estimate.dart';
import '../repositories/workout_repository.dart';
import '../services/logged_exercise_count.dart';
import '../services/workout_completion_bookkeeping.dart';
import '../services/superset_persist_logic.dart';
import '../services/log_exercise_logic.dart';
import '../services/chat_logged_exercises.dart';
import '../services/coach_day_completion.dart';
import '../services/log_exercise_flags.dart';
import '../services/past_week_days.dart';
import '../services/session_changes.dart';
import '../services/finish_moments.dart';
import '../services/finish_summary.dart';
import '../services/unfinished_workout_codec.dart';
import '../services/exercise_pr_flags.dart';
import '../services/finish_pr_lines.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'phase_build_running_provider.dart';
import 'package:icanbefitter/core/constants/equipment_defaults.dart';
import '../services/chosen_training_days.dart';

// ── Last Performance Data ────────────────────────────────────────

/// AS5a-1b: what the load rule says for a lift's next session. The card turns it
/// into the TRY line's reps with `tryRepsOf` (the plan's reps are the card's).
class NextTry {
  const NextTry({
    required this.weight,
    required this.step,
    required this.topReps,
  });

  final double weight;
  final NextLoadStep step;

  /// The reps of the last session's heaviest set.
  final int topReps;
}

class LastPerformanceData {
  /// The last session's FIRST set: what the card prefills and compares with.
  final double? lastWeight;
  final int? lastReps;
  final int? lastSets;
  final DateTime? lastDate;

  /// Its heaviest set (on an assisted lift the one with the least help): what
  /// the LAST line names, the set [learnedTry] starts from. Without one given,
  /// the first set.
  final double? topWeight;
  final int? topReps;

  /// The last session's best set without a load (O18): its most reps, or for a
  /// timed exercise its longest hold. Only for the LAST line's words.
  final int? bestReps;
  final int? bestSeconds;

  /// AS5a-1b: the load rule's answer for the next session. Null: no TRY line.
  final NextTry? learnedTry;

  const LastPerformanceData({
    this.lastWeight,
    this.lastReps,
    this.lastSets,
    this.lastDate,
    double? topWeight,
    int? topReps,
    this.bestReps,
    this.bestSeconds,
    this.learnedTry,
  })  : topWeight = topWeight ?? lastWeight,
        topReps = topWeight == null ? lastReps : topReps;

  /// A restored hold has no reps key, so its seconds count too.
  bool get hasData =>
      lastWeight != null ||
      lastReps != null ||
      bestReps != null ||
      bestSeconds != null;
}

/// OI-39 (audit-2026-05-17 Hermes C5) — delegates to
/// `WorkoutReadService.logsForExercise()`. Pre-fix this method
/// iterated `workoutBox.values` inline + filtered by `type == 'exercise_log'`
/// (depended on the writer stamping that string field). Now the read
/// service owns the cross-date scan + name match; this function only
/// extracts the latest row's per-set values for the pre-fill UI.
LastPerformanceData _getLastPerformance(String exerciseName) {
  // exactNameOnly (diagnose 7c3e91): "Push Up to Side Plank" must not inherit
  // "Push Up"'s last reps through the fuzzy contains-match.
  final logs = WorkoutReadService.instance.logsForExercise(
      exerciseName, exactNameOnly: true);
  if (logs.isEmpty) return const LastPerformanceData();
  // logsForExercise returns chronologically sorted (oldest first); last
  // is most recent.
  final latest = logs.last;
  final dateStr = latest['date'] as String?;
  final latestDate = dateStr != null ? DateTime.tryParse(dateStr) : null;

  // Bug a8f1c2 (APK Test #15.3) — pre-fill UX needs FIRST SET values,
  // not workout aggregates. The top-level `reps_completed` / `weight_kg`
  // are SUM/MAX per WorkoutWriteService contract; reading them as
  // "per-set" pre-fills "85 reps" into every set on a 7-set session.
  // Legacy rows (pre-Test-#6) lack sets[] — fall through to null; UI
  // shows empty inputs / prescribed default.
  final sets = latest['sets'];
  double? lastWeight;
  int? lastReps;
  if (sets is List && sets.isNotEmpty) {
    final first = sets.first;
    if (first is Map) {
      lastWeight = (first['weight_kg'] as num?)?.toDouble();
      lastReps = (first['reps'] as num?)?.toInt();
    }
  }
  // Bug a8f1c2 sibling — `set_number` is canonical post-Test-#6,
  // `sets_completed` is legacy. Read both with fallback.
  final lastSets =
      (latest['set_number'] as int?) ?? (latest['sets_completed'] as int?);
  final top = latestDate == null || sets is! List || sets.isEmpty
      ? null
      : topSetOf(latest, latestDate);

  final noLoad = _bestWithoutLoad(exerciseName, latest);

  return LastPerformanceData(
    lastWeight: lastWeight,
    lastReps: lastReps,
    lastSets: lastSets,
    lastDate: latestDate,
    topWeight: top?.weight,
    topReps: (top?.reps ?? 0) > 0 ? top!.reps : null,
    bestReps: noLoad.reps,
    bestSeconds: noLoad.seconds,
    learnedTry: _learnedTry(exerciseName, logs),
  );
}

/// The logging types whose set is told by its reps when it carries no load.
const _toldByReps = {
  'bodyweight_reps',
  'reps_only',
  'weighted_bodyweight',
  'weight_reps',
};

/// The best set of [row] (one logged exercise) told without a load: the most
/// reps, or for a timed one the longest hold. By the type the ROW was logged
/// under: an exercise whose type changed later keeps what was done that day.
/// Nothing for a run or a carry (one number does not say what was done), for a
/// row without its sets (its top-level reps are a sum), without a type, and for
/// an assisted lift (no help logged is a gap, not a record).
({int? reps, int? seconds}) _bestWithoutLoad(
    String exerciseName, Map<String, dynamic> row) {
  final type = row['logging_type'];
  final timed = type == 'timed';
  final sets = row['sets'];
  if (sets is! List ||
      !(timed || _toldByReps.contains(type)) ||
      isAssistedLift(exerciseName)) {
    return (reps: null, seconds: null);
  }
  // Two spellings of each field; a stored 0 must not hide the other one.
  final keys = timed
      ? const ['duration_sec', 'duration_seconds']
      : const ['reps_completed', 'reps'];
  var best = 0;
  for (final s in sets) {
    if (s is! Map) continue;
    for (final k in keys) {
      final v = s[k];
      if (v is num && v.isFinite && v.toInt() > best) best = v.toInt();
    }
  }
  if (best <= 0) return (reps: null, seconds: null);
  return timed ? (reps: null, seconds: best) : (reps: best, seconds: null);
}

/// AS5a-1b: the load rule over [logs] (this lift's rows, oldest first, not
/// empty), from the SAME row as the LAST line; never an older session. Null (no
/// TRY line) when that row has no sets, no load or no load type, or is 22 days
/// old or more: the re-entry rule after a break is the founder's (OI-188). Not 8
/// days: weeks alternate variants, so a lift can be 14 days apart in normal
/// training.
NextTry? _learnedTry(String exerciseName, List<Map<String, dynamic>> logs) {
  try {
    final latest = logs.last;
    final type = latest['logging_type'];
    if (type != 'weight_reps' && type != 'weighted_bodyweight') return null;
    final sets = latest['sets'];
    if (sets is! List || sets.isEmpty) return null;
    if (ProgressionResolver.detrainingFactorSince(latest['date'] as String?) <
        0.925) {
      return null;
    }
    final sessions = <LoggedTopSet>[];
    LoggedTopSet? last;
    for (final log in logs) {
      final date = DateTime.tryParse(log['date'] as String? ?? '');
      last = date == null ? null : topSetOf(log, date);
      if (last != null) sessions.add(last);
    }
    // [last] is now the latest row's own top set.
    if (last == null) return null;

    final graded = PlanEngineFlags.gradedProgressionEnabled;
    final next = nextLoad(
      exerciseName: exerciseName,
      last: last,
      sessions: sessions,
      repRange: _libraryRepRange(exerciseName),
      beginnerLinear: graded && ProgressionResolver.beginnerLinearNow(),
      graded: graded,
      decayFactor: 1.0,
      askedReps: PlanEngineFlags.prescribedRepsProgressEnabled
          ? askedRepsOf(logs.last)
          : null,
    );
    return NextTry(
      weight: next.weight,
      step: next.step,
      topReps: last.reps,
    );
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'learned_try'));
    return null;
  }
}

/// The library `rep_range` of [name], the value the plan's resolver reads; null
/// for a custom exercise or an unreadable library (then the 10 / 5 rule).
String? _libraryRepRange(String name) {
  try {
    return ExerciseRepository.instance.repRangeByExactName(name);
  } catch (_) {
    return null;
  }
}

/// AS5a-0 (diagnose 9c4e7a): the LAST line's data. Rebuilds on an account
/// change (c4055a; `'<anon>'` returns the empty data before any box read,
/// a2d9f4) and on a finished restore. A workout finished in the app
/// (`_persistCompletion`) and an edit-sheet save invalidate it.
final lastPerformanceProvider =
    Provider.family<LastPerformanceData, String>((ref, exerciseName) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  ref.watch(restoreCompletedTickProvider); // AS5a-0: a finished restore
  if (token == '<anon>') return const LastPerformanceData();
  return _getLastPerformance(exerciseName);
});

/// AS5a-0 code review: the LAST the active-workout screen shows. While the
/// session holds [ActiveWorkoutData.lastBeforeSave] for [exerciseName] (taken
/// at FINISH), that value: REVIEW WORKOUT compares with the session before
/// this one. Otherwise [lastPerformanceProvider].
final sessionLastPerformanceProvider =
    Provider.family<LastPerformanceData, String>((ref, exerciseName) {
  final kept = ref.watch(
      activeWorkoutProvider.select((s) => s.lastBeforeSave[exerciseName]));
  return kept ?? ref.watch(lastPerformanceProvider(exerciseName));
});

/// OI-39 (audit-2026-05-17 Hermes C5) — delegates to
/// `WorkoutReadService.logsForExercise()`. Pre-fix iterated workoutBox
/// inline; now reuses the canonical cross-date scan + name match.
final exerciseHistoryProvider =
    Provider.family<List<double>, String>((ref, exerciseName) {
  final logs = WorkoutReadService.instance.logsForExercise(
      exerciseName, exactNameOnly: true);
  final weights = <double>[];
  for (final log in logs) {
    final w = (log['weight_kg'] as num?)?.toDouble();
    if (w != null && w > 0) weights.add(w);
  }
  if (weights.length > 8) {
    return weights.sublist(weights.length - 8);
  }
  return weights;
});

// ── Data Classes ────────────────────────────────────────────────

/// Exercise data used within a workout day.
class ExerciseData {
  final String name;
  final String sets;
  final String reps;
  final String weight;
  final String rest;
  final String loggingType;
  final String? category;
  final List<String>? equipmentNeeded;
  final String? exerciseType; // 'compound' or 'isolation'
  final int? supersetGroup; // null = standalone, 0/1/2... = superset group index
  final String? muscleLabel; // experience-appropriate muscle label (e.g. "Back", "Lats", "Lats (Width)")
  final String? exerciseId; // W3.3 (Batch 11-A): library exercise id — forward-only, null on legacy/custom.

  /// Unit 3C (OI-396): a row's ready-made detail line (`FinisherSafety.detail`, e.g. `8 rounds · 30s fast / 30s
  /// slow`). Set only on finisher rows; a renderer shows it before its timed / reps branch. Null everywhere else.
  final String? detailText;

  /// AS1c session changes (OI-717): the position this exercise fills in the session's planned list
  /// (`ActiveWorkoutData.plannedSnapshot`). Set only by `startWorkout` (through `copyWith`) and carried
  /// by `swapExercise` to the incoming exercise; null for an exercise the user added and for every
  /// exercise built anywhere else. Session-only: never shown, never written to the schedule row.
  final int? plannedSlot;

  const ExerciseData({
    required this.name,
    this.sets = '3',
    this.reps = '10',
    this.weight = '0kg',
    this.rest = '90s',
    this.loggingType = 'weight_reps',
    this.category,
    this.equipmentNeeded,
    this.exerciseType,
    this.supersetGroup,
    this.muscleLabel,
    this.exerciseId,
    this.detailText,
    this.plannedSlot,
  });

  /// Shape-tolerant parse of a raw library `equipment_needed` value. It is a List
  /// on 249/258 rows but was a bare String on 9 (E252–E260 — fixed to Lists in the
  /// library + seed v6). A naive `as List?` cast THREW on the String, crashing the
  /// swap / add-exercise picker (swap_sheets). Never crashes: List → stringified
  /// list; non-empty String → single-element list; null/empty → const [].
  static List<String> parseEquipmentNeeded(dynamic raw) {
    if (raw is List) return raw.map((e) => e.toString()).toList();
    if (raw is String && raw.trim().isNotEmpty) return [raw];
    return const [];
  }

  ExerciseData copyWith({
    String? name,
    String? sets,
    String? reps,
    String? weight,
    String? rest,
    String? loggingType,
    String? category,
    List<String>? equipmentNeeded,
    String? exerciseType,
    int? Function()? supersetGroup,
    String? Function()? muscleLabel,
    String? exerciseId,
    String? Function()? detailText,
    int? Function()? plannedSlot,
  }) {
    return ExerciseData(
      name: name ?? this.name,
      sets: sets ?? this.sets,
      reps: reps ?? this.reps,
      weight: weight ?? this.weight,
      rest: rest ?? this.rest,
      loggingType: loggingType ?? this.loggingType,
      category: category ?? this.category,
      equipmentNeeded: equipmentNeeded ?? this.equipmentNeeded,
      exerciseType: exerciseType ?? this.exerciseType,
      supersetGroup: supersetGroup != null ? supersetGroup() : this.supersetGroup,
      muscleLabel: muscleLabel != null ? muscleLabel() : this.muscleLabel,
      // W3.3 (Batch 11-A): PRESERVE the id — no copyWith changes `name`, so keeping
      // the id is always correct; dropping it would ship the WRITE largely inert.
      exerciseId: exerciseId ?? this.exerciseId,
      detailText: detailText != null ? detailText() : this.detailText,
      plannedSlot: plannedSlot != null ? plannedSlot() : this.plannedSlot,
    );
  }

  /// Whether this exercise is a compound movement (for warm-up auto-suggest).
  bool get isCompound {
    if (exerciseType?.toLowerCase() == 'compound') return true;
    final nameLower = name.toLowerCase();
    return nameLower.contains('bench') ||
        nameLower.contains('squat') ||
        nameLower.contains('deadlift') ||
        nameLower.contains('overhead press') ||
        nameLower.contains('barbell row') ||
        nameLower.contains('pull-up') ||
        nameLower.contains('dip');
  }
}

/// A single day in the workout plan.
class WorkoutDayData {
  final int dayNumber;
  final String name;
  final String subtitle;
  final String? dateLabel; // e.g. "Mon, Mar 24"
  final DateTime? date; // actual calendar date
  final bool isRest;
  final bool isDone;

  /// A sick day (first month 3b): a rest day when protected, else the workout.
  final bool isSick;

  /// Before the user joined: see `DaySwapCopy.isJoinedLater`.
  final bool joinedLater;
  final List<ExerciseData> exercises;
  final List<ExerciseData> warmup;
  final List<ExerciseData> cooldown;

  /// Unit 3C (OI-396): the cardio finisher the user may see (`FinisherSafety.shownOfRow`, one
  /// `FinisherShowContextReader.read()` per build), shown between the main exercises and the cool-down. A checklist
  /// like the warm-up: never logged, never in sets, PRs, `finishGuard` or completion.
  final List<ExerciseData> finisher;

  /// [finisher]'s seconds (`SessionBudget.finisherSecondsOfPlanDay` of the same shown maps): the section's label.
  final int finisherSeconds;

  /// B2 Task 6b: the budget model's minutes for this day (`budgetedDayMinutes`, the
  /// function Home uses too). null (an unreadable day) uses the shared
  /// `fallbackDayMinutes` estimate, about 2.5 minutes a set.
  final int? budgetMinutes;

  /// train-header-b2: the week's character word for the hero label
  /// (`WorkoutScheduleService.weekModeForRow`), or null (the label is omitted).
  final String? weekMode;

  bool get isDeloadWeek => weekMode == weekModeLabel('deload');

  /// The number of LOGGED exercises (the day's workout card list, `loggedExerciseCountForYmd`), or
  /// null when the builder did not read it. Set for a DONE row (60e11c: a done day shows what was
  /// done, `doneDayExerciseCount`) and for a row that stores no `exercises` (a restored
  /// plan-generator row, docs/plans/train-past-week-in-place.md D1/D3). null for a planned row.
  final int? loggedExerciseCount;

  const WorkoutDayData({
    required this.dayNumber,
    required this.name,
    this.subtitle = '',
    this.dateLabel,
    this.date,
    this.isRest = false,
    this.isDone = false,
    this.isSick = false,
    this.joinedLater = false,
    this.exercises = const [],
    this.warmup = const [],
    this.cooldown = const [],
    this.finisher = const [],
    this.finisherSeconds = 0,
    this.budgetMinutes,
    this.weekMode,
    this.loggedExerciseCount,
  });

  int get exerciseCount => isDone
      ? doneDayExerciseCount(
          plannedCount: exercises.length, loggedCount: loggedExerciseCount ?? 0)
      : (exercises.isNotEmpty ? exercises.length : (loggedExerciseCount ?? 0));
  String get estimatedDuration {
    if (isRest) return '';
    if (budgetMinutes != null) return '$budgetMinutes min';
    final totalSets =
        exercises.fold<int>(0, (sum, e) => sum + (int.tryParse(e.sets) ?? 3));
    return '${fallbackDayMinutes(totalSets, emptyDay: 0)} min';
  }
}

// ── Swap exercise data ──────────────────────────────────────────

class SwapExerciseData {
  final String name;
  final String detail;
  final String emoji;

  /// W3.3 (Batch 11-A): the swapped-in exercise's library id, when the picker
  /// row carries one (`ExerciseRepository` seed rows do — the Hive key == id).
  /// null → the swap logs match history by name (forward-only fallback).
  final String? id;

  /// Obs 6, internal-testing batch 2026-09-15: the swapped-IN exercise's own
  /// `logging_type` (from its library/custom-exercise row). Pre-fix this
  /// field did not exist at all, so `_showSwapSheet`'s onSelect
  /// (swap_sheets.dart) fell back to the OUTGOING exercise's loggingType —
  /// swapping a timed exercise for a weight/reps one kept showing the timed
  /// UI until the exercise was removed and re-added. null only for the
  /// `__ADD_MODE__` sentinel, which never reaches a logging-type read.
  final String? loggingType;

  /// The picked exercise's own row: its default sets, reps and rest (OI-762).
  final Map<String, dynamic> row;

  const SwapExerciseData({
    required this.name,
    required this.detail,
    this.emoji = '',
    this.id,
    this.loggingType,
    this.row = const {},
  });

  /// This exercise in the slot of [current]: it keeps the slot's sets, reps,
  /// weight and rest while both are counted in the same thing, else it brings
  /// its own (OI-762: 45 seconds of a plank became 45 push-ups).
  ExerciseData inSlotOf(ExerciseData current) {
    final numbers = SwapService.ownPrescription(row, loggingType ?? 'weight_reps',
        slotType: current.loggingType,
        slotSets: current.sets,
        slotReps: current.reps);
    final own = SwapService.sameMeasure(
            current.loggingType, current.reps, loggingType, numbers.reps)
        ? null
        : numbers;
    return ExerciseData(
      name: name,
      sets: own == null ? current.sets : '${own.sets}',
      reps: own == null ? current.reps : own.reps,
      weight: own == null ? current.weight : '0kg',
      rest: own == null ? current.rest : '${own.restSeconds}s',
      // Obs 6: the SWAPPED-IN exercise's own logging type, never the outgoing
      // one's. '' when the picker's row carries none: swapExercise() runs this
      // through LoggingTypeResolver.resolve(), which only trusts a non-EMPTY
      // direct value and otherwise looks the NEW exercise up by name. Falling
      // back to the outgoing type here would short-circuit that lookup.
      loggingType: loggingType ?? '',
      category: current.category,
      equipmentNeeded: current.equipmentNeeded,
      // W3.3 (Batch 11-A): the swapped-IN exercise's library id (from the
      // picker row), so its logs match history by id going forward.
      exerciseId: id,
    );
  }
}

/// [created], an own exercise just made from inside a swap, in the slot of
/// [slot]: the form's sets and reps, which the user has just seen or typed (a
/// hold's seconds are its reps, OI-762; a run is one), and the slot's for what
/// the form left out, while both are counted in the same thing.
ExerciseData createdInSlotOf(Map<String, dynamic> created, ExerciseData slot) {
  final type = (created['logging_type'] as String?) ?? 'weight_reps';
  final own = SwapService.ownPrescription(created, type,
      slotType: slot.loggingType,
      slotSets: created['default_sets'] ?? slot.sets,
      slotReps: slot.reps);
  final same =
      SwapService.sameMeasure(slot.loggingType, slot.reps, type, own.reps);
  final namesReps = created['default_reps'] != null ||
      created['default_duration_seconds'] != null;
  final namesRest = created['default_rest_secs'] != null;
  return ExerciseData(
    name: (created['name'] as String?) ?? 'Exercise',
    sets: '${own.sets}',
    reps: same && !namesReps ? slot.reps : own.reps,
    weight: same ? slot.weight : '0kg',
    rest: same && !namesRest ? slot.rest : '${own.restSeconds}s',
    loggingType: type,
    category: (created['category'] as String?) ?? slot.category,
    equipmentNeeded: created['equipment_needed'] == null
        ? slot.equipmentNeeded
        : ExerciseData.parseEquipmentNeeded(created['equipment_needed']),
    // W3.3 (Batch 11-A): a just-created custom exercise usually has no
    // library id (null -> name fallback, correct); carry one if present.
    exerciseId: created['id'] as String?,
  );
}

// sampleSwapExercises removed — ExerciseSwapSheet queries Hive exerciseBox
// via ExerciseRepository.instance directly.

// ── Exercise map parser (shared for exercises, warmup, cooldown) ──

/// Parse a duration in seconds for a `timed` exercise.
///
/// Reads numeric fields first (`prescribed_time_secs`, `default_duration_secs`),
/// then falls back to parsing the `default_reps` text field which can take many
/// shapes in the bundled exercise library:
///   "30-60 sec"     → 45  (median of range)
///   "60 sec"        → 60
///   "3 min rounds"  → 180 (minutes → seconds)
///   "5-10 sec"      → 7
///   "45-60 sec each"→ 52
///   "varies"        → 30  (default fallback)
///
/// Returns 30 if everything fails. The UI must NEVER render `0s` for a timed
/// exercise — that's the Bug #16 regression we're guarding against.
/// Public so the dual-key duration contract is directly behavior-testable
/// (custom-picker-fix B-pass F2).
int parseTimedDurationSecs(Map<String, dynamic> m) {
  // 1. Prefer explicit numeric fields if present.
  final prescribed = m['prescribed_time_secs'];
  if (prescribed is int && prescribed > 0) return prescribed;
  if (prescribed is num && prescribed > 0) return prescribed.toInt();

  final defaultSecs = m['default_duration_secs'];
  if (defaultSecs is int && defaultSecs > 0) return defaultSecs;
  if (defaultSecs is num && defaultSecs > 0) return defaultSecs.toInt();

  // custom-picker-fix (B-pass F2): the UI creation sheet and the AI writer
  // (WorkoutRepository.createCustomExercise) both store the Hive-canonical
  // `default_duration_seconds`; restore keeps the CLOUD column name
  // `default_duration_secs`. Read both — a UI-created timed custom was
  // otherwise invisible to this parser and fell through to the reps-text
  // heuristic (or the 30s floor).
  final defaultSeconds = m['default_duration_seconds'];
  if (defaultSeconds is int && defaultSeconds > 0) return defaultSeconds;
  if (defaultSeconds is num && defaultSeconds > 0) {
    return defaultSeconds.toInt();
  }

  // 2. Parse the text field (`reps`/`prescribed_reps`/`default_reps`).
  final raw = [m['reps'], m['prescribed_reps'], m['default_reps']]
          .whereType<String>()
          .firstOrNull ??
      '';
  if (raw.isEmpty) return 30;

  final lower = raw.toLowerCase();
  // Extract all numbers in the text.
  final numbers = RegExp(r'\d+')
      .allMatches(lower)
      .map((m) => int.tryParse(m.group(0) ?? '') ?? 0)
      .where((n) => n > 0)
      .toList();
  if (numbers.isEmpty) return 30;

  // Compute the average (handles both single value and ranges like "30-60").
  final avg = numbers.reduce((a, b) => a + b) ~/ numbers.length;

  // Detect time unit. Default unit is seconds.
  if (lower.contains('min') || lower.contains('m ')) {
    // Minutes → seconds
    return avg * 60;
  }
  // Anything else (sec, s, "each", "rounds", bare number) → treat as seconds.
  return avg > 0 ? avg : 30;
}

List<ExerciseData> _parseExerciseMaps(List? raw) {
  if (raw == null || raw.isEmpty) return const [];
  return raw.map((e) {
    final m = e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{};
    final equipList = ExerciseData.parseEquipmentNeeded(m['equipment_needed']);

    String? category = m['category'] as String?;
    if (category == null || category.isEmpty) {
      final name = (m['exercise_name'] as String? ?? '').toLowerCase();
      final exId = m['exercise_id'] as String?;
      if (exId != null && exId.isNotEmpty) {
        final libEx = ExerciseRepository.instance.getById(exId);
        category = libEx?['category'] as String?;
      }
      if (category == null || category.isEmpty) {
        final results = ExerciseRepository.instance.search(name);
        if (results.isNotEmpty) {
          category = results.first['category'] as String?;
        }
      }
    }

    final loggingType = m['logging_type'] as String? ?? 'weight_reps';

    // For timed exercises, normalise `reps` to a clean numeric string of seconds
    // so downstream UI can parse it without re-deriving from the messy text.
    // Fixes Bug #16: Plank/Dead Bug previously rendered as "0s" because their
    // default_reps was "30-60 sec" which int.tryParse() returned null on.
    final String repsValue;
    if (loggingType == 'timed') {
      repsValue = '${parseTimedDurationSecs(m)}';
    } else {
      repsValue = m['reps'] as String? ??
          m['prescribed_reps'] as String? ??
          m['default_reps'] as String? ??
          '10';
    }

    // Resolve muscle label using the exercise library entry when available,
    // falling back to the parsed category so beginners at minimum see "Back".
    String? muscleLabel;
    final exerciseName = (m['exercise_name'] as String? ?? m['name'] as String? ?? '').toLowerCase();
    Map<String, dynamic>? libEntry;
    final exId = m['exercise_id'] as String?;
    if (exId != null && exId.isNotEmpty) {
      libEntry = ExerciseRepository.instance.getById(exId);
    }
    libEntry ??= ExerciseRepository.instance.search(exerciseName).firstOrNull;
    if (libEntry != null) {
      muscleLabel = ExerciseDisplay.formatMuscleLabel(libEntry);
    } else if (category != null && category.isNotEmpty) {
      // No library entry — synthesise a minimal map so formatMuscleLabel
      // can still return the category-level label for beginner/intermediate.
      muscleLabel = ExerciseDisplay.formatMuscleLabel({'category': category, 'target_focus': ''});
    }

    return ExerciseData(
      name: m['exercise_name'] as String? ?? m['name'] as String? ?? 'Unknown',
      sets: '${m['sets'] ?? m['prescribed_sets'] ?? m['default_sets'] ?? 3}',
      reps: repsValue,
      weight: '0kg',
      rest: '${m['rest_seconds'] ?? 60}s',
      loggingType: loggingType,
      category: category,
      equipmentNeeded: equipList,
      exerciseType: m['exercise_type'] is List
          ? ((m['exercise_type'] as List).isNotEmpty
              ? (m['exercise_type'] as List).first.toString()
              : null)
          : m['exercise_type'] as String?,
      supersetGroup: m['superset_group'] as int?,
      muscleLabel: muscleLabel,
      // W3.3 (Batch 11-A): thread the library exercise id from the schedule row.
      exerciseId: m['exercise_id'] as String?,
    );
  }).toList();
}

/// Unit 3C (OI-396, round 2 B-F1 / round 3 B-F2): the SHOWN finisher's maps as display rows. Not
/// [_parseExerciseMaps]: its timed path turns `reps` into seconds by [parseTimedDurationSecs], which ignores
/// `duration_seconds` (8 bike rounds would read "30s"), and its library lookups would label a burpee with whatever
/// row `search` finds. A finisher row carries its own [ExerciseData.detailText] and no muscle label.
List<ExerciseData> _parseFinisherMaps(List<Map<String, dynamic>> shown) => [
      for (final m in shown)
        ExerciseData(
          name: m['exercise_name'] as String? ?? m['name'] as String? ?? 'Unknown',
          sets: '${m['sets'] ?? 1}',
          reps: '${m['reps'] ?? ''}',
          rest: '${m['rest_seconds'] ?? 0}s',
          loggingType: m['logging_type'] as String? ?? 'timed',
          category: 'finisher',
          exerciseId: m['exercise_id'] as String?,
          detailText: FinisherSafety.detail(m['sets'], m['reps']),
        ),
    ];

// ── Current Plan ─────────────────────────────────────────────────

class CurrentPlanData {
  final int phase;
  final String phaseName;
  final int currentWeek;
  final String focus;
  final List<List<WorkoutDayData>> weeks;
  final bool hasPlan;
  final bool isGenerating; // true when plan generation is in progress

  const CurrentPlanData({
    this.phase = 1,
    this.phaseName = 'Foundation',
    this.currentWeek = 1,
    this.focus = 'Movement patterns & baseline strength',
    this.weeks = const [],
    this.hasPlan = false,
    this.isGenerating = false,
  });

  /// Get workouts for a specific week (1-indexed).
  List<WorkoutDayData> getWeek(int weekNumber) {
    final index = weekNumber - 1;
    if (index < 0 || index >= weeks.length) return [];
    return weeks[index];
  }

  /// The plan has not begun: somebody who joined at the weekend starts on Monday (OI-769).
  bool get startsLater {
    final days = getWeek(currentWeek);
    final today = istTodayStr();
    return days.isNotEmpty &&
        days.every((d) =>
            d.date != null && formatDateKey(d.date!).compareTo(today) > 0);
  }

  /// Get today's workout (first non-rest, non-done workout in current week).
  WorkoutDayData? get todayWorkout {
    final weekDays = getWeek(currentWeek);
    final todayStr = istTodayStr();

    // First, try to find the workout for today's actual date.
    for (final day in weekDays) {
      if (day.date != null) {
        final dayStr = formatDateKey(day.date!);
        if (dayStr == todayStr && !day.isRest && !day.isDone) return day;
      }
    }

    // Monday's session is not today's.
    if (startsLater) return null;

    // Fallback: first non-rest, non-done workout in current week.
    // ⚠ This can return a day whose `date` is in the PAST (today had no match).
    // Fine for DISPLAY ("your next unfinished workout"), but never treat the
    // returned day's `date` as the session date — see the clamp in
    // `completeWorkout`, and prefer `workoutDayForDate` when the caller needs
    // "the workout scheduled for THIS date".
    for (final day in weekDays) {
      if (!day.isRest && !day.isDone) return day;
    }
    return null;
  }
}

/// Pure: resolves the date a COMPLETED session must be logged under.
///
/// A session belongs to the day it was PERFORMED. [scheduledDate] (the plan-day
/// being performed) is honoured ONLY when it already IS today —
/// [CurrentPlanData.todayWorkout]'s fallback can hand back a PAST day, and
/// logging to it wrote `exlog_<pastDate>`/`wlog_<pastDate>` and marked the PAST
/// schedule row completed while today's row stayed `planned` forever,
/// corrupting every downstream reader of the log date (streak, PRs,
/// ProgressionResolver, e1RM history, adherence).
///
/// Extracted pure so the guard is behaviorally testable without driving the
/// whole `completeWorkout` side-effect chain — same pattern as
/// `RankService.shouldPromote` (rule 21 / `feedback_source_grep_false_confidence`).
DateTime resolveSessionDate({
  required DateTime? scheduledDate,
  required DateTime now,
}) {
  if (scheduledDate == null) return now;
  return formatDateKey(scheduledDate) == formatDateKey(now)
      ? scheduledDate
      : now;
}

/// Resolves the weekly-streak identity, the `streaks` row key, and the day
/// counts for ONE completion — the four values `completeWorkout` needs to
/// reckon the weekly streak.
///
/// Two defects live in the block this replaces (diagnose `<6hex>`):
///
///  1. **The streak was dead during a hold week.** `getCurrentWeekNumber()`
///     clamps to `[1,4]` and a hold starts at `plan_start + 28`, so the dedup
///     gate was `4 != 4` → `current_streak_weeks` froze for the whole hold, and
///     the row key was always week 4's Monday → every hold completion
///     OVERWROTE that one row (cloud `streaks` is `UNIQUE(user_id, week_start)`).
///  2. **`planned` and `completedCount` filtered differently.** `planned` took
///     `type == 'workout'` while the numerator took no type filter at all. At
///     100% template conversion `planned == 0`, and the caller gates BOTH the
///     increment and the row write on `planned > 0` — so a PRO user with a
///     fully self-built week and perfect adherence got zero streak credit and
///     no cloud row. Both sides now share [isTrainingDayType].
///
/// ⚠️ The two arms use DIFFERENT week numbers, and conflating them is a live
/// regression. The NON-HOLD arm must stay CLAMPED: a plan window can extend
/// `plan_end` without moving `plan_start` (a hold; the deleted `redoWeek4` did
/// too), so a user who has rolled week 4
/// sits at a true date-index ≥ 5 while `getCurrentWeekNumber()` reports 4.
/// Feeding an unclamped index to `getWeek()` would hand them a different week's
/// rows and a different row key. The unclamped index exists
/// ONLY in the hold arm and must never reach `getWeek()`.
///
/// ⚠️ [planStart] MUST equal the Hive `plan_start_date`. Both arms re-read it
/// internally (`getCurrentWeekNumber`, `getWeek`), so a disagreeing value
/// yields a coherent-looking but meaningless record. Production hoists it from
/// `getPlanStartDate()`; tests must seed both consistently.
///
/// [holdOrdinal] is `null` when not holding — the caller sources it from
/// `holdStatusProvider`, the ONE hold branch point per the
/// `hold_display_read_path` contract.
///
/// Extracted (both arms, not just the hold math) so every assertion is testable
/// without driving `completeWorkout`, which needs full `startWorkout` state and
/// fans out to Sync/Rank/Badge — same pattern as [resolveSessionDate].
({
  int streakWeekId,
  int weekKey,
  bool weekIsCurrent,
  DateTime? weekStartDate,
  int planned,
  int completedCount
})
    resolveStreakWeekState({
  required WorkoutScheduleReadService readSvc,
  required DateTime? planStart,
  required int? holdOrdinal,
  required DateTime workoutDate,
  bool countStartedWeek = false,
}) {
  // A workout begun on Sunday and finished on Monday belongs to Sunday's week,
  // whatever the plan's week number or phase is by now: count that calendar
  // week by its dates. Active Workout only ([countStartedWeek]); a coach log
  // for an old week still earns no credit.
  if (countStartedWeek &&
      calendarWeekKey(workoutDate) < calendarWeekKey(istDateOf(nowWall()))) {
    final day = DateTime(workoutDate.year, workoutDate.month, workoutDate.day);
    final monday = readSvc.normalizeToMonday(day);
    final rows = [
      for (var i = 0; i < 7; i++)
        readSvc.getScheduleForDate(
            DateTime(monday.year, monday.month, monday.day + i)),
    ].whereType<Map<String, dynamic>>().where((r) => isTrainingDayType(r['type']));
    return (
      streakWeekId: 0,
      weekKey: calendarWeekKey(workoutDate),
      weekIsCurrent: true,
      weekStartDate: monday,
      planned: rows.length,
      completedCount: rows.where((r) => r['status'] == 'completed').length,
    );
  }

  // The INJECTED ordinal only says "holding or not" (null for a non-holder,
  // from holdStatusProvider). The ordinal that actually drives the
  // COUNTS is re-derived from workoutDate, because the two can disagree:
  // holdStatusProvider computes todayHoldOrdinal from nowWall() at provider-
  // BUILD time and is cached until currentPlanProvider invalidates, which
  // completeWorkout does only at its very last statement. A session left
  // foregrounded across a Sunday→Monday midnight rollover (a late workout with
  // the screen awake — DayRolloverObserver fires only on resumed/paused, never
  // mid-foreground) therefore carries an ordinal for the PREVIOUS hold week
  // while workoutDate is already in the next one. Trusting it would key the
  // row to one week and populate it from another. Re-deriving makes the
  // identity, the row key and the counts describe the SAME week by
  // construction. A null here means workoutDate is not a hold day at all (the
  // hold elapsed, or the user rolled out of it) → take the clamped arm.
  final effectiveOrdinal = (holdOrdinal == null || planStart == null)
      ? null
      : readSvc.holdOrdinalForDate(workoutDate);

  if (effectiveOrdinal == null || planStart == null) {
    // NON-HOLD — CLAMPED. Value-identical to the pre-fix behaviour except that
    // both counts now share one predicate.
    final weekNum = readSvc.getCurrentWeekNumber();
    final weekDays = readSvc.getWeek(weekNum);
    return (
      streakWeekId: weekNum,
      weekKey: calendarWeekKey(workoutDate),
      // The counts come from the CLAMPED plan week. Once the plan window has
      // rolled on (a hold, an expired phase) that week is a PREVIOUS calendar
      // week whose rows still read "completed", so it must not count again.
      weekIsCurrent: planStart != null &&
          calendarWeekKey(planStart.add(Duration(days: (weekNum - 1) * 7))) ==
              calendarWeekKey(workoutDate),
      weekStartDate: planStart?.add(Duration(days: (weekNum - 1) * 7)),
      planned: weekDays.where((d) => isTrainingDayType(d['type'])).length,
      completedCount: weekDays
          .where((d) =>
              isTrainingDayType(d['type']) && d['status'] == 'completed')
          .length,
    );
  }

  // HOLD — UNCLAMPED date-week index, derived BY DATE. Never `4 + ordinal`:
  // `holdWeek()` places the hold in the calendar week containing today, so a
  // late return leaves a real gap (ordinal 1 can sit at date-week 8) and the
  // ordinal is a LABEL, not a date offset. Never `HoldWeekInfo.weekStart`
  // either — that is the first SURVIVING hold date, so a missing Monday row
  // makes it a Tuesday, which is wrong for a row key.
  final holdMonday = readSvc.normalizeToMonday(workoutDate);
  final ps = DateTime(planStart.year, planStart.month, planStart.day);
  // Date-sourced via `_holdDatesByOrdinal` → `getScheduleForDate`, so the
  // completed-in-future normalization guard applies; and it already skips rest
  // rows BEFORE incrementing either counter, so this arm is symmetric by
  // construction and needs no separate numerator filter.
  final sessions = readSvc.holdWeekSessionProgress(effectiveOrdinal);
  return (
    streakWeekId: (holdMonday.difference(ps).inDays ~/ 7) + 1,
    weekKey: calendarWeekKey(workoutDate),
    weekIsCurrent: true,
    weekStartDate: holdMonday,
    planned: sessions.total,
    completedCount: sessions.completed,
  );
}

/// A key that is unique per CALENDAR week: the days since the epoch of that
/// week's Monday (UTC-built, so no DST drift). Slice D (diagnose `b7d3e5`).
///
/// The plan's week id is NOT unique: the non-hold arm clamps it to 1..4 and it
/// restarts with every phase, so a marker holding "the id last counted" would
/// block a later week that shares the id (counted week 4, then three weeks that
/// do not qualify, then week 4 of the next phase). The calendar week never
/// repeats.
/// Reads the persisted week marker (`progress['last_counted_week_key']`) as an
/// int, tolerating a numeric double (a cloud value restored with the wider
/// kill switch on) and treating anything else as "never counted" (-1).
int lastCountedWeekKeyFrom(Object? raw) => raw is num ? raw.toInt() : -1;

int calendarWeekKey(DateTime workoutDate) {
  final day = DateTime.utc(workoutDate.year, workoutDate.month, workoutDate.day);
  final monday = day.subtract(Duration(days: day.weekday - DateTime.monday));
  return monday.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
}

/// Slice D (diagnose `b7d3e5`, founder decision D5): the weekly-streak counter
/// and its marker after one completed workout.
///
/// The marker means "the calendar week LAST COUNTED" ([calendarWeekKey]), so it
/// is stamped ONLY when the counter increments. It used to be stamped on every
/// completion, which made the first session of a week block the qualifying later
/// one (6 planned, threshold 5: the marker already equalled the week by the fifth
/// session, so the week never counted).
///
/// Forward-only: [streakWeeks] never decreases and [lastCountedWeekKey] is
/// returned unchanged unless the week counts. No retroactive credit.
({int weeks, int marker}) weeklyStreakAfterCompletion({
  required int streakWeeks,
  required int lastCountedWeekKey,
  required int weekKey,
  required bool weekIsCurrent,
  required int planned,
  required int completedCount,
}) {
  // [weekIsCurrent] false = the counts describe a PREVIOUS calendar week (the
  // plan window rolled on and the clamped week reads stale completed rows).
  final counts = weekIsCurrent &&
      planned > 0 &&
      completedCount >= (planned * 0.8).ceil() &&
      weekKey != lastCountedWeekKey;
  return counts
      ? (weeks: streakWeeks + 1, marker: weekKey)
      : (weeks: streakWeeks, marker: lastCountedWeekKey);
}

/// Builds a [WorkoutDayData] for [date] directly from that date's `schedule_*`
/// row — the SAME source Home's Today card renders from
/// (`todayWorkoutProvider` → `getScheduleForDate`) — so the workout that
/// STARTS is always the workout that was DISPLAYED.
///
/// Deliberately NOT [CurrentPlanData.todayWorkout]: that getter's fallback
/// returns "first non-rest, non-done workout in the current week" when today
/// has no match, which can be a different (past) day than the card showed.
///
/// Returns null for a rest day, a row with no exercises, or no row at all —
/// callers should not offer START in those states.
WorkoutDayData? workoutDayForDate(DateTime date) {
  final row = WorkoutScheduleService.instance.getScheduleForDate(date);
  if (row == null) return null;

  final type = row['type'] as String? ?? 'rest';
  if (PlanEngineFlags.isRestDayConsideringLogged(type)) return null;

  final exercises = _parseExerciseMaps(row['exercises'] as List?);
  if (exercises.isEmpty) return null;

  final week = (row['week'] as int?) ?? 1;
  final dayOfWeek = (row['day_of_week'] as int?) ?? 0;
  // Unit 3C (OI-396): the finisher the user may see, one context read for this build. OI-770: the warm-up too.
  final showContext = FinisherShowContextReader.read();
  final shownFinisher = FinisherSafety.shownOfRow(row, showContext);
  final shownDay = WarmupCooldownSelector.shownDay(row, showContext.injuries);

  return WorkoutDayData(
    dayNumber: (week - 1) * 7 + dayOfWeek + 1,
    name: (row['workout_name'] as String? ?? 'Workout').toUpperCase(),
    subtitle: '${row['workout_focus'] ?? ''} · ${countLabel(exercises.length, 'exercise')}',
    date: date,
    isRest: false,
    isDone: (row['status'] as String?) == 'completed',
    exercises: exercises,
    warmup: _parseExerciseMaps(shownDay['warmup'] as List?),
    cooldown: _parseExerciseMaps(shownDay['cooldown'] as List?),
    finisher: _parseFinisherMaps(shownFinisher),
    finisherSeconds: SessionBudget.finisherSecondsOfPlanDay(shownFinisher),
    budgetMinutes: budgetedDayMinutes(shownDay, finisher: shownFinisher),
    weekMode: WorkoutScheduleService.instance.weekModeForRow(row, date),
  );
}

/// ONE schedule row -> one Train day object (docs/plans/train-past-week-in-place.md D1).
/// Extracted verbatim from `currentPlanProvider`'s day loop so the current-phase list and the PAST-week
/// list (`pastWeekDaysProvider`) build their rows through the SAME code; the literal goldens in
/// `test/contracts/workout_day_data_from_row_test.dart` were captured before the extraction.
/// [w] only feeds the `dayNumber` label of a row without a date. [loggedExerciseCount] is the logged
/// count the past list passes for a row that stores no exercises; null for the current phase.
WorkoutDayData workoutDayDataFromScheduleRow(
  Map<String, dynamic> dayMap, {
  required int w,
  required FinisherShowContext finisherContext,
  int? loggedExerciseCount,
}) {
  final type = dayMap['type'] as String? ?? 'rest';
  final isRest = PlanEngineFlags.isRestDayConsideringLogged(type);
  final status = dayMap['status'] as String? ?? 'planned';
  final exercises = _parseExerciseMaps(dayMap['exercises'] as List?);
  final shownDay = WarmupCooldownSelector.shownDay(dayMap, finisherContext.injuries);
  final warmup = _parseExerciseMaps(shownDay['warmup'] as List?);
  final cooldown = _parseExerciseMaps(shownDay['cooldown'] as List?);
  final shownFinisher =
      isRest ? const <Map<String, dynamic>>[] : FinisherSafety.shownOfRow(dayMap, finisherContext);

  // Parse date for label and actual DateTime.
  final dateStr = dayMap['date'] as String?;
  String? dateLabel;
  DateTime? parsedDate;
  if (dateStr != null) {
    parsedDate = DateTime.tryParse(dateStr);
    if (parsedDate != null) {
      const dayNames = [
        'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'
      ];
      const monthNames = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      dateLabel =
          '${dayNames[parsedDate.weekday - 1]}, ${monthNames[parsedDate.month - 1]} ${parsedDate.day}';
    }
  }

  return WorkoutDayData(
    dayNumber:
        (w - 1) * 7 + (dayMap['day_of_week'] as int? ?? 0) + 1,
    name: (dayMap['workout_name'] as String? ?? 'Rest Day')
        .toUpperCase(),
    subtitle: isRest
        ? 'Recovery & mobility'
        : '${dayMap['workout_focus'] ?? ''} \u00b7 ${countLabel(exercises.length, 'exercise')}',
    dateLabel: dateLabel,
    date: parsedDate,
    isRest: isRest,
    isDone: status == 'completed',
    isSick: isSickRow(dayMap),
    joinedLater: DaySwapCopy.isJoinedLater(dayMap),
    exercises: exercises,
    warmup: warmup,
    cooldown: cooldown,
    finisher: _parseFinisherMaps(shownFinisher),
    finisherSeconds: SessionBudget.finisherSecondsOfPlanDay(shownFinisher),
    budgetMinutes: isRest ? null : budgetedDayMinutes(shownDay, finisher: shownFinisher),
    weekMode: isRest
        ? null
        : WorkoutScheduleService.instance
            .weekModeForRow(dayMap, parsedDate),
    loggedExerciseCount: loggedExerciseCount,
  );
}

class CurrentPlanNotifier extends Notifier<CurrentPlanData> {
  /// Auto-generates a workout plan from local Hive profile data.
  ///
  /// Fire-and-forget async: after the plan is written to Hive,
  /// [ref.invalidateSelf()] triggers a rebuild so the UI picks up the new data.
  /// Also ensures exerciseBox is seeded before generation.
  void _autoGeneratePlan(
      Map<String, dynamic> profile, Map<String, dynamic>? progress) {
    final goal = profile['primary_goal'] as String? ?? 'general_fitness';
    final equipment =equipmentAccessOf(profile);
    final daysPerWeek = (profile['days_per_week'] as num?)?.toInt() ?? 4;
    final experience = profile['fitness_experience'] as String? ?? 'beginner';
    final phase = (progress?['current_phase'] as int?) ?? 1;
    // U4: thread injuries so the auto-regenerated plan excludes contraindicated
    // exercises (vocab canonicalized centrally in generateV4).
    final injuries = InjuryVocab.fromProfile(profile['injuries']);

    // A phase advance holds the window mid-write (plan_start/plan_end land
    // before the new rows): this repair would regenerate the OLD phase over it.
    // Wait for the advance to finish, then rebuild (a failed advance leaves no
    // rows, so that rebuild runs the repair as before). d9b3e7, B-pass finding 1.
    final advancing =
        SyncFlags.proPhaseEnsureEnabled ? phaseAdvanceInFlight : null;
    if (advancing != null) {
      unawaited(advancing.whenComplete(() {
        try {
          ref.invalidateSelf();
        } catch (_) {
          // disposed while waiting - nothing to refresh
        }
      }));
      return;
    }

    // Fire-and-forget async: generation writes to Hive, then invalidateSelf
    // triggers build() to re-run with the newly written plan data.
    () async {
      try {
        // Guard: ensure exercise data is seeded before generation.
        final exerciseBox = HiveService.instance.exerciseBox;
        if (exerciseBox.isEmpty) {
          await SeedService.instance.seedIfNeeded();
          // If still empty after seeding, abort — no exercises to build a plan from.
          if (exerciseBox.isEmpty) return;
        }

        // The days the user chose to train on, if any (AS5b-2).
        final preferredDays = chosenTrainingDays(daysPerWeek);

        await WorkoutScheduleService.instance.generateAndSchedule(
          goal: goal,
          equipment: equipment,
          daysPerWeek: daysPerWeek,
          startDate: DateTime.now(),
          experienceLevel: experience,
          phase: phase,
          preferredDays: preferredDays,
          injuries: injuries, // U4
        );

        // KEY FIX: Invalidate self AFTER generation completes so build()
        // re-runs and reads the freshly written plan from Hive.
        ref.invalidateSelf();
        // Also refresh home calendar so newly scheduled days appear immediately.
        ref.invalidate(calendarWeekProvider);
      } catch (e) {
        // Log but don't crash — plan generation failure is non-fatal.
        // User will see empty state and can retry via pull-to-refresh.
      }
    }();
  }

  @override
  CurrentPlanData build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return const CurrentPlanData();
    // OI-646: re-read once a phase build is OVER, whichever caller ran it (the
    // header's week and Train's list follow). The false edge only: on the true
    // edge the new window can be written with no row yet, and a rebuild there
    // would take the repair branch below.
    ref.listen<bool>(phaseBuildRunningProvider, (prev, next) {
      if (prev == true && next == false) ref.invalidateSelf();
    });
    final repo = WorkoutRepository.instance;
    final progress = UserRepository.instance.getProgress();
    final phase = (progress?['current_phase'] as int?) ?? 1;
    // Use calendar-based week (derived from plan_start_date + today) so the
    // "Week N hasn't started yet" message is always accurate.  Falls back to
    // the Hive-stored value when no plan is scheduled yet.
    final calendarWeek = WorkoutScheduleService.instance.getCurrentWeekNumber();
    final week = calendarWeek > 0
        ? calendarWeek
        : ((progress?['current_week'] as int?) ?? 1);

    final planExists = repo.hasPlan();
    if (!planExists) {
      // No plan generated yet — try to auto-generate from local profile.
      final profile = UserRepository.instance.getProfile();
      if (profile != null && profile['primary_goal'] != null) {
        // Profile exists locally — generate plan silently (async).
        // After generation completes, ref.invalidateSelf() triggers rebuild.
        _autoGeneratePlan(profile, progress);
        return CurrentPlanData(
          phase: phase,
          phaseName: 'Generating',
          currentWeek: week,
          focus: 'Generating your personalised workout plan...',
          weeks: const [],
          hasPlan: false,
          isGenerating: true,
        );
      }
      return CurrentPlanData(
        phase: phase,
        phaseName: 'No Plan',
        currentWeek: week,
        focus: 'Complete onboarding to generate your personalised plan.',
        weeks: const [],
        hasPlan: false,
      );
    }

    // Check if schedule entries are intact (plan metadata exists but
    // schedule_* entries were lost — e.g., partial Hive/IndexedDB clear).
    final week1Days = repo.getWeek(1);
    final hasWorkoutDays = week1Days.any((d) => d['type'] == 'workout');
    if (!hasWorkoutDays) {
      // Plan metadata exists but schedule is empty — regenerate.
      final profile = UserRepository.instance.getProfile();
      if (profile != null) {
        _autoGeneratePlan(profile, progress);
        // Return generating state while async regeneration runs.
        return CurrentPlanData(
          phase: phase,
          phaseName: 'Regenerating',
          currentWeek: week,
          focus: 'Rebuilding your workout schedule...',
          weeks: const [],
          hasPlan: false,
          isGenerating: true,
        );
      }
    }

    // Read plan metadata for phase name/focus.
    final planMap = repo.getCurrentPlanMap();
    // Phase name is derived from the phase NUMBER (canonical cycle) so it never
    // drifts from current_phase — the plan blob's `name` can be stale/polluted
    // (diagnose 2026-06-06; banner/letterhead used to read a hardcoded
    // "Foundation"). focus still comes from the plan.
    final phaseName = WorkoutScheduleService.instance.phaseName(phase);
    final focus =
        planMap?['focus'] as String? ?? 'Movement patterns & baseline strength';

    // Determine the actual number of weeks in the plan.
    // Phase 1 (Foundation) is always exactly 4 weeks.
    // PRO phases (II onward) may have more weeks — scan Hive for the max.
    final int totalWeeks;
    if (phase <= 1) {
      totalWeeks = 4;
    } else {
      int scanned = 4;
      for (int w = 5; w <= 12; w++) {
        if (repo.getWeek(w).isEmpty) break;
        scanned = w;
      }
      totalWeeks = scanned;
    }

    // Build weeks from Hive schedule data.
    // Unit 3C (OI-396): the finisher display rule's inputs, read ONCE for this build.
    final finisherContext = FinisherShowContextReader.read();
    // 60e11c: a DONE row shows the logged count. The dates that hold logs are
    // read ONCE per build (a key scan), and the count only for a completed
    // row among them; neither read may fail the tab.
    final countReader = ref.read(pastDayLoggedCountReaderProvider);
    var logDates = const <String>{};
    try {
      logDates = WorkoutReadService.instance.datesWithExerciseLogs();
    } catch (e) {
      unawaited(ErrorTelemetry.logEvent('logged_count_failed',
          message: 'logdates error=${e.runtimeType}'));
    }
    final weeks = <List<WorkoutDayData>>[];
    for (int w = 1; w <= totalWeeks; w++) {
      final weekDays = repo.getWeek(w);
      final dayDataList = <WorkoutDayData>[];

      for (final dayMap in weekDays) {
        final ymd = dayMap['date'];
        dayDataList.add(workoutDayDataFromScheduleRow(dayMap,
            w: w,
            finisherContext: finisherContext,
            loggedExerciseCount: dayMap['status'] == 'completed' &&
                    ymd is String &&
                    logDates.contains(ymd)
                ? countReader(ymd)
                : null));
      }

      // If no schedule data for this week, add placeholder days.
      if (dayDataList.isEmpty) {
        for (int d = 0; d < 7; d++) {
          dayDataList.add(WorkoutDayData(
            dayNumber: (w - 1) * 7 + d + 1,
            name: 'NO PLAN',
            subtitle: 'Generate a plan first',
            isRest: true,
          ));
        }
      }

      weeks.add(dayDataList);
    }

    return CurrentPlanData(
      phase: phase,
      phaseName: phaseName,
      currentWeek: week,
      focus: focus,
      weeks: weeks,
      hasPlan: true,
    );
  }

  /// Refresh plan data (e.g. after onboarding or workout completion).
  void refresh() {
    ref.invalidateSelf();
  }
}

final currentPlanProvider =
    NotifierProvider<CurrentPlanNotifier, CurrentPlanData>(
        CurrentPlanNotifier.new);

// ── Free-tier "Hold the Line" display state ──────────────────────

/// Read-only display state for the free-tier hold mechanic (always on since
/// Unit 3D-b, OI-175).
///
/// This is the **single branch point** every hold-aware UI surface reads —
/// widgets never touch `PlanEngineFlags` or Hive directly. When the flag is OFF
/// this is always [HoldStatusData.empty], so every consumer renders exactly what
/// it rendered before the hold surfaces existed (the byte-identical-when-OFF
/// property the ship-dark tier rests on; pinned by the `ship-dark` group in
/// `test/contracts/hold_display_read_path_test.dart`, which reads THIS provider
/// through a ProviderContainer with hold rows present and the flag OFF).
///
/// Hold weeks deliberately do NOT flow through `CurrentPlanData.currentWeek` /
/// `getCurrentWeekNumber()`, which stay clamped to the phase's 1-4. Hold rows are
/// stamped `week = 4 + ordinal`, and `CurrentPlanData.weeks` only holds 4 entries
/// for phase 1, so `getWeek(5)` is empty — holds are addressed by ORDINAL and
/// DATE instead. See `docs/plan-reviews/free-tier-hold-findings.md`.
class HoldStatusData {
  /// True when TODAY falls inside a materialized hold week.
  final bool isHolding;

  /// The hold number covering today (H1, H2, …), or null when not holding.
  final int? todayHoldOrdinal;

  /// Every materialized hold week, ordinal-ascending — the H-chip strip.
  final List<HoldWeekInfo> holds;

  /// Completed / scheduled workout days within TODAY's hold week (0/0 when not
  /// holding) — the "4 / 5 SESSIONS" readout.
  final int sessionsCompleted;
  final int sessionsTotal;

  const HoldStatusData({
    this.isHolding = false,
    this.todayHoldOrdinal,
    this.holds = const [],
    this.sessionsCompleted = 0,
    this.sessionsTotal = 0,
  });

  /// The flag-OFF / never-held state.
  static const HoldStatusData empty = HoldStatusData();

  /// Fraction of this hold week's sessions completed, in `[0, 1]`. 0 when the
  /// week has no scheduled workout days (guards a divide-by-zero on an all-rest
  /// week).
  double get sessionProgress =>
      sessionsTotal == 0 ? 0 : sessionsCompleted / sessionsTotal;
}

final holdStatusProvider = Provider<HoldStatusData>((ref) {
  ref.watch(currentPlanProvider); // rebuild on (re)materialize / hold write

  final readService = ref.read(workoutScheduleReadServiceProvider);
  // `activeHoldWeeks()` / `activeHoldOrdinalFor()` are the production entry
  // points (FOB-1), shared with `weekIdentity()`, so the hold read surface is
  // decided in ONE place — see WorkoutScheduleReadService.
  final holds = readService.activeHoldWeeks();
  if (holds.isEmpty) return HoldStatusData.empty;

  // `nowWall()` (not DateTime.now()) so the dev time-travel / year-sim seam that
  // holdWeek() writes against also drives what "today" means when reading back.
  final todayOrdinal = readService.activeHoldOrdinalFor(nowWall());
  if (todayOrdinal == null) {
    // Past holds exist but today isn't one of them (e.g. the user advanced, or
    // the hold week has elapsed). Show the chips; don't claim to be holding.
    return HoldStatusData(holds: holds);
  }

  final progress = readService.holdWeekSessionProgress(todayOrdinal);
  return HoldStatusData(
    isHolding: true,
    todayHoldOrdinal: todayOrdinal,
    holds: holds,
    sessionsCompleted: progress.completed,
    sessionsTotal: progress.total,
  );
});

/// The honest week identity for today, reactive to plan (re)materialization —
/// the widget-side entry point to [WeekIdentity]. Non-widget callers
/// (`ai_snapshot_builder`, repositories) use
/// `WorkoutScheduleReadService.weekIdentity()` directly; both share the ONE
/// flag gate in the service.
///
/// Watches `currentPlanProvider` for the same reason `holdStatusProvider` does:
/// taking a hold writes schedule rows, and a stale identity would print the
/// pre-hold week counter until something else happened to invalidate.
final weekIdentityProvider = Provider<WeekIdentity>((ref) {
  ref.watch(currentPlanProvider);
  return ref.read(workoutScheduleReadServiceProvider).weekIdentity();
});

// ── Selected Week ────────────────────────────────────────────────

/// The Train tab's selected week (Unit 3D-b, d80; round 1 B-F1): the week the
/// list below the chips shows, and whether the USER picked it ([picked]) or it
/// is the default. During a hold the default week is not lit (only the H chip
/// is "you are here"); a week the user tapped is. No `==` override; nothing
/// depends on that: tapping the week already shown changes [picked] from false
/// to true, so a value `==` would notify too (B-pass seat B F4).
class SelectedWeek {
  const SelectedWeek(this.week, {this.picked = false});

  /// 1-indexed week in the phase (clamped program week by default).
  final int week;

  /// True only after a chip tap ([SelectedWeekNotifier.select]); every
  /// invalidation and the auth rebuild reset it to false.
  final bool picked;
}

class SelectedWeekNotifier extends Notifier<SelectedWeek> {
  @override
  SelectedWeek build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // Default to the calendar week that contains today so the chip for
    // the current date range is highlighted when the Train tab opens.
    // Falls back to the stored progress week if no plan is scheduled yet.
    final calendarWeek = WorkoutScheduleService.instance.getCurrentWeekNumber();
    if (calendarWeek > 0) return SelectedWeek(calendarWeek);
    final progress = UserRepository.instance.getProgress();
    return SelectedWeek((progress?['current_week'] as int?) ?? 1);
  }

  void select(int week) {
    state = SelectedWeek(week, picked: true);
  }
}

final selectedWeekProvider = NotifierProvider<SelectedWeekNotifier, SelectedWeek>(
    SelectedWeekNotifier.new);

// ── Past week in the Train list (docs/plans/train-past-week-in-place.md D2/D3) ──

/// A past-phase week picked on the strip. [dates] are the stored `yyyy-MM-dd` strings of the chip's
/// rows (frozen at tap time), [phaseStart] the raw date of the group's first row (not always a Monday):
/// the chip's range text is [pastWeekRangeLabel] of `(phaseStart, weekInPhase)`.
class PastWeekSelection {
  const PastWeekSelection({
    required this.phaseNumber,
    required this.weekInPhase,
    required this.dates,
    required this.phaseStart,
  });

  final int phaseNumber;
  final int weekInPhase;
  final List<String> dates;
  final String phaseStart;
}

/// The picked past week, or null. Watches [selectedWeekProvider] (which watches the auth token), so a
/// current/future chip tap, every `ref.invalidate(selectedWeekProvider)` and an account switch reset it.
class PastWeekSelectionNotifier extends Notifier<PastWeekSelection?> {
  @override
  PastWeekSelection? build() {
    ref.watch(selectedWeekProvider);
    return null;
  }

  /// Sets the view (null clears it). A plain assignment: the strip owns the toggle (a re-tap of the lit
  /// chip sends null), so two taps in one frame cannot close the view by double-toggling here.
  void select(PastWeekSelection? selection) {
    state = selection;
  }
}

final pastWeekSelectionProvider =
    NotifierProvider<PastWeekSelectionNotifier, PastWeekSelection?>(
        PastWeekSelectionNotifier.new);

/// Seam: how many exercise logs a past date holds. Read only for a day that stores no exercises and
/// whose date is known to hold logs (never a scan for a date without), overridable by a counting fake.
final pastDayLoggedCountReaderProvider =
    Provider<int Function(String ymd)>((ref) => loggedExerciseCountForYmd);

/// The picked past week as the SAME [WorkoutDayData] objects the current week's list renders, or null
/// (no selection, or a signed-out window). A malformed row is skipped and reported, never thrown.
final pastWeekDaysProvider = Provider<List<WorkoutDayData>?>((ref) {
  final token = ref.watch(authUserIdTokenProvider);
  if (token == '<anon>') return null;
  final selection = ref.watch(pastWeekSelectionProvider);
  if (selection == null) return null;
  ref.watch(currentPlanProvider); // completion, edit-log, coach log, swap and regen all invalidate it
  final schedule = ref.read(workoutScheduleReadServiceProvider);
  final reads = WorkoutReadService.instance;
  final countReader = ref.read(pastDayLoggedCountReaderProvider);
  // A throw in these two reads must not reach `_buildContent` (the whole tab would show "Failed to
  // load"): no log dates just means no logged-count fallback, as for a date without logs.
  var logDates = const <String>{};
  try {
    logDates = reads.datesWithExerciseLogs();
  } catch (e) {
    unawaited(ErrorTelemetry.logEvent('past_week_row_skipped',
        message: 'logdates error=${e.runtimeType}'));
  }
  final finisherContext = FinisherShowContextReader.read();
  final out = <WorkoutDayData>[];
  for (final ymd in selection.dates) {
    try {
      final row = schedule.getScheduleForDate(pastWeekDateTime(ymd));
      if (row == null) continue;
      final view = pastDayView(
        row,
        wlogName: pastDayWantsLogName(row) ? reads.workoutLogNameForIstDate(ymd) : null,
        loggedCount: pastDayWantsLoggedCount(row, hasLogs: logDates.contains(ymd))
            ? countReader(ymd)
            : null,
      );
      out.add(workoutDayDataFromScheduleRow(
        view.row,
        w: selection.weekInPhase,
        finisherContext: finisherContext,
        loggedExerciseCount: view.loggedCount,
      ));
    } catch (e, st) {
      unawaited(ErrorTelemetry.logEvent('past_week_row_skipped',
          message: 'date=$ymd error=${e.runtimeType}'));
      if (kDebugMode) debugPrint('[pastWeekDays] skipped $ymd: $e\n$st');
    }
  }
  return out;
});

// ── Expanded Day ────────────────────────────────────────────────

class ExpandedDayNotifier extends Notifier<int?> {
  @override
  int? build() {
    // A past-week pick (or clearing it) collapses the expanded row: the index means another day now.
    ref.watch(pastWeekSelectionProvider);
    return null;
  }

  void toggle(int dayIndex) {
    state = state == dayIndex ? null : dayIndex;
  }

  void collapse() {
    state = null;
  }
}

final expandedDayProvider =
    NotifierProvider<ExpandedDayNotifier, int?>(ExpandedDayNotifier.new);

// ── Active Workout State ─────────────────────────────────────────

/// Input values captured for a single set.
class SetInputValues {
  final double? weight;
  final int? reps;
  final int? durationSeconds;
  final double? distanceKm;

  const SetInputValues({this.weight, this.reps, this.durationSeconds, this.distanceKm});
}

/// One in-workout MOVE, computed by `moveExerciseInSession`
/// (`services/exercise_move_logic.dart`) and applied by
/// [ActiveWorkoutNotifier.applyExerciseMove]: the reordered list plus every
/// index-keyed field remapped by the same permutation.
class ExerciseMoveResult {
  /// The exact state this result was computed from. A result is a full
  /// snapshot of the index-keyed fields, so applying it to any later state
  /// (a set toggled, a swap) would silently revert that change.
  final ActiveWorkoutData basedOn;
  final List<ExerciseData> exercises;
  final Map<String, bool> checkedSets;
  final Map<String, bool> warmUpSets;
  final Map<String, SetInputValues> setInputValues;
  final Set<String> suggestedInputs;

  const ExerciseMoveResult({
    required this.basedOn,
    required this.exercises,
    required this.checkedSets,
    required this.warmUpSets,
    required this.setInputValues,
    required this.suggestedInputs,
  });
}

class ActiveWorkoutData {
  final WorkoutDayData? workoutDay;
  final List<ExerciseData> exercises;
  final int elapsedSeconds;
  final Map<String, bool> checkedSets; // "exerciseIndex-setIndex" -> true
  final Map<String, SetInputValues> setInputValues; // "exerciseIndex-setIndex" -> values
  final Map<String, bool> warmUpSets; // "exerciseIndex-setIndex" -> true if warm-up
  final bool isComplete;
  final bool isSaved; // true once completeWorkout() has written to Hive
  final List<String> detectedPRs; // PR descriptions detected on save

  /// What the FINISH that saved this session wrote; null until then.
  final FinishSummary? finishSummary;
  // Superset manual grouping (session-only override, not persisted)
  final int? supersetGroupingSourceIndex; // exercise index being grouped
  final bool isSupersetGroupMode; // true when user is picking a partner
  // ⑦(b) session-time detraining resume cut (session-only, NOT persisted).
  // 1.0 = no cut; <1.0 scales the last-logged-weight prefill for a user
  // resuming after a training gap. MUST be threaded through copyWith or the
  // 1×/sec timer's copyWith(elapsedSeconds:) resets it to 1.0 within a frame.
  final double sessionDetrainingFactor;
  // ⑥ Batch 6 (W2.3) today's readiness level (Green/Yellow/Red) or null
  // (flag OFF / no check-in). Set once at startWorkout; MUST be threaded
  // through copyWith or the 1×/sec elapsed-timer reverts it (⑦b F1 footgun).
  // The Red isolation SET-DROP is baked into `exercises` at startWorkout (6-A);
  // this field drives the merged session banner. The Yellow/Red LOAD cut is 6-B.
  final ReadinessLevel? readinessLevel;
  // One-LOG flow (flag `enable_log_exercise_button`, docs/plans/log-exercise-flip.md
  // §2): keys '$exIdx-$setIdx-$field' (field: weight|duration|distance) of
  // fields whose text the APP put there and the user has not typed in. Drives
  // the faded render (`isFaded`). Session-only; MUST be threaded through
  // copyWith (the 1×/sec timer).
  final Set<String> suggestedInputs;
  // Names of exercises the user RE-OPENED (§1). Never pruned in a session; the
  // FINISH guard filters it to exercises present now with nothing to save.
  final Set<String> reopenedExercises;
  // Coach workout parity 1c (OI-491): exercises the coach already logged in
  // chat for the session date, keyed by `exerciseNameKey` (chatLoggedKey).
  // ONE snapshot taken at [ActiveWorkoutNotifier.startWorkout] (plus the
  // introduced-name read of a swap/add). The coach's sets live ONLY here,
  // never in checkedSets/setInputValues, so FINISH cannot save them again.
  // MUST be threaded through copyWith (the 1x/sec timer).
  final Map<String, ChatLoggedExercise> loggedInChat;

  // AS1c session changes (OI-717, docs/plans/athlete-state-as1c-session-changes.md D3):
  // session-only facts set ONCE by `startWorkout` and never changed after; the
  // save records them (`WorkoutWriteService.recordSessionChanges`). Carried by
  // copyWith (the 1x/sec timer rebuilds the state every second). A state with no
  // [sessionId] (one not made by `startWorkout`) records nothing.
  final String? sessionId;
  final DateTime? sessionStartedAt;

  /// The planned list (`session_changes.dart` `plannedEntry`): after the
  /// duplicate-name drop and BEFORE the Red-readiness set drop.
  final List<Map<String, dynamic>> plannedSnapshot;

  /// The Red-readiness set drop (`readinessDropEntry`), or null.
  final Map<String, dynamic>? readinessDrop;

  /// AS5a-0 code review (diagnose 9c4e7a): each exercise's LAST as it stood
  /// before FINISH wrote this session's rows, taken ONCE at the first save
  /// attempt. REVIEW WORKOUT (and a session whose save failed after writing)
  /// keeps comparing with the session before this one through
  /// [sessionLastPerformanceProvider]. Session-only; carried by copyWith.
  final Map<String, LastPerformanceData> lastBeforeSave;

  /// Finish panel: [finishReady] became true at least once in this session, so
  /// FINISH stays fixed at the bottom from then on. Set only by the notifier's
  /// `state` setter. Session-only; carried by copyWith.
  final bool everythingLoggedOnce;

  /// Finish panel: [logSecondsKey] of a set -> [elapsedSeconds] at its last LOG
  /// (written by `logSets`, read by [finishSeconds]). Session-only; carried by
  /// copyWith.
  final Map<String, int> logSeconds;

  /// When the last set was logged (START, before the first one). Moved only by
  /// the notifier's `state` setter when the number of checked sets grows. It
  /// decides how long an unfinished workout lives after midnight
  /// (`unfinishedWorkoutLives`). Null: not begun by START.
  final DateTime? lastSetAt;

  const ActiveWorkoutData({
    this.workoutDay,
    this.exercises = const [],
    this.elapsedSeconds = 0,
    this.checkedSets = const {},
    this.setInputValues = const {},
    this.warmUpSets = const {},
    this.isComplete = false,
    this.isSaved = false,
    this.detectedPRs = const [],
    this.finishSummary,
    this.supersetGroupingSourceIndex,
    this.isSupersetGroupMode = false,
    this.sessionDetrainingFactor = 1.0,
    this.readinessLevel,
    this.suggestedInputs = const {},
    this.reopenedExercises = const {},
    this.loggedInChat = const {},
    this.sessionId,
    this.sessionStartedAt,
    this.plannedSnapshot = const [],
    this.readinessDrop,
    this.lastBeforeSave = const {},
    this.everythingLoggedOnce = false,
    this.logSeconds = const {},
    this.lastSetAt,
  });

  ActiveWorkoutData copyWith({
    WorkoutDayData? workoutDay,
    List<ExerciseData>? exercises,
    int? elapsedSeconds,
    Map<String, bool>? checkedSets,
    Map<String, SetInputValues>? setInputValues,
    Map<String, bool>? warmUpSets,
    bool? isComplete,
    bool? isSaved,
    List<String>? detectedPRs,
    FinishSummary? finishSummary,
    int? Function()? supersetGroupingSourceIndex,
    bool? isSupersetGroupMode,
    double? sessionDetrainingFactor,
    ReadinessLevel? readinessLevel,
    Set<String>? suggestedInputs,
    Set<String>? reopenedExercises,
    Map<String, ChatLoggedExercise>? loggedInChat,
    Map<String, LastPerformanceData>? lastBeforeSave,
    bool? everythingLoggedOnce,
    Map<String, int>? logSeconds,
    DateTime? lastSetAt,
  }) {
    return ActiveWorkoutData(
      workoutDay: workoutDay ?? this.workoutDay,
      exercises: exercises ?? this.exercises,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      checkedSets: checkedSets ?? this.checkedSets,
      setInputValues: setInputValues ?? this.setInputValues,
      warmUpSets: warmUpSets ?? this.warmUpSets,
      isComplete: isComplete ?? this.isComplete,
      isSaved: isSaved ?? this.isSaved,
      detectedPRs: detectedPRs ?? this.detectedPRs,
      finishSummary: finishSummary ?? this.finishSummary,
      supersetGroupingSourceIndex: supersetGroupingSourceIndex != null
          ? supersetGroupingSourceIndex()
          : this.supersetGroupingSourceIndex,
      isSupersetGroupMode: isSupersetGroupMode ?? this.isSupersetGroupMode,
      sessionDetrainingFactor:
          sessionDetrainingFactor ?? this.sessionDetrainingFactor,
      readinessLevel: readinessLevel ?? this.readinessLevel,
      suggestedInputs: suggestedInputs ?? this.suggestedInputs,
      reopenedExercises: reopenedExercises ?? this.reopenedExercises,
      loggedInChat: loggedInChat ?? this.loggedInChat,
      // AS1c (OI-717): set once by startWorkout, carried unchanged.
      sessionId: sessionId,
      sessionStartedAt: sessionStartedAt,
      plannedSnapshot: plannedSnapshot,
      readinessDrop: readinessDrop,
      lastBeforeSave: lastBeforeSave ?? this.lastBeforeSave,
      everythingLoggedOnce: everythingLoggedOnce ?? this.everythingLoggedOnce,
      logSeconds: logSeconds ?? this.logSeconds,
      lastSetAt: lastSetAt ?? this.lastSetAt,
    );
  }

  // ⑥ Batch 6 (W2.3 / 6-B) — the effective load-prefill factor for [ex],
  // combining ⑦b's session detraining cut with the readiness cut via
  // LARGER-CUT-WINS (min factor): never double-dips, never applies a SMALLER cut
  // than either mechanism alone. The readiness cut is COMPOUND-only (isolation
  // gets the Red set-drop instead, 6-A). Flag OFF / green / no check-in →
  // readinessLevel is null → returns sessionDetrainingFactor verbatim (⑦b,
  // byte-identical). Applied at the SINGLE load multiplication (exercise_card).
  // Semantics of the log→next-session baseline: a deload day logs at the cut
  // (correct — the day WAS lighter, no false PR); the next session's prefill
  // then starts from that log and RECOVERS the moment the user logs their real
  // weight — identical to ⑦b's accepted gap-cut behaviour (a conservative
  // one-session suggestion, not a permanent re-anchor).
  double effectiveLoadFactor(ExerciseData ex) {
    final rf = _readinessLoadFactor(ex);
    return rf < sessionDetrainingFactor ? rf : sessionDetrainingFactor;
  }

  /// Whether the TRY line may stand for [ex]: not while a session cut is on
  /// (6-B, "never shame"), and not in a deload week, whose point is less.
  bool showsTry(ExerciseData ex) =>
      effectiveLoadFactor(ex) >= 1.0 &&
      !(workoutDay?.isDeloadWeek ?? false);

  /// What the kilos prefilled from the last session are multiplied by:
  /// [effectiveLoadFactor], but 1.0 on an assisted lift (OI-731), where fewer
  /// kilos are less help. The TRY line stays hidden by [showsTry].
  double prefillLoadFactor(ExerciseData ex) =>
      isAssistedLift(ex.name) ? 1.0 : effectiveLoadFactor(ex);

  double _readinessLoadFactor(ExerciseData ex) {
    final isCompound = ex.exerciseType == 'compound';
    switch (readinessLevel) {
      case ReadinessLevel.red:
        return isCompound ? 0.90 : 1.0; // −10% compound loads
      case ReadinessLevel.yellow:
        return isCompound ? 0.93 : 1.0; // −7% compound loads
      case ReadinessLevel.green:
      case null:
        return 1.0;
    }
  }

  int get totalSets =>
      exercises.fold<int>(0, (sum, e) => sum + (int.tryParse(e.sets) ?? 3));

  int get completedSets => checkedSets.keys
      .where((key) => !warmUpSets.containsKey(key))
      .length;

  double get progressPercent =>
      totalSets > 0 ? completedSets / totalSets : 0.0;

  /// The ONE save predicate (docs/plans/log-exercise-flip.md §3): a set
  /// [completeWorkout] writes is checked, not a warm-up, and has captured
  /// values. The FINISH guard, the working counts and the zero-set block
  /// (OI-361) read it through [saveableSetIndexes], so they cannot drift from
  /// the save.
  bool wouldSaveSet(int exerciseIndex, int setIndex) {
    final key = '$exerciseIndex-$setIndex';
    return checkedSets.containsKey(key) &&
        !warmUpSets.containsKey(key) &&
        setInputValues[key] != null;
  }

  /// The set indexes [completeWorkout] saves for [exerciseIndex], in order:
  /// the template count extended by any checked key beyond it.
  List<int> saveableSetIndexes(int exerciseIndex) {
    if (exerciseIndex < 0 || exerciseIndex >= exercises.length) return const [];
    var maxSetLog = int.tryParse(exercises[exerciseIndex].sets) ?? 3;
    for (final key in checkedSets.keys) {
      if (key.startsWith('$exerciseIndex-')) {
        final s = int.tryParse(key.split('-').last) ?? 0;
        if (s + 1 > maxSetLog) maxSetLog = s + 1;
      }
    }
    return [
      for (var s = 0; s < maxSetLog; s++)
        if (wouldSaveSet(exerciseIndex, s)) s,
    ];
  }

  /// At least one set would be saved: [completeWorkout] refuses to run
  /// without one (OI-361).
  bool get hasSaveableSet {
    for (var i = 0; i < exercises.length; i++) {
      if (saveableSetIndexes(i).isNotEmpty) return true;
    }
    return false;
  }

  /// True whenever `startWorkout()` has assigned a day and neither
  /// `completeWorkout()` nor `cancelWorkout()` has run since — i.e. there is
  /// live session state (checked sets, elapsed timer, in-session swaps) that
  /// a fresh `startWorkout()` call would silently overwrite. Obs 5 follow-up
  /// (diagnose 6c2f91): gates the Train/Home START buttons' RESUME label and
  /// `beginWorkoutWithReadiness`'s discard-confirmation guard.
  bool get hasInProgressSession =>
      workoutDay != null && !isComplete && !isSaved;

  /// This unfinished workout is the one planned on [day]: that day's card says
  /// RESUME, another day's card says START. A session with no date fits any
  /// card, as before.
  bool isSessionOf(DateTime? day) {
    if (!hasInProgressSession) return false;
    final mine = workoutDay?.date;
    return mine == null || day == null || istDateStr(mine) == istDateStr(day);
  }

  String get timerFormatted {
    final mins = (elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  bool isSetChecked(int exerciseIndex, int setIndex) {
    return checkedSets.containsKey('$exerciseIndex-$setIndex');
  }

  bool isSetWarmUp(int exerciseIndex, int setIndex) {
    return warmUpSets.containsKey('$exerciseIndex-$setIndex');
  }

  /// The chat entry of the exercise at [exerciseIndex], or null (also for an
  /// out-of-range index).
  ChatLoggedExercise? chatEntry(int exerciseIndex) {
    if (exerciseIndex < 0 || exerciseIndex >= exercises.length) return null;
    return loggedInChat[chatLoggedKey(exercises[exerciseIndex].name)];
  }

  /// The exercise at [exerciseIndex] has a chat entry (done or re-opened).
  bool isChatLogged(int exerciseIndex) => chatEntry(exerciseIndex) != null;

  /// A chat-logged exercise the user has NOT re-opened: it is done and shows
  /// LOGGED IN CHAT. Once re-opened, the ordinary done rule applies to its
  /// (reduced) new rows.
  bool isChatLoggedDone(int exerciseIndex) =>
      isChatLogged(exerciseIndex) &&
      !reopenedExercises.contains(exercises[exerciseIndex].name);

  bool isExerciseDone(int exerciseIndex) {
    if (isChatLoggedDone(exerciseIndex)) return true;
    final exercise = exercises[exerciseIndex];
    final numSets = int.tryParse(exercise.sets) ?? 3;
    for (int i = 0; i < numSets; i++) {
      if (!isSetChecked(exerciseIndex, i)) return false;
    }
    return true;
  }

  /// Get all exercise indices in the same superset group as [exerciseIndex].
  List<int> getSupersetPartners(int exerciseIndex) {
    final group = exercises[exerciseIndex].supersetGroup;
    if (group == null) return [];
    final partners = <int>[];
    for (int i = 0; i < exercises.length; i++) {
      if (i != exerciseIndex && exercises[i].supersetGroup == group) {
        partners.add(i);
      }
    }
    return partners;
  }

  /// Live total volume (kg) from completed working sets (excludes warm-ups).
  /// OI-389 U5: through the slot's type, so a cardio set's hidden reps
  /// prefill never counts as volume.
  double get liveVolumeKg {
    double vol = 0;
    for (final entry in checkedSets.entries) {
      if (warmUpSets.containsKey(entry.key)) continue;
      final vals = setInputValues[entry.key];
      if (vals == null) continue;
      final exIdx = int.tryParse(entry.key.split('-').first);
      final type = (exIdx != null && exIdx >= 0 && exIdx < exercises.length)
          ? exercises[exIdx].loggingType
          : 'weight_reps';
      final set = exerciseSetFromInput(vals, type, 0);
      // OI-538 4e-ii-a1 (B-pass): the one volume rule (exercise_volume.dart).
      vol += volumeOfSetMaps([set.toMap()]);
    }
    return vol;
  }

  /// Color for a superset group index.
  static Color supersetColor(int groupIndex) {
    // AH.C1 — first slot uses the Wardroom accent (Campaign Gold) so
    // superset A matches the primary CTA colour. Other slots stay as
    // distinct chart hues (purple / orange / green / blue).
    final colors = [
      AppColors.accent,
      AppColors.chartPurple,
      AppColors.chartOrange,
      AppColors.chartGreen,
      AppColors.chartBlue,
    ];
    return colors[groupIndex % colors.length];
  }
}

/// Coach workout parity 1c (R6B-F1): the ONE predicate "a row of exercise
/// [index] is checked" (any `checkedSets` key `'$index-'`, warm-ups
/// included). Both the card's KEEP AS LOGGED visibility and the
/// [ActiveWorkoutNotifier.keepChatLogged] guard read it, so they cannot drift.
bool hasCheckedRow(ActiveWorkoutData data, int index) =>
    data.checkedSets.keys.any((k) => k.startsWith('$index-'));

/// What an attempt to add or swap an exercise did (OI-358). A plain bool could
/// not tell a stale slot from a taken name, and only the second has a message.
enum SessionExerciseChange { applied, nameTaken, invalidSlot }

class ActiveWorkoutNotifier extends Notifier<ActiveWorkoutData> {
  Timer? _timer;
  DateTime? _workoutStartTime;

  /// True from the start of [completeWorkout] (past its review-mode return)
  /// until the next [startWorkout]. The finish dialog does not await
  /// [completeWorkout] and `isSaved` is set only at its end, so [unlogSets]
  /// checks this to keep an UNDO from removing sets the save is reading.
  bool _completing = false;
  bool get isCompleting => _completing;

  /// Test seam (coach workout parity 1a): awaited after the logExercise loop,
  /// right before the day is marked, so a test can switch account there and
  /// prove the owner was captured at the start of the save. Null in production.
  @visibleForTesting
  static Completer<void>? debugBeforeMarkGate;

  /// Test seam (OI-538 4e-i-b3-i): the PR walk the FINISH banner runs over
  /// the row snapshot taken before the saves and the one taken after the last
  /// write. A test makes it throw on one call to prove a failed scan gives no
  /// banner and never a failed completion. Always [prFlagDetailsOfYielding]
  /// in production.
  @visibleForTesting
  static Future<Map<String, PrFlag>> Function(
          List<MapEntry<String, Map<String, dynamic>>> rows)
      debugFinishPrScan = prFlagDetailsOfYielding;

  /// AS1c session changes (OI-717): mints the session id at [startWorkout]. A
  /// test sets it to fix the id. Uuid v4 in production.
  @visibleForTesting
  static String Function() debugSessionIdSource = _newSessionId;
  static String _newSessionId() => const Uuid().v4();

  /// Test seam (OI-717): awaited after each `logExercise` of the save loop, so
  /// a test can act between two exercises. Null in production.
  @visibleForTesting
  static Completer<void>? debugBetweenExerciseSavesGate;

  /// Test seam (OI-717): called inside the record step's `try`, before the
  /// record is built; a test makes it throw to prove the bookkeeping still
  /// runs. Null in production.
  @visibleForTesting
  static void Function()? debugBeforeSessionChangesRecord;

  @override
  ActiveWorkoutData build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    ref.onDispose(() => _timer?.cancel());
    // A rebuild keeps this object: no field may outlive the session it was for.
    _timer = null;
    _workoutStartTime = null;
    _completing = false;
    _draftDirty = false;
    final stored = _storedSession();
    _paused = stored != null;
    return stored ?? const ActiveWorkoutData();
  }

  // ── The unfinished workout (`UnfinishedWorkoutStore`) ──

  /// Typed values changed since the draft was written; the next timer tick
  /// writes them.
  bool _draftDirty = false;

  /// Keeps the draft equal to the session: every change is written at once,
  /// typing within a second, the timer's own ticks never. Nothing is written
  /// while a save runs or after it.
  void _keepDraft(ActiveWorkoutData before, ActiveWorkoutData now) {
    if (_completing || !now.hasInProgressSession) return;
    final changed = before.sessionId != now.sessionId ||
        !identical(before.exercises, now.exercises) ||
        !identical(before.checkedSets, now.checkedSets) ||
        !identical(before.warmUpSets, now.warmUpSets) ||
        !identical(before.reopenedExercises, now.reopenedExercises) ||
        !identical(before.loggedInChat, now.loggedInChat);
    if (changed) {
      _writeDraft(now);
    } else if (!identical(before.setInputValues, now.setInputValues) ||
        !identical(before.suggestedInputs, now.suggestedInputs)) {
      _draftDirty = true;
    }
  }

  void _writeDraft(ActiveWorkoutData s) {
    _draftDirty = false;
    final draft = unfinishedWorkoutOf(s);
    if (draft != null) UnfinishedWorkoutStore.write(draft);
  }

  /// The stored session, when it can still be finished and has a set to save.
  ActiveWorkoutData? _storedSession() {
    final draft = UnfinishedWorkoutStore.read();
    if (draft == null || draft.saveableSets == 0) return null;
    final s = decodeWorkoutSession(draft.session);
    if (s == null) {
      UnfinishedWorkoutStore.removeUnreadable();
      return null;
    }
    // What the coach logged for this day while the app was closed.
    final chat = _chatLoggedSnapshot(s.workoutDay!, s.exercises,
        startedAt: s.sessionStartedAt);
    final added = <String, ChatLoggedExercise>{
      for (var i = 0; i < s.exercises.length; i++)
        if (!hasCheckedRow(s, i) &&
            s.loggedInChat[chatLoggedKey(s.exercises[i].name)] == null)
          chatLoggedKey(s.exercises[i].name):
              ?chat[chatLoggedKey(s.exercises[i].name)],
    };
    return _withoutDeletedChatLogs(added.isEmpty
        ? s
        : s.copyWith(loggedInChat: {...s.loggedInChat, ...added}));
  }

  /// [s] without the chat logs whose row was deleted since (EDIT LOG): such an
  /// exercise is open again, with all its planned sets.
  ActiveWorkoutData _withoutDeletedChatLogs(ActiveWorkoutData s) {
    final day = s.workoutDay;
    if (day == null || s.loggedInChat.isEmpty) return s;
    final date = _sessionDate(day.date, s.sessionStartedAt);
    final box = HiveService.instance.workoutBox;
    final gone = {
      for (final e in s.loggedInChat.entries)
        if (box.get(WorkoutWriteService.exlogKey(date, e.value.loggedName)) ==
            null)
          e.key: e.value,
    };
    if (gone.isEmpty) return s;
    bool isGone(String name) => gone.containsKey(chatLoggedKey(name));
    return s.copyWith(
      loggedInChat: {...s.loggedInChat}
        ..removeWhere((key, _) => gone.containsKey(key)),
      reopenedExercises: {...s.reopenedExercises}..removeWhere(isGone),
      exercises: [
        for (final ex in s.exercises)
          isGone(ex.name) && s.reopenedExercises.contains(ex.name)
              ? ex.copyWith(
                  sets: '${gone[chatLoggedKey(ex.name)]!.plannedSets}')
              : ex,
      ],
    );
  }

  /// After a log was deleted: a running workout must not go on showing it as
  /// done, FINISH would save nothing for it.
  void dropDeletedChatLogs() {
    if (_completing || state.isSaved) return;
    final next = _withoutDeletedChatLogs(state);
    if (!identical(next, state)) state = next;
  }

  /// Brings the stored workout back when no session is open; one without a set
  /// has nothing to resume and goes.
  void restoreDraft() {
    if (state.workoutDay != null) return;
    final s = _storedSession();
    if (s != null) {
      _paused = true;
      state = s;
    } else if (UnfinishedWorkoutStore.read()?.saveableSets == 0) {
      UnfinishedWorkoutStore.remove();
    }
  }

  /// A session brought back from the store whose clock has not started again.
  bool get isPaused => _paused && state.hasInProgressSession;
  bool _paused = false;

  /// The workout screen is open: the clock goes on from the stored seconds, so
  /// the time the app was closed is not counted.
  void ensureRunning() {
    if (isPaused) _startTimer();
  }

  /// Ends a session that ran out (`unfinishedWorkoutLives`): nothing is saved
  /// and the workout is missed. False when it can go on.
  bool dropIfOver() {
    final s = state;
    final startedAt = s.sessionStartedAt;
    final lastSetAt = s.lastSetAt;
    if (!UnfinishedWorkoutStore.enabled ||
        _completing ||
        !s.hasInProgressSession ||
        startedAt == null ||
        lastSetAt == null ||
        unfinishedWorkoutLives(
            startedAt: startedAt, lastSetAt: lastSetAt, now: nowWall())) {
      return false;
    }
    _timer?.cancel();
    _timer = null;
    UnfinishedWorkoutStore.sweep();
    state = const ActiveWorkoutData();
    return true;
  }

  /// The day a session is saved under: the day it STARTED, never the plan's
  /// day (diagnose a3c8e2) and never the day it was finished.
  /// Test seam: the signed-in account's creation date (ISO); null = the live
  /// one. Reset it in `tearDown`.
  @visibleForTesting
  static String? debugAccountCreatedAt;

  static bool _hasFirstRepBadge() {
    try {
      return BadgeService.instance
          .getAllWithStatus()
          .any((b) => b.id == BadgeId.firstWorkout && b.unlockedAt != null);
    } catch (_) {
      return true; // unreadable: claim nothing
    }
  }

  /// One completed day on record, on a phone that can know it: the user's own
  /// logs are back, or the account is under 14 days old (a new user training
  /// offline still gets the medal). Any read that fails means no medal.
  static bool _isFirstWorkoutEver() {
    try {
      if (WorkoutReadService.instance.completedWorkoutDayCount() != 1) {
        return false;
      }
      if (SyncService.instance.ownLogsBackForCurrentUser) return true;
      final created = DateTime.tryParse(debugAccountCreatedAt ??
          SupabaseService.instance.currentUser?.createdAt ??
          '');
      return created != null &&
          nowWall().difference(created) < const Duration(days: 14);
    } catch (_) {
      return false;
    }
  }

  /// Week 4 of phase 1, when [sessionDate] closes it. Shown once while signed
  /// in; never from a history that is not back (the counts would be short).
  static FourWeeks? _takeFourWeeks(DateTime sessionDate) {
    try {
      if (!SyncService.instance.ownLogsBackForCurrentUser) return null;
      final box = HiveService.instance.userBox;
      if (box.get(kFourWeeksShownKey) == true) return null;
      // ignore: deprecated_member_use — ref-free path, as the save above
      final schedule = WorkoutScheduleReadService.instance;
      final phase = UserRepository.instance.getProgress()?['current_phase'];
      final result = fourWeeksOf(
        sessionDate: sessionDate,
        weeks: [for (var w = 1; w <= 4; w++) schedule.getWeek(w)],
        currentPhase: phase is num ? phase.toInt() : null,
      );
      if (result != null) unawaited(box.put(kFourWeeksShownKey, true));
      return result;
    } catch (e) {
      unawaited(ErrorTelemetry.logEvent('finish_four_weeks_failed',
          message: e.runtimeType.toString()));
      return null;
    }
  }

  static DateTime _sessionDate(DateTime? scheduledDate, DateTime? startedAt) =>
      resolveSessionDate(
        scheduledDate: scheduledDate,
        now: UnfinishedWorkoutStore.enabled
            ? (startedAt ?? nowWall())
            : nowWall(),
      );

  /// The clock follows wall time, so it survives a locked phone; the Timer only
  /// repaints.
  void _startTimer() {
    _paused = false;
    _timer?.cancel();
    _workoutStartTime =
        nowWall().subtract(Duration(seconds: state.elapsedSeconds));
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final from = _workoutStartTime;
      if (from == null) return;
      state = state.copyWith(elapsedSeconds: nowWall().difference(from).inSeconds);
      if (_draftDirty) _writeDraft(state);
    });
  }

  /// The one writer of [ActiveWorkoutData.everythingLoggedOnce]: whatever
  /// change makes everything logged (a LOG, a removed exercise or set, KEEP AS
  /// LOGGED) sets it. A session that starts all done in chat never does.
  @override
  set state(ActiveWorkoutData next) {
    final latch = !next.everythingLoggedOnce &&
        finishReady(next) &&
        !finishReady(state);
    final before = state;
    final logged = next.sessionId != null &&
        next.sessionId == before.sessionId &&
        next.checkedSets.length > before.checkedSets.length;
    final now = !latch && !logged
        ? next
        : next.copyWith(
            everythingLoggedOnce: latch ? true : null,
            lastSetAt: logged ? nowWall() : null);
    super.state = now;
    _keepDraft(before, now);
  }

  void startWorkout(WorkoutDayData day, {ReadinessLevel? readiness}) {
    _completing = false;
    _timer?.cancel();

    final startedAt = nowWall();

    // ⑦(b) session-time detraining cut: a user resuming after a training gap
    // restarts lighter. Compute ONE session factor from the global days-since-
    // last-workout; LIVE since 2026-09-16 (OI-53 batch 2; kill-switch
    // disable_session_detraining_cut). Applied ONLY to the last-logged-weight
    // prefill (never the ⑦a-decayed prescription).
    double sessionFactor = 1.0;
    if (PlanEngineFlags.sessionDetrainingCutEnabled) {
      sessionFactor = detrainingFactorForGap(
          WorkoutRepository.instance.getDaysSinceLastWorkout());
    }

    // ⑥ Batch 6 (W2.3) readiness. Prefer the passed level (a fresh check-in);
    // else re-apply today's STORED check-in (app-kill re-entry → never re-prompt
    // / re-derive — read the single source: the healthBox row). Flag OFF →
    // always null → no adjustment → byte-identical to today.
    ReadinessLevel? level;
    if (PlanEngineFlags.readinessEnabled) {
      level = readiness ??
          HealthReadService.instance.readinessForDate(nowWall())?.level;
    }
    // OI-358: the last line for a day that already holds a name twice (a
    // restore can write one without going through any picker, diagnose b3c8d2).
    // Two cards with one name share a GlobalKey on the screen. The stored row is
    // left as it is.
    final distinct = firstPerExerciseName(day.exercises, (e) => e.name);
    if (distinct.length != day.exercises.length) {
      unawaited(ErrorTelemetry.logEvent('active_workout_duplicate_name_dropped',
          message: 'dropped=${day.exercises.length - distinct.length}'));
    }
    // AS1c session changes (OI-717, D2/D3): each exercise's slot is its place
    // in this list (after the duplicate-name drop), and the planned list is
    // taken here, BEFORE the Red-readiness set drop (the app's cut is never
    // the user's).
    var exercises = <ExerciseData>[
      for (var i = 0; i < distinct.length; i++)
        distinct[i].copyWith(plannedSlot: () => i),
    ];
    final plannedSnapshot = <Map<String, dynamic>>[
      for (var i = 0; i < exercises.length; i++)
        plannedEntry(
          slot: i,
          name: exercises[i].name,
          exerciseId: exercises[i].exerciseId,
          setsText: exercises[i].sets,
        ),
    ];
    Map<String, dynamic>? readinessDrop;
    if (level == ReadinessLevel.red) {
      final before = exercises;
      exercises = _applyReadinessSetDrop(exercises);
      for (var i = 0; i < exercises.length; i++) {
        if (exercises[i].sets != before[i].sets) {
          // The count the drop used (it parses with `?? 3`).
          final from = int.tryParse(before[i].sets) ?? 3;
          readinessDrop = readinessDropEntry(slot: i, from: from, to: from - 1);
          break;
        }
      }
    }

    // Coach workout parity 1c (C2): the one chat snapshot, after the Red-day
    // drop (plannedSets reads the dropped count) and before the state build.
    final loggedInChat =
        _chatLoggedSnapshot(day, exercises, startedAt: startedAt);

    state = ActiveWorkoutData(
      workoutDay: day,
      exercises: exercises,
      elapsedSeconds: 0,
      checkedSets: {},
      warmUpSets: const {},
      sessionDetrainingFactor: sessionFactor,
      readinessLevel: level,
      loggedInChat: loggedInChat,
      sessionId: debugSessionIdSource(),
      sessionStartedAt: startedAt,
      lastSetAt: startedAt,
      plannedSnapshot: plannedSnapshot,
      readinessDrop: readinessDrop,
    );

    _startTimer();
  }

  /// Coach workout parity 1c (C2): which of [exercises] the coach already
  /// logged in chat for the session date. Flag OFF gives `{}` (byte-identical
  /// to before). The `swapped_from` names come from the plan row ONLY when the
  /// session date IS the plan day (a past day replaced by today has another
  /// day's swaps). The WHOLE snapshot sits in an outer guard (any failure
  /// discards the partial map and START proceeds as today); each row has its
  /// own guard (a bad row opens plain, the others still map). Telemetry
  /// reports counts and error types only, never row values.
  Map<String, ChatLoggedExercise> _chatLoggedSnapshot(
    WorkoutDayData day,
    List<ExerciseData> exercises, {
    required DateTime? startedAt,
  }) {
    try {
      if (!LogExerciseFlags.logExerciseButtonEnabled) return const {};
      final sessionDate = _sessionDate(day.date, startedAt);
      final swappedFrom = <String, String>{};
      final planDate = day.date;
      if (planDate != null &&
          formatDateKey(planDate) == formatDateKey(sessionDate)) {
        final row =
            WorkoutScheduleReadService.instance.rawScheduleRow(planDate);
        if (row != null) {
          for (final ex in plannedExercisesOf(row)) {
            final name = ex['exercise_name'];
            final from = ex['swapped_from'];
            if (name is String && from is String && from.trim().isNotEmpty) {
              swappedFrom[exerciseNameKey(name)] = from;
            }
          }
        }
      }
      final out = <String, ChatLoggedExercise>{};
      var failed = 0;
      for (final ex in exercises) {
        try {
          final from = swappedFrom[exerciseNameKey(ex.name)];
          final entry = chatLoggedEntryFor(
            sessionDate,
            {'exercise_name': ex.name, 'swapped_from': ?from},
            fallbackLoggingType: ex.loggingType,
            plannedSets: int.tryParse(ex.sets) ?? 3,
          );
          if (entry != null) out[chatLoggedKey(ex.name)] = entry;
        } catch (e) {
          failed++;
          debugPrint('[ActiveWorkout] chat snapshot row skipped: '
              '${e.runtimeType}');
        }
      }
      if (failed > 0) {
        debugPrint('[ActiveWorkout] chat snapshot: $failed row(s) skipped');
        unawaited(ErrorTelemetry.logEvent('active_workout_chat_snapshot_failed',
            message: 'rows=$failed'));
      }
      return out;
    } catch (e) {
      debugPrint('[ActiveWorkout] chat snapshot failed: ${e.runtimeType}');
      unawaited(ErrorTelemetry.logEvent('active_workout_chat_snapshot_failed',
          message: 'outer:${e.runtimeType}'));
      return const {};
    }
  }

  /// ⑥ Batch 6 (W2.3) Red-day adjustment: trim ONE set from the FIRST isolation
  /// exercise that has >1 set (compounds untouched). Floored at 1 set — a muscle
  /// never drops to 0 sets/day (the "never drop a muscle to 0 sets" guard is
  /// automatic, mirroring `removeLastSet`). Returns a NEW list; never mutates.
  List<ExerciseData> _applyReadinessSetDrop(List<ExerciseData> exercises) {
    final out = List<ExerciseData>.from(exercises);
    for (var i = 0; i < out.length; i++) {
      final ex = out[i];
      if (ex.exerciseType != 'isolation') continue;
      final sets = int.tryParse(ex.sets) ?? 3;
      if (sets <= 1) continue;
      out[i] = ex.copyWith(sets: '${sets - 1}');
      break; // drop ONE set total across the session
    }
    return out;
  }

  /// Allow manual override of elapsed seconds (e.g. user edits duration on finish).
  void setElapsedSeconds(int seconds) {
    state = state.copyWith(elapsedSeconds: seconds);
  }

  /// Reopen a completed workout for review without re-saving.
  /// Sets isComplete = false so the workout screen shows again.
  /// isSaved remains true to prevent double-logging.
  void reopenWorkout() {
    _timer?.cancel();
    _timer = null;
    _workoutStartTime = null;
    state = state.copyWith(isComplete: false);
  }

  void toggleSet(int exerciseIndex, int setIndex) {
    if (dropIfOver()) return;
    // Coach workout parity 1c (R6A-F5): a done chat exercise has no rows.
    if (state.isChatLoggedDone(exerciseIndex)) return;
    final key = '$exerciseIndex-$setIndex';
    final newChecked = Map<String, bool>.from(state.checkedSets);
    if (newChecked.containsKey(key)) {
      newChecked.remove(key);
    } else {
      newChecked[key] = true;
    }
    state = state.copyWith(checkedSets: newChecked);
  }

  /// One LOG per exercise (flag `enable_log_exercise_button`): marks every set
  /// in [setIndexes] of [exerciseIndex] checked in ONE state change. Additive
  /// only — it never unchecks (unlike [toggleSet]). Out-of-range indexes are
  /// ignored, so a stale index can never create a phantom set; when nothing new
  /// is added, or the session is saved/complete, `state` is left untouched.
  void logSets(int exerciseIndex, Set<int> setIndexes) {
    // While a save runs, a LOG would change `checkedSets` under the save's
    // reads (completeWorkout reads them per exercise across awaits).
    if (_completing || state.isSaved || state.isComplete) return;
    if (dropIfOver()) return;
    if (exerciseIndex < 0 || exerciseIndex >= state.exercises.length) return;
    // Coach workout parity 1c (R6A-F5): a done chat exercise has no rows.
    if (state.isChatLoggedDone(exerciseIndex)) return;
    final numSets = int.tryParse(state.exercises[exerciseIndex].sets) ?? 3;
    final newChecked = Map<String, bool>.from(state.checkedSets);
    final newSeconds = Map<String, int>.from(state.logSeconds);
    final name = state.exercises[exerciseIndex].name;
    var added = false;
    for (final setIndex in setIndexes) {
      if (setIndex < 0 || setIndex >= numSets) continue;
      final key = '$exerciseIndex-$setIndex';
      if (newChecked.containsKey(key)) continue;
      newChecked[key] = true;
      newSeconds[logSecondsKey(name, setIndex)] = state.elapsedSeconds;
      added = true;
    }
    if (!added) return;
    state = state.copyWith(checkedSets: newChecked, logSeconds: newSeconds);
  }

  /// UNDO of one LOG: unchecks the sets in [setIndexes] of [exerciseIndex] in
  /// ONE state change. Returns false and leaves `state` untouched when a save
  /// is running or done, the index is out of range, the exercise at that index
  /// is no longer [exerciseName] (a swap or removal moved it), or none of the
  /// sets is checked. Never touches `setInputValues` or `warmUpSets`.
  ///
  /// [reopened]: a RE-OPEN of a LOGGED exercise (not an UNDO). The name joins
  /// `reopenedExercises` in the same state change, so the FINISH guard can
  /// name an exercise that was logged, re-opened and never logged again.
  bool unlogSets(int exerciseIndex, Set<int> setIndexes,
      {required String exerciseName, bool reopened = false}) {
    if (_completing || state.isSaved || state.isComplete) return false;
    if (exerciseIndex < 0 || exerciseIndex >= state.exercises.length) {
      return false;
    }
    if (state.exercises[exerciseIndex].name != exerciseName) return false;
    final numSets = int.tryParse(state.exercises[exerciseIndex].sets) ?? 3;
    final newChecked = Map<String, bool>.from(state.checkedSets);
    var removed = false;
    for (final setIndex in setIndexes) {
      if (setIndex < 0 || setIndex >= numSets) continue;
      if (newChecked.remove('$exerciseIndex-$setIndex') != null) removed = true;
    }
    if (!removed) return false;
    state = state.copyWith(
      checkedSets: newChecked,
      reopenedExercises: reopened
          ? {...state.reopenedExercises, exerciseName}
          : null,
    );
    return true;
  }

  /// Coach workout parity 1c (C5): RE-OPEN of an exercise the coach logged in
  /// chat. The name joins `reopenedExercises` and the slot's `sets` becomes
  /// the rows still to log, `max(1, plannedSets - coachCount)`, in ONE state
  /// change. Only the NEW rows are ever saved; the coach's sets stay in
  /// `loggedInChat`. Refuses (false, state untouched), in this order: index
  /// out of range, a save running, saved, complete, [name] not the slot's
  /// exercise, the slot has no chat entry, already re-opened.
  bool reopenChatLogged(int index, String name) {
    if (index < 0 || index >= state.exercises.length) return false;
    if (_completing) return false;
    if (state.isSaved) return false;
    if (state.isComplete) return false;
    final slot = state.exercises[index];
    if (slot.name != name) return false;
    final entry = state.loggedInChat[chatLoggedKey(slot.name)];
    if (entry == null) return false;
    if (state.reopenedExercises.contains(slot.name)) return false;
    final rows = math.max(1, entry.plannedSets - entry.coachCount);
    final exercises = List<ExerciseData>.from(state.exercises);
    exercises[index] = slot.copyWith(sets: '$rows');
    state = state.copyWith(
      exercises: exercises,
      reopenedExercises: {...state.reopenedExercises, slot.name},
    );
    return true;
  }

  /// Coach workout parity 1c (C5, founder F2 `KEEP AS LOGGED`): undo a chat
  /// re-open while no new row is checked. Removes the name from
  /// `reopenedExercises`, restores `sets = plannedSets`, and clears the
  /// index's `warmUpSets`, `setInputValues` and `suggestedInputs` (nothing is
  /// checked, so no logged data is lost; stale typed values cannot leak into
  /// a later re-open or the typed-unsaved warning). Refuses (false, state
  /// untouched), in this order: index out of range, a save running, saved,
  /// complete, [name] not the slot's exercise, no chat entry, not re-opened,
  /// a checked row ([hasCheckedRow], shared with the card's KEEP visibility).
  bool keepChatLogged(int index, String name) {
    if (index < 0 || index >= state.exercises.length) return false;
    if (_completing) return false;
    if (state.isSaved) return false;
    if (state.isComplete) return false;
    final slot = state.exercises[index];
    if (slot.name != name) return false;
    final entry = state.loggedInChat[chatLoggedKey(slot.name)];
    if (entry == null) return false;
    if (!state.reopenedExercises.contains(slot.name)) return false;
    if (hasCheckedRow(state, index)) return false;
    final exercises = List<ExerciseData>.from(state.exercises);
    exercises[index] = slot.copyWith(sets: '${entry.plannedSets}');
    final prefix = '$index-';
    state = state.copyWith(
      exercises: exercises,
      reopenedExercises: {...state.reopenedExercises}..remove(slot.name),
      warmUpSets: Map<String, bool>.from(state.warmUpSets)
        ..removeWhere((k, _) => k.startsWith(prefix)),
      setInputValues: Map<String, SetInputValues>.from(state.setInputValues)
        ..removeWhere((k, _) => k.startsWith(prefix)),
      suggestedInputs: {...state.suggestedInputs}
        ..removeWhere((k) => k.startsWith(prefix)),
    );
    return true;
  }

  /// Record input values for a specific set (called from UI controllers).
  void recordSetValues(int exerciseIndex, int setIndex, SetInputValues values) {
    final key = '$exerciseIndex-$setIndex';
    final newValues = Map<String, SetInputValues>.from(state.setInputValues);
    newValues[key] = values;
    state = state.copyWith(setInputValues: newValues);
  }

  /// The card's one writer per event in LOG mode (docs/plans/log-exercise-flip.md
  /// §2): captures [values] (set index → values) and marks / clears
  /// `suggestedInputs` keys ('$exIdx-$setIdx-$field') in ONE state change. No
  /// write in review mode or when nothing would change: every keystroke goes
  /// through here and a write rebuilds the screen.
  void recordCardEdit(
    int exerciseIndex, {
    Map<int, SetInputValues> values = const {},
    Set<String> mark = const {},
    Set<String> clear = const {},
  }) {
    if (state.isSaved) return;
    Map<String, SetInputValues>? newValues;
    for (final entry in values.entries) {
      final key = '$exerciseIndex-${entry.key}';
      final old = state.setInputValues[key];
      if (old != null && _sameValues(old, entry.value)) continue;
      newValues ??= Map<String, SetInputValues>.from(state.setInputValues);
      newValues[key] = entry.value;
    }
    final suggested = state.suggestedInputs;
    final marksChange = mark.any((k) => !suggested.contains(k)) ||
        clear.any(suggested.contains);
    if (newValues == null && !marksChange) return;
    state = state.copyWith(
      setInputValues: newValues,
      suggestedInputs: marksChange
          ? ({...suggested, ...mark}..removeAll(clear))
          : null,
    );
  }

  static bool _sameValues(SetInputValues a, SetInputValues b) =>
      a.weight == b.weight &&
      a.reps == b.reps &&
      a.durationSeconds == b.durationSeconds &&
      a.distanceKm == b.distanceKm;

  /// Replace the exercise at [exerciseIndex] with [newExercise].
  ///
  /// APK Test #12 / Theme A-4 — checked sets, warm-up flags, and typed
  /// input values for the OLD exercise are wiped. Otherwise: a user who
  /// checks set 1 of "Bench Press" (5 reps × 60kg), then swaps to
  /// "Push Up" (bodyweight), would see the new "Push Up" slot pre-loaded
  /// with the old weight/reps and treated as already-done — eventually
  /// logging Push Up @ 60kg × 5 reps. The clean-on-swap rule keeps the
  /// new exercise pristine.
  ///
  /// APK Test #12 / Theme D-1 — runs the new exercise's `loggingType`
  /// through [LoggingTypeResolver] so swap-from-timed → weight_reps (and
  /// vice versa) actually flips the slot UI. The picker sometimes returns
  /// an exercise without a `logging_type` field; the resolver looks it up
  /// in `exerciseBox` / `customBox` by name before falling back to
  /// `weight_reps`.
  /// OI-358: true when [name] is in the session at any slot but [exceptIndex].
  bool _nameInSession(String name, {int? exceptIndex}) {
    final key = exerciseNameKey(name);
    for (var i = 0; i < state.exercises.length; i++) {
      if (i != exceptIndex && exerciseNameKey(state.exercises[i].name) == key) {
        return true;
      }
    }
    return false;
  }

  SessionExerciseChange swapExercise(int exerciseIndex, ExerciseData newExercise) {
    if (exerciseIndex < 0 || exerciseIndex >= state.exercises.length) {
      return SessionExerciseChange.invalidSlot;
    }
    // The same slot stays allowed: an UNDO, or re-picking what is already there.
    if (_nameInSession(newExercise.name, exceptIndex: exerciseIndex)) {
      return SessionExerciseChange.nameTaken;
    }

    // Resolve correct logging_type for the incoming exercise.
    final hive = HiveService.instance;
    final resolvedLoggingType = LoggingTypeResolver.resolve(
          exercise: <String, dynamic>{
            'name': newExercise.name,
            'logging_type': newExercise.loggingType,
          },
          exerciseLibrary: hive.exerciseBox.toMap(),
          customLibrary: hive.customBox.toMap(),
        ) ??
        'weight_reps';
    // The slot keeps its superset group unless the replacement brings its
    // own (the coach's SwapService.swapExerciseInDay does the same).
    final group = newExercise.supersetGroup ??
        state.exercises[exerciseIndex].supersetGroup;
    final resolved = newExercise.loggingType == resolvedLoggingType
        ? newExercise.copyWith(supersetGroup: () => group)
        : ExerciseData(
            name: newExercise.name,
            sets: newExercise.sets,
            reps: newExercise.reps,
            weight: newExercise.weight,
            rest: newExercise.rest,
            loggingType: resolvedLoggingType,
            category: newExercise.category,
            equipmentNeeded: newExercise.equipmentNeeded,
            supersetGroup: group,
            // W3.3 (Batch 11-A): preserve the swap-in's id (or null → name fallback).
            exerciseId: newExercise.exerciseId,
          );

    // Coach workout parity 1c (C4): a name the coach logged in chat opens DONE
    // wherever it appears, with its own planned count. Swapping AWAY from a
    // re-opened chat exercise X hands the slot X's planned count (not X's
    // reduced `sets`). A name not in the snapshot gets ONE introduced-name
    // read of today's row (not a mid-session sync of the others).
    final outgoing = state.exercises[exerciseIndex];
    final outgoingEntry = state.loggedInChat[chatLoggedKey(outgoing.name)];
    final outgoingPlanned =
        (outgoingEntry != null &&
                state.reopenedExercises.contains(outgoing.name) &&
                // A run is one set, whatever the slot had planned (OI-762).
                SwapService.isRun(outgoing.loggingType, outgoing.reps) ==
                    SwapService.isRun(resolvedLoggingType, resolved.reps))
            ? outgoingEntry.plannedSets
            : null;
    var loggedInChat = state.loggedInChat;
    var incomingSets = resolved.sets;
    final incomingEntry = loggedInChat[chatLoggedKey(resolved.name)];
    if (incomingEntry != null) {
      incomingSets = '${incomingEntry.plannedSets}';
    } else {
      final effectiveSets =
          outgoingPlanned != null ? '$outgoingPlanned' : resolved.sets;
      final read = _introducedChatEntry(resolved,
          plannedSets: int.tryParse(effectiveSets) ?? 3);
      if (read != null) {
        loggedInChat = {...loggedInChat, chatLoggedKey(resolved.name): read};
        incomingSets = '${read.plannedSets}';
      } else if (outgoingPlanned != null) {
        incomingSets = '$outgoingPlanned';
      }
    }

    final newExercises = List<ExerciseData>.from(state.exercises);
    // AS1c session changes (OI-717, D3): the incoming exercise fills the
    // outgoing one's planned slot, whichever branch built it.
    newExercises[exerciseIndex] = (incomingSets == resolved.sets
            ? resolved
            : resolved.copyWith(sets: incomingSets))
        .copyWith(plannedSlot: () => outgoing.plannedSlot);

    // APK Test #12 / Theme A-4 — wipe per-slot ephemeral state so the
    // new exercise starts clean.
    final prefix = '$exerciseIndex-';
    final newChecked = Map<String, bool>.fromEntries(
      state.checkedSets.entries.where((e) => !e.key.startsWith(prefix)),
    );
    final newWarmUps = Map<String, bool>.fromEntries(
      state.warmUpSets.entries.where((e) => !e.key.startsWith(prefix)),
    );
    final newInputValues = Map<String, SetInputValues>.fromEntries(
      state.setInputValues.entries.where((e) => !e.key.startsWith(prefix)),
    );

    state = state.copyWith(
      exercises: newExercises,
      checkedSets: newChecked,
      warmUpSets: newWarmUps,
      setInputValues: newInputValues,
      suggestedInputs: {
        for (final k in state.suggestedInputs)
          if (!k.startsWith(prefix)) k,
      },
      // The outgoing exercise's re-open mark leaves with it, so swapping back
      // to the same name starts unmarked (B-pass finding 4).
      reopenedExercises: {...state.reopenedExercises}
        ..remove(state.exercises[exerciseIndex].name),
      loggedInChat: loggedInChat,
    );
    return SessionExerciseChange.applied;
  }

  SessionExerciseChange addExercise(ExerciseData picked) {
    if (_nameInSession(picked.name)) return SessionExerciseChange.nameTaken;
    // AS1c session changes (OI-717, D3): an added exercise fills no planned
    // slot, whatever the picker passed.
    final exercise = picked.copyWith(plannedSlot: () => null);
    // Coach workout parity 1c (C4): see swapExercise.
    var loggedInChat = state.loggedInChat;
    var added = exercise;
    final entry = loggedInChat[chatLoggedKey(exercise.name)];
    if (entry != null) {
      added = exercise.copyWith(sets: '${entry.plannedSets}');
    } else {
      final read = _introducedChatEntry(exercise,
          plannedSets: int.tryParse(exercise.sets) ?? 3);
      if (read != null) {
        loggedInChat = {...loggedInChat, chatLoggedKey(exercise.name): read};
        added = exercise.copyWith(sets: '${read.plannedSets}');
      }
    }
    state = state.copyWith(
      exercises: [...state.exercises, added],
      loggedInChat: loggedInChat,
    );
    return SessionExerciseChange.applied;
  }

  /// Coach workout parity 1c (C4, B3-F3): ONE synchronous, flag-gated read of
  /// today's row for a name a swap/add introduces (the snapshot's accept
  /// rule, no `swapped_from`). Null on a miss, flag OFF or any error.
  ChatLoggedExercise? _introducedChatEntry(
    ExerciseData exercise, {
    required int plannedSets,
  }) {
    try {
      if (!LogExerciseFlags.logExerciseButtonEnabled) return null;
      final date =
          _sessionDate(state.workoutDay?.date, state.sessionStartedAt);
      return chatLoggedEntryFor(
        date,
        {'exercise_name': exercise.name},
        fallbackLoggingType: exercise.loggingType,
        plannedSets: plannedSets,
      );
    } catch (e) {
      debugPrint('[ActiveWorkout] introduced-name chat read skipped: '
          '${e.runtimeType}');
      return null;
    }
  }

  void removeExercise(int exerciseIndex) {
    if (exerciseIndex < 0 || exerciseIndex >= state.exercises.length) return;
    if (state.exercises.length <= 1) return; // Don't allow removing last exercise
    final newExercises = List<ExerciseData>.from(state.exercises)
      ..removeAt(exerciseIndex);
    // Clean up checked sets and warm-up flags for removed and shifted exercises
    final newChecked = <String, bool>{};
    final newWarmUps = <String, bool>{};
    final newInputValues = <String, SetInputValues>{};
    for (final entry in state.checkedSets.entries) {
      final parts = entry.key.split('-');
      final exIdx = int.tryParse(parts[0]) ?? -1;
      final setIdx = parts.length > 1 ? parts[1] : '';
      if (exIdx < exerciseIndex) {
        newChecked[entry.key] = entry.value;
      } else if (exIdx > exerciseIndex) {
        newChecked['${exIdx - 1}-$setIdx'] = entry.value;
      }
    }
    for (final entry in state.warmUpSets.entries) {
      final parts = entry.key.split('-');
      final exIdx = int.tryParse(parts[0]) ?? -1;
      final setIdx = parts.length > 1 ? parts[1] : '';
      if (exIdx < exerciseIndex) {
        newWarmUps[entry.key] = entry.value;
      } else if (exIdx > exerciseIndex) {
        newWarmUps['${exIdx - 1}-$setIdx'] = entry.value;
      }
    }
    for (final entry in state.setInputValues.entries) {
      final parts = entry.key.split('-');
      final exIdx = int.tryParse(parts[0]) ?? -1;
      final setIdx = parts.length > 1 ? parts[1] : '';
      if (exIdx < exerciseIndex) {
        newInputValues[entry.key] = entry.value;
      } else if (exIdx > exerciseIndex) {
        newInputValues['${exIdx - 1}-$setIdx'] = entry.value;
      }
    }
    // Three-part keys ('$ex-$set-$field'): keep the field suffix.
    final newSuggested = <String>{};
    for (final key in state.suggestedInputs) {
      final parts = key.split('-');
      if (parts.length != 3) continue;
      final exIdx = int.tryParse(parts[0]) ?? -1;
      if (exIdx < exerciseIndex) {
        newSuggested.add(key);
      } else if (exIdx > exerciseIndex) {
        newSuggested.add('${exIdx - 1}-${parts[1]}-${parts[2]}');
      }
    }
    state = state.copyWith(
      exercises: newExercises,
      checkedSets: newChecked,
      warmUpSets: newWarmUps,
      setInputValues: newInputValues,
      suggestedInputs: newSuggested,
      reopenedExercises: {...state.reopenedExercises}
        ..remove(state.exercises[exerciseIndex].name),
    );
  }

  /// The ONE writer of an in-workout MOVE (session-only: the stored schedule
  /// row is never reordered). Replaces the list and every index-keyed field
  /// from [r] in one state change and leaves superset-grouping mode, whose
  /// source index a reorder would make stale. `reopenedExercises` is keyed by
  /// name and stays. Refuses (false, `state` untouched) on a result computed
  /// from any state but the current one (compute and apply in one event), in
  /// review mode, after completion, or while [completeWorkout] saves: it
  /// reads `exercises` and `checkedSets` by index across awaits.
  bool applyExerciseMove(ExerciseMoveResult r) {
    if (_completing || state.isSaved || state.isComplete) return false;
    if (!identical(r.basedOn, state)) return false;
    if (r.exercises.length != state.exercises.length) return false;
    state = state.copyWith(
      exercises: r.exercises,
      checkedSets: r.checkedSets,
      warmUpSets: r.warmUpSets,
      setInputValues: r.setInputValues,
      suggestedInputs: r.suggestedInputs,
      isSupersetGroupMode: false,
      supersetGroupingSourceIndex: () => null,
    );
    return true;
  }

  /// Add one set to the exercise at [exerciseIndex].
  void addSet(int exerciseIndex) {
    if (exerciseIndex < 0 || exerciseIndex >= state.exercises.length) return;
    final ex = state.exercises[exerciseIndex];
    final current = int.tryParse(ex.sets) ?? 3;
    // OI-604: a log holds at most kLogSetsMax sets (the coach's rule too).
    if (!canAddSet(current)) return;
    final newExercises = List<ExerciseData>.from(state.exercises);
    newExercises[exerciseIndex] = ex.copyWith(sets: '${current + 1}');
    state = state.copyWith(exercises: newExercises);
  }

  /// Remove the last set from the exercise at [exerciseIndex] (min 1 set).
  void removeLastSet(int exerciseIndex) {
    if (exerciseIndex < 0 || exerciseIndex >= state.exercises.length) return;
    final ex = state.exercises[exerciseIndex];
    final current = int.tryParse(ex.sets) ?? 3;
    if (current <= 1) return; // Keep at least 1 set
    final newSetCount = current - 1;
    final newExercises = List<ExerciseData>.from(state.exercises);
    newExercises[exerciseIndex] = ex.copyWith(sets: '$newSetCount');

    // Remove checked/warm-up/input data for the deleted last set
    final lastSetKey = '$exerciseIndex-$current'; // 0-based: set index = current-1
    final removedKey = '$exerciseIndex-${current - 1}';
    final newChecked = Map<String, bool>.from(state.checkedSets)
      ..remove(removedKey)
      ..remove(lastSetKey);
    final newWarmUps = Map<String, bool>.from(state.warmUpSets)
      ..remove(removedKey)
      ..remove(lastSetKey);
    final newInputValues = Map<String, SetInputValues>.from(state.setInputValues)
      ..remove(removedKey)
      ..remove(lastSetKey);
    final removedPrefix = '$removedKey-'; // every field of the removed set

    state = state.copyWith(
      exercises: newExercises,
      checkedSets: newChecked,
      warmUpSets: newWarmUps,
      setInputValues: newInputValues,
      suggestedInputs: {
        for (final k in state.suggestedInputs)
          if (!k.startsWith(removedPrefix)) k,
      },
    );
  }

  /// Toggle warm-up flag for a specific set.
  void toggleWarmUp(int exerciseIndex, int setIndex) {
    final key = '$exerciseIndex-$setIndex';
    final newWarmUps = Map<String, bool>.from(state.warmUpSets);
    if (newWarmUps.containsKey(key)) {
      newWarmUps.remove(key);
    } else {
      newWarmUps[key] = true;
    }
    state = state.copyWith(warmUpSets: newWarmUps);
  }

  /// Enter superset group mode: user long-pressed on exercise [exerciseIndex].
  void startSupersetGrouping(int exerciseIndex) {
    state = state.copyWith(
      isSupersetGroupMode: true,
      supersetGroupingSourceIndex: () => exerciseIndex,
    );
  }

  /// Cancel superset group mode.
  void cancelSupersetGrouping() {
    state = state.copyWith(
      isSupersetGroupMode: false,
      supersetGroupingSourceIndex: () => null,
    );
  }

  /// Pair [targetIndex] with the source exercise in a superset.
  /// Persists the superset_group changes to Hive workoutBox schedule entry.
  void pairSuperset(int targetIndex) {
    final sourceIndex = state.supersetGroupingSourceIndex;
    if (sourceIndex == null || sourceIndex == targetIndex) {
      cancelSupersetGrouping();
      return;
    }

    // Find the next available group index
    int maxGroup = -1;
    for (final ex in state.exercises) {
      if (ex.supersetGroup != null && ex.supersetGroup! > maxGroup) {
        maxGroup = ex.supersetGroup!;
      }
    }

    // If source already has a group, add target to same group (triset)
    final sourceGroup = state.exercises[sourceIndex].supersetGroup;
    final newGroupIndex = sourceGroup ?? (maxGroup + 1);

    final newExercises = List<ExerciseData>.from(state.exercises);
    newExercises[sourceIndex] = newExercises[sourceIndex].copyWith(
      supersetGroup: () => newGroupIndex,
    );
    newExercises[targetIndex] = newExercises[targetIndex].copyWith(
      supersetGroup: () => newGroupIndex,
    );

    state = state.copyWith(
      exercises: newExercises,
      isSupersetGroupMode: false,
      supersetGroupingSourceIndex: () => null,
    );

    // Persist superset_group changes to Hive schedule entry
    _persistSupersetGroups(newExercises);
  }

  /// Write superset_group values back to the Hive schedule entry for the
  /// current workout day so they survive app restarts.
  void _persistSupersetGroups(List<ExerciseData> exercises) {
    final workoutDate = state.workoutDay?.date;
    if (workoutDate == null) return;

    final hive = HiveService.instance;
    final dateKey = istDateStr(workoutDate);
    final scheduleKey = 'schedule_$dateKey';
    final entry = hive.workoutBox.get(scheduleKey);
    if (entry == null || entry is! Map) return;

    final entryMap = Map<String, dynamic>.from(entry);
    final storedExercises = entryMap['exercises'] as List?;
    if (storedExercises == null) return;

    // By identity, not index: an in-workout move (session-only) leaves the
    // session order different from the stored one.
    entryMap['exercises'] = applySupersetGroupsByIdentity(
      stored: storedExercises,
      session: [
        for (final e in exercises)
          (exerciseId: e.exerciseId, name: e.name, supersetGroup: e.supersetGroup),
      ],
    );
    // Audit 2026-05-20 / A3: route through WorkoutWriteService.upsertScheduled
    // (was direct workoutBox.put). Service handles IST stamping + sync fanout
    // + telemetry pair.
    unawaited(WorkoutWriteService.instance.upsertScheduled(
      date: workoutDate,
      entry: entryMap,
      source: WriteSource.activeWorkout,
    ));
  }

  Future<void> completeWorkout() async {
    // OI-361: a workout with nothing to save never completes (no
    // markCompleted, counters, streaks or badges). First line, so the session
    // is left exactly as it was. The FINISH dialog already disables COMPLETE;
    // this is the defence for any other caller. Review mode keeps its path.
    if (!state.isSaved && !state.hasSaveableSet) return;
    if (dropIfOver()) return;
    // The last typed values and the chosen duration, should the save be killed.
    if (state.hasInProgressSession && !_completing) _writeDraft(state);
    _timer?.cancel();
    _timer = null;
    _workoutStartTime = null;

    // If already saved (user reopened workout to review), just mark complete
    // again without re-writing to Hive — prevents duplicate exercise logs.
    if (state.isSaved) {
      state = state.copyWith(isComplete: true);
      return;
    }
    _completing = true;
    try {
      await _persistCompletion();
    } catch (_) {
      // A failed save must not leave LOG, UNDO and RE-OPEN dead for the rest
      // of the session (they refuse while `_completing`; B-pass finding 2).
      _completing = false;
      rethrow;
    }
  }

  /// The save half of [completeWorkout], run once `_completing` is set.
  ///
  /// OI-538 4e-i-b2a-i: the PR list is invalidated in a `finally`, so a throw
  /// after rows were written (a failed `markCompleted` or `logExercise`)
  /// still refreshes the PR list and the device PR rule that reads it. Its
  /// own try: on a disposed notifier (an account switch mid-completion) the
  /// invalidate throws and must not replace the original exception.
  Future<void> _persistCompletion() async {
    // AS5a-0 code review: keep each exercise's LAST from before this save, so
    // REVIEW WORKOUT compares with the previous session, not with itself.
    // A name already kept is never replaced: a retry after a failed save
    // keeps the first copy (its rows may already be in the box), and only a
    // lift added or swapped in since is read now (second review pass).
    final kept = state.lastBeforeSave;
    final missing = [
      for (final ex in state.exercises)
        if (!kept.containsKey(ex.name)) ex.name,
    ];
    if (missing.isNotEmpty) {
      try {
        state = state.copyWith(lastBeforeSave: {
          ...kept,
          for (final name in missing)
            name: ref.read(lastPerformanceProvider(name)),
        });
      } catch (e, st) {
        // Never blocks the save; review then shows the saved session.
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'persist_completion_last_snapshot'));
      }
    }
    try {
      await _persistCompletionWrites();
    } finally {
      try {
        ref.invalidate(allExercisePRsProvider);
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'persist_completion_pr_invalidate'));
      }
      // AS5a-0: the LAST line follows the rows just written, also when the
      // mark failed after them. Its own try, like the PR list above.
      try {
        ref.invalidate(lastPerformanceProvider);
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'persist_completion_last_invalidate'));
      }
      // A finished workout does not wait for the next quiet half minute.
      SyncService.instance.flushWaiting();
    }
  }

  Future<void> _persistCompletionWrites() async {
    // Coach workout parity 1a: the Hive owner, captured before any await (the
    // logExercise loop below awaits); the shared step refuses to write if it
    // changed.
    final owner = HiveUserSession.currentOwnerFullId;
    final hive = HiveService.instance;

    // OI-538 Landing 4e-i-b3-i: the FINISH banner reads the app's one PR rule
    // (`prFlagDetailsOfYielding`) over a snapshot of the rows taken here and
    // one taken after the last write, and lists the records this session
    // raised (`finishPrLines`). The snapshot is read synchronously, before
    // the first await, outside any try: a box that cannot be read fails the
    // completion before any write, as the old scan's read did. Both walks run
    // after the saves (the snapshot holds copies), so nothing awaits before
    // the save loop reads the live session.
    final prBeforeRows =
        WorkoutReadService.keyedExlogRows(hive.workoutBox).toList();
    final prSaved = <FinishSavedRow>[];
    // The finish screen's numbers: only what a write below accepted.
    var savedSetCount = 0;
    var savedVolumeKg = 0.0;
    var savedReps = 0;
    var savedSeconds = 0;

    // A session is dated by WHEN IT WAS PERFORMED — never by the plan-day being
    // performed. `state.workoutDay.date` can be a PAST date: `todayWorkout`
    // (:453-456) falls back to "first non-rest, non-done workout in the current
    // week" when today has no match, so a user completing a missed day wrote
    // exlog_<pastDate>/wlog_<pastDate> and marked the PAST schedule row
    // completed, while today's row stayed `planned` forever. That corrupted
    // every downstream reader of the log date (streak, PRs, ProgressionResolver,
    // e1RM history, adherence). `completeWorkout` has exactly ONE caller —
    // the FINISH dialog's COMPLETE (finish_dialog.dart, _FinishDurationDialog),
    // a live user finishing right now — so today is
    // always the correct date. Clamped rather than blanket-replaced so the
    // healthy path (scheduled == today) is provably unchanged.
    // Since 2026-12-27 "performed" is the day it STARTED: finished after
    // midnight, it was ticking off the next day's workout.
    final workoutDate =
        _sessionDate(state.workoutDay?.date, state.sessionStartedAt);

    // AS1c session changes (OI-717, D5): the session's facts, read before the
    // first await. A state with no session id (not made by startWorkout)
    // records nothing. The final entries are collected FROM the loop below,
    // so the record lists what the loop visited and sent.
    final sessionId = state.sessionId;
    final sessionStartedAt = state.sessionStartedAt;
    final sessionReadiness = state.readinessLevel?.name;
    final sessionPlanned = state.plannedSnapshot;
    final sessionDrop = state.readinessDrop;
    final sessionFinals = <Map<String, dynamic>>[];

    // Plan A Task A-13: route per-exercise saves through WorkoutWriteService.
    // The service handles exlog_<date>_<hash> Hive write, exercise_log_index_<date>
    // append and fire-and-forget sync (no stored PR flag, OI-538 4e-i-b3-ii-b). The
    // banner's lines come from the rule after the saves (below).
    for (int exIdx = 0; exIdx < state.exercises.length; exIdx++) {
      final exercise = state.exercises[exIdx];

      // Aggregate values from per-set input data.
      // Scan checkedSets for dynamically added sets beyond template count.
      // Build per-set ExerciseSet list. `saveableSetIndexes` is the ONE save
      // predicate (checked, not a warm-up, values captured; the template count
      // extended by checked keys beyond it), shared with the FINISH guard.
      // Read on the live `state`, in this synchronous block, before any await.
      final exerciseSets = <ExerciseSet>[];
      final startMs = UnfinishedWorkoutStore.enabled
          ? sessionStartedAt?.millisecondsSinceEpoch
          : null;
      final nowMs = startMs ?? DateTime.now().millisecondsSinceEpoch;
      for (final s in state.saveableSetIndexes(exIdx)) {
        final vals = state.setInputValues['$exIdx-$s']!;

        // APK Test #12.5 / Class 4 — diagnostic. WorkoutWriteService
        // strips phantom durationSec post-resolve, but we want to know
        // WHEN this happens at the source so we can find + fix the
        // controller-leak path. Logged in debug builds only — pure
        // observation, no behavior change.
        final slotType = exercise.loggingType;
        if (kDebugMode &&
            vals.durationSeconds != null &&
            vals.durationSeconds! > 0 &&
            slotType != 'timed' &&
            slotType != 'cardio') {
          debugPrint(
              '[durationCtl-leak] exercise="${exercise.name}" '
              'slotType="$slotType" setIdx=$s '
              'duration=${vals.durationSeconds} reps=${vals.reps} '
              'weight=${vals.weight}');
        }

        // OI-389 U5: the set the slot's boxes stand for (km kept, minutes
        // already seconds since capture). Stagger loggedAtMs by set index so
        // dedup never collapses legitimate consecutive sets typed in the same
        // UI tick. Counted from START, a set has the same time in every
        // COMPLETE: one repeated after a killed or failed save finds the rows
        // already written (`exactTimes`), and an added set never does.
        exerciseSets.add(exerciseSetFromInput(vals, slotType, nowMs + s * 1000));
      }

      // AS1c session changes (OI-717, D5): this exercise's final entry, from
      // the same synchronous read, skipped exercises included.
      final finalIndex = sessionFinals.length;
      sessionFinals.add(_sessionFinalEntry(exIdx, exerciseSets.length));

      // Skip exercises with no completed working sets — service rejects
      // empty sets[] anyway.
      if (exerciseSets.isEmpty) continue;

      final result = await WorkoutWriteService.instance.logExercise(
        date: workoutDate,
        exerciseName: exercise.name,
        exerciseId: exercise.exerciseId, // W3.3 (Batch 11-A) forward-only id
        sets: exerciseSets,
        source: WriteSource.activeWorkout,
        // OI-389 U3, OI-759: the slot's type. An own exercise is stored by the
        // type whose boxes were filled; the library's stands above it.
        loggingTypeHint: exercise.loggingType,
        exactTimes: startMs != null,
        // Don't pass ref here — we trigger our own provider invalidations
        // at the end of completeWorkout (broader than the service default).
      );
      final savedKey = result.logKey;
      if (result.success && savedKey != null) {
        prSaved.add((key: savedKey, name: exercise.name));
      }
      if (result.success && savedKey != null) {
        savedSetCount += exerciseSets.length;
        // As STORED (the writer re-types and strips by the library's type),
        // and only this FINISH's own sets, told apart by their times.
        final row = WorkoutWriteService.storedSetsOf(savedKey,
            times: {for (final s in exerciseSets) s.loggedAtMs});
        savedVolumeKg += volumeOfSetMaps([for (final s in row.sets) s.toMap()]);
        final carries =
            row.loggingType == 'cardio' || row.loggingType == 'distance';
        for (final s in row.sets) {
          if (!carries) savedReps += s.reps;
          savedSeconds += s.durationSec ?? 0;
        }
      }
      if (!result.success) {
        sessionFinals[finalIndex] =
            finalEntryWithWriteFailed(sessionFinals[finalIndex]);
        // Non-fatal: log and continue. The user has still seen the success
        // state via `state.isComplete=true` below; a stuck save would be
        // recoverable via their next workout.
        // ignore: avoid_print
        debugPrint(
            '[completeWorkout] logExercise failed for ${exercise.name}: ${result.errorMessage}');
      }
      final betweenGate = debugBetweenExerciseSavesGate;
      if (betweenGate != null) await betweenGate.future;
    }

    final markGate = debugBeforeMarkGate;
    if (markGate != null) await markGate.future;

    // First month 1c: read before the mark, so "BADGE EARNED" is never said
    // of a badge the user already had.
    final hadFirstRep = _hasFirstRepBadge();

    // Plan A Task A-13: schedule completion + wlog_<date> via service.
    // Replaces repo.saveWorkoutLog + repo.markWorkoutCompleted.
    final mark = await WorkoutWriteService.instance.markCompleted(
      date: workoutDate,
      workoutName: state.workoutDay?.name ?? 'Workout',
      durationSec: state.elapsedSeconds,
    );

    // Coach workout parity 1a (OI-379): the after-completion bookkeeping
    // (lifetime count once per day + heal, daily/weekly streak, streak row,
    // badges, rank) is the ONE shared step every completion door calls. A
    // failed markCompleted recorded nothing, so nothing is counted.
    if (mark.success) {
      // Only now: until the day is marked, the draft is what a killed app comes
      // back to. A failed mark keeps it.
      if (HiveUserSession.currentOwnerFullId == owner) {
        UnfinishedWorkoutStore.remove();
      }
      // AS1c session changes (OI-717, D5): recorded after the mark and BEFORE
      // the bookkeeping, in its own try, so it can never skip the streak,
      // badges and rank, and a throwing bookkeeping step cannot lose it.
      if (sessionId != null && sessionStartedAt != null) {
        try {
          debugBeforeSessionChangesRecord?.call();
          if (HiveUserSession.currentOwnerFullId == owner) {
            final recorded =
                await WorkoutWriteService.instance.recordSessionChanges(
              date: workoutDate,
              session: buildSession(
                id: sessionId,
                startedAt: utcInstantStamp(sessionStartedAt),
                completedAt: utcInstantStamp(nowWall()),
                readiness: sessionReadiness,
                planned: sessionPlanned,
                readinessDrop: sessionDrop,
                finals: sessionFinals,
              ),
              expectedOwner: owner,
            );
            if (!recorded.success) {
              unawaited(ErrorTelemetry.logEvent('session_changes_write_failed',
                  message: recorded.errorMessage ?? ''));
            }
          }
        } catch (e) {
          unawaited(ErrorTelemetry.logEvent('session_changes_write_failed',
              message: 'throw:${e.runtimeType}'));
        }
      }
      await WorkoutCompletionBookkeeping.instance.afterCompletion(
        workoutDate: workoutDate,
        newlyCompleted: mark.newlyCompleted,
        expectedOwner: owner,
        mintProgressIfMissing: true,
        door: CompletionDoor.activeWorkout,
      );
    } else {
      unawaited(ErrorTelemetry.logEvent('active_workout_mark_completed_failed',
          message: mark.errorMessage ?? ''));
    }

    // The banner (OI-538 4e-i-b3-i): only for the session owner's box. The
    // after-snapshot is read right after the owner check, with no await
    // between them; the owner is checked again after both walks (they
    // yield), so an account switch at any point gives no lines. A throwing
    // walk gives no banner (the after-walk is skipped when the before-walk
    // threw), never a failed completion.
    var prDescriptions = const <String>[];
    var prRecords = const <FinishPrRecord>[];
    if (HiveUserSession.currentOwnerFullId == owner) {
      try {
        final afterRows =
            WorkoutReadService.keyedExlogRows(hive.workoutBox).toList();
        final prBefore = await debugFinishPrScan(prBeforeRows);
        final prAfter = await debugFinishPrScan(afterRows);
        if (HiveUserSession.currentOwnerFullId == owner) {
          prRecords = finishPrRecords(
              before: prBefore, after: prAfter, saved: prSaved);
          prDescriptions = prRecords.map(finishPrLineOf).toList();
        }
      } catch (e) {
        prDescriptions = const <String>[];
        prRecords = const <FinishPrRecord>[];
        unawaited(ErrorTelemetry.logEvent('finish_pr_scan_failed',
            message: e.runtimeType.toString()));
      }
    }

    final completedNow = mark.success &&
        mark.newlyCompleted &&
        HiveUserSession.currentOwnerFullId == owner;
    final firstEver = completedNow && !hadFirstRep && _isFirstWorkoutEver();
    if (completedNow) RatingAsk.instance.workoutFinished();
    state = state.copyWith(
      isComplete: true,
      isSaved: true,
      detectedPRs: prDescriptions,
      finishSummary: FinishSummary(
        sessionDate: workoutDate,
        sets: savedSetCount,
        time: state.timerFormatted,
        volumeKg: savedVolumeKg,
        reps: savedReps,
        seconds: savedSeconds,
        records: prRecords,
        firstWorkout: firstEver,
        // The medal wins the headline: the four weeks are not spent unseen.
        fourWeeks:
            completedNow && !firstEver ? _takeFourWeeks(workoutDate) : null,
      ),
    );

    // Refresh all affected providers. Riverpod batches invalidations within
    // the same synchronous frame — these won't cause separate rebuilds.
    // Each is independent (no transitive dependencies between them).
    ref.invalidate(currentPlanProvider);
    ref.invalidate(calendarWeekProvider);
    ref.invalidate(streakProvider);
    ref.invalidate(todayWorkoutProvider);
    // allExercisePRsProvider: invalidated by [_persistCompletion]'s finally.
    ref.invalidate(aiInsightProvider);  // F5 — refresh home insight after complete
    // Note: weightHistoryProvider not invalidated — workout completion
    // doesn't change weight data (weight is logged separately).
  }

  /// AS1c session changes (OI-717, D1): the final entry of the exercise at
  /// [exIdx] as the save loop sees it now; [sent] = the sets the loop sends.
  Map<String, dynamic> _sessionFinalEntry(int exIdx, int sent) {
    final exercise = state.exercises[exIdx];
    final counts = rowCountsOf(exIdx, state.checkedSets, state.warmUpSets);
    final chat = state.chatEntry(exIdx);
    return finalEntry(
      slot: exercise.plannedSlot,
      name: exercise.name,
      exerciseId: exercise.exerciseId,
      setsText: exercise.sets,
      checked: counts.checked,
      warmups: counts.warmups,
      warmupRows: counts.warmupRows,
      sent: sent,
      writeFailed: false,
      chat: chat == null
          ? kChatNone
          : (state.isChatLoggedDone(exIdx) ? kChatDone : kChatReopened),
      chatSets: chat?.coachCount,
      chatPlanned: chat?.plannedSets,
    );
  }

  void cancelWorkout() {
    _timer?.cancel();
    _timer = null;
    // A finished workout removed its own draft; one whose day could not be
    // marked keeps it.
    if (!state.isSaved) UnfinishedWorkoutStore.remove();
    state = const ActiveWorkoutData();
  }
}

final activeWorkoutProvider =
    NotifierProvider<ActiveWorkoutNotifier, ActiveWorkoutData>(
        ActiveWorkoutNotifier.new);

// ── Rest Timer State ─────────────────────────────────────────────

class RestTimerData {
  final bool isActive;
  final int secondsRemaining;
  final int totalSeconds;
  final String nextExerciseName;

  const RestTimerData({
    this.isActive = false,
    this.secondsRemaining = 0,
    this.totalSeconds = 90,
    this.nextExerciseName = '',
  });

  RestTimerData copyWith({
    bool? isActive,
    int? secondsRemaining,
    int? totalSeconds,
    String? nextExerciseName,
  }) {
    return RestTimerData(
      isActive: isActive ?? this.isActive,
      secondsRemaining: secondsRemaining ?? this.secondsRemaining,
      totalSeconds: totalSeconds ?? this.totalSeconds,
      nextExerciseName: nextExerciseName ?? this.nextExerciseName,
    );
  }

  double get progress =>
      totalSeconds > 0 ? secondsRemaining / totalSeconds : 0.0;

  Color get timerColor {
    // AH.C1 — token-aligned timer colours. > 30s shows the Wardroom
    // accent (Campaign Gold), the 10–30s window stays amber (warn),
    // under 10s turns red (bad).
    if (secondsRemaining > 30) return AppColors.accent;
    if (secondsRemaining > 10) return AppColors.warn;
    return AppColors.bad;
  }
}

class RestTimerNotifier extends Notifier<RestTimerData> {
  Timer? _timer;

  @override
  RestTimerData build() {
    ref.onDispose(() => _timer?.cancel());
    return const RestTimerData();
  }

  void start(int seconds, String nextExercise) {
    _timer?.cancel();
    state = RestTimerData(
      isActive: true,
      secondsRemaining: seconds,
      totalSeconds: seconds,
      nextExerciseName: nextExercise,
    );

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state.secondsRemaining <= 1) {
        skip();
      } else {
        state =
            state.copyWith(secondsRemaining: state.secondsRemaining - 1);
      }
    });
  }

  void skip() {
    _timer?.cancel();
    _timer = null;
    state = const RestTimerData();
  }

  void addTime(int seconds) {
    state = state.copyWith(
      secondsRemaining: state.secondsRemaining + seconds,
      totalSeconds: state.totalSeconds + seconds,
    );
  }
}

final restTimerProvider =
    NotifierProvider<RestTimerNotifier, RestTimerData>(RestTimerNotifier.new);

// ── Templates ────────────────────────────────────────────────────

class TemplatesNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() {
    ref.watch(restoreCompletedTickProvider); // d4b7e2: a restore writes the box itself
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return <Map<String, dynamic>>[];
    final box = HiveService.instance.workoutBox;
    final templates = <Map<String, dynamic>>[];

    for (final raw in box.values) {
      if (raw is! Map) continue;
      final w = Map<String, dynamic>.from(raw);
      if (w['type'] == 'template') {
        templates.add(w);
      }
    }

    // The library's one order (also what the coach reads): the box itself is
    // keyed by UUID, so its own order is random.
    return templatesInLibraryOrder(templates);
  }

  Future<void> saveTemplate(Map<String, dynamic> template) async {
    // Audit 2026-05-20 / A3: routes through WorkoutWriteService.upsertTemplate
    // (was direct workoutBox.put). Service handles ID stamping, sync fan-out,
    // telemetry pair, and invalidation.
    // OI-252: the ms-timestamp fallback minted a legacy, non-uuid key.
    final id = (template['id'] as String?) ??
        WorkoutWriteService.instance.newTemplateKey();
    await WorkoutWriteService.instance.upsertTemplate(
      templateId: id,
      template: template,
      source: WriteSource.manual,
    );
    ref.invalidateSelf();
  }

  Future<void> updateTemplate(
      String templateId, Map<String, dynamic> template) async {
    // Audit 2026-05-20 / A3: routes through WorkoutWriteService.upsertTemplate.
    final hive = HiveService.instance;
    final existing = hive.workoutBox.get(templateId);
    if (existing == null) return;
    final merged = Map<String, dynamic>.from(existing as Map)
      ..addAll({
        'name': template['name'],
        'exercises': template['exercises'],
        'exercise_count': template['exercise_count'],
      });
    if (template.containsKey('assigned_days')) {
      merged['assigned_days'] = template['assigned_days'];
    }
    await WorkoutWriteService.instance.upsertTemplate(
      templateId: templateId,
      template: merged,
      source: WriteSource.manual,
    );
    ref.invalidateSelf();
  }

  /// Delete a saved template AND clean up its future schedule entries.
  ///
  /// Uses the same backup-restore pattern as the edit flow — any
  /// future `schedule_<date>` entry owned by this template has its
  /// displaced original restored before the template row itself is
  /// deleted. Completed workouts are never touched, so history
  /// survives intact even if the template is gone.
  ///
  /// Invalidates every consumer and fires pushSnapshot so the AI
  /// coach stops referencing the deleted template immediately.
  Future<void> deleteTemplate(String templateId) async {
    // Step 1: clean-sync wipes future entries for this template and
    // restores displaced originals where applicable.
    await WorkoutScheduleService.instance
        .cleanSyncTemplateSchedule(templateId);

    // Step 2: delete the template row + queue a cloud tombstone.
    // OI-252 (stable ID rework) — routes through
    // `WorkoutWriteService.deleteTemplate` instead of a raw
    // `hive.workoutBox.delete(templateId)`. The raw delete is exactly
    // what let a deleted template resurrect on restore: it never told
    // the cloud anything, so the cloud row (and any other device that
    // restored it) outlived the "delete". The new writer also fires the
    // sync fan-out itself, so step 4 below is gone.
    await WorkoutWriteService.instance.deleteTemplate(templateId);

    // Step 3: refresh every consumer.
    ref.invalidateSelf();
    ref.invalidate(currentPlanProvider);
    ref.invalidate(calendarWeekProvider);
    ref.invalidate(todayWorkoutProvider);
    ref.invalidate(streakProvider);
  }
}

final templatesProvider =
    NotifierProvider<TemplatesNotifier, List<Map<String, dynamic>>>(
        TemplatesNotifier.new);

// ── Graduation Stats ────────────────────────────────────────────

/// PR record for graduation display.
class PrRecord {
  final String exerciseName;
  final String value;
  const PrRecord({required this.exerciseName, required this.value});
}

class GraduationStatsData {
  final int totalWorkouts;
  final int streakWeeks;
  final int totalSets;
  final int personalRecords;
  final List<PrRecord> topPrs;

  const GraduationStatsData({
    this.totalWorkouts = 0,
    this.streakWeeks = 0,
    this.totalSets = 0,
    this.personalRecords = 0,
    this.topPrs = const [],
  });
}

/// The graduation screen's top-3 PRs (OI-389 T16c). The display shows mixed
/// types and `ExercisePR.formattedValue` renders each in its own unit; values
/// in different units are never compared (1800 s would outrank 100 kg), so
/// the kg PRs come first by value, then the rest fill by date.
@visibleForTesting
List<PrRecord> graduationTopPrs(List<ExercisePR> allPrs) {
  final kgPrs = allPrs.where((p) => p.unit == 'kg').toList()
    ..sort((a, b) => b.bestValue.compareTo(a.bestValue));
  final otherPrs = allPrs.where((p) => p.unit != 'kg').toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  return [...kgPrs, ...otherPrs]
      .take(3)
      .map((pr) => PrRecord(
            exerciseName: pr.exerciseName,
            value: pr.formattedValue,
          ))
      .toList();
}

final graduationStatsProvider = Provider<GraduationStatsData>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
  // A raw box read throws there; serve the empty value, and the token
  // flipping back re-runs this with the real data.
  if (token == '<anon>') return const GraduationStatsData();
  final hive = HiveService.instance;
  final progress = UserRepository.instance.getProgress() ?? {};

  final totalWorkouts = (progress['total_workouts_done'] as int?) ?? 0;
  final streakWeeks = (progress['current_streak_weeks'] as int?) ?? 0;

  // Bug 2026-05-22 / diagnose <id> — 10th writer/reader drift instance.
  // Pre-fix this provider iterated workoutBox.values, filtered by
  // log['type'] == 'exercise_log' (a field WorkoutWriteService never
  // writes), and read log['sets_completed'] (legacy field name; the
  // canonical writer field has been `set_number` since Test #6 per
  // hive_field_name_exlog SoT). Result: totalSets = 0 for every user
  // on every phase unlock since #6. (The `is_pr` per-log flag is no
  // longer stored, OI-538 4e-i-b3-ii-b) — `allExercisePRsProvider` is the canonical
  // single source for the PR set (per lib/features/home/CLAUDE.md +
  // exercise_personal_records SoT).
  //
  // Fix: aggregate sets by iterating `exlog_*` keys directly (the
  // same shape `loadAllExercisePRs` uses) reading `set_number` with
  // `sets_completed` fallback for legacy rows. Delegate PR count +
  // top PRs to allExercisePRsProvider.
  int totalSets = 0;
  final entries = hive.workoutBox.toMap();
  for (final entry in entries.entries) {
    final keyStr = entry.key.toString();
    if (!keyStr.startsWith('exlog_')) continue;
    final raw = entry.value;
    if (raw is! Map) continue;
    final log = Map<String, dynamic>.from(raw);
    final n = (log['set_number'] as int?) ??
        (log['sets_completed'] as int?) ??
        0;
    if (n > 0) totalSets += n;
  }

  final allPrs = ref.watch(allExercisePRsProvider);

  final topPrs = graduationTopPrs(allPrs);

  return GraduationStatsData(
    totalWorkouts: totalWorkouts,
    streakWeeks: streakWeeks,
    totalSets: totalSets,
    personalRecords: allPrs.length,
    topPrs: topPrs,
  );
});
