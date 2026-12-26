import '../../../core/services/hive_service.dart';
import '../../../core/services/workout_schedule_read_service.dart';
import '../../../core/utils/injury_vocab.dart';
import '../../../core/utils/ist_date.dart';
import '../../../shared/repositories/plan_generator.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart'
    show plannedRepsText;

/// One day in a generated hotel workout plan.
class HotelWorkoutDay {
  final String date; // YYYY-MM-DD
  final String workoutName;
  final List<HotelWorkoutExercise> exercises;

  /// True if this date currently has a non-completed workout that will be
  /// overwritten.
  final bool replacing;

  /// True if this date is currently a completed workout — will be SKIPPED
  /// (not overwritten). Sacred.
  final bool willSkip;

  const HotelWorkoutDay({
    required this.date,
    required this.workoutName,
    required this.exercises,
    required this.replacing,
    required this.willSkip,
  });
}

/// One exercise row inside a hotel workout day (display-only).
class HotelWorkoutExercise {
  final String name;
  final int sets;

  /// Either reps ("10-15") or duration ("30s") depending on the exercise's
  /// logging type.
  final String repsOrDuration;

  const HotelWorkoutExercise({
    required this.name,
    required this.sets,
    required this.repsOrDuration,
  });
}

/// Plans a bodyweight-only workout for travel/hotel days.
///
/// Two-phase contract (mirrors [InjurySwapPlanner] / [RescheduleWeekPlanner]):
///   1. Diff widget calls [plan] in `initState`, then [cache].
///   2. On user Confirm, dispatcher reads [getCachedRawSchedules] and
///      writes the schedule entries to Hive.
///   3. [clearCache] runs after execution.
///
/// Strategy:
///   - Calls [PlanGenerator.generate] with `equipment='bodyweight'` and
///     `daysPerWeek=days` so we get N distinct workout types.
///   - User profile drives `goal` and `experienceLevel`.
///   - Completed scheduled workouts in the target window are NEVER
///     overwritten (they're flagged `willSkip` in the diff and excluded
///     from the raw-schedule cache).
///
/// Note: PlanGenerator itself is not modified — only invoked. Per
/// CLAUDE.md rule #14, `lib/shared/repositories/plan_generator.dart` and
/// `plan_engine/` are untouchable without explicit user approval.
class HotelWorkoutPlanner {
  HotelWorkoutPlanner._();
  static final HotelWorkoutPlanner instance = HotelWorkoutPlanner._();

  final Map<String, List<HotelWorkoutDay>> _planCache = {};
  final Map<String, List<Map<String, dynamic>>> _rawScheduleCache = {};

  /// Returns a `(displayDays, rawSchedules)` record. The caller caches both
  /// via [cache] keyed on `intent.id`, and the dispatcher reads the raw
  /// schedules from [getCachedRawSchedules] when applying the change.
  Future<({List<HotelWorkoutDay> days, List<Map<String, dynamic>> rawSchedules})>
      plan({
    required int days,
    String? startDate,
  }) async {
    final n = days.clamp(1, 7);

    final start = startDate != null
        ? DateTime.parse(startDate)
        : _today();

    // Read user profile for PlanGenerator inputs. Falls back to
    // sensible defaults if profile fields are missing — a hotel plan is
    // generic enough that defaults are fine.
    final rawProfile = HiveService.instance.userBox.get('profile');
    final profile = rawProfile is Map
        ? Map<String, dynamic>.from(rawProfile)
        : <String, dynamic>{};

    final goal =
        (profile['primary_goal'] as String?) ?? 'general_fitness';
    final experience =
        (profile['fitness_experience'] as String?) ?? 'beginner';
    // U4 (HIGH-3): a hotel/travel plan must still exclude a user's
    // contraindicated bodyweight moves (e.g. Pike Push Up for a shoulder
    // injury). Vocab canonicalized centrally in generateV4.
    final injuries = InjuryVocab.fromProfile(profile['injuries']);

    // COACH-1: stamp the schedule-row `phase` with the user's REAL current
    // phase (scheduling identity — which phase block these travel days belong
    // to). generate() below intentionally stays phase=1 (a hotel plan is a
    // foundation bodyweight substitute, NOT a progression cycle) — CONTENT
    // difficulty and scheduling identity are different concerns. Stamping
    // phase=1 on the row would mint a phantom phase-1 block for a phase-6 user
    // in bucketPastRows / PhaseProgressReconciler.
    final rawProgress = HiveService.instance.userBox.get('progress');
    final resolvedPhase = (rawProgress is Map
            ? (rawProgress['current_phase'] as int?)
            : null) ??
        1;

    // Call the existing PlanGenerator with bodyweight equipment.
    final phase = PlanGenerator.instance.generate(
      goal: goal,
      equipment: 'bodyweight',
      daysPerWeek: n,
      experienceLevel: experience,
      injuries: injuries, // U4 (HIGH-3): hotel plan respects injuries
      // phase=1 (foundation) — hotel plans aren't progression cycles.
    );

    final workouts = phase.workouts;
    if (workouts.isEmpty) {
      throw StateError(
        'PlanGenerator returned no workout days for the hotel plan.',
      );
    }

    final box = HiveService.instance.workoutBox;
    final result = <HotelWorkoutDay>[];
    final rawSchedules = <Map<String, dynamic>>[];

    for (var i = 0; i < n; i++) {
      final d = start.add(Duration(days: i));
      final dateStr = _fmt(d);

      // OI-166 Unit 1 — the row's plan week + wave character, derived from THIS
      // DAY's date, never from the clock. A hotel plan runs up to 7 consecutive
      // days (`n` above) from a possibly-future `start`, so it can straddle a
      // plan-week boundary; a clock-derived stamp would put today's week on
      // every row. Previously `'week': 1` and `'week_character': 'baseline'`
      // were hardcoded, so a hotel day landing inside a `deload` week 4 claimed
      // to be a baseline week-1 day.
      final planWeek =
          WorkoutScheduleReadService.instance.planWeekAndCharacterFor(d);

      final existing = box.get('schedule_$dateStr');
      final isCompleted =
          existing is Map && existing['status'] == 'completed';
      // b3d5f8: a moved / dropped row is an audit record; its workout lives
      // on another day (or was dropped), so writing here replaces nothing
      // the user still has. The day previews as a new day.
      final replacing = existing is Map &&
          !isCompleted &&
          !WorkoutScheduleReadService.isTerminalScheduleRow(
              existing['status'] as String?);

      // Pick the workout for this day from the generated plan.
      final workout = workouts[i % workouts.length];
      final workoutName = workout.name.isEmpty
          ? 'Hotel Workout ${i + 1}'
          : workout.name;

      // Build the display + raw schedule rows.
      final displayExercises = <HotelWorkoutExercise>[];
      final rawExerciseMaps = <Map<String, dynamic>>[];

      for (final ex in workout.exercises) {
        final repsOrDuration = ex.durationSeconds != null
            ? '${ex.durationSeconds}s'
            : plannedRepsText(ex.loggingType, ex.reps);

        displayExercises.add(HotelWorkoutExercise(
          name: ex.exerciseName,
          sets: ex.sets,
          repsOrDuration: repsOrDuration,
        ));

        rawExerciseMaps.add(ex.toMap());
      }

      result.add(HotelWorkoutDay(
        date: dateStr,
        workoutName: workoutName,
        exercises: displayExercises,
        replacing: replacing,
        willSkip: isCompleted,
      ));

      // Don't queue completed days for write — preserve them.
      if (!isCompleted) {
        rawSchedules.add({
          'date': dateStr,
          'phase': resolvedPhase,
          'week': planWeek.week,
          // 0=Mon..6=Sun — the app-wide canon (tool_dispatcher.dart:697 states
          // it explicitly; train_provider.dart:619/:816 compute
          // `(week-1)*7 + day_of_week + 1` and render it as the `D<n>` badge).
          // This wrote raw `d.weekday` (1..7) until OI-166 Unit 1, so every
          // hotel row's day number was one too high and a Sunday read `D8`.
          // ⚠ The same off-by-one still exists in the CLOUD round-trip and is
          // tracked separately as OI-170 — fixing it here does not close that.
          'day_of_week': d.weekday - 1,
          'type': 'workout',
          'workout_name': workoutName,
          'workout_focus': workout.focus,
          'exercises': rawExerciseMaps,
          if (workout.warmup.isNotEmpty)
            'warmup': workout.warmup.map((e) => e.toMap()).toList(),
          if (workout.cooldown.isNotEmpty)
            'cooldown': workout.cooldown.map((e) => e.toMap()).toList(),
          // Unit 3C (OI-396): the engine reserved the finisher's time on its days; keep what it reserved for.
          if (workout.finisher.isNotEmpty)
            'finisher': workout.finisher.map((e) => e.toMap()).toList(),
          // Falls back to 'baseline' only when there is genuinely nothing to
          // read — no plan start, no `current_plan` blob, or a short/malformed
          // one. That preserves the pre-fix value for a standalone hotel plan
          // with no phase behind it, while a day inside a real phase now
          // carries that week's actual character.
          'week_character': planWeek.character ?? 'baseline',
          'status': 'planned',
          'completed_at': null,
          'is_swapped': false,
          'original_date': null,
          'generated_via': 'ai_coach_hotel',
          'generated_at': DateTime.now().toIso8601String(),
        });
      }
    }

    return (days: result, rawSchedules: rawSchedules);
  }

  void cache(
    String intentId,
    List<HotelWorkoutDay> displayPlan,
    List<Map<String, dynamic>> rawSchedules,
  ) {
    _planCache[intentId] = displayPlan;
    _rawScheduleCache[intentId] = rawSchedules;
  }

  List<HotelWorkoutDay>? getCachedPlan(String intentId) =>
      _planCache[intentId];

  List<Map<String, dynamic>>? getCachedRawSchedules(String intentId) =>
      _rawScheduleCache[intentId];

  void clearCache(String intentId) {
    _planCache.remove(intentId);
    _rawScheduleCache.remove(intentId);
  }

  DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  String _fmt(DateTime d) => istDateStr(d);
}
