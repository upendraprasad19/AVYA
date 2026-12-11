// C-15 (audit-2026-05-11) — single-writer service for the
// `streak_freezes_*` fields in `user_progress`.
//
// Pre-fix, two paths mutated the same Hive map without any single
// owner:
//
//   1. `StreakFreezeNotifier._refillIfNewWeek` — weekly +1 refill.
//   2. `WorkoutRepository._calculateStreak(consume: true)` — consume
//      one freeze for a missed day.
//
// Each path was a synchronous read-modify-write of the same
// `streak_freezes_*` keys (Dart's single-threaded event loop makes
// each one atomic on its own tick), but with TWO independent writers
// the contract drift risk was high — easy for a future change to
// introduce an `await` mid-flight and reopen the race. The
// CROSS-DEVICE race is real today: stale snapshots from device A can
// overwrite freshly-consumed values on device B if `syncFreezes`
// arrives in the wrong order.
//
// This service is the sole writer. Both refill and consume route
// through `commitRefill` / `commitConsume`. The cross-device safety
// net is migration 056's `update_streak_progress(p_user_id,
// p_expected_version, ...)` RPC with optimistic-lock semantics.
//
// The methods are sync because the underlying Hive write is sync;
// `unawaited(SyncService.instance.syncFreezes())` keeps the cloud
// fan-out fire-and-forget (matches the existing docs/architecture/sync.md
// fire-and-forget pattern).

import 'package:icanbefitter/core/utils/streak_freezes.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../copy/streak_freeze_copy.dart';
import 'day_swap/day_swap_rules.dart';
import 'day_swap/missed_day_rescue_flag.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'sync_flags.dart';
import 'sync_service.dart';
import 'streak_settle.dart';
import 'subscription_service.dart';
import '../utils/ist_date.dart';
import '../../features/train/repositories/workout_repository.dart';
import '../../shared/repositories/user_repository.dart';

/// Sole writer for `user_progress.streak_freezes_available`,
/// `streak_freeze_used_dates`, `streak_freezes_last_refill`.
///
/// Read access via `UserRepository.instance.getProgress()` is fine —
/// the contract is only that WRITES go through this service.
class StreakProgressService {
  StreakProgressService._();
  static final StreakProgressService instance = StreakProgressService._();

  /// Weekly refill (called from `StreakFreezeNotifier._refillIfNewWeek`).
  ///
  /// Reads the current progress map, bumps `streak_freezes_available`
  /// by +1 (clamped at [maxFreezes]), PRUNES the PERMANENT
  /// `streak_freeze_used_dates` ledger to the 365-day walk-back horizon
  /// (D1, f9d2e7 — it no longer CLEARS the ledger weekly; a day protected
  /// by a spent freeze stays protected forever), stamps
  /// `streak_freezes_last_refill = thisMondayStr`. Idempotent —
  /// callers must pre-check `lastRefill < thisMondayStr` before
  /// invoking.
  ///
  /// Returns the new `streak_freezes_available` value.
  int commitRefill({
    required int maxFreezes,
    required String thisMondayStr,
  }) {
    final progress = UserRepository.instance.getProgress() ?? {};
    final currentAvailable =
        (progress['streak_freezes_available'] as int?) ?? 0;
    // OI-674: the server credits; a device never does.
    if (StreakSettle.serverMode) {
      StreakSettle.instance.request('refill');
      return currentAvailable;
    }
    final newAvailable = (currentAvailable + 1).clamp(0, maxFreezes);

    // D1 (f9d2e7): the used-dates ledger is PERMANENT. Pre-fix this CLEARED
    // it to [] every week, so after a Monday refill a prior-week frozen day
    // dropped out of the ledger → the streak walk-back (which treats
    // usedDates.contains(day) as permanent protection, 5e8a1c) either
    // re-consumed that day (double-charge) or broke the streak. Now we only
    // PRUNE entries older than the 365-day walk-back horizon to bound growth.
    final prunedUsed = prunePastHorizon(
      (progress['streak_freeze_used_dates'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
    );

    UserRepository.instance.updateProgress({
      'streak_freezes_available': newAvailable,
      'streak_freeze_used_dates': prunedUsed,
      'streak_freezes_last_refill': thisMondayStr,
    });
    unawaited(SyncService.instance.syncFreezes());
    debugPrint(
        '[StreakProgressService] refill: $currentAvailable → $newAvailable '
        '(max=$maxFreezes, monday=$thisMondayStr, '
        'ledger=${prunedUsed.length} dates)');
    // B1 telemetry — diagnostic event so we can post-mortem from
    // client_errors whether refill actually landed and what the count
    // bumped from/to. LOW-priority op_type (rate-limited).
    unawaited(ErrorTelemetry.logEvent(
      'streak_freeze_refill_done',
      message: 'before=$currentAvailable after=$newAvailable '
          'max=$maxFreezes monday=$thisMondayStr',
    ));
    return newAvailable;
  }

  /// Prunes streak-freeze used-dates older than the 365-day streak walk-back
  /// horizon so the PERMANENT ledger (D1, f9d2e7) cannot grow without bound.
  /// Date strings are IST 'YYYY-MM-DD' (lexically sortable, produced by
  /// `istDateStr` == `formatDateKey`). Returns a sorted copy. Clock-aware
  /// (`nowWall()`) so it honors the dev/year-sim time seam.
  static List<String> prunePastHorizon(List<String> usedDates) {
    final cutoff = istDateStr(nowWall().subtract(const Duration(days: 365)));
    // OI-348 P3: a `refund:<date>` marker is kept or pruned by ITS date (as a
    // raw string it sorts after every digit and would be kept forever).
    return usedDates
        .where((d) => FreezeLedger.dateOf(d).compareTo(cutoff) >= 0)
        .toList()
      ..sort();
  }

  /// OI-348 P3 (docs/plans/oi348-landing3d.md §3.4) — gives back the streak
  /// freeze spent on a day whose missed workout was RESCUED into a later day
  /// of the same week. DERIVED and idempotent: it looks for the plain ledger
  /// dates D of this IST week (Monday <= D < today) with no `refund:D`
  /// marker, whose `schedule_<D>` row is the rescued past day (type rest and
  /// a `rescued_into` date later than D in D's own week; NOT `is_swapped`:
  /// a rescue that sends earlier-swapped content back to its origin lands
  /// without the swap markers, B-pass F1), so a crash between the swap write
  /// and this call is healed by the next rollover. A copy of the row in
  /// another week fails the same-week test, since `rescued_into` is never
  /// re-dated.
  /// The plain date STAYS in the ledger (the day stays "covered",
  /// so a device whose schedule lags never spends on it again); the marker
  /// is what lets [mergeFreezeProgress] count the refund. Capped by tier and
  /// never lowers a count already above the cap; only the dates actually
  /// given back get a marker, so a date the cap held back stays owed and a
  /// later settle (room freed, or a tier read right) still pays it (B-pass
  /// F6a). Returns how many freezes were given back (0 when capped). Off
  /// under the kill switch.
  int settleRescueRefunds({required bool isPro}) {
    if (!missedDayRescueEnabled()) return 0;
    final progress = UserRepository.instance.getProgress() ?? {};
    final used = (progress['streak_freeze_used_dates'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final owed = rescueRefundsOwed(used);
    if (owed.isEmpty) return 0;
    // OI-674: the server refunds (step 4 of settle_streak_freezes reads the
    // rescued row from the cloud week once the plan push landed); the device
    // asks, and the answer's `refunded_now` lowers the notice.
    if (StreakSettle.serverMode) {
      StreakSettle.instance.request('rescue');
      return 0;
    }

    final rawAvail = progress['streak_freezes_available'];
    final before = rawAvail is num ? rawAvail.toInt() : 0;
    final cap = streakFreezeCap(isPro: isPro);
    var after = before + owed.length;
    if (after > cap) after = before > cap ? before : cap;
    final given = after - before;
    if (given <= 0) return 0;

    final unshown = progress['streak_freeze_just_used'] == true;
    final rawCount = progress['streak_freeze_just_used_count'];
    final storedCount = rawCount is num && rawCount.isFinite
        ? rawCount.toInt()
        : (unshown ? 1 : 0);
    final noticeLeft = storedCount - given;

    UserRepository.instance.updateProgress({
      'streak_freezes_available': after,
      'streak_freeze_used_dates': [
        ...used,
        for (final d in owed.take(given)) FreezeLedger.marker(d),
      ],
      if (unshown && given > 0) ...{
        'streak_freeze_just_used': noticeLeft > 0,
        'streak_freeze_just_used_count': noticeLeft > 0 ? noticeLeft : 0,
      },
    });
    unawaited(SyncService.instance.syncFreezes());
    unawaited(ErrorTelemetry.logEvent(
      'streak_freeze_refund_done',
      message: 'before=$before after=$after given=$given '
          'dates=${owed.join(",")}',
    ));
    return given;
  }

  /// The plain ledger dates of this IST week (Monday <= D < today) with no
  /// `refund:D` marker whose LOCAL `schedule_<D>` row is a rescued past day
  /// (type rest, `rescued_into` a later day of D's own week). Sorted. The
  /// device-side twin of the server's rescue refund test; never throws.
  static List<String> rescueRefundsOwed(List<String> used) {
    final owed = <String>[];
    try {
      final today = istTodayStr();
      final monday = DaySwapRules.mondayOf(today);
      final refunded = FreezeLedger.refunds(used);
      for (final d in FreezeLedger.dates(used).toSet()) {
        if (d.compareTo(monday) < 0 || d.compareTo(today) >= 0) continue;
        if (refunded.contains(d)) continue;
        final raw = HiveService.instance.workoutBox.get('schedule_$d');
        if (raw is! Map) continue;
        if (raw['type'] != 'rest') continue;
        final into = raw[DaySwapRules.rescuedIntoKey];
        if (into is! String ||
            into.compareTo(d) <= 0 ||
            DaySwapRules.mondayOf(into) != DaySwapRules.mondayOf(d)) {
          continue;
        }
        owed.add(d);
      }
      owed.sort();
    } catch (_) {
      return const <String>[];
    }
    return owed;
  }

  /// How many freezes the (still unshown) notice covers once a debit of
  /// [newlySpent] dates lands on [progress]. A debit that names no date counts
  /// as one freeze. While the previous notice is still unshown
  /// (`streak_freeze_just_used == true`) its count carries over (absent or
  /// non-positive reads as 1); once Home has shown and cleared it, the count
  /// starts again from this debit alone.
  static int freezeNoticeCountAfterConsume(
    Map<String, dynamic>? progress, {
    required int newlySpent,
  }) {
    final unshown = progress?['streak_freeze_just_used'] == true;
    // `is num`, never `as num?`: this runs while the freeze debit's write is
    // being assembled, so a throw here would drop the debit itself.
    final raw = progress?['streak_freeze_just_used_count'];
    final stored = raw is num && raw.isFinite ? raw.toInt() : null;
    final carried = !unshown ? 0 : (stored == null || stored < 1 ? 1 : stored);
    return carried + (newlySpent < 1 ? 1 : newlySpent);
  }

  /// The text for a freeze that was just spent, or null when no notice is
  /// pending. A notice is handed out ONCE: it is read and CLEARED in this one
  /// call (the clear's in-memory effect is visible to the very next read), so
  /// Home's first-mount check and its background-restore listener can never
  /// both show it. The words and the LIVE count come from
  /// [streakFreezeNoticeFromProgress].
  String? takeFreezeNotice() {
    final notice =
        streakFreezeNoticeFromProgress(UserRepository.instance.getProgress());
    if (notice == null) return null;
    unawaited(UserRepository.instance.clearStreakFreezeNotice());
    return notice;
  }

  /// Commit freezes-consumed state. Called from
  /// `WorkoutRepository._calculateStreak(consume: true)` after the
  /// walk-back has identified which dates need to consume.
  ///
  /// Persists the new `streak_freezes_available` + appended
  /// `streak_freeze_used_dates` + the session-scoped notice keys read by
  /// Home's freeze snackbar: `streak_freeze_just_used`,
  /// `streak_freeze_just_used_count` (how many freezes the notice covers) and
  /// the legacy `streak_freeze_remaining_after_use` snapshot.
  ///
  /// The count ACCUMULATES while the notice is still unshown: a second debit
  /// before Home clears the flag makes the notice say "2 Streak Freezes used",
  /// not "1" (a flag with no count reads as 1, the only value a pre-count build
  /// could have written). The three notice keys are local-only: every progress
  /// payload builder names its keys, so none of them reaches the cloud.
  ///
  /// Returns the new `streak_freezes_available` after consumption
  /// (same as the [freezesAvailableAfterConsume] argument; returned
  /// for caller symmetry with `commitRefill`).
  int commitConsume({
    required int freezesAvailableAfterConsume,
    required List<String> usedDatesAfterConsume,
    // B2 telemetry — caller passes the pre-consume freeze count + the
    // list of dates the walk-back newly flagged + the walk start date.
    // Optional with safe defaults so existing callers keep compiling;
    // the canonical caller (WorkoutRepository._calculateStreak) passes
    // all three.
    int? freezesAvailableBeforeConsume,
    List<String>? newlyConsumedDates,
    String? walkStartDate,
  }) {
    // OI-674: the server spends; a device never does. The walk's own persist
    // site already refuses, this is the writer's own guard.
    if (StreakSettle.serverMode) {
      StreakSettle.instance.request('consume');
      final raw =
          UserRepository.instance.getProgress()?['streak_freezes_available'];
      return raw is num ? raw.toInt() : 0;
    }
    UserRepository.instance.updateProgress({
      'streak_freezes_available': freezesAvailableAfterConsume,
      'streak_freeze_used_dates': usedDatesAfterConsume,
      'streak_freeze_just_used': true,
      'streak_freeze_just_used_count': freezeNoticeCountAfterConsume(
        UserRepository.instance.getProgress(),
        newlySpent: newlyConsumedDates?.length ?? 0,
      ),
      'streak_freeze_remaining_after_use': freezesAvailableAfterConsume,
    });
    unawaited(SyncService.instance.syncFreezes());
    debugPrint(
        '[StreakProgressService] consume: available=$freezesAvailableAfterConsume '
        'usedDates=${usedDatesAfterConsume.length} '
        'newly=${newlyConsumedDates?.join(",") ?? "?"}');
    // B2 telemetry — record which date(s) the walk-back penalised. If
    // founder reports a spurious banner, this telemetry tells us
    // exactly which Hive row the walk-back disagreed with.
    unawaited(ErrorTelemetry.logEvent(
      'streak_freeze_consume_done',
      message: 'before=${freezesAvailableBeforeConsume ?? -1} '
          'after=$freezesAvailableAfterConsume '
          'newly=${newlyConsumedDates?.join(",") ?? ""} '
          'walk_start=${walkStartDate ?? ""}',
    ));
    return freezesAvailableAfterConsume;
  }

  /// OI-38 (audit-2026-05-17 Hermes C3) — refill orchestrator. Pre-fix the
  /// equivalent logic lived inside `StreakFreezeNotifier.build()` —
  /// write-on-read Riverpod anti-pattern. Now lives here; callers are
  /// `DayRolloverObserver._doRolloverWithRef` (every rollover) +
  /// splash post-restore (first launch). Idempotent — same Monday twice
  /// is a no-op. Returns the new available count, or null if no refill
  /// happened (already done this week, or deferred: freeze-order-d1 settles
  /// the days before this Monday with the OLD stock FIRST and only then credits,
  /// and defers until the restore for this account settled).
  int? refillIfNewWeek() {
    final thisMondayStr = istMondayKey(nowWall()); // seam-aware (dev / year-sim)
    final progress = UserRepository.instance.getProgress() ?? {};
    final lastRefill = progress['streak_freezes_last_refill'] as String?;

    final bool willRefill =
        lastRefill == null || lastRefill.compareTo(thisMondayStr) < 0;
    // B1 telemetry — fire on every refill check so we can see from
    // client_errors whether refill was attempted, what the gate saw,
    // and which side won.
    unawaited(ErrorTelemetry.logEvent(
      'streak_freeze_refill_check',
      message: 'monday=$thisMondayStr lastRefill=${lastRefill ?? "null"} '
          'willRefill=$willRefill',
    ));

    // OI-674: the server credits (settle, then credit, then this week's days).
    // The request is not owed when nothing changed, so asking on every check
    // costs no call.
    if (StreakSettle.serverMode) {
      StreakSettle.instance.request('refill_check');
      return null;
    }

    if (!willRefill) {
      return null;
    }

    // freeze-order-d1 — settle, THEN credit. Off under the kill switch
    // `disable_settle_before_refill`, the legacy tick gate and the dev
    // simulation (the reckon is then gate-closed or the old order is wanted):
    // the credit lands at once, as before this batch.
    final bool settleFirst = settleThenCreditActive;
    if (settleFirst) {
      // Defer until the restore for THIS account has settled: a credit that
      // lands first on a reinstall / pre-restore cold start is spent on last
      // week's Saturday once the restore brings the history (the credit is +1
      // per call, stamped per Monday, so an unsettled week is not made up).
      if (!SyncService.instance.restoreSettledForCurrentUser) {
        unawaited(ErrorTelemetry.logEvent(
          'streak_freeze_refill_deferred',
          message: 'monday=$thisMondayStr reason=restore_unsettled',
        ));
        return null;
      }
      // Credit due: the walk settles ONLY days before this Monday, with the
      // old stock. A throwing walk must not cost the week's credit.
      try {
        WorkoutRepository.instance.reckonStreakDecayAndPersist();
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'streak_freeze_refill_settle_failed'));
      }
    }

    final isPro = SubscriptionService.instance.isPro();
    final maxFreezes = streakFreezeCap(isPro: isPro);
    final newAvailable =
        commitRefill(maxFreezes: maxFreezes, thisMondayStr: thisMondayStr);

    if (settleFirst) {
      // The stamp is now this Monday: this reckon spends Monday-onward misses
      // against the new stock and persists the streak count.
      try {
        WorkoutRepository.instance.reckonStreakDecayAndPersist();
      } catch (e, st) {
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'streak_freeze_refill_settle_failed'));
      }
    }
    return newAvailable;
  }

  /// Single predicate for the settle-then-credit rules (freeze-order-d1), read
  /// by `refillIfNewWeek` (deferral + settle passes) AND by
  /// `WorkoutRepository._calculateStreak` (cutoff + horizon arms) so the two
  /// halves can never disagree: kill switch `disable_settle_before_refill` not
  /// set, legacy tick gate on, not a dev simulation.
  static bool get settleThenCreditActive =>
      SyncFlags.settleBeforeRefillEnabled &&
      SyncFlags.streakReckonUserGateEnabled &&
      !SyncService.pausedForSimulation;

  // ── First-PRO grant / lapse-reset (Phase 2 Unit C) ─────────

  /// Grants 3 streak freezes on the FIRST-EVER PRO upgrade.
  ///
  /// Idempotent: if `streak_freezes_first_pro_grant_done == true`
  /// the method is a no-op, so boot-refresh of an already-PRO
  /// user (which calls `writeSubscriptionState(isPro:true)` every
  /// launch) NEVER re-triggers the grant. The migration-095 backfill
  /// pre-sets the flag for every user who was ever PRO, so the
  /// phantom-grant-on-reinstall path is also blocked.
  ///
  /// Guard: caller must verify `HiveUserSession.currentOwnerFullId
  /// != null` before calling — ensures the session box (and therefore
  /// the progress map) is open and owned by the correct user. The
  /// flag itself is the final safety net.
  void grantFirstProFreezes() {
    // OI-674 (closes OI-448): the grant exists only in the server function.
    if (StreakSettle.serverMode) {
      // Called on every PRO boot: ask only while the cached flag is unset.
      final cached = UserRepository.instance.getProgress();
      if (cached?['streak_freezes_first_pro_grant_done'] == true) return;
      StreakSettle.instance.request('pro_grant');
      return;
    }
    final progress = UserRepository.instance.getProgress() ?? {};
    final alreadyGranted =
        (progress['streak_freezes_first_pro_grant_done'] as bool?) ?? false;
    if (alreadyGranted) return; // idempotent guard

    final currentAvailable =
        (progress['streak_freezes_available'] as int?) ?? 0;
    final newAvailable = currentAvailable < 3 ? 3 : currentAvailable;

    UserRepository.instance.updateProgress({
      'streak_freezes_available': newAvailable,
      'streak_freezes_first_pro_grant_done': true,
    });
    unawaited(SyncService.instance.syncFreezes());
    debugPrint('[StreakProgressService] grantFirstProFreezes: '
        '$currentAvailable → $newAvailable (flag set)');
    unawaited(ErrorTelemetry.logEvent(
      'streak_freeze_first_pro_grant',
      message: 'before=$currentAvailable after=$newAvailable',
    ));
  }

  /// Resets `streak_freezes_available` to the free-tier cap (1) on
  /// subscription lapse. Called from `_downgradeLocally` in
  /// `SubscriptionService`.
  ///
  /// Contract: ONLY clamps `available` — does NOT touch the
  /// `streak_freezes_first_pro_grant_done` flag. Preserving the flag
  /// ensures a re-purchase after lapse does NOT re-grant 3 freezes
  /// (the weekly refill at the start of the new PRO week is the
  /// correct restore path).
  void resetToFreeCapOnLapse() {
    // OI-674: the server clamps (72 hours after the subscription ended).
    if (StreakSettle.serverMode) {
      final raw =
          UserRepository.instance.getProgress()?['streak_freezes_available'];
      // Nothing above the free cap = nothing to clamp = no reason to ask now.
      StreakSettle.instance
          .request(raw is num && raw > 1 ? 'lapse' : 'lapse_check');
      return;
    }
    final progress = UserRepository.instance.getProgress() ?? {};
    final currentAvailable =
        (progress['streak_freezes_available'] as int?) ?? 1;
    final cappedAvailable = currentAvailable > 1 ? 1 : currentAvailable;
    if (cappedAvailable != currentAvailable) {
      UserRepository.instance.updateProgress({
        'streak_freezes_available': cappedAvailable,
        // flag intentionally NOT written — preserve grant history so a
        // re-purchase after lapse does NOT re-grant 3.
      });
      debugPrint('[StreakProgressService] resetToFreeCapOnLapse: '
          '$currentAvailable → $cappedAvailable');
      unawaited(ErrorTelemetry.logEvent(
        'streak_freeze_lapse_reset',
        message: 'before=$currentAvailable after=$cappedAvailable',
      ));
    }
    // B-pass Finding 4 (f9d2e7): ALWAYS push on lapse — even when local is
    // already at/below the free cap — so a stale cloud row (a higher available
    // from an unsynced mid-week PRO state) converges to the free cap and a
    // later reinstall's restore cannot re-inflate a free user back above 1.
    unawaited(SyncService.instance.syncFreezes());
  }

  /// Piece B (lapse gap policy): a phase was generated after a BLANK gap (no
  /// schedule rows between the old window and the new start), so the streak
  /// freezes go to 0. A blank gap of 7+ days holds at least 3 planned days (the
  /// smallest plan), which equals the cap of 3, so zeroing equals simulating the
  /// missed days; the weekly refill (+1 per Monday opened, capped) continues
  /// from 0. The grant
  /// flag and the used-dates ledger are untouched. Local write first, then a
  /// background push (`mergeFreezeProgress` takes the LOWER `available` within a
  /// week, so a zero cannot be refunded by a stale cloud row). Kill switch
  /// `disable_lapse_gap_policy` (checked by the caller via `lapseGapPolicyEnabled`).
  void resetFreezesAfterGap({required int gapDays}) {
    // OI-674: the server zeroes. The device remembers WHICH gap (the IST day
    // the reset was decided) until an answer acknowledges it.
    if (StreakSettle.serverMode) {
      StreakSettle.instance.noteGapReset(istTodayStr());
      unawaited(ErrorTelemetry.logEvent(
        'streak_freeze_gap_reset',
        message: 'server_mode gap_days=$gapDays',
      ));
      return;
    }
    final progress = UserRepository.instance.getProgress() ?? {};
    final before = (progress['streak_freezes_available'] as int?) ?? 0;
    if (before != 0) {
      UserRepository.instance.updateProgress({'streak_freezes_available': 0});
      unawaited(ErrorTelemetry.logEvent(
        'streak_freeze_gap_reset',
        message: 'before=$before gap_days=$gapDays',
      ));
    }
    unawaited(SyncService.instance.syncFreezes());
  }

  // ── OI-674: the server owns the freeze row ─────────────────

  /// Bumped whenever the cached freeze keys were replaced by a server answer or
  /// a restore in server mode. `streakProvider`, `streakFreezeProvider` and
  /// Home's freeze notice follow it.
  final ValueNotifier<int> freezeCacheTick = ValueNotifier<int>(0);

  /// The five local freeze keys.
  static const List<String> freezeCacheKeys = <String>[
    'streak_freezes_available',
    'streak_freeze_used_dates',
    'streak_freezes_last_refill',
    'streak_freezes_first_pro_grant_done',
    'streak_progress_version',
  ];

  /// OI-674 — the ONE replace rule of server mode. Returns the values the five
  /// local freeze keys take from a cloud `user_progress` row: the cloud's
  /// values EXACTLY (no lower-wins, no union), except the version, which is
  /// `max(local, cloud)`. The cloud column `streak_freezes_used_dates` maps to
  /// the local key `streak_freeze_used_dates`. Pure; a cloud field of the wrong
  /// type keeps the local value (a half-read row must not blank the cache).
  static Map<String, dynamic> replaceFreezeKeysFromCloud(
    Map<String, dynamic> local,
    Map<dynamic, dynamic> cloudRow,
  ) {
    final out = <String, dynamic>{};
    final avail = cloudRow['streak_freezes_available'];
    if (avail is num && avail.isFinite) {
      out['streak_freezes_available'] = avail.toInt().clamp(0, 3);
    }
    final used = cloudRow['streak_freezes_used_dates'];
    if (used is List) {
      out['streak_freeze_used_dates'] = [for (final e in used) e.toString()];
    }
    if (cloudRow.containsKey('streak_freezes_last_refill')) {
      final stamp = cloudRow['streak_freezes_last_refill'];
      out['streak_freezes_last_refill'] = stamp?.toString();
    }
    final grant = cloudRow['streak_freezes_first_pro_grant_done'];
    if (grant is bool) out['streak_freezes_first_pro_grant_done'] = grant;
    final cloudVersion = cloudRow['streak_progress_version'];
    final localVersion = local['streak_progress_version'];
    if (cloudVersion is num && cloudVersion.isFinite) {
      final l = localVersion is num && localVersion.isFinite
          ? localVersion.toInt()
          : 0;
      final c = cloudVersion.toInt();
      out['streak_progress_version'] = c > l ? c : l;
    }
    return out;
  }

  /// The settle answer's `row` object as a cloud `user_progress` row (the
  /// function names its fields shortly).
  static Map<String, dynamic> cloudRowOfSettleAnswer(Map<dynamic, dynamic> row) =>
      <String, dynamic>{
        'streak_freezes_available': row['available'],
        'streak_freezes_used_dates': row['used_dates'],
        'streak_freezes_last_refill': row['last_refill'],
        'streak_freezes_first_pro_grant_done': row['grant_done'],
        'streak_progress_version': row['version'],
      };

  /// True when [next] changes one of [local]'s values.
  static bool freezeKeysDiffer(
      Map<String, dynamic> local, Map<String, dynamic> next) {
    for (final e in next.entries) {
      final a = local[e.key];
      final b = e.value;
      if (a is List && b is List) {
        if (a.length != b.length) return true;
        for (var i = 0; i < a.length; i++) {
          if (a[i].toString() != b[i].toString()) return true;
        }
      } else if (a != b) {
        return true;
      }
    }
    return false;
  }

  /// The plain dates and the `refund:` markers that [after] holds and [before]
  /// did not. Zero when [before] is not a list (no cache yet: nothing to
  /// compare, so nothing is announced).
  @visibleForTesting
  static ({int spent, int refunded}) ledgerDelta(Object? before, Object? after) {
    if (before is! List || after is! List) return (spent: 0, refunded: 0);
    final had = {for (final e in before) e.toString()};
    var spent = 0;
    var refunded = 0;
    for (final e in {for (final e in after) e.toString()}) {
      if (had.contains(e)) continue;
      if (e.startsWith('refund:')) {
        refunded++;
      } else {
        spent++;
      }
    }
    return (spent: spent, refunded: refunded);
  }

  /// OI-674 — makes the server's row the device's freeze cache, and keeps the
  /// "a freeze was just used" notice honest: [spentNow] dates raise it,
  /// [refundedNow] dates lower it (the rule of [settleRescueRefunds]). Writes
  /// nothing when nothing changes. Synchronous up to the Hive write. Returns
  /// true when the cache changed.
  bool adoptServerRow(
    Map<dynamic, dynamic> cloudRow, {
    int spentNow = 0,
    int refundedNow = 0,
  }) {
    // Only while the server decides: with the device switch set or a
    // simulation running, the old bodies own these keys.
    if (!StreakSettle.serverMode) return false;
    final progress = UserRepository.instance.getProgress() ?? <String, dynamic>{};
    final next = replaceFreezeKeysFromCloud(progress, cloudRow);
    final fields = <String, dynamic>{
      for (final e in next.entries)
        if (freezeKeysDiffer(progress, {e.key: e.value})) e.key: e.value,
    };
    // The notice follows the LEDGER, not only this call's lists: a spend whose
    // answer was lost (timeout) comes back in the retry's row with an empty
    // `spent_now`. A date or marker the cache did not hold counts once.
    final delta = ledgerDelta(
        progress['streak_freeze_used_dates'], next['streak_freeze_used_dates']);
    if (delta.spent > spentNow) spentNow = delta.spent;
    if (delta.refunded > refundedNow) refundedNow = delta.refunded;
    if (spentNow > 0 || refundedNow > 0) {
      final unshown = progress['streak_freeze_just_used'] == true;
      final rawCount = progress['streak_freeze_just_used_count'];
      final stored = rawCount is num && rawCount.isFinite
          ? rawCount.toInt()
          : (unshown ? 1 : 0);
      final carried = unshown ? (stored < 1 ? 1 : stored) : 0;
      final left = carried + spentNow - refundedNow;
      if (spentNow > 0 || unshown) {
        fields.addAll(<String, dynamic>{
          'streak_freeze_just_used': left > 0,
          'streak_freeze_just_used_count': left > 0 ? left : 0,
          if (left > 0 && next['streak_freezes_available'] != null)
            'streak_freeze_remaining_after_use':
                next['streak_freezes_available'],
        });
      }
    }
    if (fields.isEmpty) return false;
    UserRepository.instance.updateProgress(fields);
    freezeCacheTick.value++;
    return true;
  }

  /// Pure merge of local vs cloud streak-freeze state for the restore path
  /// (`_restoreFreezes`). D1 (f9d2e7): `streak_freeze_used_dates` is now a
  /// PERMANENT ledger (commitRefill prunes >365d, never clears), so used_dates
  /// is ALWAYS the UNION of both sides — neither a stale cloud snapshot nor a
  /// fresh local consume may ever drop a historically-frozen day. The weekly
  /// BUDGET (`available` / `last_refill`) still keys on last_refill:
  ///   - SAME week (equal last_refill): take the LOWER available (never refund).
  ///   - cloud refill STRICTLY newer: cloud available is the current-week truth.
  ///   - local refill strictly newer (or cloud last_refill null): keep local
  ///     available; the caller schedules a syncFreezes to push it up.
  /// Pre-D1 this treated used_dates as PER-WEEK and dropped it on the
  /// newer-refill branches; with the a8f3d1 fix (which stopped the unconditional
  /// same-week overwrite) the union is now total. The slow-boot flip (ADR-0014)
  /// opened the concurrent-consume window restore must tolerate.
  /// closes-diagnose: a8f3d1, f9d2e7.
  static FreezeMergeResult mergeFreezeProgress({
    required int localAvailable,
    required List<String> localUsed,
    required String? localLastRefill,
    required int cloudAvailable,
    required List<String> cloudUsed,
    required String? cloudLastRefill,
  }) {
    int clamp3(int v) => v.clamp(0, 3);
    // D1 (f9d2e7): PERMANENT ledger → used_dates is ALWAYS the union of both
    // sides, on EVERY branch. Pure (no clock dependency here) — growth is
    // bounded by commitRefill's weekly prune, so this stays deterministic.
    final mergedUsed = (<String>{...localUsed, ...cloudUsed}.toList())..sort();

    // OI-348 P3 (docs/plans/oi348-landing3d.md §3.4): a `refund:<D>` marker
    // is a legitimate +1 (a rescued missed day). A side is raised by +1 for
    // each marker the OTHER side has, it lacks, and whose plain date D it
    // HOLDS (it debited that spend), dated on/after its own last_refill. A
    // side that never saw the spend is never raised, so the "never refund a
    // spend" rule below still holds for every spend that was not rescued.
    // With no markers both raises are 0 and every branch is the old rule.
    final localRaise = FreezeLedger.unseenRefundsFor(
        side: localUsed, other: cloudUsed, sideLastRefill: localLastRefill);
    final cloudRaise = FreezeLedger.unseenRefundsFor(
        side: cloudUsed, other: localUsed, sideLastRefill: cloudLastRefill);
    final localMarkerUnseen = FreezeLedger.refunds(localUsed)
        .difference(FreezeLedger.refunds(cloudUsed))
        .isNotEmpty;

    // Same week on both sides — take the LOWER available (never refund a freeze).
    if (localLastRefill != null &&
        cloudLastRefill != null &&
        localLastRefill == cloudLastRefill) {
      final l = localAvailable + localRaise;
      final c = cloudAvailable + cloudRaise;
      final avail = l < c ? l : c;
      return FreezeMergeResult(
        available: clamp3(avail),
        usedDates: mergedUsed,
        lastRefill: localLastRefill,
        scheduleSyncUp: localMarkerUnseen,
      );
    }

    // cloudWins also covers the brand-new-user case (BOTH last_refill null →
    // localLastRefill==null → true): the weekly budget defers to cloud, but
    // used_dates is still the (here empty) union. lastRefill stays null until
    // the first weekly refill stamps it. B-pass P2.
    final bool cloudWins = localLastRefill == null ||
        (cloudLastRefill != null &&
            cloudLastRefill.compareTo(localLastRefill) > 0);
    if (cloudWins) {
      return FreezeMergeResult(
        available: clamp3(cloudAvailable + cloudRaise),
        usedDates: mergedUsed,
        lastRefill: cloudLastRefill ?? localLastRefill,
        scheduleSyncUp: localMarkerUnseen,
      );
    }
    // Local refill strictly newer — keep local available; push it up to cloud.
    return FreezeMergeResult(
      available: clamp3(localAvailable + localRaise),
      usedDates: mergedUsed,
      lastRefill: localLastRefill,
      scheduleSyncUp: true,
    );
  }
}

/// OI-348 P3 — the two entry shapes of the PERMANENT freeze ledger
/// (`streak_freeze_used_dates`, cloud `streak_freezes_used_dates`, `text[]`):
/// a plain IST date `YYYY-MM-DD` (a freeze was spent covering that day) and a
/// marker `refund:YYYY-MM-DD` (that spend was given back because the day's
/// missed workout was rescued, see [StreakProgressService.settleRescueRefunds]).
/// The plain date stays next to its marker. Pure.
class FreezeLedger {
  FreezeLedger._();

  static const String refundPrefix = 'refund:';

  static bool isMarker(String entry) => entry.startsWith(refundPrefix);

  static String marker(String date) => '$refundPrefix$date';

  /// The date an entry is about (the plain date, or a marker's date).
  static String dateOf(String entry) =>
      isMarker(entry) ? entry.substring(refundPrefix.length) : entry;

  /// The plain (spent) dates, markers left out.
  static List<String> dates(Iterable<String> ledger) =>
      [for (final e in ledger) if (!isMarker(e)) e];

  /// The dates that carry a refund marker.
  static Set<String> refunds(Iterable<String> ledger) =>
      {for (final e in ledger) if (isMarker(e)) dateOf(e)};

  /// How many refunds [other] knows that [side] does not, counting only a
  /// date [side] itself debited (holds as a plain date) on or after
  /// [sideLastRefill] (no bound when null). See [StreakProgressService.
  /// mergeFreezeProgress].
  static int unseenRefundsFor({
    required List<String> side,
    required List<String> other,
    required String? sideLastRefill,
  }) {
    final sideDates = dates(side).toSet();
    final sideRefunds = refunds(side);
    var n = 0;
    for (final d in refunds(other)) {
      if (sideRefunds.contains(d)) continue;
      if (!sideDates.contains(d)) continue;
      if (sideLastRefill != null && d.compareTo(sideLastRefill) < 0) continue;
      n++;
    }
    return n;
  }
}

/// Result of [StreakProgressService.mergeFreezeProgress] (restore freeze merge).
class FreezeMergeResult {
  final int available;
  final List<String> usedDates;
  final String? lastRefill;
  final bool scheduleSyncUp;
  const FreezeMergeResult({
    required this.available,
    required this.usedDates,
    required this.lastRefill,
    required this.scheduleSyncUp,
  });
}
