// lib/core/services/workout_schedule_write_service.dart
//
// Tech-debt audit 2026-05-20 / A2 (final closure batch B5 D13-D17).
//
// Owns scheduled-workout mutations that aren't swap/template specific:
//   - markCompleted, markSkipped
//   - holdWeek (free-tier "Keep training Phase 1")
//
// Note: the canonical `upsertScheduled` writer lives on
// [WorkoutWriteService] (per APK Test #16.2). This service is the
// schedule-aware orchestrator that calls into WorkoutWriteService for
// each Hive mutation.
//
// closes-diagnose: 2026-05-22-a2-workout-schedule-4way-split-<6char>

// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'app_events_service.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'migrated_key.dart';
import 'singleton_lifecycle_registry.dart';
import 'sync_service.dart';
import 'sick_days/sick_days_service.dart';
import 'workout_schedule_read_service.dart';
import 'workout_write_service.dart';
import 'write_result.dart';
import '../utils/date_utils.dart';
import '../utils/ist_date.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart';

/// What [WorkoutScheduleWriteService.holdWeek] did (Unit 3D-b, OI-175; round 1
/// A-F4, round 2 A-F3). Only [written] committed a hold.
enum HoldWeekOutcome {
  /// The hold week was written, `plan_end` moved, the event logged, the plan pushed.
  written,

  /// A covered hold is already dated this week or later (the double tap): no write.
  alreadyHolding,

  /// Another `holdWeek` call is running (the mutex): no write.
  inFlight,

  /// No `plan_start` / `plan_end`: no write.
  noPlan,

  /// A row write did not succeed: the loop stopped and `plan_end` did not move.
  failed,
}

/// Schedule-write orchestrator portion of the former WorkoutScheduleService.
class WorkoutScheduleWriteService {
  WorkoutScheduleWriteService._() {
    _registerLifecycle();
  }
  static final WorkoutScheduleWriteService _instance =
      WorkoutScheduleWriteService._();

  /// Prefer `ref.read(workoutScheduleWriteServiceProvider)`.
  @Deprecated(
      'Use ref.read(workoutScheduleWriteServiceProvider) — singleton path will be removed after full migration')
  static WorkoutScheduleWriteService get instance => _instance;

  final HiveService _hive = HiveService.instance;

  void _registerLifecycle() {
    SingletonLifecycleRegistry.register(
        'WorkoutScheduleWriteService', _onUserChanged);
  }

  void _onUserChanged() {
    // No in-memory caches.
  }

  static const String _schedulePrefix = 'schedule_';
  static const String _planEndKey = 'plan_end_date';

  // ── Completion ──────────────────────────────────────────────────

  /// Mark a workout day as completed.
  Future<void> markCompleted(DateTime date, {int durationSeconds = 0}) async {
    final key = '$_schedulePrefix${formatDateKey(date)}';
    final data = _hive.workoutBox.get(key);
    if (data == null) return;

    final map = Map<String, dynamic>.from(data as Map);
    final completionTime = DateTime.now().toLocal();
    map['status'] = 'completed';
    map['completed_at'] = completionTime.toIso8601String();
    map['duration_seconds'] = durationSeconds;
    await WorkoutWriteService.instance.upsertScheduled(
      date: date,
      entry: map,
      source: WriteSource.schedSwap,
    );
  }

  /// Mark a workout day as skipped.
  Future<void> markSkipped(DateTime date) async {
    final key = '$_schedulePrefix${formatDateKey(date)}';
    final data = _hive.workoutBox.get(key);
    if (data == null) return;

    final map = Map<String, dynamic>.from(data as Map);
    map['status'] = 'skipped';
    await WorkoutWriteService.instance.upsertScheduled(
      date: date,
      entry: map,
      source: WriteSource.schedSwap,
    );
  }

  // ── Free-tier "Hold the Line" (holdWeek; Unit 3D-b deleted redoWeek4, d57) ──

  /// Re-entrancy guard mirroring `pro_phase_advance._advanceInFlight`. NOTE: it
  /// does NOT cover holdWeek-vs-PRO-advance (that path guards a SEPARATE bool) —
  /// safe by tier-exclusivity: advance is PRO-only, the hold triggers are
  /// free-tier surfaces.
  static bool _holdInFlight = false;

  /// Materialize a fresh training week that CONTAINS today (backdated to THIS
  /// week's Monday), sourced from the phase's canonical **Peak** week — or the
  /// **deload** week every 4th hold — at FLAT loads (a verbatim copy, no decay:
  /// free maintains, PRO progresses). Extends `plan_end` so the phase is no
  /// longer expired, and durably pushes the fresh `plan_json` so the hold
  /// survives a reinstall.
  ///
  /// Unit 3D-b (OI-175, d57): the ONLY free-tier repeat write; `redoWeek4` and
  /// the `enable_hold_weeks` flag are deleted. Design contract: plan
  /// `docs/plans/2026-11-16-generator-step3d-hold-weeks.md` section 2.1 (and the
  /// July record `docs/plan-reviews/hold-mechanic.md`).
  ///
  /// Returns a [HoldWeekOutcome]; only [HoldWeekOutcome.written] committed a
  /// hold, logged `hold_week_started` and pushed the plan.
  Future<HoldWeekOutcome> holdWeek() async {
    if (_holdInFlight) return HoldWeekOutcome.inFlight; // check+set, no await between (mutex)
    _holdInFlight = true;
    HoldWeekOutcome outcome;
    try {
      outcome = await _holdWeekLocked();
    } finally {
      _holdInFlight = false;
    }
    if (outcome != HoldWeekOutcome.written) return outcome;

    // Durability (AFTER releasing the mutex — H4 idempotency covers a
    // concurrent-after-release call): the coalesced `syncWorkoutData` fan-out
    // does NOT push `plan_json`, so without this the extended plan_end +
    // exercise-rich hold rows + hold_ordinal wouldn't reach cloud until the
    // next weeklyFullSync (≤24h) — a hold→reinstall-before-launch would
    // collapse. `pushWorkoutPlanForSyncDomain` -> `_syncWorkoutPlan` is
    // self-catching (offline → no-op, retried next full sync); the extra
    // try/catch guards the `_ensureSessionOpen` await OUTSIDE that catch so a
    // push hiccup can never surface a locally-committed hold as a failure.
    // Reached ONLY on [HoldWeekOutcome.written]: every other outcome returns
    // above, and a throw exits via the `finally` without reaching here.
    try {
      await SyncService.instance.pushWorkoutPlanForSyncDomain();
    } catch (e, st) {
      // Committed locally (offline-first); cloud catches up on next full sync.
      // Telemetry pair — `_ensureSessionOpen` sits OUTSIDE `_syncWorkoutPlan`'s
      // own catch, so record here too (B-pass P2, observability-first §4.10).
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'hold_week_durability_push'));
    }
    return HoldWeekOutcome.written;
  }

  /// The body of [holdWeek], run inside its mutex. Returns the outcome; the
  /// durability push stays in [holdWeek], after the mutex (ONE push, only on
  /// [HoldWeekOutcome.written]).
  Future<HoldWeekOutcome> _holdWeekLocked() async {
    final readSvc = WorkoutScheduleReadService.instance;
    final planStart = readSvc.getPlanStartDate();
    final planEnd = readSvc.getPlanEndDate();
    if (planStart == null || planEnd == null) return HoldWeekOutcome.noPlan;

    final thisMonday = readSvc.normalizeToMonday(nowWall());
    // Defect A, the double tap (Unit 3D-b, round 1 A-F1 / A-F2): a COVERED hold
    // dated this week or later means a hold is already in place (before expiry
    // from the graduation screen the first tap wrote next week's hold). No
    // write, no event, no push. Covered = inside plan_start..plan_end, so a
    // crash-partial hold (plan_end not moved) does not count and a retry runs.
    final latestHold = readSvc.latestCoveredHoldDate();
    if (latestHold != null && !latestHold.isBefore(thisMonday)) {
      return HoldWeekOutcome.alreadyHolding;
    }

    // "Backdate to Monday always": the hold occupies THIS week (Mon-Sun),
    // using the SAME raw-weekday normalizer `plan_start` was set with (NOT
    // `mondayOfIst`) so `(rollStart - plan_start)` stays a whole number of
    // weeks. `nowWall()` is seam-aware (dev time-travel / year-sim).
    var start = thisMonday;
    // Never overwrite the live phase window: before expiry (the graduation
    // screen's tap) the hold starts the Monday after plan_end. plan_end is a
    // Sunday by construction, so (plan_end + 1) normalizes to the next Monday.
    if (!start.isAfter(planEnd)) {
      start = readSvc.normalizeToMonday(planEnd.add(const Duration(days: 1)));
    }
    final rollStart = start;

    // Orphans of an earlier crash-partial hold (rows written, plan_end never
    // moved) dated in the gap after plan_end and before this hold's Monday
    // (found while building Unit 3D-b: once this hold moves plan_end past
    // them they would become COVERED and join this hold's dates). A
    // non-completed orphan is deleted, as sweepNonCompletedRowsPastPlanEnd
    // deletes any non-completed row past plan_end; a completed one is the
    // user's training and stays, without the hold stamps.
    final orphansOk = await _clearOrphanHoldRows(after: planEnd, before: rollStart);
    if (!orphansOk) return HoldWeekOutcome.failed;

    // Ordinal N = (max COVERED hold_ordinal among rows dated < rollStart) + 1,
    // else 1. Excluding rows AT rollStart makes a crash-partial retry in the
    // same week idempotent; "covered" keeps a crash-partial week's orphan rows
    // (retried a week later) and an earlier phase's holds out (round 2 A-F1).
    final n = _nextHoldOrdinal(rollStart);

    // Every 4th hold sources the deload week (plan_start + 21..27); else the
    // Peak week (plan_start + 14..20). NEVER plan_end-derived (the deleted
    // redoWeek4 copied the trailing deload week every time).
    final deload = n % 4 == 0;
    final sourceWeekStart = planStart.add(Duration(days: deload ? 21 : 14));

    // AS5b-2: the days the user chose, when the source week has as many
    // sessions; else null, and the week is copied day for day.
    final layout = _layoutOnChosenDays(sourceWeekStart);

    // Every target this call touches, with the row it held before (null = no
    // row), so a failed write can put the week back (B-pass seat A F2).
    final touched = <(DateTime, Map<String, dynamic>?)>[];

    for (int offset = 0; offset < 7; offset++) {
      final sourceDate =
          sourceWeekStart.add(Duration(days: layout?[offset] ?? offset));
      final targetDate = rollStart.add(Duration(days: offset));
      final targetKey = '$_schedulePrefix${formatDateKey(targetDate)}';

      // A completed day on a target date (round 1 A-F3 .. round 3 A-F4): the
      // user trained there after expiry (a template day, a coach log). Keep its
      // content, status, completed_at and keys; add only the three hold stamps
      // so the hold week stays 7 contiguous hold days. Every other target (no
      // row, planned, rest, a scheduled template day) takes the source copy.
      // The write re-stamps the row's write source / updated_at_ms as every
      // upsertScheduled does.
      final existing = _hive.workoutBox.get(targetKey);
      final Map<String, dynamic> entry;
      if (existing is Map && existing['status'] == 'completed') {
        entry = Map<String, dynamic>.from(existing);
      } else {
        final sourceKey = '$_schedulePrefix${formatDateKey(sourceDate)}';
        final stored = _hive.workoutBox.get(sourceKey);
        if (stored is! Map) continue;
        final raw = SickDaysService.instance
            .asPlanned(Map<String, dynamic>.from(stored));
        entry = _movedAway(raw)
            ? _restRowFor(raw)
            : (Map<String, dynamic>.from(raw)
              ..removeWhere((k, _) => _rescheduleStamps.contains(k)));
        entry['date'] = formatDateKey(targetDate);
        if (layout != null) entry['day_of_week'] = offset;
        entry['status'] = entry['type'] == 'rest' ? 'rest' : 'planned';
        entry['completed_at'] = null;
        entry['is_swapped'] = false;
        entry['original_date'] = null;
        // 'phase' is deliberately NOT re-stamped — the verbatim copy already
        // carries the source week's phase (= current); an explicit stamp would
        // trip legacy `bucketPastRows` carry-forward and collapse a legacy
        // multi-phase user's real history (free-tier-hold-findings P1).
      }
      // The push maps cloud `week_number` <- entry['week'] (sync_workout.dart),
      // so stamp 'week' (NOT 'week_number') — else the copied Peak 'week':3
      // would push 3. Schema-safe (>4, nullable int, no CHECK). Read by the
      // server's hold rule (_shared/hold_week.ts, Unit 3D-a).
      entry['week'] = 4 + n;
      // Hive-map + plan_json ONLY (no cloud column — kept out of the push
      // field-set so it can't 400). Drives the deload cadence + the H-chip.
      entry['is_hold'] = true;
      entry['hold_ordinal'] = n;

      touched.add((
        targetDate,
        existing is Map ? Map<String, dynamic>.from(existing) : null,
      ));
      final result = await _upsertHoldRow(targetDate, entry);
      // A failed row write stops the hold (round 1 A-F4): plan_end does not
      // move and a retry writes the whole week again. The rows already
      // written are put back first (B-pass seat A F2): uncovered is not
      // enough, because raw `is_hold` readers (completedWeekNumbers,
      // _withoutHoldRows, weekModeForRow, rowIsHold on Home's card) do not
      // apply the covered rule, and a completed day must not stay stamped.
      if (!result.success) {
        await _rollBackHoldRows(touched);
        return HoldWeekOutcome.failed;
      }
    }

    final newEnd = rollStart.add(const Duration(days: 6));
    await MigratedKey.write(_planEndKey, newEnd.toIso8601String());

    // FOB-5 (OI-60): holds were UNOBSERVABLE. The five phase_1_day_29_*
    // events have zero consumers repo-wide, so holds-taken / hold->convert /
    // hold->churn were all unmeasurable — and the free-tier retention thesis
    // rests on this mechanic.
    //
    // Its consumer is REAL, not aspirational: migration 120 adds
    // holds_started_today / holds_started_7d / holders_total to
    // founder_metrics_engagement(), and admin-dashboard-data/index.ts:255
    // spreads that row wholesale, so these reach the founder dashboard with
    // NO Edge Function redeploy. An event with no consumer is what FOB-5
    // filed in the first place.
    //
    // Placed HERE, at the last statement of the successful path, rather than
    // after the durability push in [holdWeek]: every earlier exit (every
    // non-`written` outcome, any throw) skips it, so the event cannot claim a hold that was
    // not materialized. A later push failure does not falsify it either —
    // the hold IS committed locally (offline-first) at this point.
    //
    // Fire-and-forget by construction: AppEventsService.log never awaits and
    // drops a failed insert, so telemetry adds no await inside the mutex.
    //
    // The try/catch is NOT redundant belt-and-braces. `log` not throwing is a
    // property of a DIFFERENT file (app_events_service.dart) that nothing
    // pins, and this call runs inside the mutex — a sync throw here would
    // propagate out of holdWeek AFTER the
    // hold is committed to Hive, skipping the durability push and
    // surfacing a materialized hold to the caller as a failure. Three lines
    // make that impossible locally instead of assuming it remotely.
    try {
      AppEventsService.instance.log('hold_week_started', metadata: {
        'ordinal': n,
      });
    } catch (_) {
      // Telemetry must never be able to fail a committed hold.
    }
    return HoldWeekOutcome.written;
  }

  /// A day whose session the coach moved to another day of its week (OI-734).
  /// The row keeps its `type` and exercises, and the session stands on the
  /// other day too, so a copy of both would hold it twice. `moved_to` is not
  /// read: a later move or day swap can have taken the session further.
  static bool _movedAway(Map row) => row['status'] == 'moved';

  /// What the coach's reschedule wrote about the source week's own days.
  static const _rescheduleStamps = {
    'moved_to',
    'moved_via',
    'moved_at',
    'rescheduled_via',
    'rescheduled_at',
    'dropped_via',
    'dropped_at',
  };

  /// The rest day in place of [movedAway], in the shape the plan writer gives one
  /// (`WorkoutScheduleReadService`); date, status and hold stamps: [_holdWeekLocked].
  static Map<String, dynamic> _restRowFor(Map movedAway) => {
        'phase': movedAway['phase'],
        'day_of_week': movedAway['day_of_week'],
        'type': 'rest',
        'workout_name': 'Rest Day',
        'workout_focus': 'Recovery & mobility',
        'exercises': <Map<String, dynamic>>[],
        'week_character': movedAway['week_character'],
      };

  /// Which day of the source week each day of the hold takes, or null (day for
  /// day): no chosen days for the profile's days per week, a source row
  /// missing, or a source week with another number of sessions.
  List<int>? _layoutOnChosenDays(DateTime sourceWeekStart) {
    final isSession = <bool>[];
    for (var i = 0; i < 7; i++) {
      final row = _hive.workoutBox.get('$_schedulePrefix'
          '${formatDateKey(sourceWeekStart.add(Duration(days: i)))}');
      if (row is! Map) return null;
      final planned =
          SickDaysService.instance.asPlanned(Map<String, dynamic>.from(row));
      isSession.add(planned['type'] != 'rest' && !_movedAway(planned));
    }
    final profile = _hive.userBox.get('profile');
    final perWeek = profile is Map ? profile['days_per_week'] : null;
    return layoutOn(chosenTrainingDays(perWeek is num ? perWeek.toInt() : 4),
        isSession: isSession);
  }

  /// Deletes (non-completed) or un-stamps (completed) every `is_hold` row dated
  /// strictly after [after]'s date and strictly before [before]. Returns false
  /// when an un-stamp write fails (the hold then stops as [HoldWeekOutcome.failed]).
  Future<bool> _clearOrphanHoldRows({
    required DateTime after,
    required DateTime before,
  }) async {
    final afterDay = DateTime(after.year, after.month, after.day);
    final beforeDay = DateTime(before.year, before.month, before.day);
    final box = _hive.workoutBox;
    final orphans = <String>[];
    for (final key in box.keys) {
      if (key is! String || !key.startsWith(_schedulePrefix)) continue;
      final d = DateTime.tryParse(key.substring(_schedulePrefix.length));
      if (d == null) continue;
      final day = DateTime(d.year, d.month, d.day);
      if (!day.isAfter(afterDay) || !day.isBefore(beforeDay)) continue;
      final v = box.get(key);
      if (v is Map && v['is_hold'] == true) orphans.add(key);
    }
    for (final key in orphans) {
      final v = box.get(key);
      if (v is! Map) continue;
      if (v['status'] == 'completed') {
        final kept = Map<String, dynamic>.from(v)
          ..remove('is_hold')
          ..remove('hold_ordinal');
        final d = DateTime.parse(key.substring(_schedulePrefix.length));
        final result = await _upsertHoldRow(d, kept);
        if (!result.success) return false;
      } else {
        await box.delete(key);
      }
    }
    return true;
  }

  /// Puts every target of a failed hold back as it was, newest first: a prior
  /// row is rewritten through the same write path (its push corrects the cloud
  /// copy), a date that had no row is deleted locally. Best effort: a restore
  /// that fails is reported and left; the next hold's orphan clean-up or a
  /// same-week retry covers it. A local delete never reaches the cloud
  /// `scheduled_workouts` row (upsert-only push), the OI-174 class.
  Future<void> _rollBackHoldRows(
      List<(DateTime, Map<String, dynamic>?)> touched) async {
    final box = _hive.workoutBox;
    for (final (date, prior) in touched.reversed) {
      try {
        if (prior == null) {
          await box.delete('$_schedulePrefix${formatDateKey(date)}');
          continue;
        }
        final result = await _upsertHoldRow(date, prior);
        if (!result.success) {
          unawaited(ErrorTelemetry.recordNonFatal(
              StateError('hold rollback write failed: ${result.errorMessage}'),
              StackTrace.current,
              reason: 'hold_week_rollback'));
        }
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'hold_week_rollback'));
      }
    }
  }

  /// Test seam (Unit 3D-b): replaces the hold's row write so a test can fail
  /// one row. Null in production. Tests reset it in `tearDown`.
  @visibleForTesting
  static Future<WriteResult> Function(DateTime date, Map<String, dynamic> entry)?
      debugHoldRowWrite;

  Future<WriteResult> _upsertHoldRow(DateTime date, Map<String, dynamic> entry) {
    final override = debugHoldRowWrite;
    if (override != null) return override(date, entry);
    return WorkoutWriteService.instance.upsertScheduled(
      date: date,
      entry: entry,
      source: WriteSource.schedSwap,
    );
  }

  /// Next hold ordinal: `max(hold_ordinal among COVERED rows dated <
  /// [rollStart]) + 1`, else 1. One rule with every hold reader
  /// ([WorkoutScheduleReadService.maxCoveredHoldOrdinalBefore]).
  int _nextHoldOrdinal(DateTime rollStart) =>
      WorkoutScheduleReadService.instance.maxCoveredHoldOrdinalBefore(rollStart) + 1;
}
