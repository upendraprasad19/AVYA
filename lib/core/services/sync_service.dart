import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, FunctionResponse, PostgrestBuilder, PostgrestException, PostgrestFilterBuilder, PostgrestList;
import 'package:uuid/uuid.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/utils/exercise_volume.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/delayed_push.dart';
import 'package:icanbefitter/core/services/request_gate.dart';
import 'package:icanbefitter/core/services/launch_reload.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_event_kinds.dart';
import 'package:icanbefitter/core/services/completed_title_healer.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show
        CustomFoodBaselineEntry,
        customFoodEditStamp,
        isUuidShape,
        kCustomFoodKeyPrefix,
        kCustomFoodValueKeys,
        shownCustomFoodId,
        storedUuidOf;
import 'package:icanbefitter/core/services/custom_exercise_rules.dart'
    show
        kCustomExerciseDefaultType,
        kCustomExerciseKeyPrefix,
        shownCustomExerciseId;
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart'
    show entryUnknownOf, withEntryUnknown;
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/coach_card_outcome_outbox.dart';
import 'package:icanbefitter/core/services/coach_chat_clear.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/paginate_all.dart';
import 'package:icanbefitter/core/services/plan_integrity_reconciler.dart';
import 'package:icanbefitter/core/services/plan_window_reanchor.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/streak_settle.dart';
import 'package:icanbefitter/core/services/result.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/sync_coalescer.dart';
import 'package:icanbefitter/core/services/template_service.dart';
import 'package:icanbefitter/core/services/sync_domain.dart';
import 'package:icanbefitter/core/services/sync_domains/coach_sync_domain.dart';
import 'package:icanbefitter/core/services/sync_domains/community_sync_domain.dart';
import 'package:icanbefitter/core/services/sync_domains/health_sync_domain.dart';
import 'package:icanbefitter/core/services/sync_domains/nutrition_sync_domain.dart';
import 'package:icanbefitter/core/services/sync_domains/profile_sync_domain.dart';
import 'package:icanbefitter/core/services/sync_domains/restore_completeness_sync_domain.dart';
import 'package:icanbefitter/core/services/sync_domains/streaks_sync_domain.dart';
import 'package:icanbefitter/core/services/sync_domains/workouts_sync_domain.dart';
import 'package:icanbefitter/core/services/sync/schedule_completion_time.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync/own_logs_back_marks.dart';
import 'package:icanbefitter/core/services/sync/sched_unpushed_swaps.dart';
import 'package:icanbefitter/core/services/sync/template_exercise_rows.dart';
import 'package:icanbefitter/core/services/target_history_service.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_engine.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_remote.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_section.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_rules.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_tracker.dart';
import 'package:icanbefitter/core/services/sync/exlog_restore_rules.dart';
import 'package:icanbefitter/core/services/sync/first_sweep_decision.dart';
import 'package:icanbefitter/core/services/sync/restore_readiness_prefetch.dart';
import 'package:icanbefitter/core/services/sync/measurement_push_rules.dart';
import 'package:icanbefitter/core/services/sync/telemetry_resend_queue.dart';
import 'package:icanbefitter/core/services/sync_error.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/pending_custom_exercise_deletes.dart';
import 'package:icanbefitter/core/services/pending_custom_food_deletes.dart';
import 'package:icanbefitter/core/services/pending_exlog_deletes.dart';
import 'package:icanbefitter/core/services/pending_template_deletes.dart';
import 'package:icanbefitter/core/services/sync_queue.dart';
import 'package:icanbefitter/core/services/backend_probe.dart';
import 'package:icanbefitter/core/services/serial_slot.dart';
import 'package:icanbefitter/core/services/sync_retry_controller.dart';
import 'package:icanbefitter/core/services/restore_telemetry_policy.dart';
import 'package:icanbefitter/core/services/template_identity.dart';
import 'package:icanbefitter/core/services/template_identity_migrator.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/notification_prefs_repository.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/nutrition/services/diet_supplements_flags.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';
import 'package:icanbefitter/core/utils/diet_supplements_rule.dart';
import 'package:icanbefitter/core/utils/pg_text.dart';
import 'package:icanbefitter/core/services/unit_pref_flags.dart';
import 'package:icanbefitter/core/utils/unit_prefs_rule.dart';
import 'package:icanbefitter/features/ai_coach/models/coach_memory.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/core/services/legacy_goal_healer.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart'
    show planWindowPinnedByAdvance;

part 'sync/sync_coach.dart';
part 'sync/sync_community.dart';
part 'sync/sync_health.dart';
part 'sync/sync_nutrition.dart';
part 'sync/sync_profile.dart';
part 'sync/sync_proposals.dart';
part 'sync/sync_restore_completeness.dart';
part 'sync/sync_restore_failure_collector.dart';
part 'sync/sync_resilience.dart';
part 'sync/sync_sched_weeks.dart';
part 'sync/sync_workout.dart';

/// Result of a [SyncService.restoreFromCloudForUser] call.
class RestoreResult {
  final bool succeeded;
  final bool cancelled;
  final Object? error;

  /// The critical steps (`kStreakCriticalRestoreOpTypes`) that reported a
  /// failure. Not empty only for [RestoreResult.partial].
  final Set<String> failedOps;

  RestoreResult.success()
      : succeeded = true,
        cancelled = false,
        error = null,
        failedOps = const {};

  /// The run reached its end, but [ops] failed: NOT a success. What the other
  /// steps brought has landed.
  RestoreResult.partial(Set<String> ops)
      : succeeded = false,
        cancelled = false,
        error = null,
        failedOps = Set.unmodifiable(ops);

  RestoreResult.cancelled()
      : succeeded = false,
        cancelled = true,
        error = null,
        failedOps = const {};

  RestoreResult.failed(this.error)
      : succeeded = false,
        cancelled = false,
        failedOps = const {};

  /// The run reached its end, with or without failed steps: the background heal
  /// runs, as it always did for both.
  bool get reachedEnd => succeeded || failedOps.isNotEmpty;

  RestoreOutcome get outcome => succeeded
      ? RestoreOutcome.success
      : cancelled
          ? RestoreOutcome.cancelled
          : failedOps.isNotEmpty
              ? RestoreOutcome.partial
              : RestoreOutcome.failed;
}

/// Handles background data sync between Hive (local) and Supabase (cloud).
///
/// Schedule:
///   - Immediately: custom foods/exercises (community contribution)
///   - Daily 11 PM IST: user_daily_snapshot for AI context
///   - Weekly (app launch if >7 days): full sync of all logs
///   - On restore (new device): pull full history from Supabase
/// APK Test #15.1 / Bug A — defensive int coercion for Hive map fields
/// whose cloud-side representation may be int, num, or String.
///
/// `_restoreWorkoutTemplates` historically stringified `prescribed_sets`
/// into the local Hive shape; home_screen + day_detail_sheet read it as
/// `int?` and crashed. Coerce at the writer instead of patching every
/// reader. Accepts int, num, String (parseable), or null → fallback.
///
/// closes-diagnose: 2026-05-12-schedule-int-coercion-a2f9e1
int _coerceInt(dynamic value, {required int fallback}) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  return fallback;
}

/// C3 single-call restore (`restore-user-snapshot` EF) — sentinel for the
/// optional `preFetched` param on every gated `_restoreX` helper. When the
/// caller leaves the param at this sentinel the helper runs its existing
/// network query verbatim (the legacy / fallback / kill-switch path). When the
/// single-call orchestrator injects a bundle value INSTEAD (even an injected
/// `null` or `[]` — a legitimately-empty table), the network query is skipped
/// and the existing apply/parse/merge loop runs against the injected rows.
///
/// Distinguishing "not injected" from "injected null" requires a sentinel
/// (a plain `null` default cannot tell `coach_memory: null` in the bundle from
/// "caller wants a network fetch"). See plan `restore-single-call-c3.md` §4.
const Object _kNoInject = Object();

class SyncService {
  /// OI-530 Landing B: a `schedule_<date>` key whose date does not round-trip
  /// is skipped by the week push and reported ONCE per app session.
  static bool _schedWeekInvalidKeysReported = false;

  /// §4.6 kill-switch for the OI-150 profile derived-target recompute on
  /// restore. Set `true` in `configBox` for verbatim pre-fix behaviour.
  @visibleForTesting
  static const String kDisableProfileTargetRecomputeKey =
      'disable_profile_target_recompute';

  SyncService._() {
    _registerLifecycle();
    // OI-559: listen from the start, so the last signed-in user is known when a
    // failure arrives after sign-out.
    _resendQueue.attach(HiveUserSession.currentOwnerListenable);
    // H1a (Unit H, 2026-06-27) — flush owed trailing sync passes when the app
    // backgrounds (best-effort; the next login's full sweep is the backstop).
    _hive.onAppPaused = flushPendingSyncs;
    _hive.onAppHidden = flushWaiting;
    // OI-348 Landing 1a-ii (§4.9): meals from other devices on resume.
    _hive.onAppResumed = _onAppResumed;
  }
  static final SyncService _instance = SyncService._();

  /// DEBUG/SIM ONLY — when true, the heavy fire-and-forget [pushSnapshot]
  /// short-circuits. The year-simulation harness sets this during a bulk
  /// historical backfill (where every WriteService write would otherwise
  /// queue a full snapshot rebuild + cloud write, saturating the single web
  /// isolate) and fires ONE [pushSnapshot] at the end. Always false in normal
  /// operation; never set from production code paths.
  static bool pausedForSimulation = false;

  /// Tech-debt audit 2026-05-20 / A7 (B5 D9-D10) — prefer
  /// `ref.read(syncServiceProvider)` over `.instance`. The singleton
  /// path is preserved for non-Riverpod contexts (main.dart bootstrap,
  /// migrators); the Provider exposes the same instance with
  /// `ref.listen(authUserIdTokenProvider, …)` wiring so the
  /// SingletonLifecycleRegistry reset fires through Riverpod's
  /// lifecycle. A6 (commit d230301) wired SyncDomain wrappers; the
  /// provider simply exposes this singleton — internals unchanged.
  @Deprecated(
      'Use ref.read(syncServiceProvider) — singleton path will be removed after full migration')
  static SyncService get instance => _instance;

  /// Tech-debt audit 2026-05-20 / A7 — register cross-account reset
  /// hook so the singleton's in-memory state (queue init flag,
  /// restore-cancelled flag, health-sync completer,
  /// restore-progress label) is dropped when [HiveUserSession] flips
  /// to a new user. Public API unchanged — callers do not move.
  void _registerLifecycle() {
    SingletonLifecycleRegistry.register('SyncService', _onUserChanged);
    // closes-diagnose e5b2a9 — bind the retry controller. The sweep is
    // `weeklyFullSync`: every domain through SyncSkipIndex, so it re-sends only
    // rows still unsent (plus ~6 unconditional requests, D2).
    SyncRetryController.instance.bind(
      probe: probeBackendReachable,
      sweep: () => RequestGate.background(weeklyFullSync),
    );
  }

  /// A7 — invoked from [SingletonLifecycleRegistry.notifyUserChanged].
  /// Resets in-memory state that would otherwise leak across a user
  /// swap. Hive-backed timestamps (`last_snapshot_sync` etc.) live in
  /// `syncBox` (shared) so they are intentionally NOT reset here —
  /// the namespacing already scopes them by ownership at read time.
  void _onUserChanged() {
    // diagnose b4e7a1 — "the restore for THIS account settled" does not carry
    // across an account swap. FIRST statement on purpose (B-pass F3): this is the
    // only line here that gates a PERMANENT write (the streak decay persist), and
    // every step below can throw; a throw must not leave account A's marker open
    // for an A -> B -> A return. (`restoreCompletedTick` never reset — that was
    // the 2026-09-17 spurious debit.)
    _restoreSettledUserId = null;
    _restoreEndedUserId = null;
    _lastRestoreWithheldReason = null;
    // A reload of another account may no longer report.
    RestoreHealth.instance.ownerChanged(HiveUserSession.currentOwnerFullId,
        liveUid: _liveUserId);
    launchReload.accountChanged(_liveUserId);
    // Step 4b (OI-577): per-account custom-food state; up here so nothing
    // below can throw first (the slot reset only clears the tail).
    PendingCustomFoodDeletes.resetForUser();
    PendingCustomExerciseDeletes.resetForUser();
    _customItemsSlot.reset();
    // OI-538 4e-i-b1: the exercise-log push tracker is per user. Up here with
    // the b4e7a1 marker for the same reason: nothing below may throw first and
    // leave the previous user's tracker (its debt, its contested keys) live.
    ExlogPushState.replaceTracker();
    // OI-503: the previous account's live coach sends are not this account's.
    CoachInteractionRepository.clearInFlight();
    // OI-532: the in-memory swap dates belong to the previous account's box.
    SchedUnpushedSwaps.resetForUser();
    // OI-674: retry timers, the `disabled` answer and the outcome memory are
    // the previous account's.
    StreakSettle.instance.resetForUser();

    // Complete any in-flight health-sync waiter so callers awaiting
    // the previous user's pass do not hang on the new user's session.
    final completer = _healthSyncCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    _healthSyncCompleter = null;

    // Reset restore-progress label to the cold-start default so the
    // next RestoringScreen mount does not flash stale copy from the
    // previous user's restore.
    restoreProgressLabel.value = 'Pulling your dispatch.';

    // Clear the inflight-cancellation flag. The previous user's
    // restore loop has already short-circuited; a fresh restore for
    // the new user must start from `false`.
    _restoreCancelled = false;

    // Scale phase 2b: a waiting push belongs to the previous user.
    cancelDelayedPushes();
    // H1a — drop any owed trailing sync pass for the previous user so a
    // coalesced burst never lands under the new owner's session.
    _workoutCoalescer = SyncCoalescer();
    _nutritionCoalescer = SyncCoalescer();
    // H1b Part B1 (B-fix-1, GATING) — reset the snapshot coalescer too. An owed
    // trailing pushSnapshot under the NEW owner would mirror the PREVIOUS user's
    // coach_memory into the new owner's coachBox (auth_hive_owner_agreement
    // cross-account leak — strictly worse than the cost problem).
    _snapshotCoalescer = SyncCoalescer();
    // closes-diagnose e5b2a9 — a pending retry / paused flag / queued sweep
    // belongs to the PREVIOUS owner.
    SyncRetryController.instance.reset();
    _weeklyFullSyncSlot.reset();
    // OI-348 Landing 1a-ii (§4.7): the nutrition section belongs to the
    // previous owner — new ticket, bumped generation, owed flags dropped.
    _nslot.onUserChanged();
    _lastNutritionResumePull = null;
  }

  /// OI-348 Landing 1a-ii — the nutrition slot sync section (§4.6, §4.7):
  /// the ONE ticket of the nutrition domain and the three bodies that take
  /// it. See `sync/nutrition_slot_section.dart`.
  late final NslotSection _nslot = NslotSection(
    nutritionBox: () => _hive.nutritionBox,
    configBox: () => _hive.configBox,
    remoteFor: (userId) => SupabaseNslotRemote(_supabase.client, userId),
    ownerChangedSince: ownerChangedSince,
    reportFailure: (op, e) => unawaited(_reportSyncFailure(opType: op, error: e)),
    logLow: (event, message) =>
        unawaited(ErrorTelemetry.logEvent(event, message: message)),
    invalidate: () =>
        RequestGate.foreground(NutritionWriteService.invalidateAfterSync),
    clearUndoStash: NutritionWriteService.clearUndoStash,
    schedulePush: () => unawaited(syncNutritionData()),
    hashSkipDisabled: () => _hashSkipKillSwitchOn(SyncSkipDomain.nslot),
    notAllSent: () => _passGaps++,
  );

  /// §4.9 resume throttle (at most one pull per 2 minutes).
  DateTime? _lastNutritionResumePull;
  static const Duration _kNutritionResumePullEvery = Duration(minutes: 2);

  /// App resume (on web: the tab becomes visible again). Each step guards
  /// itself and throttles itself.
  void _onAppResumed() {
    _onAppResumedPullNutrition();
    // OI-287: a swap made on another device while this one was in the
    // background. Not forced: at most one read per two minutes.
    _refreshDaySwapAllowance(force: false);
    // OI-674: a workout completed or moved on another device while this one
    // was in the background changes what the server answers (a refund, a day
    // that is no longer a miss). Guards and throttles itself.
    StreakSettle.instance.request('resume');
    unawaited(FreeAiWindow.instance.refresh(force: false));
  }

  /// OI-287 (diagnose 1e852c): makes the account's swap counts the phone
  /// copy. Fire-and-forget, never awaited by a restore, never throws; the
  /// reader (`daySwapAllowanceProvider`) follows the copy's `revision`.
  void _refreshDaySwapAllowance({required bool force}) {
    try {
      if (_liveUserId == null) return;
      unawaited(DaySwapAllowance.instance.refreshFromServer(force: force));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_day_swap_allowance_refresh'));
    }
  }

  void _onAppResumedPullNutrition() {
    try {
      final userId = _liveUserId;
      if (userId == null || !_nslot.newMode) return;
      final now = DateTime.now();
      final last = _lastNutritionResumePull;
      if (last != null && now.difference(last) < _kNutritionResumePullEvery) {
        return;
      }
      _lastNutritionResumePull = now;
      unawaited(pullNutritionSlots(userId));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_resume_nutrition_pull'));
    }
  }

  /// OI-348 Landing 1a-ii — pull meals from other devices (new mode only;
  /// the first run on a device is its re-baseline). Never throws.
  Future<void> pullNutritionSlots(String userId) async {
    try {
      await _nslot.pullBody(userId);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_pull_nutrition_slots', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'pull_nutrition_slots', error: e);
      } catch (_) {}
    }
  }

  /// §4.11: a restore that will run the re-baseline runs without the 45 s
  /// ceiling (every await inside has its own timeout; pages survive a retry).
  bool get _nutritionRestoreCeiling {
    try {
      if (!_nslot.newMode) return true;
      final meta = _hive.nutritionBox.get(kNslotMetaKey);
      return meta is Map && meta['rebaselined'] == true;
    } catch (_) {
      return true;
    }
  }

  final HiveService _hive = HiveService.instance;
  final SupabaseService _supabase = SupabaseService.instance;

  /// H1a (Unit H) — coalescers for the fire-and-forget log syncs. A burst of
  /// per-write `syncWorkoutData()` / `syncNutritionData()` calls collapses to
  /// 1–2 cloud passes (the signup-storm fix). Reassigned on a user swap (see
  /// [_onUserChanged]) so an owed trailing pass never lands under the wrong
  /// owner. Kill-switch `disable_sync_debounce` bypasses both.
  SyncCoalescer _workoutCoalescer = SyncCoalescer();
  SyncCoalescer _nutritionCoalescer = SyncCoalescer();

  /// H1b Part B1 — coalescer for the fire-and-forget `pushSnapshot()` (~50
  /// callers each fire it after a write). A burst collapses to 1–2 EF calls.
  /// MUST be reassigned on a user swap (see [_onUserChanged]) — an owed trailing
  /// pass under the new owner would mirror the previous user's coach_memory into
  /// the new owner's `coachBox` (cross-account leak). Kill-switch
  /// `disable_snapshot_debounce` bypasses it.
  SyncCoalescer _snapshotCoalescer = SyncCoalescer();

  // ── Scale phase 2b: push later (docs/plans/scale2b-delayed-push.md) ──

  static const Duration pushIdle = Duration(seconds: 30);
  static const Duration pushCap = Duration(seconds: 60);
  static const Duration summaryIdle = Duration(minutes: 5);
  static const Duration summaryCap = Duration(minutes: 15);

  @visibleForTesting
  List<DelayedPush> get debugDelays =>
      [_workoutDelay, _nutritionDelay, _summaryDelay];

  late final DelayedPush _workoutDelay = DelayedPush(
    idle: pushIdle,
    cap: pushCap,
    run: () => unawaited(_startPush(UnsentKind.workout)),
  );
  late final DelayedPush _nutritionDelay = DelayedPush(
    idle: pushIdle,
    cap: pushCap,
    run: () => unawaited(_startPush(UnsentKind.nutrition)),
  );

  /// The daily summary changes with every write and only alerts read it.
  late final DelayedPush _summaryDelay = DelayedPush(
    idle: summaryIdle,
    cap: summaryCap,
    run: () => unawaited(_startSummary()),
  );

  DelayedPush _delayOf(UnsentKind kind) =>
      kind == UnsentKind.workout ? _workoutDelay : _nutritionDelay;
  SyncCoalescer _coalescerOf(UnsentKind kind) =>
      kind == UnsentKind.workout ? _workoutCoalescer : _nutritionCoalescer;

  /// Counts what kept a push pass from sending everything: each failure
  /// [_reportSyncFailure] saw, and each part that stepped aside without one. A
  /// pass during which it moved has not confirmed its rows.
  int _passGaps = 0;

  /// The account whose last pushes are over because it is signing out.
  String? _sealedUid;
  bool get _sealedForSignOut =>
      _sealedUid != null && _sealedUid == _liveUserId;

  void _pushLater(UnsentKind kind) {
    // Also while the sign-out question is open: who stays keeps this write.
    UnsentPushes.note(kind);
    if (_sealedForSignOut) return;
    _delayOf(kind).arm();
  }

  bool _isWaiting(UnsentKind kind) =>
      _delayOf(kind).isArmed || _coalescerOf(kind).isInFlight;

  /// Pushes [kind] now; completes when that push, and one it had to wait for,
  /// are over. Never throws.
  Future<void> _startPush(UnsentKind kind, {bool foreground = false}) async {
    final uid = _liveUserId;
    if (foreground && kind == UnsentKind.nutrition && uid != null) {
      // A push that meets a running pull only leaves a note for it.
      await _nslot.whenIdle(uid);
    }
    _delayOf(kind).cancel();
    final coalescer = _coalescerOf(kind);
    await coalescer.trigger(() => _confirmedPass(kind), foreground: foreground);
    await coalescer.idle;
  }

  Future<void> _startSummary({bool foreground = false}) async {
    _summaryDelay.cancel();
    final coalescer = _snapshotCoalescer;
    await coalescer.trigger(pushSnapshotNow, foreground: foreground);
    await coalescer.idle;
  }

  /// One pass, and the mark goes only when it sent everything: no failure was
  /// reported, nothing was written since, and the account stayed.
  Future<void> _confirmedPass(UnsentKind kind) async {
    final uid = _liveUserId;
    final written = UnsentPushes.lastWriteOf(kind);
    final failures = _passGaps;
    await (kind == UnsentKind.workout
        ? syncWorkoutDataNow()
        : syncNutritionDataNow());
    if (kind == UnsentKind.workout) {
      // The exercise logs' own second pass, and what a running restore keeps
      // them from sending.
      await Future.wait(List.of(ExlogPushState.followUps));
      if (ExlogPushState.tracker.dirty) return;
    }
    if (uid == null ||
        _sealedForSignOut ||
        failures != _passGaps ||
        uid != _liveUserId ||
        uid != HiveUserSession.currentOwnerFullId) {
      return;
    }
    await UnsentPushes.confirm(kind, written);
  }

  /// Sends now what waits. With the switch set nothing waits: a no-op.
  void flushWaiting() {
    if (pausedForSimulation || !SyncFlags.syncPushDelayEnabled) return;
    _flushWaitingPushes();
  }

  /// The app is left: send what waits, what an earlier pass could not send, and
  /// the summary when something changed.
  void _flushWaitingPushes() {
    for (final kind in UnsentKind.values) {
      if (_delayOf(kind).isArmed || UnsentPushes.isOwed(kind) || _sweepOwed) {
        unawaited(_startPush(kind));
      }
    }
    if (_summaryDelay.isArmed) unawaited(_startSummary());
  }

  /// Rows an earlier run could not send. Before a restore reads the cloud, and
  /// bounded: the restore leaves them alone anyway ([UnsentPushes.protects]).
  Future<void> _pushOwedFirst() async {
    if (!SyncFlags.syncPushDelayEnabled || pausedForSimulation) return;
    final owed = UnsentKind.values.where(UnsentPushes.isOwed).toList();
    if (owed.isEmpty) return;
    try {
      await Future.wait([for (final kind in owed) _startPush(kind)])
          .timeout(const Duration(seconds: 8));
    } on TimeoutException {
      // It goes on by itself.
    }
  }

  /// The coach's tools read the cloud: what waits goes first, for [limit] at
  /// most. Nothing waiting: returns at once.
  Future<void> flushBeforeCoachTurn(
      {Duration limit = const Duration(seconds: 3)}) async {
    final waiting = UnsentKind.values.where(_isWaiting).toList();
    if (waiting.isEmpty || !SyncFlags.syncPushDelayEnabled) return;
    try {
      await Future.wait(
              [for (final kind in waiting) _startPush(kind, foreground: true)])
          .timeout(limit);
    } on TimeoutException {
      // The turn goes on; the push does too.
    }
  }

  /// Sign-out, before the wipe: sends what is unsent, for [limit] at most, then
  /// lets nothing of this account be pushed any more (the boxes are about to be
  /// emptied). True when nothing is left unsent. [endSignOut] ends it.
  Future<bool> flushForSignOut(
      {Duration limit = const Duration(seconds: 10)}) async {
    if (!SyncFlags.syncPushDelayEnabled) return true;
    final uid = _liveUserId;
    if (uid == null) return true;
    // Asked before by the screen, which already waited.
    if (_sealedForSignOut) return !UnsentPushes.anyOwed;
    final kinds = [
      for (final kind in UnsentKind.values)
        if (_isWaiting(kind) || UnsentPushes.isOwed(kind)) kind,
    ];
    final summary = _summaryDelay.isArmed;
    try {
      await Future.wait([
        for (final kind in kinds) _startPush(kind, foreground: true),
        if (summary) _startSummary(foreground: true),
      ]).timeout(limit);
    } on TimeoutException {
      // Said below.
    }
    final allSent = !UnsentPushes.anyOwed;
    if (!allSent) {
      unawaited(ErrorTelemetry.logEvent('signout_push_unfinished'));
    }
    _sealedUid = uid;
    cancelDelayedPushes();
    return allSent;
  }

  /// Whether a sign-out now would lose something.
  bool get hasUnsentPushes =>
      SyncFlags.syncPushDelayEnabled &&
      _liveUserId != null &&
      UnsentKind.values.any((k) => _isWaiting(k) || UnsentPushes.isOwed(k));

  /// The sign-out is over.
  void endSignOut() => _sealedUid = null;

  /// The user chose to stay after [flushForSignOut]: pushes go on.
  void stayedSignedIn() {
    endSignOut();
    // The summary may have failed with the rest, and nothing else remembers it.
    _summaryDelay.arm();
    flushPendingSyncs();
  }

  /// Nothing that waits is sent any more. The unsent marks stay.
  void cancelDelayedPushes() {
    _workoutDelay.cancel();
    _nutritionDelay.cancel();
    _summaryDelay.cancel();
  }

  /// closes-diagnose e5b2a9 — a retry sweep and a launch sweep run ONE AFTER THE
  /// OTHER instead of overlapping (`SerialSlot`, fakeAsync-tested). Serialised,
  /// not joined: a retry that joined an older in-flight sweep would report
  /// "swept after recovery" about a sweep that started BEFORE the server came
  /// back. Bypassed when the `disable_sync_retry_sweep` kill-switch is on (§4.6:
  /// the old path, verbatim).
  final SerialSlot _weeklyFullSyncSlot = SerialSlot();

  /// closes-diagnose e5b2a9 (B-pass F1) — DURABLE "a sweep is owed" flag (sync box,
  /// so user-scoped like `last_full_sync`). Set when the retry controller accepts
  /// an outage-shaped push failure; cleared only by a CLEAN `weeklyFullSync`.
  /// `checkAndSync` runs the launch sweep when it is set, so a web reload or the
  /// retry cap does not leave a row unsent until tomorrow's launch.
  static const String _sweepOwedKey = 'sync_sweep_owed';

  bool get _sweepOwed {
    try {
      return _hive.syncBox.get(_sweepOwedKey) == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _setSweepOwed(bool owed) async {
    try {
      if (owed) {
        await _hive.syncBox.put(_sweepOwedKey, true);
      } else if (_hive.syncBox.containsKey(_sweepOwedKey)) {
        await _hive.syncBox.delete(_sweepOwedKey);
      }
    } catch (_) {}
  }

  /// Defensive reads: a test may exercise a sync path without
  /// `HiveService.init()`; a missing configBox defaults each kill-switch to
  /// fix-active (the production default, since configBox is always open before
  /// `runApp`).
  bool get _syncDebounceDisabled {
    try {
      return _hive.configBox.get('disable_sync_debounce') == true;
    } catch (_) {
      return false;
    }
  }

  /// H3 (Unit H) — kill-switch reverting [pushSnapshot] to the pre-Unit-H raw
  /// `functions.invoke` (no cold-start retry).
  bool get _pushSnapshotViaCallFunctionDisabled {
    try {
      return _hive.configBox
              .get('disable_pushsnapshot_via_callfunction') ==
          true;
    } catch (_) {
      return false;
    }
  }

  /// OI-564 — kill-switch for the owner token pin ([_ownerBearerFor]) at its
  /// two sinks, [pushSnapshotNow] and `_syncUserPreferences`'s
  /// `merge_notification_preferences` call. Set => no pin and no owner check,
  /// so both sends are byte-identical to the pre-OI-564 calls (`headers: null`,
  /// no `setHeader`). Defensive read: an unreadable box keeps the pin ON.
  bool get _ownerTokenPinDisabled {
    try {
      return _hive.configBox.get('disable_owner_token_pin') == true;
    } catch (_) {
      return false;
    }
  }

  /// H1b Part B1 — kill-switch reverting [pushSnapshot] to the verbatim
  /// pre-H1b direct (un-coalesced) [pushSnapshotNow]. Defensive read (see
  /// [_syncDebounceDisabled]).
  bool get _snapshotDebounceDisabled {
    try {
      return _hive.configBox.get('disable_snapshot_debounce') == true;
    } catch (_) {
      return false;
    }
  }

  /// C3 single-call restore — kill-switch reverting [restoreFromCloudForUser]
  /// to the verbatim legacy Step A/B/C fan-out (no `restore-user-snapshot` EF
  /// call). Honest rollback (plan §5): a LOCAL Hive config flag (never
  /// server-populated — there is no RemoteConfig); real levers are this flag,
  /// the automatic in-pass fallback, and a revert APK + web redeploy. Defensive
  /// read (see [_syncDebounceDisabled]).
  bool get _singleCallKillSwitch {
    try {
      return _hive.configBox.get('disable_single_call_restore') == true;
    } catch (_) {
      return false;
    }
  }

  /// Kill-switch reverting [_syncScheduledWorkouts] to the verbatim
  /// pre-SyncSkipIndex unconditional full-sweep upsert (no fingerprint skip).
  /// Defensive read (see [_syncDebounceDisabled]).
  bool get _schedHashSkipDisabled {
    try {
      return _hive.configBox.get('disable_sched_hash_skip') == true;
    } catch (_) {
      return false;
    }
  }

  /// H1b Part A — stable fingerprint of the EXACT `scheduled_workouts` payload
  /// pushed to cloud. Serializes EVERY entry under a deterministic key sort
  /// (null → '') so any value change — and a present-vs-absent `template_id`
  /// (the key set differs) — flips the fingerprint and forces a re-push.
  /// Key-generic (not a fixed field list) so a future payload column is
  /// covered automatically. UUID v5 (sha1-based) → STABLE across
  /// VMs/sessions (NOT `String.hashCode`, H-15). Pure; kept public
  /// (`@visibleForTesting`) — pinned cross-checked against
  /// `SyncFingerprint.ofCanonical` by `test/sync/sync_skip_index_test.dart`.
  ///
  /// day-swapper+sync-load Task 15: the row is now recorded/skipped by
  /// `SyncSkipIndex` (domain `sched`), not a bespoke index + `status`-based
  /// carve-out — `schedShouldSkipUpsert` and `schedPrunedHashIndex` are
  /// deleted. A-fix-1 (a `completed` row never skipped) is SUPERSEDED by
  /// migration 149's server-side completed-day guard (Task 7); see
  /// docs/diagnoses/2026-06-27-sched-dirty-filter-b4f7e2.md.
  @visibleForTesting
  static String schedPayloadFingerprint(Map<String, dynamic> payload) {
    final sorted = <String, dynamic>{
      for (final k in payload.keys.toList()..sort()) k: payload[k],
    };
    return _deterministicId(jsonEncode(sorted));
  }

  /// Whether [domain]'s Hive-index skip mechanism is turned off via its own
  /// kill switch (day-swapper + sync-load Task 13). Replaces the per-domain
  /// getters this batch removes (`_exlogHashSkipDisabled`, `_nlogHashSkipDisabled`,
  /// ...) with one generic reader keyed on the enum's own `killSwitchKey`, so a
  /// future domain never needs a bespoke getter. Defensive read, same shape as
  /// the getters it replaces.
  bool _hashSkipKillSwitchOn(SyncSkipDomain domain) {
    try {
      return _hive.configBox.get(domain.killSwitchKey) == true;
    } catch (_) {
      return false;
    }
  }

  /// Fingerprint of the FULL per-key push bundle: the summary row payload plus
  /// its ordered per-set rows. Any change to either half flips the fingerprint.
  /// Pure; extracted for behavioral coverage.
  static String exlogPayloadFingerprint(
    Map<String, dynamic> summary,
    List<Map<String, dynamic>> sets,
  ) {
    Map<String, dynamic> sortKeys(Map<String, dynamic> m) =>
        <String, dynamic>{for (final k in m.keys.toList()..sort()) k: m[k]};
    final combined = {
      'summary': sortKeys(summary),
      'sets': sets.map(sortKeys).toList(),
    };
    return _deterministicId(jsonEncode(combined));
  }

  /// Pure — extracted so the boolean composition itself is directly testable
  /// (plan-review round 1, finding I12). While `disable_nutrition_slot_merge`
  /// is set, `_syncNutritionLogs` reverts to the legacy per-key push (a
  /// different concept than the slot this index is keyed on), so the
  /// fingerprint-skip mechanism must be inert whenever slot-merge is off,
  /// independent of the dedicated `disable_nlog_hash_skip` kill switch.
  static bool nlogHashSkipDisabledFor({
    required bool killSwitchDisabled,
    required bool mergeEnabled,
  }) =>
      killSwitchDisabled || !mergeEnabled;

  /// Fingerprint of the FULL per-slot push bundle: the parent payload plus
  /// its item rows (union of a possibly-merged slot). Any change to either
  /// half flips the fingerprint. Pure; extracted for behavioral coverage.
  static String nlogPayloadFingerprint(
    Map<String, dynamic> parentPayload,
    List<dynamic> items,
  ) {
    Map<String, dynamic> sortKeys(Map<String, dynamic> m) =>
        <String, dynamic>{for (final k in m.keys.toList()..sort()) k: m[k]};
    final sortedItems = items
        .whereType<Map>()
        .map((i) => sortKeys(Map<String, dynamic>.from(i)))
        .toList();
    final combined = {
      'parent': sortKeys(parentPayload),
      'items': sortedItems,
    };
    return _deterministicId(jsonEncode(combined));
  }

  /// H1a — best-effort flush fired on `AppLifecycleState.paused` (wired to
  /// [HiveService.onAppPaused] in the constructor). Runs the NON-coalesced
  /// variants so a burst that coalesced just before backgrounding still reaches
  /// cloud. Purely best-effort: Hive is the source of truth, so a missed flush
  /// is a delay (the next login's full sweep re-pushes), never data loss.
  void flushPendingSyncs() {
    if (pausedForSimulation) return;
    if (SyncFlags.syncPushDelayEnabled) {
      _flushWaitingPushes();
      return;
    }
    // Go THROUGH the coalescer (not the raw *Now()) so a flush that lands while
    // a pass is already draining sets _dirty for ONE trailing pass instead of
    // starting a concurrent second fan-out (B-pass P1, diagnose c4f8d2).
    unawaited(_workoutCoalescer.trigger(syncWorkoutDataNow));
    unawaited(_nutritionCoalescer.trigger(syncNutritionDataNow));
    // H1b Part B1 (B-fix-3) — best-effort snapshot flush on background. The real
    // durability guarantee is the eager `pushSnapshotNow()` carve-out (onboarding
    // + checkAndSync); web `paused` is unreliable, so this is necessary-not-
    // sufficient.
    unawaited(_snapshotCoalescer.trigger(pushSnapshotNow));
  }

  /// Tech-debt audit 2026-05-20 / A6 — registered [SyncDomain] wrappers
  /// for the 8 part-files. Each wrapper delegates to the existing
  /// `_syncX` / `_restoreX` private helpers via public forwarders on
  /// the corresponding `SyncServiceX` extension.
  ///
  /// THIS LIST IS NOT YET ACTIVE IN THE FAN-OUT. The legacy fan-out in
  /// `syncWorkoutData` / `weeklyFullSync` / `restoreFromCloudForUser`
  /// continues to call the private helpers directly. Each domain
  /// migrates to dispatch through this list on its own follow-up
  /// commit, gated behind `SyncFlags.useDomainFor(domain.name)`
  /// (default FALSE).
  ///
  /// Ordering matches the canonical fan-out so future dispatch loops
  /// preserve the documented ordering quirks (templates before
  /// schedules per APK Test #14 / Bug B.1; workout_plan before
  /// scheduled_workouts per Test #12.9).
  late final List<SyncDomain> _domains = [
    WorkoutsSyncDomain(syncService: this),
    StreaksSyncDomain(syncService: this),
    NutritionSyncDomain(syncService: this),
    HealthSyncDomain(syncService: this),
    CoachSyncDomain(syncService: this),
    ProfileSyncDomain(syncService: this),
    CommunitySyncDomain(syncService: this),
    RestoreCompletenessSyncDomain(syncService: this),
  ];

  /// A6 — exposed for the behavioural contract test
  /// (`test/contracts/sync_domain_full_migration_test.dart`). Returns
  /// the registered domain list; production callers do NOT iterate
  /// over this until per-domain [SyncFlags] are flipped.
  List<SyncDomain> get registeredDomainsForTests => _domains;

  /// A6 — internal dispatcher (NOT YET WIRED into the fan-out).
  ///
  /// Iterates `_domains` and calls `domain.push()` (or `restore()`)
  /// ONLY for domains whose [SyncFlags] gate has been flipped TRUE.
  /// Domains with the gate FALSE are skipped — the legacy `_syncX` /
  /// `_restoreX` calls in the existing fan-out cover them.
  ///
  /// This wrapper-landing batch (B5 D7-D8 of audit 2026-05-20) does
  /// NOT call these dispatchers from any fan-out site. The follow-up
  /// batch that flips the first flag is responsible for:
  ///   (a) inserting `await _dispatchDomainPushes()` /
  ///       `_dispatchDomainRestores()` at the appropriate fan-out
  ///       sites (after legacy parallel waits, before timestamp
  ///       update), AND
  ///   (b) deleting the legacy `_safeRestoreOp(...)` calls for the
  ///       domains being flipped — otherwise that domain double-syncs.
  ///
  /// Currently exercised by the contract test
  /// (`test/contracts/sync_domain_full_migration_test.dart`) under a
  /// transient flag flip with no signed-in user to assert short-circuit
  /// safety.
  @visibleForTesting
  Future<void> dispatchDomainPushesForTests() => _dispatchDomainPushes();

  @visibleForTesting
  Future<void> dispatchDomainRestoresForTests() => _dispatchDomainRestores();

  Future<void> _dispatchDomainPushes() async {
    for (final domain in _domains) {
      if (!SyncFlags.useDomainFor(domain.name)) continue;
      try {
        await domain.push();
      } catch (e, st) {
        debugPrint('[SyncService._dispatchDomainPushes] ${domain.name}: $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'sync_domain_push_${domain.name}'));
      }
    }
  }

  Future<void> _dispatchDomainRestores() async {
    for (final domain in _domains) {
      if (!SyncFlags.useDomainFor(domain.name)) continue;
      try {
        await domain.restore();
      } catch (e, st) {
        debugPrint('[SyncService._dispatchDomainRestores] ${domain.name}: $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'sync_domain_restore_${domain.name}'));
      }
    }
  }

  /// APK Test #12.7 — class fix for the "HiveUserSession not opened"
  /// silent-sync regression. Call this at the top of every public sync
  /// entry point that touches user-scoped boxes. Idempotent
  /// (`HiveUserSession.openForUser` returns immediately when the same
  /// id is already open). Returns the auth uid on success, or null when
  /// no Supabase session is live (caller should short-circuit).
  ///
  /// This closes the cold-start race where `pushSnapshot()` /
  /// `syncWorkoutData()` fire from `WorkoutWriteService` before
  /// `_ensureLocalUser` has run on the auth side — every box read used
  /// to throw `HiveUserSession not opened`, the `unawaited` swallowed
  /// the StateError, and the cloud silently received nothing.
  Future<String?> _ensureSessionOpen() =>
      HiveUserSession.ensureOpenedForCurrentSession();

  // ── Restore cancellation flag ───────────────────────────────

  /// The full reload an app start waits for, and the one a second caller shares.
  final LaunchReload<RestoreResult> launchReload =
      LaunchReload(outcomeOf: (result) => result.outcome);

  /// The `user_progress` row the last restore read, for the `sync_epoch` step.
  ({String uid, List rows})? _progressRowRead;

  /// Set to true by [cancelInflightRestore] to abort a running
  /// [restoreFromCloudForUser] call between restore steps.
  bool _restoreCancelled = false;

  /// Signals any in-flight [restoreFromCloudForUser] to abort between steps.
  /// Safe to call even if no restore is running.
  void cancelInflightRestore() {
    _restoreCancelled = true;
  }

  /// True when a restore owned by [ownerId] must stop — either it was
  /// explicitly cancelled, or the live session no longer belongs to [ownerId].
  ///
  /// closes-diagnose e5c2d1, CLASS 2. On an account swap the outgoing restore
  /// kept running: `cancelInflightRestore()`'s only two callers are
  /// RestoringScreen's own decisions, so NOTHING cancelled a restore when the
  /// user changed. Its next write then landed against boxes the swap had
  /// already closed — 14 x "HiveError: Box has already been closed" across
  /// seven restore ops on 2026-08-06.
  ///
  /// ⚠ [ownerId] is a PARAMETER, deliberately, and the doc records the first
  /// attempt as wrong: a private `_restoreOwnerId` FIELD cleared in
  /// `_onUserChanged` DISARMS the guard at exactly the moment it is needed —
  /// the outgoing loop reads null, concludes "no owner bound", and keeps
  /// going. A parameter has no shared state, so there is no ordering to get
  /// wrong.
  ///
  /// Fails SAFE: if the live id cannot be read it is null, which compares
  /// unequal and aborts. An over-abort costs a retry (Hive is the source of
  /// truth and the pass re-runs); an under-abort writes one user's rows under
  /// another's session.
  bool restoreAbortedFor(String ownerId) =>
      restoreAborted(_restoreCancelled, ownerId, _liveUserId);

  /// Pure form of [restoreAbortedFor], extracted so the predicate is
  /// behaviorally testable without a live Supabase session — the same
  /// extract-a-pure-helper pattern as `shouldPromote(...)`.
  @visibleForTesting
  static bool restoreAborted(
          bool cancelled, String ownerId, String? liveOwnerId) =>
      cancelled || ownerId != liveOwnerId;

  /// True when the live session no longer belongs to [ownerId].
  ///
  /// closes-diagnose e5c2d1, CLASS 1. Call this AT THE WRITE SINK — one
  /// statement before the network write — never at function entry. Every
  /// `await` between entry and the sink is a window the account swap can land
  /// in, and an in-flight call already past an entry check still reaches the
  /// sink (`feedback_pause_flag_guard_the_sink`).
  ///
  /// Unlike [restoreAbortedFor] this ignores [_restoreCancelled]: cancelling a
  /// RESTORE says nothing about whether an unrelated write fan-out may still
  /// push its rows. Conflating them would silently stop syncing after any
  /// cancelled restore.
  ///
  /// Fails SAFE for the same reason: an unreadable live id is null, compares
  /// unequal, and the write is skipped. Hive is the source of truth, so a
  /// skipped push is retried on the next pass; a wrongly-allowed push writes
  /// one user's rows under another's session.
  bool ownerChangedSince(String ownerId) =>
      ownerChangedFrom(ownerId, _liveUserId);

  /// Pure form of [ownerChangedSince] — see [restoreAborted].
  @visibleForTesting
  static bool ownerChangedFrom(String ownerId, String? liveOwnerId) =>
      ownerId != liveOwnerId;

  /// The live account id the sync layer compares against. Reads the SAME test
  /// seam `HiveUserSession.ensureOpenedForCurrentSession` already honours
  /// ([HiveUserSession.debugCurrentUidResolverForTests]), so one seam drives
  /// both the session open and the owner checks. The resolver is null in
  /// production, so this is exactly `_supabase.currentUser?.id` there.
  ///
  /// The field is `@visibleForTesting` in its declaring file because its
  /// ORIGINAL sole caller was `ensureOpenedForCurrentSession` there; this
  /// getter is now a second, production, cross-library caller, which the
  /// analyzer cannot distinguish from a misuse — same shape
  /// `UserRepository.mergeCloudProgress`'s doc comment already documents for
  /// `phaseAdvanceTarget`. Ignored rather than de-annotated at the source so
  /// the field's test-only contract for every OTHER reader stays intact.
  String? get _liveUserId =>
      // ignore: invalid_use_of_visible_for_testing_member
      HiveUserSession.debugCurrentUidResolverForTests?.call() ??
      _supabase.currentUser?.id;

  /// OI-564 — the Authorization value to PIN on a push that carries [userId]'s
  /// own data to an endpoint that takes the user from the token (the
  /// `daily-snapshot` Edge Function, the `merge_notification_preferences` RPC,
  /// both keyed on the token's user).
  ///
  /// The supabase SDK picks the token at the last moment (`AuthHttpClient.send`
  /// awaits `getSession()`, then `putIfAbsent('Authorization', ...)`), after the
  /// payload was built from [userId]'s Hive. An account swap in between sent
  /// [userId]'s data under the NEW account's token. A caller-supplied header
  /// wins over that `putIfAbsent`, so the token is read here, once, and bound
  /// to the payload: every send of the push (cold-start re-sends included)
  /// carries it whatever session is current by then.
  ///
  /// Returns null when the live auth session is not [userId]'s (none, or
  /// another account): the caller skips the push. Throws [StateError] when the
  /// token has less than [_kOwnerPinMinTokenLife] left (only possible when the
  /// refresh above failed: a fresh token has an hour): the caller's catch
  /// reports it like any failed push, and nothing is sent. Why a margin: the
  /// pinned token is reused for every cold-start re-send (~20 s of backoff), so
  /// a shorter-lived one would go out dead on a re-send; and inside gotrue's own
  /// 30 s margin the SDK's `getSession()` (awaited by every send) refreshes,
  /// and aborts the request when that refresh fails, pinned header or not.
  /// Never read `ensureFreshToken`'s return value here: its own owner check
  /// reads `currentUser`, which is null in a unit test.
  Future<String?> _ownerBearerFor(String userId) async {
    await _supabase.ensureFreshToken();
    // No await from here to the return: the session read, the owner check and
    // the token capture happen in one synchronous step.
    final s = _supabase.client.auth.currentSession;
    if (s == null || s.user.id != userId) return null;
    final exp = s.expiresAt;
    if (exp != null &&
        DateTime.now().add(_kOwnerPinMinTokenLife).millisecondsSinceEpoch >=
            exp * 1000) {
      throw StateError('owner token pin: the session token expires within '
          '${_kOwnerPinMinTokenLife.inSeconds} s and the refresh failed');
    }
    return 'Bearer ${s.accessToken}';
  }

  /// [_ownerBearerFor] for a caller outside this library (the open-day record).
  Future<String?> ownerBearerFor(String userId) => _ownerBearerFor(userId);

  /// OI-564 — the least life a token must have left to be pinned: gotrue's
  /// 30 s `expiryMargin` (inside it the SDK refreshes on every send) + the
  /// ~20 s cold-start backoff of `SupabaseService.callFunction` + slack.
  static const Duration _kOwnerPinMinTokenLife = Duration(seconds: 60);

  /// OI-564 — a push skipped because the live session is not the pushing
  /// user's. LOW priority on purpose: a guard that regressed to always
  /// skipping shows up as a stream of these, never as quiet health.
  void _logOwnerPinSkip(String sink) {
    debugPrint('[SyncService] owner token pin: the live session is not the '
        'pushing user; $sink skipped');
    unawaited(
        ErrorTelemetry.logEvent('owner_token_pin_skip', message: 'sink=$sink'));
  }

  /// OI-564 test seam: awaited right after the owner token was pinned, before
  /// the send, at both sinks. Lets a test swap the account in exactly that
  /// window and assert the wire still carries the pinned token. Always null in
  /// production.
  @visibleForTesting
  static FutureOr<void> Function()? debugAfterOwnerPinForTests;

  // ── Hive syncBox Keys ───────────────────────────────────────

  static const String _lastSnapshotKey = 'last_snapshot_sync';
  static const String _lastFullSyncKey = 'last_full_sync';
  static const String _lastCustomSyncKey = 'last_custom_sync';

  /// Step 4b (OI-577): the bound on EVERY request of a custom-items pass (the
  /// drain's DELETE and both upserts), so a hung request cannot hold
  /// [_customItemsSlot]. Same value as `SupabaseService.refreshTimeout`.
  static const Duration kCustomItemRequestTimeout = Duration(seconds: 20);

  /// Backstop over the SDK's own per-attempt abort: if the platform HTTP client
  /// ignored the abort, the request would stay open, so the `Future` is also
  /// cut this much later and the slot is freed either way.
  static const Duration kCustomItemBackstop = Duration(seconds: 5);

  /// Tests shorten the bound (and restore it); null in production.
  @visibleForTesting
  static Duration? customItemRequestTimeoutForTests;

  static Duration get customItemRequestTimeout =>
      customItemRequestTimeoutForTests ?? kCustomItemRequestTimeout;

  /// Test seam: awaited by `_drainPendingCustomFoodDeletes` between the settle
  /// and its synchronous pre-send checks, so a test can land a create or an
  /// account swap in exactly that window. Null in production, and then there is
  /// NO await there (the checks stay synchronous with the settle's return).
  @visibleForTesting
  static Future<void> Function()? debugAfterCustomFoodSettleForTests;

  /// The exercise twin of [debugAfterCustomFoodSettleForTests]: awaited by
  /// `_drainPendingCustomExerciseDeletes` between the settle and its
  /// synchronous pre-send checks. Null in production, and then there is NO
  /// await there.
  @visibleForTesting
  static Future<void> Function()? debugAfterCustomExerciseSettleForTests;

  /// Step 4b: ONE custom-items pass at a time (`syncCustomItemsNow` is a bare
  /// call, so two passes could otherwise overlap: an upsert of food X in flight
  /// while a second pass sends X's DELETE would land AFTER it). Reset in
  /// [_onUserChanged]. A field here because a part-file extension cannot
  /// declare one.
  final SerialSlot _customItemsSlot = SerialSlot();

  /// Duration between full syncs (1 day — safe because all upserts are idempotent).
  static const Duration _fullSyncInterval = Duration(days: 1); // daily full sync on app launch

  /// Deterministic UUID generator for sync IDs.
  /// Converts Hive keys (e.g. `wlog_1775500200000`) into stable UUIDs
  /// so repeated syncs don't create duplicate rows.
  static const _uuidGen = Uuid();
  static const _syncNamespace = '6ba7b810-9dad-11d1-80b4-00c04fd430c8';

  static String _deterministicId(String localKey) {
    return _uuidGen.v5(_syncNamespace, localKey);
  }

  /// Public wrapper for [_deterministicId] applied to a workout session's
  /// cloud `workout_log_id` -- the natural-key parent for both
  /// `workout_log_exercises` and `workout_log_sets` (`_syncExerciseLogs`).
  /// Exposed so `WorkoutWriteService.deleteLog` can compute the EXACT same
  /// natural key at delete time to target the OI-246 tombstone, instead of
  /// re-deriving the UUID v5 namespace/salt independently -- the recurring
  /// writer/reader-drift bug class this repo tracks.
  static String workoutLogIdForDate(String istDateStr) =>
      _deterministicId('workout_$istDateStr');

  /// APK Test #12.7 — true when [s] structurally looks like a v4/v5 UUID.
  /// 36 chars, hyphens at 8/13/18/23, hex elsewhere. Used by the coach
  /// sync path so server-already-UUID ids skip the v5 hashing detour.
  static bool _looksLikeUuid(String s) {
    if (s.length != 36) return false;
    if (s[8] != '-' || s[13] != '-' || s[18] != '-' || s[23] != '-') {
      return false;
    }
    for (var i = 0; i < s.length; i++) {
      if (i == 8 || i == 13 || i == 18 || i == 23) continue;
      final c = s.codeUnitAt(i);
      final isDigit = c >= 0x30 && c <= 0x39;
      final isLowerHex = c >= 0x61 && c <= 0x66;
      final isUpperHex = c >= 0x41 && c <= 0x46;
      if (!isDigit && !isLowerHex && !isUpperHex) return false;
    }
    return true;
  }

  /// APK Test #12.8 / Bug #1 — mirror of
  /// [NutritionWriteService.computeLogKey] used by [_restoreNutritionLogs]
  /// so cloud→local round-trip collapses to the same Hive key as the
  /// original local write. Cannot reuse `computeLogKey` directly because
  /// it takes a typed `List<FoodItem>` and we restore from raw cloud
  /// maps.
  static String _nlogKeyForRestore({
    required String dateStr,
    required String mealType,
    required List<dynamic> items,
  }) {
    // Sort by name (case-insensitive trim) for stable hash regardless
    // of cloud row ordering.
    final pairs = <String>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final name = (m['name'] ?? m['food_name'] ?? '').toString();
      final qtyRaw = m['quantity_g'] ?? m['serving_g'];
      final qty = (qtyRaw is num) ? qtyRaw.toDouble() : 0.0;
      pairs.add('${name.toLowerCase().trim()}|${qty.toStringAsFixed(1)}');
    }
    pairs.sort();
    final joined = pairs.join(';');
    // H-15 (audit-2026-05-11) — `String.hashCode` is NOT guaranteed
    // stable across Dart VM versions / isolates / platforms. Two
    // devices running the same restore could compute different
    // 8-char tags for the same `(date, meal, items)` tuple → Hive
    // ends up with two rows for what should be one logical meal.
    // Switched to UUID v5 (deterministic, cross-platform stable);
    // take the first 8 hex chars to keep the Hive key compact and
    // visually similar to the previous shape.
    final hash = _uuidGen
        .v5(_syncNamespace, joined)
        .replaceAll('-', '')
        .substring(0, 8);
    return 'nlog_${dateStr}_${mealType}_$hash';
  }

  /// Namespace for custom-entity stable IDs (F8/F22).
  /// Must match the namespace used in `CreateCustomExerciseSheet` and
  /// `NutritionNotifier.addCustomFood`.
  static const _customEntityNamespace = '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8';

  /// Deterministic id for a custom entity (exercise or food).
  /// Same (userId, type, lowercased name) → same id across devices.
  static String _customEntityId(String userId, String type, String name) {
    return _uuidGen.v5(
      _customEntityNamespace,
      '$userId|$type|${name.toLowerCase()}',
    );
  }

  // ── Sync Reliability (feature-flagged) ─────────────────────

  /// When true, failed Supabase writes are enqueued in `SyncQueue` and
  /// retried with exponential backoff. Dead-lettered failures are reported
  /// to the `log-client-error` Edge Function.
  ///
  /// FLIPPED ON 2026-08-30 (OI-150). Dark-launched 2026-04-17 with the
  /// sync-reliability spec's Pillar B and never flipped — it appeared in
  /// neither `docs/ship_dark_pending_review.yaml` nor the OI board for four
  /// months, which is precisely the failure that ledger exists to catch.
  ///
  /// Set `false` in `configBox` to restore the pre-flip behaviour: failures
  /// bubble to `debugPrint` and the write is lost with nothing recording the
  /// debt.
  ///
  /// Scope of the flip, measured rather than assumed: THREE gates across two
  /// public entry points — `_syncUserProfile`, `_syncUserProgress`, and its
  /// conflict-retry helper `_retrySyncUserProgressOnceAfterConflict` — all on
  /// the FAILURE / version-conflict paths. The success path is byte-identical
  /// either way. (B-pass finding 4: this said TWO, written before the B3
  /// drop-path enqueue added the third.)
  bool get _syncReliabilityEnabled =>
      _hive.configBox.get('sync_reliability_v1', defaultValue: true) as bool;

  /// One-time queue initialization — registers op executors and the
  /// dead-letter telemetry hook. Must be called AFTER Hive init and
  /// BEFORE any sync path runs. Safe to call multiple times (idempotent).
  bool _queueInitialized = false;
  void initQueue() {
    if (_queueInitialized) return;
    _queueInitialized = true;

    SyncQueue.instance.registerExecutor(
      'upsert_user_profile',
      _executeUserProfileUpsert,
    );

    SyncQueue.instance.registerExecutor(
      'sync_user_progress',
      _executeUserProgressSync,
    );

    SyncQueue.instance.registerExecutor(
      'sync_user_profile_marker',
      _executeUserProfileMarker,
    );

    SyncQueue.instance.onDeadLetter = _sendDeadLetterTelemetry;
  }

  /// Drain-time executor for a queued PROFILE push (OI-150). Marker-only:
  /// re-reads current Hive state rather than replaying a 34-field snapshot
  /// captured minutes earlier, which would push stale values over whatever has
  /// landed since. Refuses an op belonging to a different account, and does so
  /// with a NON-TRANSIENT [ValidationError] so it dead-letters immediately
  /// instead of burning the full retry budget on something that can never
  /// succeed (`syncBox` is SHARED, not user-scoped, so a marker can outlive an
  /// account switch whose `clearAllData` partially failed).
  Future<Result<void, SyncError>> _executeUserProfileMarker(
    Map<String, dynamic> payload,
  ) async {
    final userId = payload['user_id'] as String?;
    if (userId == null) {
      return Result.err(ValidationError(
          message: 'queued sync_user_profile_marker had no user_id', at: DateTime.now()));
    }
    final current = _supabase.currentUser?.id;
    if (current != userId) {
      return Result.err(ValidationError(
          message: 'queued sync_user_profile_marker belongs to a different account', at: DateTime.now()));
    }
    try {
      await _syncUserProfile(userId, fromQueue: true);
      return Result.ok(null);
    } catch (e) {
      return Result.err(SyncError.classify(e));
    }
  }

  /// Drain-time executor for a queued PROGRESS push (OI-150).
  ///
  /// The queued entry is a MARKER carrying only `user_id`, never a field
  /// payload: `_syncUserProgress` sends `p_expected_version` to an
  /// optimistic-locked RPC, so a payload stored now and replayed minutes later
  /// carries a stale version and is rejected. These fields are
  /// client-authoritative, so re-reading current Hive at drain time sends the
  /// latest truth.
  ///
  /// ⚠ Cross-account guard, NON-TRANSIENT by construction. Migration 115
  /// raises `cross-account progress write blocked` server-side, so such an op
  /// could never succeed; a [ValidationError] dead-letters it at once rather
  /// than retrying for hours and inflating `SyncBanner`'s pending count with a
  /// stranger's account.
  Future<Result<void, SyncError>> _executeUserProgressSync(
    Map<String, dynamic> payload,
  ) async {
    final userId = payload['user_id'] as String?;
    if (userId == null) {
      return Result.err(ValidationError(
          message: 'queued sync_user_progress marker had no user_id', at: DateTime.now()));
    }
    final current = _supabase.currentUser?.id;
    if (current != userId) {
      return Result.err(ValidationError(
          message: 'queued sync_user_progress belongs to a different account', at: DateTime.now()));
    }
    try {
      await _syncUserProgress(userId, fromQueue: true);
      return Result.ok(null);
    } catch (e) {
      return Result.err(SyncError.classify(e));
    }
  }

  /// Executor for `upsert_user_profile` ops. The payload is the full column
  /// map (keys already mirror `user_profile` column names). Returns a typed
  /// `Result` — success or classified `SyncError`.
  ///
  /// Still registered for backward compatibility: OI-150 changed the ENQUEUE
  /// to mint `sync_user_profile_marker` instead, but an entry persisted under
  /// the old shape must still drain. Also used inline by `_syncUserProfile` as
  /// its single direct attempt before enqueueing.
  Future<Result<void, SyncError>> _executeUserProfileUpsert(
    Map<String, dynamic> payload,
  ) async {
    try {
      await _supabase.client
          .from('user_profile')
          .upsert(payload, onConflict: 'user_id')
          .select()
          .single();
      return Result.ok(null);
    } catch (e) {
      return Result.err(SyncError.classify(e));
    }
  }

  /// Posts a dead-letter record to `log-client-error` Edge Function.
  /// Non-fatal — telemetry failure is swallowed (queue has already
  /// removed the op).
  Future<void> _sendDeadLetterTelemetry(PendingSyncOp op) async {
    if (ErrorTelemetry.batcher?.offer(
          opType: op.opType,
          kind: TelemetryKind.error,
          errorCode: op.lastErrorCode ?? 'UnknownError',
          message: op.lastErrorMessage,
          retryCount: op.retryCount,
          clientVersion: _currentClientVersion(),
          platform: _currentPlatform(),
        ) ??
        false) {
      return;
    }
    try {
      // BUG-C (d3a1c7): refresh the session before the authed EF invoke so a
      // stale access token doesn't 401 (telemetry was silently lost).
      await _supabase.ensureFreshToken();
      await _supabase.client.functions.invoke(
        'log-client-error',
        body: {
          'error_code': op.lastErrorCode ?? 'UnknownError',
          // h6F2: the op's last error text is a PostgrestException string too.
          'error_message': op.lastErrorMessage == null
              ? null
              : ErrorTelemetry.redactRowValues(op.lastErrorMessage!),
          'op_type': op.opType,
          'retry_count': op.retryCount,
          'client_version': _currentClientVersion(),
          'platform': _currentPlatform(),
        },
      );
    } catch (e, st) {
      debugPrint('[SyncService] dead-letter telemetry failed: $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_send_dead_letter_telemetry'));
    }
  }

  static String _currentPlatform() {
    if (kIsWeb) return 'web';
    try {
      if (Platform.isAndroid) return 'android';
      if (Platform.isIOS) return 'ios';
    } catch (_) {/* Platform unavailable on web */}
    return 'web';
  }

  /// Audit 2026-05-12 P2-A — was `0.0.0+release` hardcoded which prevented
  /// correlating client_errors rows to APK builds. Now reads from
  /// AppConstants.appVersion (kept in sync with pubspec.yaml version).
  /// kDebugMode override preserves the historical dev/release distinction.
  static String _currentClientVersion() {
    return kDebugMode ? '${AppConstants.appVersion}+dev' : AppConstants.appVersion;
  }

  // ── Public API ──────────────────────────────────────────────

  /// Completes when health sync finishes (or immediately if disabled).
  /// The home screen awaits this to invalidate [todayStepsProvider] at
  /// exactly the right moment instead of guessing with a fixed delay.
  Completer<void>? _healthSyncCompleter;

  /// F5 · Broadcasts after `checkAndSync` completes a restore pass so
  /// screens can invalidate cached providers (PRs, plan, stats). Emits
  /// on every successful sync cycle, not just restore-from-empty.
  final StreamController<void> _restoreCompleteController =
      StreamController<void>.broadcast();
  Stream<void> get onRestoreComplete => _restoreCompleteController.stream;

  /// Bug 2026-05-19 (A4 progress text) — current label shown on
  /// RestoringScreen while `restoreFromCloudForUser` is running. Updated
  /// at the start of each step so the user gets a signal that progress
  /// is happening during long restores (>15s threshold for the existing
  /// CONTINUE escape CTA). RestoringScreen binds via ValueListenableBuilder.
  final ValueNotifier<String> restoreProgressLabel =
      ValueNotifier<String>('Pulling your dispatch.');

  /// Returns a Future that completes when the current health sync pass
  /// finishes writing to Hive. Returns an already-completed future when
  /// no sync is in progress or health sync is disabled.
  Future<void> get healthSyncDone =>
      _healthSyncCompleter?.future ?? Future.value();

  /// Called on every app launch. Determines what needs syncing and
  /// triggers the appropriate operations in the background.
  ///
  /// Never blocks the UI — failures are silently ignored.
  Future<void> checkAndSync() async {
    try {
      if (!_supabase.isAuthenticated) return;

      // APK Test #12.7 — defensive HiveUserSession bootstrap. Cold-start
      // path can land here before `_ensureLocalUser` ran (e.g. the
      // restoring screen kicks off other syncs in parallel). Without
      // this every user-scoped box read below throws
      // `HiveUserSession not opened` and the unawaited swallow nukes
      // the cloud upload silently.
      final userId = await _ensureSessionOpen();
      if (userId == null) return;

      // sync-storm-first-sweep W3 — remember, durably and before any restore
      // write, that this device was empty at its first launch, so the first
      // sweep below can be postponed. First-wins; never throws.
      await _markFreshDeviceIfEmpty(userId);

      // ── Health sync FIRST — steps/weight are fast local reads from
      // Health Connect and the user expects to see them immediately on
      // the home screen. All other sync tasks (restore, full sync,
      // snapshot push) are slower and can follow afterward.
      _healthSyncCompleter = Completer<void>();
      // Audit 2026-05-29 B2 — defensive web guard. The `health` plugin has
      // no web implementation; calling Health()/syncToHive on web throws
      // MissingPluginException. isEnabled() returns false on web today (no
      // permission ever granted), but guard explicitly so a future code
      // path that enables it can't crash the web build. Mirrors the
      // splash_screen `!kIsWeb && HealthSyncService.isEnabled()` guard.
      if (!kIsWeb && HealthSyncService.isEnabled()) {
        try {
          await HealthSyncService.instance.syncToHive();
          debugPrint('[SyncService.checkAndSync] Health sync completed '
              '(wroteData=${HealthSyncService.instance.lastSyncWroteData})');
        } catch (e, st) {
          debugPrint('[SyncService.checkAndSync] Health sync failed: $e');
          // audit-2026-05-11 H-42 — telemetry pair.
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'sync_service_check_and_sync'));
        }
      }
      // Null-safe: a concurrent user-switch (_resetForNewUser nulls
      // _healthSyncCompleter, line ~148) can land between the Completer
      // creation above and here, so the bare `!` threw
      // "_TypeError: Null check operator used on a null value" on the
      // check_and_sync path (diagnose c5e1b7). Read the local + guard.
      final hsc = _healthSyncCompleter;
      if (hsc != null && !hsc.isCompleted) {
        hsc.complete();
      }

      // Drain any telemetry failures that were queued during the previous
      // session because _reportSyncFailure itself hit a network error.
      unawaited(drainTelemetryQueue());
      unawaited(ErrorTelemetry.batcher?.flush() ?? Future<void>.value());

      // Backfill custom-entity ids for pre-F8/F22 entries. Runs at most
      // once — the scan is O(customBox.length) and quick.
      await _backfillCustomEntityIds();

      // What an earlier run could not send goes BEFORE anything is read back.
      await _pushOwedFirst();

      // On reinstall / new device: if Hive workout data is empty,
      // pull everything from Supabase first.
      await _restoreIfNeeded(userId);

      // OI-718: the session changes store is restored by its own op, owed until
      // it succeeded once. Unawaited: it must not hold back the launch.
      unawaited(_safeRestoreOp(
          'session_changes', restoreSessionChangesIfOwed(userId)));

      // AS3b-1: sends nothing at an ordinary launch (nothing owed).
      unawaited(syncProposalDecisionsAtLaunch(userId));

      // Self-heal path for the silent onboarding-sync failures observed
      // 2026-04-17 on icanbefitter@gmail.com. If `completeOnboarding`
      // couldn't land the first two upserts (user_profile + user_progress),
      // it leaves `pending_onboarding_sync = true` in configBox. Replay
      // once per launch until it sticks.
      await _replayPendingOnboardingSync(userId);

      // 9b4e27: a plan the cloud never got goes now, whatever the sweep below
      // does. Unawaited: it must not hold back the launch.
      unawaited(sendPlanIfCloudHasNone(userId));

      // Pull recent cross-channel logs (cloud → Hive, last 24h).
      await pullRecentCrossChannelLogs();

      // OI-348 Landing 1a-ii (§4.9): meals from other devices (new mode;
      // the first run on a device is its re-baseline).
      // It counts for the first resume, which often follows at once.
      _lastNutritionResumePull = DateTime.now();
      await pullNutritionSlots(userId);

      // Pull latest fitness_summary from Supabase → Hive (updated nightly by rolling-context).
      await _syncFitnessSummary(userId);

      // Check if a weekly full sync is needed.
      final lastFull = _getTimestamp(_lastFullSyncKey);
      if (shouldRunFullSweep(
        lastFullSync: lastFull,
        now: DateTime.now(),
        interval: _fullSyncInterval,
        owed: _sweepOwed,
      )) {
        // sync-storm-first-sweep W3 — a device that was empty at its first
        // launch has just downloaded its history; the sweep is postponed (the
        // stamp is the marker time), not dropped. Never throws.
        if (!await _postponeFirstSweep(userId)) {
          await weeklyFullSync();
        }
      }

      // Push any pending custom items immediately.
      await _syncCustomItems();

      // Push daily snapshot + trigger coaching notes extraction.
      // Idempotent: Edge Function upserts by (user_id, snapshot_date).
      // Includes: profile, progress, workouts, nutrition, water, steps,
      // weight, PRs, coaching notes — full AI context for reports/alerts.
      try {
        // H1b Part B1 (B-fix-2) — the next-login backstop MUST be durable; call
        // the non-coalesced *Now() so completion is awaited, not deferred to a
        // coalescer trailing pass.
        await pushSnapshotNow();
      } catch (e, st) {
        debugPrint('[SyncService.checkAndSync] Snapshot push failed: $e');
        // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
        // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
        // _reportSyncFailure below already posts the canonical,
        // retry-queue-integrated client_errors row for this failure; this
        // call now covers Crashlytics only (with the real stack trace `st`,
        // which _reportSyncFailure's own internal Crashlytics leg cannot
        // provide since it only receives the error object).
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'sync_service_catch', skipServerPost: true));
        try {
          await _reportSyncFailure(opType: 'check_and_sync_snapshot', error: e);
        } catch (_) {}
      }

      // Pull approved community foods/exercises: a no-op by default since
      // OI-568 (the pull is removed behind disable_community_pull_removal).
      await syncCommunityItems();

      // F5 · Broadcast restore-complete so screens can invalidate cached
      // providers (PRs recomputed from refreshed logs, plan from latest
      // templates, etc.).
      if (!_restoreCompleteController.isClosed) {
        RequestGate.foreground(() => _restoreCompleteController.add(null));
      }
    } catch (e, st) {
      // Offline or error — silently skip.
      // Ensure the health sync completer is resolved even on early failure
      // so the home screen doesn't hang.
      // Null-safe read-into-local (same race as the success path, diagnose
      // c5e1b7): a concurrent user-switch can null _healthSyncCompleter between
      // the check and the bare `!`.
      final hscErr = _healthSyncCompleter;
      if (hscErr != null && !hscErr.isCompleted) {
        hscErr.complete();
      }
      debugPrint('[SyncService.checkAndSync] $e');
      // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
      // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
      // _reportSyncFailure below is the canonical client_errors writer.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_if_2', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'check_and_sync', error: e);
      } catch (_) {}
    }
  }

  /// Compiles a daily snapshot from Hive data for AI context injection.
  Map<String, dynamic> compileDailySnapshot() {
    final today = istDateStr(DateTime.now());
    final aiContext = AiCoachRepository.instance.buildAiContext();

    // OI-98 / e4a1b7 — the snapshot copy is now a FALLBACK, not the home.
    // `user_preferences.notification_preferences` is authoritative; this key
    // survives only so a device on the previous APK keeps being honoured while
    // the new one rolls out. Both halves retire together, tracked on the board.
    //
    // OMITTED ENTIRELY when this device has no local record — never an
    // all-enabled default. That default is the whole defect: an empty Hive box
    // and "the user enabled everything" were the same value, so a reinstalled
    // device asserted preferences it did not have and the wholesale snapshot
    // upsert replaced the stored copy with them. Omission is safe by
    // construction — the server rule is ABSENT => SEND, and the reader's
    // fallback only consults a row's key when it is present.
    final notificationPrefs = NotificationPrefsRepository.read().isEmpty
        ? null
        : NotificationPrefsRepository.emissionMap();

    final snapshot = {
      'snapshot_date': today,
      ...aiContext,
      // Unit D — notification preferences, emitted AFTER the spread ON PURPOSE.
      //
      // buildAiContext() returns an ALREADY-TRIMMED map (it ends in
      // `trimSnapshotToBudget(context, budget: 9500)`, ai_snapshot_builder.dart enrichContextForQuery),
      // and that trimmer keeps only a fixed allowlist and halves the largest
      // remaining map. Emitting inside buildAiContext would put this key at the
      // mercy of that trim — a silently dropped key reads to the server as
      // "absent", which means SEND, which means a user's OFF toggle is ignored
      // exactly when their snapshot is biggest. Adding it here, outside the
      // trimmed map, makes that unrepresentable. ~400 bytes for 10 keys.
      //
      // Repository, not raw Hive: §4.4 r4, and the accessor is where the
      // session check and the never-throw contract live. An exception here
      // would be swallowed by pushSnapshotNow and kill the whole snapshot.
      'notification_preferences': ?notificationPrefs,
    };

    // Code-review finding 1 (2026-09-21, diagnose d8a2f6's own B-pass) —
    // `fitness_summary` is CRON-OWNED: rolling-context writes it server-side
    // into the exact same `user_daily_snapshots.snapshot_json` row this push
    // targets (read-modify-write, correct on that side). `aiContext` also
    // carries it, because AiSnapshotBuilder.buildAiContext() is shared with
    // the LIVE ai-proxy chat request body, where the client's own locally
    // synced-down mirror (`_syncFitnessSummary`, defaults to '' when absent)
    // is exactly what's wanted. Re-sending that same lagging/possibly-blank
    // mirror here would let it win daily-snapshot's merge-safe upsert
    // (`incoming` wins on any shared key) and clobber the cron's fresher
    // write — the identical clobber class d8a2f6 exists to close, recurring
    // on the one cron-owned key the client happens to round-trip. Strip it
    // from the PUSH payload only; buildAiContext()'s direct chat-context use
    // is untouched.
    snapshot.remove('fitness_summary');
    // OI-538 Landing 3c: `recent_actions` (what the coach's last plan changes
    // did) is this device's chat aid, read by no server job. It is never
    // pushed, and the merge never writes an absent key.
    snapshot.remove('recent_actions');

    return snapshot;
  }

  /// H1b Part B1 — coalesced fire-and-forget snapshot entry. The ~50 per-write
  /// callers collapse to 1–2 `daily-snapshot` EF calls via [_snapshotCoalescer]
  /// instead of one invoke per write. Callers that need a DURABLE snapshot
  /// (onboarding first-context, the checkAndSync next-login backstop) MUST call
  /// [pushSnapshotNow] directly. Kill-switch `disable_snapshot_debounce` bypasses
  /// the coalescer (every call runs the full push — the pre-H1b behavior).
  Future<void> pushSnapshot() async {
    if (pausedForSimulation) return; // sim bulk-backfill (guard FIRST)
    if (_snapshotDebounceDisabled) {
      await pushSnapshotNow();
      return;
    }
    if (SyncFlags.syncPushDelayEnabled) {
      if (!_sealedForSignOut) _summaryDelay.arm();
      return;
    }
    await _snapshotCoalescer.trigger(pushSnapshotNow);
  }

  /// Pushes the daily snapshot to Supabase via the `daily-snapshot` Edge
  /// Function. The function upserts `user_daily_snapshots`, runs coaching
  /// notes extraction, and returns the latest `coach_memory` row, which
  /// we mirror into Hive `coachBox['coach_memory']` for local readers.
  ///
  /// Non-coalesced — runs the full push NOW. Called by awaited/durable callers
  /// (onboarding first-context, the checkAndSync next-login backstop) and
  /// internally by [pushSnapshot]'s coalescer. Kept verbatim from the pre-H1b
  /// `pushSnapshot` (H3 callFunction routing + coach_memory mirror intact).
  Future<void> pushSnapshotNow() async {
    // Sim harness: suppress the per-write snapshot storm during a bulk
    // backfill; the harness fires one final pushSnapshot itself.
    if (pausedForSimulation) return;
    // After a sign-out wiped the boxes this would send an EMPTY summary.
    if (_sealedForSignOut) return;
    try {
      // APK Test #12.7 — open HiveUserSession before compiling the
      // snapshot. compileDailySnapshot() → AiCoachRepository.buildAiContext
      // touches every user-scoped box; without the bootstrap the call
      // throws StateError and the catch below swallows it.
      final userId = await _ensureSessionOpen();
      if (userId == null) return;

      final snapshot = compileDailySnapshot();

      // OI-564 — bind [userId]'s token to [userId]'s snapshot. The server files
      // the snapshot under the TOKEN's user, and the SDK reads the token at the
      // last moment, so a swap during the refresh, the cold-start backoff or
      // the send itself used to post this snapshot into the new account. Kill
      // switch `disable_owner_token_pin` => `ownerAuth` stays null (old call).
      Map<String, String>? ownerAuth;
      if (!_ownerTokenPinDisabled) {
        final bearer = await _ownerBearerFor(userId);
        if (bearer == null) {
          _logOwnerPinSkip('daily-snapshot');
          return;
        }
        ownerAuth = {'Authorization': bearer};
        final afterPin = debugAfterOwnerPinForTests;
        if (afterPin != null) await afterPin();
      }

      // H3 (Unit H, 2026-06-27) — route through callFunction so a transient
      // cold-start 502/503/504 retries with backoff instead of failing on the
      // first attempt (was a raw `functions.invoke` with NO retry). callFunction
      // refreshes the token first — preserving the BUG-C (d3a1c7) fix where a
      // stale access token 401'd push_snapshot and dropped the plan_json /
      // coach_memory snapshot — so the explicit ensureFreshToken() here is now
      // redundant. Returns the full FunctionResponse; the coach_memory mirror
      // below still reads response.data. Kill-switch
      // `disable_pushsnapshot_via_callfunction` reverts to the raw invoke.
      final FunctionResponse response;
      if (_pushSnapshotViaCallFunctionDisabled) {
        await _supabase.ensureFreshToken();
        response = await _supabase.client.functions.invoke(
          'daily-snapshot',
          headers: ownerAuth,
          body: {'snapshot_json': snapshot},
        );
      } else {
        response = await _supabase.callFunction(
          'daily-snapshot',
          headers: ownerAuth,
          body: {'snapshot_json': snapshot},
        );
      }

      if (response.status != 200) {
        debugPrint(
          '[SyncService.pushSnapshot] non-200 from daily-snapshot: ${response.status}',
        );
      }

      // Mirror coach_memory from the response into Hive (Layer 4/5 identity).
      // Wrapped defensively — a malformed/changed schema must NEVER crash sync.
      if (response.status == 200 && response.data is Map) {
        // H1b review (e7c1a9, cross-account guard): if the session swapped to a
        // DIFFERENT user while this push was parked on its EF `await`, the
        // response carries the ORIGINAL user's coach_memory — mirroring it into
        // the now-current owner's coachBox is a cross-account leak. B-fix-1's
        // coalescer reset only drops an OWED trailing pass; it cannot cancel an
        // already-in-flight one. `currentUser?.id` is a SYNCHRONOUS getter and
        // there is no `await` between this check and the `_hive.coachBox`
        // resolution below, so the check + box resolution are atomic w.r.t. the
        // event loop (a swap can only land before the check → skip, or after the
        // box is resolved → writes the correct owner's box).
        if (_supabase.currentUser?.id != userId) {
          debugPrint(
            '[SyncService.pushSnapshotNow] session changed mid-push; '
            'skipping coach_memory mirror (cross-account guard)',
          );
        } else {
          try {
            final data = response.data as Map;
            final memJson = data['coach_memory'];
            if (memJson is Map) {
              final mem = CoachMemory.fromJson(memJson);
              await mem.writeToBox(_hive.coachBox);
              debugPrint(
                '[SyncService.pushSnapshot] coach_memory mirrored to Hive',
              );
            }
          } catch (memErr, st) {
            debugPrint(
              '[SyncService.pushSnapshot] coach_memory mirror failed: $memErr',
            );
            // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
            // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
            // _reportSyncFailure below is the canonical client_errors writer.
            unawaited(ErrorTelemetry.recordNonFatal(memErr, st,
                reason: 'sync_service_if_3', skipServerPost: true));
            try {
              await _reportSyncFailure(opType: 'mirror_coach_memory_from_snapshot', error: memErr);
            } catch (_) {}
          }
        }
      }

      await _setTimestamp(_lastSnapshotKey);
    } catch (e, st) {
      // Offline — will retry next scheduled run.
      debugPrint('[SyncService.pushSnapshot] $e');
      // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
      // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
      // _reportSyncFailure below is the canonical client_errors writer.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_catch_2', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'push_snapshot', error: e);
      } catch (_) {}
    }
  }

  /// Pushes all workout logs, nutrition logs, weight logs, measurements,
  /// sleep logs, and streaks to Supabase.
  ///
  /// Triggered on app launch if >1 day since last full sync.
  Future<void> weeklyFullSync() async {
    // closes-diagnose e5b2a9 — run AFTER any in-flight sweep (a retry sweep and
    // a launch sweep must not overlap, and neither may inherit the other's
    // failures). The ticket is released in `finally`; the failure baseline is
    // read AFTER the wait. Kill-switch on => no ticket (the old path, verbatim).
    final ticket = SyncRetryController.instance.disabled
        ? null
        : _weeklyFullSyncSlot.enter();
    if (ticket != null) await ticket.turn;
    final retryableFailuresBefore =
        SyncRetryController.instance.retryableFailureSeq;
    try {
      final userId = _liveUserId; // = currentUser?.id in production
      if (userId == null) return;

      // APK Test #14 / Bug B.1 — `_syncWorkoutTemplates` MUST complete
      // before `_syncScheduledWorkouts` starts, otherwise the schedule
      // upsert FK-references a parent row cloud doesn't have yet → 23503.
      // Pre-fix this was inside the parallel `Future.wait` and racy.
      // See docs/diagnoses/2026-05-10-fk-violation-saturday-c8e4a1.md.
      await _safeRestoreOp('sync_templates', _syncWorkoutTemplates(userId));

      await Future.wait(
        [
          _safeRestoreOp('sync_workouts', _syncWorkoutLogs(userId)),
          _safeRestoreOp('sync_exercises', _syncExerciseLogs(userId)),
          _safeRestoreOp('sync_schedule_completions', _syncScheduleCompletions(userId)),
          _safeRestoreOp('sync_nutrition', _syncNutritionLogs(userId)),
          _safeRestoreOp('sync_weight', _syncWeightLogs(userId)),
          _safeRestoreOp('sync_measurements', _syncMeasurements(userId)),
          _safeRestoreOp('sync_sleep', _syncSleepLogs(userId)),
          _safeRestoreOp('sync_steps', _syncStepsLogs(userId)), // F20
          _safeRestoreOp('sync_streaks', _syncStreaks(userId)),
          _safeRestoreOp('sync_user_profile', _syncUserProfile(userId)),
          _safeRestoreOp('sync_urine', _syncUrineColorLogs(userId)),
          _safeRestoreOp('sync_water', _syncWaterLogs(userId)),
          _safeRestoreOp('sync_workout_plan', _syncWorkoutPlan(userId)),
          _safeRestoreOp('sync_user_progress', _syncUserProgress(userId)),
          // ── New sync gap methods (templates run sequentially above) ──
          _safeRestoreOp('sync_scheduled_workouts', _syncScheduledWorkouts(userId)),
          _safeRestoreOp('sync_saved_meals', _syncSavedMeals(userId)),
          _safeRestoreOp('sync_preferences', _syncUserPreferences(userId)),
          _safeRestoreOp('sync_coach_interactions', _syncCoachInteractions(userId)),
          // ⑥ 6 B-pass P2-3 — periodic backstop: an offline-failed readiness
          // check-in push otherwise only retried on the NEXT check-in.
          _safeRestoreOp('sync_readiness', _syncReadiness(userId)),
          _safeRestoreOp('sync_session_changes', _syncSessionChanges(userId)),
          _safeRestoreOp('sync_proposal_decisions', syncProposalDecisions(userId)),
        ],
        eagerError: false,
      );

      // closes-diagnose e5b2a9 — stamp the 1-day sweep as done ONLY if no
      // outage-shaped push failure occurred during it. Pre-fix a sweep in which
      // every op failed was stamped "done" and the next launch skipped it.
      // (A deterministic failure never moves the counter, so it cannot force a
      // re-sweep on every launch.)
      if (SyncRetryController.instance.retryableFailureSeq ==
          retryableFailuresBefore) {
        await _setTimestamp(_lastFullSyncKey);
        await _setSweepOwed(false);
      }
    } catch (e, st) {
      // Partial sync failure — next launch will retry.
      debugPrint('[SyncService.weeklyFullSync] $e');
      // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
      // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
      // _reportSyncFailure below is the canonical client_errors writer.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_weekly_full_sync', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'weekly_full_sync', error: e);
      } catch (_) {}
    }
    finally {
      ticket?.release();
    }
  }

  // ── Workout-Specific Sync (callable after workout completion) ──

  // ── Restore from Cloud (reinstall / new device) ────────────────

  /// If `completeOnboarding` left `pending_onboarding_sync = true` in
  /// configBox, replay the Hive → Supabase push. Clears the flag on
  /// success; leaves it set for the next launch on failure.
  ///
  /// Safe no-op when:
  ///   - The flag is unset (normal healthy case).
  ///   - Hive has no profile row (logged out between attempts).
  ///
  /// This is the true safety net for the "user_profile stays all-NULL"
  /// failure mode that the inline 10 s retry misses when the user taps
  /// through to the Home screen before the retry fires.
  Future<void> _replayPendingOnboardingSync(String userId) async {
    try {
      final pending = MigratedKey.read<bool>('pending_onboarding_sync');
      if (pending != true) return;

      final profile = _hive.userBox.get('profile');
      final progress = _hive.userBox.get('progress');
      if (profile == null) {
        debugPrint('[SyncService._replayPendingOnboardingSync] '
            'flag set but Hive profile missing — clearing flag');
        await MigratedKey.delete('pending_onboarding_sync');
        return;
      }

      final p = Map<String, dynamic>.from(profile as Map);
      final pr = progress == null
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(progress as Map);

      await UserRepository.syncOnboardingToSupabase(
        userId: userId,
        userData: {
          'email': _supabase.currentUser?.email,
          'full_name': p['full_name'],
          'onboarding_completed': true,
          // UTC (Unit B, diagnose c4d8a2) — users.last_active_at is a timestamptz.
          'last_active_at': DateTime.now().toUtc().toIso8601String(),
        },
        profileData: {
          'date_of_birth': p['date_of_birth'],
          'gender': p['gender'],
          'height_cm': p['height_cm'],
          'current_weight_kg': p['current_weight_kg'],
          'target_weight_kg': p['target_weight_kg'],
          'primary_goal': p['primary_goal'],
          'fitness_experience': p['fitness_experience'],
          'days_per_week': p['days_per_week'],
          'equipment_access': p['equipment_access'],
          'activity_level': p['activity_level'],
          'lifestyle_activity': p['lifestyle_activity'],
          'pace_preference': p['pace_preference'],
          'diet_preference': p['diet_preference'],
          'injuries': p['injuries'] is List ? p['injuries'] : <String>[],
          'city': p['city'],
          'bmr': p['bmr'],
          'tdee': p['tdee'],
          'body_fat_percent': p['body_fat_percent'],
          'body_fat_assessed_at': p['body_fat_assessed_at'],
          if (p['body_fat_source'] != null)
            'body_fat_source': p['body_fat_source'],
          'session_duration_minutes': p['session_duration_minutes'],
          'physique_focus': p['physique_focus'],
          'avatar_url': p['avatar_url'],
          'banner_url': p['banner_url'],
          'wake_up_time': p['wake_up_time'],
          'preferred_workout_time': p['preferred_workout_time'],
          'daily_calories': p['daily_calories'],
          'protein_grams': p['protein_grams'],
          'carbs_grams': p['carbs_grams'],
          'fat_grams': p['fat_grams'],
          'water_target_ml': p['water_target_ml'],
        },
        progressData: {
          'current_phase': pr['current_phase'] ?? 1,
          // current_week is a DERIVED projection owned solely by
          // _syncUserProgress (diagnose c9f4a2). Do NOT replay the frozen Hive
          // value here — this replay fires every boot while
          // pending_onboarding_sync is set, and re-writing the frozen `1` would
          // stomp the projected program week (1..12) in the column. Omitting it
          // preserves the existing column on update and defaults to 1 on a
          // fresh insert (schema default), which is correct for a new user.
          'total_workouts_done': pr['total_workouts_done'] ?? 0,
          'current_streak_weeks': pr['current_streak_weeks'] ?? 0,
          // Spec §5.12 / plan D2: this replay retries EVERY boot until it
          // succeeds (line ~1421 clears the flag only on success), so a
          // `DateTime.now()` fallback here re-stamped a moving "now" on
          // every failed retry — the recurrence-of-5a36ad class.
          // onboarding_provider.dart:578-579 and :890-891 always write both
          // fields at onboarding-completion time, so the only time either is
          // absent from `pr` is a malformed/partial local write; omit rather
          // than fabricate. `pushOnboardingProgressSnapshot`'s RPC COALESCEs
          // an omitted key to the existing column on UPDATE
          // (sync_profile.dart:78-83, migration 115:162-163) and both
          // columns are plain nullable timestamptz on INSERT with no
          // default (001_create_users.sql:122-123), so an all-null fresh
          // insert is a valid, harmless outcome.
          if (pr['phase_started_at'] != null)
            'phase_started_at': pr['phase_started_at'],
          if (pr['plan_generated_at'] != null)
            'plan_generated_at': pr['plan_generated_at'],
          'detected_experience_level': p['fitness_experience'],
        },
      );

      await MigratedKey.delete('pending_onboarding_sync');
      unawaited(FreeAiWindow.instance.refresh());
      debugPrint('[SyncService._replayPendingOnboardingSync] success — flag cleared');
    } catch (e, st) {
      debugPrint('[SyncService._replayPendingOnboardingSync] failed: $e '
          '— flag left set; will retry next launch');
      // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
      // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
      // _reportSyncFailure below is the canonical client_errors writer.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_if_4', skipServerPost: true));
      unawaited(_reportSyncFailure(
        opType: 'onboarding_sync_replay',
        error: e,
      ));
    }
  }

  /// Test-only entry point for [_replayPendingOnboardingSync]. It has no
  /// existing `SyncDomain` wrapper to reuse (it is a one-shot migration
  /// replay, not a per-domain push) — same shape as the existing
  /// `restoreScheduledWorkoutsForTest` precedent.
  @visibleForTesting
  Future<void> replayPendingOnboardingSyncForTest(String userId) =>
      _replayPendingOnboardingSync(userId);

  /// True when the workout box holds any `wlog_` / `exlog_` row, i.e. the
  /// device is not a fresh install. A PURE read (no catch: `_restoreIfNeeded`
  /// keeps its pre-extraction throw semantics).
  bool _hasLocalWorkoutHistory() {
    for (final key in _hive.workoutBox.keys) {
      if (key is String &&
          (key.startsWith('wlog_') || key.startsWith('exlog_'))) {
        return true;
      }
    }
    return false;
  }

  /// sync-storm-first-sweep W3 — writes the durable per-user marker
  /// (`syncBox['fresh_device_<userId>']` = UTC ISO time) when this launch finds
  /// the device EMPTY: no workout history, no sweep ever stamped, no marker yet
  /// (first-wins). Called from the top of `checkAndSync` (web reload, existing
  /// session) and from the restore core right after the Hive session opens (the
  /// in-app sign-in path never runs `checkAndSync` until the next cold start),
  /// in both cases BEFORE any restore op writes history. No await between the
  /// marker read and the put, so two interleaved callers cannot both write. A
  /// failure only means "not marked": today's behaviour.
  Future<void> _markFreshDeviceIfEmpty(String userId) async {
    try {
      if (!SyncFlags.firstSweepPostponeEnabled) return;
      // Layer A: when the live uid differs from the Hive owner the user-scoped
      // boxes are served EMPTY, which would read as a fresh device.
      if (HiveUserSession.currentOwnerFullId != userId ||
          ownerChangedSince(userId)) {
        return;
      }
      final key = freshDeviceMarkerKey(userId);
      if (!shouldMarkFreshDevice(
        hasLocalHistory: _hasLocalWorkoutHistory(),
        lastFullSync: _getTimestamp(_lastFullSyncKey),
        markerExists: _hive.syncBox.get(key) != null,
        enabled: true,
      )) {
        return;
      }
      await _hive.syncBox.put(key, DateTime.now().toUtc().toIso8601String());
    } catch (e, st) {
      debugPrint('[SyncService.markFreshDevice] $e');
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'sync_fresh_device_mark'));
    }
  }

  /// sync-storm-first-sweep W3 — called only inside the `due` branch of the
  /// launch sweep decision. Returns true when the sweep is POSTPONED: the
  /// marker is younger than [kFreshDeviceWindow], no failure is owed, and the
  /// session still belongs to [userId]; `last_full_sync` is then stamped with
  /// the MARKER time, so the next sweep is due 24 h after the first launch. The
  /// marker is consumed whatever the outcome. Never throws (a throw would skip
  /// the rest of `checkAndSync`); any error returns false = today's sweep.
  Future<bool> _postponeFirstSweep(String userId) async {
    try {
      if (!SyncFlags.firstSweepPostponeEnabled) return false;
      final key = freshDeviceMarkerKey(userId);
      final raw = _hive.syncBox.get(key);
      final marker = raw == null ? null : DateTime.tryParse(raw.toString());
      if (raw != null) await _hive.syncBox.delete(key);
      final action = decideSweep(
        due: true,
        owed: _sweepOwed,
        freshWithinWindow:
            isFreshWithinWindow(marker: marker, now: DateTime.now()),
        enabled: true,
      );
      if (action != SweepAction.postponeAndStamp) return false;
      if (ownerChangedSince(userId)) return false;
      await _setTimestamp(_lastFullSyncKey, at: marker);
      unawaited(ErrorTelemetry.logEvent('first_sweep_postponed'));
      return true;
    } catch (e, st) {
      debugPrint('[SyncService.postponeFirstSweep] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_first_sweep_postpone'));
      return false;
    }
  }

  /// Test seams for the two W3 methods above (precedent:
  /// [replayPendingOnboardingSyncForTest]); `checkAndSync` itself cannot run
  /// under the unit harness (`_supabase.isAuthenticated` returns first).
  @visibleForTesting
  Future<void> markFreshDeviceForTest(String userId) =>
      _markFreshDeviceIfEmpty(userId);

  /// OI-287: the launch restore as `checkAndSync` runs it (`checkAndSync`
  /// itself cannot run in a test, see above).
  @visibleForTesting
  Future<void> restoreIfNeededForTest(String userId) => _restoreIfNeeded(userId);

  @visibleForTesting
  Future<bool> postponeFirstSweepForTest(String userId) =>
      _postponeFirstSweep(userId);

  /// Checks if local Hive is empty and restores from Supabase if so.
  /// Called automatically by checkAndSync() on app launch.
  Future<void> _restoreIfNeeded(String userId) async {
    // Scale phase 4a-2: `/restoring` reads all of this too; wait for it. What
    // `checkAndSync` pushes afterwards must follow the merged cloud rows.
    final covered = await _launchReloadCovers(userId);

    // Check if there's any workout data locally. If workoutBox has
    // exercise logs or workout logs, the user hasn't reinstalled.
    final hasLocalData = _hasLocalWorkoutHistory();

    try {
      if (covered) {
        debugPrint('[SyncService._restoreIfNeeded] the full reload covers it');
      } else if (!hasLocalData) {
        await restoreFromCloud(userId);
      } else {
        // F6 · Even when Hive has workout data, pull lightweight pieces that
        // may have changed on another device or via an admin action —
        // custom items, templates, profile, progress. These are cheap
        // (small, indexed by user_id) and inexpensive to merge.
        await restoreLightweightAlways(userId);
      }
      // Unit 3B (OI-487, B-pass): both branches merge the cloud profile over the local one, so a legacy goal the cloud
      // still holds (a failed push, an old build on another device) comes back on every launch with local data, which
      // never passes through /restoring. Heal it here too (same owner check as the restore wrapper).
      await LegacyGoalHealer.run(userId, liveUid: () => _liveUserId);
      if (!covered) _tellScreensOfLaunchRestore(userId);
    } finally {
      // OI-287: the swap count is part of every launch restore, also one
      // whose other steps threw (the caller swallows that). The full reload
      // asked for it already.
      if (!covered) _refreshDaySwapAllowance(force: true);
    }
  }

  /// OI-728: the full reload tells the screens when it is over (the heal after
  /// `/restoring`); the launch restore, which runs without one, says so itself.
  /// Not under `disable_streak_reckon_user_gate`: there the tick also opens the
  /// streak debit, and the light restore brings no completed workouts.
  void _tellScreensOfLaunchRestore(String userId) {
    if (SyncFlags.launchRestoreTellsScreensEnabled &&
        SyncFlags.streakReckonUserGateEnabled &&
        HiveUserSession.currentOwnerFullId == userId &&
        !ownerChangedSince(userId)) {
      bumpRestoreCompleted();
    }
  }

  /// Whether the full reload of this app start makes the launch restore
  /// needless. Waits for it; false at once when none is coming.
  Future<bool> _launchReloadCovers(String userId) async {
    if (!SyncFlags.singleLaunchRestoreEnabled || !launchReload.knows(userId)) {
      return false;
    }
    final waited = Stopwatch()..start();
    final end = await launchReload.settled(userId);
    // Another account now, or none: nothing may be read for the old one.
    if (_liveUserId != userId) return true;
    final covers = switch (end) {
      LaunchReloadEnd.success => true,
      // The banner and Retry own an incomplete one; without them (switched off)
      // this restore stays the second chance it was.
      LaunchReloadEnd.incomplete => SyncFlags.restoreHonestResultEnabled &&
          HiveUserSession.currentOwnerFullId == userId,
      LaunchReloadEnd.never ||
      LaunchReloadEnd.cancelled ||
      LaunchReloadEnd.tooLong =>
        false,
    };
    unawaited(ErrorTelemetry.logEvent(
        covers ? 'launch_restore_joined' : 'launch_restore_second',
        message: 'reload=${end.name} waited_ms=${waited.elapsedMilliseconds}'));
    return covers;
  }

  /// day-swapper + sync-load Task 20 (spec §5.10 rule 3): the last cloud
  /// `user_progress.sync_epoch` value this device has acted on. Lives in the
  /// per-user workoutBox, beside the skip indexes it clears: the epoch is a
  /// per-ACCOUNT lever, and in the shared configBox account A's high-water
  /// mark masked account B's resync on the same device (Hermes L15
  /// 2026-09-28). No `schedule_` prefix — eight readers treat those as rows.
  @visibleForTesting
  static const String kSyncEpochSeenKey = 'sync_epoch_seen';

  /// F6 · Lightweight restore that fires on every sign-in regardless of
  /// whether Hive has workout history. Pulls the small, frequently-drifting
  /// datasets: profile, progress, subscription-adjacent state, customs,
  /// templates. Bulk history (workout/nutrition logs) stays gated on
  /// empty-Hive so we don't re-download GBs every launch.
  ///
  /// Day-swapper + sync-load Task 20 (spec §5.11 / OI-237): runs ONE
  /// `user_progress` select, shared by _restoreUserProgress and the
  /// sync_epoch lever. The plan comes from the week rows (OI-530 Landing C:
  /// the incremental pull), not from that row.
  Future<void> restoreLightweightAlways(String userId) async {
    try {
      final progressRows = await _fetchUserProgressRowForRestore(userId);
      await Future.wait(
        [
          _safeRestoreOp('user_profile', _restoreUserProfile(userId)),
          _safeRestoreOp('user_progress',
              _restoreUserProgress(userId, preFetched: progressRows)),
          _safeRestoreOp('custom_exercises', _restoreCustomExercises(userId)),
          _safeRestoreOp('custom_foods', _restoreCustomFoods(userId)),
          _safeRestoreOp('workout_templates', _restoreWorkoutTemplates(userId)),
          _safeRestoreOp('user_preferences', _restoreUserPreferences(userId)),
          // F38 (2026-06-07): re-anchor the workout plan on every
          // returning-user launch (a plan_start_date that advanced on another
          // device was never re-applied on a normal launch; diagnose a7d3f1).
          // OI-530 Landing C: the incremental week-row pull; the plan no
          // longer reads the user_progress row.
          _safeRestoreOp('workout_plan', _launchPlanRestore(userId)),
        ],
        eagerError: false,
      );
      await _applySyncEpochFromRestoreRow(progressRows);
    } catch (e, st) {
      debugPrint('[SyncService.restoreLightweightAlways] $e');
      // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
      // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
      // _reportSyncFailure below is the canonical client_errors writer.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_restore_lightweight_always',
          skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_lightweight_always', error: e);
      } catch (_) {}
    }
  }

  /// The ONE `user_progress` select [restoreLightweightAlways] shares
  /// between _restoreUserProgress and the sync_epoch lever. A fetch failure
  /// degrades to an empty list — exactly the shape both consumers already
  /// treat as "no row yet" via their own `if (rows.isEmpty) return;` guard —
  /// so a transient failure simply no-ops this pass and retries on the next
  /// launch, same outcome as today's per-writer network reads on failure.
  Future<List> _fetchUserProgressRowForRestore(String userId) async {
    try {
      return await _supabase.client
          .from('user_progress')
          .select()
          .eq('user_id', userId)
          .limit(1);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_restore_lightweight_progress_fetch',
          skipServerPost: true));
      try {
        await _reportSyncFailure(
            opType: 'restore_user_progress_fetch', error: e);
      } catch (_) {}
      return const [];
    }
  }

  /// Day-swapper + sync-load Task 20 (spec §5.10 rule 3): the sync_epoch
  /// resync lever. `null`/absent (column not yet live, or an older DB state)
  /// reads as 0. On FIRST sight (no `sync_epoch_seen` key at all) just
  /// stores the baseline — a fresh device has no skip indexes yet, so
  /// clearing on every cold boot would be pure waste. Once a baseline is
  /// known, a STRICTLY GREATER cloud epoch clears every domain's skip index
  /// (forcing a full one-time re-push) then stores the new epoch; an equal
  /// or lower epoch is a no-op.
  Future<void> _applySyncEpochFromRestoreRow(List rows) async {
    if (rows.isEmpty) return;
    final row = rows.first;
    if (row is! Map) return;
    final cloudEpoch = (row['sync_epoch'] as num?)?.toInt() ?? 0;
    final rawSeen = _hive.workoutBox.get(kSyncEpochSeenKey);
    if (rawSeen == null) {
      await _hive.workoutBox.put(kSyncEpochSeenKey, cloudEpoch);
      return;
    }
    final seen = (rawSeen as num?)?.toInt() ?? 0;
    if (cloudEpoch <= seen) return;
    try {
      final result = await SyncSkipIndex.clearAll((box) => switch (box) {
            SyncSkipBox.workout => _hive.workoutBox,
            SyncSkipBox.nutrition => _hive.nutritionBox,
            SyncSkipBox.health => _hive.healthBox,
            SyncSkipBox.custom => _hive.customBox,
          });
      // Fix (diagnose a9d3f6): clearAll catches per-domain failures
      // internally and never rethrows, so a failed clear used to fall
      // straight through to the unconditional store below and the operator's
      // resync lever was marked handled even though a domain was left dirty.
      // Only mark the epoch seen when every domain actually cleared — a
      // partial failure leaves sync_epoch_seen untouched so the very next
      // launch's cloudEpoch > seen check fires again and clearAll is retried
      // (never within this same launch — this method runs at most once per
      // restoreLightweightAlways call, which itself runs once per launch).
      if (!result.allSucceeded) return;
    } catch (e, st) {
      // Defensive: clearAll itself does not throw today (every per-domain
      // failure is caught inside it), but if that ever changes, still leave
      // sync_epoch_seen unchanged so the retry isn't lost.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_sync_epoch_clear_all'));
      return;
    }
    await _hive.workoutBox.put(kSyncEpochSeenKey, cloudEpoch);
  }

  /// Pulls all user data from Supabase into Hive.
  /// Used on reinstall/login when Hive is empty.
  ///
  /// Restores full history for ALL users (free + PRO).
  /// Storage per user is negligible (~1-2MB/year).
  Future<void> restoreFromCloud(String userId) async {
    try {
      // BUG-G (a7f2e9): refresh the session before a long multi-step restore so
      // its REST/EF calls don't 401 on a token that expires mid-restore (a heavy
      // account's restore can span the access token TTL). Cheap in-memory check
      // unless near expiry; never throws.
      await _supabase.ensureFreshToken();
      // Full restore for ALL users — no date limit. Data is already in Supabase
      // and storage per user is negligible (~1-2MB/year).
      const since = '2020-01-01T00:00:00Z';

      // APK Test #12.9 — the plan restore must complete BEFORE
      // _restoreScheduledWorkouts so cloud-authoritative status='completed'
      // is the LAST writer to schedule_<date> keys. See
      // restoreFromCloudForUser for the full rationale.
      // OI-530 Landing C: the plan comes from the week rows (a full restore);
      // user_progress reads its own row (the plan no longer shares it).
      await _safeRestoreOp('workout_plan',
          _restoreScheduleWeeksReported(userId, full: true));

      await Future.wait(
        [
          _safeRestoreOp('workout_logs', _restoreWorkoutLogs(userId, since)),
          _safeRestoreOp('exercise_logs', _restoreExerciseLogs(userId, since)),
          _safeRestoreOp('schedule_completions', _restoreScheduleCompletions(userId, since)),
          _safeRestoreOp('custom_exercises', _restoreCustomExercises(userId)),
          _safeRestoreOp('custom_foods', _restoreCustomFoods(userId)),
          _safeRestoreOp('weight_logs', _restoreWeightLogs(userId, since)),
          _safeRestoreOp('steps_logs', _restoreStepsLogs(userId, since)), // F20
          _safeRestoreOp('nutrition_logs', _restoreNutritionLogs(userId, since),
              ceiling: _nutritionRestoreCeiling),
          _safeRestoreOp('measurements', _restoreMeasurements(userId, since)),
          _safeRestoreOp('user_profile', _restoreUserProfile(userId)),
          _safeRestoreOp('user_progress', _restoreUserProgress(userId)),
          _safeRestoreOp('water_logs', _restoreWaterLogs(userId, since)),
          _safeRestoreOp('sleep_logs', _restoreSleepLogs(userId, since)),
          _safeRestoreOp('readiness_daily', _restoreReadiness(userId, since)), // ⑥ 6-C
          _safeRestoreOp('streaks', _restoreStreaks(userId)),
          // ── New restore methods ──
          _safeRestoreOp('workout_templates', _restoreWorkoutTemplates(userId)),
          _safeRestoreOp('scheduled_workouts', _restoreScheduledWorkouts(userId, since)),
          _safeRestoreOp('saved_meals', _restoreSavedMeals(userId)),
          _safeRestoreOp('user_preferences', _restoreUserPreferences(userId)),
          _safeRestoreOp('coach_interactions', _restoreCoachInteractions(userId, since)),
          _safeRestoreOp('coach_memory', _restoreCoachMemory(userId)), // B7 — skip induction on returning device
        ],
        eagerError: false,
      );
      // OI-284 — logs + scheduled-workouts overlay have landed; make a
      // completed non-template row's title follow its log. The screens are told
      // by the caller (OI-728).
      await healCompletedTitlesAfterRestore();
    } catch (e, st) {
      // Partial restore is fine — app works offline with whatever we got.
      debugPrint('[SyncService.restoreFromCloud] $e');
      // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
      // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
      // _reportSyncFailure below is the canonical client_errors writer.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_restore_from_cloud', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_from_cloud', error: e);
      } catch (_) {}
    }
  }

  /// Cancellable restore used by [RestoringScreen].
  ///
  /// Returns [RestoreResult.success] when all steps complete,
  /// [RestoreResult.cancelled] if [cancelInflightRestore] was called between
  /// steps, or [RestoreResult.failed] on an unrecoverable error.
  ///
  /// The cancellation flag is reset at the start of each call so callers can
  /// safely call this multiple times.
  /// Obs 4 (2026-06-05): bumped after a background restore + post-restore heals
  /// settle, so a mounted home screen refreshes its cards from the now-updated
  /// Hive (offline-first background-restore — the user reached home before the
  /// cloud restore finished). Singleton-owned → survives RestoringScreen
  /// disposal. No-op for the default path (home mounts fresh after restore).
  final ValueNotifier<int> restoreCompletedTick = ValueNotifier<int>(0);

  /// Bump [restoreCompletedTick] — call after a background restore + heals.
  void bumpRestoreCompleted() =>
      RequestGate.foreground(() => restoreCompletedTick.value++);

  // ── diagnose b4e7a1 — "the restore for THIS account settled" ─────────────
  //
  // The streak decay persist used to be gated on `restoreCompletedTick > 0`: a
  // PROCESS-lifetime counter, never reset on an account swap and bumped only
  // by the background heal AFTER the cold-start rollover had already run. So a
  // cold start never persisted the idle-day freeze debit, and an inherited
  // tick persisted a debit against the NEW account's pre-restore rows (the
  // 2026-09-17 spurious debit). The gate is now this marker: the id of the
  // account whose full restore finished with no streak-critical op reporting a
  // failure. Plan docs/plans/streak-freeze-restore-ownership.md §3 (Unit 1).

  /// The account whose restore settled; null until one does. In-memory only.
  String? _restoreSettledUserId;

  /// Why the last [restoreFromCloudForUser] did NOT settle the marker (null when
  /// it did, or before any call). Diagnostic — read by the post-restore reckon
  /// for its one best-effort telemetry event.
  String? _lastRestoreWithheldReason;

  /// True iff the restore for the CURRENT account settled: the marker is set
  /// AND equals the live account AND equals the account the Hive session is
  /// open for. PURE (no write, no telemetry): the CQRS gate scans every getter.
  bool get restoreSettledForCurrentUser {
    final marker = _restoreSettledUserId;
    if (marker == null) return false;
    return marker == _liveUserId && marker == HiveUserSession.currentOwnerFullId;
  }

  /// The account whose full restore is over in this run of the app, good,
  /// partial or failed; null until one is. In-memory only (OI-744).
  String? _restoreEndedUserId;

  /// See [debugSetRestoreSettledUserIdForTest]; null outside a test.
  bool? _debugOwnLogsBack;

  /// Bumped when a full restore ended short of its end (no network, say): no
  /// heal and no [restoreCompletedTick] follow it, and whoever waits for
  /// [ownLogsBackForCurrentUser] asks again.
  final ValueNotifier<int> restoreGaveUpTick = ValueNotifier<int>(0);

  /// Whether the CURRENT account's own history is on this phone: this run's
  /// restore is over, however it ended, so nothing newer is on its way; and
  /// every part came back in the last days, in this run or an earlier one
  /// ([OwnLogsBackMarks], OI-744). For whoever judges a user's own logs (the
  /// Captain's Log, its news, the suggestions, the Progress Review, the coach).
  /// The streak and the plan ask [restoreSettledForCurrentUser], which is about
  /// this run's restore, and so does this one with
  /// [SyncFlags.ownLogsBackMarksEnabled] off. PURE.
  bool get ownLogsBackForCurrentUser {
    if (!SyncFlags.ownLogsBackMarksEnabled) return restoreSettledForCurrentUser;
    final uid = _liveUserId;
    return uid != null &&
        uid == HiveUserSession.currentOwnerFullId &&
        uid == _restoreEndedUserId &&
        (_debugOwnLogsBack ?? OwnLogsBackMarks.complete);
  }

  /// See [_lastRestoreWithheldReason].
  String? get lastRestoreWithheldReason => _lastRestoreWithheldReason;

  /// Test seam: set / clear the marker directly, and with it the answer about
  /// the own logs. [ownLogs] false: the restore settled and lost a part of them.
  /// [uid] null: no restore is over, and the marks in the boxes answer again.
  @visibleForTesting
  void debugSetRestoreSettledUserIdForTest(String? uid, {bool ownLogs = true}) {
    _restoreSettledUserId = uid;
    _restoreEndedUserId = uid;
    _debugOwnLogsBack = uid == null ? null : ownLogs;
  }

  /// Test seam: a restore of [uid] is over and settled nothing (a start without
  /// a network); the marks in the boxes answer.
  @visibleForTesting
  void debugSetRestoreEndedUserIdForTest(String? uid) {
    _restoreEndedUserId = uid;
    _debugOwnLogsBack = null;
  }

  /// Test seam: replaces the plan-window push body so a test can make it hang
  /// (the bounded push in `generateAndSchedule`). Null in production.
  @visibleForTesting
  static Future<void> Function()? debugPlanPushOverride;

  /// Test seam: set / clear the withheld reason directly (the PRO phase ensure's
  /// `deferred:restore_pending` event keys on it).
  @visibleForTesting
  void debugSetLastRestoreWithheldReasonForTest(String? reason) =>
      _lastRestoreWithheldReason = reason;

  /// The settle decision, pure so every clause is unit-testable and
  /// mutation-killable (an end-to-end swap becomes `cancelled` first, so the two
  /// uid clauses are reachable only from a swap landing inside the awaited title
  /// heal). Mirrors [shouldHealAfterRestore].
  @visibleForTesting
  static bool shouldSettleRestoreMarker({
    required String? uid,
    required String? liveUid,
    required String? ownerUid,
    required RestoreResult result,
    required Set<String> failures,
  }) =>
      result.succeeded &&
      restoreSettlesStreak(failures) &&
      uid != null &&
      liveUid == uid &&
      ownerUid == uid;

  /// The number the open Hive session has while a restore of [uid] that starts
  /// now still writes into its own boxes: the open one, or the one it opens.
  static int _sessionOfRestore(String? uid) =>
      HiveUserSession.sessionOpenGeneration +
      (HiveUserSession.currentOwnerFullId == uid ? 0 : 1);

  /// Whether the open boxes are the ones a restore wrote into: only then may it
  /// say what came back. [session] sees what the ids do not: a sign-out and a
  /// sign-in of the SAME account in between, which emptied the boxes. Pure, so
  /// every clause has a test.
  @visibleForTesting
  static bool restoreWroteIntoOpenBoxes({
    required String? uid,
    required String? liveUid,
    required String? ownerUid,
    required int session,
    required int sessionNow,
  }) =>
      uid != null &&
      liveUid == uid &&
      ownerUid == uid &&
      sessionNow == session;

  bool _wroteIntoOpenBoxes(String? uid, int session) =>
      restoreWroteIntoOpenBoxes(
        uid: uid,
        liveUid: _liveUserId,
        ownerUid: HiveUserSession.currentOwnerFullId,
        session: session,
        sessionNow: HiveUserSession.sessionOpenGeneration,
      );

  /// The restore of [uid] is over; [reachedEnd] false: it broke off. [session]
  /// null: [SyncFlags.ownLogsBackMarksEnabled] was off when it began.
  void _noteRestoreEnded(String? uid, int? session, {required bool reachedEnd}) {
    if (session == null || !_wroteIntoOpenBoxes(uid, session)) return;
    _restoreEndedUserId = uid;
    if (!reachedEnd) RequestGate.foreground(() => restoreGaveUpTick.value++);
  }

  void _settleRestoreMarker(String? uid, RestoreResult result,
      Set<String> failures, Set<String> ownLogFailures, int? session) {
    // [session] null: as in [_noteRestoreEnded]; nothing about the boxes is asked.
    final sameBoxes = session == null || _wroteIntoOpenBoxes(uid, session);
    // A restore that lost one part brought the others back.
    if (session != null && result.reachedEnd && sameBoxes) {
      OwnLogsBackMarks.record(failed: ownLogFailures);
    }
    if (sameBoxes &&
        shouldSettleRestoreMarker(
          uid: uid,
          liveUid: _liveUserId,
          ownerUid: HiveUserSession.currentOwnerFullId,
          result: result,
          failures: failures,
        )) {
      _restoreSettledUserId = uid;
      _lastRestoreWithheldReason = null;
      return;
    }
    // A failed restore never clears an earlier success for the same account.
    _lastRestoreWithheldReason = 'succeeded=${result.succeeded} '
        'cancelled=${result.cancelled} failed=${failures.toList()..sort()} '
        'uidMatch=${uid != null && uid == _liveUserId}'
        '${session == null ? '' : ' sameBoxes=$sameBoxes'}';
  }

  /// OI-284 — the public entry every production caller uses
  /// (`restoring_screen.dart` ×2). After a SUCCEEDED full restore the logs and
  /// the scheduled-workouts overlay have landed, so a completed non-template
  /// row's title is made to follow its own `wlog_<date>`
  /// ([CompletedTitleHealer]); this runs BEFORE the restoring screen's
  /// `_healAfterRestoreInBackground` bump, which then refreshes the UI. A
  /// failed or cancelled restore does not heal (the pass is pure/idempotent
  /// and runs at the next success). `restoreCompletedTick` is NOT touched
  /// here. After the heal, a restore that succeeded with NO streak-critical op
  /// reporting a failure settles the per-account marker that opens the streak
  /// decay persist (b4e7a1). The uid is captured BEFORE awaiting; the failure
  /// sink is a zone value so a concurrent lightweight restore cannot pollute it.
  ///
  /// Scale phase 4a-2: a call while a full restore of the same account is going
  /// shares it instead of reading everything twice. Not one that was cancelled:
  /// its result would be "cancelled" for a caller that wants the data. Nor one
  /// that began before a sign-out: its first parts went with the old boxes, and
  /// it can no longer say that anything is back.
  Future<RestoreResult> restoreFromCloudForUser() async {
    final uid = _liveUserId;
    final session =
        SyncFlags.ownLogsBackMarksEnabled ? _sessionOfRestore(uid) : null;
    final single = uid != null && SyncFlags.singleLaunchRestoreEnabled;
    final going = single && !_restoreCancelled
        ? launchReload.running(uid, session: session)
        : null;
    if (going != null) return going.result;
    final run = single ? launchReload.started(uid, session: session) : null;
    _progressRowRead = null;
    final healthToken = RestoreHealth.instance.begin(uid);
    RestoreResult? ended;
    try {
      final failures = <String>{};
      final ownLogFailures = <String>{};
      final result = await RestoreFailureCollector.run(
          failures, () => _restoreFromCloudForUserCore(),
          ownLogs: ownLogFailures);
      ended = result;
      if (shouldHealAfterRestore(result)) {
        await healCompletedTitlesAfterRestore();
      }
      // Unit 3B (OI-487, d4 / d71 / d72): move a stored legacy goal (strength /
      // recompose) after every SUCCEEDED restore, i.e. after the profile merge and
      // before the background heal bumps restoreCompletedTick. Its own kill switch
      // (`disable_legacy_goal_heal`), NOT behind the title heal's. The owner check is
      // the marker's (`uid` captured before the await, `_liveUserId` read live).
      if (result.succeeded) {
        await LegacyGoalHealer.run(uid, liveUid: () => _liveUserId);
      }
      _settleRestoreMarker(uid, result, failures, ownLogFailures, session);
      // AS3b-1: a new phone gets the user's decisions right after the sign-in;
      // no suggestion card shows before they arrived. Also after a restore that
      // lost a part: a card answered on another phone goes away here too.
      final answersToo = session == null ? result.succeeded : result.reachedEnd;
      if (answersToo && uid != null) {
        unawaited(syncProposalDecisions(uid));
      }
      if (single && result.reachedEnd) await _applySyncEpochAfterReload(uid);
      if (result.reachedEnd && _liveUserId == uid) _noteDataOnDevice();
      return result;
    } finally {
      // OI-287: the swap count is part of the sign-in restore too (a sign-out
      // wiped the phone copy), whatever the restore's result.
      _refreshDaySwapAllowance(force: true);
      try {
        _noteRestoreEnded(uid, session, reachedEnd: ended?.reachedEnd ?? false);
        RestoreHealth.instance.end(
          healthToken,
          liveUid: _liveUserId,
          ownerUid: HiveUserSession.currentOwnerFullId,
          outcome: ended?.outcome,
          failedOps: ended?.failedOps ?? const {},
        );
      } finally {
        // Last: whoever waits goes on with everything above in place. Whatever
        // threw: a run that never ends would hold everybody who shares it.
        if (run != null) {
          launchReload.end(run, ended ?? RestoreResult.failed('the restore threw'));
        }
      }
    }
  }

  /// The logo screen is short on a phone that holds data. It may not open a
  /// user's box, so the word is in the shared one; sign-out clears that.
  void _noteDataOnDevice() {
    try {
      if (_hive.configBox.get(kDataOnDeviceKey) == true) return;
      unawaited(_hive.configBox.put(kDataOnDeviceKey, true).catchError(
          (Object e, StackTrace st) => ErrorTelemetry.recordNonFatal(e, st,
              reason: 'sync_service_data_on_device')));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_data_on_device'));
    }
  }

  /// The launch restore used to be the only reader of the `sync_epoch` lever.
  Future<void> _applySyncEpochAfterReload(String uid) async {
    final read = _progressRowRead;
    if (read == null || read.uid != uid) return;
    if (_liveUserId != uid || HiveUserSession.currentOwnerFullId != uid) return;
    try {
      await _applySyncEpochFromRestoreRow(read.rows);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_sync_epoch_after_reload'));
    }
  }

  /// OI-284 — heal only a restore that succeeded and only while the kill
  /// switch (`disable_completed_title_heal`) is open.
  @visibleForTesting
  static bool shouldHealAfterRestore(RestoreResult result) =>
      result.succeeded && SyncFlags.completedTitleHealEnabled;

  /// OI-284 — run [CompletedTitleHealer] unless the kill switch is closed.
  /// Never throws (the pass swallows account-switch errors). Returns how many
  /// rows changed.
  static Future<int> healCompletedTitlesAfterRestore() async {
    if (!SyncFlags.completedTitleHealEnabled) return 0;
    return CompletedTitleHealer.run();
  }

  /// The body of [restoreFromCloudForUser], moved here verbatim (OI-284) so
  /// every one of its many returns passes through the single heal above.
  Future<RestoreResult> _restoreFromCloudForUserCore() async {
    _restoreCancelled = false;
    // `_liveUserId` is exactly `_supabase.currentUser?.id` in production (the
    // test resolver is null there); b4e7a1 reads it here so the whole wrapper
    // — marker included — runs under `SyncHarness`.
    final userId = _liveUserId;
    if (userId == null) {
      return RestoreResult.failed('No authenticated user');
    }

    // Test #12.6 — defensive HiveUserSession bootstrap. Cold-start path
    // (splash → /restoring) does NOT call _ensureLocalUser, so the
    // user-scoped namespaced boxes (workoutBox / nutritionBox / etc.)
    // are not yet open when this method runs. Every restore op then
    // throws `HiveUserSession not opened — cannot wrap user-scoped box
    // "<name>"` from GuardedBox, surfacing as 30+ client_errors per cold
    // start.
    //
    // openForUser is documented as idempotent for the same id (line 67-94
    // of hive_user_session.dart returns immediately when
    // _currentOwnerFullId == userId), so it is safe to call here even if
    // _ensureLocalUser already ran. This closes the race regardless of
    // upstream caller ordering.
    try {
      await HiveUserSession.openForUser(userId);
    } catch (e, st) {
      debugPrint(
        '[SyncService.restoreFromCloudForUser] openForUser failed: $e',
      );
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_if_5'));
      return RestoreResult.failed(e);
    }

    // Scale phase 2b: unsent rows of an earlier run first.
    await _pushOwedFirst();

    // sync-storm-first-sweep W3 — in-app sign-in reaches the restore without
    // ever running the launch sync; mark an empty device here, before the first
    // restore op writes history. First-wins; never throws.
    await _markFreshDeviceIfEmpty(userId);

    // APK Test #12.8 — restore lifecycle event so we can correlate
    // post-restore symptoms (PRO pill stuck, profile blank) with
    // whether restore even ran. Pre-12.8 we had per-op
    // _reportSyncFailure but no "started/completed" bookend to detect
    // "restore never ran" cases.
    unawaited(ErrorTelemetry.logEvent('restore_started',
        message: 'userId=${userId.substring(0, 8)}'));

    // BUG-G (a7f2e9): proactively refresh before the long restore (see
    // restoreFromCloud). A heavy account's restore can span the access token's
    // TTL; refreshing up front avoids mid-restore 401s.
    await _supabase.ensureFreshToken();

    // Bug 2026-05-19 (A2 telemetry) — bracket every step with a Stopwatch
    // so the next post-mortem can pinpoint which step (and via A1 inside,
    // which op) is the actual long pole behind the >15s RestoringScreen.
    final swTotal = Stopwatch()..start();
    // A4 — reset progress label for this restore pass.
    restoreProgressLabel.value = 'Pulling your dispatch.';
    // C3 single-call restore — the path discriminator threaded into the final
    // `restore_completed` telemetry (plan §6): `singlecall` when the
    // `restore-user-snapshot` EF bundle was applied; `legacy_killswitch` when
    // the local kill-switch forced the legacy fan-out; `legacy_fallback` when a
    // single-call FAULT (EF error / non-200 / bad schema / a missing table key)
    // fell through to the legacy fan-out THIS pass. Set below.
    String restorePath = 'legacy_fallback';
    try {
      const since = '2020-01-01T00:00:00Z';

      // ── C3 single-call attempt (plan §2/§4/§5) ─────────────────────────
      // One `restore-user-snapshot` EF round-trip replaces the Step A/B/C
      // fan-out. FAIL-CLOSED (H-1/H-2): any fault falls through to the
      // verbatim legacy path below — a partial bundle is NEVER written as a
      // complete restore. Kill-switch bypasses the attempt entirely.
      if (_singleCallKillSwitch) {
        restorePath = 'legacy_killswitch';
      } else {
        final singleCallResult = await _attemptSingleCallRestore(userId, since);
        if (singleCallResult != null) {
          // Single-call applied the whole bundle (or was cancelled mid-apply):
          // its own `restore_completed` (success) was already emitted, or it
          // returns a cancellation. Either way this restore pass is DONE.
          swTotal.stop();
          return singleCallResult;
        }
        // null → single-call FAULT; restorePath stays 'legacy_fallback' and we
        // fall through to the legacy fan-out below (heals any clobber).
        // b4e7a1 (B-pass F4): the aborted attempt may already have reported a
        // failure for an op the legacy fan-out below re-runs and restores fine —
        // that stale entry must not hold the streak marker closed. The legacy
        // ops report their own failures into the same sink.
        RestoreFailureCollector.clear();
      }

      // Step A — profile + lightweight data
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      restoreProgressLabel.value = 'Loading profile & plan';
      final swA = Stopwatch()..start();
      // OI-530 Landing C: the plan comes from the week rows (a full restore);
      // user_progress reads its own row (the plan no longer shares it).
      await Future.wait(
        [
          _safeRestoreOp('user_profile', _restoreUserProfile(userId)),
          _safeRestoreOp('user_progress', _restoreUserProgress(userId)),
          _safeRestoreOp('custom_exercises', _restoreCustomExercises(userId)),
          _safeRestoreOp('custom_foods', _restoreCustomFoods(userId)),
          _safeRestoreOp('workout_templates', _restoreWorkoutTemplates(userId)),
          _safeRestoreOp('user_preferences', _restoreUserPreferences(userId)),
          // APK Test #12.9 — moved from step B. The plan restore writes
          // `schedule_*` keys from the week rows (planned snapshots; before
          // OI-530 Landing C, a frozen `plan_json.schedules` bundle). _restoreScheduledWorkouts
          // (step B) overlays cloud-authoritative status='completed' from
          // the live `scheduled_workouts` table. Pre-12.9 both ran in
          // parallel via Future.wait; if the plan restore won the
          // race it clobbered the completed status with stale 'planned'.
          // Sequential ordering (A before B) guarantees the live table
          // is the LAST writer and therefore wins.
          _safeRestoreOp(
              'workout_plan', _restoreScheduleWeeksReported(userId, full: true)),
        ],
        eagerError: false,
      );
      swA.stop();
      unawaited(ErrorTelemetry.logEvent('restore_step_done',
          message: 'step=A ms=${swA.elapsedMilliseconds}'));

      // Step B — bulk history
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      restoreProgressLabel.value = 'Catching up your history';
      final swB = Stopwatch()..start();
      await Future.wait(
        [
          _safeRestoreOp('workout_logs', _restoreWorkoutLogs(userId, since)),
          _safeRestoreOp('exercise_logs', _restoreExerciseLogs(userId, since)),
          _safeRestoreOp('schedule_completions', _restoreScheduleCompletions(userId, since)),
          _safeRestoreOp('weight_logs', _restoreWeightLogs(userId, since)),
          _safeRestoreOp('steps_logs', _restoreStepsLogs(userId, since)),
          _safeRestoreOp('nutrition_logs', _restoreNutritionLogs(userId, since),
              ceiling: _nutritionRestoreCeiling),
          _safeRestoreOp('measurements', _restoreMeasurements(userId, since)),
          _safeRestoreOp('water_logs', _restoreWaterLogs(userId, since)),
          _safeRestoreOp('sleep_logs', _restoreSleepLogs(userId, since)),
          _safeRestoreOp('readiness_daily', _restoreReadiness(userId, since)), // ⑥ 6-C
          _safeRestoreOp('streaks', _restoreStreaks(userId)),
          _safeRestoreOp('scheduled_workouts', _restoreScheduledWorkouts(userId, since)),
          _safeRestoreOp('saved_meals', _restoreSavedMeals(userId)),
          _safeRestoreOp('coach_interactions', _restoreCoachInteractions(userId, since)),
          _safeRestoreOp('coach_memory', _restoreCoachMemory(userId)), // B7 — skip induction on returning device; also pulls coaching_notes (A6)
        ],
        eagerError: false,
      );
      swB.stop();
      unawaited(ErrorTelemetry.logEvent('restore_step_done',
          message: 'step=B ms=${swB.elapsedMilliseconds}'));

      // Step C — restore-completeness surfaces (Theme A pull side).
      // These are smaller/faster operations run sequentially after bulk
      // history so a cancellation between steps doesn't leave Hive
      // in a partially-populated state.
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      restoreProgressLabel.value = 'Finishing up';
      final swC = Stopwatch()..start();
      await _safeRestoreOp('freezes', _restoreFreezes(userId));
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      await _safeRestoreOp('notifications_inbox', _restoreNotificationsInbox(userId));
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      await _safeRestoreOp('saved_diet_plan', _restoreSavedDietPlan(userId));
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      await _safeRestoreOp('rank_promotions', _restoreRankPromotions(userId));
      // E.10 (F4-S2 / audit 2026-05-16) — referral surfaces.
      // Codes survive reinstall + audit history visible cross-device.
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      await _safeRestoreOp('referral_codes', _restoreReferralCodes(userId));
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      await _safeRestoreOp(
          'referral_redemptions', _restoreReferralRedemptions(userId));
      swC.stop();
      unawaited(ErrorTelemetry.logEvent('restore_step_done',
          message: 'step=C ms=${swC.elapsedMilliseconds}'));

      // A3 — Subscription refresh folded into restore as the atomic last
      // step so it's never skipped when the post-auth flow changes.
      // Fire-and-forget posture: failure keeps cached local PRO state
      // (consistent with existing refreshFromSupabase semantics).
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      final swSub = Stopwatch()..start();
      try {
        await SubscriptionService.instance.refreshUnlessJustAnswered();
      } catch (e, st) {
        // Non-fatal — keep cached subscription state.
        debugPrint('[SyncService.restoreFromCloudForUser] subscription refresh error: $e');
        // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
        // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
        // _reportSyncFailure below is the canonical client_errors writer.
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'sync_service_catch_3', skipServerPost: true));
        unawaited(_reportSyncFailure(
            opType: 'subscription_refresh_on_restore', error: e));
      }
      swSub.stop();
      unawaited(ErrorTelemetry.logEvent('restore_step_done',
          message: 'step=sub ms=${swSub.elapsedMilliseconds}'));

      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      swTotal.stop();
      // APK Test #12.8 — restore completion event. Counts every full
      // success path. If client_errors shows restore_started without a
      // matching restore_completed, the user had a silent abort
      // somewhere in steps A-C.
      return _finishRestore(userId, swTotal, restorePath);
    } catch (e) {
      swTotal.stop();
      debugPrint('[SyncService.restoreFromCloudForUser] $e');
      try {
        await _reportSyncFailure(opType: 'restore_from_cloud_for_user', error: e);
      } catch (_) {}
      unawaited(ErrorTelemetry.logEvent('restore_completed',
          message: 'userId=${userId.substring(0, 8)} status=failed '
              'total_ms=${swTotal.elapsedMilliseconds} path=$restorePath'));
      return RestoreResult.failed(e);
    }
  }

  /// The end of a full restore, on both paths. Every step swallows its own
  /// failure, so the only honest answer is what the steps REPORTED: a critical
  /// failure makes this a partial restore, never a success.
  RestoreResult _finishRestore(String userId, Stopwatch sw, String path) {
    final failed = SyncFlags.restoreHonestResultEnabled
        ? RestoreFailureCollector.current
        : const <String>{};
    final status = failed.isEmpty ? 'success' : 'partial';
    final suffix =
        failed.isEmpty ? '' : ' failed=${(failed.toList()..sort()).join(',')}';
    unawaited(ErrorTelemetry.logEvent('restore_completed',
        message: 'userId=${userId.substring(0, 8)} status=$status '
            'total_ms=${sw.elapsedMilliseconds} path=$path$suffix'));
    return failed.isEmpty
        ? RestoreResult.success()
        : RestoreResult.partial(failed);
  }

  /// Scale phase 2a: whether a failed single call ENDS the restore instead of
  /// sending the ~30 reads of the legacy path to a server in trouble. The saved
  /// copy stays, and Home says so (`RestoreHealth`). A phone without history still
  /// tries the small reads when the server answered or was slow, because Home
  /// would be empty; not when nothing answered at all (status 0 is how
  /// functions_client reports every network error).
  @visibleForTesting
  static bool endsRestoreWithoutFanout(Object e,
      {required bool hasLocalHistory}) {
    if (!SyncFlags.restoreNoFanoutEnabled) return false;
    if (e is FunctionException && e.status == 0) return true;
    final trouble = e is TimeoutException ||
        (e is FunctionException &&
            (e.status >= 500 || e.status == 408 || e.status == 429));
    return trouble && hasLocalHistory;
  }

  /// C3 single-call restore (plan `restore-single-call-c3.md` §2/§4/§5).
  ///
  /// Fetches the WHOLE gated-restore dataset in one `restore-user-snapshot` EF
  /// round-trip and applies it through the SAME `_restoreX` apply/merge loops
  /// the legacy fan-out uses (via the `preFetched` inject param) — preserving
  /// the per-row merge policy AND the shared-key write order (workout_plan →
  /// scheduled_workouts → schedule_completions on `schedule_<date>`;
  /// user_progress → freezes on `progress`) by running A→B→C SEQUENTIALLY.
  ///
  /// Returns:
  ///   • [RestoreResult.success] — bundle validated + fully applied (emits its
  ///     own `restore_completed status=success path=singlecall`).
  ///   • [RestoreResult.cancelled] — a cancel / owner-swap landed at an inter-step
  ///     checkpoint (H-7). The pre-write check (before Step A) discards the whole
  ///     snapshot with NO write; a cancel landing MID-batch lets the in-flight step
  ///     finish its writes (the next inter-step check then returns cancelled) — safe
  ///     because every restore write is additive/local-wins and the next login
  ///     re-restores. (B-pass P2 — accurate inter-step semantics.)
  ///   • [RestoreResult.failed] — the server is in trouble
  ///     ([endsRestoreWithoutFanout], scale phase 2a): no fan-out on top of it.
  ///   • `null` — a FAULT (H-1/H-2 fail-closed: any other throw / non-200 /
  ///     non-Map data / `schema_version != 1` / `tables` not a Map / ANY of the
  ///     29 expected keys ABSENT). The caller falls through to the verbatim
  ///     legacy fan-out THIS pass (a present key with a null/[] value is a
  ///     legitimately-empty table, NOT a fault).
  ///
  /// NEVER throws — a fault is signalled by returning `null`, so the caller's
  /// legacy path runs unharmed.
  Future<RestoreResult?> _attemptSingleCallRestore(
      String userId, String since) async {
    final sw = Stopwatch()..start();
    try {
      // OI-348 B10 (a0d5f7): readiness is not in the bundle, so its own read
      // starts NOW and overlaps the Edge Function call; step B consumes it.
      // The future never rejects (wrapped at creation); on every exit before
      // step B it is simply dropped. `disable_restore_overlap` → null → step B
      // reads serially, as before.
      final readinessPrefetch = RestoreReadinessPrefetch.start(
        readConfig: (key) => _hive.configBox.get(key),
        read: () => _fetchReadinessRows(userId, since),
      );

      // OI-532: taken BEFORE the fetch, so a swap marked or cleared while the
      // bundle is in flight (or while steps A/B run) still guards its date.
      final schedFetchMark = SchedUnpushedSwaps.fetchMark();
      // Scale phase 2b: the same for templates, streaks and water.
      final unsentMark = UnsentPushes.fetchMark();

      // ── Fetch (one round-trip; e8a1c3 auth via callFunction/fresh token) ──
      // OI-530 (plan 5.6, Landing C): the request always asks for the week
      // rows; the plan is restored from them.
      // OI-579: the custom-food adoption baseline, read BEFORE the fetch.
      final customFoodBaseline = _readAdoptBaseline();
      final FunctionResponse resp;
      try {
        resp = await _supabase
            .callFunction('restore-user-snapshot', body: kSingleCallRestoreBody);
      } catch (e) {
        if (!endsRestoreWithoutFanout(e,
            hasLocalHistory: _hasLocalWorkoutHistory())) {
          rethrow;
        }
        unawaited(ErrorTelemetry.logEvent('restore_completed',
            message: 'userId=${userId.substring(0, 8)} status=failed '
                'total_ms=${sw.elapsedMilliseconds} path=singlecall '
                'error=${e.runtimeType}'));
        return RestoreResult.failed(e);
      }

      // ── FAIL-CLOSED validation (H-1/H-2) — extracted to the pure
      // `validatedSnapshotTables` helper so the partial-200 / missing-key /
      // bad-schema fault contract is BEHAVIORALLY pinned
      // (test/sync/restore_single_call_bundle_validation_test.dart). ─────────
      final Map? tables =
          validatedSnapshotTables(resp.status, resp.data);
      if (tables == null) {
        debugPrint('[SyncService._attemptSingleCallRestore] '
            'bundle validation failed (status=${resp.status}) → legacy fallback');
        return null;
      }

      // ── Cancellation + owner re-assert (H-7), BEFORE any Hive write ────
      // A StartMissionBrief/ResumeOnboarding cancel, or a fast account-switch
      // mid-call, must not write user A's bundle into user B's boxes.
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      if (_liveUserId != userId) {
        debugPrint('[SyncService._attemptSingleCallRestore] '
            'owner changed mid-call → cancel (no write)');
        return RestoreResult.cancelled();
      }

      Object? row(String key) => tables[key];

      // ── Apply — SAME order as the legacy A→B→C fan-out ─────────────────
      // Step A (profile + lightweight; workout_plan LAST so the cloud-
      // authoritative scheduled_workouts overlay in Step B is the later
      // writer on schedule_<date> — APK Test #12.9).
      restoreProgressLabel.value = 'Loading profile & plan';
      final swA = Stopwatch()..start();
      await _safeRestoreOp(
          'user_profile',
          _restoreUserProfile(userId,
              preFetched: row('user_profile'),
              preFetchedUsers: row('users')));
      await _safeRestoreOp('user_progress',
          _restoreUserProgress(userId, preFetched: row('user_progress')));
      await _safeRestoreOp(
          'custom_exercises',
          _restoreCustomExercises(userId,
              preFetched: row('user_custom_exercises')));
      await _safeRestoreOp('custom_foods',
          _restoreCustomFoods(userId,
              preFetched: row('user_custom_foods'),
              adoptBaseline: customFoodBaseline));
      await _safeRestoreOp(
          'workout_templates',
          _restoreWorkoutTemplates(userId,
              preFetched: row('workout_templates'), mark: unsentMark));
      await _safeRestoreOp('user_preferences',
          _restoreUserPreferences(userId, preFetched: row('user_preferences')));
      await _safeRestoreOp(
          'workout_plan',
          _restoreScheduleWeeksReported(userId,
              full: true,
              preFetchedPlanRows: row('user_workout_plan') as List?,
              preFetchedWeekRows: row('user_schedule_weeks') as List?));
      swA.stop();
      unawaited(ErrorTelemetry.logEvent('restore_step_done',
          message: 'step=A ms=${swA.elapsedMilliseconds} path=singlecall'));

      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();

      // Step B (bulk history; scheduled_workouts overlays the planned snapshot;
      // schedule_completions runs AFTER scheduled_workouts on schedule_<date>).
      restoreProgressLabel.value = 'Catching up your history';
      final swB = Stopwatch()..start();
      await _safeRestoreOp('workout_logs',
          _restoreWorkoutLogs(userId, since, preFetched: row('workout_logs')));
      await _safeRestoreOp(
          'exercise_logs',
          _restoreExerciseLogs(userId, since,
              preFetchedExercises: row('workout_log_exercises'),
              preFetchedSets: row('workout_log_sets')));
      await _safeRestoreOp('weight_logs',
          _restoreWeightLogs(userId, since, preFetched: row('weight_logs')));
      await _safeRestoreOp('steps_logs',
          _restoreStepsLogs(userId, since, preFetched: row('daily_steps')));
      await _safeRestoreOp(
          'nutrition_logs',
          _restoreNutritionLogs(userId, since,
              preFetched: row('nutrition_logs')),
          ceiling: _nutritionRestoreCeiling);
      await _safeRestoreOp(
          'measurements',
          _restoreMeasurements(userId, since,
              preFetched: row('body_measurements')));
      await _safeRestoreOp('water_logs',
          _restoreWaterLogs(userId, since,
              preFetched: row('water_logs'), mark: unsentMark));
      await _safeRestoreOp('sleep_logs',
          _restoreSleepLogs(userId, since, preFetched: row('sleep_logs')));
      // ⑥ 6-C (R2a P0-A) — readiness is deliberately NOT in the single-call
      // bundle (a missing bundle key would fail-closed the whole fast path
      // platform-wide). So it restores via a standalone network read HERE, on the
      // fast path, before the success return — else readiness is synced-but-never
      // -restored for most reinstalls. One extra read; the C3 speedup is intact.
      // B10: the read was started before the Edge Function call (above). A
      // failed prefetch is reported, then `_restoreReadiness` does its OWN read
      // (no argument = the _kNoInject sentinel; `null` would mean "no rows").
      await _safeRestoreOp(
          'readiness_daily',
          RestoreReadinessPrefetch.consume(
            readinessPrefetch,
            restoreWithRows: (rows) =>
                _restoreReadiness(userId, since, preFetched: rows),
            restoreWithOwnRead: () => _restoreReadiness(userId, since),
            reportFailure: (e, st) =>
                _reportSyncFailure(opType: 'restore_readiness', error: e),
          ));
      await _safeRestoreOp(
          'streaks',
          _restoreStreaks(userId,
              preFetched: row('streaks'), mark: unsentMark));
      await _safeRestoreOp(
          'scheduled_workouts',
          _restoreScheduledWorkouts(userId, since,
              preFetched: row('scheduled_workouts'),
              fetchMark: schedFetchMark,
              mark: unsentMark));
      await _safeRestoreOp(
          'schedule_completions',
          _restoreScheduleCompletions(userId, since,
              preFetched: row('workout_schedule_completions')));
      await _safeRestoreOp('saved_meals',
          _restoreSavedMeals(userId, preFetched: row('user_saved_meals')));
      await _safeRestoreOp(
          'coach_interactions',
          _restoreCoachInteractions(userId, since,
              preFetched: row('ai_coach_interactions')));
      await _safeRestoreOp('coach_memory',
          _restoreCoachMemory(userId, preFetched: row('coach_memory')));
      swB.stop();
      unawaited(ErrorTelemetry.logEvent('restore_step_done',
          message: 'step=B ms=${swB.elapsedMilliseconds} path=singlecall'));

      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();

      // Step C (restore-completeness surfaces; freezes AFTER user_progress so
      // the refill-aware merge is the last writer on the `progress` key — H-6).
      restoreProgressLabel.value = 'Finishing up';
      final swC = Stopwatch()..start();
      await _safeRestoreOp(
          'freezes', _restoreFreezes(userId, preFetched: row('freezes')));
      await _safeRestoreOp(
          'notifications_inbox',
          _restoreNotificationsInbox(userId,
              preFetched: row('notifications_inbox')));
      await _safeRestoreOp('saved_diet_plan',
          _restoreSavedDietPlan(userId, preFetched: row('saved_diet_plan')));
      await _safeRestoreOp('rank_promotions',
          _restoreRankPromotions(userId, preFetched: row('rank_promotions')));
      await _safeRestoreOp('referral_codes',
          _restoreReferralCodes(userId, preFetched: row('referral_codes')));
      await _safeRestoreOp(
          'referral_redemptions',
          _restoreReferralRedemptions(userId,
              preFetched: row('referral_redemptions')));
      swC.stop();
      unawaited(ErrorTelemetry.logEvent('restore_step_done',
          message: 'step=C ms=${swC.elapsedMilliseconds} path=singlecall'));

      // ── Subscription refresh — SAME as the legacy path (H-3:
      // `subscriptions` is NOT in the bundle; refreshFromSupabase applies
      // grace-window / payment-in-progress / downgrade-suppression logic). ──
      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      final swSub = Stopwatch()..start();
      try {
        await SubscriptionService.instance.refreshUnlessJustAnswered();
      } catch (e, st) {
        // Non-fatal — keep cached subscription state (legacy posture).
        debugPrint('[SyncService._attemptSingleCallRestore] '
            'subscription refresh error: $e');
        // audit-2026-05-11 H-42 — telemetry pair (untagged sibling of the
        // legacy-path variant above). skipServerPost:true (B2a-2b dual-write
        // fix, diagnose — see docs/diagnoses/): _reportSyncFailure below is
        // the canonical client_errors writer.
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'sync_service_single_call_sub_refresh',
            skipServerPost: true));
        unawaited(_reportSyncFailure(
            opType: 'subscription_refresh_on_restore', error: e));
      }
      swSub.stop();
      unawaited(ErrorTelemetry.logEvent('restore_step_done',
          message: 'step=sub ms=${swSub.elapsedMilliseconds} path=singlecall'));

      if (restoreAbortedFor(userId)) return RestoreResult.cancelled();
      sw.stop();
      return _finishRestore(userId, sw, 'singlecall');
    } catch (e, st) {
      // ANY throw → FAULT. Signal the caller to run the verbatim legacy path
      // THIS pass (H-2 fail-closed; the legacy ops are individually idempotent
      // and additive/local-wins, so they heal any partial single-call write).
      sw.stop();
      debugPrint('[SyncService._attemptSingleCallRestore] fault → '
          'legacy fallback: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_single_call_restore_fault'));
      return null;
    }
  }

  /// FAIL-CLOSED validation of the `restore-user-snapshot` bundle (plan §2/§5,
  /// H-1/H-2). Returns the `tables` map ONLY for a complete, well-formed bundle;
  /// returns `null` for ANY fault — a non-200 status, non-Map `data`, an
  /// unrecognised `schema_version`, a non-Map `tables`, or ANY of the 29 expected
  /// keys ABSENT. A partial bundle must NEVER be written as a complete restore;
  /// `null` makes the caller fall through to the verbatim legacy fan-out. A
  /// present key with a null/`[]` value is a legitimately-empty table, NOT a
  /// fault. Pure + `@visibleForTesting` so the fail-closed contract is pinned by
  /// a behavioral test rather than a source-grep (feedback_source_grep_false_confidence).
  @visibleForTesting
  ///
  /// OI-530: the request always asks for the week rows ([kSingleCallRestoreBody]),
  /// so the two week-row keys must ALSO be present AND be lists (an Edge
  /// Function that predates the flag omits them: the legacy restore runs,
  /// which reads the week rows itself).
  static Map? validatedSnapshotTables(int status, Object? data) {
    if (status != 200) return null;
    if (data is! Map) return null;
    if (data['schema_version'] != 1) return null;
    final tables = data['tables'];
    if (tables is! Map) return null;
    for (final key in _kSingleCallBundleKeys) {
      if (!tables.containsKey(key)) return null; // ABSENT key = partial = fault
    }
    for (final key in singleCallWeekRowKeys) {
      if (tables[key] is! List) return null;
    }
    return tables;
  }

  /// The single-call request body (OI-530): asks `restore-user-snapshot` for
  /// the week rows.
  @visibleForTesting
  static const Map<String, Object> kSingleCallRestoreBody = {'week_rows': true};

  /// The bundle keys `restore-user-snapshot` adds for `week_rows: true`
  /// (restore_reads.ts WEEK_ROW_READS), required on every response.
  static const List<String> singleCallWeekRowKeys = <String>[
    'user_schedule_weeks',
    'user_workout_plan',
  ];

  /// The canonical single-call bundle keys, exposed so the fail-closed validation
  /// behavioral test asserts against the SAME source of truth the EF + validator
  /// use (no hard-coded copy that could drift).
  @visibleForTesting
  static List<String> get singleCallBundleKeys =>
      List<String>.unmodifiable(_kSingleCallBundleKeys);

  /// C3 single-call restore — the 29 table keys the `restore-user-snapshot`
  /// bundle MUST carry (H-2 fail-closed: an ABSENT key is a fault → legacy
  /// fallback; a present null/[] value is a legitimately-empty table). Keys are
  /// the cloud table names as emitted by the EF (NOT the Hive/`_restoreX`
  /// names). `subscriptions` is intentionally excluded (H-3).
  static const List<String> _kSingleCallBundleKeys = <String>[
    // LIST-valued (array of rows; limit-1 reads serialize as a 0/1-element array)
    'user_profile',
    'user_progress',
    'user_preferences',
    'workout_plan',
    'workout_templates',
    'user_custom_exercises',
    'user_custom_foods',
    'workout_logs',
    'workout_log_exercises',
    'workout_log_sets',
    'workout_schedule_completions',
    'weight_logs',
    'daily_steps',
    'nutrition_logs',
    'body_measurements',
    'water_logs',
    'sleep_logs',
    'streaks',
    'scheduled_workouts',
    'user_saved_meals',
    'ai_coach_interactions',
    'notifications_inbox',
    'rank_promotions',
    'referral_redemptions',
    // OBJECT-valued (single object or null from a maybeSingle/limit-1)
    'users',
    'coach_memory',
    'freezes',
    'saved_diet_plan',
    'referral_codes',
  ];

  // ── Fitness Summary Sync (rolling-context → Hive) ───────────

  /// `checkAndSync` itself cannot run in a test.
  @visibleForTesting
  Future<void> pullFitnessSummaryForTest(String userId) =>
      _syncFitnessSummary(userId);

  /// Fetches the latest fitness_summary from user_daily_snapshots
  /// and writes it to coachBox. Updated nightly by rolling-context cron.
  /// It asks as that job does (`readSummarySoFar`): the newest up to today that
  /// says something. A user can write their own row: one of tomorrow, a blank
  /// one or a number would hide every real summary behind it (OI-748).
  Future<void> _syncFitnessSummary(String userId) async {
    try {
      final rows = await _supabase.client
          .from('user_daily_snapshots')
          .select('snapshot_json')
          .eq('user_id', userId)
          .lte('snapshot_date', istTodayStr())
          .not('snapshot_json->>fitness_summary', 'is', null)
          .neq('snapshot_json->>fitness_summary', '')
          .order('snapshot_date', ascending: false)
          .limit(5);

      // Another account may have signed in while the answer was on its way.
      if (ownerChangedSince(userId)) return;
      for (final row in rows) {
        final summary = (row['snapshot_json'] as Map?)?['fitness_summary'];
        if (summary is String && summary.trim().isNotEmpty) {
          await _hive.coachBox.put('fitness_summary', summary);
          break;
        }
      }
    } catch (e, st) {
      debugPrint('[SyncService._syncFitnessSummary] $e');
      // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
      // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
      // _reportSyncFailure below is the canonical client_errors writer.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_if_6', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'sync_fitness_summary', error: e);
      } catch (_) {}
    }
  }

  // ── Cross-Channel Sync (cloud → Hive) ─────────────────────────

  /// Pulls logs from Supabase that were created in the last 24 hours
  /// by another client of the account. Merges into local Hive
  /// without overwriting existing entries.
  ///
  /// OI-348 walk B1 hotfix (Landing 1a-i, diagnose `b1d2a8`): the NUTRITION
  /// leg is off. It wrote each cloud meal row under its cloud UUID with no
  /// items, next to this device's own `nlog_` row for the same meal, and every
  /// whole-box nutrition reader counted both (every meal of the last 24 h
  /// twice). [kRestoreNutritionLaunchPullKey] runs it again (old path kept
  /// verbatim, CLAUDE.md §4.6). Before the legs, the copies it already wrote
  /// are removed once per user ([_cleanupNutritionPullCopies], never throws).
  Future<void> pullRecentCrossChannelLogs() =>
      _pullRecentCrossChannelLogsFor(null);

  /// Test seam: the stub harness has no auth session, so the public method
  /// returns before doing anything; this runs the same body for [userId].
  @visibleForTesting
  Future<void> pullRecentCrossChannelLogsForUser(String userId) =>
      _pullRecentCrossChannelLogsFor(userId);

  Future<void> _pullRecentCrossChannelLogsFor(String? userIdOverride) async {
    try {
      final userId = userIdOverride ?? _supabase.currentUser?.id;
      if (userId == null) return;

      // Awaited BEFORE the legs; it catches everything itself, so a failing
      // cleanup never skips the weight and measurement legs.
      await _cleanupNutritionPullCopies(userId);

      final since =
          DateTime.now().subtract(const Duration(hours: 24)).toIso8601String();
      // OI-348 Landing 1a-ii (§4.6): in new mode the old leg never runs,
      // whatever the switch says; the slot pull replaces it.
      final nutritionLegOn =
          _hive.configBox.get(kRestoreNutritionLaunchPullKey) == true &&
              !_nslot.newMode;

      await Future.wait(
        [
          _safeRestoreOp('pull_weight', _pullWeightLogs(userId, since)),
          if (nutritionLegOn)
            _safeRestoreOp('pull_nutrition', _pullNutritionLogs(userId, since)),
          _safeRestoreOp('pull_measurements', _pullMeasurements(userId, since)),
        ],
        eagerError: false,
      );
    } catch (e, st) {
      // Offline or error — silently skip.
      debugPrint('[SyncService.pullRecentCrossChannelLogs] $e');
      // audit-2026-05-11 H-42 — telemetry pair. skipServerPost:true
      // (B2a-2b dual-write fix, diagnose — see docs/diagnoses/):
      // _reportSyncFailure below is the canonical client_errors writer.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_pull_recent_cross_channel_logs',
          skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'pull_cross_channel_logs', error: e);
      } catch (_) {}
    }
  }

  Future<void> _pullWeightLogs(String userId, String since) async {
    final res = await _supabase.client
        .from('weight_logs')
        .select()
        .eq('user_id', userId)
        .gte('created_at', since);

    final rows = res;
    final healthBox = _hive.healthBox;
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row as Map);
      final date = map['date'] as String? ?? '';
      final key = 'weight_$date';
      // Skip if already exists locally (Hive-first wins)
      if (healthBox.get(key) != null) continue;
      await healthBox.put(key, {
        'type': 'weight_log',
        'date': date,
        'weight_kg': map['weight_kg'],
        'created_at': map['created_at'],
        'source': 'cloud_pull',
      });
    }
  }

  Future<void> _pullNutritionLogs(String userId, String since) async {
    final res = await _supabase.client
        .from('nutrition_logs')
        .select()
        .eq('user_id', userId)
        .gte('created_at', since);

    final rows = res;
    final nutritionBox = _hive.nutritionBox;
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row as Map);
      final id = map['id'] as String? ?? '';
      // Skip if already exists locally
      if (nutritionBox.get(id) != null) continue;
      await nutritionBox.put(id, {
        ...map,
        'source': map['source'] ?? 'cloud_pull',
      });
    }
  }

  Future<void> _pullMeasurements(String userId, String since) async {
    final res = await _supabase.client
        .from('body_measurements')
        .select()
        .eq('user_id', userId)
        .gte('created_at', since);

    final rows = res;
    final healthBox = _hive.healthBox;
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row as Map);
      final date = map['date'] as String? ?? '';
      final key = 'measurement_$date';
      // Merge — don't overwrite if exists (individual fields may differ)
      final existing = healthBox.get(key);
      if (existing is Map) {
        // Only fill in sites that are null locally (measurement_push_rules.dart).
        final merged =
            mergeCloudSitesIntoLocal(Map<String, dynamic>.from(existing), map);
        await healthBox.put(key, merged);
      } else {
        await healthBox.put(key, {
          ...map,
          'source': 'cloud_pull',
        });
      }
    }
  }

  // ── Private Push Helpers ────────────────────────────────────

  /// Plan A A-5: normalize the per-set list across legacy `sets_detail`
  /// (had explicit `set_number`) and the new WorkoutWriteService `sets`
  /// shape (ordinal — set_number derived from index + 1).
  ///
  /// Returns a list of maps where each entry has at least `set_number`,
  /// `weight_kg`, `reps`. May also include `duration_seconds`,
  /// `duration_sec`, `distance_km`. Empty list → no per-set data
  /// available (fall back to summary-only).
  List<Map<String, dynamic>> _resolvePerSetList(Map<String, dynamic> log) {
    // Prefer legacy `sets_detail` (often has explicit set_number).
    // APK Test #12.2 / Task #7 — defensively stamp set_number from
    // index+1 if the entry lacks it. Cloud audit revealed users with
    // 33 workout_log_exercises rows but 0 workout_log_sets rows: the
    // per-set projection downstream filters entries with null
    // set_number, and pre-Test-#6 sets_detail entries may not carry
    // an explicit set_number. Stamping here unblocks per-set sync.
    final detail = log['sets_detail'];
    if (detail is List && detail.isNotEmpty) {
      final out = <Map<String, dynamic>>[];
      var idx = 0;
      for (final s in detail) {
        if (s is! Map) continue;
        final m = Map<String, dynamic>.from(s);
        if (m['set_number'] == null) {
          m['set_number'] = idx + 1;
        }
        out.add(m);
        idx += 1;
      }
      if (out.isNotEmpty) return out;
    }
    // Fallback to the new WorkoutWriteService shape: `sets` list of
    // {weight_kg, reps, duration_sec?, logged_at_ms} maps. Stamp
    // `set_number` from the array index (1-based).
    final newSets = log['sets'];
    if (newSets is List && newSets.isNotEmpty) {
      final out = <Map<String, dynamic>>[];
      for (var i = 0; i < newSets.length; i++) {
        final s = newSets[i];
        if (s is! Map) continue;
        final m = Map<String, dynamic>.from(s);
        m['set_number'] = i + 1;
        out.add(m);
      }
      return out;
    }
    return const [];
  }

  /// Public wrapper for [_reportSyncFailure] so other modules (e.g. the
  /// onboarding flow's custom catch block) can emit `client_errors`
  /// telemetry through the same code path.
  Future<void> reportSyncFailure({
    required String opType,
    required Object error,
    int retryCount = 0,
  }) => _reportSyncFailure(
        opType: opType,
        error: error,
        retryCount: retryCount,
      );

  /// Wraps a restore/sync future so one table failure cannot abort the others
  /// in a [Future.wait] call.
  ///
  /// On failure the error is logged locally and reported to `client_errors`
  /// via [_reportSyncFailure] with `opType = 'restore_<label>'`. The wrapper
  /// always completes normally so that `eagerError: false` propagation still
  /// works correctly (any remaining tasks in the wait list continue).
  //
  // ⚠ The blank-ish separator above is load-bearing: a contiguous run of `///`
  // lines is ONE doc comment attached to the NEXT declaration. Without it the
  // _safeRestoreOp doc above would silently re-attach to restoreOpTimeout and
  // _safeRestoreOp would have none (B-pass finding 5).

  /// Per-op ceiling for a single restore step.
  ///
  /// Until 2026-08-07 there was NO timeout anywhere in the restore chain —
  /// verified by `grep -c '\.timeout('` returning 0 for sync_service.dart,
  /// supabase_service.dart AND auth_session_bootstrapper.dart. One wedged
  /// Supabase call therefore blocked the entire ~30-op fan-out forever and
  /// RestoringScreen sat on "Pulling your dispatch" indefinitely (founder,
  /// 2026-08-05). The screen's 15s/30s timers are pure UI and were never wired
  /// to restore progress, so they could not end it either.
  ///
  /// Deliberately generous: this is a ceiling that unsticks a WEDGED call, not
  /// a latency budget — a genuinely slow op on a bad Indian mobile connection
  /// must still be allowed to finish. Note a Dart `.timeout()` does NOT cancel
  /// the underlying request; it frees the AWAITER so the chain can move on,
  /// which is exactly what was needed here.
  ///
  /// Kill-switch: `configBox['disable_restore_op_timeout'] = true` restores the
  /// verbatim unbounded await (§4.6 — the old path stays reachable).
  ///
  /// Diagnose b7e4c1.
  static const Duration restoreOpTimeout = Duration(seconds: 45);

  /// The same ceiling for background work behind the [RequestGate] (scale phase
  /// 2a). Such an op waits in line too, so this is only a backstop: every request
  /// has its own limit from the moment it is sent, and one for the wait.
  static const Duration gatedRestoreOpTimeout = Duration(minutes: 5);

  static bool get _restoreOpTimeoutEnabled {
    try {
      return HiveService.instance.configBox.get('disable_restore_op_timeout') !=
          true;
    } catch (_) {
      return true; // no Hive (pure unit test) → safe default: bounded
    }
  }

  bool get _restoreOpDoneFilterDisabled {
    try {
      return _hive.configBox.get('disable_restore_op_done_filter') == true;
    } catch (_) {
      return false;
    }
  }

  /// Applies the [restoreOpTimeout] ceiling to a single restore step.
  ///
  /// Extracted so the ceiling is unit-testable under `fakeAsync` without a
  /// live Supabase fan-out or a Hive box — `_safeRestoreOp` itself cannot be
  /// driven from a unit test (it reports through ErrorTelemetry and
  /// `_reportSyncFailure`). Pinned by
  /// restore_op_timeout_behavioral_test.dart. Diagnose b7e4c1.
  @visibleForTesting
  static Future<void> applyRestoreCeiling(
    Future<void> task, {
    required bool enabled,
  }) =>
      enabled
          ? task.timeout(RequestGate.waitsHere
              ? gatedRestoreOpTimeout
              : restoreOpTimeout)
          : task;

  /// The telemetry `reason` a failed restore step is reported under.
  ///
  /// A wedge and a 4xx are NOT the same event: the wedge class is what hung
  /// RestoringScreen forever while leaving no trace at all, so it gets its own
  /// reason and stays countable in `client_errors`. Diagnose b7e4c1.
  @visibleForTesting
  static String restoreFailureReason(Object error) => error is TimeoutException
      ? 'sync_service_restore_op_timeout'
      : 'sync_service_safe_restore_op';

  /// Wraps a restore/sync future so one table failure cannot abort the others
  /// in a [Future.wait] call.
  ///
  /// On failure the error is logged locally and reported to `client_errors`
  /// via [_reportSyncFailure] with `opType = 'restore_<label>'`. The wrapper
  /// always completes normally so that `eagerError: false` propagation still
  /// works correctly (any remaining tasks in the wait list continue) — that
  /// invariant is what lets the ~30-op fan-out survive a single failing op, so
  /// do not make this method rethrow.
  ///
  /// The catch reports via BOTH [ErrorTelemetry.recordNonFatal] (Crashlytics
  /// only, via `skipServerPost: true`, real stack trace) AND
  /// [_reportSyncFailure] (the canonical `client_errors` writer) — audit
  /// 2026-05-11 H-42's "telemetry pair" shape, corrected 2026-09-27 (B2a-2b
  /// dual-write fix, diagnose — see docs/diagnoses/): it used to ALSO
  /// double-post to `client_errors`, since `recordNonFatal` posted there by
  /// default too. Now exactly one `client_errors` row lands per failure.
  Future<void> _safeRestoreOp(String label, Future<void> task,
      {bool ceiling = true}) async {
    // Bug 2026-05-19 (A1 telemetry) — wrap with Stopwatch so client_errors
    // can answer "which restore op is the long pole." LOW-priority op_type
    // emitted on success; failure path keeps the pre-existing error report.
    final sw = Stopwatch()..start();
    try {
      await applyRestoreCeiling(task,
          enabled: _restoreOpTimeoutEnabled && ceiling);
      sw.stop();
      // closes-diagnose e5b2a9 — only SLOW ops earn a row (kill-switch
      // `disable_restore_op_done_filter` restores log-everything).
      if (shouldLogRestoreOpDone(sw.elapsed,
          alwaysLog: _restoreOpDoneFilterDisabled)) {
        unawaited(ErrorTelemetry.logEvent(
          'restore_op_done',
          message: 'op=$label ms=${sw.elapsedMilliseconds}',
        ));
      }
    } catch (e, st) {
      sw.stop();
      // A timeout is reported under its own reason. It is NOT the same event as
      // a 4xx/5xx/parse failure — it means the op WEDGED, which is the class
      // that used to hang the restore screen forever and left no trace at all.
      // Keeping it distinguishable is what makes "which op wedges, and how
      // often" answerable from client_errors instead of guessable.
      final timedOut = e is TimeoutException;
      debugPrint('[sync/restore] $label '
          '${timedOut ? "TIMED OUT" : "failed"}: $e (${sw.elapsedMilliseconds}ms)');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: restoreFailureReason(e), skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_$label', error: e);
      } catch (_) {}
    }
  }

  // ── Telemetry failure queue ─────────────────────────────────
  // When _reportSyncFailure itself fails (network error, 5xx, etc.) the failure
  // was previously silently dropped. The queue below persists up to 50 entries
  // in syncBox and drains them on the next checkAndSync call (app launch).

  static const String _telemetryQueueKey = 'pending_telemetry_failures';
  static const int _telemetryQueueMax = 50;

  late final TelemetryResendQueue _resendQueue = TelemetryResendQueue(
    box: () => _hive.syncBox,
    storageKey: _telemetryQueueKey,
    maxEntries: _telemetryQueueMax,
    liveUserId: () => _liveUserId,
    prepare: () => _supabase.ensureFreshToken(),
    send: _sendQueuedReport,
    currentClientVersion: _currentClientVersion,
    platform: _currentPlatform,
  );

  /// Enqueues a failed telemetry report so it can be retried on next launch.
  /// Last-resort — all exceptions are swallowed to prevent infinite recursion.
  Future<void> _enqueueTelemetryFailure(
      String opType, Object error, TelemetryFailureOrigin origin) async {
    if (SyncFlags.telemetryResendFixEnabled) {
      await _resendQueue.enqueue(opType, error, origin);
      return;
    }
    // Kill switch engaged: the pre-OI-559 body.
    try {
      final queue =
          (_hive.syncBox.get(_telemetryQueueKey) as List?)?.cast<Map>().toList() ??
              [];
      // h6F2: redact before the 500-char cut, so the queued copy at rest is
      // clean too (the drain re-sends it through _reportSyncFailure).
      final msg = ErrorTelemetry.redactRowValues(error.toString());
      queue.insert(0, {
        'op_type': opType,
        'error': msg.substring(0, msg.length.clamp(0, 500)),
        'queued_at': DateTime.now().toIso8601String(),
      });
      // Cap at max to prevent unbounded Hive growth on persistent failures.
      while (queue.length > _telemetryQueueMax) {
        queue.removeLast();
      }
      await _hive.syncBox.put(_telemetryQueueKey, queue);
    } catch (_) {
      // Last-resort — truly silent.
    }
  }

  /// One queued report, posted directly: it must not go back through
  /// [_reportSyncFailure], which would queue a second copy of it.
  Future<Object?> _sendQueuedReport(Map<String, dynamic> body) async {
    await _supabase.ensureFreshToken();
    final response = await _supabase.client.functions
        .invoke('log-client-error', body: body);
    return response.data;
  }

  /// Sends the queued reports again, oldest first (OI-559,
  /// [TelemetryResendQueue]). An entry is removed once the server inserted it.
  ///
  /// Called fire-and-forget from [checkAndSync] on every app launch.
  Future<void> drainTelemetryQueue() async {
    if (SyncFlags.telemetryResendFixEnabled) {
      await _resendQueue.drain();
      return;
    }
    // Kill switch engaged: the pre-OI-559 body.
    final queue =
        (_hive.syncBox.get(_telemetryQueueKey) as List?)?.cast<Map>().toList() ??
            [];
    if (queue.isEmpty) return;

    final remaining = <Map>[];
    for (final entry in queue) {
      try {
        await _reportSyncFailure(
          opType: (entry['op_type'] as String?) ?? 'unknown',
          error: (entry['error'] as String?) ?? 'unknown',
        );
        // Success — don't re-add to remaining.
      } catch (_) {
        remaining.add(entry); // Still failing — keep for next attempt.
      }
    }
    await _hive.syncBox.put(_telemetryQueueKey, remaining);
  }

  @visibleForTesting
  Future<void> debugReportSyncFailure(String opType, Object error) =>
      _reportSyncFailure(opType: opType, error: error);

  @visibleForTesting
  Future<void> debugSendDeadLetterTelemetry(PendingSyncOp op) =>
      _sendDeadLetterTelemetry(op);

  /// Fire-and-forget telemetry for a sync failure. Sends one row to
  /// `client_errors` via the `log-client-error` Edge Function so we stop
  /// being blind to payload-rejection failures in prod.
  ///
  /// APK Test #12.7 — also forwards to ErrorTelemetry.recordNonFatal so
  /// every sync failure gets a Crashlytics non-fatal record in addition
  /// to the `client_errors` row. This is the single funnel — every
  /// `catch (e) { _reportSyncFailure(...) }` in this file inherits the
  /// Crashlytics leg without per-callsite edits.
  Future<void> _reportSyncFailure({
    required String opType,
    required Object error,
    int retryCount = 0,
  }) async {
    // b4e7a1 — FIRST, before any await: the restore failure collector (a no-op
    // outside a `restoreFromCloudForUser` zone; total, never throws).
    RestoreFailureCollector.note(opType);
    _passGaps++;
    // OI-559: who and when, read before any await.
    final origin = _resendQueue.captureOrigin(retryCount: retryCount);
    // closes-diagnose e5b2a9 — single funnel for every push AND restore
    // failure. Tell the retry controller, which accepts only outage-shaped
    // PUSH failures.
    final acceptedBefore = SyncRetryController.instance.retryableFailureSeq;
    try {
      SyncRetryController.instance.noteFailure(error, opType: opType);
    } catch (_) {}
    if (SyncRetryController.instance.retryableFailureSeq != acceptedBefore) {
      await _setSweepOwed(true);
    }
    // Crashlytics ONLY here (diagnose — see docs/diagnoses/, B2a-2b).
    // Pre-fix this ALSO posted its own separate log-client-error row via
    // recordNonFatal's server leg, so every sync failure inserted TWO
    // client_errors rows for the one event (comment here used to call
    // that "idempotent dual posting" — two distinct INSERTs are not
    // idempotent, they are two rows, with different retry_count values
    // since recordNonFatal always sends 0). skipServerPost:true leaves
    // Crashlytics coverage intact and defers to the retry-queue-integrated
    // POST below, which is the canonical client_errors writer.
    // Stack is unavailable here (this function takes Object only); pass
    // null and let Crashlytics auto-capture.
    unawaited(ErrorTelemetry.recordNonFatal(error, null,
        reason: opType, skipServerPost: true));

    try {
      final code = error.runtimeType.toString();
      // Truncate to keep the Edge Function request body reasonable — some
      // PostgrestException messages include the full echoed row which can
      // be several KB on user_profile.
      // Hermes h6F2 (diagnose e8c3a1): that echoed row is USER DATA — a
      // failed ai_coach_interactions upsert carried the raw chat text into
      // client_errors. Redact before truncating (the cap can cut the suffix
      // the redactor anchors on).
      var message = ErrorTelemetry.redactRowValues(error.toString());
      if (message.length > 2000) {
        message = '${message.substring(0, 2000)}…(truncated)';
      }
      // Batched (plan scale1-telemetry-batching): the queue is persisted and
      // resends by itself, so nothing below runs for a row it takes.
      if (ErrorTelemetry.batcher?.offer(
            opType: opType,
            kind: TelemetryKind.error,
            errorCode: code,
            message: message,
            retryCount: retryCount,
            clientVersion: _currentClientVersion(),
            platform: _currentPlatform(),
            uid: origin.uid,
          ) ??
          false) {
        return;
      }
      // BUG-C (d3a1c7): refresh before the authed EF invoke (stale-token 401
      // was dropping failure telemetry into the void).
      await _supabase.ensureFreshToken();
      await _supabase.client.functions.invoke(
        'log-client-error',
        body: {
          'error_code': code,
          'error_message': message,
          'op_type': opType,
          'retry_count': retryCount,
          'client_version': _currentClientVersion(),
          'platform': _currentPlatform(),
        },
      );
    } catch (_) {
      // Telemetry call itself failed — enqueue for next-launch retry so no
      // failure is silently dropped. _enqueueTelemetryFailure is truly silent.
      await _enqueueTelemetryFailure(opType, error, origin);
    }
  }

  /// Immediately pushes all saved meals to Supabase `user_saved_meals`, including
  /// the updated `times_used` counter.
  ///

  /// True if `v` is a non-null, non-empty-string value.
  /// PostgREST rejects `""` for strict-typed columns (date, time, timestamptz,
  /// numeric) with "invalid input syntax" — callers must omit the field
  /// entirely rather than send the empty string.
  static bool _hasValue(dynamic v) {
    if (v == null) return false;
    if (v is String && v.trim().isEmpty) return false;
    return true;
  }

  /// True if `v` is a finite number. Excludes empty strings, NaN, and
  /// infinities that would otherwise corrupt an integer/numeric column.
  static bool _hasNumber(dynamic v) {
    if (v == null) return false;
    if (v is! num) return false;
    if (v is double && (v.isNaN || v.isInfinite)) return false;
    return true;
  }

  /// Unit 3b (OI-45 cross-device half, e6b9c4) — stamps the cloud-returned
  /// `streak_progress_version` into the local `progress` map after a
  /// successful `update_streak_progress` / `update_user_progress_snapshot`
  /// RPC call, so the NEXT call on either RPC has the right expected_version.
  /// Shared by both `syncFreezes` and `_syncUserProgress` — they push
  /// disjoint column sets but share ONE whole-row version counter (one row
  /// per user), so either RPC's returned version is equally authoritative.
  /// Sync (matches the established "Hive write is sync" pattern in
  /// `streak_progress_service.dart`); does a fresh `get` right before the
  /// `put` rather than reusing a caller's earlier snapshot, so a concurrent
  /// same-device write landed in between isn't clobbered.
  ///
  /// Hermes C1/C5/C6 (2026-07-30): [userId] must match the caller's own
  /// identity — checked against the LIVE session owner right before the
  /// write (not just at call time, several awaits earlier) so a
  /// sign-out/sign-in-as-different-user race can't land this device's stamp
  /// into a different account's box (Hermes L15). Creates the `progress`
  /// map instead of no-op'ing when absent — `pushOnboardingProgressSnapshot`
  /// and `_replayPendingOnboardingSync` both explicitly declare a missing
  /// map a supported state, so silently dropping the version here left
  /// every later writer starting from `expectedVersion = 0` against a cloud
  /// version the server had already advanced (Hermes C1 — L1/L11/L34/L37
  /// independently converged on this). Only writes when [newVersion] is
  /// strictly greater than whatever is already stamped — 3 overlapping
  /// same-device writers (routine; 5+ call sites fire
  /// `unawaited(syncFreezes())` / `_syncUserProgress`) could otherwise
  /// regress an already-newer stamp (Hermes C6).
  static void _stampProgressVersion(int newVersion, {required String userId}) {
    if (HiveUserSession.currentOwnerFullId != userId) return;
    final box = HiveService.instance.userBox;
    final progress = box.get('progress');
    final p = progress is Map
        ? Map<String, dynamic>.from(progress)
        : <String, dynamic>{};
    final existingVersion =
        (p['streak_progress_version'] as num?)?.toInt() ?? 0;
    if (newVersion <= existingVersion) return;
    p['streak_progress_version'] = newVersion;
    box.put('progress', p);
  }

  /// Merges two already-built RPC-param maps key-by-key, preferring
  /// [preferred]'s value for any key where it is non-null, else falling
  /// back to [fallback]'s value for that same key (B-pass round-3,
  /// 2026-07-30). Used by `_retrySyncUserProgressOnceAfterConflict`
  /// (sync_profile.dart) to combine a fresh-Hive rebuild with the caller's
  /// original params: some fields Hive's `progress` map doesn't carry for
  /// every caller (e.g. `detected_experience_level` for the onboarding-
  /// time explicit-params path — see that method's own comment), and an
  /// all-or-nothing swap would silently regress those to NULL instead of
  /// keeping the real value the original attempt already had. Safe against
  /// every field the progress-snapshot RPC accepts because its SQL treats
  /// a NULL param as "no fresher info, don't touch this column" (COALESCE)
  /// for all of them — none of these params is ever meant to mean
  /// "actively clear this column" — so "prefer non-null" can never
  /// suppress an intentional clear that doesn't exist in the first place.
  /// Pure + `@visibleForTesting` so this is pinned by a behavioral test
  /// rather than a source-grep (feedback_source_grep_false_confidence —
  /// the ORIGINAL version of this exact retry-rebuild fix was itself only
  /// source-grep-tested, and the test didn't catch the silent-drop bug
  /// this function fixes).
  @visibleForTesting
  static Map<String, dynamic> mergeRpcParamsPreferringNonNull(
      Map<String, dynamic> preferred, Map<String, dynamic> fallback) {
    final merged = <String, dynamic>{};
    for (final key in fallback.keys) {
      merged[key] = preferred[key] ?? fallback[key];
    }
    return merged;
  }

  // ── Paginated Fetch Helper ──────────────────────────────────

  /// Fetches all rows from a Supabase table using offset-based pagination.
  /// Replaces hardcoded `.limit(5000)` to support full-history restore.
  /// Safety ceiling: 50,000 rows per table to prevent runaway fetches.
  ///
  /// [tieBreak] (diagnose c7e2a9, Slice B2): extra ORDER BY columns appended
  /// after [orderBy], each with an explicit `ascending: false` (the primary
  /// stays descending, the Dart client's own default, now written out). The
  /// LAST column MUST be unique per row (`id`; `date` for `readiness_daily`,
  /// whose primary key is `(user_id, date)`): with a non-unique sort key two
  /// page requests can return tied rows in different orders and skip or
  /// duplicate a row across the page seam. Empty (the default, and always
  /// when `disable_restore_paging_fix` is set) is the pre-fix single-column
  /// order.
  ///
  /// The loop still stops on a SHORT page, which is right only while the
  /// server's `db-max-rows` equals [pageSize] (1000 on this project, measured
  /// 2026-10-06; `_shared/paged_fetch.ts` documents the hazard of a lower
  /// cap). `test/sync/restore_legacy_paging_behavioral_test.dart` DOCUMENTS the
  /// assumption by showing what a lower cap does here (one page, the rest
  /// lost); it cannot DETECT a lowered cap, because the cap is a platform
  /// setting the client never reads. Stopping on an EMPTY page instead (as the
  /// Edge Function's `paged_fetch.ts` does) was not adopted: it costs one extra
  /// request on every read of the fallback path (about eleven), and it would
  /// loop to the 50,000-row ceiling on any stub that answers a table with the
  /// same non-empty rows whatever the offset (no existing test does that to a
  /// `_fetchAllRows` table today). If the cap is ever lowered, change this loop
  /// and that test together; `paged_fetch.ts` documents a cap-independent stop
  /// that needs no extra request (`Prefer: count=exact` answers 206 with the
  /// total in `Content-Range`).
  Future<List<Map<String, dynamic>>> _fetchAllRows(
    String table,
    String userId, {
    String? dateColumn,
    String? since,
    String orderBy = 'created_at',
    int pageSize = 1000,
    String? selectColumns,
    List<String> tieBreak = const <String>[],
  }) async {
    const maxRows = 50000;
    final ties = SyncFlags.restorePagingFixEnabled ? tieBreak : const <String>[];
    final results = <Map<String, dynamic>>[];
    int offset = 0;
    while (true) {
      var query = _supabase.client
          .from(table)
          .select(selectColumns ?? '*')
          .eq('user_id', userId);
      if (dateColumn != null && since != null) {
        query = query.gte(dateColumn, since);
      }
      var ordered = query.order(orderBy, ascending: false);
      for (final column in ties) {
        ordered = ordered.order(column, ascending: false);
      }
      final rows = await ordered.range(offset, offset + pageSize - 1);
      for (final row in rows) {
        results.add(Map<String, dynamic>.from(row as Map));
      }
      if (rows.length < pageSize) break; // last page
      offset += pageSize;
      if (results.length >= maxRows) {
        debugPrint('[SyncService._fetchAllRows] Hit $maxRows ceiling for $table');
        // A restore that stopped at the ceiling is not a complete restore:
        // say so where the founder can see it (LOW priority, table name only).
        unawaited(ErrorTelemetry.logEvent('restore_row_ceiling_hit',
            message: table));
        break;
      }
    }
    return results;
  }

  // ── Private Restore Helpers (Cloud → Hive) ──────────────────

  // ── Restore: Water, Sleep, Streaks ──────────────────────────

  // ── Sync: Workout Plan + User Progress ─────────────────────

  // ── Gap 1+2: Workout Templates + Template Exercises ─────────

  // ── Gap 3: Scheduled Workouts ──────────────────────────────

  // ── Timestamp helpers ───────────────────────────────────────

  DateTime? _getTimestamp(String key) {
    final raw = _hive.syncBox.get(key);
    if (raw == null) return null;
    return DateTime.tryParse(raw.toString());
  }

  /// Stamps [key] with now, or with [at] when given (the W3 postponement stamps
  /// the first-launch marker time). Spelled without a null-coalescing now
  /// fallback on purpose: Gate G2 (`check_sync_no_now_fallback`) bans it.
  Future<void> _setTimestamp(String key, {DateTime? at}) async {
    var stamp = DateTime.now();
    final given = at;
    if (given != null) stamp = given;
    await _hive.syncBox.put(key, stamp.toIso8601String());
  }
}
