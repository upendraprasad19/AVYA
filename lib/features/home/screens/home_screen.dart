import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/features/train/providers/week_offer_provider.dart';
import 'package:icanbefitter/features/train/widgets/week_offer_card.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/mixins/hive_tab_scaffold.dart';
import 'package:icanbefitter/shared/widgets/screen_loading_skeleton.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/pwa_install/pwa_install_banner.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/shared/widgets/error_state.dart';
import 'package:icanbefitter/shared/widgets/sync_banner.dart';
import '../widgets/completeness_nudge.dart';
import '../widgets/home_weight_trend_card.dart';
import '../providers/home_provider.dart';
import '../providers/device_pr_flags_provider.dart';
import '../../train/providers/train_provider.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_safety.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_show_context.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/warmup_cooldown.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_estimate.dart';
import '../../train/widgets/readiness_sheet.dart';
import '../widgets/weekly_calendar.dart';
import '../widgets/day_detail_sheet.dart';
import '../widgets/quick_action_button.dart';
import '../widgets/health_reconnect_slot.dart';
import '../widgets/profile_nudge_card.dart';
import '../widgets/phase_repeat_nudge_banner.dart';
import '../widgets/measurement_due_slot.dart';
import '../widgets/captains_log_news_slot.dart';
import '../widgets/progress_review_news_slot.dart';
import '../widgets/goal_reached_slot.dart';
import '../widgets/referral_credit_slot.dart';
import 'package:icanbefitter/features/profile/providers/referral_summary_provider.dart';
import '../widgets/quote_card.dart';
import '../widgets/ai_insight_card.dart';
import '../widgets/today_workout_card.dart';
import '../widgets/streak_explainer_sheet.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/features/profile/providers/body_measurements_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/features/profile/widgets/health_sync_sheet.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';
import '../services/home_today_slot.dart';
import '../services/rest_day_line.dart';
import '../widgets/home_phase_slot_card.dart';
import '../widgets/unfinished_workout_slot.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_sheet.dart';
import '../widgets/pr_snapshot.dart';
import '../widgets/recent_food_logs.dart';
import 'package:icanbefitter/core/utils/done_day_numbers.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/utils/text_room.dart';
import 'package:icanbefitter/features/train/widgets/swap_picker_sheet.dart';
import '../widgets/restore_issue_banner.dart';
import '../widgets/water_quick_sheet.dart';
import '../widgets/weight_log_sheet.dart';
import 'package:icanbefitter/shared/widgets/streak_warning_banner.dart';
import 'package:icanbefitter/shared/widgets/subscription_expiry_banner.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/screens/promotion_celebration_screen.dart';
import 'package:icanbefitter/features/nutrition/services/protein_cheat_sheet.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with HiveTabScaffoldMixin<HomeScreen>, WidgetsBindingObserver {
  String? _error;
  bool _hasInitialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Obs 4 (2026-06-05): when a background restore + heals complete, refresh
    // the home cards from the now-updated Hive (offline-first background-restore
    // — the user reached home before the cloud restore finished).
    //
    // b3c9d4 — that listener MOVED to HiveTabScaffoldMixin. Home's behaviour
    // is unchanged; Nutrition, Train and Profile now get it too, which they
    // never did while it was wired here. Do not re-add it locally: it would
    // double-invalidate.
    //
    // OI-674: a server answer can say "a freeze was spent" while Home is
    // already on screen (the server decides, the answer arrives later). The
    // notice is read-and-cleared in one call, so this cannot double-fire with
    // the first-mount check.
    StreakProgressService.instance.freezeCacheTick
        .addListener(_checkStreakFreezeUsed);
  }

  @override
  void dispose() {
    StreakProgressService.instance.freezeCacheTick
        .removeListener(_checkStreakFreezeUsed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // Theme B (diagnose 2026-05-22 9aa2c1) — pending promotion may have
    // been stamped while the app was paused (e.g. background sync ran
    // RankService.evaluateAndPromote). Check on resume so the celebration
    // surfaces the next time the user returns to the app.
    if (state == AppLifecycleState.resumed) {
      _maybeShowPendingPromotion();
      // Unit C: at most once per 6 hours (the throttle lives in the notifier).
      unawaited(ref
          .read(referralCreditNoticeProvider.notifier)
          .check(fromResume: true));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasInitialized) {
      // Refresh name/greeting when user returns to home tab (e.g. after
      // editing profile). These providers are cheap Hive reads.
      ref.invalidate(userFirstNameProvider);
      ref.invalidate(userInitialProvider);
      ref.invalidate(userGreetingProvider);
      // Test #10 obs 1 — refresh time-of-day too so hour rollover
      // (e.g. 11:55 → 12:05) updates the eyebrow on the next visit.
      ref.invalidate(userTimeOfDayProvider);
    }
    _hasInitialized = true;
  }

  // initState owned by HiveTabScaffoldMixin (microtask + isLoading flip).
  // First-mount-only side effects (streak-freeze toast, health-sync await)
  // live in initTab() below.
  @override
  Future<void> initTab() async {
    // Check if a streak freeze was just consumed and notify the user.
    _checkStreakFreezeUsed();
    // Theme B — check pending promotion celebration on first mount.
    _maybeShowPendingPromotion();
    // Wait for background health sync to finish, then refresh step/weight
    // providers. This replaces the old fixed 5-second delay which was a
    // race condition — health sync could take longer than 5s or finish
    // much sooner. The future completes as soon as Health Connect data
    // has been written to Hive (or immediately if sync is disabled).
    // Fire-and-forget — don't await; mixin flips isLoading regardless.
    unawaited(SyncService.instance.healthSyncDone.then((_) {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.invalidate(todayStepsProvider);
          ref.invalidate(weightHistoryProvider);
          ref.invalidate(todayWeightLoggedProvider);
        }
      });
    }));
  }

  @override
  void invalidateOnRetry(WidgetRef ref) {
    // b3c9d4 — THE omission. This list had 14 entries and not this one,
    // so a completed background restore refreshed Home's name but left
    // userProfileProvider holding its pre-restore map for the rest of the
    // session: Profile rendered 'User', Edit Profile rendered blank, and
    // Home's own avatar_url stayed stale. The three name providers now
    // DERIVE from this one, so this single line refreshes all of them.
    ref.invalidate(userProfileProvider);
    ref.invalidate(userFirstNameProvider);
    ref.invalidate(userInitialProvider);
    ref.invalidate(streakProvider);
    ref.invalidate(streakFreezeProvider); // Phase 2 — freeze denominator reactive
    ref.invalidate(calendarWeekProvider);
    ref.invalidate(todayWorkoutProvider);
    // Train-tab plan providers too, so a bg-restore heal reaches the Train
    // screen (review P2 2026-06-06).
    //
    // b3c9d4 — B-pass finding 7 proposed removing these as redundant now that
    // Train has its own mixin-registered tick listener. DECLINED, verified:
    // app_router.dart:359 uses StatefulShellRoute.indexedStack with NO
    // preload, so a branch is not built until first visited. A user who has
    // never opened the Train tab has no Train State and therefore no listener,
    // and these two lines are the only thing refreshing its plan providers.
    // Redundant ONLY once Train has been visited; load-bearing before that.
    ref.invalidate(currentPlanProvider);
    ref.invalidate(selectedWeekProvider);
    ref.invalidate(nutritionSummaryProvider);
    ref.invalidate(weightHistoryProvider);
    ref.invalidate(aiInsightProvider);
    ref.invalidate(recentFoodLogsProvider);
    ref.invalidate(dailyQuoteProvider);
    ref.invalidate(todayStepsProvider);
    // L2b Landing B — a restore can write `measurement_*` records; the prompt
    // follows through its watch. A no-op until built (flag OFF).
    ref.invalidate(bodyMeasurementsProvider);
  }

  /// b4e7a1 — a background restore can now PERSIST an idle-day freeze debit
  /// while Home is already mounted (`DayRolloverObserver.
  /// reckonAndNotifyAfterRestore`, run by the restoring screen's background
  /// heal). `_checkStreakFreezeUsed` otherwise runs only from [initTab] (first
  /// mount), so the notice for that debit would sit in
  /// `streak_freeze_just_used` until the next cold start. The check clears the
  /// flag before it schedules the snackbar, so [initTab] plus this listener can
  /// never double-fire.
  @override
  void invalidateOnBackgroundRestore(WidgetRef ref) {
    invalidateOnRetry(ref);
    _checkStreakFreezeUsed();
    // Unit C: a restore may have changed the account's credit total.
    unawaited(ref.read(referralCreditNoticeProvider.notifier).check());
  }

  // Bug #14 — Prediction polling moved to ProfileScreen alongside the
  // Future Prediction card. Home no longer renders the prediction.

  /// Theme B (diagnose 2026-05-22 9aa2c1) — pending promotion celebration.
  ///
  /// RankService.evaluateAndPromote stamps userBox['pending_promotion_rank_code']
  /// (a top-level Hive key, NOT inside the progress map) whenever a real
  /// rank change is detected and persisted to cloud. This handler reads
  /// + clears the slot and pushes the pre-existing
  /// PromotionCelebrationScreen as a full-screen modal route. Survives
  /// hot restart because the slot is durable Hive. Idempotent — only one
  /// modal per stamp because clearPendingPromotionRankCode fires
  /// immediately after read.
  void _maybeShowPendingPromotion() {
    if (!mounted) return;
    final rankCode = UserRepository.instance.getPendingPromotionRankCode();
    final action = pendingPromotionAction(rankCode);
    if (rankCode == null || action == PendingPromotionAction.none) return;
    // Clear the slot BEFORE pushing the modal — guards against re-fire
    // if the user backgrounds the app mid-celebration (didChangeApp
    // LifecycleState fires again on resume).
    unawaited(UserRepository.instance.clearPendingPromotionRankCode());
    // Diagnose 8b1f3d: a floor stamp left by an older build is cleared
    // above and never shown (no route, no "shown" event).
    if (action == PendingPromotionAction.clearOnly) return;
    unawaited(ErrorTelemetry.logEvent('rank_promotion_celebration_shown',
        message: 'rank_code=$rankCode'));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            PromotionCelebrationScreen(newRankCode: rankCode),
      ));
    });
  }

  void _checkStreakFreezeUsed() {
    // `takeFreezeNotice` reads the notice (the words, the count of freezes
    // spent and the LIVE number left) and CLEARS it in the same call, so
    // initTab plus the background-restore listener (see the doc on
    // [invalidateOnBackgroundRestore]) can never both show it.
    final notice = StreakProgressService.instance.takeFreezeNotice();
    if (notice == null) return;
    // Show toast
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          notice,
          style: AppTypography.body.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: AppColors.info,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ));
    });
  }

  void _retry() {
    // Wraps mixin's retry() to also clear local _error state. Retained as a
    // named method so existing onRetry: _retry call sites don't change.
    setState(() => _error = null);
    retry();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WardFrame(
        padBottom: 0,
        child: SafeArea(
          child: Column(
            children: [
              const SyncBanner(),
              const CompletenessNudge(),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: kAppBodyMaxWidth),
                    child: _buildBody(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (isLoading || isSessionTearingDown) {
      return const ScreenLoadingSkeleton(cardCount: 5);
    }

    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.screenPadding),
        child: ErrorState(
          title: 'Failed to load dashboard',
          subtitle: _error,
          onRetry: _retry,
        ),
      );
    }

    try {
      return _buildContent();
    } catch (e) {
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent('home_build_content_failed',
          message: clipped));
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.screenPadding),
        child: ErrorState(
          title: 'Something went wrong',
          subtitle: 'Tap to retry',
          onRetry: _retry,
        ),
      );
    }
  }

  Widget _buildContent() {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // Test #10 obs 1 — Home header compacted to 2 rows + 1 hairline.
        // Row 1 keeps the dense `DAILY · DATE · WK · PHASE` eyebrow with
        // anchor glyph. Row 2 collapses the old standalone greeting + the
        // standalone streak pill into a single horizontal row: avatar |
        // (`GOOD EVENING,` mono eyebrow over `AVYAANSH 👋` Fraunces name,
        // stack height = 44dp avatar) | streak pill inline-right.
        Builder(builder: (_) {
          final initial = ref.watch(userInitialProvider);
          final firstName = ref.watch(userFirstNameProvider);
          final timeOfDay = ref.watch(userTimeOfDayProvider);
          final streak = ref.watch(streakProvider);
          final freezes = ref.watch(streakFreezeProvider);
          final profile = ref.watch(userProfileProvider);
          final avatarUrl = profile['avatar_url'] as String?;
          final now = DateTime.now();
          const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
          const monthShort = [
            'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
            'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
          ];
          // FOB-1 (OI-60): a hold week sits OUTSIDE the phase's four weeks, so
          // there is no honest "WK n" for it — getCurrentWeekNumber() clamps to
          // [1,4] and a hold starts at plan_start+28, so this printed "WK 4" to
          // a holder at every ordinal, forever. Unlike the Train header (which
          // can simply DROP the segment because its HOLDING · Hn pill states
          // the identity ~40px away, diagnose c8b3f2 D1), Home carries no pill
          // — so the eyebrow itself takes the Hn identity. The week arm is the
          // pre-fix string for every non-holder.
          final weekId = ref.watch(weekIdentityProvider);
          final progress = UserRepository.instance.getProgress() ?? {};
          final currentPhase = (progress['current_phase'] as int?) ?? 1;
          final weekSegment = homeWeekSegment(
            holdOrdinal: weekId.holdOrdinal,
            weekInPhase: weekId.weekInPhase,
          );
          // OI-646: mid-build the week is the new window's and the phase is
          // still the old number; the header says NEXT PHASE instead.
          final planSegment = homeHeaderPlanSegment(
            building: ref.watch(phaseBuildRunningProvider),
            weekSegment: weekSegment,
            phase: currentPhase,
          );
          final eyebrow =
              'DAILY · ${weekdays[now.weekday - 1]} ${now.day} '
              '${monthShort[now.month - 1]} · $planSegment';

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // ROW 1 — full-width eyebrow with all meta (unchanged)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AnchorGlyph(size: 12),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        eyebrow,
                        style: AppTypography.monoXs.copyWith(
                          color: AppColors.accent,
                          letterSpacing: 3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              // ROW 2 — avatar + (greeting/name stack) + streak pill inline
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
                child: WardTitleWithBadge(
                  title: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      WardAvatar(
                        initial: initial,
                        size: 44,
                        image: (avatarUrl != null && avatarUrl.isNotEmpty)
                            ? NetworkImage(avatarUrl)
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        // 44 high; higher where large text needs it.
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$timeOfDay,',
                                style: AppTypography.mono.copyWith(
                                  fontSize: 10,
                                  color: AppColors.accent,
                                  letterSpacing: 1.6,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              // Obs 2 sweep (2026-06-02) — a long first name + the
                              // streak pill on the right could clip the greeting
                              // ("Upendra 👋" fits, longer names didn't). Shrink-
                              // to-fit instead of truncating, same as the Train /
                              // Nutrition titles.
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(text: firstName),
                                      const TextSpan(
                                        text: ' \u{1F44B}',
                                        style: TextStyle(
                                          fontFamily: 'DM Sans',
                                          fontSize: 18,
                                        ),
                                      ),
                                    ],
                                  ),
                                  style: AppTypography.h1.copyWith(
                                    fontSize: 22,
                                    height: 1.1,
                                    letterSpacing: -0.4,
                                  ),
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  badge: GestureDetector(
                    onTap: () => StreakExplainerSheet.show(
                      context,
                      freezesAvailable: freezes,
                      isPro: SubscriptionService.instance.isPro(),
                    ),
                    child: WardStatusStrip(
                      streakDays: streak,
                      freezesAvailable: freezes,
                      freezesMax: ref.watch(streakFreezeMaxProvider),
                    ),
                  ),
                ),
              ),
              // Single gold rule closes the header
              Container(
                height: 1,
                margin: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                color: AppColors.accent.withValues(alpha: 0.33),
              ),
            ],
          );
        }),
        const RestoreIssueBanner(),
        _buildStreakWarning(ref),
        _buildExpiryBanner(ref),
        _buildRepeatNudge(ref),
        // OI-776: step sync comes up by itself once after a new install.
        const HealthReconnectSlot(),
        // L2b Landing B — body-measurements banner (flag-gated slot; owns its own
        // flag + prompt checks, so an OFF build creates no measurements provider).
        const MeasurementDueSlot(),
        // Unit C (OI-336): in-app notice for a referral credit; renders nothing
        // unless one is waiting, and checks once when it mounts.
        const ReferralCreditSlot(),
        // Weight photo timeline 3b: the once-only "target reached" card.
        const GoalReachedSlot(),
        // AS6e-3b: that a Progress Review can be written.
        const ProgressReviewNewsSlot(),
        // AS2c: which entries of the Captain's Log are new today.
        const CaptainsLogNewsSlot(),
        // Unit 3 obs 6 — web-only "Add to Home Screen" prompt (kIsWeb-gated
        // inside the widget; SizedBox.shrink on Android/iOS + when not
        // installable). Below the safety banners, above the calendar.
        const PwaInstallBanner(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          child: WeeklyCalendar(
            onDayTap: (date, schedule) {
              DayDetailSheet.show(
                context,
                date: date,
                schedule: schedule,
                // The sheet's START WORKOUT runs the SAME start path as the
                // Today card (`_startTodayWorkout`); it used to only close
                // the sheet (diagnose 7c3e91).
                onStart: workoutDayForDate(DateTime.now()) == null ? null : () => _startTodayWorkout(context, ref),
                // OI-538 4e-i-b2a-i: read at each "View Workout Card" tap, so a
                // receipt reopened after an edit gets fresh flags; null (no PR
                // lines, 4e-i-b3-ii-a) once this screen is gone (`ref` throws
                // after unmount).
                prFlags: () => mounted ? ref.read(devicePrFlagsProvider) : null,
              );
            },
            onDayLongPress: (date, schedule) {
              SwapPickerSheet.show(
                context,
                sourceDate: istDateStr(date),
                origin: DaySwapOrigin.homePicker,
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        const UnfinishedWorkoutSlot(),
        _buildSectionLabel('TODAY'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          child: _buildTodayRow(context, ref),
        ),
        const SizedBox(height: 10),
        _buildQuickActions(context),
        const SizedBox(height: 10),
        // AS3a: the first open proposal, below the day's workout; one a day.
        const ProposalCards(
            limit: 1,
            oneADay: true,
            variant: WardCardVariant.hero,
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter)),
        const ProfileNudgeCard(),  // V4: profile completeness nudge
        const SizedBox(height: 10),
        const AiCoachEyebrow(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          child: _buildAiInsight(ref),
        ),
        const WeekOfferCard(
          surface: WeekSurface.home,
          margin: EdgeInsets.fromLTRB(
              AppSpacing.screenPadding, 12, AppSpacing.screenPadding, 0),
        ),
        const SizedBox(height: 10),
        // Bug #14 — Future Prediction card moved to ProfileScreen.
        _buildSectionLabel('WEIGHT TREND'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          child: _buildWeightSparkline(ref),
        ),
        const SizedBox(height: 10),
        _buildSectionLabel('PERSONAL RECORDS'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          child: const PrSnapshot(),
        ),
        const SizedBox(height: 10),
        _buildRecentLogsHeader(context),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          child: _buildRecentFoodLogs(ref),
        ),
        const SizedBox(height: 10),
        // Daily quote moved to bottom
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          child: _buildQuote(ref),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  // -- Streak Warning -------------------------------------------------

  Widget _buildStreakWarning(WidgetRef ref) {
    // Bug #12 — Smart streak warning. Eligibility (workout-day check,
    // completion check, personalised time-of-day threshold) is computed
    // by streakWarningEligibilityProvider so the rules stay testable and
    // the home screen only renders the UI.
    final eligibility = ref.watch(streakWarningEligibilityProvider);
    if (!eligibility.shouldShow) {
      return const SizedBox.shrink();
    }

    final streak = ref.watch(streakProvider);
    final calendarWeek = ref.watch(calendarWeekProvider);
    final workoutsPlanned = calendarWeek
        .where((day) => day.status != CalendarDayStatus.rest && day.status != CalendarDayStatus.none)
        .length;
    final workoutsCompleted = calendarWeek
        .where((day) => day.status == CalendarDayStatus.completed)
        .length;
    final workoutsRemaining =
        (workoutsPlanned - workoutsCompleted).clamp(0, workoutsPlanned).toInt();

    return StreakWarningBanner(
      streakDays: streak,
      workoutsRemaining: workoutsRemaining,
      freezesAvailable: ref.watch(streakFreezeProvider),
      onTrainNow: () => context.go('/train'),
    );
  }

  // -- PRO expiry banner (diagnose 2026-06-06) -----------------------

  Widget _buildExpiryBanner(WidgetRef ref) {
    final state = ref.watch(subscriptionExpiryBannerProvider);
    if (!state.show) return const SizedBox.shrink();
    return SubscriptionExpiryBanner(
      severity: state.severity,
      daysLeft: state.daysLeft,
      onRenew: () => showPaywallSheet(context, feature: PaywallSheet.genericUpgrade),
      onDismiss: () => ref
          .read(subscriptionExpiryBannerProvider.notifier)
          .dismissForToday(),
    );
  }

  // -- ⑧ 3-a2 (W2.5) repeat-content nudge ---------------------------

  Widget _buildRepeatNudge(WidgetRef ref) {
    // Local-only, user-scoped flag set by advanceProPhaseIfExpired on an actual
    // low-adherence REPEAT advance. Cleared ONLY on the explicit dismiss tap
    // (never in build) so it survives Home rebuilds. Ship-dark: false unless
    // the adherence-gate flag drove a repeat.
    final show = ref.watch(phaseRepeatNudgeProvider);
    if (!show) return const SizedBox.shrink();
    return PhaseRepeatNudgeBanner(
      onDismiss: () => ref.read(phaseRepeatNudgeProvider.notifier).dismiss(),
    );
  }


  // -- Quick Actions --------------------------------------------------

  Widget _buildQuickActions(BuildContext context) {
    final schedule = ref.watch(todayWorkoutProvider);
    final nutrition = ref.watch(nutritionSummaryProvider);
    final waterMl = ref.watch(waterIntakeProvider);
    final weightLogged = ref.watch(todayWeightLoggedProvider);

    // Workout: mark done when completed, rest-day when rest, idle otherwise.
    final workoutStatus = schedule?['status'] as String? ?? 'planned';
    final workoutType = schedule?['type'] as String? ?? 'rest';
    final workoutDone = workoutStatus == 'completed';
    final isRestDay = PlanEngineFlags.isRestDayConsideringLogged(workoutType);

    // Meals: both calories AND protein must hit target
    final proteinProgress = nutrition.proteinTarget > 0
        ? nutrition.protein / nutrition.proteinTarget
        : 0.0;
    final calorieProgress = nutrition.calorieTarget > 0
        ? nutrition.calories / nutrition.calorieTarget
        : 0.0;
    final mealsDone = proteinProgress >= 1.0 && calorieProgress >= 1.0;

    // Water: progress toward user's personal target (WaterTargetService).
    final waterGoalMl = ref.watch(waterTargetProvider);
    final waterProgress = waterMl / waterGoalMl;
    final waterDone = ref.watch(waterGoalMetProvider); // d2f7b8: one rule with Profile

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
      child: Row(
        children: [
          QuickActionButton(
            icon: Icons.fitness_center,
            label: 'Workout',
            state: workoutDone
                ? QuickActionState.completed
                : isRestDay
                    ? QuickActionState.restDay
                    : QuickActionState.idle,
            onTap: () => context.go('/train'),
          ),
          const SizedBox(width: 7),
          QuickActionButton(
            icon: Icons.restaurant,
            label: 'Meals',
            state: mealsDone
                ? QuickActionState.completed
                : QuickActionState.idle,
            progress: proteinProgress,
            progressColor: AppColors.accent,
            onTap: () => context.go('/nutrition'),
          ),
          const SizedBox(width: 7),
          QuickActionButton(
            icon: Icons.water_drop_outlined,
            label: 'Water',
            state: waterDone
                ? QuickActionState.completed
                : QuickActionState.idle,
            progress: waterProgress,
            progressColor: AppColors.info,
            onTap: () => showWaterQuickSheet(context),
          ),
          const SizedBox(width: 7),
          QuickActionButton(
            icon: Icons.monitor_weight_outlined,
            label: 'Weight',
            state: weightLogged
                ? QuickActionState.completed
                : QuickActionState.idle,
            onTap: () => showModalBottomSheet(
              context: context,
              backgroundColor: Colors.transparent,
              isScrollControlled: true,
              builder: (_) => const WeightLogSheet(),
            ),
          ),
        ],
      ),
    );
  }

  // -- Section Label --------------------------------------------------

  Widget _buildSectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: WardEyebrow(
        text,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          0,
          AppSpacing.gutter,
          8,
        ),
      ),
    );
  }

  // -- AI Insight -----------------------------------------------------

  Widget _buildAiInsight(WidgetRef ref) {
    final insight = ref.watch(aiInsightProvider);
    final nutrition = ref.watch(nutritionSummaryProvider);
    final firstName = ref.watch(userFirstNameProvider);

    return AiInsightCard(
      insight: insight,
      userName: firstName,
      proteinCurrent: nutrition.protein,
      proteinTarget: nutrition.proteinTarget,
      cheatSheet: ref.watch(userProfileProvider.select(proteinCheatSheetOf)),
    );
  }

  // -- Today Row (Workout + Fuel + Steps) -----------------------------

  Widget _buildTodayRow(BuildContext context, WidgetRef ref) {
    final schedule = ref.watch(todayWorkoutProvider);
    final nutrition = ref.watch(nutritionSummaryProvider);

    // Day-29 dead-end fix (audit H9): if today has no scheduled entry AND the
    // Phase's plan_end_date has passed, free users see the 3-door
    // PlanExpiredCard (upgrade / template builder / re-do Week 4). PRO users
    // whose splash auto-advance hasn't landed (it is unawaited fire-and-forget,
    // so it can fail or race) get a one-tap PhaseGeneratingCard instead of the
    // free "go PRO" card — REG-1 (a4e2d9). isPro is watched REACTIVELY (H-1) so
    // a mid-session upgrade flips the surface without a manual refresh.
    // OI-646 (a7c3d1): while a phase advance is generating, the window is
    // already the new one and today's row may not be written yet; that used to
    // fall through to the rest-day card. The preparing card wins, for a row
    // that exists too (its phase number is not committed yet).
    final building = ref.watch(phaseBuildRunningProvider);
    final isPro = ref.watch(subscriptionInfoProvider).isPro;
    final slot = homeTodaySlot(
      building: building,
      hasRow: schedule != null,
      phaseExpired: WorkoutScheduleService.instance.isPhaseExpired(),
      isPro: isPro,
    );
    if (slot != HomeTodaySlot.day) {
      return HomePhaseSlotCard(
        slot: slot,
        onChanged: () {
          ref.invalidate(todayWorkoutProvider);
          ref.invalidate(currentPlanProvider);
        },
      );
    }

    final type = schedule?['type'] as String? ?? 'rest';
    final status = schedule?['status'] as String? ?? 'planned';
    final isRestDay = PlanEngineFlags.isRestDayConsideringLogged(type);
    final isCompleted = status == 'completed';
    final workoutName = schedule?['workout_name'] as String? ?? 'Rest Day';
    final exercises = schedule?['exercises'] as List? ?? [];
    // Row-derived, NOT `schedule['week']`: holdWeek() stamps that field
    // `4 + ordinal`, so rendering it raw prints "Week 5" to a holder while
    // the eyebrow ~40px above says "HOLDING · H1" (Hermes P1-A).
    final weekLabel = todayCardWeekLabel(schedule);

    // Read current phase dynamically from progress (never hardcode phase number)
    final progress = UserRepository.instance.getProgress() ?? {};
    final currentPhase = (progress['current_phase'] as int?) ?? 1;

    final steps = ref.watch(todayStepsProvider);
    final stepsNote = stepsTileNote(
        steps: steps,
        syncOn: ref.watch(biometricProvider.select((b) => b.isSyncEnabled)));

    // The week's character word (Baseline / Overreach / Peak / Deload; a lifted
    // deload shows Baseline) — renders as the italic-gold second line under the
    // workout title. Same resolver as Train's hero card; null => no label.
    final modeLabel = WorkoutScheduleService.instance.weekModeForRow(
        schedule, DateTime.tryParse('${schedule?['date'] ?? ''}'));

    if (isRestDay) {
      return TodayWorkoutCard(
        workoutTag: 'PHASE $currentPhase',
        workoutName: 'RECOVERY',
        workoutMode: weekLabel,
        durationMin: 0,
        exerciseCount: 0,
        isRestDay: true,
        nextSession: nextSessionLabel(
            istMidnight(nowWall()), ref.watch(nextSessionProvider)),
        onStart: () {},
        caloriesCurrent: nutrition.calories,
        caloriesTarget: nutrition.calorieTarget,
        proteinCurrent: nutrition.protein,
        proteinTarget: nutrition.proteinTarget,
        steps: steps,
        stepsNote: stepsNote,
        onNutritionTap: () => context.go('/nutrition'),
        onStepsTap: () => showHealthSyncSheet(context),
        stepsGoal: AppConstants.defaultDailyStepGoal,
      );
    }

    if (isCompleted) {
      // 60e11c: a DONE card shows what was done. The time lives on the
      // `wlog_<date>` row only (`markCompleted` never writes it on the
      // schedule row, which this card used to read: always "0 MIN").
      final doneYmd = schedule?['date'] is String
          ? schedule!['date'] as String
          : istTodayStr();
      final durationSecs = WorkoutReadService.instance
          .workoutLogDurationSecondsForIstDate(doneYmd);

      // Compute best lift + volume from exercise logs
      // OI-538 4e-i-b2a-i: watched, so a PR-list invalidation rebuilds the
      // card and its View Card receipt with the rule's flags.
      final receiptData = WorkoutReceiptData.fromExerciseLogs(DateTime.now(),
          prFlags: ref.watch(devicePrFlagsProvider));
      double? volume;
      String? bestLift;
      if (receiptData != null) {
        volume = receiptData.totalVolumeKg;
        bestLift = doneDayBestLift([
          for (final ex in receiptData.exercises)
            (name: ex.name, kg: ex.maxWeightKg),
        ]);
      }

      return TodayWorkoutCard(
        workoutTag: 'PHASE $currentPhase',
        workoutName: workoutName.toUpperCase(),
        workoutMode: modeLabel,
        durationMin: doneDayMinutes(durationSecs),
        // The count is the workout card's own list (the receipt built above),
        // so the card and its View Card sheet cannot disagree.
        exerciseCount: doneDayExerciseCount(
            plannedCount: exercises.length,
            loggedCount: receiptData?.exercises.length ?? 0),
        isRestDay: false,
        isDone: true,
        totalVolumeKg: volume,
        bestLift: bestLift,
        onViewCard: receiptData != null
            ? () => WorkoutReceiptSheet.show(context, receiptData)
            : null,
        onStart: () {},
        caloriesCurrent: nutrition.calories,
        caloriesTarget: nutrition.calorieTarget,
        proteinCurrent: nutrition.protein,
        proteinTarget: nutrition.proteinTarget,
        steps: steps,
        stepsNote: stepsNote,
        onNutritionTap: () => context.go('/nutrition'),
        onStepsTap: () => showHealthSyncSheet(context),
        stepsGoal: AppConstants.defaultDailyStepGoal,
      );
    }

    // Estimate duration: the budget model's minutes (B2 Task 6b; same function as
    // Train's), or the shared unreadable-day fallback (~2.5 min per set). Unit 3C: with
    // the finisher the user may see (one context read, as Train's constructors do).
    // OI-770: and with the warm-up and cool-down moves their injuries leave.
    final showContext = FinisherShowContextReader.read();
    final estDuration = homeCardMinutes(
        schedule == null ? null : WarmupCooldownSelector.shownDay(schedule, showContext.injuries),
        finisher: FinisherSafety.shownOfRow(schedule, showContext));

    return TodayWorkoutCard(
      workoutTag: 'PHASE $currentPhase',
      workoutName: workoutName.toUpperCase(),
      workoutMode: modeLabel,
      durationMin: estDuration,
      exerciseCount: exercises.length,
      // Obs 5 follow-up (diagnose 6c2f91) — same resume-awareness as Train's
      // hero card; both route through beginWorkoutWithReadiness's guard.
      // Only for the workout on this card: after midnight yesterday's is on
      // its own card above.
      isInProgress:
          ref.watch(activeWorkoutProvider).isSessionOf(DateTime.now()),
      // Home's START must actually START the workout, not just navigate.
      // Previously this was a bare `context.go(...)`, so ActiveWorkoutScreen
      // mounted with a null workoutDay and rendered "No workout in progress"
      // — a dead end. Route through the SAME canonical path Train uses
      // (`beginWorkoutWithReadiness` → `startWorkout`, the only two
      // `startWorkout` callsites), and build the day from the SAME schedule
      // row this card rendered from, so what starts is what was displayed.
      onStart: () => _startTodayWorkout(context, ref),
      caloriesCurrent: nutrition.calories,
      caloriesTarget: nutrition.calorieTarget,
      proteinCurrent: nutrition.protein,
      proteinTarget: nutrition.proteinTarget,
      steps: steps,
      stepsNote: stepsNote,
      onNutritionTap: () => context.go('/nutrition'),
      onStepsTap: () => showHealthSyncSheet(context),
      stepsGoal: 10000,
    );
  }

  /// The ONE Home start path: today's day built from the schedule row the card
  /// renders, then the canonical `beginWorkoutWithReadiness`, then the screen.
  /// Both the Today card and the calendar day sheet call it (diagnose 7c3e91).
  Future<void> _startTodayWorkout(BuildContext context, WidgetRef ref) async {
    final day = workoutDayForDate(DateTime.now());
    if (day == null) return;
    await beginWorkoutWithReadiness(context, ref, day);
    if (context.mounted) context.go('/train/active-workout');
  }

  // -- Recent Logs Header ---------------------------------------------

  Widget _buildRecentLogsHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, 12, AppSpacing.screenPadding, 8),
      child: WardTwoEnds(
        start: Text(
          'RECENT LOGS',
          style: AppTypography.label,
        ),
        end: GestureDetector(
          onTap: () => context.go('/nutrition'),
          child: Text(
            'VIEW ALL',
            style: AppTypography.mono.copyWith(
              color: AppColors.accent,
              letterSpacing: 2,
            ),
          ),
        ),
      ),
    );
  }

  // -- Quote Card -----------------------------------------------------

  Widget _buildQuote(WidgetRef ref) {
    final quoteData = ref.watch(dailyQuoteProvider);
    return QuoteCard(
      quote: quoteData.quote,
      author: quoteData.author,
    );
  }

  // -- Weight Sparkline -----------------------------------------------

  Widget _buildWeightSparkline(WidgetRef ref) {
    // The card watches the weigh-ins and the progress photos itself
    // (`widgets/home_weight_trend_card.dart`).
    final target =
        (UserRepository.instance.getProfile()?['target_weight_kg'] as num?)
                ?.toDouble() ??
            0;
    return HomeWeightTrendCard(
      targetWeight: target,
      onViewFullHistory: () => context.go('/profile/reports'),
    );
  }

  // -- Recent Food Logs -----------------------------------------------

  Widget _buildRecentFoodLogs(WidgetRef ref) {
    final logs = ref.watch(recentFoodLogsProvider);

    return RecentFoodLogs(
      entries: logs
          .map((e) => FoodLogEntry(
                name: e.name,
                protein: e.protein,
                carbs: e.carbs,
                fat: e.fat,
                calories: e.calories,
              ))
          .toList(),
    );
  }
}
