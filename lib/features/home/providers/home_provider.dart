import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/legacy_goal_healer.dart';
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart'
    show StreakProgressService;
// OI-38 (2026-05-17) — streak_progress_service + ist_date imports
// dropped. _refillIfNewWeek() moved to StreakProgressService.refillIfNewWeek()
// and is now invoked from DayRolloverObserver / splash, not from
// StreakFreezeNotifier.build().
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/name_format.dart' show nameInitial;
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart';
import 'package:icanbefitter/core/services/badge_service.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_surface_invalidation.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_target_refresh.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/training_hour.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/features/home/services/rest_day_line.dart';
import 'package:icanbefitter/core/utils/today_steps.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/core/utils/streak_freezes.dart';
export 'package:icanbefitter/core/utils/calendar_day_status.dart';
export 'package:icanbefitter/core/utils/weight_entries.dart' show WeightEntryData;

// ── Calendar Day Data ───────────────────────────────────────────

// CalendarDayStatus and the strip's one day rule live in
// core/utils/calendar_day_status.dart (OI-538 Landing 3a), re-exported above.

/// Data for one day in the 7-day calendar strip.
class CalendarDayData {
  final DateTime date;
  final String dayName; // M, T, W, T, F, S, S
  final CalendarDayStatus status;
  final bool isToday;
  final bool isSwapped;
  final String? workoutName;

  const CalendarDayData({
    required this.date,
    required this.dayName,
    required this.status,
    required this.isToday,
    this.isSwapped = false,
    this.workoutName,
  });
}

/// Provider that exposes the 7-day calendar strip data.
///
/// Queries Hive workoutBox via [WorkoutScheduleService] for the current
/// week (Mon-Sun) and returns a [CalendarDayData] per day with the
/// correct status: planned, completed, rest, missed, or none.
class CalendarWeekNotifier extends Notifier<List<CalendarDayData>> {
  static const _dayLabels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  List<CalendarDayData> build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return const <CalendarDayData>[];
    ref.watch(phaseBuildRunningProvider); // OI-646: as todayWorkoutProvider
    // A7 / B5 D9-D10 — canonical provider path.
    final service = ref.read(workoutScheduleServiceProvider);

    // OI-538 Landings 3a / 3b: the ONE week (days, rows and the strip rule),
    // shared with the coach snapshot's `this_week_workouts`.
    final week = stripWeek(service.getScheduleForDate, nowWall());
    return [
      for (int i = 0; i < week.length; i++)
        CalendarDayData(
          date: week[i].date,
          dayName: _dayLabels[i],
          status: week[i].status,
          isToday: week[i].isToday,
          isSwapped: week[i].row?['is_swapped'] as bool? ?? false,
          workoutName: week[i].row?['workout_name'] as String?,
        ),
    ];
  }

  /// Force refresh when workout status changes (e.g. after completing a workout).
  void refresh() {
    ref.invalidateSelf();
  }
}

final calendarWeekProvider =
    NotifierProvider<CalendarWeekNotifier, List<CalendarDayData>>(
        CalendarWeekNotifier.new);

// ── User Greeting ────────────────────────────────────────────────

class UserGreetingNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // b3c9d4 — derive from the ONE Hive read (userProfileProvider)
    // instead of a second independent one. Two providers reading the
    // same key could hold different answers; Home rendered the name
    // while Profile rendered 'User' for a whole session.
    final profile = ref.watch(userProfileProvider);
    final name = profile['full_name'] as String? ?? 'there';
    final firstName = name.split(' ').first;
    final hour = DateTime.now().hour;

    String greeting;
    if (hour < 12) {
      greeting = 'Good morning';
    } else if (hour < 17) {
      greeting = 'Good afternoon';
    } else {
      greeting = 'Good evening';
    }

    return '$greeting, $firstName';
  }
}

final userGreetingProvider =
    NotifierProvider<UserGreetingNotifier, String>(UserGreetingNotifier.new);

// ── Time of Day (mono caps, no name) ─────────────────────────────
//
// Test #10 obs 1 — header redesign decouples greeting from name. The
// new layout stacks `GOOD EVENING,` (mono caps eyebrow) above
// `AVYAANSH 👋` (Fraunces display) inside the avatar height. Existing
// userGreetingProvider stays intact for any other consumers; this is
// additive.
class UserTimeOfDayNotifier extends Notifier<String> {
  @override
  String build() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'GOOD MORNING';
    if (hour < 17) return 'GOOD AFTERNOON';
    return 'GOOD EVENING';
  }
}

final userTimeOfDayProvider =
    NotifierProvider<UserTimeOfDayNotifier, String>(UserTimeOfDayNotifier.new);

// ── User First Name ──────────────────────────────────────────────

class UserFirstNameNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // b3c9d4 — derived, not an independent Hive read. See above.
    final profile = ref.watch(userProfileProvider);
    final rawName = profile['full_name'] as String?;
    // APK Test #12.8 — probe for the founder's "Profile name USER"
    // observation. Fires when the canonical home-greeting reader sees
    // a null/empty/placeholder full_name despite an authenticated
    // session existing. Surfaces sites where Hive profile didn't
    // populate from cloud restore (or wasn't synced from onboarding).
    if (rawName == null || rawName.trim().isEmpty || rawName == 'User') {
      unawaited(ErrorTelemetry.logEvent(
        'profile_full_name_empty_at_read',
        // hasProfile reads profile.isNotEmpty because userProfileProvider maps
        // an absent map to {} where getProfile() returned null. Equivalent to
        // the old `!= null` ONLY because every writer stamps updated_at
        // (profile_write_service.dart), so a present-but-empty map cannot
        // occur. If that invariant ever changes, this probe's meaning changes
        // with it (B-pass finding 6).
        message: 'reader=user_first_name '
            'rawName=${rawName ?? "<null>"} '
            'hasProfile=${profile.isNotEmpty}',
      ));
    }
    final name = rawName ?? 'User';
    return name.split(' ').first.toUpperCase();
  }
}

final userFirstNameProvider =
    NotifierProvider<UserFirstNameNotifier, String>(UserFirstNameNotifier.new);

// ── User Initial ─────────────────────────────────────────────────

class UserInitialNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // b3c9d4 — derived, not an independent Hive read. See above.
    final profile = ref.watch(userProfileProvider);
    final name = profile['full_name'] as String? ?? 'U';
    return nameInitial(name);
  }
}

final userInitialProvider =
    NotifierProvider<UserInitialNotifier, String>(UserInitialNotifier.new);

// ── Streak ───────────────────────────────────────────────────────

/// Bridges `SyncService.restoreCompletedTick` (a [ValueNotifier] bumped LAST
/// after a background restore and its heals, `day_rollover_service.dart:181`)
/// into Riverpod, so a provider that WATCHES this one is rebuilt by every
/// completed restore whichever tab is mounted.
///
/// Why (diagnose freeze-refill-sync, class 9c8958): the post-restore weekly
/// refill (`heal_after_restore.dart:52`) writes Hive but invalidated no
/// provider. Only HOME's `invalidateOnRetry` invalidated the streak chip
/// providers, so a session that opened on Train (the web app's `/#/train`
/// deep link, Home never built) kept the pre-refill `0/3` until a restart.
/// The chip is read by Home, Train and Nutrition; fixing it at the source
/// covers all three and any future reader.
final restoreCompletedTickProvider = Provider<int>((ref) {
  // Widget/unit tests read the chip providers without SyncService
  // (hive_tab_scaffold.dart:158 guards the same way): degrade to "no ticks".
  final ValueNotifier<int> tick;
  try {
    tick = SyncService.instance.restoreCompletedTick;
  } catch (_) {
    return 0;
  }
  void onTick() => ref.invalidateSelf();
  tick.addListener(onTick);
  ref.onDispose(() => tick.removeListener(onTick));
  return tick.value;
});

/// The same bridge for `SyncService.restoreGaveUpTick`: a full restore broke
/// off (no network, say), so no [restoreCompletedTickProvider] follows (OI-744).
final restoreGaveUpTickProvider = Provider<int>((ref) {
  final ValueNotifier<int> tick;
  try {
    tick = SyncService.instance.restoreGaveUpTick;
  } catch (_) {
    return 0;
  }
  void onTick() => ref.invalidateSelf();
  tick.addListener(onTick);
  ref.onDispose(() => tick.removeListener(onTick));
  return tick.value;
});

/// OI-674: bumped when the cached freeze keys were replaced by a server answer
/// (`StreakSettle`) or a server-mode restore. The streak count and the freeze
/// chip follow it.
final freezeCacheTickProvider = Provider<int>((ref) {
  final ValueNotifier<int> tick;
  try {
    tick = StreakProgressService.instance.freezeCacheTick;
  } catch (_) {
    return 0;
  }
  void onTick() => ref.invalidateSelf();
  tick.addListener(onTick);
  ref.onDispose(() => tick.removeListener(onTick));
  return tick.value;
});

class StreakNotifier extends Notifier<int> {
  @override
  int build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return 0;
    ref.watch(restoreCompletedTickProvider); // freeze-refill-sync: restore tick
    ref.watch(freezeCacheTickProvider); // OI-674: a server answer landed
    // APK Test #12.7 — single source of truth for streak count.
    // Previously read cached `current_streak_days` from `user_progress`,
    // which was only refreshed inside `completeWorkout`. The rank-chip
    // bottom sheet (`rank_service_record_sheet`) and rank evaluator
    // (`RankService`) both call `WorkoutRepository.calculateCurrentStreak()`
    // directly — a live walk-back through `schedule_<date>` keys. The two
    // surfaces drifted (home showed 0, rank chip showed 5) whenever the
    // cached field was stale (cold start without a fresh
    // `completeWorkout`, restore-from-cloud not yet finished, etc.).
    //
    // Calling the canonical helper here aligns home with rank-chip and
    // makes the displayed value match the user's mental model
    // (consecutive completed-or-rest days walking back from today).
    //
    // C-14 (audit-2026-05-11) — pure READ. streakProvider rebuilds
    // freely (provider invalidations, hot reload, dev tools). The
    // pre-CQRS-split `calculateCurrentStreak` silently consumed
    // freezes on each render — three displays in 10s could burn
    // three freezes for the same missed day.
    return WorkoutRepository.instance.currentStreak();
  }
}

final streakProvider =
    NotifierProvider<StreakNotifier, int>(StreakNotifier.new);

// ── Streak Freeze ────────────────────────────────────────────────

class StreakFreezeNotifier extends Notifier<int> {
  @override
  int build() {
    // OI-38 (audit-2026-05-17 Hermes C3) — build is now READ-ONLY.
    // Pre-fix `_refillIfNewWeek()` fired inside build, a Riverpod
    // write-on-read anti-pattern. Refill orchestration moved to
    // `StreakProgressService.refillIfNewWeek()` and invoked from
    // `DayRolloverObserver._doRolloverWithRef` (every rollover; idempotent
    // for non-Monday calls) + splash post-restore (first launch).
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return 0;
    ref.watch(restoreCompletedTickProvider); // freeze-refill-sync: restore tick
    final progress = UserRepository.instance.getProgress();
    // Bug f8c1a5 (APK Test #16.2) — clamp on read defends against
    // corrupted Hive state (cloud-restored unclamped value from a legacy
    // path, or any future write that bypasses StreakProgressService).
    // Without this clamp a stored 8 with PRO cap=3 rendered "8/3" on
    // the streak badge until the next Monday refill — which itself was
    // gated out by the idempotency check when streak_freezes_last_refill
    // was already set. The one-shot StreakFreezeClampMigrator normalises
    // Hive at next launch; this read-side clamp makes the current
    // session's UX correct immediately. Pinned by
    // test/contracts/streak_freeze_value_clamped_on_read_test.dart.
    // A7 / B5 D9-D10 — migrated from SubscriptionService.instance to the
    // canonical provider so cross-account swaps trigger a reset via
    // ref.listen(authUserIdTokenProvider, …) inside subscriptionServiceProvider.
    // Phase 2 (discipline-overhaul, 2026-06-18) — upgraded to
    // ref.watch(subscriptionInfoProvider).isPro so a mid-session PRO grant
    // (onStateChanged → invalidate subscriptionInfoProvider) immediately
    // rebuilds this notifier and flips the cap 1→3 without requiring
    // an auth change or app relaunch. Pattern from profile_provider.dart:308.
    // OI-538 Landing 3b (N2): the ONE freeze rule (stored ?? 1, clamped to
    // the tier's cap), shared with the Profile record and the coach snapshot.
    final shown = shownStreakFreezes(progress,
        isPro: ref.watch(subscriptionInfoProvider).isPro);
    // OI-674: rebuild when a server answer replaced the cached freeze keys.
    // (Watched down here: `streak_freeze_value_clamped_on_read_test.dart` pins
    // the rule call inside a fixed source window from the class start.)
    ref.watch(freezeCacheTickProvider);
    return shown;
  }
}

final streakFreezeProvider =
    NotifierProvider<StreakFreezeNotifier, int>(StreakFreezeNotifier.new);

/// Max streak freezes the user is entitled to: 1 for free, 3 for PRO.
/// Read by [StreakBadge] (and [WardStatusStrip] passthrough) to render
/// the `available/max` ladder format. APK Test #14 / Bug D.3.
final streakFreezeMaxProvider = Provider<int>((ref) {
  ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // A7 / B5 D9-D10 — see comment in StreakFreezeNotifier above.
  // Phase 2 (discipline-overhaul, 2026-06-18) — upgraded to
  // ref.watch(subscriptionInfoProvider).isPro so a mid-session PRO grant
  // flips the denominator 1→3 immediately (no relaunch). Pattern from
  // profile_provider.dart:308 (H-1 audit-2026-05-11). Behavioral test:
  // test/contracts/reactive_subscription_three_sites_test.dart H-3.
  return streakFreezeCap(isPro: ref.watch(subscriptionInfoProvider).isPro);
});

// ── Streak Warning Eligibility (Bug #12) ─────────────────────────

/// Bug #12 — Derived inputs for the smart streak warning banner.
///
/// The old logic fired on Sat/Sun mornings regardless of context, which is
/// useless for users with mid-week schedules and annoying for early-morning
/// trainers. This provider replaces it with personalised, time-aware logic:
///
/// 1. **Usual training hour** — the median IST hour of the last 10
///    completed workouts (more robust than a mean against outlier
///    sessions); 19:00 IST for a user with under 3 logs.
/// 2. **isWorkoutDayToday** — today's schedule must be a workout entry
///    (not rest, not none).
/// 3. **isTodayCompleted** — today's workout must NOT already be done.
///
/// The show/hide decision is the one rule `streakWarningDue`
/// (`features/train/services/training_hour.dart`): from 3 hours after the
/// usual hour, never before 18:00, never after 23:00, on the IST clock.
class StreakWarningEligibility {
  /// True when ALL guards pass: workout day, not yet completed, time of
  /// day past the user's personalised threshold.
  final bool shouldShow;
  /// Computed median completion hour with cold-start fallback (19:00).
  /// Useful for diagnostics — and for tests that want to assert the math.
  final int medianWorkoutHour;
  /// Whether today is a workout day per Hive schedule.
  final bool isWorkoutDayToday;
  /// Whether today's workout is already marked completed.
  final bool isTodayCompleted;

  const StreakWarningEligibility({
    required this.shouldShow,
    required this.medianWorkoutHour,
    required this.isWorkoutDayToday,
    required this.isTodayCompleted,
  });
}

class StreakWarningEligibilityNotifier
    extends Notifier<StreakWarningEligibility> {
  @override
  StreakWarningEligibility build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') {
      return const StreakWarningEligibility(
        shouldShow: false,
        medianWorkoutHour: kStreakWarningDefaultHour,
        isWorkoutDayToday: false,
        isTodayCompleted: false,
      );
    }
    final streakDays = ref.watch(streakProvider);
    final todaySchedule = ref.watch(todayWorkoutProvider);

    // 1. Is today a workout day? Read from today's schedule entry.
    //    `workout` and `custom_template` are both real workout days.
    //    `rest` and missing entries are not.
    final type = todaySchedule?['type'] as String? ?? 'none';
    final status = todaySchedule?['status'] as String? ?? 'none';
    final isWorkoutDayToday = !PlanEngineFlags.isRestDayConsideringLogged(type);

    // 2. Has today's workout already been completed?
    final isTodayCompleted = status == 'completed';

    // 3. The usual training hour: the median IST hour of the newest
    //    completions, null under 3 of them (the warning then assumes 19).
    final usualHour = usualTrainingHour(WorkoutRepository.instance
        .getRecentWorkoutCompletionHours(limit: kUsualHourSessions));

    // The one rule (`training_hour.dart`), on the IST clock: the usual hour
    // is an IST hour, so the hour it is compared with must be one too.
    final show = streakWarningDue(
      streakDays: streakDays,
      isWorkoutDayToday: isWorkoutDayToday,
      isTodayCompleted: isTodayCompleted,
      usualHour: usualHour,
      currentHour: istHourNow(),
    );

    return StreakWarningEligibility(
      shouldShow: show,
      medianWorkoutHour: usualHour ?? kStreakWarningDefaultHour,
      isWorkoutDayToday: isWorkoutDayToday,
      isTodayCompleted: isTodayCompleted,
    );
  }
}

final streakWarningEligibilityProvider = NotifierProvider<
    StreakWarningEligibilityNotifier,
    StreakWarningEligibility>(StreakWarningEligibilityNotifier.new);

// ── Subscription expiry banner (diagnose 2026-06-06) ──────────────

/// configBox kill-switch (§4.6) — set true to disable the expiry banner.
const String _expiryBannerKillSwitchKey = 'disable_expiry_banner';

/// Once-per-day dismiss key (per-user, IST date). When it equals today's IST
/// date the banner stays hidden until the next day.
const String _expiryBannerDismissedKey = 'expiry_banner_dismissed_date';

/// Home PRO-expiry banner state. `show` gates rendering; `severity` picks amber
/// (expiringSoon) vs red (lapsed); `daysLeft` fills the copy.
class ExpiryBannerState {
  final bool show;
  final ExpiryBannerSeverity severity;
  final int daysLeft;
  const ExpiryBannerState({
    this.show = false,
    this.severity = ExpiryBannerSeverity.none,
    this.daysLeft = 0,
  });
}

/// Decides whether the Home subscription-expiry banner shows, reusing the pure
/// [SubscriptionService.expiryBannerSeverity] decision so the rule stays
/// testable. Honors a per-user once-per-day dismiss + a configBox kill-switch.
class SubscriptionExpiryBannerNotifier extends Notifier<ExpiryBannerState> {
  @override
  ExpiryBannerState build() {
    ref.watch(authUserIdTokenProvider); // rebuild on auth change
    ref.watch(subscriptionInfoProvider); // rebuild on PRO state change

    if (HiveService.instance.configBox.get(_expiryBannerKillSwitchKey) ==
        true) {
      return const ExpiryBannerState();
    }

    // ADR-0022: a binary that sells nothing has nothing to renew from.
    if (!showsUpgradeAffordance()) return const ExpiryBannerState();

    final sub = SubscriptionService.instance;
    final isProNow = sub.proStateSnapshot(); // OI-44 U6: PURE — build method
    final daysLeft = sub.daysUntilExpiry();
    final severity = SubscriptionService.expiryBannerSeverity(
      isPro: isProNow,
      daysUntilExpiry: daysLeft,
      isLapsed: !isProNow && sub.proLapsedAt != null,
      renewsAutomatically: sub.proAutoRenews,
    );
    if (severity == ExpiryBannerSeverity.none) {
      return const ExpiryBannerState();
    }

    // Once-per-day dismiss: hidden if dismissed today (IST).
    final dismissed = MigratedKey.read<dynamic>(_expiryBannerDismissedKey);
    final hiddenToday = dismissed != null &&
        dismissed.toString() == istDateStr(DateTime.now());

    // Suppress during an in-flight renewal so a user mid-payment doesn't see a
    // red "expired" flash before the webhook lands (review P2 2026-06-06).
    final show = !hiddenToday && !sub.isPaymentInFlight;

    return ExpiryBannerState(
      show: show,
      severity: severity,
      daysLeft: daysLeft,
    );
  }

  /// Hide the banner for the rest of today (IST). It re-appears tomorrow until
  /// the user renews (which clears the lapsed marker + restores PRO).
  Future<void> dismissForToday() async {
    await MigratedKey.write(
        _expiryBannerDismissedKey, istDateStr(DateTime.now()));
    ref.invalidateSelf();
  }
}

final subscriptionExpiryBannerProvider = NotifierProvider<
    SubscriptionExpiryBannerNotifier,
    ExpiryBannerState>(SubscriptionExpiryBannerNotifier.new);

// ── Today's Workout ──────────────────────────────────────────────

class TodayWorkoutNotifier extends Notifier<Map<String, dynamic>?> {
  /// Every refresh reaches what follows this row, also when today has none before and after: a change of a coming day
  /// changes the next session (OI-769).
  @override
  bool updateShouldNotify(
          Map<String, dynamic>? previous, Map<String, dynamic>? next) =>
      true;

  @override
  Map<String, dynamic>? build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return null;
    // OI-646: re-read when a phase build starts and when it ends, whichever
    // caller ran it (the splash pass and the card tap bump no restore tick).
    ref.watch(phaseBuildRunningProvider);
    // Read today's schedule from WorkoutScheduleService (single source of truth)
    // A7 / B5 D9-D10 — canonical provider path.
    return ref
        .read(workoutScheduleServiceProvider)
        .getScheduleForDate(DateTime.now());
  }
}

final todayWorkoutProvider =
    NotifierProvider<TodayWorkoutNotifier, Map<String, dynamic>?>(
        TodayWorkoutNotifier.new);

// ── Nutrition Summary ────────────────────────────────────────────

class NutritionSummaryData {
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double calorieTarget;
  final double proteinTarget;
  final double carbTarget;
  final double fatTarget;

  const NutritionSummaryData({
    this.calories = 0,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.calorieTarget = 2000,
    this.proteinTarget = 120,
    this.carbTarget = 250,
    this.fatTarget = 65,
  });
}

class NutritionSummaryNotifier extends Notifier<NutritionSummaryData> {
  @override
  NutritionSummaryData build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return const NutritionSummaryData();
    // F7 · Single source of truth — Home + Nutrition screens sum
    // identically via NutritionRepository.dailyMacros.
    final today = DateTime.now();
    final macros = NutritionRepository.instance.dailyMacros(today);

    // ONE resolver with the Nutrition tab (diagnose c2a4e8): stored pack, else
    // the recompute from the profile's inputs, else the shared last resort;
    // then the diet strategy (docs/plans/diet-strategy.md §3.3). The PRO and
    // restore-tick watches exist ONLY with the flag on, so a flag-off build
    // keeps this provider's dependency set.
    final profile = UserRepository.instance.getProfile();
    var strategyEnabled = false;
    var pro = false;
    if (DietStrategyFlags.enabled) {
      strategyEnabled = true;
      pro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
      ref.watch(restoreCompletedTickProvider);
    }
    final targets = resolveNutritionTargets(profile,
        strategyEnabled: strategyEnabled, pro: pro);
    final calorieTarget = targets.calories;
    final proteinTarget = targets.protein;
    final carbTarget = targets.carbs;
    final fatTarget = targets.fat;

    return NutritionSummaryData(
      calories: (macros['calories'] as num?)?.toDouble() ?? 0.0,
      protein: (macros['protein'] as num?)?.toDouble() ?? 0.0,
      carbs: (macros['carbs'] as num?)?.toDouble() ?? 0.0,
      fat: (macros['fat'] as num?)?.toDouble() ?? 0.0,
      calorieTarget: calorieTarget,
      proteinTarget: proteinTarget,
      carbTarget: carbTarget,
      fatTarget: fatTarget,
    );
  }
}

final nutritionSummaryProvider =
    NotifierProvider<NutritionSummaryNotifier, NutritionSummaryData>(
        NutritionSummaryNotifier.new);

// ── Weight History ───────────────────────────────────────────────

/// Returns ALL weight entries sorted by date (the widget handles filtering).
class WeightHistoryNotifier extends Notifier<List<WeightEntryData>> {
  @override
  List<WeightEntryData> build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return <WeightEntryData>[];
    // OI-538 Landing 3b: the ONE weigh-in list (filter and a defined order
    // for a same-day pair), shared with the weight sheet and the coach.
    return weightEntriesOf(HiveService.instance.healthBox.toMap());
  }
}

final weightHistoryProvider =
    NotifierProvider<WeightHistoryNotifier, List<WeightEntryData>>(
        WeightHistoryNotifier.new);

// ── Latest AI Coach Insight ──────────────────────────────────────

/// The next session after today, for a rest day. It follows today's row, which every writer of the schedule refreshes.
final nextSessionProvider = Provider<NextSession?>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;
  ref.watch(todayWorkoutProvider);
  return ref.read(workoutScheduleReadServiceProvider).nextPlannedSession();
});

class AiInsightNotifier extends Notifier<String?> {
  @override
  String? build() {
    // a2d9f4: '<anon>' = no session to read.
    if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;

    // Computed from LOCAL schedule data (source of truth).
    // Diagnose c7e3a9 (recurrence of b3c9d4) — WATCH today's row instead of
    // reading it: a ref.read here refreshed only when a writer ALSO
    // remembered to invalidate aiInsightProvider, and the day-swap batch and
    // ~15 other writers did not. Every writer already refreshes the Today
    // card via todayWorkoutProvider, so the insight now follows it.
    //
    // OI-502 (founder decision 2026-11-13): the "💡" coach tip that used to be
    // appended here (the last sentence of today's latest coach reply) is
    // removed. Measured over every reply of the 60 days before: it never
    // produced a tip, only follow-up questions, error lines and sign-offs.
    // OI-646: while a phase build runs today's row is not to be believed.
    if (ref.watch(phaseBuildRunningProvider)) {
      return 'Your next phase is being prepared.';
    }
    return _computeScheduleInsight(
        ref.watch(todayWorkoutProvider), ref.watch(nextSessionProvider));
  }

  /// Build insight from today's schedule row (as read by todayWorkoutProvider,
  /// the A7 / B5 D9-D10 canonical provider path).
  String _computeScheduleInsight(
      Map<String, dynamic>? schedule, NextSession? next) {
    if (schedule != null) {
      final type = schedule['type'] as String? ?? 'rest';
      final status = schedule['status'] as String? ?? 'planned';
      final name = schedule['workout_name'] as String? ?? 'Workout';
      final exercises = schedule['exercises'] as List? ?? [];
      if (status == 'completed') {
        return '$name completed today — ${countLabel(exercises.length, 'exercise')}. Great work 💪';
      } else if (!PlanEngineFlags.isRestDayConsideringLogged(type)) {
        return '$name is scheduled for today — ${countLabel(exercises.length, 'exercise')}. Ready when you are!';
      }
    }
    return restDayLine(
      today: istMidnight(nowWall()),
      hasTrained: WorkoutReadService.instance.completedWorkoutDayCount() > 0,
      planned: schedule?['type'] == 'rest',
      next: next,
    );
  }
}

final aiInsightProvider =
    NotifierProvider<AiInsightNotifier, String?>(AiInsightNotifier.new);

// ── Recent Food Logs ─────────────────────────────────────────────

class RecentFoodLogEntry {
  final String name;
  final double protein;
  final double carbs;
  final double fat;
  final double calories;

  const RecentFoodLogEntry({
    required this.name,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.calories,
  });
}

class RecentFoodLogsNotifier extends Notifier<List<RecentFoodLogEntry>> {
  @override
  List<RecentFoodLogEntry> build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return <RecentFoodLogEntry>[];
    final hive = HiveService.instance;
    final nutritionBox = hive.nutritionBox;
    final today = DateTime.now();
    // Obs 2 (2026-06-05): match the writer's IST date key (was local
    // year/month/day — drifts vs `istDateStr(date)` between IST 00:00–05:30).
    final todayStr = istDateStr(today);

    final logs = <RecentFoodLogEntry>[];
    for (final raw in nutritionBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      // Hermes L37: exclude saved-meal templates (defensive — they currently
      // carry no `date` so they're already filtered, but guard explicitly so a
      // future writer that stamps `date` on a template can't leak into recents).
      if (log['is_saved_meal'] == true) continue;
      if (log['date'] == todayStr) {
        // Obs 2: use the SHARED derivation (items[].name → meal_type). The home
        // reader previously read top-level `food_name`/`meal_name`/`name` that
        // the writer never writes → every row showed "Unknown".
        final name = NutritionReadService.deriveMealDisplayName(log);
        if (name == NutritionReadService.kFallbackMealName) {
          // ignore: discarded_futures
          ErrorTelemetry.logEvent('food_log_unknown_name',
              message: 'source=home_recent_logs date=$todayStr');
        }
        logs.add(RecentFoodLogEntry(
          name: name,
          protein: (log['total_protein'] as num?)?.toDouble() ?? 0,
          carbs: (log['total_carbs'] as num?)?.toDouble() ?? 0,
          fat: (log['total_fat'] as num?)?.toDouble() ?? 0,
          calories: (log['total_calories'] as num?)?.toDouble() ?? 0,
        ));
      }
    }

    return logs;
  }
}

final recentFoodLogsProvider =
    NotifierProvider<RecentFoodLogsNotifier, List<RecentFoodLogEntry>>(
        RecentFoodLogsNotifier.new);

// ── Daily Quote ────────────────────────────────────────────────────

class DailyQuoteData {
  final String quote;
  final String author;

  const DailyQuoteData({required this.quote, required this.author});
}

class DailyQuoteNotifier extends Notifier<DailyQuoteData> {
  static const _defaultQuotes = [
    DailyQuoteData(
      quote: 'The only bad workout is the one that didn\'t happen.',
      author: 'Unknown',
    ),
    DailyQuoteData(
      quote: 'Take care of your body. It\'s the only place you have to live.',
      author: 'Jim Rohn',
    ),
    DailyQuoteData(
      quote: 'Strength does not come from the body. It comes from the will.',
      author: 'Gandhi',
    ),
    DailyQuoteData(
      quote: 'The pain you feel today will be the strength you feel tomorrow.',
      author: 'Arnold Schwarzenegger',
    ),
    DailyQuoteData(
      quote: 'Fitness is not about being better than someone else. It\'s about being better than you used to be.',
      author: 'Khloe Kardashian',
    ),
    DailyQuoteData(
      quote: 'Your body can stand almost anything. It\'s your mind that you have to convince.',
      author: 'Andrew Murphy',
    ),
    DailyQuoteData(
      quote: 'Success isn\'t always about greatness. It\'s about consistency.',
      author: 'Dwayne Johnson',
    ),
  ];

  @override
  DailyQuoteData build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // Use day of year as index to rotate quotes daily.
    final dayOfYear = DateTime.now().difference(
      DateTime(DateTime.now().year, 1, 1),
    ).inDays;
    final index = dayOfYear % _defaultQuotes.length;
    return _defaultQuotes[index];
  }
}

final dailyQuoteProvider =
    NotifierProvider<DailyQuoteNotifier, DailyQuoteData>(
        DailyQuoteNotifier.new);

// ── Today's Steps ─────────────────────────────────────────────────

class TodayStepsNotifier extends Notifier<int> {
  @override
  int build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return 0;
    // OI-538 Landing 3b: the ONE steps rule, shared with the coach snapshot.
    return todayStepsOf(HiveService.instance.healthBox.values, istTodayStr());
  }
}

final todayStepsProvider =
    NotifierProvider<TodayStepsNotifier, int>(TodayStepsNotifier.new);

// ── Weight Log ────────────────────────────────────────────────────

class WeightLogNotifier extends Notifier<void> {
  @override
  void build() {}

  /// Test seam (goal-change-targets B2): awaited after the health write and before the profile
  /// patch, so a test can change the Hive owner where a real account switch would land.
  @visibleForTesting
  static Future<void> Function()? debugBeforeProfileWrite;

  /// Test seam (goal-change-targets B-pass): counts the snapshot push that follows a recompute.
  @visibleForTesting
  static void Function()? debugOnPushSnapshot;

  // The health write's own snapshot push ran before the profile patch, so the server snapshot
  // would keep the old calories.
  void _pushSnapshotAfterRecompute() {
    debugOnPushSnapshot?.call();
    unawaited(SyncService.instance.pushSnapshot());
  }

  Future<WeightLogResult> logWeight(double weightKg) async {
    // audit-2026-05-16 task E.7 — routes through HealthWriteService so
    // the `weight_<istDate>` key is IST-anchored and the syncWeightNow
    // + pushSnapshot fan-out lives in a single canonical place. The
    // companion profile mutation stays here (the service is scoped to
    // healthBox writes).
    //
    // Bug w7r4c3 (APK Test #16.2) — must be Future + awaitable.
    // HealthWriteService.logWeight does `await _acquireLock` BEFORE
    // `box.put`, so the Hive write is strictly async. If the caller
    // (WeightLogSheet._save / ConversationalLogHandler._logWeight)
    // fires `ref.invalidate(weightHistoryProvider)` synchronously after
    // this method returns, the provider rebuilds reading stale Hive
    // BEFORE the put microtask runs and the entries-count footer shows
    // a stale value. The await below collapses the race.
    final owner = HiveUserSession.currentOwnerFullId;
    final health = await HealthWriteService.instance.logWeight(
      date: DateTime.now(),
      weightKg: weightKg,
      source: WriteSource.manual,
    );
    final beforeWrite = debugBeforeProfileWrite;
    if (beforeWrite != null) await beforeWrite();

    // goal-change-targets B2: ONE profile patch under the profile lock. It always writes the RAW
    // weigh-in as `current_weight_kg` (every reader of it is unchanged); on top of that the
    // 7-day mean may refresh the targets (see weigh_in_target_refresh.dart). The refresh runs in
    // its own try / catch: any throw leaves the plain raw-weight write, exactly as before.
    final killSwitch = HiveService.instance.configBox
            .get(LegacyGoalHealer.recomputeKillSwitch) ==
        true;
    final bodyFatOff =
        HiveService.instance.configBox.get('disable_bodyfat_calc') == true;
    WeighInRefresh? refresh;
    final wrote = await ProfileWriteService.instance.patchProfileWith(
      (current) {
        final patch = <String, dynamic>{'current_weight_kg': weightKg};
        if (!health.success || killSwitch) return patch;
        try {
          final health = HiveService.instance.healthBox;
          final kgs = recentWeighInKgs(
            [
              for (final k in health.keys)
                if (k is String && k.startsWith('weight_'))
                  MapEntry<dynamic, dynamic>(k, health.get(k)),
            ],
            istDateStr(DateTime.now()),
          );
          final r = weighInTargetRefresh(
            Map<String, dynamic>.from(current),
            smoothedKg: smoothedWeightKg(kgs, weightKg),
            now: DateTime.now(),
            bodyFatCalcDisabled: bodyFatOff,
          );
          if (r.patch != null) patch.addAll(r.patch!);
          refresh = r;
        } catch (e, st) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'weigh_in_target_refresh'));
        }
        return patch;
      },
      stillOwner: () => HiveUserSession.currentOwnerFullId == owner,
    );
    BadgeService.instance.checkAll();
    final r = refresh;
    final moved = wrote && r != null && r.targetsMoved;
    // Every derived value (carbs, fat, TDEE, water) is rewritten by a recompute even when the
    // calorie and protein numbers round to the same figures, so the readers and the server
    // snapshot follow the RECOMPUTE, not only the snackbar's `targetsMoved`.
    final recomputed = wrote && r?.patch?.containsKey('daily_calories') == true;
    if (recomputed) {
      invalidateProfileDerivedSurfaces(ref.invalidate, source: 'weigh_in');
      _pushSnapshotAfterRecompute();
    } else if (wrote) {
      // c8e4f1: for every caller (the sheet and the chat), after the put.
      ref.invalidate(userProfileProvider);
    }
    return WeightLogResult(
      wrote: wrote,
      targetsMoved: moved,
      caloriesFrom: moved ? r.caloriesFrom : null,
      caloriesTo: moved ? r.caloriesTo : null,
      proteinFrom: moved ? r.proteinFrom : null,
      proteinTo: moved ? r.proteinTo : null,
    );
  }
}

final weightLogNotifierProvider =
    NotifierProvider<WeightLogNotifier, void>(WeightLogNotifier.new);

// ── Today Weight Logged Check ────────────────────────────────────

class TodayWeightLoggedNotifier extends Notifier<bool> {
  @override
  bool build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return false;
    final healthBox = HiveService.instance.healthBox;
    // Bug w7r4c3 (APK Test #16.2) — read the IST date string to match the
    // writer's key formula at health_write_service.dart:122. Pre-fix this
    // used device-local YYYY-MM-DD; at IST 00:00-05:30 the local UTC date
    // is the prior day, so a freshly-written today-IST weight returned
    // false here and the "log weight" pill on Home would not flip to its
    // done state until ~05:30 IST. Pinned by test/contracts/today_weight_logged_ist_test.dart.
    final todayStr = istDateStr(DateTime.now());
    return healthBox.get('weight_$todayStr') != null;
  }

  void refresh() => ref.invalidateSelf();
}

final todayWeightLoggedProvider =
    NotifierProvider<TodayWeightLoggedNotifier, bool>(
        TodayWeightLoggedNotifier.new);

// ── All Exercise PRs ─────────────────────────────────────────────

/// Loads PR records for every exercise the user has ever logged.
/// Invalidated by [completeWorkout()] so home screen refreshes immediately.
class AllExercisePRsNotifier extends Notifier<List<ExercisePR>> {
  @override
  List<ExercisePR> build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return <ExercisePR>[];
    ref.watch(restoreCompletedTickProvider); // c2f7d1 — a restore writes exlog rows
    return WorkoutRepository.instance.loadAllExercisePRs();
  }
}

final allExercisePRsProvider =
    NotifierProvider<AllExercisePRsNotifier, List<ExercisePR>>(
        AllExercisePRsNotifier.new);

// ── ⑧ 3-a2 (W2.5) repeat-content nudge ──────────────────────────
// (declared at EOF so it never shifts the line-ranges of the providers above
// that the SoT registry pins — check_sot_registry_parity.dart.)

/// The low-adherence "you repeated — step it up?" nudge flag.
///
/// SET (`true`) by `advanceProPhaseIfExpired` (`lib/shared/services/
/// pro_phase_advance.dart`) when a phase advance actually REPEATED last phase's
/// plan (adherence-gate flag ON + low completion). Local-only + user-scoped
/// (MigratedKey → userBox). CLEARED only on an explicit [PhaseRepeatNudgeNotifier.dismiss]
/// (never in build) so the banner SURVIVES Home rebuilds until the user acts.
/// LIVE since 2026-09-16 (OI-53 batch 2); kill-switch `disable_adherence_gate` —
/// with the kill-switch ON the writer never fires ⇒ stays false.
class PhaseRepeatNudgeNotifier extends Notifier<bool> {
  @override
  bool build() =>
      MigratedKey.read<bool>('phase_repeat_nudge_pending') ?? false;

  void dismiss() {
    MigratedKey.write('phase_repeat_nudge_pending', false);
    state = false;
  }
}

final phaseRepeatNudgeProvider =
    NotifierProvider<PhaseRepeatNudgeNotifier, bool>(
        PhaseRepeatNudgeNotifier.new);
