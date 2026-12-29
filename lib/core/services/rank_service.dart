import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/stat_snapshot_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import 'rank_ladder_data.dart';
import 'rank_rules.dart';

class RankInfo {
  final RankLadderEntry entry;
  final DateTime? achievedAt;
  final int? daysUntilEligible;
  // F18 (2026-06-07): removed `workoutsRemaining` — no kRankGates entry sets
  // `totalWorkoutsAtLeast`, so it was always null. The ladder is gated on
  // streak / weeks-since-signup / completion-rate, never raw workout count.

  const RankInfo({
    required this.entry,
    this.achievedAt,
    this.daysUntilEligible,
  });
}

class LadderEntryView {
  final RankLadderEntry entry;
  final bool isEarned;
  final DateTime? earnedAt;
  final String? gateText;

  const LadderEntryView({
    required this.entry,
    required this.isEarned,
    this.earnedAt,
    this.gateText,
  });
}

class RankService {
  RankService._();
  static final RankService instance = RankService._();

  /// OI-37 (audit-2026-05-17 Hermes C2) — invalidation hook. Mirrors
  /// `NutritionWriteService.onStateChanged` set from `app.dart`. Fires after
  /// every successful promotion so reactive readers (`userProfileProvider`,
  /// rank widgets) rebuild against the freshly-updated local Hive profile.
  /// Pre-fix the cloud `user_profile.current_rank_code` was updated but the
  /// local Hive profile + UI showed the stale rank until next sync.
  static void Function()? onStateChanged;

  /// Diagnose 3a7b9f (2026-05-27): rank is permanent. Returns true ONLY
  /// when [qualified] is strictly higher in the ladder than [currentCode].
  /// Pre-fix the cloud + Hive denormalizations were unconditionally
  /// overwritten with the currently-qualifying ceiling (which drops when
  /// the user breaks a sailor-track streak gate). Extracted as a pure
  /// function so the no-demotion contract can be exercised directly by
  /// `test/contracts/rank_no_demotion_behavioral_test.dart` without
  /// requiring a live Supabase round-trip.
  static bool shouldPromote(String? currentCode, RankLadderEntry qualified) {
    final currentOrdinal = currentCode == null
        ? -1
        : (rankByCode(currentCode)?.ordinal ?? -1);
    return qualified.ordinal > currentOrdinal;
  }

  /// The highest rung the server has on record for this account, with every
  /// lower one, as far as this app run knows.
  ({String uid, int ordinal})? _confirmed;

  @visibleForTesting
  void debugForgetConfirmed() => _confirmed = null;

  // ── Public API ─────────────────────────────────────────────────

  /// Whether this device's open boxes are [uid]'s.
  @visibleForTesting
  static bool localBoxesBelongTo(String uid) =>
      HiveUserSession.currentOwnerFullId == uid;

  Future<void> evaluateAndPromote() async {
    try {
      final user = SupabaseService.instance.currentUser;
      if (user == null) return; // not signed in — nothing to write

      // C-7 (audit-2026-05-11) — defensive HiveUserSession bootstrap.
      // Splash fires this fire-and-forget before `_ensureLocalUser` has
      // necessarily opened the session. Without this, every
      // user-scoped box read inside `_readEvaluationState` would throw
      // `HiveUserSession not opened` and the surrounding catch would
      // silently swallow it → users miss rank promotions.
      await HiveUserSession.ensureOpenedForCurrentSession();

      final inputs =
          rankEvaluationInputs(createdAt: DateTime.tryParse(user.createdAt));
      if (inputs.skipReason != null) {
        unawaited(ErrorTelemetry.logEvent('rank_write_skipped',
            message: 'reason=${inputs.skipReason}'));
        return;
      }
      final state = inputs._state;
      final qualifiedCode = _qualifiedRankCode(state);
      final qualified = rankByCode(qualifiedCode)!;

      // Scale phase 4b: the server's record only grows, so what it confirmed
      // once in this app run needs no second look.
      final confirmed = _confirmed;
      if (confirmed != null &&
          confirmed.uid == user.id &&
          qualified.ordinal <= confirmed.ordinal &&
          SyncFlags.askOnceEnabled) {
        return;
      }

      // Read currently-recorded promotions to find which (if any)
      // ranks we still need to insert. `rank_promotions` has UNIQUE
      // (user_id, rank_code) so upsert is safe under retries.
      final supa = SupabaseService.instance.client;
      final existing = await supa
          .from('rank_promotions')
          .select('rank_code')
          .eq('user_id', user.id);
      final existingCodes = (existing as List)
          .map((e) => (e as Map)['rank_code'] as String)
          .toSet();

      // Promote every rank up to and including `qualified` that
      // hasn't been recorded yet. (User might leap multiple rungs in
      // one evaluation — e.g. server cron after long absence.)
      final toInsert = <Map<String, dynamic>>[];
      for (final r in kRankLadder) {
        if (r.ordinal > qualified.ordinal) break;
        if (existingCodes.contains(r.code)) continue;
        toInsert.add({
          'user_id': user.id,
          'rank_code': r.code,
          'trigger_type': _triggerTypeFor(r.code),
          'trigger_metadata': {
            'streak': state.streakDays,
            'total_workouts': state.totalWorkouts,
            'weeks': state.weeksSinceSignup,
            'source': 'client',
          },
        });
      }

      if (toInsert.isNotEmpty) {
        await supa.from('rank_promotions').upsert(
              toInsert,
              onConflict: 'user_id,rank_code',
            );

        // APK Test #6 / Plan F-10 — capture a promotion snapshot per
        // newly-inserted rank. Fire-and-forget; idempotent via
        // (user_id, source='promotion', rank_at_snapshot) check inside
        // snapshotOnPromotion. UNIQUE (user_id, rank_code) on
        // rank_promotions ensures we only get here once per rank, so
        // the snapshot also fires at most once per rank.
        for (final row in toInsert) {
          final code = row['rank_code'] as String;
          unawaited(StatSnapshotService.instance.snapshotOnPromotion(code));
        }
      }

      // Update denormalized current_rank_code only when it actually
      // changed — avoids a no-op write on every call.
      final currentDenorm = await supa
          .from('user_profile')
          .select('current_rank_code')
          .eq('user_id', user.id)
          .maybeSingle();
      final currentCode = currentDenorm == null
          ? null
          : (currentDenorm)['current_rank_code'] as String?;
      // Diagnose 3a7b9f (2026-05-27): rank is permanent — never demote on
      // recompute. `qualified` is the currently-qualifying ceiling and can
      // drop when the user breaks a sailor-track streak gate (e.g. SD1
      // requires streak >= 7). Pre-fix `currentCode != qualified.code`
      // unconditionally overwrote, so streak loss demoted SD1 → SD2.
      // Source of truth for "highest ever achieved" is rank_promotions;
      // user_profile.current_rank_code is its denormalization and must
      // only move UP. Helper extracted as `shouldPromote` for behavioral
      // test coverage.
      if (shouldPromote(currentCode, qualified)) {
        final achievedAtIso = DateTime.now().toIso8601String();
        await supa.from('user_profile').update({
          'current_rank_code': qualified.code,
          'current_rank_achieved_at': achievedAtIso,
        }).eq('user_id', user.id);

        // The awaits above can outlive a sign-out: this rank is not the next
        // account's (a27f04).
        if (!localBoxesBelongTo(user.id)) return;

        // OI-37 — sync the same fields into local Hive so getCurrentRank()
        // returns the new rank immediately. Without this the cloud has the
        // new rank but local readers serve the old rank until the next
        // SyncService.restoreFromCloudForUser cycle (could be minutes).
        // Fire-and-forget telemetry on failure; the cloud write succeeded
        // so the user does have PRO entitlement to the new rank.
        try {
          await UserRepository.instance.updateProfileFields({
            'current_rank_code': qualified.code,
            'current_rank_achieved_at': achievedAtIso,
          });
        } catch (e, st) {
          debugPrint('[RankService] local profile update failed: $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'rank_service_local_profile_update'));
        }

        // OI-37 — notify Riverpod listeners. app.dart wires this to
        // `ref.invalidate(userProfileProvider)` so rank widgets rebuild.
        try {
          onStateChanged?.call();
        } catch (_) {
          // ProviderScope may be disposing — invalidation is best-effort.
        }

        // Theme B (diagnose 2026-05-22 9aa2c1) — stamp pending celebration.
        // Home screen reads + clears this on next mount/resume and pushes
        // PromotionCelebrationScreen (existing widget, pre-fix had zero
        // call sites). NOT synced to cloud — client-side celebration state.
        // Diagnose 8b1f3d: the floor rung (a new account's null → SD2) is
        // never celebrated; the rank fields above still move.
        if (shouldStampPromotionCelebration(qualified.code)) {
          if (!localBoxesBelongTo(user.id)) return;
          try {
            await UserRepository.instance
                .setPendingPromotionRankCode(qualified.code);
            unawaited(ErrorTelemetry.logEvent(
                'rank_promotion_pending_stamped',
                message: 'rank_code=${qualified.code} prev_code=$currentCode'));
          } catch (e, st) {
            debugPrint('[RankService] pending promotion stamp failed: $e\n$st');
            unawaited(ErrorTelemetry.recordNonFatal(e, st,
                reason: 'rank_service_pending_promotion_stamp'));
          }
        }
      }
      // Without a profile row (a new account, not pushed yet) the update above
      // changed nothing: the next check has to try again.
      if (currentDenorm != null) {
        _confirmed = (uid: user.id, ordinal: qualified.ordinal);
      }
    } catch (e, st) {
      // H-42 (audit-2026-05-11) — fire-and-forget contract; errors
      // must never propagate to UI but they MUST reach Crashlytics +
      // client_errors. Splash + post-workout hot path; pre-fix a
      // single debugPrint left us blind to silent failures.
      debugPrint('[RankService.evaluateAndPromote] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'rank_service_evaluate_and_promote'));
    }
  }

  RankInfo getCurrentRank() {
    try {
      final profile = UserRepository.instance.getProfile() ?? {};
      final code = (profile['current_rank_code'] as String?) ?? 'SD2';
      final entry = rankByCode(code) ?? rankByCode('SD2')!;
      final achievedAtRaw = profile['current_rank_achieved_at'];
      final achievedAt = achievedAtRaw is String
          ? DateTime.tryParse(achievedAtRaw)
          : null;
      return RankInfo(entry: entry, achievedAt: achievedAt);
    } catch (e, st) {
      // H-42 (audit-2026-05-11) — same pattern as above.
      debugPrint('[RankService.getCurrentRank] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'rank_service_get_current_rank'));
      return RankInfo(entry: rankByCode('SD2')!);
    }
  }

  RankInfo? getNextRank() {
    final current = getCurrentRank();
    if (current.entry.isTerminal) return null;
    final nextOrdinal = current.entry.ordinal + 1;
    if (nextOrdinal >= kRankLadder.length) return null;
    final nextEntry = kRankLadder[nextOrdinal];

    // How many days away the user is: the ONE rule `nextRankEta`
    // (rank_rules.dart; weeks and streak only, the streak at ~1.75 days per
    // workout, capped at 365). The coach snapshot reads the same function
    // (OI-538 Landing 4b-ii-a). F18 (2026-06-07): no kRankGates entry sets
    // `totalWorkoutsAtLeast`, so there is no "in ~N workouts" term.
    final state = _readEvaluationState();
    final eta = nextRankEta(
      nextCode: nextEntry.code,
      weeksSinceSignup: state.weeksSinceSignup,
      streakDays: state.streakDays,
    );
    return RankInfo(entry: nextEntry, daysUntilEligible: eta?.days);
  }

  /// The next rank as the coach is told it (OI-538 Landing 4b-ii-a): the
  /// chip's number ([nextRankEta]), the gates still open beside it (the rule's
  /// own walk, [_unmetGates]), and whether the promotion write guard holds.
  /// ONE [rankEvaluationInputs] call (the real restore marker); the current
  /// code is read here, never through [getCurrentRank] (which swallows a read
  /// failure into SD2): a throw gives [NextRankFailed], never [NextRankTop].
  /// [streakDays] = the snapshot's walked streak (null = the repo's).
  NextRankView nextRankView({int? streakDays}) {
    try {
      debugBeforeNextRankViewRead?.call();
      final profile = UserRepository.instance.getProfile() ?? const {};
      final rawCode = profile['current_rank_code'];
      final current = (rawCode is String ? rankByCode(rawCode) : null) ??
          rankByCode('SD2')!;
      final nextOrdinal = current.ordinal + 1;
      if (current.isTerminal || nextOrdinal >= kRankLadder.length) {
        return const NextRankTop();
      }
      final next = kRankLadder[nextOrdinal];
      final gate = kRankGates[next.code]!;
      // `weeks` is filtered out of the open list below because the weeks
      // term of the ETA uses the gate's weeks, and the two week fields are
      // equal on every rung (rank_ladder_fixture.json asserts it).
      assert(gate.minWeeksSinceSignup == null ||
          gate.minWeeksSinceSignup == next.minWeeks);

      final raw = SupabaseService.instance.currentUser?.createdAt;
      final inputs = rankEvaluationInputs(
        createdAt: raw == null ? null : DateTime.tryParse(raw),
        streakDays: streakDays,
      );
      final s = inputs._state;
      final eta = nextRankEta(
        nextCode: next.code,
        weeksSinceSignup: s.weeksSinceSignup,
        streakDays: s.streakDays,
      );
      final open = _unmetGates(next.code, s, catchCompletion: true)
          .where((g) => g != 'weeks' && g != 'streak')
          .toList();
      final weeksOut = gate.minWeeksSinceSignup == null
          ? 0
          : math.max(0, gate.minWeeksSinceSignup! - s.weeksSinceSignup);
      final streakOut = gate.streakAtLeast == null
          ? 0
          : math.max(0, gate.streakAtLeast! - s.streakDays);
      final reason = inputsNotReadyReasonOf(inputs.skipReason);
      return NextRankReady(
        entry: next,
        daysUntilEligible: eta?.days,
        daysCapped: eta?.capped ?? false,
        otherGatesOpen: open,
        weeks: inputs.viewWeeks,
        walkWeeks: s.weeksSinceSignup,
        streak: s.streakDays,
        totalWorkouts: s.totalWorkouts,
        deployments: s.deploymentsComplete,
        bindingConstraint: nextRankBindingConstraint(
          weeksOut: weeksOut,
          streakOut: streakOut,
          otherGatesOpen: open,
          hasEta: eta != null,
        ),
        inputsNotReady: reason != null,
        inputsNotReadyReason: reason,
      );
    } catch (e, st) {
      debugPrint('[RankService.nextRankView] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'rank_service_next_rank_view'));
      return const NextRankFailed();
    }
  }

  /// Test seam: runs first inside [nextRankView]'s try (a throw there gives
  /// [NextRankFailed]). Reset it in `tearDown`.
  @visibleForTesting
  static void Function()? debugBeforeNextRankViewRead;

  /// Test seam: the streak [getNextRank] (the chip) uses; null = the repo's.
  /// Reset it in `tearDown`.
  @visibleForTesting
  static int? debugDisplayStreakOverride;

  /// Test seam: the completion read [rankEvaluationInputs] gives the rule
  /// (null = the repo's `completionRateOverWindow`). Lets a test make that
  /// read throw on the view's path. Reset it in `tearDown`.
  @visibleForTesting
  static double Function(int window)? debugCompletionRateProvider;

  /// `progress['total_workouts_done']`, the rank rule's workout count and the
  /// one read of it for the rank keys (OI-538 Landing 4b-ii-a): a stored
  /// number of any kind is truncated to an int, anything else (or a read that
  /// throws) is 0, so a malformed value never throws out of the snapshot.
  int totalWorkoutsDone() {
    try {
      final v = UserRepository.instance.getProgress()?['total_workouts_done'];
      return v is num ? v.toInt() : 0;
    } catch (e, st) {
      debugPrint('[RankService.totalWorkoutsDone] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'rank_service_total_workouts_done'));
      return 0;
    }
  }

  /// Days until the user reaches the next rank.
  ///
  /// Returns 0 if: at top rank, requirements already met, or no days gate.
  /// ALWAYS non-negative. Shared helper so both chip header and profile
  /// RANK card use the same value with the same sign.
  int daysUntilNextRank() {
    final next = getNextRank();
    return next?.daysUntilEligible?.clamp(0, 365) ?? 0;
  }

  List<LadderEntryView> getLadder() {
    final current = getCurrentRank();
    return kRankLadder.map((entry) {
      final isEarned = entry.ordinal <= current.entry.ordinal;
      final earnedAt =
          (entry.code == current.entry.code) ? current.achievedAt : null;
      return LadderEntryView(
        entry: entry,
        isEarned: isEarned,
        earnedAt: earnedAt,
        gateText: isEarned ? null : _humanGateText(entry),
      );
    }).toList();
  }

  // ── Internals ──────────────────────────────────────────────────

  String _triggerTypeFor(String code) {
    switch (code) {
      case 'SD2':
        return 'signup';
      case 'PO':
      case 'CPO':
        return 'deployment_complete';
      case 'SubLt':
      case 'LtCdr':
      case 'Cdr':
      case 'Capt':
        return 'workout_count';
      case 'MCPO':
        return 'calendar';
      default:
        return 'combined';
    }
  }

  /// Test #10 obs 2 — surfaces every active gate half (the previous
  /// implementation used early-return on a single branch and silently
  /// dropped `deploymentsCompleteAtLeast` for PO/CPO and the entire
  /// `completionRateMinimum` half for MCPO + every officer rank).
  ///
  /// Output is a compact single line, parts joined by ` · ` middot:
  ///   `30-workout streak · 12 weeks of service · 2 deployments complete`
  ///   `52 weeks active · 80% completion · trained in the last 14 days`
  ///   `2 years of service · 80% completion (rolling 26 weeks)`
  ///
  /// Officer-track calendar weeks (≥104) are rendered in years for
  /// readability — `104 → 2 years`, `130 → 2.5 years`, etc.
  String _humanGateText(RankLadderEntry entry) {
    if (entry.code == 'SD2') return 'Earned on your commitment';

    final gate = kRankGates[entry.code]!;
    final parts = <String>[];

    if (gate.streakAtLeast != null) {
      parts.add('${gate.streakAtLeast}-workout streak');
    }

    final weeks = entry.minWeeks;
    if (weeks > 0) {
      parts.add(_weeksLabel(weeks, entry));
    }

    if (gate.deploymentsCompleteAtLeast != null) {
      parts.add('${gate.deploymentsCompleteAtLeast} deployments complete');
    }

    if (gate.completionRateMinimum != null &&
        gate.completionRateWindowWeeks != null) {
      final pct = (gate.completionRateMinimum! * 100).round();
      final win = gate.completionRateWindowWeeks!;
      final winLabel = win >= 104
          ? '${(win / 52).toStringAsFixed(0)} years'
          : '$win weeks';
      // MCPO is the only rank that pairs completionRate with maxGapDays.
      // Render its completion compactly without "rolling" qualifier so
      // the third part (gap rule) reads as a peer.
      if (gate.maxGapDays != null) {
        parts.add('$pct% completion');
      } else {
        parts.add('$pct% completion (rolling $winLabel)');
      }
    }

    if (gate.maxGapDays != null) {
      parts.add('trained in the last ${gate.maxGapDays} days');
    }

    if (parts.isEmpty) {
      // Fallback for any rank whose gates are entirely empty besides
      // minWeeksSinceSignup. Should not happen for any of the 11 ranks
      // today; defensive.
      return '${entry.minWeeks} weeks to unlock ${entry.displayName}';
    }

    return parts.join(' · ');
  }

  /// Returns the calendar-weeks half of the gate, rendered in years for
  /// officer ranks (≥104 weeks) and in weeks otherwise. Sailor ranks
  /// keep weeks because they're short enough to read directly
  /// (`1 week`, `4 weeks`, `12 weeks`, `26 weeks`).
  String _weeksLabel(int weeks, RankLadderEntry entry) {
    if (entry.category == 'officer' && weeks >= 104) {
      final years = weeks / 52;
      final whole = years == years.truncate();
      final yearText = whole
          ? '${years.toInt()} years'
          : years.toStringAsFixed(1);
      return whole ? '$yearText of service' : '$yearText years of service';
    }
    return weeks == 1 ? '1 week of service' : '$weeks weeks of service';
  }

  /// The display path's state (`getNextRank`): the same inputs as a promotion,
  /// no write decision.
  _EvalState _readEvaluationState() {
    final raw = SupabaseService.instance.currentUser?.createdAt;
    return rankEvaluationInputs(
      createdAt: raw == null ? null : DateTime.tryParse(raw),
      restoreSettled: true,
      streakDays: debugDisplayStreakOverride,
    )._state;
  }

  /// The promotion inputs from the local Hive copy (OI-538 Landing 4b-i,
  /// plan R5-A1 / A6-F1), and whether the write must be skipped:
  /// - weeks of service from `profile['onboarding_completed_at']`, else
  ///   [createdAt] (decision 2; [rankServiceDaysOf]);
  /// - the MCPO gap from `progress['last_workout_date']` in whole IST days
  ///   (ruling e; [daysSinceLastWorkoutIst], null passes);
  /// - `skipReason` non-null when [shouldSkipRankWrite] holds:
  ///   `stamp_absent` or `restore_unsettled_no_last_workout`.
  /// [restoreSettled] defaults to `SyncService.restoreSettledForCurrentUser`
  /// (the write path passes nothing, so the guard reads the real marker:
  /// 4b-i B-pass seat B F3); `_readEvaluationState` passes `true` (display).
  /// [now] / [todayIst] default to the seam-aware wall clock (`nowWall()`,
  /// `istTodayStr()`), so the dev year-sim fast-forwards them. [streakDays]
  /// is a streak the caller already walked (the coach snapshot's); null = the
  /// repo's `currentStreak()`.
  RankEvaluationInputs rankEvaluationInputs({
    required DateTime? createdAt,
    bool? restoreSettled,
    DateTime? now,
    String? todayIst,
    int? streakDays,
  }) {
    final repo = WorkoutRepository.instance;
    final users = UserRepository.instance;
    final progress = users.getProgress() ?? {};
    final stamp = users.getProfile()?['onboarding_completed_at'];
    // C-14 (audit-2026-05-11) — rank-gate evaluation is a READ.
    // Must not consume freezes as a side effect of cron / splash
    // / post-workout fire-and-forget evaluation.
    final streak = streakDays ?? repo.currentStreak();
    final totalWorkouts = totalWorkoutsDone();
    final days = rankServiceDaysOf(stamp, createdAt, now ?? nowWall());
    final gap = daysSinceLastWorkoutIst(
        users.getLastWorkoutDateKey(), todayIst ?? istTodayStr());

    // Deployments complete: Hive `progress['deployments_complete']`
    // (the cron reads the cloud copy of the same field).
    final deployments =
        (progress['deployments_complete'] as int?) ?? 0;

    final stampAbsent = rankStampOf(stamp) == null;
    final skip = shouldSkipRankWrite(
      stampAbsent: stampAbsent,
      restoreSettled:
          restoreSettled ?? SyncService.instance.restoreSettledForCurrentUser,
      lastWorkoutAbsent: gap == null,
    );
    return RankEvaluationInputs._(
      _EvalState(
        streakDays: streak,
        totalWorkouts: totalWorkouts,
        weeksSinceSignup: days == null ? 0 : days ~/ 7,
        deploymentsComplete: deployments,
        daysSinceLastWorkout: gap,
        workoutRepo: repo,
        completionRateProvider: debugCompletionRateProvider,
      ),
      !skip
          ? null
          : stampAbsent
              ? 'stamp_absent'
              : 'restore_unsettled_no_last_workout',
      days == null ? null : days ~/ 7,
    );
  }

  /// Highest rung the user has EARNED, evaluated **sequentially** — no skipping.
  ///
  /// 2026-05-31 (diagnose b9f4d2, ADR rank-sequential): ranks cannot be jumped.
  /// Walk the ladder from the bottom and advance only while each successive
  /// rung's gate passes; STOP at the first rung that fails. So the
  /// deployment-gated PO/CPO rungs CANNOT be leap-frogged by an officer-track
  /// completion-rate qualifier — reaching SubLt/Lt requires having passed
  /// PO + CPO first. (Pre-fix this picked the highest INDEPENDENTLY-qualifying
  /// rung via `for r: if _qualifies(r) winner=r`, which allowed skipping locked
  /// rungs.) Mirrors `_shared/rank_engine.ts highestQualified` in lockstep.
  /// Monotonic no-demotion is enforced separately by `shouldPromote` in
  /// `evaluateAndPromote`.
  String _qualifiedRankCode(_EvalState s) {
    String winner = kRankLadder.first.code; // SD2 — ordinal 0, empty gate
    for (var i = 1; i < kRankLadder.length; i++) {
      final r = kRankLadder[i];
      if (_qualifies(r.code, s)) {
        winner = r.code;
      } else {
        break; // sequential: a failed gate blocks every rung above it
      }
    }
    return winner;
  }

  bool _qualifies(String code, _EvalState s) =>
      _unmetGates(code, s, firstOnly: true).isEmpty;

  /// The rank rule itself (OI-538 Landing 4b-ii-a): the gates of [code] that
  /// [s] does not meet, in the rule's order (the rung's weeks, `streak`,
  /// `total_workouts`, the gate's weeks, `deployments`, `gap`, `completion`;
  /// completion LAST, so the lazy Hive scan runs only when everything before
  /// it passed or [firstOnly] is false). `weeks` is listed once, at the first
  /// of its two checks that fails (the two are equal on every real rung). An unknown code is `['unknown_rank']` (never empty, which would
  /// read as qualified). [firstOnly] returns at the first unmet gate (the
  /// promotion walk). [catchCompletion] (the coach view only) lists a
  /// completion read that throws as open; the promotion walk lets it
  /// propagate to `evaluateAndPromote`'s catch, so nothing is written.
  /// [gates] defaults to [kRankGates] (tests pass a synthetic table).
  List<String> _unmetGates(
    String code,
    _EvalState s, {
    bool firstOnly = false,
    bool catchCompletion = false,
    Map<String, RankGate>? gates,
  }) {
    final entry = rankByCode(code);
    if (entry == null) return const ['unknown_rank'];
    final out = <String>[];
    bool add(String g) {
      if (!out.contains(g)) out.add(g);
      return firstOnly;
    }

    if (s.weeksSinceSignup < entry.minWeeks && add('weeks')) return out;
    final gate = (gates ?? kRankGates)[code]!;
    if (gate.streakAtLeast != null &&
        s.streakDays < gate.streakAtLeast! &&
        add('streak')) {
      return out;
    }
    if (gate.totalWorkoutsAtLeast != null &&
        s.totalWorkouts < gate.totalWorkoutsAtLeast! &&
        add('total_workouts')) {
      return out;
    }
    if (gate.minWeeksSinceSignup != null &&
        s.weeksSinceSignup < gate.minWeeksSinceSignup! &&
        add('weeks')) {
      return out;
    }
    if (gate.deploymentsCompleteAtLeast != null &&
        s.deploymentsComplete < gate.deploymentsCompleteAtLeast! &&
        add('deployments')) {
      return out;
    }
    // Ruling (e): whole IST days since the last workout; null passes.
    final gap = s.daysSinceLastWorkout;
    if (gate.maxGapDays != null &&
        gap != null &&
        gap > gate.maxGapDays! &&
        add('gap')) {
      return out;
    }
    if (gate.completionRateMinimum != null) {
      final window = gate.completionRateWindowWeeks ?? 26;
      double rate;
      if (catchCompletion) {
        try {
          rate = s.completionRate(window);
        } catch (e, st) {
          debugPrint('[RankService._unmetGates] completion read: $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'rank_service_next_rank_view_completion'));
          add('completion');
          return out;
        }
      } else {
        rate = s.completionRate(window);
      }
      if (rate < gate.completionRateMinimum!) add('completion');
    }
    return out;
  }

  /// Test-only: [_unmetGates] over explicit inputs (the shared fixture
  /// `rank_unmet_gates_fixture.json`). [completionRateProvider] is counted by
  /// the test; it wins over [completionRateOverride].
  @visibleForTesting
  List<String> testUnmetGates({
    required String code,
    int streak = 0,
    int totalWorkouts = 0,
    int weeksSinceSignup = 0,
    int deploymentsComplete = 0,
    int? daysSinceLastWorkout,
    double? completionRateOverride,
    double Function(int window)? completionRateProvider,
    bool firstOnly = false,
    bool catchCompletion = false,
    Map<String, RankGate>? gates,
  }) {
    final state = _EvalState(
      streakDays: streak,
      totalWorkouts: totalWorkouts,
      weeksSinceSignup: weeksSinceSignup,
      deploymentsComplete: deploymentsComplete,
      daysSinceLastWorkout: daysSinceLastWorkout,
      workoutRepo: WorkoutRepository.instance,
      completionRateOverride: completionRateOverride,
      completionRateProvider: completionRateProvider,
    );
    return _unmetGates(code, state,
        firstOnly: firstOnly, catchCompletion: catchCompletion, gates: gates);
  }

  /// Test-only entry point: builds an `_EvalState` from explicit inputs
  /// (no Hive / Supabase reads) and runs `_qualifies` against the gate
  /// for [code]. `completionRateOverride` short-circuits the
  /// `completionRateOverWindow` scan — pass it for officer-rank tests.
  ///
  /// Returns `true` iff the rank's gate passes.
  @visibleForTesting
  bool testQualify({
    required String code,
    int streak = 0,
    int totalWorkouts = 0,
    int weeksSinceSignup = 0,
    int deploymentsComplete = 0,
    int? daysSinceLastWorkout,
    double? completionRateOverride,
  }) {
    final state = _EvalState(
      streakDays: streak,
      totalWorkouts: totalWorkouts,
      weeksSinceSignup: weeksSinceSignup,
      deploymentsComplete: deploymentsComplete,
      daysSinceLastWorkout: daysSinceLastWorkout,
      workoutRepo: WorkoutRepository.instance,
      completionRateOverride: completionRateOverride,
    );
    return _qualifies(code, state);
  }

  /// Test-only: runs the SEQUENTIAL (no-skip) `_qualifiedRankCode` walk against
  /// an explicit `_EvalState`. Lets `rank_sequential_no_skip_test.dart` exercise
  /// the contiguous-walk contract (deployment-gated PO/CPO cannot be skipped)
  /// without a live Supabase round-trip.
  @visibleForTesting
  String testQualifiedRankCode({
    int streak = 0,
    int totalWorkouts = 0,
    int weeksSinceSignup = 0,
    int deploymentsComplete = 0,
    int? daysSinceLastWorkout,
    double? completionRateOverride,
    double Function(int window)? completionRateProvider,
  }) {
    final state = _EvalState(
      streakDays: streak,
      totalWorkouts: totalWorkouts,
      weeksSinceSignup: weeksSinceSignup,
      deploymentsComplete: deploymentsComplete,
      daysSinceLastWorkout: daysSinceLastWorkout,
      workoutRepo: WorkoutRepository.instance,
      completionRateOverride: completionRateOverride,
      completionRateProvider: completionRateProvider,
    );
    return _qualifiedRankCode(state);
  }
}

/// The next rank as the coach snapshot shows it ([RankService.nextRankView]).
sealed class NextRankView {
  const NextRankView();
}

/// No next rank (the top rank). The snapshot sends `null` for both rank keys.
final class NextRankTop extends NextRankView {
  const NextRankTop();
}

/// A read threw: the snapshot says `inputs_not_ready` / `read_failed`, never
/// "top rank".
final class NextRankFailed extends NextRankView {
  const NextRankFailed();
}

/// The next rank and the numbers the coach may quote.
final class NextRankReady extends NextRankView {
  final RankLadderEntry entry;

  /// The chip's own number ([nextRankEta]); null when weeks and streak are met.
  final int? daysUntilEligible;
  final bool daysCapped;

  /// The rule's open gates other than weeks and streak, in its order.
  final List<String> otherGatesOpen;

  /// Weeks of service shown to the coach; null when neither the stamp nor the
  /// account's `createdAt` is readable ("weeks unknown").
  final int? weeks;

  /// The weeks the rule and the chip use (0 when unknown).
  final int walkWeeks;
  final int streak;
  final int totalWorkouts;
  final int deployments;
  final String? bindingConstraint;

  /// The app's promotion write guard holds (`shouldSkipRankWrite`).
  final bool inputsNotReady;
  final String? inputsNotReadyReason;

  const NextRankReady({
    required this.entry,
    required this.daysUntilEligible,
    required this.daysCapped,
    required this.otherGatesOpen,
    required this.weeks,
    required this.walkWeeks,
    required this.streak,
    required this.totalWorkouts,
    required this.deployments,
    required this.bindingConstraint,
    required this.inputsNotReady,
    required this.inputsNotReadyReason,
  });
}

/// What [RankService.rankEvaluationInputs] built: the gate inputs and, when the
/// promotion WRITE must be skipped, why (`stamp_absent`,
/// `restore_unsettled_no_last_workout`); null = the write may run.
class RankEvaluationInputs {
  final _EvalState _state;
  final String? skipReason;

  /// Weeks of service for display; null when neither the onboarding stamp nor
  /// `createdAt` is readable (the walk uses 0 then).
  final int? viewWeeks;

  const RankEvaluationInputs._(this._state, this.skipReason, this.viewWeeks);

  int get weeksSinceSignup => _state.weeksSinceSignup;
  int? get daysSinceLastWorkout => _state.daysSinceLastWorkout;
  int get streakDays => _state.streakDays;
  int get deploymentsComplete => _state.deploymentsComplete;
}

class _EvalState {
  final int streakDays;
  final int totalWorkouts;
  final int weeksSinceSignup;
  final int deploymentsComplete;
  final int? daysSinceLastWorkout;
  final WorkoutRepository workoutRepo;
  final double? completionRateOverride;
  final double Function(int window)? completionRateProvider;

  const _EvalState({
    required this.streakDays,
    required this.totalWorkouts,
    required this.weeksSinceSignup,
    required this.deploymentsComplete,
    required this.daysSinceLastWorkout,
    required this.workoutRepo,
    this.completionRateOverride,
    this.completionRateProvider,
  });

  /// Lazy completion-rate accessor; only invoked when a gate sets
  /// `completionRateMinimum`. Test code can supply a counting
  /// `completionRateProvider` (wins) or `completionRateOverride` to skip the
  /// Hive scan.
  double completionRate(int windowWeeks) {
    final provider = completionRateProvider;
    if (provider != null) return provider(windowWeeks);
    final override = completionRateOverride;
    if (override != null) return override;
    return workoutRepo.completionRateOverWindow(windowWeeks);
  }
}
