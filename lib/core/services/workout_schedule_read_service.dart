// lib/core/services/workout_schedule_read_service.dart
//
// Tech-debt audit 2026-05-20 / A2 (final closure batch B5 D13-D17).
//
// Split out of `workout_schedule_service.dart` (was ~1970 lines). This file
// owns:
//   - Plan generation orchestration (generateAndSchedule,
//     generateAndScheduleFromDate, autoGenerateNextPhaseIfNeeded; holdWeek
//     stays in WriteService).
//   - Calendar / week queries (getScheduleForDate, getWeek,
//     getCurrentWeekNumber, getCurrentDayInPhase, isPhaseExpired,
//     getPlanStartDate, getPlanEndDate, getCurrentPlan, getCurrentPlanMap,
//     hasPlan, getCurrentCalendarWeek).
//
// closes-diagnose: 2026-05-22-a2-workout-schedule-4way-split-<6char>

import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';

import 'auto_appended_custom.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'migrated_key.dart';
import 'seed_service.dart';
import 'sick_days/sick_days_rules.dart';
import 'sick_days/sick_days_service.dart';
import 'singleton_lifecycle_registry.dart';
import 'sync_service.dart';
import 'sync_flags.dart';
import 'workout_write_service.dart';
import 'write_result.dart';
import '../utils/date_utils.dart';
import '../utils/gap_policy.dart';
import '../utils/hold_week_labels.dart';
import '../utils/calendar_day_status.dart';
import '../utils/ist_date.dart';
import '../utils/phase_completion.dart';
import '../utils/week_mode_label.dart';
import '../../features/profile/services/profile_write_service.dart';
import '../../shared/repositories/plan_generator.dart';
import '../../shared/repositories/plan_engine/plan_engine_flags.dart';
import '../../shared/repositories/plan_engine/session_budget.dart';
import '../../shared/repositories/plan_engine/split_resolver.dart';
import '../../shared/repositories/plan_engine/training_history_analyzer.dart';
import '../constants/fitness_goals.dart';
import '../../shared/repositories/user_repository.dart';

/// A prior (completed or abandoned) 28-day phase block: the `schedule_*` rows
/// strictly before the current `plan_start_date`, bucketed into 28-day windows
/// from the earliest such row. The COUNT of these blocks is the single source
/// of truth for "how many phases the user has moved past" — consumed by BOTH
/// the Train week selector (rendering completed phases) AND
/// `PhaseProgressReconciler` (the `current_phase` invariant). Keeping the
/// bucketing in one place avoids a parallel reader that could drift (the
/// recurring writer/reader-drift class). Introduced 2026-06-02 (two-Phase-1).
class PastPhaseBlock {
  final DateTime startDate;
  final DateTime endDate;

  /// Raw `schedule_*` row maps in this block (date-ascending), for the week
  /// selector's past-week sheet. The reconciler only needs the block COUNT.
  final List<Map<String, dynamic>> rows;

  const PastPhaseBlock({
    required this.startDate,
    required this.endDate,
    required this.rows,
  });
}

/// One materialized **hold week** — a free-tier "Hold the Line" repeat of the
/// phase's canonical Peak (or every-4th deload) week, written by
/// `WorkoutScheduleWriteService.holdWeek()`.
///
/// Display-side view of the row-stamped `is_hold` / `hold_ordinal` fields. Note
/// the hold rows also carry `week = 4 + ordinal`, but that week number is NOT
/// usable for display today: `CurrentPlanData.weeks` only ever holds 4 entries
/// for phase 1 (`train_provider.dart` hardcodes `totalWeeks = 4`), so
/// `getWeek(5)` returns empty. Hold weeks are therefore surfaced by ORDINAL and
/// DATE, never by the clamped week index — see `holdWeeks()`.
class HoldWeekInfo {
  /// 1-based hold number — H1, H2, H3… Sourced from the row-stamped
  /// `hold_ordinal` (gap-proof; the writer computes it as max-so-far + 1).
  final int ordinal;

  /// Monday of this hold week (holds are always Monday-backdated by the writer).
  final DateTime weekStart;

  /// True when this hold sourced the phase's deload week instead of Peak.
  /// See [isDeloadHold] — mirrors the writer's cadence.
  final bool isDeload;

  /// ≥1 completed day in this hold week — the SAME "any completed day that
  /// week" rule [completedWeekNumbers] applies to the regular W-chips, so an
  /// H-chip's ✓ means exactly what a W-chip's ✓ means (a stricter all-days rule
  /// here would read as punitive next to an identical-looking W-chip).
  final bool isCompleted;

  const HoldWeekInfo({
    required this.ordinal,
    required this.weekStart,
    required this.isDeload,
    required this.isCompleted,
  });
}

/// The **honest week identity** for today — the one answer every surface that
/// prints a week counter must ask for.
///
/// Exactly one of [weekInPhase] / [holdOrdinal] is non-null. A hold week sits
/// OUTSIDE the phase's four weeks, so there is no honest "WK n OF 4" for it:
/// [WorkoutScheduleReadService.getCurrentWeekNumber] clamps to `[1,4]` and a
/// hold starts at `plan_start + 28`, so it returns **4 for every hold at every
/// ordinal, forever** (diagnose c8b3f2 D1). The rule the shipped Train surfaces
/// already chose — and which this type carries to the rest of the app (FOB-1,
/// OI-60) — is: **a hold suppresses the week number; Hn is the identity.**
///
/// Deliberately NOT a projected number. Do not add a `4 + ordinal` getter: that
/// manufactures the exact value the UI ruled dishonest, and it demotes a
/// phase-2 holder from program week 8 to 5. A caller that genuinely needs a
/// program week for a NON-hold day uses
/// [WorkoutScheduleReadService.programWeekFor] (diagnose c9f4a2).
class WeekIdentity {
  /// Week within the current phase (1..4). Null while holding.
  final int? weekInPhase;

  /// 1-based hold number — H1, H2, H3… Null when not holding.
  final int? holdOrdinal;

  const WeekIdentity.week(int this.weekInPhase) : holdOrdinal = null;
  const WeekIdentity.hold(int this.holdOrdinal) : weekInPhase = null;

  bool get isHolding => holdOrdinal != null;
}

/// Read + plan-generation orchestrator portion of the former
/// `WorkoutScheduleService`. See file-level doc-comment for the split rationale.
class WorkoutScheduleReadService {
  WorkoutScheduleReadService._() {
    _registerLifecycle();
  }
  static final WorkoutScheduleReadService _instance =
      WorkoutScheduleReadService._();

  /// Prefer `ref.read(workoutScheduleReadServiceProvider)`.
  @Deprecated(
      'Use ref.read(workoutScheduleReadServiceProvider) — singleton path will be removed after full migration')
  static WorkoutScheduleReadService get instance => _instance;

  final HiveService _hive = HiveService.instance;

  void _registerLifecycle() {
    SingletonLifecycleRegistry.register(
        'WorkoutScheduleReadService', _onUserChanged);
  }

  void _onUserChanged() {
    // Re-arm the tripwire below for the newly-signed-in account.
    _strictEmptyTripwireLogged = false;
  }

  // Session-scoped dedup for the pastPhaseBlocksForDisplay tripwire below —
  // pastPhaseBlocksForDisplay is called from WeekSelector.build(), which can
  // rebuild on every scroll frame (its own scroll listener setState()s).
  // Without this guard the probe would fire a real network call per rebuild
  // instead of once per account per session.
  bool _strictEmptyTripwireLogged = false;

  // ── Keys (kept in sync with WorkoutScheduleWriteService / SwapService) ──

  static const String _planKey = 'current_plan';
  static const String _schedulePrefix = 'schedule_';
  static const String _planStartKey = 'plan_start_date';
  static const String _planEndKey = 'plan_end_date';

  // ── Generate & Schedule ─────────────────────────────────────────

  /// Generates a plan and maps it to calendar dates starting from [startDate].
  Future<Phase> generateAndSchedule({
    required String goal,
    required String equipment,
    required int daysPerWeek,
    required DateTime startDate,
    String experienceLevel = 'beginner',
    int phase = 1,
    List<int>? preferredDays,
    List<String> injuries = const [],
    List<String> bodyFocus = const [],
    int? sessionDuration,
    String? cardioPreference,
    // ⑧ 2-int (W2.5): per-day PINNED exercise names (variant A → weeks 1/3,
    // variant B → weeks 2/4), forwarded to generate() so the new phase repeats
    // the prior phase's SELECTION at detrained loads. null (every existing
    // caller) → verbatim fresh generation → byte-identical.
    Map<int, ({List<String> a, List<String> b})>? pinnedExercisesByDay,
    // W2.7 (Batch 9): opt-in volume titration — the two fresh-advance callers
    // pass `pins == null` so a REPEAT advance never gains volume. Threaded to
    // generate(); default false → inert.
    bool applyVolumeTitration = false,
    // W3.4 (Batch 11-B): per-day previous-phase picks (LOWERCASED) for cross-phase
    // variety, forwarded to generate(). null (every existing caller) → inert.
    Map<int, ({List<String> a, List<String> b})>? previousPhaseByDay,
    // W3.5 (Batch 12-A): opt-in plateau escalation — the two fresh-advance callers
    // pass `pins == null`; every other caller defaults false → inert.
    bool applyPlateauEscalation = false,
    // OI-189: push plan_json right after the rows ONLY on a phase advance.
    // This writer is also reached from three boot/repair paths —
    // auth_session_bootstrapper.dart:653 (reinstall / new-device sign-in on a
    // FRESH Hive, which runs BEFORE restoring_screen starts the cloud
    // restore), train_provider.dart:669 via _autoGeneratePlan (triggered at
    // :713 with no plan AND at :742 when an EXISTING account's week-1 rows are
    // lost — a repair, not an advance) and onboarding_provider.dart:555 — and
    // a push from any of them would REPLACE the cloud plan_json (the only copy
    // holding exercises + hold rows) with a fresh or repair plan that the
    // restore then mirrors back. The facade does not forward this flag, so
    // those callers cannot opt in by accident. Do NOT "fix" :742 by opting in.
    bool pushPlanWindow = false,
    // OI-769: the day a new user joined. Their first week runs from there: a day before it is no missed workout.
    DateTime? joinedOn,
  }) async {
    final exerciseBox = _hive.exerciseBox;
    if (exerciseBox.isEmpty) {
      await SeedService.instance.seedIfNeeded();
    }

    // Unit 2D (OI-453, plan S1 / S2): the minutes this generation budgets with (generateV4's own resolution), and
    // whether a REPEAT runs at more minutes than the phase it pins. Read from the OLD last_phase_profile, before this
    // call rewrites it below. Pins exist only under adherenceGateEnabled, the gate on that write.
    final minutes = SessionBudget.resolveMinutes(
        param: sessionDuration, profileValue: TrainingHistoryAnalyzer.sessionMinutesFromProfile());
    final minutesRose =
        pinnedExercisesByDay != null && repeatMinutesRose(MigratedKey.read<Map>('last_phase_profile'), minutes);

    final plan = PlanGenerator.instance.generate(
      goal: goal,
      equipment: equipment,
      daysPerWeek: daysPerWeek,
      phase: phase,
      experienceLevel: experienceLevel,
      preferredDays: preferredDays,
      injuries: injuries,
      bodyFocus: bodyFocus,
      sessionDuration: sessionDuration,
      cardioPreference: cardioPreference,
      pinnedExercisesByDay: pinnedExercisesByDay,
      applyVolumeTitration: applyVolumeTitration,
      previousPhaseByDay: previousPhaseByDay,
      applyPlateauEscalation: applyPlateauEscalation,
      repeatMinutesRose: minutesRose,
    );

    final dayPattern = preferredDays ?? _getDayPattern(daysPerWeek);
    final workoutBox = _hive.workoutBox;
    final monday = _normalizeToMonday(startDate);
    final endDate = monday.add(const Duration(days: 27));

    await MigratedKey.write(_planStartKey, monday.toIso8601String());
    await MigratedKey.write(_planEndKey, endDate.toIso8601String());
    await workoutBox.put(_planKey, plan.toMap());
    // ⑧ 2-int (W2.5): stamp the profile THIS phase was generated under, so the
    // NEXT advance's G5 gate can decide whether a "repeat" is faithful (same
    // planGoal + equipment + daysPerWeek + effectiveExp ⇒ same split frames).
    // Stores the GENERATION PARAMS (apples-to-apples with the advance's own args),
    // NOT profile fields. Flag-gated → ship-dark OFF ⇒ no new write ⇒ byte-identical.
    if (PlanEngineFlags.adherenceGateEnabled) {
      // USER-SCOPED (MigratedKey → userBox), NOT the shared configBox — this is
      // per-user data, and a shared box would let a 2nd account on the same device
      // read a stale baseline and misjudge the G5 gate (cross-account isolation,
      // same reason plan_start_date/plan_end_date above use MigratedKey). Registered
      // in UserConfigMigrator.userScopedKeys.
      await MigratedKey.write('last_phase_profile', {
        'plan_goal': FitnessGoals.of(goal).planGoal,
        'equipment': equipment,
        'days_per_week': daysPerWeek,
        'effective_exp': PlanGenerator.effectiveLevel(experienceLevel, phase),
        // Unit 2D (OI-453): the minutes these rows were built at; the next repeat compares against it.
        'session_minutes': minutes,
      });
    }
    unawaited(SyncService.instance.syncWorkoutData());
    unawaited(SyncService.instance.pushSnapshot());
    if (preferredDays != null) {
      await MigratedKey.write('preferred_training_days', preferredDays);
    }

    for (int week = 0; week < 4; week++) {
      final weekPlan = week < plan.weekPlans.length
          ? plan.weekPlans[week]
          : plan.weekPlans.last;
      final weekStart = monday.add(Duration(days: week * 7));
      int workoutDayIndex = 0;

      for (int dayOfWeek = 0; dayOfWeek < 7; dayOfWeek++) {
        final date = weekStart.add(Duration(days: dayOfWeek));
        final dateKey = _dateKey(date);
        final isWorkoutDay = dayPattern.contains(dayOfWeek);

        if (joinedOn != null && dateKey.compareTo(_dateKey(joinedOn)) < 0) {
          // The session keeps its weekday: Wednesday is the second one in every week.
          if (isWorkoutDay && workoutDayIndex < weekPlan.workoutDays.length) {
            workoutDayIndex++;
          }
          await WorkoutWriteService.instance.upsertScheduled(
            date: date,
            entry: _joinedLaterRow(date, phase),
            source: WriteSource.planGenerator,
          );
        } else if (isWorkoutDay && workoutDayIndex < weekPlan.workoutDays.length) {
          final workoutDay = weekPlan.workoutDays[workoutDayIndex];
          await WorkoutWriteService.instance.upsertScheduled(
            date: date,
            entry: {
              'date': dateKey,
              'phase': phase,
              'week': week + 1,
              'day_of_week': dayOfWeek,
              'type': 'workout',
              'workout_day_index': workoutDayIndex,
              'workout_name': workoutDay.name,
              'workout_focus': workoutDay.focus,
              'exercises':
                  workoutDay.exercises.map((e) => e.toMap()).toList(),
              if (workoutDay.warmup.isNotEmpty)
                'warmup':
                    workoutDay.warmup.map((e) => e.toMap()).toList(),
              if (workoutDay.cooldown.isNotEmpty)
                'cooldown':
                    workoutDay.cooldown.map((e) => e.toMap()).toList(),
              if (workoutDay.finisher.isNotEmpty)
                'finisher':
                    workoutDay.finisher.map((e) => e.toMap()).toList(),
              'week_character': weekPlan.weekCharacter,
              'status': 'planned',
              'completed_at': null,
              'is_swapped': false,
              'original_date': null,
            },
            source: WriteSource.planGenerator,
          );
          workoutDayIndex++;
        } else {
          await WorkoutWriteService.instance.upsertScheduled(
            date: date,
            entry: {
              'date': dateKey,
              'phase': phase,
              'week': week + 1,
              'day_of_week': dayOfWeek,
              'type': 'rest',
              'workout_name': 'Rest Day',
              'workout_focus': 'Recovery & mobility',
              'exercises': <Map<String, dynamic>>[],
              'week_character': weekPlan.weekCharacter,
              'status': 'rest',
              'completed_at': null,
              'is_swapped': false,
              'original_date': null,
            },
            source: WriteSource.planGenerator,
          );
        }
      }
    }

    // OI-769: a sign-up that failed after its plan was written, tried again later, leaves the first try's days before
    // the start. Nobody missed them, and they are no phase behind this one. (The writer leaves a trained day alone.)
    if (joinedOn != null) {
      for (final (date, left) in _scheduleRowsBefore(monday)) {
        final ofThePlan = left['workout_day_index'] is int || left['type'] == 'rest';
        if (!ofThePlan || left['reason'] == 'pre_onboarding') continue;
        await WorkoutWriteService.instance.upsertScheduled(
          date: date,
          entry: _joinedLaterRow(date, phase),
          source: WriteSource.planGenerator,
        );
      }
    }

    // OI-189: a phase advance MOVES plan_start/plan_end (above) and until
    // now pushed no plan_json — only weeklyFullSync did, ≤24h later. In
    // between, PlanWindowReanchor treats the CLOUD window as authoritative on
    // a phase advance (plan_window_reanchor.dart) and the plan restore
    // (_restoreScheduleWeeks since OI-530 Landing C) runs on every launch, so a same-day relaunch could revert the window to
    // the previous phase (diagnose c9e4b7 — the founder account sat in that
    // state). Harmless while nothing trusted plan_end; now the regen sweep
    // does, and a reverted window would make this phase's rows look like
    // orphans. Push the window the moment an ADVANCE moves it. Offline advance
    // = residual on OI-174. Awaited (holdWeek precedent); _syncWorkoutPlan is
    // self-catching, the try/catch covers the _ensureSessionOpen await.
    if (pushPlanWindow) {
      try {
        // Bounded (ensure-current plan A1.8a): an unbounded whole-bundle upsert
        // on a hanging socket held the advance try-lock and kept
        // `commitPhaseAdvance` from running. `Future.timeout` does not cancel
        // the push; the lock is released and the advance completes. One call
        // expression (the oi189 pin counts the push token in this body).
        final push = SyncService.instance.pushWorkoutPlanForSyncDomain();
        await (SyncFlags.proPhaseEnsureEnabled
            ? push.timeout(planPushTimeout)
            : push);
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'generate_and_schedule_plan_window_push'));
      }
    }

    return plan;
  }

  /// Regenerates plan + reschedules from [fromDate] forward.
  Future<Phase> generateAndScheduleFromDate({
    required String goal,
    required String equipment,
    required int daysPerWeek,
    required DateTime fromDate,
    String experienceLevel = 'beginner',
    int phase = 1,
    List<int>? preferredDays,
    List<String> injuries = const [],
    List<String> bodyFocus = const [],
    int? sessionDuration,
    String? cardioPreference,
  }) async {
    final exerciseBox = _hive.exerciseBox;
    if (exerciseBox.isEmpty) {
      await SeedService.instance.seedIfNeeded();
    }

    final plan = PlanGenerator.instance.generate(
      goal: goal,
      equipment: equipment,
      daysPerWeek: daysPerWeek,
      phase: phase,
      experienceLevel: experienceLevel,
      preferredDays: preferredDays,
      injuries: injuries,
      bodyFocus: bodyFocus,
      sessionDuration: sessionDuration,
      cardioPreference: cardioPreference,
    );

    final workoutBox = _hive.workoutBox;
    final today = istMidnight(fromDate);
    final planEndStr = MigratedKey.read<String>(_planEndKey);
    final planEnd =
        planEndStr != null ? DateTime.parse(planEndStr) : today.add(const Duration(days: 28));

    for (var d = today; !d.isAfter(planEnd); d = d.add(const Duration(days: 1))) {
      final dateKey = _dateKey(d);
      final key = '$_schedulePrefix$dateKey';
      final displacedKey = 'displaced_$dateKey';
      final existing = workoutBox.get(key);
      if (existing != null) {
        final map = existing is Map ? Map<String, dynamic>.from(existing) : <String, dynamic>{};
        final status = map['status'] as String? ?? '';
        if (status != 'completed') {
          await workoutBox.delete(key);
        }
      }
      if (workoutBox.containsKey(displacedKey)) {
        await workoutBox.delete(displacedKey);
      }
    }

    // OI-189: the loop above reaches exactly plan_end and so does the write
    // loop below — a row PAST plan_end is neither deleted nor rewritten by
    // this regen. Sweep it (completed rows stay). No-op on first generation
    // (no stored window). See sweepNonCompletedRowsPastPlanEnd for the why.
    await sweepNonCompletedRowsPastPlanEnd();

    final monday = _normalizeToMonday(today);
    final endDate = monday.add(const Duration(days: 27));

    final existingStart = MigratedKey.read<String>(_planStartKey);
    final isFirstGeneration = existingStart == null;
    if (isFirstGeneration) {
      await MigratedKey.write(_planStartKey, monday.toIso8601String());
      await MigratedKey.write(_planEndKey, endDate.toIso8601String());
    }

    // OI-166 Unit 2: anchor to the phase's real start, not this regen's save
    // date — existingStart/monday are both already in scope above, no new
    // Hive read needed.
    final planStart = existingStart != null ? DateTime.parse(existingStart) : monday;
    // `planEnd` above was read from Hive BEFORE endDate existed, so on first
    // generation it's the today+28 fallback (unaligned to Monday) rather than
    // the endDate=monday+27 value this same call is about to store as
    // _planEndKey — using it here would write a bogus wrapped-around extra
    // week (repro: today=Wed → planEnd fallback=today+28=30, but the real
    // endDate=27, so lastWeek comes out 5 instead of 4). endDate IS the real
    // horizon on first generation; planEnd IS the real (previously-stored)
    // horizon on every later regeneration.
    final effectivePlanEnd = isFirstGeneration ? endDate : planEnd;
    final regenStartWeek = rawWeekNumberFor(today, planStart);
    final lastWeek = rawWeekNumberFor(effectivePlanEnd, planStart);
    // Literal date comparison, matching the delete loop's own `!d.isAfter(planEnd)` above —
    // NOT `regenStartWeek <= lastWeek`, which is a WEEK-BUCKET comparison and diverges from
    // the date comparison whenever planEnd is mid-week-misaligned (the deleted redoWeek4 on a non-Monday):
    // `today` can be genuinely past `planEnd` while still landing in the same raw-week bucket.
    final writeRangeIsNotEmpty = !today.isAfter(effectivePlanEnd);

    if (writeRangeIsNotEmpty) {
      final existingBlob = workoutBox.get(_planKey);
      // Crash-safe casts (B-pass finding 4) — mirror currentWaveCharacters'
      // own defensive posture for this exact blob rather than letting a
      // malformed week_plans shape throw through the splice.
      final rawWeekPlans =
          existingBlob is Map ? existingBlob['week_plans'] : null;
      final existingWeekPlans = rawWeekPlans is List ? rawWeekPlans : null;
      final preserveBefore =
          regenStartWeek > 4 ? 0 : (regenStartWeek - 1).clamp(0, 3);
      final splicedWeekPlans = [
        for (var i = 0; i < 4; i++)
          i < preserveBefore &&
                  existingWeekPlans != null &&
                  i < existingWeekPlans.length &&
                  existingWeekPlans[i] is Map
              ? Map<String, dynamic>.from(existingWeekPlans[i] as Map)
              : plan.weekPlans[contentFlavorIndex(i + 1)].toMap(),
      ];
      final splicedBlob = Map<String, dynamic>.from(plan.toMap())
        ..['week_plans'] = splicedWeekPlans;
      await workoutBox.put(_planKey, splicedBlob);
    }
    unawaited(SyncService.instance.syncWorkoutData());
    unawaited(SyncService.instance.pushSnapshot());
    if (preferredDays != null) {
      await MigratedKey.write('preferred_training_days', preferredDays);
    }

    if (isFirstGeneration) {
      await ProfileWriteService.instance.updateField(
        'phase_started_at',
        today.toUtc().toIso8601String(),
      );
    }

    if (isFirstGeneration) {
      for (var d = monday;
          d.isBefore(today);
          d = d.add(const Duration(days: 1))) {
        final dateKey = _dateKey(d);
        final scheduleKey = '$_schedulePrefix$dateKey';
        if (workoutBox.get(scheduleKey) == null) {
          await WorkoutWriteService.instance.upsertScheduled(
            date: d,
            entry: _joinedLaterRow(d, phase),
            source: WriteSource.planGenerator,
          );
        }
      }
    }

    final dayPattern = preferredDays ?? _getDayPattern(daysPerWeek);

    for (int week = regenStartWeek - 1; week < lastWeek; week++) {
      final weekPlan = plan.weekPlans[contentFlavorIndex(week + 1)];
      final weekStart = planStart.add(Duration(days: week * 7));
      int workoutDayIndex = 0;

      for (int dayOfWeek = 0; dayOfWeek < 7; dayOfWeek++) {
        final date = weekStart.add(Duration(days: dayOfWeek));
        final dateKey = _dateKey(date);
        final scheduleKey = '$_schedulePrefix$dateKey';

        if (date.isBefore(today) || date.isAfter(effectivePlanEnd)) {
          if (dayPattern.contains(dayOfWeek) && workoutDayIndex < weekPlan.workoutDays.length) {
            workoutDayIndex++;
          }
          continue;
        }

        final existing = workoutBox.get(scheduleKey);
        if (existing != null) {
          final map = existing is Map ? Map<String, dynamic>.from(existing) : <String, dynamic>{};
          if (map['status'] == 'completed') {
            if (dayPattern.contains(dayOfWeek) && workoutDayIndex < weekPlan.workoutDays.length) {
              workoutDayIndex++;
            }
            continue;
          }
        }

        final isWorkoutDay = dayPattern.contains(dayOfWeek);
        if (isWorkoutDay && workoutDayIndex < weekPlan.workoutDays.length) {
          final workoutDay = weekPlan.workoutDays[workoutDayIndex];
          await WorkoutWriteService.instance.upsertScheduled(
            date: date,
            entry: {
              'date': dateKey,
              'phase': phase,
              'week': week + 1,
              'day_of_week': dayOfWeek,
              'type': 'workout',
              'workout_day_index': workoutDayIndex,
              'workout_name': workoutDay.name,
              'workout_focus': workoutDay.focus,
              'exercises':
                  workoutDay.exercises.map((e) => e.toMap()).toList(),
              if (workoutDay.warmup.isNotEmpty)
                'warmup':
                    workoutDay.warmup.map((e) => e.toMap()).toList(),
              if (workoutDay.cooldown.isNotEmpty)
                'cooldown':
                    workoutDay.cooldown.map((e) => e.toMap()).toList(),
              // Unit 3C (OI-396): the finisher, like generateAndSchedule (this writer dropped it: writer drift).
              if (workoutDay.finisher.isNotEmpty)
                'finisher':
                    workoutDay.finisher.map((e) => e.toMap()).toList(),
              'week_character': weekPlan.weekCharacter,
              'status': 'planned',
              'completed_at': null,
              'is_swapped': false,
              'original_date': null,
            },
            source: WriteSource.planGenerator,
          );
          workoutDayIndex++;
        } else {
          await WorkoutWriteService.instance.upsertScheduled(
            date: date,
            entry: {
              'date': dateKey,
              'phase': phase,
              'week': week + 1,
              'day_of_week': dayOfWeek,
              'type': 'rest',
              'workout_name': 'Rest Day',
              'workout_focus': 'Recovery & mobility',
              'exercises': <Map<String, dynamic>>[],
              'week_character': weekPlan.weekCharacter,
              'status': 'rest',
              'completed_at': null,
              'is_swapped': false,
              'original_date': null,
            },
            source: WriteSource.planGenerator,
          );
        }
      }
    }

    // OI-189 durability: the coalesced syncWorkoutData fan-out above runs
    // _syncScheduledWorkouts only, and pushSnapshot is the daily-snapshot EF —
    // neither carries the plan. The plan restore (_restoreScheduleWeeks, week
    // rows since OI-530 Landing C) mirrors the cloud copy back on EVERY launch
    // (restoreLightweightAlways), so without this the
    // swept rows come back tomorrow. Same block holdWeek carries
    // (workout_schedule_write_service.dart:359-367). Self-catching inside;
    // the try/catch guards the _ensureSessionOpen await outside it so a push
    // hiccup can never surface a locally-committed regen as a failure.
    // Silent no-op when current_plan is null (_syncWorkoutPlan).
    try {
      await SyncService.instance.pushWorkoutPlanForSyncDomain();
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'regen_from_date_plan_window_push'));
    }

    return plan;
  }

  /// PRO-only: if current Phase expired, generate next Phase starting today.
  /// Returns `(generated, repeated)` — `generated` is true iff a new phase was
  /// written; `repeated` is true iff a faithful G5-gated repeat pin was applied
  /// (⑧ 3-a2 — drives the low-adherence "you repeated" nudge). `pins != null`
  /// means the G5 gate passed AND a pin map was built (not necessarily that
  /// every day is identical — an absent variant-B day fresh-fills).
  Future<({bool generated, bool repeated})> autoGenerateNextPhaseIfNeeded({
    required String goal,
    required String equipment,
    required int daysPerWeek,
    String experienceLevel = 'intermediate',
    int currentPhase = 1,
    List<int>? preferredDays,
    List<String> injuries = const [],
    List<String> bodyFocus = const [],
    int? sessionDuration,
    String? cardioPreference,
    // ⑧ 2-int (W2.5): when true AND the adherence-gate flag is ON, the new
    // phase REPEATS the just-finished phase's exercise selection (at
    // detrained loads) instead of a fresh pick. Default false + flag-gated.
    // Wired by BOTH Unit 3-a2 (pro_phase_advance.dart's automatic low-
    // adherence repeat) and Unit 3-b (graduation_screen's explicit choice
    // sheet) — corrected 2026-09-16 (OI-53 batch 2): this comment called the
    // trigger "not yet wired" after both units had already wired it; the
    // prose was never updated when they landed.
    bool repeatContent = false,
  }) async {
    if (!isPhaseExpired()) return (generated: false, repeated: false);
    // 2026-05-31 (post-12 deployment cycles): the old `currentPhase >= 12`
    // dead-end is removed. Phases now generate indefinitely so a graduated user
    // always has the next "Deployment" to train, current_phase increments
    // monotonically (driving deployments_complete), and the plan engine recycles
    // the advanced phase-9-12 content templates with continued LOAD overload.

    // Theme H fix (diagnose <id>) — was `DateTime.now()` directly. Now
    // computes max(today, currentPhaseEnd + 1) Monday-normalized so the
    // new phase doesn't overwrite the just-completed phase's final week.
    final newPhase = currentPhase + 1;
    // ⑧ 2-int: build the repeat pins from the JUST-FINISHED phase's rows BEFORE
    // generateAndSchedule overwrites plan_start (getWeek reads the current window).
    final pins = (repeatContent && PlanEngineFlags.adherenceGateEnabled)
        ? _buildRepeatPins(
            goal: goal,
            equipment: equipment,
            daysPerWeek: daysPerWeek,
            experienceLevel: experienceLevel,
            newPhase: newPhase,
            // Unit 2C-a: the same minutes the generate below resolves (its frames depend on them).
            sessionDuration: sessionDuration,
          )
        : null;
    // W3.4 (Batch 11-B): on a FRESH advance (pins == null), feed the just-finished
    // phase's picks as variety avoid-names (previousPhaseNamesByDay self-gates on
    // the flag → empty when OFF). Read BEFORE generateAndSchedule overwrites
    // plan_start (same obligation as pins).
    final previousPhaseByDay =
        pins == null ? previousPhaseNamesByDay() : null;
    // Piece B (founder 2026-10-18): leaving Phase 1 is a fresh start. Phase 1 is
    // the free phase, so a user who comes back and upgrades was never on a PRO
    // plan during the gap: their Phase 2 starts on THIS week's Monday (nothing
    // before it is backdated; Monday..today of that week are ordinary planned
    // rows, as for any plan that starts on a Monday). Only a PRO phase (2+)
    // uses the gap start, and only a PRO phase resets freezes.
    final startDate = nextPhaseStartDate(gapStart: currentPhase > 1);
    await generateAndSchedule(
      goal: goal,
      // OI-189: an advance moves the window — push it now (see the parameter).
      pushPlanWindow: true,
      equipment: equipment,
      daysPerWeek: daysPerWeek,
      startDate: startDate,
      experienceLevel: experienceLevel,
      phase: newPhase,
      preferredDays: preferredDays,
      injuries: injuries,
      bodyFocus: bodyFocus,
      sessionDuration: sessionDuration,
      cardioPreference: cardioPreference,
      pinnedExercisesByDay: pins,
      // W2.7 (Batch 9): titrate ONLY a FRESH advance (pins == null). A
      // low-adherence repeat (pins != null) must NOT gain volume.
      applyVolumeTitration: pins == null,
      previousPhaseByDay: previousPhaseByDay,
      // W3.5 (Batch 12-A): plateau escalation likewise only on a FRESH advance.
      applyPlateauEscalation: pins == null,
    );
    return (generated: true, repeated: pins != null);
  }

  /// ⑧ 2-int (W2.5): build the per-day pinned A/B exercise names for a "repeat"
  /// advance, or null when the repeat isn't faithful/available (→ caller passes
  /// null → fresh generation). Reads the just-finished phase's week-1 (variant A)
  /// + week-2 (variant B) workout rows (keyed by `workout_day_index`) — MUST be
  /// called BEFORE generateAndSchedule overwrites plan_start.
  ///
  /// G5 faithfulness gate: the pin is coherent only when the NEW phase's split
  /// frames match the prior phase's — i.e. the prior generation's
  /// {planGoal, equipment, daysPerWeek, effectiveExp} (persisted as
  /// `last_phase_profile`) equals the NEW phase's. `effectiveExp` matters because
  /// `effectiveLevel(exp, phase)` WIDENS with phase (beginner→intermediate@3,
  /// →advanced@5) — so a beginner advancing 2→3 gets DIFFERENT frames even with
  /// goal/equipment/days unchanged, and the pin would slot full-body names into
  /// Push/Pull/Legs frames. Absent baseline (legacy / first flip-on) → null.
  ///
  /// The `adherenceGateEnabled` kill-switch is re-checked HERE, not only by the
  /// callers — B-pass finding (2026-09-16, OI-53 batch 2): the 3-a2 caller
  /// (`autoGenerateNextPhaseIfNeeded`) short-circuits before ever reaching this
  /// method, but the 3-b caller ([buildRepeatPinsForAdvance], the graduation
  /// choice sheet) did not — `runGraduationPhaseAdvance` takes the user's
  /// already-chosen `repeat: true` and calls straight through with no re-read,
  /// so a kill-switch flip during the human-time gap between the choice sheet
  /// opening and the user tapping "repeat" was NOT honored. Checking it as the
  /// first line of the one method both paths funnel through makes it
  /// genuinely universal instead of caller-dependent.
  Map<int, ({List<String> a, List<String> b})>? _buildRepeatPins({
    required String goal,
    required String equipment,
    required int daysPerWeek,
    required String experienceLevel,
    required int newPhase,
    int? sessionDuration,
  }) {
    if (!PlanEngineFlags.adherenceGateEnabled) return null;
    final stored = MigratedKey.read<Map>('last_phase_profile');
    final weeks =
        _withoutAutoAppendedCustoms(_variantAWeek(), _plannedWeek(2));
    return repeatPinsFrom(
      stored: stored, // user-scoped (userBox); null (absent) → fresh
      week1: weeks.week1, // just-finished phase, variant A (weeks 1/3)
      week2: weeks.week2, // variant B (weeks 2/4)
      currentPlanGoal: FitnessGoals.of(goal).planGoal,
      equipment: equipment,
      daysPerWeek: daysPerWeek,
      newPhaseEffectiveExp:
          PlanGenerator.effectiveLevel(experienceLevel, newPhase),
      foreignDayNames: foreignDayNamesFor(
        planGoal: FitnessGoals.of(goal).planGoal,
        daysPerWeek: daysPerWeek,
        effectiveExp: PlanGenerator.effectiveLevel(experienceLevel, newPhase),
        minutes: SessionBudget.resolveMinutes(
            param: sessionDuration,
            profileValue: TrainingHistoryAnalyzer.sessionMinutesFromProfile()),
      ),
    );
  }

  /// [getWeek] with the workouts of protected sick days, which rest there.
  List<Map<String, dynamic>> _plannedWeek(int week) => [
        for (final r in getWeek(week)) SickDaysService.instance.asPlanned(r),
      ];

  /// The sessions of variant A: week 1, and from week 3 (the same exercises) those of the days before the user joined.
  /// Somebody who joined on a Wednesday has no Monday session in their first week. A session that was moved or replaced
  /// has no stand-in.
  List<Map<String, dynamic>> _variantAWeek() {
    final week1 = _plannedWeek(1);
    final before = {for (final r in week1) if (r['reason'] == 'pre_onboarding') r['day_of_week']};
    return [
      ...week1,
      for (final r in _plannedWeek(3))
        if (before.contains(r['day_of_week'])) r,
    ];
  }

  /// Unit 2C-a (plan S1, "Repeat-phase pins"): the day names of the OTHER split family that the new phase does not
  /// use. build_muscle 3 / 4 / 5-day plans have two families (today's lists below 60 minutes, the balanced lists at
  /// 60+, `SplitResolver.balancedWeekApplies`); a minutes change, a reschedule or a switch flip between phases can
  /// leave the just-finished rows in the other family. A row named for one of these days cannot be pinned into the
  /// new frames ([repeatPinsFrom] refuses). Empty for every other plan (one family), so nothing else changes; for
  /// the 5-day split it holds the old days but not `Legs`, which both families use (an old week also holds `Chest`).
  /// A log title (`completed_title_healer`) matches neither family and is ignored. A template or coach day that is
  /// NAMED like a foreign day (`Push`, `Chest`, ...) does refuse: over-refusal only, the advance then fresh-fills.
  @visibleForTesting
  static Set<String> foreignDayNamesFor({
    required String planGoal,
    required int daysPerWeek,
    required String effectiveExp,
    required int minutes,
    bool? balancedWeek,
  }) {
    final balanced = SplitResolver.balancedWeekApplies(planGoal, daysPerWeek, minutes, balancedWeek: balancedWeek);
    Set<String> names(bool b) => {
          for (final d in SplitResolver.selectV4(planGoal, daysPerWeek,
              experienceLevel: effectiveExp, sessionMinutes: b ? 60 : null, balancedWeek: b))
            d.name,
        };
    return names(!balanced).difference(names(balanced));
  }

  /// Test seam: replaces the custom-name read in [_withoutAutoAppendedCustoms]
  /// (a throwing override proves the strip fails open). Null in production.
  @visibleForTesting
  static Set<String> Function()? debugRepeatPinCustomNames;

  /// d4b8e1 Batch 0b: the just-finished phase's rows can still hold customs the
  /// removed lever L2 appended, and buildPinnedDays resolves a non-library pin
  /// through the customs, so a repeat would carry them into the next phase.
  /// Strips them ([stripRow], the predicate shared with
  /// L2CustomAppendRepairMigrator). Fails OPEN: on any throw the rows pass
  /// through unstripped (the pre-repair behaviour), because a strip failure
  /// must never abort a phase advance. Kill switch `disable_l2_custom_strip`.
  ({List<Map<String, dynamic>> week1, List<Map<String, dynamic>> week2})
      _withoutAutoAppendedCustoms(
    List<Map<String, dynamic>> week1,
    List<Map<String, dynamic>> week2,
  ) {
    if (!SyncFlags.l2CustomStripEnabled) return (week1: week1, week2: week2);
    try {
      final customs = (debugRepeatPinCustomNames ??
          ExerciseRepository.instance.customNamesLower)();
      if (customs.isEmpty) return (week1: week1, week2: week2);
      bool libraryHas(String name) =>
          ExerciseRepository.instance.hasExactNameWhere(name, isLibraryRow);
      List<Map<String, dynamic>> strip(List<Map<String, dynamic>> week) => [
            for (final row in week)
              stripRow(row, customNamesLower: customs, libraryHas: libraryHas),
          ];
      return (week1: strip(week1), week2: strip(week2));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'repeat_pins_custom_strip'));
      return (week1: week1, week2: week2);
    }
  }

  /// ⑧ 3-b: public entry to [_buildRepeatPins] for the graduation choice sheet's
  /// "repeat" branch (graduation calls the read service DIRECTLY, not the
  /// facade + not autoGenerate). Visibility-only delegate — identical G5 gate +
  /// A/B extraction + `adherenceGateEnabled` kill-switch (checked inside
  /// [_buildRepeatPins] itself, not here — this call site has no `await`
  /// between the choice sheet closing and this call, but the kill-switch
  /// re-check still matters: [_buildRepeatPins] is the ONE place both this and
  /// the 3-a2 caller funnel through, so a future caller gets the check for
  /// free instead of having to remember it). MUST be called BEFORE
  /// generateAndSchedule overwrites plan_start (same ordering obligation as
  /// [_buildRepeatPins] — getWeek reads the just-finished window).
  Map<int, ({List<String> a, List<String> b})>? buildRepeatPinsForAdvance({
    required String goal,
    required String equipment,
    required int daysPerWeek,
    required String experienceLevel,
    required int newPhase,
    // Unit 2C-a: the graduation path passes none, as its generate does, so both resolve the profile's minutes.
    int? sessionDuration,
  }) =>
      _buildRepeatPins(
        goal: goal,
        equipment: equipment,
        daysPerWeek: daysPerWeek,
        experienceLevel: experienceLevel,
        newPhase: newPhase,
        sessionDuration: sessionDuration,
      );

  /// Unit 2D (OI-453, plan S2): true only when [stored] (the previous generation's `last_phase_profile`) holds an
  /// `int` `session_minutes` and [nowMinutes] is above it. Absent, null or a non-int value reads as "not raised", so a
  /// profile written before 2D never appends accessories. Pure.
  static bool repeatMinutesRose(Map? stored, int nowMinutes) {
    final then = stored?['session_minutes'];
    return then is int && nowMinutes > then;
  }

  /// PURE decision behind [_buildRepeatPins] (visible for testing — no Hive/clock).
  /// [stored] = the prior generation's `last_phase_profile`; [week1]/[week2] = the
  /// just-finished phase's variant-A/B workout rows (keyed by `workout_day_index`).
  /// Returns null (⇒ caller falls back to FRESH generation) when the baseline is
  /// absent, the frame-shape profile MISMATCHES (planGoal / equipment / daysPerWeek
  /// / effectiveExp — effectiveExp because `effectiveLevel(exp,phase)` widens with
  /// phase, so a beginner 2→3 gets different frames), or there's nothing to repeat.
  /// A gap day-index (a missing/displaced workout row) yields an empty-name entry
  /// → buildPinnedDays fresh-fills that frame; the union of A+B keys is spanned so
  /// a B-only index isn't dropped.
  ///
  /// The stored profile can be stale: Edit Profile's reschedule rewrites the rows and never `last_phase_profile`.
  /// So the rows themselves are checked too: a workout row whose `workout_day_index` is past the new split's days
  /// (the rows hold more days than the new plan: they were rescheduled to another day count), or whose
  /// `workout_name` is in [foreignDayNames] (the other split family, Unit 2C-a), refuses the pins.
  @visibleForTesting
  static Map<int, ({List<String> a, List<String> b})>? repeatPinsFrom({
    required Map? stored,
    required List<Map<String, dynamic>> week1,
    required List<Map<String, dynamic>> week2,
    required String currentPlanGoal,
    required String equipment,
    required int daysPerWeek,
    required String newPhaseEffectiveExp,
    Set<String> foreignDayNames = const {},
  }) {
    if (stored == null) return null;
    final matches = stored['plan_goal'] == currentPlanGoal &&
        stored['equipment'] == equipment &&
        stored['days_per_week'] == daysPerWeek &&
        stored['effective_exp'] == newPhaseEffectiveExp;
    if (!matches) return null;
    for (final row in [...week1, ...week2]) {
      if (row['type'] != 'workout') continue;
      final idx = row['workout_day_index'];
      if (idx is int && idx >= daysPerWeek) return null;
      if (foreignDayNames.contains(row['workout_name'])) return null;
    }

    final aByIdx = _namesByDayIndex(week1);
    final bByIdx = _namesByDayIndex(week2);
    if (aByIdx.isEmpty && bByIdx.isEmpty) return null;

    final maxIdx =
        <int>{...aByIdx.keys, ...bByIdx.keys}.reduce((a, b) => a > b ? a : b);
    return {
      for (var i = 0; i <= maxIdx; i++)
        i: (a: aByIdx[i] ?? const [], b: bByIdx[i] ?? const []),
    };
  }

  /// SHARED parser (Batch 11-B fold): the `exercise_name`s of a workout schedule
  /// row, order preserved, empties dropped, ORIGINAL case (repeatPinsFrom's
  /// getByExactName consumer needs original case).
  static List<String> _exerciseNamesOfRow(Map<String, dynamic> row) =>
      ((row['exercises'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => (e['exercise_name'] as String?) ?? '')
          .where((n) => n.isNotEmpty)
          .toList();

  /// SHARED (Batch 11-B fold): a week's `type=='workout'` rows keyed by
  /// `workout_day_index` → their exercise names. Used by BOTH repeatPinsFrom AND
  /// previousPhaseNamesByDay (one parser — #1 drift class).
  static Map<int, List<String>> _namesByDayIndex(
      List<Map<String, dynamic>> week) {
    final out = <int, List<String>>{};
    for (final row in week) {
      if (row['type'] != 'workout') continue;
      final idx = row['workout_day_index'];
      if (idx is int) out[idx] = _exerciseNamesOfRow(row);
    }
    return out;
  }

  /// W3.4 (Batch 11-B): the just-finished phase's per-day A/B exercise names,
  /// LOWERCASED, for the cross-phase VARIETY avoid-set. Reads the SAME rows as
  /// repeatPinsFrom (`getWeek(1)`/`getWeek(2)`) but WITHOUT the G5
  /// `last_phase_profile` gate — a stale avoid-name that no longer matches a live
  /// candidate is a HARMLESS no-op (queryV4 candidates are pattern-locked). Empty
  /// map when there's no prior phase → avoidNames empty → inert. The caller gates
  /// this call on `crossPhaseVarietyEnabled && pins == null`.
  Map<int, ({List<String> a, List<String> b})> previousPhaseNamesByDay() {
    // Ship-dark, service-layer gate: flag OFF → no getWeek reads, empty avoid-set
    // → the picker is byte-identical. The callers pass this only when pins==null.
    if (!PlanEngineFlags.crossPhaseVarietyEnabled) return const {};
    return previousPhaseNamesFrom(
        week1: _variantAWeek(), week2: _plannedWeek(2));
  }

  /// PURE core of [previousPhaseNamesByDay] (visible for testing — no Hive/clock/
  /// flag). [week1]/[week2] = the just-finished phase's variant-A/B workout rows.
  /// Returns per-day A/B exercise names LOWERCASED (variety avoid-set), spanning the
  /// union of A+B day-indices; empty when there's nothing to avoid. Mirrors
  /// repeatPinsFrom's pure/instance split.
  @visibleForTesting
  static Map<int, ({List<String> a, List<String> b})> previousPhaseNamesFrom({
    required List<Map<String, dynamic>> week1,
    required List<Map<String, dynamic>> week2,
  }) {
    List<String> lc(List<String> ns) =>
        ns.map((n) => n.toLowerCase()).toList();
    final aByIdx = _namesByDayIndex(week1);
    final bByIdx = _namesByDayIndex(week2);
    if (aByIdx.isEmpty && bByIdx.isEmpty) return const {};
    final maxIdx =
        <int>{...aByIdx.keys, ...bByIdx.keys}.reduce((a, b) => a > b ? a : b);
    return {
      for (var i = 0; i <= maxIdx; i++)
        i: (a: lc(aByIdx[i] ?? const []), b: lc(bByIdx[i] ?? const [])),
    };
  }

  // ── Queries ─────────────────────────────────────────────────────

  /// C1/C2 (ai-coach-ux-tool-integrity, spec 2026-09-18) — schedule-row
  /// statuses INVISIBLE to streak + completion-rate math AND to the DISPLAY
  /// read path. CANONICAL home of the predicate:
  ///   - `moved` / `dropped` — TERMINAL rows left by rescheduleWeek in place
  ///     of the old raw delete (writer:
  ///     `tool_dispatcher._executeRescheduleWeek` →
  ///     `WorkoutWriteService.upsertScheduled`). The day's workout lives
  ///     elsewhere now, so the row must read as ABSENT everywhere a
  ///     non-terminal row would render as a live/planned workout —
  ///     `WorkoutRepository.isInvisibleToStreak` (the streak walk, C1)
  ///     DELEGATES here.
  /// Raw-row readers (sync restore, audit) use [getScheduleRowForDate] and
  /// must NOT filter — they need every row.
  ///
  /// The pause feature (a third member of this set) was removed on
  /// 2026-11-30 (ADR-0023): a missed day is covered by a streak freeze or it
  /// ends the chain. This set and [terminalScheduleStatuses] now hold the
  /// same two values; both stay LITERAL (a Deno parity test parses this one
  /// out of the source) and a contract test pins them equal.
  static const Set<String> invisibleScheduleStatuses = {
    'moved',
    'dropped',
  };

  static bool isInvisibleToStreak(String? status) =>
      status != null && invisibleScheduleStatuses.contains(status);

  /// TERMINAL rows — `moved`/`dropped`.
  ///
  /// The display read path, the tool guards and the phase-progress maths
  /// skip exactly these. A row with any other non-completed status (a status
  /// this build does not know included) stays a scheduled, not-done day:
  /// it counts to the phase total and never to done
  /// (test/contracts/phase_adherence_rate_test.dart).
  static const Set<String> terminalScheduleStatuses = {
    'moved',
    'dropped',
  };

  static bool isTerminalScheduleRow(String? status) =>
      status != null && terminalScheduleStatuses.contains(status);

  /// Get scheduled data for a specific date.
  ///
  /// DISPLAY/QUERY read path — TERMINAL rows ([terminalScheduleStatuses])
  /// read as ABSENT (null), so a 'moved' row for today never renders a live
  /// Start CTA (todayWorkoutProvider → Home Today card) and a 'dropped' row
  /// in the current week never renders as a planned workout (week strip,
  /// train week renderer, hold rows, swap sheet — all route through here).
  /// Audit/restore callers that must see every row use
  /// [getScheduleRowForDate].
  Map<String, dynamic>? getScheduleForDate(DateTime date) {
    final map = getScheduleRowForDate(date);
    if (map == null) return null;
    if (isTerminalScheduleRow(map['status'] as String?)) return null;
    return map;
  }

  /// Coach workout parity 1b (OI-490): the stored `schedule_<date>` row AS
  /// WRITTEN — no terminal filter AND no completed-in-the-past demotion.
  /// Exactly the row the typed all-logged backstop has always read
  /// (`workoutBox.get('schedule_$dateStr')`), so the shared coach-day rule
  /// (`decideCoachDay`) sees `moved`/`dropped` rows and a row completed early
  /// for a later date reads `completed`, never `planned`.
  Map<String, dynamic>? rawScheduleRow(DateTime date) {
    final data = _hive.workoutBox.get('$_schedulePrefix${_dateKey(date)}');
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  /// RAW row read for [date] — NO invisible-status filtering.
  ///
  /// Sees terminal `moved`/`dropped` rows. For sync restore,
  /// audit and streak-walk callers that need every row. The
  /// completed-in-the-future → planned demotion still applies (that guard is
  /// about `completed_at`, not visibility); [rawScheduleRow] skips it.
  Map<String, dynamic>? getScheduleRowForDate(DateTime date) {
    final key = '$_schedulePrefix${_dateKey(date)}';
    final data = _hive.workoutBox.get(key);
    if (data == null) return null;
    final map = Map<String, dynamic>.from(data as Map);

    if (map['status'] == 'completed') {
      final completedAt = map['completed_at'] as String?;
      if (completedAt != null) {
        final completedDate = DateTime.tryParse(completedAt);
        if (completedDate != null) {
          final requestedDateStr = _dateKey(date);
          final completedDateStr = _dateKey(completedDate);
          if (completedDateStr.compareTo(requestedDateStr) < 0) {
            final safe = Map<String, dynamic>.from(map);
            safe['status'] = 'planned';
            safe['completed_at'] = null;
            return safe;
          }
        }
      }
    }

    return map;
  }

  // ── Hold weeks (free-tier "Hold the Line" display read-path) ────
  //
  // Additive read surface over the `is_hold` / `hold_ordinal` fields stamped by
  // `WorkoutScheduleWriteService.holdWeek()`. Deliberately does NOT touch
  // `getCurrentWeekNumber()` / `getProgramWeek()` / `currentPhaseCompletionRate()`
  // — those stay clamped exactly as they are today, so surfacing holds cannot
  // perturb their 11 downstream consumers (restore, AI snapshot, deload
  // evaluator, streak, the PRO advance gate). See
  // `docs/plan-reviews/free-tier-hold-findings.md`.

  /// Whether hold number [ordinal] is a **deload** hold.
  ///
  /// ⚠ MUST mirror the writer's cadence in
  /// `workout_schedule_write_service.holdWeek()` (`final deload = n % 4 == 0`).
  /// The writer never PERSISTS this as a field — it only uses it to choose the
  /// source week — so display recomputes it from the stored `hold_ordinal`.
  /// Pure + static so the write/display agreement is behaviorally testable.
  static bool isDeloadHold(int ordinal) => ordinal % 4 == 0;

  /// Hold-week dates grouped by `hold_ordinal`, each list date-ascending.
  ///
  /// Single walk of `schedule_*`; every public hold reader below builds on it so
  /// the "what counts as a hold row" predicate lives in exactly one place.
  ///
  /// **Scoped to the CURRENT plan window** (`date >= plan_start`). Holds extend
  /// the phase they belong to, so once the user leaves that phase (a PRO advance
  /// moves `plan_start` forward) their old holds are ordinary history and belong
  /// to [pastPhaseBlocks] — the same rows, under their real phase number. Without
  /// this bound the chips would linger forever AND be relabelled with the new
  /// phase's numeral, double-rendering a converted user's history under the wrong
  /// heading. Hold rows are never re-stamped with `phase` (deliberately — an
  /// explicit stamp trips legacy `bucketPastRows` carry-forward), so the date
  /// window, not a phase field, is what scopes them.
  ///
  /// Unit 3D-b (OI-175, round 2 A-F1 / A-F2): the UPPER bound is `plan_end`. A
  /// hold row counts only while the current phase window covers it
  /// (`plan_start <= date <= plan_end`, dates only, inclusive). `holdWeek()`
  /// moves `plan_end` to the hold's Sunday as its LAST write, so a crash-partial
  /// hold (rows written, `plan_end` not moved) is not a hold: it never raises the
  /// next ordinal and never trips the double-tap guard. Free users may still hold
  /// indefinitely (founder decision: unlimited holds): each hold extends
  /// `plan_end`, so the window grows with them.
  /// Midnight of `plan_start`, or null when no plan exists. The lower bound
  /// every hold reader shares (see [_holdDatesByOrdinal]).
  DateTime? _holdWindowStart() {
    final planStart = getPlanStartDate();
    if (planStart == null) return null;
    return DateTime(planStart.year, planStart.month, planStart.day);
  }

  /// Midnight of `plan_end` (its DATE only: some writers store a time of day,
  /// round 3 A-F2), or null when no plan exists. The upper bound, inclusive.
  DateTime? _holdWindowEnd() {
    final planEnd = getPlanEndDate();
    if (planEnd == null) return null;
    return DateTime(planEnd.year, planEnd.month, planEnd.day);
  }

  /// Hold dates by ordinal, covered rows only. Walks `box.keys` (prefix first,
  /// then one `get`) instead of copying the box with `toMap()`: this runs for
  /// every user on every hold-reader rebuild now that no flag short-circuits it
  /// (round 1 A-F7).
  Map<int, List<DateTime>> _holdDatesByOrdinal() {
    final windowStart = _holdWindowStart();
    final windowEnd = _holdWindowEnd();
    if (windowStart == null || windowEnd == null) return const {};
    final box = _hive.workoutBox;
    final out = <int, List<DateTime>>{};
    for (final rawKey in box.keys) {
      if (rawKey is! String || !rawKey.startsWith(_schedulePrefix)) continue;
      final value = box.get(rawKey);
      if (value is! Map || value['is_hold'] != true) continue;
      final ordinal = value['hold_ordinal'];
      if (ordinal is! int || ordinal < 1) continue;
      final date = DateTime.tryParse(rawKey.substring(_schedulePrefix.length));
      if (date == null || date.isBefore(windowStart) || date.isAfter(windowEnd)) {
        continue;
      }
      (out[ordinal] ??= <DateTime>[]).add(date);
    }
    for (final dates in out.values) {
      dates.sort();
    }
    return out;
  }

  /// The latest date of a COVERED hold row, or null when there is none. Read by
  /// `holdWeek()`'s double-tap guard (defect A): a covered hold dated this week
  /// or later means the user is already holding.
  DateTime? latestCoveredHoldDate() {
    DateTime? latest;
    for (final dates in _holdDatesByOrdinal().values) {
      final last = dates.last; // sorted ascending
      if (latest == null || last.isAfter(latest)) latest = last;
    }
    return latest;
  }

  /// The highest hold ordinal among COVERED hold rows dated strictly before
  /// [day], else 0. `holdWeek()` takes `this + 1` as the next hold number:
  /// strictly before keeps a same-week crash retry on the same number, and
  /// "covered" keeps orphan rows and an earlier phase's holds out.
  int maxCoveredHoldOrdinalBefore(DateTime day) {
    final cutoff = DateTime(day.year, day.month, day.day);
    var best = 0;
    _holdDatesByOrdinal().forEach((ordinal, dates) {
      if (ordinal > best && dates.first.isBefore(cutoff)) best = ordinal;
    });
    return best;
  }

  /// The hold number covering [date], or null when that date is not a hold day
  /// of the CURRENT phase.
  ///
  /// Window-scoped on the same rule as [_holdDatesByOrdinal] so the whole hold
  /// read surface agrees: a hold the user has since advanced past is history,
  /// not a live hold, and must not resurface through this entry point either.
  int? holdOrdinalForDate(DateTime date) {
    final windowStart = _holdWindowStart();
    if (windowStart == null) return null;
    final windowEnd = _holdWindowEnd();
    if (windowEnd == null) return null;
    final day = DateTime(date.year, date.month, date.day);
    if (day.isBefore(windowStart) || day.isAfter(windowEnd)) return null;
    final raw = _hive.workoutBox.get('$_schedulePrefix${_dateKey(date)}');
    if (raw is! Map || raw['is_hold'] != true) return null;
    final ordinal = raw['hold_ordinal'];
    return (ordinal is int && ordinal >= 1) ? ordinal : null;
  }

  /// Every materialized hold week, ordinal-ascending (H1, H2, H3…).
  ///
  /// Empty when the user has never held: only `holdWeek()` writes `is_hold`.
  List<HoldWeekInfo> holdWeeks() {
    final byOrdinal = _holdDatesByOrdinal();
    final ordinals = byOrdinal.keys.toList()..sort();
    return [
      for (final ordinal in ordinals)
        HoldWeekInfo(
          ordinal: ordinal,
          weekStart: byOrdinal[ordinal]!.first,
          isDeload: isDeloadHold(ordinal),
          // Routed through getScheduleForDate (not the raw row) so the
          // completed-in-the-future normalization guard applies here exactly as
          // it does for the regular week chips.
          isCompleted: byOrdinal[ordinal]!
              .any((d) => getScheduleForDate(d)?['status'] == 'completed'),
        ),
    ];
  }

  /// The production entry point for [holdWeeks]. There is no gate: the
  /// `enable_hold_weeks` ship-dark flag was removed by Unit 3D-b (OI-175, d57),
  /// and holds are always on. Every production consumer (`holdStatusProvider`,
  /// [weekIdentity], the coach snapshot, the reconciler, the streak) still goes
  /// through this pair, so one point decides what the hold read surface is.
  List<HoldWeekInfo> activeHoldWeeks() => holdWeeks();

  /// The production entry point for [holdOrdinalForDate] (no gate, see
  /// [activeHoldWeeks]).
  int? activeHoldOrdinalFor(DateTime date) => holdOrdinalForDate(date);

  /// The honest week identity for TODAY — see [WeekIdentity].
  ///
  /// Returns [WeekIdentity.hold] when today is a covered hold day; otherwise
  /// the clamped week-in-phase, byte-identical to what every caller printed
  /// before hold weeks existed.
  ///
  /// Reads `nowWall()` (not `DateTime.now()`) so the dev time-travel / year-sim
  /// seam `holdWeek()` writes against also drives what "today" means here.
  WeekIdentity weekIdentity() {
    final ordinal = activeHoldOrdinalFor(nowWall());
    return ordinal == null
        ? WeekIdentity.week(getCurrentWeekNumber())
        : WeekIdentity.hold(ordinal);
  }

  /// The coach snapshot's `hold` block — FOB-3 / OI-60 — or **null** when the
  /// user is not on a hold day today.
  ///
  /// NULL IS THE CONTRACT, not an oversight. The caller must OMIT the key
  /// entirely rather than emit `"hold": null`: for a non-holder
  /// [activeHoldOrdinalFor] is null, so omission keeps their snapshot
  /// BYTE-IDENTICAL to the pre-FOB-3 one. A literal null key would change every
  /// snapshot in the fleet.
  ///
  /// Carries FACTS ONLY. The instruction for what the coach should DO with them
  /// lives in `supabase/functions/_shared/captain_manual.ts` (the system
  /// prompt), not here: the manual is sent once per request while this block
  /// would repeat the same prose in every holder's snapshot and be charged
  /// against the 8500-char trim budget. That split is also why FOB-3 needs an
  /// ai-proxy redeploy for only half of itself.
  ///
  /// The caller MUST also add `'hold'` to [AiSnapshotBuilder.trimSnapshotToBudget]'s
  /// keep set: the trimmer halves a non-kept map BY INSERTION ORDER, so an
  /// over-budget snapshot would silently drop `sessions_total` first and
  /// `ordinal` last — leaving a hold block that says less the more the user has
  /// logged.
  Map<String, dynamic>? holdSnapshotBlock() {
    final ordinal = activeHoldOrdinalFor(nowWall());
    if (ordinal == null) return null;
    // Read from the SAME gated list every other production consumer reads, so
    // a hold that the flag hides here cannot be visible there.
    HoldWeekInfo? info;
    for (final h in activeHoldWeeks()) {
      if (h.ordinal == ordinal) {
        info = h;
        break;
      }
    }
    // ALL-OR-NOTHING, deliberately. Both reads come from the same rows —
    // activeHoldOrdinalFor returns TODAY's stamped hold_ordinal, and
    // activeHoldWeeks groups every hold row by that same stamp — so an ordinal
    // present in one and absent from the other is not expressible today. The
    // guard is here for what happens IF it ever becomes expressible: a block
    // with a missing week_start is a block whose key set varies, and the
    // trimmer halves a map BY INSERTION ORDER, so a 4-key block degrades to
    // {ordinal, label} instead of the 6-key block the contract promises.
    // Emitting nothing is honest; emitting a partial block that looks complete
    // is not, and inventing a default for is_deload would be worse than both.
    if (info == null) return null;
    final progress = holdWeekSessionProgress(ordinal);
    return <String, dynamic>{
      'ordinal': ordinal,
      // The identity the UI prints, from the ONE place the `H` prefix is
      // spelled, so the coach quotes the same token the user is reading on
      // screen rather than a second literal that can drift from it.
      'label': holdIdentityLabel(ordinal),
      'week_start': istDateStr(info.weekStart),
      'is_deload': info.isDeload,
      'sessions_completed': progress.completed,
      'sessions_total': progress.total,
    };
  }

  /// Completed vs. scheduled workout days within hold week [ordinal] — the
  /// "4 / 5 SESSIONS" progress readout. Rest/off days are excluded from both
  /// counts. Unknown ordinal → (0, 0).
  ///
  /// Independent of [currentPhaseCompletionRate], which hardcodes a 4-week phase
  /// and is also the PRO-advance gate's input — reusing it here would both
  /// mis-count and couple display to that gate.
  ({int completed, int total}) holdWeekSessionProgress(int ordinal) {
    final dates = _holdDatesByOrdinal()[ordinal];
    if (dates == null) return (completed: 0, total: 0);
    var completed = 0;
    var total = 0;
    for (final date in dates) {
      final row = getScheduleForDate(date);
      if (row == null) continue;
      // Shares the ONE training-day predicate with the weekly-streak reckoning
      // (a3f8d1). This used to restate `type == 'rest' || type == 'off'`
      // inline; a doc comment asserting the two "must agree" is not
      // enforcement, and two independently-maintained copies of one rule is
      // the drift class this batch exists to close. `?? ''` is kept so a
      // type-less legacy row still counts, which is what isTrainingDayType
      // does with null.
      if (!isTrainingDayType((row['type'] ?? '').toString())) continue;
      total++;
      if (row['status'] == 'completed') completed++;
    }
    return (completed: completed, total: total);
  }

  /// Global week numbers (1-based from `plan_start_date`) in the CURRENT plan
  /// window with ≥1 completed scheduled day — the same "any completed day that
  /// week" rule the past-phase chips use, so the CURRENT phase's week chips can
  /// show the same ✓ (Obs 3a, 2026-06-05). Future / not-yet-dated weeks have no
  /// completed rows → naturally excluded.
  /// ⚠ HOLD ROWS ARE EXCLUDED. [completedWeekNumbersFrom] maps a date onto a
  /// week number by walking `plan_start + 7k`, but a hold week is NOT on that
  /// grid — `holdWeek()` places it in the calendar week containing *today*
  /// (`normalizeToMonday(nowWall())`), so a user who lapses and returns late
  /// leaves a gap. A completed hold day therefore lands on whatever week index
  /// its date happens to hit (H1 taken 3 weeks late → week 8), crediting a ✓ to
  /// a PHASE II/III chip for a week that was never trained.
  ///
  /// Today that ✓ is invisible only because `_WeekChip` suppresses it on a
  /// locked chip (`week_selector.dart`, `hasCompletedDay && !isLocked`) and a
  /// holder is by definition free. That guard evaporates the instant they
  /// upgrade — `week_selector` watches `subscriptionInfoProvider`, so the chip
  /// unlocks BEFORE any phase advance moves `plan_start`, and the now-unlocked
  /// chip is tappable straight into "Week 5 hasn't started yet".
  ///
  /// Hold weeks carry their own ✓ via [HoldWeekInfo.isCompleted], computed
  /// independently in [holdWeeks], so excluding them here costs nothing.
  Set<int> completedWeekNumbers({int maxWeek = 12}) {
    return completedWeekNumbersFrom(
      getPlanStartDate(),
      (date) {
        final row = getScheduleForDate(date);
        if (row == null || row['is_hold'] == true) return false;
        return row['status'] == 'completed';
      },
      maxWeek: maxWeek,
    );
  }

  /// Pure decision behind [completedWeekNumbers] (visible for testing — no Hive,
  /// Hermes L1/L37 behavioral-test gap). Returns the 1-based week numbers in
  /// `[1, maxWeek]` from [planStart] that have ≥1 day where [isCompletedOn] is
  /// true (the "any completed day that week" rule). Null planStart → empty.
  @visibleForTesting
  static Set<int> completedWeekNumbersFrom(
      DateTime? planStart, bool Function(DateTime) isCompletedOn,
      {int maxWeek = 12}) {
    if (planStart == null) return const {};
    final ps = DateTime(planStart.year, planStart.month, planStart.day);
    final result = <int>{};
    for (var w = 1; w <= maxWeek; w++) {
      final weekStart = ps.add(Duration(days: (w - 1) * 7));
      for (var d = 0; d < 7; d++) {
        if (isCompletedOn(weekStart.add(Duration(days: d)))) {
          result.add(w);
          break;
        }
      }
    }
    return result;
  }

  /// Get all scheduled days for a given week number (1-4).
  List<Map<String, dynamic>> getWeek(int weekNumber) {
    final startStr = MigratedKey.read<String>(_planStartKey);
    if (startStr == null) return [];

    final planStart = DateTime.parse(startStr);
    final weekStart = planStart.add(Duration(days: (weekNumber - 1) * 7));
    final days = <Map<String, dynamic>>[];

    for (int i = 0; i < 7; i++) {
      final date = weekStart.add(Duration(days: i));
      final schedule = getScheduleForDate(date);
      if (schedule != null) {
        days.add(schedule);
      }
    }
    return days;
  }

  /// The phase a week-4 deload belongs to — the first `phase`-stamped row in the
  /// week-4 rows, used by the evaluator for its idempotency flag key and marker.
  static int? deloadPhaseFromWeek4(List<Map<String, dynamic>> rows) {
    for (final r in rows) {
      final p = r['phase'];
      if (p is int) return p;
    }
    return null;
  }

  /// ⑧ Batch 8 (W2.5 adherence gate) — the current phase's completion rate:
  /// completed / total NON-REST scheduled days across the phase's materialized
  /// weeks. Byte-identical to the Train phase-unlock card's
  /// `_computePhaseCompletionRate` (both feed the shared `phaseCompletionRate`
  /// the SAME rule: `type ∈ {workout, custom_template}` counts, `status ==
  /// 'completed'` is done) — reads via [getWeek] → [getScheduleForDate], so the
  /// completed→planned demotion the card also reads through is inherited. The
  /// `totalWeeks` span mirrors the card (`train_provider.dart:767-777`, citation
  /// corrected 2026-08-25 — it read `:582-592`, which is hold-streak code):
  /// `phase<=1 ? 4 : scan(weeks 5-12)`, with `phase` from the SAME source
  /// (`current_phase`). This matters — a mid-phase Edit-Profile regen
  /// (`generateAndScheduleFromDate`, which does NOT move `plan_start` when
  /// `!isFirstGeneration`) can leave a `current_phase==1` plan with week-5/6 rows,
  /// so a bare scan would over-count vs the card's 4-week cap (B-pass P2). That
  /// concern is a `phase<=1` one and both sides still cap at 4, so it is untouched
  /// by the hold filter below.
  ///
  /// ⚠ **FOB-7(a), 2026-08-25: the mirror is now DELIBERATELY IMPERFECT.** This
  /// function drops `is_hold` rows; the card does NOT. That asymmetry is correct
  /// and must not be "repaired" by filtering the card: what the Train screen
  /// renders during a hold is FOB-6, which founder split out to **OI-125** as a
  /// FEATURE explicitly not gating the hold flip (Unit 3D-b). Filtering the
  /// card here would ship half of OI-125 by accident.
  ///
  /// Ⓐ No longer INERT-by-two-flags in the sense the old note implied: this
  /// function still runs only when `adherenceGateEnabled` is ON (LIVE default
  /// since 2026-09-16 — OI-53 batch 2; kill-switch `disable_adherence_gate`;
  /// both callers `&&`-short-circuit their own call to this function), but the
  /// hold rows it now excludes came from a SEPARATE flag (`enable_hold_weeks`,
  /// deleted by Unit 3D-b: holds are always on), and the defect needed both.
  double currentPhaseCompletionRate() {
    final progress = UserRepository.instance.getProgress();
    final phase = (progress?['current_phase'] as int?) ?? 1;
    final int totalWeeks;
    if (phase <= 1) {
      totalWeeks = 4;
    } else {
      var scanned = 4;
      for (int w = 5; w <= 12; w++) {
        // RAW week, deliberately NOT _withoutHoldRows. Round 2 caught the
        // filtered form here as an UNDERCOUNT: a fully-hold week 5 filters to
        // empty, breaks the scan, and silently drops real phase-2 weeks 7-12
        // from BOTH numerator and denominator. This loop answers "how far does
        // the schedule extend", which hold rows legitimately answer; the
        // accumulator below is where holds must not COUNT.
        if (getWeek(w).isEmpty) break;
        scanned = w;
      }
      totalWeeks = scanned;
    }
    final days = <({bool isRest, bool isDone})>[];
    for (int w = 1; w <= totalWeeks; w++) {
      for (final day in _withoutHoldRows(getWeek(w))) {
        final type = (day['type'] as String?) ?? 'rest';
        final isRest = PlanEngineFlags.isRestDayConsideringLogged(type);
        final status = (day['status'] as String?) ?? 'planned';
        days.add((isRest: isRest, isDone: status == 'completed'));
      }
    }
    return phaseCompletionRate(days);
  }

  /// Schedule rows with hold weeks removed — the input every PHASE-completion
  /// reckoning wants (FOB-7(a) / OI-60).
  ///
  /// A hold week is a free-tier pause the user CHOSE; its days are materialized
  /// `planned` and are not part of any phase's prescribed work. Folding them in
  /// dilutes the rate, and the dilution lands on precisely the user who stayed.
  /// Measured on a seeded reproduction (28 of 28 real days completed, two holds
  /// taken): the rate read **0.667 instead of 1.0** — a perfect record scored as
  /// two-thirds, which `shouldOfferAdvanceChoice` would then read as low
  /// adherence and offer the "detrained / repeat the phase" path to.
  ///
  /// UNGATED (it never read the deleted `enable_hold_weeks`). It matches the
  /// established precedent one screen over — [completedWeekNumbers] excludes
  /// `row['is_hold'] == true` with no flag check either, and these two are the
  /// non-hold day-sources for closely-related ratios, so they must not drift.
  /// Rows can only carry `is_hold` if `holdWeek()` ever ran, so for every user
  /// who never held, this filter is a no-op and behaviour IS byte-identical.
  static Iterable<Map<String, dynamic>> _withoutHoldRows(
          List<Map<String, dynamic>> rows) =>
      rows.where((r) => r['is_hold'] != true);

  /// The plan week a given [date] falls in, relative to [planStart].
  /// **UNCLAMPED** — 1-based, and legitimately >4 or <1.
  ///
  /// ONE piece of arithmetic, extracted (OI-166 Unit 1) because it had been
  /// copy-pasted. `template_service.dart` carried its own identical
  /// `(diff ~/ 7 + 1).clamp(1, 4)`, invisible to any census of
  /// `getCurrentWeekNumber()` callers because it is not one. Duplicated
  /// arithmetic is how the `'week'` stamp drifts, which is the whole subject of
  /// OI-166.
  ///
  /// Callers that need a DISPLAYABLE week clamp to 1..4 themselves — see
  /// [getCurrentWeekNumber]. Callers reasoning about plan LAYOUT want the raw
  /// value, because ">4" is a real state (a hold extends `plan_end` without
  /// moving `plan_start`) that clamping silently hides.
  static int rawWeekNumberFor(DateTime date, DateTime planStart) =>
      date.difference(planStart).inDays ~/ 7 + 1;

  /// Content-flavor index for a 1-based real week number [w] into a freshly
  /// generated [Phase]'s 4 [WeekPlan]s (baseline/overreach/peak/deload at
  /// indices 0-3 by construction — [PeriodizationEngine]). Cycles past week 4
  /// (OI-166 Unit 2) — a regen 8+ weeks into an extended plan repeats the full
  /// progressive wave from its own start rather than freezing at the deload.
  static int contentFlavorIndex(int w) => (w - 1) % 4;

  /// TODAY's plan week, **unclamped**. Returns 1 when no plan start is stored.
  ///
  /// Reads the clock through `nowWall()` — seam-aware, so dev time-travel and
  /// the year-sim move it. That matters more than it looks: a writer computing
  /// this from `istMidnight(...)` while the reader uses `nowWall()` disagrees by
  /// a day west of IST, and by a whole WEEK at a 7-day boundary. Keep every
  /// caller on this one function rather than re-deriving.
  int rawWeekNumber() {
    final startStr = MigratedKey.read<String>(_planStartKey);
    if (startStr == null) return 1;

    final planStart = DateTime.parse(startStr);
    final today = nowWall(); // seam-aware (dev time-travel / year-sim)
    return rawWeekNumberFor(today, planStart);
  }

  /// Current week number (1-4) based on today.
  ///
  /// Behaviour-identical to the pre-extraction body: `startStr == null` → 1
  /// (and `1.clamp(1, 4)` is 1), otherwise the same `(diff ~/ 7 + 1)` clamped.
  int getCurrentWeekNumber() => rawWeekNumber().clamp(1, 4);

  /// The plan week (1..4) an arbitrary [date] falls in, together with that
  /// week's wave character from the `current_plan` blob.
  ///
  /// For any writer stamping a row on a date that is NOT today. A hotel plan
  /// spans up to seven consecutive days from a possibly-future start, so a
  /// clock-derived week number would stamp today's week on every row of a plan
  /// that straddles a week boundary — the exact defect class OI-166 exists to
  /// close, and what the first draft of the hotel-planner fix would have done.
  ///
  /// `character` is null when there is no plan, no blob, a short/malformed
  /// blob, or an empty entry. **Every null has exactly one explicit source and
  /// there is no `catch` above them** — the lesson of the (since removed) deload-reason reader
  /// records in this same file, where guards buried under a swallowing `catch`
  /// made three separate mutations redden zero of twelve assertions.
  ({int week, String? character}) planWeekAndCharacterFor(DateTime date) {
    final startStr = MigratedKey.read<String>(_planStartKey);
    if (startStr == null) return (week: 1, character: null);

    final planStart = DateTime.tryParse(startStr);
    if (planStart == null) return (week: 1, character: null);

    final week = rawWeekNumberFor(date, planStart).clamp(1, 4);
    final waves = currentWaveCharacters();
    if (week - 1 >= waves.length) return (week: week, character: null);

    final character = waves[week - 1];
    return (week: week, character: character.isEmpty ? null : character);
  }

  /// train-header-b2: the hero label word for a schedule [row] shown on [date].
  ///
  /// The ROW's own `week_character` stamp wins (every generated / regenerated /
  /// hotel row carries one; a hold row is a copy of the Peak or deload row and
  /// carries that). A row WITHOUT a stamp (template rows, restored rows whose
  /// bundle lacks it) falls back to the plan blob's character for [date]'s plan
  /// week, read directly (NOT through the clamped [planWeekAndCharacterFor],
  /// whose clamp would label a hold week or an extended plan with week 4's word).
  ///
  /// The fallback returns null when it cannot be honest: no [date], no/invalid
  /// `plan_start`, [date] before `plan_start` (raw week truncates toward zero, so
  /// this is an explicit date comparison), a raw week outside 1..4, a row `week`
  /// above 4, or a hold row (`is_hold`, which a cloud-restored hold row may lack:
  /// the week check covers it). Null = the card omits the word.
  String? weekModeForRow(Map<dynamic, dynamic>? row, DateTime? date) {
    final stamped = weekModeLabel(row?['week_character']);
    if (stamped != null) return stamped;
    if (row == null || date == null) return null;
    if (row['is_hold'] == true) return null;
    final rowWeek = row['week'];
    if (rowWeek is int && rowWeek > 4) return null;
    final startStr = MigratedKey.read<String>(_planStartKey);
    if (startStr == null) return null;
    final planStart = DateTime.tryParse(startStr);
    if (planStart == null || date.isBefore(planStart)) return null;
    final week = rawWeekNumberFor(date, planStart);
    if (week < 1 || week > 4) return null;
    final waves = currentWaveCharacters();
    if (week - 1 >= waves.length) return null;
    return weekModeLabel(waves[week - 1]);
  }

  /// The periodization wave character per week of
  /// the CURRENT phase — baseline / overreach / peak / deload, plus `working`
  /// once a deload is lifted (deload_evaluator.dart:245) — read from the
  /// materialized `current_plan` blob (`week_plans[i]['week_character']`,
  /// snake_case per `WeekPlan.toMap`). Feeds `weekModeForRow`'s fallback and
  /// `planWeekAndCharacterFor` (hotel stamp); no engine coupling. Crash-safe: a missing /
  /// malformed / short blob returns `const []` (callers then omit the word).
  List<String> currentWaveCharacters() {
    final raw = _hive.workoutBox.get(_planKey);
    if (raw is! Map) return const [];
    final weeks = raw['week_plans'];
    if (weeks is! List) return const [];
    return weeks
        .map((w) => (w is Map ? w['week_character'] : null)?.toString() ?? '')
        .toList();
  }

  /// Canonical phase name for the 3-phase deployment cycle (1-indexed):
  /// Foundation → Strength → Hypertrophy, repeating each deployment. Derived
  /// from the phase NUMBER (not the plan blob's `name`, which can go stale /
  /// polluted) so the displayed label never drifts from `current_phase`
  /// (diagnose 2026-06-06).
  static const List<String> phaseCycleNames = [
    'Foundation',
    'Strength',
    'Hypertrophy',
  ];

  /// PURE (visible for testing): canonical phase name from the phase NUMBER.
  @visibleForTesting
  static String phaseNameFor(int phase) =>
      phaseCycleNames[((phase < 1 ? 1 : phase) - 1) % 3];

  /// PURE (visible for testing): 1-based program week within the 12-week
  /// deployment: `phaseInDeployment * 4 + weekInPhase`. e.g. Phase 2 wk 3 → 7.
  @visibleForTesting
  static int programWeekFor(int phase, int weekInPhase) =>
      (((phase < 1 ? 1 : phase) - 1) % 3) * 4 + weekInPhase;

  String phaseName(int phase) => phaseNameFor(phase);

  /// 1-based week within the current 12-week deployment ("program week"),
  /// distinct from [getCurrentWeekNumber] (week WITHIN the 4-week phase, 1-4)
  /// which the phase-relative headline counters use. The 12-week Roadmap uses
  /// this so its counter + % reflect true deployment progress (diagnose
  /// 2026-06-06 — the Roadmap previously fed it the clamped 1-4 phase week and
  /// stuck at "Phase I active / 33% complete").
  int getProgramWeek(int currentPhase) =>
      programWeekFor(currentPhase, getCurrentWeekNumber());

  /// Value to project into the `user_progress.current_week` cloud column on
  /// sync (diagnose c9f4a2). When [disabled] (kill-switch on), returns the
  /// frozen Hive passthrough verbatim — byte-identical to the pre-fix write;
  /// otherwise the derived program week (1..12), which is never null, so the
  /// caller writes it UNCONDITIONALLY. Extracted here so the sync-projection
  /// decision (flag polarity + which value) has a behavioral test that fails
  /// when the runtime path is mis-wired, even if `getProgramWeek` still appears
  /// in the source (rule 21).
  int? currentWeekColumnProjection({
    required int? frozenWeek,
    required int phase,
    required bool disabled,
  }) =>
      disabled ? frozenWeek : getProgramWeek(phase);

  /// 1-based day number within the current Phase.
  int getCurrentDayInPhase() {
    final start = getPlanStartDate();
    if (start == null) return 0;
    final today = nowWall(); // seam-aware (dev time-travel / year-sim)
    final startMidnight = DateTime(start.year, start.month, start.day);
    final todayMidnight = DateTime(today.year, today.month, today.day);
    return todayMidnight.difference(startMidnight).inDays + 1;
  }

  /// True if the current Phase has run its course — i.e., today is past the
  /// stored plan window AND no real workout day is scheduled today or later.
  ///
  /// BUG-A (a1d4f9, APK +34 obs 1/5.1/6): the stored `plan_end_date` (restored
  /// from the cloud `plan_json` snapshot) can LAG the actually-materialized
  /// `scheduled_workouts` when a regeneration advanced the per-day table but the
  /// `plan_json` snapshot never re-persisted (a source-of-truth split; the push
  /// 401 in BUG-C was the enabler). Trusting the stale constant made the app
  /// report "expired / wrong week / not scheduled" even though future workouts
  /// existed (scheduled_workouts ran a month past the stale plan_end_date). We
  /// now treat the plan as expired only if the stored window says so AND there
  /// is no materialized workout day from today onward. Fast-pathed: the schedule
  /// scan only runs when the cheap stored-window check already says expired.
  bool isPhaseExpired() {
    final stored = getPlanEndDate();
    if (stored == null) return false;
    final today = nowWall(); // seam-aware (dev time-travel / year-sim)
    final todayD = DateTime(today.year, today.month, today.day);
    final endD = DateTime(stored.year, stored.month, stored.day);
    if (!todayD.isAfter(endD)) return false; // inside the stored window — fast
    return isPhaseExpiredFrom(today, stored, _scheduledWorkoutDays());
  }

  /// PURE decision behind [isPhaseExpired] (visible for testing — no Hive, no
  /// clock). Expired ⇔ [storedEnd] non-null AND date(today) strictly after
  /// date(storedEnd) AND NO day in [scheduledWorkoutDays] is on/after today. A
  /// future scheduled workout means the plan is still active even if the stored
  /// plan_end_date is stale (the cloud plan_json snapshot lagged the live table).
  @visibleForTesting
  static bool isPhaseExpiredFrom(DateTime today, DateTime? storedEnd,
      Iterable<DateTime> scheduledWorkoutDays) {
    if (storedEnd == null) return false;
    final todayD = DateTime(today.year, today.month, today.day);
    final endD = DateTime(storedEnd.year, storedEnd.month, storedEnd.day);
    if (!todayD.isAfter(endD)) return false;
    for (final d in scheduledWorkoutDays) {
      final dD = DateTime(d.year, d.month, d.day);
      if (!dD.isBefore(todayD)) return false; // a workout today-or-later
    }
    return true;
  }

  /// OI-189 (diagnose b9e4d1): remove every NON-completed `schedule_*` row and
  /// every `displaced_*` shadow dated strictly after the STORED plan_end.
  /// Returns `removed` — every key deleted (or, when [dryRun], that would be)
  /// — and `workouts`, the subset of those rows whose type is neither rest
  /// nor off: the number the coach preview shows ("N workouts … will be
  /// cleared") and exactly the set [_scheduledWorkoutDays] keys the
  /// phase-expiry on. Callers that change UI state branch on `removed`
  /// (a rest-only sweep still changed Hive); copy uses `workouts`.
  ///
  /// Why: both regen writers stop their WRITE range at plan_end
  /// (generateAndScheduleFromDate; RegeneratePlanPlanner.plan()), so a
  /// row already past plan_end is neither rewritten nor deleted by a regen.
  /// Such rows exist(ed) from the pre-Unit-2 Edit-Profile write loop, the
  /// coach path before its own bound, and three user-directed writers that
  /// accept an arbitrary date (assignTemplateToDate, the coach hotel workout,
  /// the coach reschedule destination). Left alone they keep the OLD goal's
  /// workouts after a goal change AND keep [isPhaseExpiredFrom] reporting the
  /// phase alive, which blocks the next phase from ever generating (OI-174's
  /// advance-delay half). Founder decision 2026-09-12: user-placed rows past
  /// plan_end are swept too — the next phase's generation overwrites those
  /// dates regardless, and while they exist that generation never runs.
  ///
  /// Completed rows are history and stay — the same rule the in-window delete
  /// loop applies. Requires BOTH plan_start_date and plan_end_date: a restore
  /// writes the keys independently (sync/sync_workout.dart) and that partial
  /// state is not a window. Key scan, not a date loop: no horizon assumption
  /// (the coach path could write up to 12 weeks); same shape as
  /// [_scheduledWorkoutDays]. Local Hive only — every caller pushes the plan
  /// right after (SyncService.pushWorkoutPlanForSyncDomain, the holdWeek
  /// precedent), because the plan restore (`_restoreScheduleWeeks`, week rows
  /// since OI-530 Landing C) mirrors the cloud copy back on EVERY launch. The cloud `scheduled_workouts` copy is NOT pruned here
  /// (OI-174, open).
  ///
  /// ⚠ This makes `plan_end_date` DESTRUCTIVE. It trusts the stored window;
  /// a window mirrored back from a STALE cloud copy (diagnose c9e4b7 —
  /// PlanWindowReanchor treats cloud as authoritative on a phase advance,
  /// plan_window_reanchor.dart) would make the live phase's rows look like
  /// orphans. That is why the two phase-advance sites now push plan_json the
  /// moment they move the window (generateAndSchedule with the
  /// pushPlanWindow flag set — the ONLY callers that set it) — an advance
  /// that could not push (offline) leaves that revert window open until the
  /// next successful push; recorded on OI-174.
  Future<({int workouts, int removed})> sweepNonCompletedRowsPastPlanEnd(
      {bool dryRun = false}) async {
    const nothing = (workouts: 0, removed: 0);
    final startStr = MigratedKey.read<String>(_planStartKey);
    final endStr = MigratedKey.read<String>(_planEndKey);
    if (startStr == null || endStr == null) return nothing;
    final planEnd = DateTime.tryParse(endStr);
    if (planEnd == null) return nothing;
    final planEndDay = DateTime(planEnd.year, planEnd.month, planEnd.day);
    const displacedPrefix = 'displaced_';
    final box = _hive.workoutBox;
    final doomed = <dynamic>[];
    var workoutRows = 0;
    for (final key in box.keys) {
      final k = key.toString();
      final isSchedule = k.startsWith(_schedulePrefix);
      final isDisplaced = k.startsWith(displacedPrefix);
      if (!isSchedule && !isDisplaced) continue;
      final dateStr = isSchedule
          ? k.substring(_schedulePrefix.length)
          : k.substring(displacedPrefix.length);
      final d = DateTime.tryParse(dateStr);
      if (d == null) continue;
      if (!DateTime(d.year, d.month, d.day).isAfter(planEndDay)) continue;
      if (isSchedule) {
        final v = box.get(key);
        final status = v is Map ? (v['status'] as String? ?? '') : '';
        if (status == 'completed') continue;
        // Same predicate as _scheduledWorkoutDays below, so the count is
        // exactly the set that keeps isPhaseExpiredFrom false.
        final type = v is Map ? (v['type'] ?? '').toString() : '';
        if (isTrainingDayType(type)) workoutRows++;
      } else {
        // OI-189 review B-2: a displaced_* shadow's own `status` was never
        // read here, so a completed row backed up into `displaced_*` would
        // have been swept like any other orphan. Today the only writer
        // (template_service.dart's assignTemplateToDate) refuses to create
        // one from a completed row — but that invariant lives in a
        // different file, not here, so honour "completed rows are history
        // and stay" for displaced rows too rather than borrow it.
        final v = box.get(key);
        final status = v is Map ? (v['status'] as String? ?? '') : '';
        if (status == 'completed') continue;
      }
      doomed.add(key);
    }
    if (!dryRun) {
      for (final key in doomed) {
        await box.delete(key);
      }
    }
    return (workouts: workoutRows, removed: doomed.length);
  }

  /// Dates of real (non-rest/off) scheduled workout days in the local schedule.
  Iterable<DateTime> _scheduledWorkoutDays() {
    final box = _hive.workoutBox;
    final out = <DateTime>[];
    for (final key in box.keys) {
      final k = key.toString();
      if (!k.startsWith(_schedulePrefix)) continue;
      final d = DateTime.tryParse(k.substring(_schedulePrefix.length));
      if (d == null) continue;
      final v = box.get(key);
      if (v is! Map) continue;
      final type = (v['type'] ?? '').toString();
      if (type == 'rest' || type == 'off') continue;
      out.add(d);
    }
    return out;
  }

  /// Bound on the plan-window push inside [generateAndSchedule] (ensure-current
  /// A1.8a). Static + visible so a test can shrink it.
  @visibleForTesting
  static Duration planPushTimeout = const Duration(seconds: 20);

  /// Plan start date (Monday of Week 1).
  DateTime? getPlanStartDate() {
    final startStr = MigratedKey.read<String>(_planStartKey);
    if (startStr == null) return null;
    return DateTime.parse(startStr);
  }

  /// Plan end date (inclusive — last day of current Phase).
  DateTime? getPlanEndDate() {
    final endStr = MigratedKey.read<String>(_planEndKey);
    if (endStr == null) return null;
    return DateTime.tryParse(endStr);
  }

  /// Current plan deserialized (TODO — currently returns null).
  Phase? getCurrentPlan() {
    final data = _hive.workoutBox.get(_planKey);
    if (data == null) return null;
    return null;
  }

  /// Raw current-plan map.
  Map<String, dynamic>? getCurrentPlanMap() {
    final data = _hive.workoutBox.get(_planKey);
    if (data == null) return null;
    return Map<String, dynamic>.from(data as Map);
  }

  /// True if a plan has been generated.
  bool hasPlan() {
    return _hive.workoutBox.containsKey(_planKey);
  }

  /// SoT for prior phase blocks (see [PastPhaseBlock]). Walks `schedule_*`
  /// Hive entries strictly before `plan_start_date`, buckets into 28-day
  /// windows from the earliest, and returns them oldest-first. `length` =
  /// the number of phases the user has completed/moved past. Cheap
  /// (≤~200 keys typical). Used by the week selector (display) and
  /// `PhaseProgressReconciler` (current_phase invariant) — single bucketing
  /// SoT, no drift. Fix 2026-06-02 (two-Phase-1 bug).
  ///
  /// Rows of the last seven days before the plan alone are no phase: a new
  /// user whose plan begins next Monday can train at the weekend with a
  /// template or the coach (OI-769). The reconciler would raise their phase
  /// for good.
  List<PastPhaseBlock> pastPhaseBlocks() {
    final start = getPlanStartDate();
    final rows = _scheduleRowsBefore(start);
    // Days before the user joined, all of them: a sign-up tried again (OI-769).
    if (rows.every((r) => r.$2['reason'] == 'pre_onboarding')) return const [];
    if (start != null) {
      final weekBefore = DateTime(start.year, start.month, start.day - 7);
      if (rows.every((r) => !r.$1.isBefore(weekBefore))) return const [];
    }
    return bucketPastRows(rows);
  }

  /// Every `schedule_*` row, clipped to those strictly before [cutoff] when it
  /// is non-null. ONE walk, shared by [pastPhaseBlocks] and
  /// [pastPhaseBlocksForDisplay], so the two can never drift in how they parse
  /// a row (#1 bug class).
  List<(DateTime, Map<String, dynamic>)> _scheduleRowsBefore(DateTime? cutoff) {
    final rows = <(DateTime, Map<String, dynamic>)>[];
    for (final entry in _hive.workoutBox.toMap().entries) {
      final key = entry.key.toString();
      if (!key.startsWith(_schedulePrefix)) continue;
      final value = entry.value;
      if (value is! Map) continue;
      final map = Map<String, dynamic>.from(value);
      final dateStr = map['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;
      // Only rows strictly before the active plan window count as "past".
      if (cutoff != null && !date.isBefore(cutoff)) continue;
      rows.add((date, map));
    }
    return rows;
  }

  /// DISPLAY-ONLY recovery wrapper around [pastPhaseBlocks].
  ///
  /// [pastPhaseBlocks] decides "past" SOLELY from `plan_start_date`. When an
  /// account's `current_phase` advanced but `plan_start_date` did NOT move with
  /// it, that filter keeps nothing — the earliest schedule row IS `plan_start`
  /// — so the Train strip renders "PHASE II" as the current group while showing
  /// zero completed phases behind it. Founder account, verified 2026-08-07:
  /// `current_phase=2`, `plan_start=2026-04-27`, earliest row also 2026-04-27,
  /// 77 rows through 2026-07-23 (18 completed) → zero blocks → no PHASE I group
  /// rendered anywhere (diagnose c9e4b7). The window is self-reinforcing:
  /// `_syncWorkoutPlan` mirrors local → cloud `plan_json`, `PlanWindowReanchor`
  /// mirrors it back on restore, so it never heals on its own.
  ///
  /// Recovery: when the strict filter comes back empty AND the counter says at
  /// least one phase is behind us, re-bucket EVERY schedule row and drop the
  /// newest block (the window being trained now). `bucketPastRows` already
  /// handles both stamped-`phase` identity grouping and the 28-day calendar
  /// fallback, so this also works for cloud-restored rows — cloud
  /// `scheduled_workouts` has no `phase` column, so those rows carry no stamp.
  ///
  /// ⚠ DISPLAY ONLY — [pastPhaseBlocks] itself is deliberately left alone.
  /// `PhaseProgressReconciler` feeds on it to ADVANCE `current_phase`
  /// monotonically and irreversibly ("a monotonic over-advance is
  /// unrecoverable", `phase_progress_reconciler.dart:55-58`), so widening its
  /// notion of "past" there could over-advance a counter that can never be
  /// walked back. The reconciler must never call this method.
  List<PastPhaseBlock> pastPhaseBlocksForDisplay(int currentPhase) {
    // OI-348 B3: the date-ordered display bucketing; the switch off restores
    // the stamp-number grouping verbatim.
    final runs = pastPhaseDisplayRunsEnabled;
    final strict = pastPhaseBlocks();
    if (strict.isNotEmpty || currentPhase <= 1) {
      if (!runs || strict.isEmpty) return strict;
      return bucketPastRowsForDisplay(
          _scheduleRowsBefore(getPlanStartDate()));
    }
    final allRows = _scheduleRowsBefore(null);
    final all = runs
        ? bucketPastRowsForDisplay(allRows)
        : bucketPastRows(allRows);
    // <2 blocks means every row belongs to the window we are training in now —
    // nothing is genuinely behind us, so show nothing rather than invent a group.
    final recovered = all.length < 2 ? const <PastPhaseBlock>[] : all.sublist(0, all.length - 1);
    // Tripwire (2026-08-30) — every account known to hit this branch so far
    // (upendraprasad19@gmail.com, amar@gmail.com) is a test/QA account with
    // no organic Phase-2+ user ever observed in this shape; see diagnose
    // b7f1c8. Pure observability
    // — does not change `recovered`, which is returned either way. Logged at
    // most ONCE per account per session (`_strictEmptyTripwireLogged`) — this
    // method is called from WeekSelector.build(), which rebuilds on every
    // scroll frame; without the guard a session in this state would post a
    // real network call per rebuild instead of once.
    if (!_strictEmptyTripwireLogged) {
      _strictEmptyTripwireLogged = true;
      unawaited(ErrorTelemetry.logEvent(
        'past_phase_blocks_strict_empty',
        message: 'currentPhase=$currentPhase recoveredBlocks=${recovered.length} '
            'phaseStartedAt=${UserRepository.instance.getPhaseStartedAtIso()}',
      ));
    }
    return recovered;
  }

  /// Pure bucketing behind [pastPhaseBlocks] (visible for testing — no Hive).
  ///
  /// F-B (2026-06-05): when ANY past row carries an explicit stamped `phase`
  /// (the plan generator stamps it), group by phase identity with carry-forward
  /// — an unstamped row inherits the nearest preceding stamped phase (leading
  /// unstamped rows take the first stamped phase, B-pass F-2). A single logical
  /// phase becomes ONE block even when its calendar span exceeds 28 days
  /// (gaps/overlaps) — fixing the 28-day-window over-count. Only when NO row is
  /// stamped (fully-legacy data — e.g. the founder's existing duplicate-week
  /// data) does it fall back to the proven 28-day calendar bucketing, which
  /// correctly collapses that duplicate-week residue into one block.
  @visibleForTesting
  static List<PastPhaseBlock> bucketPastRows(
      List<(DateTime, Map<String, dynamic>)> rows) {
    if (rows.isEmpty) return const [];
    final sorted = [...rows]..sort((a, b) => a.$1.compareTo(b.$1));

    // Phase-identity grouping (preferred) — used when ANY past row carries a
    // stamped int `phase`. Unstamped rows (e.g. a SwapService-written or legacy
    // row) INHERIT the phase of the nearest preceding stamped row (carry-forward;
    // leading unstamped rows take the first stamped phase). B-pass F-2: this
    // replaces an all-or-nothing `every` guard so a single unstamped row can't
    // silently collapse the whole dataset back to 28-day bucketing.
    int? firstStamped;
    for (final r in sorted) {
      final raw = r.$2['phase'];
      if (raw is int) {
        firstStamped = raw;
        break;
      }
    }
    if (firstStamped != null) {
      final byPhase = <int, List<Map<String, dynamic>>>{};
      final boundsByPhase = <int, (DateTime, DateTime)>{};
      int carry = firstStamped;
      for (final (date, map) in sorted) {
        final raw = map['phase'];
        final p = raw is int ? raw : carry;
        if (raw is int) carry = raw;
        (byPhase[p] ??= []).add(map);
        final b = boundsByPhase[p];
        // rows are date-ascending → first seen is min, last seen max.
        boundsByPhase[p] = b == null ? (date, date) : (b.$1, date);
      }
      final phases = byPhase.keys.toList()..sort();
      return phases
          .map((p) => PastPhaseBlock(
                startDate: boundsByPhase[p]!.$1,
                endDate: boundsByPhase[p]!.$2,
                rows: byPhase[p]!,
              ))
          .toList();
    }

    // Legacy fallback — 28-day calendar bucketing from the earliest row. Every plan begins on a Monday, so a workout on
    // the weekend before the first one (OI-769) does not begin the count: from there the phase would run into a second
    // window, and the reconciler would raise the phase for good. Restored rows carry no stamp and come here.
    final first = sorted.first.$1;
    final monday = DateTime(first.year, first.month, first.day + (8 - first.weekday) % 7);
    final hasMonday = sorted.any((r) => DateTime(r.$1.year, r.$1.month, r.$1.day) == monday);
    final earliest = hasMonday ? monday : first;
    final byBucket = <int, List<Map<String, dynamic>>>{};
    final boundsByBucket = <int, (DateTime, DateTime)>{};
    for (final (date, map) in sorted) {
      final idx = date.isBefore(earliest) ? 0 : date.difference(earliest).inDays ~/ 28;
      (byBucket[idx] ??= []).add(map);
      final bounds = boundsByBucket[idx];
      // rows are date-ascending → first seen is the min, last seen the max.
      boundsByBucket[idx] =
          bounds == null ? (date, date) : (bounds.$1, date);
    }
    final sortedIdxs = byBucket.keys.toList()..sort();
    return sortedIdxs
        .map((idx) => PastPhaseBlock(
              startDate: boundsByBucket[idx]!.$1,
              endDate: boundsByBucket[idx]!.$2,
              rows: byBucket[idx]!,
            ))
        .toList();
  }

  /// DISPLAY bucketing of past schedule rows (OI-348 B3/B7, diagnose 5c8e2a).
  ///
  /// [bucketPastRows] trusts every row's stamp and groups by stamp NUMBER, so a
  /// stamp that went stale (a REST row the L1 merge kept wholesale,
  /// `PlanIntegrityReconciler.mergeScheduleEntry`) pulls days out of their own
  /// window and blocks interleave by date. Here blocks follow the DATE sequence:
  /// 1. runs over the STAMPED rows only (an unstamped row never joins or breaks
  ///    a run);
  /// 2. a run of at most 2 rows that are all rest rows is noise (the only rows
  ///    the merge keeps with a stale stamp), unless every run is noise; noise
  ///    is dropped and runs that became adjacent with an equal stamp merge;
  /// 3. every row goes to the last segment whose first stamped date is on or
  ///    before its date (before every segment: the first), except an unstamped
  ///    or noise row that lies after the previous segment's last stamped date
  ///    and in the same Mon-Sun week as the next segment's first stamped date,
  ///    which joins that next segment.
  /// No stamp at all: the legacy fallback of [bucketPastRows]. DISPLAY ONLY:
  /// `PhaseProgressReconciler` keeps the strict [pastPhaseBlocks].
  @visibleForTesting
  static List<PastPhaseBlock> bucketPastRowsForDisplay(
      List<(DateTime, Map<String, dynamic>)> rows) {
    if (rows.isEmpty) return const [];
    final sorted = [...rows]..sort((a, b) => a.$1.compareTo(b.$1));
    final stamped = <int>[]; // indexes into [sorted]
    for (var i = 0; i < sorted.length; i++) {
      if (sorted[i].$2['phase'] is int) stamped.add(i);
    }
    if (stamped.isEmpty) return bucketPastRows(rows);

    // 1. Runs of equal stamp over the stamped rows.
    final runs = <List<int>>[];
    for (final i in stamped) {
      final p = sorted[i].$2['phase'] as int;
      if (runs.isNotEmpty && sorted[runs.last.first].$2['phase'] == p) {
        runs.last.add(i);
      } else {
        runs.add([i]);
      }
    }

    // 2. Noise: ≤ 2 rows, all rest rows. Kept when every run is noise.
    bool isRestRow(Map<String, dynamic> m) =>
        m['type'] == 'rest' || m['status'] == 'rest';
    bool isNoise(List<int> run) =>
        run.length <= 2 && run.every((i) => isRestRow(sorted[i].$2));
    final dropNoise = !runs.every(isNoise);
    final noiseRows = <int>{};
    final segments = <List<int>>[]; // stamped row indexes of each segment
    for (final run in runs) {
      if (dropNoise && isNoise(run)) {
        noiseRows.addAll(run);
        continue;
      }
      final p = sorted[run.first].$2['phase'];
      if (segments.isNotEmpty && sorted[segments.last.first].$2['phase'] == p) {
        segments.last.addAll(run);
      } else {
        segments.add([...run]);
      }
    }

    // 3. Assign every row by date.
    final firsts = [for (final s in segments) sorted[s.first].$1];
    final lasts = [for (final s in segments) sorted[s.last].$1];
    final segmentRows = <Set<int>>[for (final s in segments) s.toSet()];
    final members = <int>{for (final s in segments) ...s};
    final byBlock = List.generate(segments.length, (_) => <int>[]);
    for (var i = 0; i < sorted.length; i++) {
      final date = sorted[i].$1;
      var k = 0;
      for (var s = 0; s < firsts.length; s++) {
        if (!firsts[s].isAfter(date)) k = s;
      }
      if (members.contains(i)) {
        // A member of a non-noise run belongs to its own segment.
        k = segmentRows.indexWhere((set) => set.contains(i));
      } else if (k + 1 < firsts.length &&
          date.isAfter(lasts[k]) &&
          date.isBefore(firsts[k + 1]) &&
          _sameMonSunWeek(date, firsts[k + 1])) {
        k = k + 1;
      }
      byBlock[k].add(i);
    }
    return [
      for (final idx in byBlock)
        if (idx.isNotEmpty)
          PastPhaseBlock(
            startDate: sorted[idx.first].$1,
            endDate: sorted[idx.last].$1,
            rows: [for (final i in idx) sorted[i].$2],
          ),
    ];
  }

  static bool _sameMonSunWeek(DateTime a, DateTime b) {
    DateTime monday(DateTime d) {
      final day = DateTime.utc(d.year, d.month, d.day);
      return day.subtract(Duration(days: day.weekday - DateTime.monday));
    }

    return monday(a) == monday(b);
  }

  /// Kill switch for [bucketPastRowsForDisplay] and its readers (OI-348 B3).
  static const String kDisablePastPhaseDisplayRunsKey =
      'disable_past_phase_display_runs';

  /// False when `configBox['disable_past_phase_display_runs'] == true`; an
  /// unreadable box keeps the fix on.
  bool get pastPhaseDisplayRunsEnabled {
    try {
      return _hive.configBox.get(kDisablePastPhaseDisplayRunsKey) != true;
    } catch (_) {
      return true;
    }
  }

  /// The phase number that was active on [date].
  ///
  /// Returns `current_phase` when [date] is in (or after) the active plan
  /// window (no block walk), else the number of the Train chip that lists the
  /// date: [phaseForDateDisplay] over [pastPhaseBlocksForDisplay] (OI-348 B3,
  /// 5c8e2a; the switch off: the strict [pastPhaseBlocks] index, Obs 1). So a
  /// past receipt shows the phase the strip shows, never a hardcoded "PHASE 1".
  /// Null-safe: falls back to `current_phase` (or 1).
  int phaseForDate(DateTime date) {
    try {
      final progress = UserRepository.instance.getProgress();
      final currentPhase = (progress?['current_phase'] as int?) ?? 1;
      final planStart = getPlanStartDate();
      // In/after the window: no block walk at all (OI-348 B3).
      if (planStart == null || !date.isBefore(planStart)) return currentPhase;
      if (pastPhaseDisplayRunsEnabled) {
        final starts = pastPhaseBlocksForDisplay(currentPhase)
            .map((b) => b.startDate)
            .toList();
        return phaseForDateDisplay(currentPhase, planStart, date, starts);
      }
      final blockStarts = pastPhaseBlocks().map((b) => b.startDate).toList();
      return phaseForDatePure(currentPhase, planStart, date, blockStarts);
    } catch (e, st) {
      // Hive not ready (e.g. a pure unit test that didn't open userBox) →
      // display-only fallback, never crash the receipt. In prod the boxes ARE
      // open, so an exception here is a real (programming) error — record it
      // non-fatally so a silent wrong-phase regression stays observable
      // instead of always rendering "PHASE 1" (B-pass F-5).
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'phase_for_date_fallback'));
      return 1;
    }
  }

  /// Pure decision behind [phaseForDate] (visible for testing — no Hive).
  /// [blockStarts] are the `pastPhaseBlocks()` start dates, oldest-first.
  /// In/after the plan window → [currentPhase]; else the 1-based index of the
  /// last block whose start ≤ [date] (gaps resolve to the preceding phase;
  /// before all blocks → 1).
  @visibleForTesting
  static int phaseForDatePure(int currentPhase, DateTime? planStart,
      DateTime date, List<DateTime> blockStarts) {
    if (planStart == null || !date.isBefore(planStart)) return currentPhase;
    final d = DateTime(date.year, date.month, date.day);
    int phase = 1;
    for (var i = 0; i < blockStarts.length; i++) {
      final s = blockStarts[i];
      final sMid = DateTime(s.year, s.month, s.day);
      if (!d.isBefore(sMid)) {
        phase = i + 1;
      } else {
        break; // oldest-first → once a block starts after the date, stop
      }
    }
    return phase;
  }

  /// The chip number of the past block that holds [date] (OI-348 B3): the
  /// week strip shows the last `currentPhase - 1` display blocks numbered up to
  /// `currentPhase - 1` (`week_selector.dart` `pastPhaseGroups`); a date in a
  /// hidden older block, or before every block, reads 1. In/after the window:
  /// [currentPhase]. [blockStarts]: the display blocks' starts, oldest first.
  @visibleForTesting
  static int phaseForDateDisplay(int currentPhase, DateTime? planStart,
      DateTime date, List<DateTime> blockStarts) {
    if (planStart == null || !date.isBefore(planStart)) return currentPhase;
    final d = DateTime(date.year, date.month, date.day);
    var index = -1;
    for (var i = 0; i < blockStarts.length; i++) {
      final s = blockStarts[i];
      if (!d.isBefore(DateTime(s.year, s.month, s.day))) {
        index = i;
      } else {
        break;
      }
    }
    if (index < 0) return 1;
    final n = blockStarts.length;
    final showCount = (currentPhase - 1).clamp(0, n);
    final firstShown = n - showCount;
    if (index < firstShown) return 1;
    return currentPhase - showCount + (index - firstShown);
  }

  /// All dates in the current calendar week (Mon–Sun).
  List<Map<String, dynamic>> getCurrentCalendarWeek() {
    final today = nowWall(); // seam-aware (dev time-travel / year-sim)
    final monday = _normalizeToMonday(today);
    final days = <Map<String, dynamic>>[];

    for (int i = 0; i < 7; i++) {
      final date = monday.add(Duration(days: i));
      final schedule = getScheduleForDate(date);
      if (schedule != null) {
        days.add(schedule);
      } else {
        days.add({
          'date': _dateKey(date),
          'day_of_week': i,
          'type': 'none',
          'workout_name': '',
          'status': 'none',
        });
      }
    }
    return days;
  }

  /// Day pattern (which weekdays are workout days).
  List<int> getDayPattern(int daysPerWeek) => _getDayPattern(daysPerWeek);

  /// Normalise a date to Monday of its week.
  DateTime normalizeToMonday(DateTime date) => _normalizeToMonday(date);

  /// Computes the start date for a NEW phase.
  ///
  /// Bug 2026-05-22 (Theme H, obs 11) — graduation_screen + autoGenerateNext
  /// previously passed `DateTime.now()` directly into [generateAndSchedule],
  /// which normalizeToMonday-ed it to THIS week's Monday. For a user mid-
  /// Phase-1-Week-4 tapping unlock on Wed, that overwrote Phase 1 W4
  /// (Mon-Sun of current week) with a fresh Phase 2 W1 — visibly corrupting
  /// the completed-history view.
  ///
  /// Correct semantic: new phase starts the MONDAY AFTER the current phase
  /// ends. Reads `plan_end_date` (already stored by every [generateAndSchedule]
  /// call at line 104) and returns `(plan_end + 1 day)` Monday-normalized.
  /// Falls back to `max(today, today)` if `plan_end_date` is missing
  /// (defensive — every code path that calls this should have generated
  /// a phase first).
  ///
  /// The `max(today, currentPhaseEnd + 1)` guard handles the edge case
  /// where a user lets Phase 1 expire (e.g. inactivity) — start the new
  /// phase from THIS Monday, not retroactively from the historical end.
  ///
  /// Piece B (lapse gap policy, kill switch `disable_lapse_gap_policy`): with
  /// [gapStart] (the automatic advance) the new phase starts the day after the
  /// old one ended whenever that phase still contains today, so the days that
  /// passed show as missed; only a longer gap falls back to this Monday. The
  /// graduation unlock passes `gapStart: false` (an explicit tap is a fresh
  /// start), and so does the automatic advance OUT OF Phase 1 (the free phase:
  /// `autoGenerateNextPhaseIfNeeded` passes `gapStart: currentPhase > 1`). The
  /// rule is the pure [phaseStartAfterGap].
  DateTime nextPhaseStartDate({DateTime? now, bool gapStart = true}) {
    final today = now ?? nowWall(); // seam-aware (dev time-travel / year-sim)
    final endStr = MigratedKey.read<String>(_planEndKey);
    if (endStr != null) {
      final end = DateTime.tryParse(endStr);
      if (end != null) {
        return phaseStartAfterGap(
            planEnd: end, today: today, gapStart: gapStart);
      }
    }
    return _normalizeToMonday(today);
  }

  /// Coach `plan_status` inputs (Piece B), pure reads over `schedule_*`:
  /// `blankGapBeforePlan` = rowless days between the last row BEFORE
  /// `plan_start_date` and the plan start (0 = the phases are back to back or
  /// there is no earlier row); `missedInPhase` = past (before today) workout
  /// days of the current window that are not completed (rest, moved, dropped
  /// and pre-onboarding placeholders excluded, and a day whose workout can
  /// still be finished).
  ({int blankGapBeforePlan, int missedInPhase}) lapseFacts() {
    final start = getPlanStartDate();
    if (start == null) return (blankGapBeforePlan: 0, missedInPhase: 0);
    final startDay = DateTime(start.year, start.month, start.day);
    final startKey = _dateKey(startDay);
    String? lastBefore;
    for (final key in _hive.workoutBox.keys) {
      final k = key.toString();
      if (!k.startsWith('schedule_')) continue;
      final d = k.substring('schedule_'.length);
      if (d.compareTo(startKey) >= 0) continue;
      if (lastBefore == null || d.compareTo(lastBefore) > 0) lastBefore = d;
    }
    var gap = 0;
    if (lastBefore != null) {
      final last = DateTime.tryParse(lastBefore);
      if (last != null) {
        final g = startDay
            .difference(DateTime(last.year, last.month, last.day))
            .inDays;
        gap = g > 1 ? g - 1 : 0;
      }
    }
    final now = nowWall();
    final today = DateTime(now.year, now.month, now.day);
    final held = UnfinishedWorkoutStore.heldDay();
    var missed = 0;
    for (var d = startDay; d.isBefore(today); d = d.add(const Duration(days: 1))) {
      if (_dateKey(d) == held) continue;
      final raw = _hive.workoutBox.get('schedule_${_dateKey(d)}');
      if (raw is! Map) continue;
      final type = raw['type']?.toString();
      final status = raw['status']?.toString();
      if (type == 'rest' || type == 'off' || status == 'rest') continue;
      if (status == 'completed') continue;
      if (isInvisibleToStreak(status)) continue;
      if (raw['reason']?.toString() == 'pre_onboarding') continue;
      missed++;
    }
    return (blankGapBeforePlan: gap, missedInPhase: missed);
  }

  /// Whole blank days (no schedule row) between the end of the current plan
  /// window and [newStart]. 0 when there is no window or the new phase follows
  /// directly. Read BEFORE `generateAndSchedule` moves `plan_end_date`. The
  /// callers (the PRO advance and the graduation unlock) zero the freezes from
  /// it only AFTER `commitPhaseAdvance` succeeded, via [freezeResetGapDays].
  int blankGapDaysBefore(DateTime newStart) {
    final endStr = MigratedKey.read<String>(_planEndKey);
    final end = endStr == null ? null : DateTime.tryParse(endStr);
    if (end == null) return 0;
    return blankGapDays(planEnd: end, newStart: newStart);
  }

  /// Format date as YYYY-MM-DD.
  String dateKey(DateTime date) => _dateKey(date);

  // ── Helpers ─────────────────────────────────────────────────────

  /// The next session after today, as the week strip would draw it: planned, not moved away, not a rest day, and not on a
  /// sick day (one past the protected ones keeps its workout, but nobody is asked to train on it). Null when
  /// none stands in the coming two weeks.
  ({DateTime date, String name})? nextPlannedSession() {
    final today = istMidnight(nowWall());
    for (var i = 1; i <= 14; i++) {
      final date = DateTime(today.year, today.month, today.day + i);
      final row = getScheduleForDate(date);
      if (isSickRow(row)) continue;
      if (calendarDayStatusOf(row, isPast: false, isToday: false) != CalendarDayStatus.planned) continue;
      final name = row?['workout_name'];
      if (name is String && name.trim().isNotEmpty) return (date: date, name: name.trim());
    }
    return null;
  }

  /// The row of a day of the first week that lies before the user joined: neither a workout nor a miss.
  Map<String, dynamic> _joinedLaterRow(DateTime date, int phase) => {
        'date': _dateKey(date),
        'phase': phase,
        'week': 1,
        'day_of_week': date.weekday - 1,
        'type': 'rest',
        'workout_name': 'Joined later',
        'workout_focus': 'You joined AVYA mid-week',
        'exercises': <Map<String, dynamic>>[],
        'week_character': '',
        'status': 'rest',
        'reason': 'pre_onboarding',
        'completed_at': null,
        'is_swapped': false,
        'original_date': null,
      };

  /// Where the first plan of somebody who joins on [today] starts: this week's Monday while a training day is left in
  /// this week, else next Monday. A plan that began on a Monday they were not here for would skip its lightest week.
  static DateTime firstPlanStart(DateTime today, int daysPerWeek) {
    final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1));
    final trainingLeft = _dayPatternOf(daysPerWeek).any((d) => d >= today.weekday - 1);
    return trainingLeft ? monday : DateTime(monday.year, monday.month, monday.day + 7);
  }

  List<int> _getDayPattern(int daysPerWeek) => _dayPatternOf(daysPerWeek);

  static List<int> _dayPatternOf(int daysPerWeek) {
    switch (daysPerWeek) {
      case 3:
        return [0, 2, 4];
      case 4:
        return [0, 1, 3, 5];
      case 5:
        return [0, 1, 2, 4, 5];
      case 6:
        return [0, 1, 2, 3, 4, 5];
      default:
        return [0, 1, 3, 5];
    }
  }

  DateTime _normalizeToMonday(DateTime date) {
    final daysFromMonday = date.weekday - 1;
    return DateTime(date.year, date.month, date.day - daysFromMonday);
  }

  String _dateKey(DateTime date) => formatDateKey(date);
}
