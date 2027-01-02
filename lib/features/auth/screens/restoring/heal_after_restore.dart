part of '../restoring_screen.dart';

/// Obs 4 (2026-06-05): post-restore heals for the background-restore path —
/// runs AFTER the in-flight cloud restore finishes (no concurrent Hive writer),
/// entirely ref-free (singletons) so it survives RestoringScreen disposal.
/// Mirrors the post-restore sequence in `_ensureOwnershipBeforeHome`: key
/// migrators → phase reconciler → weekly refill → bump the home refresh tick.
/// Every step is independently guarded.
///
/// Extracted verbatim from `restoring_screen.dart` (2026-08-10) as a `part` of
/// the same library, so the private name is unchanged and no call site moves.
/// The extraction bought the Gate 43 headroom the Google-OAuth misroute fix
/// needed — that file sat at 791 lines against the 800-line ceiling.
Future<void> _healAfterRestoreInBackground() async {
  // Hermes L34: each step records a non-fatal on failure (mirrors the foreground
  // twin _ensureOwnershipBeforeHome) — a heal that throws in the background must
  // not be a SILENT loss of observability (also surfaces the L27 migrator-race).
  try {
    await ExlogKeyMigrator.runIfNeeded();
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'bg_heal_exlog'));
  }
  try {
    await NlogKeyMigrator.runIfNeeded();
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'bg_heal_nlog'));
  }
  try {
    await SavedMealKeyMigrator.runIfNeeded();
  } catch (e, st) {
    unawaited(
        ErrorTelemetry.recordNonFatal(e, st, reason: 'bg_heal_saved_meal'));
  }
  try {
    // ignore: deprecated_member_use — singleton read in a ref-free bg context
    await PhaseProgressReconciler.reconcile(
        WorkoutScheduleReadService.instance);
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'bg_heal_phase_reconcile'));
  }
  try {
    // ignore: deprecated_member_use — singleton read in a ref-free bg context
    await PlanIntegrityReconciler.reconcile(
        WorkoutScheduleReadService.instance);
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'bg_heal_plan_integrity'));
  }
  await _runL2CustomRepair();
  try {
    // Settle-then-credit (freeze-order-d1): the restore marker is already set
    // here, so the refill runs its own settle pass before the +1.
    StreakProgressService.instance.refillIfNewWeek();
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'bg_heal_refill'));
  }
  try {
    // coach_memory backfill (Obs#3): bg-restore twin of the foreground call in
    // _ensureOwnershipBeforeHome — also AFTER openForUser, ref-free singleton.
    await AiCoachRepository.instance.backfillCoachMemoryIfNeeded();
  } catch (e, st) {
    unawaited(
        ErrorTelemetry.recordNonFatal(e, st, reason: 'bg_heal_coach_memory'));
  }
  try {
    // Defense-in-depth (c5a1f2): rebuild every exercise_log_index_<date> as the
    // UNION of the actual exlog_ keys present — self-heals any index drift from
    // a lost index write (e4a8b1 class) or a rogue writer. Runs AFTER the key
    // migrators above so re-keyed rows are indexed too.
    await WorkoutWriteService.instance.reconcileExlogIndexes();
  } catch (e, st) {
    unawaited(
        ErrorTelemetry.recordNonFatal(e, st, reason: 'bg_heal_exlog_index'));
  }
  // OI-348 B9 (e9a6c1): BEFORE the reckon below, whose tick bump is LAST, so
  // the Profile screen's restore re-seed sees the adopted unit.
  await _runUnitsPrefAdopter(reason: 'bg_heal_units_pref_adopter');
  // b4e7a1 — reckon the streak decay NOW that the restore has settled (the
  // cold-start rollover ran before it and was gated off), THEN notify the
  // (now-mounted) tabs to refresh from the updated Hive. Replaces the bare
  // `bumpRestoreCompleted()`; the bump is the LAST statement inside it, so the
  // repaint sees the already-debited freeze ledger.
  DayRolloverObserver.instance.reckonAndNotifyAfterRestore();
}

/// c3e9a4 (d4b8e1 Batch 0b): removes the customs the removed generator lever L2
/// put into future planned days. Shared by both post-restore paths, after the
/// plan-integrity heal; withheld by the migrator itself until the restore for
/// the current account has settled.
Future<void> _runL2CustomRepair() async {
  try {
    await L2CustomAppendRepairMigrator.runIfNeeded();
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'bg_heal_l2_custom_repair'));
  }
}

/// OI-348 B9 (e9a6c1): moves the legacy device-wide unit into the profile,
/// once per device. Shared by both post-restore paths, each passing its own
/// [reason] so a failure names the path that ran it. The adopter itself waits
/// for a settled restore (the foreground path calls it without checking the
/// restore's result).
Future<void> _runUnitsPrefAdopter({required String reason}) async {
  try {
    await UnitsPrefAdopter.runIfNeeded();
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: reason));
  }
}

/// The reload behind Home's Retry (`RestoreHealth`): the same restore, then the
/// same heal, as the background path of this screen.
Future<void> restoreAndHealForRetry() async {
  final result = await SyncService.instance.restoreFromCloudForUser();
  if (result.reachedEnd) await _healAfterRestoreInBackground();
}

/// b4e7a1 (B-pass reviewer C F1) — runs [heal] (the post-restore heal + streak
/// reckon) once [restore] SUCCEEDS; a failed or cancelled restore never heals
/// (partial Hive state — B-pass F-3). Ref-free, so it survives the screen's
/// disposal.
///
/// Why it exists: `_goHome`'s background-restore branch attaches the heal, but
/// the CONTINUE escape (`_onContinueAnyway`) leaves the screen while the restore
/// started by `_kickoffRestore` is still running, and `_goHome` returns early
/// once the screen is disposed. That cohort's restore could settle the streak
/// marker and still never reckon the idle-day debit (nor run the heals) until a
/// later trigger. The heal steps are idempotent and each is guarded, so a second
/// attach on a mounted screen cannot do harm.
///
/// a4d71c: it ALSO resets the daily usage counters right away (not after the
/// restore), because this escape skips the cold-start rollover that normally
/// does it.
void healAfterRestoreWhenSucceeded(
  Future<RestoreResult>? restore, {
  Future<void> Function() heal = _healAfterRestoreInBackground,
}) {
  // a4d71c: the CONTINUE escape skips the cold-start rollover, and the daily
  // usage-counter reset runs only inside a session now: run it right away, not
  // after the restore (which may never succeed).
  unawaited(DayRolloverObserver.instance.resetUsageCountersInSession());
  if (restore == null) return;
  unawaited(restore.then((result) {
    if (result.reachedEnd) return heal();
  }, onError: (Object _) {}));
}
