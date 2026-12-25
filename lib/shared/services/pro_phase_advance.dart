import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/plan_integrity_reconciler.dart';
import 'package:icanbefitter/core/services/plan_window_reanchor.dart';
import 'package:icanbefitter/core/services/app_events_service.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/utils/gap_policy.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/core/constants/equipment_defaults.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart';

/// Shared PRO next-phase advance — REG-1 fix (a4e2d9).
///
/// A single code path used by BOTH:
///   - the splash silent auto-path (`_autoGenerateNextPhaseForPro`, fired
///     unawaited on app launch), and
///   - the Home/Train `PhaseGeneratingCard` retry CTA — the PRO user's recourse
///     when that silent pass failed or raced (it is fire-and-forget, so a slow
///     or errored generation used to strand a paying user on the FREE
///     `PlanExpiredCard` "go PRO" upsell).
///
/// Reads goal / equipment / days / experience / injuries from the Hive profile
/// (the same inputs onboarding used for Phase 1), generates the next phase IFF
/// the PRO user's current phase has expired, then bumps `user_progress`. Returns
/// `true` iff a new phase was generated (the caller refreshes its providers on
/// `true`).
///
/// This function NEVER swallows errors — it lets them propagate so each caller
/// applies its own handling (splash → `ErrorTelemetry.recordNonFatal`; the card
/// → a retry snackbar + telemetry). The `isPro` / `isPhaseExpired` guards below
/// make it safe to call redundantly: once a phase has been generated,
/// `isPhaseExpired()` is false, so a second call returns `false` without
/// generating again. And the [withPhaseAdvanceLock] mutex closes the narrow
/// concurrency window where the splash's unawaited pass and a card tap could
/// BOTH pass the expiry gate before either writes → a double-generate.
bool _advanceInFlight = false;

/// Single-isolate advance **TRY-lock**, SHARED across every surface that
/// generates or heals a phase — the splash's unawaited pass, the Home/Train
/// `PhaseGeneratingCard` retry CTA, (Unit 3c) `graduation_screen`'s explicit
/// unlock, and `PhaseProgressReconciler.reconcile`. The check+set is atomic (no
/// `await` between them), so two of those can never both proceed to generation.
///
/// **Try-lock, not a queueing mutex** — round-2 review flagged that calling it a
/// "mutex" misleads, because a busy caller is turned away rather than made to
/// wait. That is the right semantic for the three advance surfaces ("somebody is
/// already advancing you — stop"), and the WRONG one for the reconciler, which
/// needs to run eventually; the reconciler therefore supplies its own bounded
/// retry rather than this primitive growing a queue. The required [ifBusy]
/// argument is the signature-level reminder: every caller must decide what
/// "busy" means for it.
///
/// It was module-private and covered only the first two until Unit 3c: the
/// graduation screen ran its own `generateAndSchedule` outside this guard
/// entirely, so a splash pass and a graduation unlock could each generate the
/// SAME phase, the second overwriting the first's `schedule_*` rows and
/// `plan_start` under a user already looking at the plan.
///
/// [ifBusy] is what the caller gets when someone else holds the lock — a value,
/// not an exception, because "somebody is already advancing you" is a normal
/// outcome for every one of these surfaces, not an error.
/// Kill-switch (`configBox`). Set `true` to make [withPhaseAdvanceLock] a
/// pass-through — every caller runs its body, nobody is turned away.
///
/// §4.6 / the platform-tier `feature_flag` requirement in `docs/blast_radius.yaml`.
/// It gates the LOCK ONLY, deliberately, and it is default-OFF-meaning-active —
/// the same `disable_*` shape as `disable_phase_reconciler`,
/// `disable_plan_integrity_reconciler` and `disable_bg_restore`. Two halves,
/// two answers:
///   - The **lock** is the genuinely risky new primitive: round-2 review already
///     found one starvation bug in it (the reconciler's bare try-lock), so a
///     runtime escape hatch for "the lock is wedging a surface in the field" is
///     real value, not ceremony.
///   - The **monotonic guard** ([phaseAdvanceTarget] / [commitPhaseAdvance]) has
///     NO switch. It is pure, cannot deadlock, starve or wedge anything, and the
///     only thing disabling it could achieve is re-enabling the demotion bug
///     this batch exists to fix. A kill-switch whose only effect is to restore a
///     defect is not a safety valve.
const String kDisablePhaseAdvanceLockKey = 'disable_phase_advance_lock';

bool get _lockDisabled {
  try {
    return HiveService.instance.configBox.get(kDisablePhaseAdvanceLockKey) ==
        true;
  } catch (_) {
    // Box not open (pre-boot / test) — the lock stays ACTIVE. Failing closed
    // here is right: an unopened box must not silently disable a guard.
    return false;
  }
}

Future<T> withPhaseAdvanceLock<T>(
  Future<T> Function() body, {
  required T ifBusy,
}) async {
  if (_lockDisabled) return await body();
  if (_advanceInFlight) return ifBusy;
  _advanceInFlight = true;
  final done = Completer<void>();
  _advanceDone = done;
  try {
    return await body();
  } finally {
    _advanceInFlight = false;
    _advanceDone = null;
    // The test seam below may already have completed this completer.
    if (!done.isCompleted) done.complete();
  }
}

Completer<void>? _advanceDone;

/// Test seam: clears the advance lock state ([_advanceInFlight], [_advanceDone]).
/// `debugResetProPhaseEnsureState` clears only the ensure path's event keys, and
/// nothing else can undo a lock a test left held (a splash unmount can land
/// mid-advance). Production never calls it.
@visibleForTesting
void debugResetAdvanceLockForTests() {
  _advanceInFlight = false;
  final done = _advanceDone;
  _advanceDone = null;
  if (done != null && !done.isCompleted) done.complete();
  if (_phaseBuildsByUser.isNotEmpty) {
    _phaseBuildsByUser.clear();
    _phaseBuildTick.value++;
  }
}

// --- The phase-build signal (OI-646, diagnose a7c3d1) ----------------------
// How many advances are GENERATING per user. A count, not a bool: with the
// lock switched off two bodies can overlap, and the signal must stay up until
// the last one ends. Keyed by user: a build still running for the account that
// just signed out must not read as "preparing" for the next one.
final Map<String, int> _phaseBuildsByUser = <String, int>{};
final ValueNotifier<int> _phaseBuildTick = ValueNotifier<int>(0);

/// Ticks whenever a phase build starts or ends for any user. Never ticked
/// during a widget build: every caller raises from a service callback or after
/// an await (`phaseBuildRunningProvider` invalidates itself from this).
Listenable get phaseBuildTick => _phaseBuildTick;

/// True while at least one phase advance is generating for [uid]: from the
/// moment its guards passed until its commit (or its failure) is over, and
/// while a new phone waits for the suggestions accepted before it. In that
/// stretch the plan window, the day rows and `current_phase` disagree.
bool phaseBuildRunningFor(String? uid) =>
    uid != null && (_phaseBuildsByUser[uid] ?? 0) > 0;

void _raisePhaseBuild(String? uid) {
  if (uid == null) return;
  _phaseBuildsByUser[uid] = (_phaseBuildsByUser[uid] ?? 0) + 1;
  _phaseBuildTick.value++;
}

void _lowerPhaseBuild(String? uid) {
  if (uid == null) return;
  final left = (_phaseBuildsByUser[uid] ?? 0) - 1;
  if (left > 0) {
    _phaseBuildsByUser[uid] = left;
  } else {
    _phaseBuildsByUser.remove(uid);
  }
  _phaseBuildTick.value++;
}

/// Test seam: marks a phase build as running (or over) for [uid] without
/// running one.
@visibleForTesting
void debugSetPhaseBuildRunning(String uid, bool running) =>
    running ? _raisePhaseBuild(uid) : _lowerPhaseBuild(uid);

/// Test seam: no user is left with a running build.
@visibleForTesting
bool get debugNoPhaseBuildLeft => _phaseBuildsByUser.isEmpty;

/// Completes when the phase advance now holding [withPhaseAdvanceLock] ends;
/// null when none is running (or the lock is switched off). Train's plan repair
/// (`CurrentPlanNotifier._autoGeneratePlan`) waits on it instead of generating
/// the OLD phase over a window that is mid-write (B-pass finding 1, d9b3e7).
Future<void>? get phaseAdvanceInFlight => _advanceDone?.future;

/// True while a phase advance owns the local plan window and the restore must
/// leave it alone (the restore writers pass it to `PlanWindowReanchor.resolve`
/// and re-check it before each window write). Off with either kill switch:
/// `disable_plan_window_newer_local_guard` or `disable_pro_phase_ensure`.
bool get planWindowPinnedByAdvance =>
    SyncFlags.planWindowNewerLocalGuardEnabled &&
    SyncFlags.proPhaseEnsureEnabled &&
    phaseAdvanceInFlight != null;

/// The training days, sets and lifts the user accepted shape the next phase,
/// and a phone reads them only after its restore. Waits for that first read, a
/// few seconds at most; returns at once on a phone that has them. The two
/// builds that can start in that stretch ask this first, before the lock: the
/// ensure after a restore and the card's button. The start screen's pass does
/// not: it runs before the restore, on a phone that read them at an earlier start.
Future<void> readAcceptsBeforePhaseBuild(String? uid) async {
  if (uid == null) return;
  await SyncService.instance.firstReadOfProposalDecisions(uid);
}

Future<bool> advanceProPhaseIfExpired(WidgetRef ref) async =>
    _advanceBootstrapped(() => runProPhaseAdvance(ref));

/// The ONE lock-and-bootstrap body of the two public entries (the `WidgetRef`
/// one above, [advanceProPhaseIfExpiredIn] below): same lock
/// ([withPhaseAdvanceLock], `ifBusy: false`), same session bootstrap, then
/// [run]. Kept between the two entries and [runProPhaseAdvance] on purpose:
/// `pro_phase_advance_behavioral_test.dart` slices the source from the first
/// `advanceProPhaseIfExpired` to `runProPhaseAdvance` and requires the
/// bootstrap text there.
Future<bool> _advanceBootstrapped(Future<bool> Function() run) =>
    withPhaseAdvanceLock<bool>(
      () async {
        // C-7 (audit-2026-05-11) — defensive HiveUserSession bootstrap. The
        // splash fires this before `_ensureLocalUser` has opened the per-user
        // namespaced boxes; without this the profile/progress reads below throw
        // `HiveUserSession not opened`.
        //
        // Unit 3c: hoisted OUT of the body and into this wrapper (order is
        // unchanged — still after the in-flight check, still before any read)
        // so [runProPhaseAdvance] is drivable from a test. It reads
        // `SupabaseService.instance.currentUser`, which is null whenever
        // Supabase was never initialised, so a unit test calling the public
        // entry point returned `false` here and never reached the write this
        // function exists to perform — the reason task #41's behavioral
        // coverage did not exist.
        final uid = await HiveUserSession.ensureOpenedForCurrentSession();
        if (uid == null) return false;
        return run();
      },
      ifBusy: false,
    );

/// [advanceProPhaseIfExpired] for a caller that holds no `WidgetRef` that is
/// still alive: the splash's late init (OI-542, diagnose c4b8d2 pattern) keeps
/// running after the splash navigated away, and a `ref` of an unmounted widget
/// throws on every read. Reads the same three providers, through [c], after the
/// same lock and bootstrap.
Future<bool> advanceProPhaseIfExpiredIn(ProviderContainer c) async =>
    _advanceBootstrapped(
      () async => (await _runAdvanceWith(
        subscription: c.read(subscriptionServiceProvider),
        // ignore: deprecated_member_use — the facade the advance has always used
        schedule: c.read(workoutScheduleServiceProvider),
        sync: c.read(syncServiceProvider),
      ))
          .generated,
    );

/// The advance itself, minus the session bootstrap. Public + `@visibleForTesting`
/// ONLY so the behavioral test can drive the real read → slow-generate → write
/// path (task #41 / OI-45). Production code calls [advanceProPhaseIfExpired].
@visibleForTesting
Future<bool> runProPhaseAdvance(WidgetRef ref) async => (await _runAdvanceWith(
      subscription: ref.read(subscriptionServiceProvider),
      // ignore: deprecated_member_use — the facade the advance has always used
      schedule: ref.read(workoutScheduleServiceProvider),
      sync: ref.read(syncServiceProvider),
    ))
        .generated;

/// The advance body, taking the three singletons it needs as parameters so it
/// runs WITHOUT a `WidgetRef` — from [runProPhaseAdvance] (splash / card /
/// graduation) and from [ensureProPhaseAfterRestore] (the ref-free post-restore
/// trigger). One body, no fork: the splash / card behavior is unchanged.
///
/// Returns whether plans were `generated` and whether the phase counter was
/// `committed` (a generation whose commit was declined left stale rows). The
/// splash / card callers use `generated` only, exactly as before. [expectedUid]
/// (the ensure passes it) makes the commit refuse when the Hive owner changed
/// during the generation awaits (B-pass finding 2, d9b3e7).
Future<({bool generated, bool committed})> _runAdvanceWith({
  required SubscriptionService subscription,
  required WorkoutScheduleService schedule,
  required SyncService sync,
  String? expectedUid,
}) async {
  const none = (generated: false, committed: false);
  // A7 / B5 D9-D10 — canonical provider path (imperative isPro() gate is a
  // point-in-time check inside an action; the UI RENDER guard uses the reactive
  // subscriptionInfoProvider instead — H-1).
  if (!subscription.isPro()) return none;
  if (!schedule.isPhaseExpired()) return none;

  final profile = UserRepository.instance.getProfile() ?? {};
  final progress = UserRepository.instance.getProgress() ?? {};

  final goal = (profile['primary_goal'] as String?) ?? 'general_fitness';
  final equipment = equipmentAccessOf(profile);
  final daysPerWeek = (profile['days_per_week'] as num?)?.toInt() ?? 4;
  final experience =
      (profile['fitness_experience'] as String?) ?? 'intermediate';
  final currentPhase = (progress['current_phase'] as int?) ?? 1;
  final rawInjuries = profile['injuries'];
  final injuries = rawInjuries is List
      ? rawInjuries.map((e) => e.toString()).toList()
      : const <String>[];
  // OI-488 (Unit 3B, d70): the param wins over the profile value, so it is capped here too.
  final sessionDuration = SessionBudget.profileParamMinutes(profile);

  // ⑧ 3-a2 (W2.5): when the adherence gate is ON (LIVE default since
  // 2026-09-16, OI-53 batch 2; kill-switch `disable_adherence_gate`) AND the
  // just-finished phase's completion rate is low, REPEAT its content into the
  // next phase (at detrained loads) instead of a fresh pick. The `&&`
  // short-circuits so the ≤12× getWeek loop inside currentPhaseCompletionRate
  // never runs when the kill-switch is set — then `repeatContent` stays false
  // and this is byte-identical to the fresh-generation path.
  final repeatContent = PlanEngineFlags.adherenceGateEnabled &&
      schedule.currentPhaseCompletionRate() <
          AppConstants.phaseUnlockCompletionRate;

  // Piece B: the old window's end, read BEFORE the generation moves it. The
  // freezes are zeroed below ONLY once
  // the phase counter commit succeeded (a declined or owner-swapped commit
  // must not touch anybody's freezes).
  final readSvc = WorkoutScheduleReadService.instance;
  final oldPlanEnd = readSvc.getPlanEndDate();

  // OI-646: from here to the commit the window, the rows and the phase
  // counter disagree; Home shows "preparing" for exactly this stretch. The uid
  // is read ONCE: the finally lowers the same key whatever happened to the
  // owner meanwhile. Nothing above this line awaits.
  final buildUid = expectedUid ?? HiveUserSession.currentOwnerFullId;
  _raisePhaseBuild(buildUid);
  try {
    final result = await schedule.autoGenerateNextPhaseIfNeeded(
          goal: goal,
          equipment: equipment,
          daysPerWeek: daysPerWeek,
          experienceLevel: experience,
          currentPhase: currentPhase,
          // AS5b-2: an accepted "move my days" holds in the next phase too.
          preferredDays: chosenTrainingDays(daysPerWeek),
          injuries: injuries,
          sessionDuration: sessionDuration,
          repeatContent: repeatContent,
        );

    var committed = false;
    if (result.generated) {
      // Bump user_progress.current_phase + plan_generated_at (monotonic advance).
      //
      // Unit 3a (OI-45 finding 2): was saveProgress(wholeMapReadAtLine65) — a
      // STALE snapshot carried across the autoGenerateNextPhaseIfNeeded await
      // above (real plan-gen work, tens-hundreds of ms). Any OTHER progress
      // writer landing during that window would have been silently clobbered
      // by this whole-map overwrite. updateProgress(delta) calls getProgress()
      // fresh at write time instead — same safe idiom
      // graduation_screen.dart / phase_progress_reconciler.dart already use.
      // Side effect (also a real fix): saveProgress does NOT sync cloud
      // internally, so this path left user_progress stale in the cloud after
      // every PRO phase advance until some unrelated updateProgress call
      // happened to sync it. updateProgress fires syncProgressNow() itself.
      //
      // Unit 3c (OI-45 finding 5): that fix closed the whole-map clobber of OTHER
      // fields but left `current_phase`'s own VALUE pre-await — `currentPhase` is
      // still read at the top of this function, before the generate. Routed
      // through [commitPhaseAdvance], which re-reads the live phase at write time
      // and refuses to write a lower one.
      // OI-83: this return used to be DISCARDED. A decline here means the
      // generation above wrote schedule_* rows + a plan window for a phase the
      // user is no longer advancing to — see [reconcileAfterDeclinedAdvance].
      committed = await commitPhaseAdvance(
        intendedPhase: currentPhase + 1,
        source: 'pro_phase_advance',
        expectedUid: expectedUid,
      );
      // The gap comes from the window that was ACTUALLY written (not a pre-read
      // of the start date: a midnight rollover between the two could differ).
      final newPlanStart = readSvc.getPlanStartDate();
      // Leaving Phase 1 is a fresh start (the free phase): the one-time first-PRO
      // freeze grant must survive it, so only a PRO phase (2+) resets freezes.
      final resetGap = (committed &&
              currentPhase > 1 &&
              oldPlanEnd != null &&
              newPlanStart != null)
          ? freezeResetGapDays(
              blankGapDays(planEnd: oldPlanEnd, newStart: newPlanStart))
          : 0;
      if (resetGap > 0) {
        StreakProgressService.instance.resetFreezesAfterGap(gapDays: resetGap);
      }
      if (!committed) {
        // The decline can be an OWNER change (expectedUid): the new owner's boxes
        // may not be readable yet, and this telemetry read must not throw.
        int livePhase;
        try {
          livePhase =
              (UserRepository.instance.getProgress()?['current_phase'] as int?) ??
                  1;
        } catch (_) {
          livePhase = -1;
        }
        await reportDeclinedAdvanceLeftStaleRows(
          source: 'pro_phase_advance',
          intendedPhase: currentPhase + 1,
          livePhase: livePhase,
        );
      }
      // Fire-and-forget snapshot push so the AI coach sees the new Phase.
      unawaited(sync.pushSnapshot());

      // ⑧ 3-a2/3-b: on an ACTUAL repeat (G5 gate passed → pins applied), flag the
      // low-adherence "you repeated — step it up?" Home nudge via the SHARED
      // writer (the cross-account belt lives in markPhaseRepeatNudgePending, so
      // the graduation choice sheet's repeat branch inherits it too).
      if (result.repeated) {
        await markPhaseRepeatNudgePending();
      }
    }
    return (generated: result.generated, committed: committed);
  } finally {
    _lowerPhaseBuild(buildUid);
  }
}

/// ⑧ 3-a2/3-b: set the local-only low-adherence "you repeated — step it up?"
/// Home nudge flag (`phase_repeat_nudge_pending`). SHARED writer used by BOTH
/// [advanceProPhaseIfExpired] (splash/card auto-repeat, on `result.repeated`)
/// AND the graduation choice sheet's repeat branch (on `pins != null` — the
/// same predicate: see `autoGenerateNextPhaseIfNeeded`'s `repeated: pins != null`).
///
/// CROSS-ACCOUNT belt (the codified expiry-banner P0 guard,
/// `subscription_service.dart`): only write when the Hive session OWNER is known
/// — a non-null uid from `ensureOpenedForCurrentSession` does NOT imply the owner
/// opened, and a null owner makes `MigratedKey.write` fall back to the
/// DEVICE-shared configBox, leaking the nudge to the next account on this device.
Future<void> markPhaseRepeatNudgePending() async {
  if (HiveUserSession.currentOwnerFullId != null) {
    await MigratedKey.write('phase_repeat_nudge_pending', true);
  }
}

/// PURE decision behind [commitPhaseAdvance] (visible for testing — no Hive, no
/// clock). Returns the phase to write, or `null` when the write must be SKIPPED
/// because another advancer already moved the counter to [intendedPhase] or past
/// it.
///
/// **Why this exists (Unit 3c / OI-45 finding 5).** `current_phase` is the one
/// progress field with NO monotonic guard anywhere: `UserRepository.saveProgress`
/// guards `deployments_complete` (`max(prior, phase-1)`) and writes
/// `current_phase` straight through. Every advance path computes its target
/// BEFORE a real, slow plan-generation `await` and writes it after, so a
/// concurrent advancer landing inside that window gets overwritten by a stale,
/// LOWER number. Concurrent higher-phase writers that reach it:
/// [advanceProPhaseIfExpired] / [advanceProPhaseIfExpiredIn] (from `splash_screen.dart:381`'s
/// `unawaited(_autoGenerateNextPhaseForPro())`, and on tap from
/// `phase_generating_card.dart`), `PhaseProgressReconciler.reconcile` (called
/// from `restoring_screen.dart`, can jump more than +1),
/// `runGraduationPhaseAdvance` (this file), and the dev sim. That is the
/// `feedback_monotonic_field_recompute_demotion` class — same shape as diagnose
/// `3a7b9f`'s rank demotion.
///
/// Deliberately mirrors `PhaseProgressReconciler.reconciledPhase`: monotonic,
/// `null` for a no-op, pure so it can be tested without a widget tree.
///
/// The guard does NOT belong in `saveProgress`, which looks like the right choke
/// point because that is where `deployments_complete` is stamped: a blanket
/// monotonic `current_phase` there would break the two legitimate resets to
/// phase 1 (`onboarding_provider.dart`'s first write, the dev `resetJourney`),
/// both of which call `saveProgress` directly. The guard belongs to the ADVANCE
/// operation, not to the storage primitive.
@visibleForTesting
int? phaseAdvanceTarget({required int livePhase, required int intendedPhase}) {
  if (livePhase >= intendedPhase) return null; // already advanced — never demote
  return intendedPhase;
}

/// The SINGLE writer for a phase advance's progress delta. Used by all three
/// advance paths: [advanceProPhaseIfExpired] (splash + card),
/// `runGraduationPhaseAdvance` (below, Unit B), and `simulation_service._maybeAdvancePhase`.
///
/// Re-reads `current_phase` from Hive HERE, at write time, so the decision is
/// made against live state rather than against the snapshot the caller took
/// before its plan-generation await. Returns `true` iff the delta was written.
///
/// A skip skips the WHOLE delta, not just `current_phase`: `current_week: 1` and
/// `phase_started_at` written against somebody else's advance would reset the
/// week and the phase-start date under them, which is the same class of damage
/// as the demotion.
///
/// [now] is threaded so the dev sim can pass its time-travel seam (`nowWall()`);
/// production callers omit it. Both timestamps come from ONE instant — the
/// previous code called `DateTime.now()` twice, microseconds apart, for two
/// fields that describe the same event.
Future<bool> commitPhaseAdvance({
  required int intendedPhase,
  required String source,
  DateTime? now,
  String? expectedUid,
}) async {
  // The Hive owner changed during the caller's generation awaits: this delta
  // would land in the OTHER account's progress. Refuse (B-pass finding 2).
  if (expectedUid != null &&
      HiveUserSession.currentOwnerFullId != expectedUid) {
    unawaited(ErrorTelemetry.logEvent(
      'phase_advance_owner_changed',
      message: 'source=$source intended=$intendedPhase',
    ));
    return false;
  }
  // `as int?`, matching the other two advance-path readers of this field
  // (runGraduationPhaseAdvance below, phase_progress_reconciler `_reconcileLocked`).
  // A `num?)?.toInt()` hardening was written here and REMOVED after the
  // hypothesis behind it was tested rather than assumed: the guarantee is the
  // SCHEMA — `user_progress.current_phase` is `integer`/`int4`, verified by live
  // `information_schema` query 2026-08-01 — so PostgREST cannot deliver a
  // double for it and no writer can land one.
  //
  // Round-2 review corrected the FIRST rationale written here, which said
  // `saveProgress` (user_repository.dart:127) would throw on a double before
  // this read ran. That is true only for writers that go through
  // `saveProgress`, and four do not: sync_profile.dart:613-622,
  // auth_session_bootstrapper.dart:323-328 and
  // sync_restore_completeness.dart:242,411 all `put('progress', …)` directly
  // (see OI-83). The column type is what holds, not the repository.
  //
  // Note `sync_profile.dart:100,289,301` DO use `as num?)?.toInt()` for this
  // field — on the cloud-payload side, where the value has been through JSON.
  final livePhase =
      (UserRepository.instance.getProgress()?['current_phase'] as int?) ?? 1;
  final target =
      phaseAdvanceTarget(livePhase: livePhase, intendedPhase: intendedPhase);

  if (target == null) {
    // Not silent: a skip means two advancers raced, which is exactly the
    // condition nobody could see before this fix existed.
    unawaited(ErrorTelemetry.logEvent(
      'phase_advance_conflict_skipped',
      message: 'source=$source live=$livePhase intended=$intendedPhase',
    ));
    return false;
  }

  final stamp = (now ?? DateTime.now()).toIso8601String();
  await UserRepository.instance.updateProgress({
    'current_phase': target,
    'current_week': 1,
    'plan_generated_at': stamp,
    'phase_started_at': stamp,
  });
  return true;
}

/// SHARED reporter for the one outcome [commitPhaseAdvance] cannot fix by
/// itself: it DECLINED, but the caller had already run a full
/// `generateAndSchedule` before asking (OI-83's second-order effect).
///
/// The counter is correct — the decline is what keeps it correct. What is left
/// wrong is the `schedule_*` rows and the plan window that generation already
/// wrote for the phase we did NOT advance to. Nothing rolls them back.
///
/// **This function REPORTS that condition. It does not repair it, deliberately.**
/// Three repair mechanisms were designed and each was refuted, the last two by
/// context-blind review, and the refutations are recorded here so the fourth
/// attempt does not repeat them:
///
///  1. *Make the restore writers take [withPhaseAdvanceLock].* Refuted: it is a
///     TRY-lock (returns `ifBusy` immediately, no queue), so a restore arriving
///     mid-generation would be turned away entirely and the user's cloud
///     progress would never land — a dropped restore is worse than stale rows.
///  2. *Force [PlanIntegrityReconciler.reconcile] past its `needsHeal` gate.*
///     Refuted as INERT: `mergeScheduleEntry` then applies the same
///     "local already has exercises → keep local" predicate per row, and these
///     rows have their exercises. Only rest days would have healed.
///  3. *Add a `preferSnapshot` override plus deletion of rows past the
///     re-anchored `plan_end`.* Refuted as DATA-LOSS: cloud `plan_json` is
///     pushed only by the DAILY full sync (`sync_service.dart` `_fullSyncInterval`
///     = 1 day), so the snapshot can be 24h stale and describe the PREVIOUS
///     phase window — the sweep would then delete the winner's freshly-generated
///     rows. And `_syncWorkoutPlan` snapshots every `schedule_*` key box-wide,
///     so `preferSnapshot` would also revert an un-synced local exercise swap on
///     any planned day.
///
/// What a correct repair needs is the set of keys the LOSING generation wrote —
/// which only the caller knows, and which nothing currently records. That is
/// real, separate engineering, tracked as its own board item rather than
/// guessed at a fourth time (CLAUDE.md §4.12.1: when successive reviews keep
/// surfacing new material issues, ship the smallest converged piece).
///
/// Reporting alone is a real improvement on `main`: today this condition is
/// completely invisible, so nobody can tell how often it happens or whether it
/// is worth the repair. Never throws — the advance itself already succeeded or
/// was correctly declined, and a telemetry call must not turn that into an
/// error the user sees.
Future<void> reportDeclinedAdvanceLeftStaleRows({
  required String source,
  required int intendedPhase,
  required int livePhase,
}) async {
  try {
    // AWAITED inside the try, deliberately. `unawaited(...)` would put the
    // failure OUTSIDE this catch — the future rejects after the synchronous
    // body has already returned, so the "never throws" guarantee would have
    // been false. This unit's own test caught exactly that. The path is rare
    // (a declined advance) and the caller is already async, so awaiting costs
    // nothing worth optimising.
    await ErrorTelemetry.logEvent(
      'phase_advance_declined_rows_stale',
      message: 'source=$source intended=$intendedPhase live=$livePhase',
    ).timeout(const Duration(seconds: 10)); // inside the advance lock: bounded
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'phase_advance_declined_report_failed'));
  }
}

/// What [runGraduationPhaseAdvance] actually did.
///
/// Unit B / OI-84 replaced a `bool?` return whose three states the graduation
/// screen had to decode positionally (`null` busy / `false` two different
/// things / `true` committed). `false` genuinely covered TWO outcomes that
/// already had distinct telemetry events, so the type was lossier than the
/// instrumentation.
enum GraduationAdvanceOutcome {
  /// Another advance surface holds [withPhaseAdvanceLock]. Nothing was read,
  /// generated or written here. Was `null`.
  busy,

  /// The lock was held, but the live phase had ALREADY reached the intended
  /// phase, so no generation ran. Fires `phase_unlock_preempted_before_generate`.
  preemptedBeforeGenerate,

  /// Plan rows WERE generated, but [commitPhaseAdvance] refused the counter
  /// write because a concurrent advancer got there first. The stale-rows
  /// condition is reported via [reportDeclinedAdvanceLeftStaleRows] (OI-85).
  generatedButDeclined,

  /// Generated and the counter advanced. The only success.
  committed,
}

/// Result of [runGraduationPhaseAdvance].
///
/// [repeatNudgeFlagged] exists for a LAYERING reason, not a stylistic one.
/// The old in-screen closure called `ref.invalidate(phaseRepeatNudgeProvider)`
/// itself, but that provider lives in `lib/features/home/providers/
/// home_provider.dart:957` — a FEATURE file, and this is `lib/shared/**`.
///
/// **Precise about the strength of that constraint** (round-1 review corrected
/// an overstatement here). `lib/shared → lib/features` is a layering
/// CONVENTION, not a hard rule: it is not gated by any `check_*.dart`, and
/// FOUR imports already breach it —
/// `lib/shared/mixins/hive_tab_scaffold.dart:75`,
/// `lib/shared/repositories/user_repository.dart:9`,
/// `lib/shared/widgets/video_share_button.dart:5`, and
/// `lib/shared/widgets/wardroom/ward_status_strip.dart:3`. The first draft
/// said THREE: its grep matched only `package:icanbefitter/features/`, and the
/// fourth uses the RELATIVE form `../../../features/...`. Grep both spellings. The first draft of this
/// comment cited `lib/CLAUDE.md` rule 7 as the authority; rule 7 is about
/// import STYLE (relative within a feature, `package:` for shared/core), not
/// direction, so that citation was wrong. Claiming a rule that does not say
/// what you need it to say is the same defect as citing a gate that does not
/// exist.
///
/// The design still stands on its own merits, which is why it was kept: the
/// nudge's Hive WRITE is shared-layer work and belongs here beside the
/// cross-account belt in [markPhaseRepeatNudgePending]; a provider INVALIDATION
/// is widget-layer work and belongs in the widget. Returning the flag keeps
/// each on the side that owns it and adds one more shared→feature edge to a
/// list that should be shrinking, not growing.
class GraduationAdvanceResult {
  final GraduationAdvanceOutcome outcome;

  /// `true` iff repeat pins were actually built AND `phase_repeat_nudge_pending`
  /// was written. NOT the same as the `repeat` argument: `buildRepeatPinsForAdvance`
  /// returns null when its G5 frame-shape gate rejects the pins, and the old code
  /// keyed the nudge on `pins != null`, not on the user's choice.
  final bool repeatNudgeFlagged;

  const GraduationAdvanceResult(
    this.outcome, {
    this.repeatNudgeFlagged = false,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// PRO post-restore phase ensure (plan
// docs/plans/2026-10-16-pro-phase-advance-ensure-current.md, Piece A).
//
// Why it exists: the only AUTOMATIC advance used to be the splash pass, which
// runs before `/restoring`. On an empty store (fresh tab / reinstall) it sees a
// null `plan_end` and no PRO flag, returns quietly, and nothing re-runs it after
// the restore — so a PRO user stares at a "Complete Phase III to unlock Phase
// IV" card. This function is the post-restore trigger. It is REF-FREE (singletons
// only) so the day-rollover observer and the background heal can call it.
// ─────────────────────────────────────────────────────────────────────────────

/// What [ensureProPhaseAfterRestore] decided. Visible for tests.
enum ProPhaseEnsureOutcome {
  disabled,
  simulation,
  ownerMissing,
  notPro,
  notExpired,
  deferredRestorePending,
  deferredRestoreIncomplete,
  busy,
  notGenerated,

  /// Plans were generated but the phase counter was NOT advanced (a concurrent
  /// advancer or an owner change); stale rows are reported, not repaired.
  declined,
  generated,
}

final Set<String> _ensureEventKeys = <String>{};

/// Test seam: forget which (uid, site, outcome) events were already sent.
@visibleForTesting
void debugResetProPhaseEnsureState() => _ensureEventKeys.clear();

/// Best-effort event, deduped per (uid, site, outcome). The uid is part of the
/// key so nothing needs resetting on an account change. [AppEventsService]
/// attributes an event to the CURRENT user at emit time, so a late event is
/// dropped when the Hive owner is no longer [uid].
void _ensureEvent(String uid, String site, String outcome) {
  if (HiveUserSession.currentOwnerFullId != uid) return;
  // Dedupe only the repeatable noise (deferred / skipped); generated, declined
  // and failed are rare and each one matters in a tab left open for weeks.
  final dedupe = outcome.startsWith('deferred') || outcome.startsWith('skipped');
  if (dedupe && !_ensureEventKeys.add('$uid|$site|$outcome')) return;
  AppEventsService.instance
      .log('pro_phase_ensure', metadata: {'outcome': outcome, 'site': site});
}

/// Test seam for the owner guard in [_ensureEvent] (a swap mid-generation
/// cannot be raced deterministically).
@visibleForTesting
void debugEmitEnsureEvent(String uid, String site, String outcome) =>
    _ensureEvent(uid, site, outcome);

/// PURE local-evidence check behind [ensureProPhaseAfterRestore]. Returns null
/// when the restored state is complete enough to advance from, else a reason.
///
/// Why it exists: restore ops return quietly on an EMPTY answer
/// (`_restoreUserProgress`, `_restoreScheduleWeeks`, `_restoreUserProfile`), so a
/// settled marker can coexist with nothing restored; and `refillIfNewWeek` can
/// MINT a default progress map `{current_phase: 1, …}` before this runs
/// (`updateProgress`). An advance from that state would build "Phase 2" for a
/// Phase III user, and `current_phase` only increases. The phase witness
/// (`current_phase >= max(blobPhase, pastBlocks + 1)`) is the guard.
@visibleForTesting
String? proPhaseEvidenceGap({
  required Map<String, dynamic>? progress,
  required Map<String, dynamic>? profile,
  required bool hasScheduleRows,
  required int? blobPhase,
  required int pastBlockCount,
}) {
  // Strict int, like the advance's own read (`as int?`): the column is int4, a
  // double would make the advance throw after this check passed.
  final raw = progress?['current_phase'];
  final int? phase = raw is int ? raw : null;
  if (phase == null) return 'no_progress_phase';
  if (profile == null || profile.isEmpty) return 'no_profile';
  if (!hasScheduleRows) return 'no_schedule_rows';
  if (blobPhase == null) return 'no_plan_blob_phase';
  final floorFromBlocks = pastBlockCount + 1;
  final required = blobPhase > floorFromBlocks ? blobPhase : floorFromBlocks;
  if (phase < required) return 'phase_behind_evidence';
  return null;
}

/// Builds the next phase for a PRO user whose current phase has expired, from a
/// RESTORED local state. Idempotent and safe to call from several triggers: it
/// returns at once unless the user is PRO with an expired plan and the restore
/// for this account settled, and the existing advance try-lock serialises it.
///
/// [site] is `'heal'` (the background heal's tail) or `'rollover'` (the
/// day-rollover observer). Order: kill switch, simulation, owner, then PURE
/// checks (PRO, expired) so nothing is emitted or scanned for users who are
/// not PRO with an expired plan; then the restore marker; then — INSIDE the
/// lock — the local-evidence witness and the advance. After a generation it
/// persists the freeze debit for the gap days and repaints the tabs.
Future<ProPhaseEnsureOutcome> ensureProPhaseAfterRestore({
  required String site,
}) async {
  if (!SyncFlags.proPhaseEnsureEnabled) return ProPhaseEnsureOutcome.disabled;
  if (SyncService.pausedForSimulation) return ProPhaseEnsureOutcome.simulation;
  final uid = HiveUserSession.currentOwnerFullId;
  if (uid == null) return ProPhaseEnsureOutcome.ownerMissing;

  final subscription = SubscriptionService.instance;
  final schedule = WorkoutScheduleService.instance;
  final sync = SyncService.instance;
  final settled = sync.restoreSettledForCurrentUser;

  if (!subscription.proStateSnapshot()) {
    // The one outcome a not-PRO user can produce, so a silent exit after a
    // settled restore (PRO unset because the restore's closing entitlement
    // refresh failed) is visible. Heal site only; deduped.
    if (site == 'heal' && settled && schedule.isPhaseExpired()) {
      _ensureEvent(uid, site, 'skipped:not_pro');
    }
    return ProPhaseEnsureOutcome.notPro;
  }
  if (!schedule.isPhaseExpired()) return ProPhaseEnsureOutcome.notExpired;

  if (!settled) {
    // A restore that actually finished and withheld the marker leaves a reason;
    // a pre-restore call has none (silent — it is not news).
    if (sync.lastRestoreWithheldReason != null) {
      _ensureEvent(uid, site, 'deferred:restore_pending');
    }
    return ProPhaseEnsureOutcome.deferredRestorePending;
  }

  if (sync.proposalDecisionsNeverRead) {
    // Before the lock: the phase reconciler of the restore screen gives up
    // after two seconds of it.
    _raisePhaseBuild(uid);
    try {
      await readAcceptsBeforePhaseBuild(uid);
    } finally {
      _lowerPhaseBuild(uid);
    }
    // PRO and the expiry are asked again by the advance; the owner is not.
    if (HiveUserSession.currentOwnerFullId != uid) {
      return ProPhaseEnsureOutcome.ownerMissing;
    }
  }

  try {
    return await withPhaseAdvanceLock<ProPhaseEnsureOutcome>(
      () async {
        // Evaluated ONCE, inside the lock: unlocked writers (Train repair regen,
        // bootstrapper regen) can leave a half-written window.
        final read = WorkoutScheduleReadService.instance;
        final gap = proPhaseEvidenceGap(
          progress: UserRepository.instance.getProgress(),
          profile: UserRepository.instance.getProfile(),
          hasScheduleRows: WorkoutRepository.instance.hasAnyScheduleRow(),
          blobPhase: PlanWindowReanchor.blobPhase(read.getCurrentPlanMap()),
          pastBlockCount: read.pastPhaseBlocks().length,
        );
        if (gap != null) {
          _ensureEvent(uid, site, 'deferred:restore_incomplete');
          return ProPhaseEnsureOutcome.deferredRestoreIncomplete;
        }
        final advance = await _runAdvanceWith(
          subscription: subscription,
          schedule: schedule,
          sync: sync,
          expectedUid: uid,
        );
        if (!advance.generated) return ProPhaseEnsureOutcome.notGenerated;
        if (!advance.committed) {
          // The window and rows were rewritten even though the counter was not
          // advanced: repaint, and report.
          sync.bumpRestoreCompleted();
          _ensureEvent(uid, site, 'declined');
          return ProPhaseEnsureOutcome.declined;
        }
        // The new rows now exist: persist the freeze debit for the gap days
        // (idempotent via the used-dates ledger; gated inside on the settled
        // marker, which this path already requires), then repaint every tab.
        try {
          WorkoutRepository.instance.reckonStreakDecayAndPersist();
        } catch (e, st) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'pro_phase_ensure_reckon'));
        }
        sync.bumpRestoreCompleted();
        _ensureEvent(uid, site, 'generated');
        return ProPhaseEnsureOutcome.generated;
      },
      ifBusy: ProPhaseEnsureOutcome.busy,
    );
  } catch (_) {
    _ensureEvent(uid, site, 'failed');
    rethrow;
  }
}

/// The graduation screen's phase advance — generation + the progress write,
/// under the SHARED [withPhaseAdvanceLock].
///
/// **Unit B / OI-84.** Hoisted verbatim out of `graduation_screen._onPro`, where
/// it was a ~120-line closure inside a 909-line file that survived Gate 43 only
/// on an allow-list entry. It now sits beside [commitPhaseAdvance] with the
/// other three advance paths ([advanceProPhaseIfExpired],
/// `PhaseProgressReconciler`, the dev sim), completing the "one place owns the
/// phase advance" thesis `c8f3d1` started. The screen keeps UI only.
///
/// Behaviour is unchanged by the move. Two argument choices are forced by the
/// new home rather than chosen:
///  - **[repeat] is a `bool`, not the `AdvanceChoice` enum.** That enum lives in
///    `lib/features/train/widgets/advance_choice_sheet.dart:14`; importing it
///    here would be the same `shared/ → features/` inversion described on
///    [GraduationAdvanceResult]. The closure only ever asked
///    `choice == AdvanceChoice.repeat`, so the boolean loses nothing.
///  - **[profile] is passed in, not re-read.** The caller reads it before the
///    choice sheet opens; re-reading it here would introduce a fresh Hive read
///    across that human-time await and silently change which profile the pins
///    and the generate agree on. They MUST agree — see the G5 note below.
///
/// [stopwatch] is the caller's, so `phase_unlock_plan_generated` keeps measuring
/// from the tap rather than from lock acquisition.
Future<GraduationAdvanceResult> runGraduationPhaseAdvance({
  required WidgetRef ref,
  required Map<dynamic, dynamic> profile,
  required int nextPhase,
  required bool repeat,
  required Stopwatch stopwatch,
}) async {
  final scheduleSvc = ref.read(workoutScheduleReadServiceProvider);

  // Unit 3c (OI-45 finding 5): generation + the progress write run under the
  // SHARED phase-advance mutex, the same one advanceProPhaseIfExpired uses.
  // Before this, graduation generated entirely outside that guard, so the
  // splash's unawaited pass (or the Home/Train card CTA) could be generating
  // this very phase concurrently — two generateAndSchedule runs writing
  // overlapping schedule_* rows and each moving plan_start, the second
  // silently overwriting the first under a user already looking at the plan.
  //
  // The lock is taken AFTER the choice sheet closes, never across it: a modal
  // waiting on human input must not block the splash's advance. That ordering
  // is the CALLER's to keep — this function is already past the sheet.
  return withPhaseAdvanceLock<GraduationAdvanceResult>(
    () async {
      // B-pass F1: re-check the live phase ONCE MORE, now that the lock is
      // actually held. The caller's check ran before acquisition, and the
      // restore-path writers tracked as OI-83 do not take this lock at all
      // — so a bump could have landed in between. Catching it HERE avoids
      // running a full plan generation whose schedule_* rows would then be
      // written for a phase the user is already past, with commitPhaseAdvance
      // correctly declining the counter write afterwards and nothing
      // reconciling the rows. Cheap (one Hive read) versus a generate.
      final liveInLock =
          (UserRepository.instance.getProgress()?['current_phase'] as int?) ?? 1;
      if (liveInLock >= nextPhase) {
        // Distinct from the post-generate decline below: nothing was
        // generated here, so the two must not share one event name.
        unawaited(ErrorTelemetry.logEvent(
            'phase_unlock_preempted_before_generate',
            message: 'live=$liveInLock intended=$nextPhase'));
        return const GraduationAdvanceResult(
            GraduationAdvanceOutcome.preemptedBeforeGenerate);
      }

      // graduation's OWN profile defaults — the SAME values MUST feed both the
      // pin-build and the generate, or repeatPinsFrom's G5 gate validates a
      // different frame-shape than the one generated (writer/reader value drift).
      final goal = profile['primary_goal'] as String? ?? 'general_fitness';
      final equipment =equipmentAccessOf(profile);
      final daysPerWeek = (profile['days_per_week'] as num?)?.toInt() ?? 4;
      final experienceLevel =
          profile['fitness_experience'] as String? ?? 'beginner';

      final preferredDays = chosenTrainingDays(daysPerWeek);

      // Theme H fix — nextPhaseStartDate computes max(today, currentPhaseEnd + 1)
      // Monday-normalized (was DateTime.now() → overwrote the current W4 rows).
      // Piece B: an explicit graduation unlock is a FRESH start — never
      // backdated into the gap (`gapStart: false`), but the freezes still go to
      // zero when the unlock follows a blank gap.
      final startDate = scheduleSvc.nextPhaseStartDate(gapStart: false);
      // Leaving Phase 1 (the free phase) is a fresh start: no freeze reset, so
      // the one-time first-PRO grant survives; only a PRO phase (2+) resets.
      final resetGap = nextPhase > 2
          ? freezeResetGapDays(scheduleSvc.blankGapDaysBefore(startDate))
          : 0;

      // Build repeat pins BEFORE generateAndSchedule overwrites plan_start
      // (getWeek reads the just-finished window). Only on an explicit "repeat".
      final pins = repeat
          ? scheduleSvc.buildRepeatPinsForAdvance(
              goal: goal,
              equipment: equipment,
              daysPerWeek: daysPerWeek,
              experienceLevel: experienceLevel,
              newPhase: nextPhase,
            )
          : null;

      // W3.4 (Batch 11-B): variety avoid-names on a fresh advance (reader self-gates on the flag; read before plan_start moves, like pins).
      final previousPhaseByDay =
          pins == null ? scheduleSvc.previousPhaseNamesByDay() : null;

      await scheduleSvc.generateAndSchedule(
        goal: goal,
        // OI-189: an advance moves the window — push it now.
        pushPlanWindow: true,
        equipment: equipment,
        daysPerWeek: daysPerWeek,
        startDate: startDate,
        phase: nextPhase,
        // U4: thread injuries so the graduated next-phase plan excludes
        // contraindicated exercises (vocab canonicalized in generateV4).
        injuries: InjuryVocab.fromProfile(profile['injuries']),
        experienceLevel: experienceLevel,
        preferredDays: preferredDays,
        pinnedExercisesByDay: pins,
        // W2.7 (Batch 9): titrate ONLY a FRESH advance (pins == null) — a
        // low-adherence "repeat" (pins != null) must not gain volume.
        applyVolumeTitration: pins == null,
        previousPhaseByDay: previousPhaseByDay,
        applyPlateauEscalation: pins == null, // W3.5 12-A: fresh-advance-only
      );
      unawaited(ErrorTelemetry.logEvent('phase_unlock_plan_generated',
          message: 'phase=$nextPhase ms=${stopwatch.elapsedMilliseconds}'));

      // Theme F — stamp plan_generated_at; UserRepository.updateProgress
      // fires syncProgressNow so this push lands on cloud.
      //
      // Unit 3c (OI-45 finding 5): `nextPhase` was computed at the TOP of the
      // caller, before the tens-to-hundreds-of-ms generateAndSchedule above.
      // commitPhaseAdvance re-reads the live phase HERE and refuses to write a
      // lower one — `current_phase` has no monotonic guard in saveProgress, so
      // a concurrent advancer landing in that window used to be silently
      // demoted.
      final committed = await commitPhaseAdvance(
        intendedPhase: nextPhase,
        source: 'graduation_screen',
      );
      if (committed && resetGap > 0) {
        StreakProgressService.instance.resetFreezesAfterGap(gapDays: resetGap);
      }

      // ⑧ 3-b: a chosen "repeat" (pins applied) flags the Home "step it up
      // next time" nudge (cross-account gated in the shared writer). The
      // provider invalidation that surfaces it THIS session is the caller's —
      // see [GraduationAdvanceResult.repeatNudgeFlagged].
      final repeatNudgeFlagged = pins != null;
      if (repeatNudgeFlagged) {
        await markPhaseRepeatNudgePending();
      }

      // OI-83: `committed == false` means the rows above were generated
      // for a phase the counter did not move to — a concurrent advancer or
      // a cloud restore (which does NOT take this lock, deliberately) got
      // there first. REPORT it; the repair itself is not attempted here —
      // see reportDeclinedAdvanceLeftStaleRows for the three mechanisms
      // that were designed and refuted, and why a correct one needs the
      // losing generation's own key set.
      if (!committed) {
        await reportDeclinedAdvanceLeftStaleRows(
          source: 'graduation_screen',
          intendedPhase: nextPhase,
          livePhase:
              (UserRepository.instance.getProgress()?['current_phase'] as int?) ??
                  1,
        );
      }
      return GraduationAdvanceResult(
        committed
            ? GraduationAdvanceOutcome.committed
            : GraduationAdvanceOutcome.generatedButDeclined,
        repeatNudgeFlagged: repeatNudgeFlagged,
      );
    },
    ifBusy: const GraduationAdvanceResult(GraduationAdvanceOutcome.busy),
  );
}
