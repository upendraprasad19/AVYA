// Tech-debt audit 2026-05-20 finding A10 — AiSnapshotBuilder extracted
// from AiCoachRepository.
//
// Owns the single buildAiContext() entry point and every private snapshot
// helper. All reads here are gate-protected by `docs/snapshot_contract.yaml`
// and the snapshot-contract gate (`scripts/check_snapshot_contract.dart`).
//
// Why split out: AiCoachRepository was 2127 lines mixing snapshot reads,
// chat persistence, identity-signal detection, and coaching-notes
// extraction. Test #8's "4 ai_coach_repository drift fixes" all landed
// in this file because every AI-snapshot field flows through one
// buildAiContext(). Isolating this surface keeps the writer/reader-drift
// blast radius scoped to one read-only service.
//
// Public API: AiSnapshotBuilder.instance.buildAiContext() returns the
// full user_daily_snapshot map. All other methods on this class are
// private helpers used by buildAiContext.
//
// Hive contract: every read routes through HiveService.instance (rule #4
// — Hive-first). No direct Hive.openBox calls from this file.

import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/ai_service.dart' show AiService;
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show kCustomFoodKeyPrefix;
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart'
    show kEntryUnknownKey, normalizeUnknownFields;
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/utils/assisted_lift.dart';
import 'package:icanbefitter/core/utils/diet_supplements_rule.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/gap_policy.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart';
import 'package:icanbefitter/features/profile/services/coach_block.dart'
    show kCaptainsLogSnapshotKey, kOpenSuggestionSnapshotKey;
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/train/services/active_workout_persistence.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_series.dart';
import 'package:icanbefitter/features/home/providers/device_pr_flags_provider.dart';
import 'package:icanbefitter/features/train/services/coach_day_completion.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart'
    show plannedRepsText;
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import '../models/coach_memory.dart';
import 'package:icanbefitter/core/constants/equipment_defaults.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/utils/meal_card_slot.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart';
import 'package:icanbefitter/core/utils/streak_freezes.dart';
import 'package:icanbefitter/core/utils/today_steps.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/nutrition/services/diet_supplements_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';
import 'coach_action_log.dart';

/// Builder for the AI Coach user_daily_snapshot context map.
///
/// Single canonical writer for `docs/snapshot_contract.yaml`. The cron
/// readers (morning-alert, streak-guardian, protein-gap-alert) and the
/// trim path (`_compactContext` in `ai_service.dart`) all read the keys
/// emitted here.
class AiSnapshotBuilder {
  AiSnapshotBuilder._();
  static final AiSnapshotBuilder _instance = AiSnapshotBuilder._();
  static AiSnapshotBuilder get instance => _instance;

  final HiveService _hive = HiveService.instance;

  /// Builds the full AI context map from all Hive boxes.
  /// This is the user_daily_snapshot that gets sent with every AI message.
  Map<String, dynamic> buildAiContext() {
    final profile = UserRepository.instance.getProfile() ?? {};
    final progress = UserRepository.instance.getProgress() ?? {};
    final preferences = UserRepository.instance.getPreferences() ?? {};

    // Detect if this is the user's first-ever message to the coach
    // by checking if coachBox has any prior interactions
    final priorMessages = _hive.coachBox.values
        .where((v) => v is Map && (v['user_message'] as String?)?.isNotEmpty == true)
        .length;
    final isFirstEverMessage = priorMessages == 0;

    // FOB-3: read the hold block ONCE. Calling the seam twice inside the map
    // literal (null-check, then value) would read `nowWall()` twice and could
    // straddle IST midnight on the last request of a hold's final day.
    final holdBlock = WorkoutScheduleService.instance.holdSnapshotBlock();

    // ⑦ OI-89 decision 7. null when the capability flag is OFF — the key is
    // then OMITTED, keeping the snapshot byte-identical to its old shape.
    final effectiveEquipment =
        TrainingHistoryAnalyzer.effectiveEquipmentForSnapshot(profile);

    // OI-538 Landing 3b (plan docs/plans/coach-parity-l3b.md section 1): PRO
    // is read ONCE. `isPro()` runs the entitlement checks once, then returns
    // the value `subscriptionInfoProvider.isPro` shows; every key below that
    // depends on PRO (tier, freezes, swaps left, targets, supplements) gets
    // this one value, so no two keys can disagree mid-build.
    final isPro = SubscriptionService.instance.isPro();

    // OI-538 Landing 4e-i-b2a-ii (plan "4e-i-b2a-ii" v6 / v6.1 / v6.2): the
    // app's ONE PR rule, read once for every PR field below (the day rows,
    // the PR summary and the two top-level PR keys). Unreadable =
    // `DevicePrFlags.unavailable`: the PR keys are then absent (4e-i-b3-ii-a:
    // never the rows' stored flag; the server keeps the day's last good keys).
    final prFlags = _snapshotPrFlags();
    final prSummary = _prTimelineSummary(prFlags);

    // N1: Home's streak (`StreakNotifier` -> `currentStreak()`, a pure walk),
    // walked once and reused by the rank block.
    final streakDays = WorkoutRepository.instance.currentStreak();
    final rankView = RankService.instance.nextRankView(streakDays: streakDays);

    // N3: the targets every screen shows, from the ONE resolver (stored pack,
    // else the recompute from the profile's inputs, then the diet strategy).
    // On its hard-coded last resort the snapshot sends NO target (null) and
    // `targets_are_default: true`: the screen shows a placeholder there, and
    // the coach and the server jobs must not treat it as the user's target.
    final targets = resolveNutritionTargets(profile,
        strategyEnabled: DietStrategyFlags.enabled,
        pro: DietStrategyFlags.enabled && isPro);

    final snapshot = <String, dynamic>{
      'is_first_ever_message': isFirstEverMessage,
      'profile': {
        'name': profile['full_name'] ?? '',
        // OI-692: the app's one age rule; ABSENT when the date of birth is
        // missing or unreadable (was 0), which the manual reads as "off".
        // The day is IST's (the date key of the wall clock, read as a
        // calendar date).
        'age': ?ageYearsOn(
          profile['date_of_birth'],
          DateTime.parse(istDateStr(nowWall())),
        ),
        'gender': profile['gender'] ?? '',
        'height_cm': profile['height_cm'] ?? 0,
        'current_weight_kg': profile['current_weight_kg'] ?? 0,
        'target_weight_kg': profile['target_weight_kg'] ?? 0,
        'primary_goal': profile['primary_goal'] ?? '',
        'fitness_experience': profile['fitness_experience'] ?? '',
        // ⑦ OI-89: was `?? ''` — an empty tier claim reaching Gemini.
        'equipment_access': equipmentAccessOf(profile),
        // The EFFECTIVE set (tier baseline + owned − exclusions), not the
        // tier label. Decision 7 was justified by this reader: the coach was
        // told a tier name and had to guess what it contained, so it could
        // recommend a barbell row to a bodyweight user and be self-consistent.
        'equipment_effective': ?effectiveEquipment,
        'activity_level': profile['activity_level'] ?? '',
        // Diet plan Unit 2a: the canonical food-type key (never a raw legacy
        // spelling or ''), plus its label for the coach.
        'diet_preference': foodTypeOfProfile(profile).storageKey,
        'diet_preference_label': foodTypeOfProfile(profile).label,
        if (DietStrategyFlags.enabled) ...{
          'diet_strategy': targets.strategy.storageKey,
          'diet_strategy_label': targets.strategy.label,
        },
        // Diet plan Unit 4a: present (true) only while Supplements are ACTIVE
        // (flag, PRO, switch on, adult), so the coach manual's SECTION 5
        // passage applies only then. Absent otherwise: no new key for anyone
        // who did not opt in.
        if (dietSupplementsActive(
          profile: profile,
          pro: isPro,
          enabled: DietSupplementsFlags.enabled,
          now: DateTime.now(),
        ))
          'diet_supplements': true,
        'injuries': profile['injuries'] ?? '',
        'bmr': profile['bmr'] ?? 0,
        'tdee': profile['tdee'] ?? 0,
        if (profile['city'] != null && (profile['city'] as String).isNotEmpty)
          'city': profile['city'],
      },
      'progress': {
        'current_phase': progress['current_phase'] ?? 1,
        // Program week (1..12) so the coach sees ONE consistent week that agrees
        // with current_plan_summary.week + the weekly-recap push. Kill-switch
        // `disable_program_week_projection` (default-ON) restores the prior
        // phase-week emission verbatim. Diagnose 2026-07-21.
        'current_week': _hive.configBox.get('disable_program_week_projection') ==
                true
            ? WorkoutScheduleService.instance.getCurrentWeekNumber()
            : WorkoutScheduleService.instance
                .getProgramWeek((progress['current_phase'] as int?) ?? 1),
        // OI-538 Landing 3a (S4): Home's header week text (`WK 3` /
        // `HOLDING · H1`), from the same two calls Home makes. The program
        // week above stays (the manual's hold block reads it).
        'week_label': _homeWeekLabel(),
        'total_workouts_done': progress['total_workouts_done'] ?? 0,
        'current_streak_weeks': progress['current_streak_weeks'] ?? 0,
        'detected_experience': progress['detected_experience_level'] ??
            UserRepository.instance.detectedExperience ?? 'beginner',
      },

      // Top-level aliases for cron Edge Function readers.
      // audit-2026-05-17 OI-07-FOLLOWUP — closes-diagnose: 2026-05-17-orphan-reader-aliases-7faa3b
      'current_streak_weeks': progress['current_streak_weeks'] ?? 0,
      // OI-538 Landing 3b (N1): the streak Home shows, never a stored copy or
      // a `weeks * 7` guess.
      'current_streak_days': streakDays,
      'total_workouts_done': progress['total_workouts_done'] ?? 0,
      'current_weight_kg': profile['current_weight_kg'] ?? 0,
      'target_weight_kg': profile['target_weight_kg'] ?? 0,
      'today_workout_name': _topLevelTodayWorkoutName(),
      if (prSummary != null)
        'recent_pr_exercise': _topLevelRecentPrField('exercise_name', prSummary),
      if (prSummary != null)
        'recent_pr_weight': _topLevelRecentPrField('weight_kg', prSummary),
      'yesterday_calories': _topLevelYesterdayCalories(),
      // OI-538 Landing 3b (N3): the targets the screens show, rounded as
      // every screen rounds them (goal-adjusted, never `tdee`; morning-alert
      // and protein-gap-alert read these two keys). On the resolver's last
      // resort both are an explicit null (never omitted: the server merges
      // the day's pushes key by key, so an omitted key would keep an earlier
      // push's real target), and `targets_are_default` says why.
      'daily_calorie_target':
          targets.isFallback ? null : targets.calories.round(),
      'daily_targets': targets.isFallback
          ? null
          : {
              'calories': targets.calories.round(),
              'protein': targets.protein.round(),
              'carbs': targets.carbs.round(),
              'fat': targets.fat.round(),
            },
      'targets_are_default': targets.isFallback,
      'this_week_workouts': _getThisWeekWorkouts(),
      'today_nutrition': _getTodayNutrition(profile),
      // N8: Home's step card rule; null where Home says CONNECT.
      'today_steps': _getTodaySteps(),
      'step_history_7d': _getStepHistory(days: 7),
      'latest_weight': _getLatestWeight(),
      'personal_records': _getPersonalRecords(),
      'coaching_notes': _getCoachingNotes(),
      'coach_memory': _getCoachMemoryForContext(),

      'fitness_summary': _getFitnessSummary(),
      'motivational_style': preferences['motivational_style'] ?? 'encouraging',
      'coach_notices': _getCoachNotices(),

      'custom_exercises': _readCustomExercises(),
      'saved_templates': _readSavedTemplates(),

      'meals_today': _getMealsToday(),
      'nutrition_trend_7d': _getNutritionTrend7d(),

      ..._computeDataWindowGrounding(),
      'nutrition_logs_count_7d': _countNutritionLogsLast7Days(),
      'sleep_logs_count_7d': _getSleep7d().length,

      'today_workout': _getTodayWorkout(prFlags),
      'yesterday_workout': _getYesterdayWorkout(prFlags),
      'week_lookahead': _getWeekLookahead(),
      'swaps_left': _getSwapsLeftForLookahead(isPro),

      'current_plan_summary': _getCurrentPlanSummary(),

      'sleep_7d': _getSleep7d(),
      'water_7d': _getWater7d(),
      // N2: Home's freeze badge (stored stock, 1 when none is stored, clamped
      // to the cap) and the cap it is shown against.
      'streak_freezes_available': shownStreakFreezes(progress, isPro: isPro),
      'streak_freezes_max': streakFreezeCap(isPro: isPro),
      'streak_freezes_refill_date': _getStreakFreezesRefillDate(),
      'subscription': _getSubscriptionState(isPro),
      'current_rank': _getCurrentRankFromLadder(),
      // OI-538 Landing 4b-ii-a: both rank keys from ONE view of the app's own
      // rank rule (the chip's number, the rule's open gates), with Home's
      // walked streak.
      'next_rank': nextRankSnapshotOf(rankView),
      'eta_next_promotion': etaNextPromotionOf(rankView),
      // `cadence` is a RAW count of logged workouts per week, never adherence
      // (OI-613). `plan_target` is the stored days per week, null when the
      // profile holds none (it was an invented 4).
      'cadence': {
        'workouts_per_week_4w': _computeWorkoutsPerWeekLast4Weeks(),
        'plan_target': _storedDaysPerWeek(),
      },
      // OI-613 (rule 25): the app's own adherence over the last 28 days
      // (`getWorkoutAdherence`: planned training days, completed, missed,
      // floor rate, no rate with nothing planned), on EVERY turn, so the
      // coach never infers adherence from `cadence`. Omitted on a read
      // failure: the chat turn then carries no figure (the manual falls back
      // to the tool), and the pushed daily snapshot keeps the day's last good
      // one (the server merges that push key by key).
      'workout_adherence_4w': ?_workoutAdherence4w(),

      'active_workout': ActiveWorkoutPersistence.readState(),

      ..._getInductionAndMusterKeys(),

      // FOB-3 / OI-60 — the ONE thing in this snapshot that tells the coach a
      // holder is holding. The null-aware element omits the KEY ENTIRELY when
      // the seam returns null (every non-holder): that omission keeps a
      // non-holder's snapshot BYTE-IDENTICAL to the pre-FOB-3 one.
      // `'hold': null` would change every snapshot in the fleet.
      // Without this block the coach reads current_week: 4 for every hold day
      // at every ordinal (holds start at plan_start+28, so the clamp always
      // yields 4), and with `free locks at Phase I after 4 weeks` in the manual
      // it synthesizes a repeating "final week of Phase I / upgrade now" aimed
      // at the user who just chose to stay. `hold` is in
      // trimSnapshotToBudget's keep set — see the note there; not optional.
      'hold': ?holdBlock,

      // Piece B (lapse gap policy): the ONLY fact that tells the coach the user
      // came back after a break. Null-aware, like `hold`: the key is omitted
      // for everyone without a lapse signal (and under the kill switch), so
      // those snapshots stay byte-identical. In `trimSnapshotToBudget`'s keep
      // set. The ai-proxy prompt rule that teaches the coach to use it is a
      // separate Edge Function change.
      'plan_status': ?_getPlanStatus(),

      if (prSummary != null) 'pr_timeline_summary': prSummary,
      'goal_changed_at': _getGoalChangedAt(),
      'body_measurements': _getBodyMeasurements(),
      'onboarding_completed_at': _getOnboardingCompletedAt(),
      'phase_transitions': _getPhaseTransitions(),
      'recent_meal_deletes': _getRecentMealDeletes(),

      // OI-538 Landing 3c: what the coach's last plan changes did (applied,
      // in part with the days left out, failed, declined). Null-aware like
      // `hold`: absent when nothing is recorded, so those snapshots stay
      // byte-identical. Never pushed (compileDailySnapshot strips it).
      'recent_actions': ?_getRecentActions(),
    };
    _proactiveTrimLowSignalSeries(snapshot);
    capKeptSessionExercises(snapshot);
    return trimSnapshotToBudget(snapshot);
  }

  /// The kept set's size rule (OI-538 Landing 3a plan, "Size rule"; applied
  /// at run time since Landing 4b-ii-a, B-pass seat B F3): the never-trimmed
  /// keys ([trimKeepKeys]) must stay at or under [keptSetLimit] characters,
  /// 1,000 below the 8,500 trim budget. Above it, `weekly_sessions` keeps its
  /// exercise lists for the first two sessions only (each later session keeps
  /// its name and dates). A snapshot under the limit is left as it is.
  static const int keptSetLimit = 7500;

  @visibleForTesting
  static void capKeptSessionExercises(Map<String, dynamic> snapshot) {
    int keptChars() => jsonEncode(<String, dynamic>{
          for (final k in trimKeepKeys)
            if (snapshot.containsKey(k)) k: snapshot[k],
        }).length;
    if (keptChars() <= keptSetLimit) return;
    final summary = snapshot['current_plan_summary'];
    if (summary is! Map) return;
    final sessions = summary['weekly_sessions'];
    if (sessions is! List) return;
    summary['weekly_sessions'] = [
      for (var i = 0; i < sessions.length; i++)
        if (i < 2 || sessions[i] is! Map)
          sessions[i]
        else
          <String, dynamic>{
            for (final e in (sessions[i] as Map).entries)
              if (e.key != 'exercises') e.key as String: e.value,
          },
    ];
  }

  /// Unit 3 — proactively drop the pure 7-day daily-series ([proactiveTrimKeys])
  /// from the BASE snapshot so each turn is leaner (latency + total-context
  /// headroom for the Unit-2 conversation history). Today's value is already
  /// covered by `today_steps` / `today_nutrition.water_ml` / `sleep_logs_count_7d`,
  /// and a historical "how's my sleep/steps/water this week?" query re-adds the
  /// full series on-demand via [enrichContextForQuery] (lean base + rich
  /// on-demand — no regression). All 3 were already in the reactive drop lists,
  /// so this is COMPLEMENTARY to (not a replacement for) the >8500/>9500 caps,
  /// which stay as the power-user backstop. Kill-switch:
  /// configBox['disable_snapshot_trim'].
  void _proactiveTrimLowSignalSeries(Map<String, dynamic> snapshot) {
    if (_hive.configBox.get('disable_snapshot_trim') == true) return;
    for (final k in proactiveTrimKeys) {
      snapshot.remove(k);
    }
  }

  /// Base-snapshot keys dropped by [_proactiveTrimLowSignalSeries] and re-added
  /// on-demand by [enrichContextForQuery] for a historical query about them.
  @visibleForTesting
  static const List<String> proactiveTrimKeys = <String>[
    'step_history_7d', // pedometer 7-day series — today_steps covers per-turn
    'water_7d', // hydration 7-day series — today_nutrition.water_ml covers per-turn
    'sleep_7d', // sleep 7-day series — sleep_logs_count_7d grounds it
  ];

  /// Never trimmed: the coach must always see these in full. Read by
  /// [trimSnapshotToBudget] and by the size test (OI-538 Landing 3a).
  @visibleForTesting
  static const trimKeepKeys = <String>{
    'is_first_ever_message', 'profile', 'progress',
    'current_streak_weeks', 'current_streak_days', 'total_workouts_done',
    'current_weight_kg', 'target_weight_kg', 'daily_targets',
    'daily_calorie_target', 'today_workout', 'today_workout_name',
    'today_nutrition', 'meals_today', 'current_plan_summary',
    'subscription', 'current_rank', 'next_rank', 'motivational_style',
    // FOB-3: never halve the hold block. The loop below shrinks a non-kept
    // MAP by insertion order (`ks.take(keepN)`), so an over-budget snapshot
    // would drop `sessions_total` first and keep `ordinal` — a hold block
    // that says LESS the more the user has logged, while still looking
    // present. It is ~90 chars; keeping it whole costs nothing that matters.
    'hold', 'plan_status',
    // OI-613: the app's 28-day adherence. A non-kept MAP is halved to its
    // first keys, which would drop `rate_percent`, the number the coach quotes.
    'workout_adherence_4w',
    // day-swapper-sync-load (plan D7): the trimmer's largest-non-keep-field
    // loop would otherwise halve a heavy user's 7-day lookahead (a List
    // branch) before ever touching genuinely bulky fields like
    // personal_records, and 'swaps_left' is tiny (~2 entries) but useless
    // without the lookahead it annotates.
    'week_lookahead', 'swaps_left',
    // OI-538 Landing 3b: the server merges a day's pushes key by key, so a
    // trimmed (omitted) flag would leave an older push's value beside this
    // push's targets. Tiny; never trimmed.
    'targets_are_default',
    // OI-538 Landing 3c: what the coach's last plan changes did. Capped at
    // write time (CoachActionLog.maxChars); trimming it would let the coach
    // claim a change it was told had failed.
    'recent_actions',
    // OI-538 Landing 4b-ii-a: the time to the next rank and the gates it does
    // not cover. Halving the map (first keys kept) could leave a number with
    // no `inputs_not_ready` beside it; it is a handful of short keys.
    'eta_next_promotion',
  };

  /// Caps the serialized snapshot under the server's 10K-char limit
  /// (CLAUDE.md §4.4 rule 18). A power user with a long history (many PRs,
  /// custom exercises, a full year of logs) can otherwise overflow it,
  /// making `ai-proxy` reject EVERY message with "coaching context unusually
  /// large" — a totally unusable coach (found live on amar, year-sim data;
  /// diagnose a9c3e2). We iteratively shrink the LARGEST non-critical field
  /// (halve a list, halve a map, or drop a scalar blob) until the snapshot
  /// fits, always keeping the high-signal fields the coach reasons from.
  ///
  /// [budget] defaults to 8500 for the BASE snapshot, leaving headroom under
  /// the 10000-char server cap. NOTE: `enrichContextForQuery`'s historical adds
  /// are NOT guaranteed to fit that headroom (weight/adherence trends span 90
  /// days), so enrich RE-TRIMS its own output to budget 9500 before returning
  /// (diagnose a9c3e2 + Hermes L37 finding). Visible for testing.
  @visibleForTesting
  static Map<String, dynamic> trimSnapshotToBudget(
    Map<String, dynamic> s, {
    int budget = 8500,
  }) {
    const keep = trimKeepKeys;

    var size = jsonEncode(s).length;
    if (size <= budget) return s;
    final before = size;

    var guard = 0;
    while (size > budget && guard++ < 80) {
      String? biggestKey;
      var biggestLen = 0;
      s.forEach((k, v) {
        if (keep.contains(k)) return;
        final len = jsonEncode(v).length;
        if (len > biggestLen) {
          biggestLen = len;
          biggestKey = k;
        }
      });
      // Nothing left worth trimming (only small or kept fields remain).
      final bk = biggestKey;
      if (bk == null || biggestLen < 60) break;
      final v = s[bk];
      if (v is List && v.length > 1) {
        s[bk] = v.sublist(0, (v.length / 2).ceil());
      } else if (v is Map && v.length > 1) {
        final ks = v.keys.toList();
        final keepN = (ks.length / 2).ceil();
        s[bk] = {for (final k in ks.take(keepN)) k: v[k]};
      } else {
        s.remove(bk);
      }
      size = jsonEncode(s).length;
    }

    if (size < before) {
      debugPrint('[AiSnapshotBuilder] snapshot trimmed $before → $size chars '
          '(budget $budget) to fit the coach context limit.');
    }
    return s;
  }

  /// AS6a: a chat turn's [context] with what the coach reads of the Captain's
  /// Log ([block], in its order), added after every trim and only as far as the
  /// whole still fits: an entry that does not is left out, and no other key
  /// loses anything. Never part of [buildAiContext], so the daily push cannot
  /// hold it.
  static Map<String, dynamic> withCaptainsLog(
    Map<String, dynamic> context,
    Map<String, List<String>>? block,
  ) {
    var out = context;
    final fitted = <String, List<String>>{};
    for (final MapEntry(:key, :value) in (block ?? const {}).entries) {
      final next = {
        ...context,
        kCaptainsLogSnapshotKey: {...fitted, key: value},
      };
      if (!AiService.snapshotFits(next)) continue;
      fitted[key] = value;
      out = next;
    }
    return out;
  }

  /// AS6b-1: a chat turn's [context] with the open suggestion, if the whole
  /// still fits. Before [withCaptainsLog], which takes the room that is left.
  static Map<String, dynamic> withOpenSuggestion(
    Map<String, dynamic> context,
    Map<String, String>? suggestion,
  ) {
    if (suggestion == null) return context;
    final next = {...context, kOpenSuggestionSnapshotKey: suggestion};
    return AiService.snapshotFits(next) ? next : context;
  }

  /// Enriches the base AI context with historical data when the user's
  /// message contains historical queries.
  ///
  /// Detects keywords like "last month", "history", "how has my", "best",
  /// "average", "since I started" etc. Then queries relevant repositories
  /// and appends the data to the context map. All queries are local Hive
  /// reads — zero network cost.
  Map<String, dynamic> enrichContextForQuery(
      String message, Map<String, dynamic> context) {
    final lower = message.toLowerCase();

    try {
      // Exercise history query (PR, progress for specific lift)
      final exerciseName = _detectExerciseName(lower);
      if (exerciseName != null && _isHistoricalQuery(lower)) {
        try {
          // OI-538 4e-i-b2a-ii (plan v6 E): the app's PR rule over the
          // matched exercises' rows.
          final history = _ruleExerciseHistory(exerciseName);
          if (history.isNotEmpty) {
            context['exercise_history'] = {
              'exercise': exerciseName,
              'records': history.take(20).toList(),
            };
          }
        } catch (e) {
          debugPrint('[AiSnapshotBuilder.enrichContextForQuery] exerciseHistory: $e');
        }
      }

      if (_containsAny(
              lower, ['protein', 'calories', 'carbs', 'macros', 'nutrition']) &&
          _isHistoricalQuery(lower)) {
        try {
          final trends = NutritionRepository.instance.getWeeklyAverages(weeks: 8);
          if (trends.isNotEmpty) {
            context['nutrition_trend'] = trends;
          }
        } catch (e) {
          debugPrint('[AiSnapshotBuilder.enrichContextForQuery] nutritionTrend: $e');
        }
      }

      if (_containsAny(lower, ['weight', 'scale', 'kg', 'lost', 'gained']) &&
          _isHistoricalQuery(lower)) {
        try {
          final block = _weightTrendBlock(nowWall());
          if (block != null) {
            context['weight_trend'] = block;
          }
        } catch (e) {
          debugPrint('[AiSnapshotBuilder.enrichContextForQuery] weightTrend: $e');
        }
      }

      // Unit 3 — the base snapshot drops the step / water / sleep 7-day series
      // (see [proactiveTrimKeys]) to stay lean. Re-add the full series on-demand
      // for a HISTORICAL query about them, so "how's my sleep this week?" still
      // has the data (lean base + rich on-demand — no regression).
      if (_containsAny(lower, ['step', 'steps', 'walk', 'walking', 'active']) &&
          _isHistoricalQuery(lower)) {
        try {
          context['step_history_7d'] = _getStepHistory(days: 7);
        } catch (e) {
          debugPrint('[AiSnapshotBuilder.enrichContextForQuery] stepHistory: $e');
        }
      }

      if (_containsAny(lower, ['sleep', 'slept', 'rest', 'bed']) &&
          _isHistoricalQuery(lower)) {
        try {
          context['sleep_7d'] = _getSleep7d();
        } catch (e) {
          debugPrint('[AiSnapshotBuilder.enrichContextForQuery] sleep7d: $e');
        }
      }

      if (_containsAny(lower, ['water', 'hydration', 'hydrated', 'drink']) &&
          _isHistoricalQuery(lower)) {
        try {
          context['water_7d'] = _getWater7d();
        } catch (e) {
          debugPrint('[AiSnapshotBuilder.enrichContextForQuery] water7d: $e');
        }
      }

      if (_containsAny(lower,
          ['progress', 'how am i', 'improvement', 'transformation', 'results'])) {
        try {
          context['workout_adherence'] =
              WorkoutRepository.instance.getWorkoutAdherence(days: 90);
        } catch (e) {
          debugPrint('[AiSnapshotBuilder.enrichContextForQuery] workoutAdherence: $e');
        }
        try {
          context['nutrition_trend'] =
              NutritionRepository.instance.getWeeklyAverages(weeks: 12);
        } catch (e) {
          debugPrint('[AiSnapshotBuilder.enrichContextForQuery] progressNutritionTrend: $e');
        }
      }

      try {
        final dailyMacros = NutritionRepository.instance.getDailyMacros(days: 7);
        if (dailyMacros.isNotEmpty) {
          final avgCal = dailyMacros
              .map((d) => (d['calories'] as num?)?.toDouble() ?? 0)
              .reduce((a, b) => a + b) / dailyMacros.length;
          final avgPro = dailyMacros
              .map((d) => (d['protein'] as num?)?.toDouble() ?? 0)
              .reduce((a, b) => a + b) / dailyMacros.length;
          context['seven_day_nutrition'] = {
            'avg_calories': avgCal.round(),
            'avg_protein': avgPro.round(),
            'days_logged': dailyMacros.length,
          };
        }
      } catch (e) {
        debugPrint('[AiSnapshotBuilder.enrichContextForQuery] sevenDayNutrition: $e');
      }
    } catch (e) {
      debugPrint('[AiSnapshotBuilder.enrichContextForQuery] $e');
    }

    // Re-trim AFTER enrichment (Hermes L37 / diagnose a9c3e2 follow-up). The
    // historical adds above are NOT bounded to the base trim's 1500-char
    // headroom — a power user's weight_trend (90d) / workout_adherence (90d) /
    // nutrition_trend (12w) can each exceed it and re-breach the server's
    // 10000-char cap, re-bricking the coach for exactly the heavy user a9c3e2
    // set out to fix. The base high-signal fields are in `keep`, so the trim
    // shrinks the (less-critical) historical adds first. Budget 9500 keeps a
    // 500-char margin under the server cap.
    return trimSnapshotToBudget(context, budget: 9500);
  }

  bool _isHistoricalQuery(String text) {
    return _containsAny(text, [
      'last month',
      'last week',
      // B-pass MED: the most natural weekly phrasings ("how's my sleep this
      // week?") were missing, so the Unit-3 on-demand re-add (and the older
      // weight/nutrition/exercise trends) silently didn't fire for them.
      'this week',
      'this month',
      'this year',
      "how's",
      'how is',
      'lately',
      'recently',
      'past',
      'history',
      'trend',
      'how has',
      'how was',
      'over time',
      'january',
      'february',
      'march',
      'april',
      'since i started',
      'last 30',
      'last 90',
      'best',
      'worst',
      'average',
      'compared',
    ]);
  }

  bool _containsAny(String text, List<String> keywords) {
    return keywords.any((k) => text.contains(k));
  }

  String? _detectExerciseName(String text) {
    const knownExercises = [
      'bench press', 'squat', 'deadlift', 'overhead press',
      'barbell row', 'pull up', 'push up', 'lat pulldown',
      'leg press', 'shoulder press', 'bicep curl', 'tricep',
      'plank', 'lunge', 'dips', 'chest fly',
    ];
    for (final ex in knownExercises) {
      if (text.contains(ex)) return ex;
    }
    return null;
  }

  /// Test-only seam exposing _getMealsToday for unit tests that don't
  /// want to construct the entire snapshot.
  @visibleForTesting
  List<Map<String, dynamic>> mealsTodayForTest() => _getMealsToday();

  /// Test-only seam exposing _getNutritionTrend7d.
  @visibleForTesting
  List<Map<String, dynamic>> nutritionTrend7dForTest() =>
      _getNutritionTrend7d();

  // ── Private helpers ──────────────────────────────────────────

  // Diagnose e2b8a4 (2026-09-19): known_injuries / typical_wake_time /
  // preferred_workout_time / body_part_priorities used to read straight
  // from coachBox — the muster-only mirror of facts that live authoritatively
  // on the PROFILE (onboarding's `injuries`, Edit Profile's `wake_up_time` /
  // `preferred_workout_time` / `physique_focus`). That made the snapshot go
  // stale the moment a user edited any of these via Edit Profile AFTER
  // muster (nothing ever wrote the coachBox mirror back), and permanently
  // empty for any new user going through muster's now-retired
  // injuries/wake/workout-time questions. Reading the profile field
  // directly — the same field Edit Profile itself writes — fixes both:
  // the AI coach always sees the freshest value regardless of which
  // screen (onboarding, muster, or a later profile edit) last set it.
  // Key NAMES and TYPES in the returned map are unchanged (still
  // List<String> for known_injuries/body_part_priorities, String? for the
  // two time fields) — only their Dart source moved, so this needs no
  // snapshot_contract.yaml change.
  Map<String, dynamic> _getInductionAndMusterKeys() {
    final coach = _hive.coachBox;
    final profile = UserRepository.instance.getProfile() ?? {};

    final committedAt = coach.get('committed_at') as String?;
    int? daysSinceCommitment;
    if (committedAt != null) {
      final dt = DateTime.tryParse(committedAt);
      if (dt != null) daysSinceCommitment = DateTime.now().difference(dt).inDays;
    }

    final physiqueFocus = profile['physique_focus'] as String?;

    return {
      'committed_at': committedAt,
      'committed_to_lt_cdr': (coach.get('committed_to_lt_cdr') as bool?) ?? false,
      'days_since_commitment': daysSinceCommitment,
      'why_now': coach.get('why_now') as String?,
      'definition_of_winning': coach.get('definition_of_winning') as String?,
      'known_injuries':
          (profile['injuries'] as List?)?.cast<String>() ?? const <String>[],
      'typical_wake_time': profile['wake_up_time'] as String?,
      'preferred_workout_time': profile['preferred_workout_time'] as String?,
      'body_part_priorities':
          physiqueFocus == null ? const <String>[] : [physiqueFocus],
    };
  }

  List<Map<String, dynamic>> _readCustomExercises() {
    final box = _hive.customBox;
    final result = <Map<String, dynamic>>[];
    final seenIds = <String>{};

    void addExercise(Map<String, dynamic> v, Object fallbackKey) {
      final type = v['type'];
      if (type != null && type != 'exercise') return;

      final name = v['name'] as String?;
      if (name == null || name.isEmpty) return;

      final id = (v['id'] ?? fallbackKey).toString();
      if (!seenIds.add(id)) return;

      final equipment = v['equipment_needed'] ?? v['equipment'];
      final muscle = v['category'] ??
          v['muscle_group'] ??
          v['target_focus'] ??
          (v['primary_muscles'] is List &&
                  (v['primary_muscles'] as List).isNotEmpty
              ? (v['primary_muscles'] as List).first
              : null);

      result.add({
        'id': id,
        'name': name,
        'muscle_group': muscle,
        'equipment': equipment,
      });
    }

    for (final key in box.keys) {
      // A custom FOOD is never an exercise (step 4a): select by the key prefix
      // alone, as `FoodRepository` does, because a food restored from the cloud
      // carries no `type` and `addExercise` accepts a null one.
      if (key is String && key.startsWith(kCustomFoodKeyPrefix)) continue;
      final v = box.get(key);
      if (v is Map) {
        addExercise(Map<String, dynamic>.from(v), key);
      } else if (v is List && key.toString() == 'custom_exercises') {
        for (final entry in v) {
          if (entry is Map) {
            addExercise(Map<String, dynamic>.from(entry), entry['id'] ?? key);
          }
        }
      }
    }

    return result;
  }

  List<Map<String, dynamic>> _readSavedTemplates() {
    final box = _hive.workoutBox;

    // The library's one order (Train's MY TEMPLATES uses the same function):
    // a coach split's days sit together, in the order they were created. The
    // box itself is keyed by UUID, so its own order is random.
    final rows = <Map<String, dynamic>>[];
    for (final key in box.keys) {
      final v = box.get(key);
      if (v is! Map) continue;
      if (v['type'] != 'template') continue;
      rows.add(<String, dynamic>{
        ...Map<String, dynamic>.from(v),
        'id': (v['id'] ?? key).toString(),
      });
    }

    final result = <Map<String, dynamic>>[];
    for (final v in templatesInLibraryOrder(rows)) {
      final name = v['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final exercises = v['exercises'] as List? ?? const [];
      final assignedDays = v['assigned_days'] as List? ?? const [];
      final daysCount = assignedDays.isNotEmpty
          ? assignedDays.length
          : (v['days_count'] as int? ?? 1);
      final exerciseCount = (v['exercise_count'] as int?) ?? exercises.length;

      result.add({
        'id': v['id'],
        'name': name,
        'days_count': daysCount,
        'exercise_count': exerciseCount,
      });
    }

    return result;
  }

  /// OI-538 Landing 3c: `recent_actions` = [CoachActionLog.entriesForSnapshot]
  /// (newest first), or null when it is empty (the key is then omitted).
  List<Map<String, dynamic>>? _getRecentActions() {
    final entries = CoachActionLog.entriesForSnapshot();
    return entries.isEmpty ? null : entries;
  }

  /// OI-538 Landing 3b (N6): the week Home's strip draws (`stripWeek`, the
  /// same rows and the same rule): `planned_this_week` = the days drawn as
  /// training days (done, planned or missed), `completed_this_week` = the days
  /// drawn done, `completed_today` = today drawn done. No invented 4 for an
  /// empty week. `today_exercises` stays a raw fact (today's logged names).
  Map<String, dynamic> _getThisWeekWorkouts() {
    final week = stripWeek(
        WorkoutScheduleService.instance.getScheduleForDate, nowWall(),
        heldDay: UnfinishedWorkoutStore.heldDay());
    final todayStr = istTodayStr();

    final exerciseNames = <String>[];
    for (final entry in _hive.workoutBox.toMap().entries) {
      if (!entry.key.toString().startsWith('exlog_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      if (raw['date'] == todayStr) {
        exerciseNames.add(raw['exercise_name'] as String? ?? '');
      }
    }

    return {
      'completed_this_week':
          week.where((d) => d.status == CalendarDayStatus.completed).length,
      'planned_this_week':
          week.where((d) => isStripTrainingDay(d.status)).length,
      'completed_today': week.any(
          (d) => d.isToday && d.status == CalendarDayStatus.completed),
      'today_exercises': exerciseNames.take(5).toList(),
    };
  }

  int? _getTodaySteps() {
    final steps = todayStepsOf(_hive.healthBox.values, istTodayStr());
    return stepsAreKnown(steps: steps, syncOn: HealthSyncService.isEnabled())
        ? steps
        : null;
  }

  List<Map<String, dynamic>> _getStepHistory({int days = 7}) {
    final healthBox = _hive.healthBox;
    final result = <Map<String, dynamic>>[];

    for (int i = 0; i < days; i++) {
      // OI-494: the wall instant; istDateStr applies the IST shift once.
      final d = nowWall().subtract(Duration(days: i));
      final dateStr = istDateStr(d);
      final raw = healthBox.get('step_$dateStr');
      if (raw is Map) {
        final log = Map<String, dynamic>.from(raw);
        if (log['type'] == 'step_log') {
          result.add({
            'date': dateStr,
            'steps': (log['steps'] as num?)?.toInt() ?? 0,
          });
        }
      }
    }

    return result;
  }

  /// OI-538 Landing 3b (N4): today's totals as the Nutrition screens sum them
  /// (`totalMacrosForDate`: every row dated today but a saved meal), each
  /// rounded; the fiber target is the Nutrition tab's rule.
  Map<String, dynamic> _getTodayNutrition(Map<dynamic, dynamic> profile) {
    final todayStr = istTodayStr();
    final totals = NutritionReadService.instance.totalMacrosForDate(nowWall());

    final healthBox = _hive.healthBox;
    final waterData = healthBox.get('water_ml_$todayStr');
    final waterMl = (waterData is int)
        ? waterData
        : (waterData is Map)
            ? ((waterData['total_ml'] as num?)?.toInt() ?? 0)
            : 0;

    // A raw fact: the label of today's urine-colour log, as stored.
    final urineData = healthBox.get('urine_color_$todayStr');
    String? urineStatus;
    if (urineData is Map) {
      urineStatus = urineData['label'] as String?;
    }

    return {
      'calories_logged': totals['calories']!.round(),
      'protein_g': totals['protein']!.round(),
      'carbs_g': totals['carbs']!.round(),
      'fat_g': totals['fat']!.round(),
      'fiber_g': totals['fiber']!.round(),
      'fiber_target_g': fiberTargetOf(profile).round(),
      'water_ml': waterMl,
      'urine_status': ?urineStatus,
    };
  }

  /// OI-538 Landing 3b (N4): TODAY'S MEALS as the card shows them: the rows
  /// `totalMacrosForDate` counts (dated today, not a saved meal), each under
  /// the card's slot (`mealCardSlotOf`; a meal with no type is a snack, as on
  /// the card), each value rounded as the card rounds it. Slot `snack` is
  /// sent as `snacks`, the key's existing word.
  List<Map<String, dynamic>> _getMealsToday() {
    const slotOrder = ['breakfast', 'lunch', 'dinner', 'snack'];
    final bySlot = <String, List<Map<String, dynamic>>>{};

    for (final log
        in NutritionReadService.instance.loggedRowsForDate(nowWall())) {
      // Step 6d-iii (docs/plans/coach-unknown-marker.md): the ENTRY marker of
      // a value the user left blank (6d-i), so the coach can say the number
      // leaves it out. Never the items' markers: an Edit Macros that states a
      // value clears the entry key on purpose. Absent when empty, so a day
      // with no marked meal is byte-identical to before.
      final unknown = normalizeUnknownFields(log[kEntryUnknownKey]);
      bySlot.putIfAbsent(mealCardSlotOf(log), () => []).add({
        // OI-493: the writer keeps names in items[] (never a top-level
        // food_name), so this read every meal as "Unknown".
        'name': NutritionReadService.shortMealDisplayName(log),
        'kcal': (log['total_calories'] as num?)?.round() ?? 0,
        'protein_g': (log['total_protein'] as num?)?.round() ?? 0,
        'carbs_g': (log['total_carbs'] as num?)?.round() ?? 0,
        'fat_g': (log['total_fat'] as num?)?.round() ?? 0,
        if (unknown.isNotEmpty) 'unknown_fields': unknown,
      });
    }

    final result = <Map<String, dynamic>>[];
    for (final slot in slotOrder) {
      final rows = bySlot[slot];
      if (rows == null || rows.isEmpty) continue;
      var totalK = 0;
      var totalP = 0;
      for (final r in rows) {
        totalK += (r['kcal'] as int);
        totalP += (r['protein_g'] as int);
      }
      result.add({
        'slot': slot == 'snack' ? 'snacks' : slot,
        'items': rows,
        'total_kcal': totalK,
        'total_protein_g': totalP,
      });
    }
    return result;
  }

  /// OI-538 Landing 3b (N4): each of the last 7 IST days as the Nutrition
  /// screens total it (`totalMacrosForDate`), rounded once; today's bucket
  /// therefore equals `today_nutrition`.
  List<Map<String, dynamic>> _getNutritionTrend7d() {
    final now = nowWall();
    return [
      for (var i = 0; i < 7; i++)
        () {
          final day = now.subtract(Duration(days: i));
          final t = NutritionReadService.instance.totalMacrosForDate(day);
          return <String, dynamic>{
            'date': istDateStr(day),
            'calories': t['calories']!.round(),
            'protein_g': t['protein']!.round(),
            'carbs_g': t['carbs']!.round(),
            'fat_g': t['fat']!.round(),
            'fiber_g': t['fiber']!.round(),
          };
        }(),
    ];
  }

  /// OI-538 4e-ii-a2-ii-b: the snapshot's `weight_trend` by the app's ONE
  /// weight-change rule (Nutrition History's; `weightChangeOver` over every
  /// device weigh-in, so the anchor may be of any age) for the 90 IST days
  /// ending today. Keys in this order: `change` (the whole statement,
  /// [weightChangeLine], first so a trim's map halving keeps it), `change_kg`,
  /// `since` (the day the change is measured from), `entries` (the period's
  /// weigh-ins, one per day, oldest first). No change (one weigh-in in the
  /// period and none before it): `{entries}` only. None in the period: null.
  Map<String, dynamic>? _weightTrendBlock(DateTime now) {
    final ins = deviceWeighIns(_hive.healthBox.toMap());
    final from = istDateStr(now.subtract(const Duration(days: 89)));
    final to = istDateStr(now);
    final inPeriod = [
      for (final e in ins)
        if (e.$1.compareTo(from) >= 0 && e.$1.compareTo(to) <= 0) e,
    ];
    if (inPeriod.isEmpty) return null;
    final wc = weightChangeOver(ins, from, to, keyLength: 10);
    return {
      if (wc != null) ...{
        'change': weightChangeLine(wc),
        'change_kg': roundChange(wc.change),
        'since': wc.fromKey,
      },
      'entries': [
        for (final (day, kg) in inPeriod) {'date': day, 'weight_kg': kg},
      ],
    };
  }

  /// OI-538 Landing 3b (N9): the last two entries of the ONE weigh-in list
  /// Home's chart draws (`weightEntriesOf`): `current_kg` is the chart's
  /// latest point, `previous_kg` the one before it.
  Map<String, dynamic> _getLatestWeight() {
    final entries = weightEntriesOf(_hive.healthBox.toMap());
    final n = entries.length;
    return {
      'current_kg': n > 0 ? entries[n - 1].weight : 0,
      'previous_kg': n > 1 ? entries[n - 2].weight : 0,
      'date': n > 0 ? entries[n - 1].date : '',
    };
  }

  /// OI-538 Landing 3b (N5): the PR list Home and Train show
  /// (`loadAllExercisePRs`, newest day first), up to 8, each with the value
  /// as the card prints it (`formattedValue`: kg, reps, time or km) and the
  /// day it was set. `date` is omitted for a PR with no resolvable day (the
  /// reader's `DateTime(2020)` stand-in).
  List<Map<String, dynamic>> _getPersonalRecords() {
    String two(int v) => v.toString().padLeft(2, '0');
    return [
      for (final pr in WorkoutRepository.instance.loadAllExercisePRs().take(8))
        {
          'exercise': pr.exerciseName,
          'value': pr.formattedValue,
          if (pr.date != DateTime(2020))
            'date':
                '${pr.date.year}-${two(pr.date.month)}-${two(pr.date.day)}',
        },
    ];
  }

  List<String> _getCoachNotices() {
    try {
      final insights = PatternDetector.instance.analyze();
      return insights
          .where((i) => i.severity != InsightSeverity.low)
          .map((i) => i.coachNotice)
          .take(5)
          .toList();
    } catch (e) {
      debugPrint('[AiSnapshotBuilder._getCoachNotices] $e');
      return [];
    }
  }

  List<String> _getCoachingNotes() {
    final notes = _hive.coachBox.get('coaching_notes');
    if (notes is Map) {
      final notesList = notes['notes'] as List?;
      if (notesList != null) {
        return notesList.cast<String>().toList();
      }
    }
    return [];
  }

  Map<String, dynamic>? _getCoachMemoryForContext() {
    try {
      return coachMemoryForContext(CoachMemory.readFromBox(_hive.coachBox));
    } catch (e) {
      debugPrint('[AiSnapshotBuilder] coach_memory read failed: $e');
      return null;
    }
  }

  /// The `coach_memory` object the snapshot sends the coach: the WHOLE row as this device holds it (no hand-picked
  /// field list). The retired plateau score (OI-538 Landing 4d-i, removed by OI-606) is not a `CoachMemory` field, so
  /// an old Hive copy that still holds the key loses it in `fromJson` and `toJson` cannot send it. `null` for no row
  /// or private mode.
  @visibleForTesting
  static Map<String, dynamic>? coachMemoryForContext(CoachMemory? mem) {
    if (mem == null || mem.privateMode) return null;
    return mem.toJson();
  }

  String _getFitnessSummary() {
    return _hive.coachBox.get('fitness_summary') as String? ?? '';
  }

  // ── Anti-fabrication grounding helpers (APK Test #4 / A3) ────────────────

  Map<String, dynamic> _computeDataWindowGrounding() {
    final box = _hive.workoutBox;
    final wlogKeys =
        box.keys.where((k) => k.toString().startsWith('wlog_')).toList();

    if (wlogKeys.isEmpty) {
      return {
        'data_window_days': 0,
        'first_workout_date': null,
        'workout_logs_count': 0,
      };
    }

    DateTime? earliestDate;
    for (final key in wlogKeys) {
      final log = box.get(key);
      if (log is! Map) continue;
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;
      if (earliestDate == null || date.isBefore(earliestDate)) {
        earliestDate = date;
      }
    }

    if (earliestDate == null) {
      return {
        'data_window_days': 0,
        'first_workout_date': null,
        'workout_logs_count': wlogKeys.length,
      };
    }

    final daysSince = DateTime.now().difference(earliestDate).inDays;
    return {
      'data_window_days': daysSince,
      'first_workout_date': istDateStr(earliestDate),
      'workout_logs_count': wlogKeys.length,
    };
  }

  int _countNutritionLogsLast7Days() {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    int count = 0;
    for (final key in _hive.nutritionBox.keys) {
      if (!key.toString().startsWith('nlog_')) continue;
      final log = _hive.nutritionBox.get(key);
      if (log is! Map) continue;
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null || date.isBefore(cutoff)) continue;
      count++;
    }
    return count;
  }

  // ── Workout schedule snapshot helpers ────────────────────────────────────

  Map<String, dynamic>? _getTodayWorkout(DevicePrFlags prFlags) {
    // OI-538 Landing 3b (N10): the wall-clock seam, as Home and the strip.
    final today = istDateStr(nowWall());
    return _buildWorkoutSnapshotForDate(today, prFlags);
  }

  String? _topLevelTodayWorkoutName() {
    // Reads only the day's name: no PR read (`unavailable`).
    final tw = _getTodayWorkout(DevicePrFlags.unavailable);
    if (tw == null) return null;
    final name = tw['workout_name'] as String?;
    if (name != null && name.isNotEmpty) return name;
    return tw['type'] as String?;
  }

  dynamic _topLevelRecentPrField(String field, Map<String, dynamic> summary) {
    final recent = summary['recent_prs'];
    if (recent is! List || recent.isEmpty) return null;
    final first = recent.first;
    if (first is! Map) return null;
    if (field == 'exercise_name') {
      return first['exercise_name'] ?? first['exercise'] ?? first['name'];
    }
    if (field == 'weight_kg') {
      return first['weight_kg'] ?? first['weight'] ?? first['bestValue'];
    }
    return first[field];
  }

  /// OI-538 Landing 3b (N4): yesterday's total as the Nutrition screens sum
  /// it (`totalMacrosForDate`, which skips a saved meal), rounded.
  int _topLevelYesterdayCalories() =>
      NutritionReadService.instance
          .totalMacrosForDate(nowWall().subtract(const Duration(days: 1)))['calories']!
          .round();

  Map<String, dynamic>? _getYesterdayWorkout(DevicePrFlags prFlags) {
    final yesterday =
        istDateStr(nowWall().subtract(const Duration(days: 1)));
    return _buildWorkoutSnapshotForDate(yesterday, prFlags);
  }

  Map<String, dynamic>? _buildWorkoutSnapshotForDate(
      String dateStr, DevicePrFlags prFlags) {
    final schedule = _hive.workoutBox.get('schedule_$dateStr');
    if (schedule is! Map) return null;

    final logIndex = _hive.workoutBox.get('exercise_log_index_$dateStr');
    final logged = <Map<String, dynamic>>[];
    if (logIndex is List) {
      for (final key in logIndex) {
        final raw = _hive.workoutBox.get(key);
        if (raw is! Map) continue;
        logged.add(snapshotLoggedExercise(
          Map<String, dynamic>.from(raw),
          cardioFields:
              _hive.configBox.get('disable_snapshot_cardio_fields') != true,
          // OI-538 4e-i-b2a-ii: the rule's answer for this key (never the
          // stored flag, also for a key the rule did not see); unavailable,
          // null (no `is_pr` key).
          isPr: prFlags.ruleOn
              ? (prFlags.byKey[key.toString()]?.isPr ?? false)
              : null,
        ));
      }
    }

    // Unit 1 (coach-completion-tap-card) — completion counts so the coach can
    // narrate "3 of 5 down" and never nag a genuine in-progress day. Counts
    // planned `exercises[]` ONLY (warmup / cooldown / finisher optional,
    // mirroring the app's Finish + the dispatcher's all-logged backstop).
    // Swap-tolerant: a planned exercise counts as logged if EITHER its current
    // name OR its `swapped_from` name has an exlog row for this date.
    // Coach workout parity 1b: the ONE swap-tolerant count
    // (`loggedPlannedExerciseCount`), shared with the backstop, the chat card
    // and Train, so the coach's "3 of 5" can never disagree with them.
    final totalPlanned = plannedExercisesOf(schedule).length;
    final scheduleDate = utcDateFromIstDateStr(dateStr);
    final totalLogged = scheduleDate == null
        ? 0
        : loggedPlannedExerciseCount(scheduleDate, schedule);
    // finding-4 — require totalPlanned > 0. A plan-less day (empty exercises[])
    // is NOT "all logged": with nothing planned there is no "done" to derive,
    // and the dispatcher no longer vacuously auto-completes it. Reporting
    // all_logged:false keeps the coach from narrating a plan-less day as
    // finished (it stays a tap-to-complete decision).
    final allLogged = totalPlanned > 0 && totalLogged >= totalPlanned;

    final row = Map<String, dynamic>.from(schedule);
    return {
      'type':
          (schedule['type'] ?? schedule['workout_name'] ?? 'UNKNOWN') as String,
      'status': (schedule['status'] ?? 'pending') as String,
      // OI-538 Landing 3a (S1): the day's name by the app's own day-title rule
      // (`DaySwapCopy.titleOf`; `Rest day` for a rest row, rest hybrid
      // included). Null for a `moved` / `dropped` row, which the app reads as
      // no row (`getScheduleForDate`). `type` / `status` stay as they were:
      // server prompts read them.
      'name': WorkoutScheduleReadService.isTerminalScheduleRow(
              row['status'] as String?)
          ? null
          : DaySwapCopy.titleOf(row),
      'exercises': logged,
      'today_workout_completion': {
        'total_planned': totalPlanned,
        'total_logged': totalLogged,
        'all_logged': allLogged,
      },
    };
  }

  /// One `exlog_*` row as the coach sees it in `today_workout` /
  /// `yesterday_workout.exercises[]`.
  ///
  /// OI-389 D4 (founder yes, 2026-10-23): a cardio or distance row also carries
  /// `duration_min` (one decimal, 750 s → 12.5, matching the screen) and
  /// `distance_km`, read through [WorkoutReadService.aggregateDurationSeconds] /
  /// [WorkoutReadService.aggregateDistanceKm], plus `top_set_weight_kg` for
  /// distance; each is omitted when 0. Such a row's `sets` and weight read the
  /// same set list as the aggregates. [cardioFields] false (kill switch
  /// `disable_snapshot_cardio_fields`, no in-app writer: set by debug tooling)
  /// returns the pre-D4 map byte-identically.
  ///
  /// [isPr] (OI-538 4e-i-b2a-ii) is the app's PR rule for this row, resolved
  /// by the caller, which holds the Hive key; null (the rule unreadable, or a
  /// caller with no key) leaves `is_pr` out (4e-i-b3-ii-a: never the row's
  /// stored flag; an unreadable rule claims nothing).
  @visibleForTesting
  static Map<String, dynamic> snapshotLoggedExercise(
    Map<String, dynamic> log, {
    required bool cardioFields,
    bool? isPr,
  }) {
    final sets = (log['sets'] as List?) ?? const [];
    final totalReps = sets.fold<int>(
      0,
      (a, s) => a + (((s is Map ? s['reps'] : null) as num?)?.toInt() ?? 0),
    );
    final loggingType = log['logging_type'] as String?;
    final isWeighted =
        loggingType == 'weight_reps' || loggingType == 'weighted_bodyweight';
    // OI-731: on an assisted lift the hardest set has the LEAST help above 0.
    final assisted = isWeighted && isAssistedLift('${log['exercise_name']}');
    double topWeightOf() => sets
        .map((s) =>
            (((s is Map ? s['weight_kg'] : null) as num?) ?? 0).toDouble())
        .fold<double>(
            0,
            (a, b) => assisted
                ? (b > 0 && (a == 0 || b < a) ? b : a)
                : (b > a ? b : a));
    final cardio = cardioFields &&
        (loggingType == 'cardio' || loggingType == 'distance');
    final secs =
        cardio ? WorkoutReadService.aggregateDurationSeconds(log) ?? 0 : 0;
    final durationMin = (secs / 6).round() / 10;
    final km = cardio ? WorkoutReadService.aggregateDistanceKm(log) : 0.0;
    // A cardio / distance row reads its sets the way the aggregates do
    // (perSetList: the longer of sets[] / sets_detail[]), so a legacy
    // sets_detail-only row never shows km with 0 sets (B-pass c1e011 F1).
    final distanceWeight = cardio && loggingType == 'distance'
        ? WorkoutReadService.perSetList(log)
            .map((s) => ((s['weight_kg'] as num?) ?? 0).toDouble())
            .fold<double>(0, (a, b) => b > a ? b : a)
        : 0.0;
    final double? topWeight = isWeighted
        ? topWeightOf()
        : (distanceWeight > 0 ? distanceWeight : null);
    return {
      'name': log['exercise_name'] ?? 'Unknown',
      'sets': cardio
          ? WorkoutReadService.aggregateSetCount(log)
          : sets.length,
      'reps_total': totalReps,
      // A non-finite weight or distance (a value past double range, or a
      // distance sum that overflows) is omitted: `jsonEncode` throws on one,
      // which failed the whole snapshot (found while planning OI-538
      // 4e-i-b2a-ii, v6.2).
      'top_set_weight_kg': ?(topWeight != null && topWeight.isFinite
          ? topWeight
          : null),
      if (assisted)
        'top_set_weight_note': "the machine's help in kg: less is harder",
      'logging_type': loggingType,
      'is_pr': ?isPr,
      if (durationMin > 0) 'duration_min': durationMin,
      if (km > 0 && km.isFinite) 'distance_km': km,
    };
  }

  List<Map<String, dynamic>> _getWeekLookahead() {
    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final today = istTodayStr();
    // ActiveWorkoutPersistence never persists a DATE (checked
    // active_workout_persistence.dart in full) — its mere presence means
    // TODAY has a live in-progress session. Narrower than the Riverpod
    // inProgressDateOf this file cannot reach (plain class, no Ref), but
    // sufficient for a display-only hint (spec §5.8 — this is not the
    // engine's own gate, which re-checks everything at apply time).
    final inProgressDate =
        ActiveWorkoutPersistence.readState() != null ? today : null;
    final weekStateCache = <String, List<DaySwapDayState>>{};
    List<DaySwapDayState> statesFor(String date) => weekStateCache.putIfAbsent(
        DaySwapRules.mondayOf(date),
        // ignore: deprecated_member_use
        () => SwapService.instance
            .weekStates(date, inProgressDate: inProgressDate));

    final results = <Map<String, dynamic>>[];
    for (int i = 0; i < 7; i++) {
      // nowWall() (not DateTime.now()) so the dev-panel / year-sim / test
      // clock override (ist_date.dart) is honored — this loop must stay in
      // lockstep with istTodayStr() above and with SwapService.weekStates'
      // own istTodayStr()-derived "today", or the lookahead and its
      // can_swap/swap_block annotations would disagree about what "today" is.
      final date = nowWall().add(Duration(days: i));
      final dateStr = istDateStr(date);
      final dayLabel = dayNames[(istDateOf(date).weekday - 1) % 7];
      final rawSchedule = _hive.workoutBox.get('schedule_$dateStr');
      final row =
          rawSchedule is Map ? Map<String, dynamic>.from(rawSchedule) : null;
      final state = statesFor(dateStr).firstWhere(
          (d) => d.date == dateStr,
          orElse: () => DaySwapDayState(
              date: dateStr,
              row: row,
              lock: DaySwapRefusal.noRow,
              isMoved: false,
              title: ''));
      // Conditional map-literal element (not a `map['swap_block'] = ...`
      // bracket-index write) — Gate 19 (check_hive_map_field_drift.dart)
      // greps the whole file for `['field']` bracket-index syntax once it
      // sees an unrelated exlog_*/nlog_*/wlog_* Hive-key pattern anywhere in
      // it (this file has several, for genuinely unrelated reads), and a
      // bracket-index write here false-positived as if it read one of those
      // Hive maps. This `entry` is a plain output map this method builds —
      // not a value pulled out of any Hive box.
      final entry = <String, dynamic>{
        'day': dayLabel,
        'date': dateStr,
        'type': row != null
            ? (row['type'] ?? row['workout_name'] ?? 'UNKNOWN') as String
            : 'REST',
        'status': row != null ? (row['status'] ?? 'pending') as String : 'rest',
        // OI-538 Landing 3a (S3): a `moved` / `dropped` row has no name (the
        // app reads that day as empty); every other key is unchanged.
        'name': row == null
            ? DaySwapCopy.restDay
            : (WorkoutScheduleReadService.isTerminalScheduleRow(
                    row['status'] as String?)
                ? null
                : DaySwapCopy.titleOf(row)),
        'can_swap': state.movable,
        'week_start': DaySwapRules.mondayOf(dateStr),
        if (!state.movable && state.lock != null)
          'swap_block': state.lock!.code,
      };
      results.add(entry);
    }
    return results;
  }

  /// Top-level `swaps_left` map — `{<IST Monday>: <swaps left>}` for every
  /// week [_getWeekLookahead] touches (spec §5.8:535 — the SoT for this key's
  /// name; a coordinator-dispatch text calling it `day_swaps` was drift,
  /// corrected 2026-09-27). Recomputes the date range independently rather
  /// than threading `_getWeekLookahead`'s own output through the snapshot
  /// literal (design decision 4).
  Map<String, int> _getSwapsLeftForLookahead(bool isPro) {
    final weekStarts = <String>{};
    for (int i = 0; i < 7; i++) {
      weekStarts.add(
          DaySwapRules.mondayOf(istDateStr(nowWall().add(Duration(days: i)))));
    }
    return {
      for (final w in weekStarts)
        w: DaySwapAllowance.instance.current(w, isPro: isPro).left,
    };
  }

  /// Piece B: `{days_since_last_workout, current_phase, phase_started_on,
  /// blank_gap_days_before_phase, missed_days_in_phase, lapsed}` when
  /// the user shows a lapse (>= 14 days since the last workout, or a blank gap
  /// before the current phase), else null (key omitted).
  Map<String, dynamic>? _getPlanStatus() {
    if (!lapseGapPolicyEnabled) return null;
    try {
      final facts = WorkoutScheduleReadService.instance.lapseFacts();
      // Cheap read first: the progress row's last_workout_date. Only an account
      // without one falls back to the full-box scan.
      final progressRow = (_hive.userBox.get('progress') as Map?) ?? const {};
      final lastDay = DateTime.tryParse(
          progressRow['last_workout_date']?.toString() ?? '');
      final nowDay0 = nowWall();
      final since = lastDay != null
          ? DateTime(nowDay0.year, nowDay0.month, nowDay0.day)
              .difference(DateTime(lastDay.year, lastDay.month, lastDay.day))
              .inDays
          : WorkoutRepository.instance.getDaysSinceLastWorkout();
      final start = WorkoutScheduleReadService.instance.getPlanStartDate();
      // A blank gap before the phase only counts while the user has NOT trained
      // since the phase began; once they resume, only a fresh >= 14 day idle
      // spell keeps the fact. (The gap is a property of the past, not a state.)
      final nowDay = nowWall();
      final sinceStart = start == null
          ? 0
          : DateTime(nowDay.year, nowDay.month, nowDay.day)
              .difference(DateTime(start.year, start.month, start.day))
              .inDays;
      final notTrainedInPhase = since < 0 || since > sinceStart;
      final lapsed =
          (facts.blankGapBeforePlan >= kMinBlankGapDaysForFreezeReset &&
              notTrainedInPhase) || since >= 14;
      if (!lapsed) return null;
      final progress = (_hive.userBox.get('progress') as Map?) ?? const {};
      return {
        if (since >= 0) 'days_since_last_workout': since,
        'current_phase': (progress['current_phase'] as int?) ?? 1,
        if (start != null) 'phase_started_on': formatDateKey(start),
        'blank_gap_days_before_phase': facts.blankGapBeforePlan,
        'missed_days_in_phase': facts.missedInPhase,
        'lapsed': true,
      };
    } catch (e) {
      debugPrint('[AiSnapshotBuilder._getPlanStatus] $e');
      return null;
    }
  }

  String _homeWeekLabel() {
    final id = WorkoutScheduleService.instance.weekIdentity();
    return homeWeekSegment(
        holdOrdinal: id.holdOrdinal, weekInPhase: id.weekInPhase);
  }

  Map<String, dynamic> _getCurrentPlanSummary() {
    final progress = (_hive.userBox.get('progress') as Map?) ?? const {};
    final profile = (_hive.userBox.get('profile') as Map?) ?? const {};

    final phase = (progress['current_phase'] as int?) ?? 1;
    // Program week (1..12), matching the `progress.current_week` emission above,
    // so the coach never sees two different week numbers in one snapshot. The
    // frozen Hive `current_week` (always 1) is NOT read here anymore. Kill-switch
    // `disable_program_week_projection` (default-ON) restores it. Diagnose 2026-07-21.
    final week =
        _hive.configBox.get('disable_program_week_projection') == true
            ? ((progress['current_week'] as int?) ?? 1)
            : WorkoutScheduleService.instance.getProgramWeek(phase);
    final daysPerWeek = (profile['days_per_week'] as int?) ?? 4;

    // OI-538 Landing 3a (S2): the DISTINCT sessions of the next 7 IST days,
    // a day kept exactly when Home's week strip draws it as a training day
    // (`calendarDayStatusOf` on the row `getScheduleForDate` returns, so a
    // `moved` / `dropped` row, a rest hybrid and a `pending` row are left out).
    // One entry per day name (`DaySwapCopy.titleOf`), in first-date order. An
    // exercise's name is the writers' key `exercise_name`
    // (`PlannedExercise.toMap`, `TemplateService._normalizeExercises`), read as
    // the template service reads it; it read `name` before and was always null.
    // One session per distinct day: the same title AND the same exercise
    // list (B-pass 3a: two days titled alike with different exercises, e.g.
    // two templates both named "Upper", are two sessions, so neither day's
    // list is lost). Each session's date list is held by that key, so a
    // repeat day appends to the same list the entry carries.
    final weeklySessionsMap = <String, Map<String, dynamic>>{};
    final sessionDates = <String, List<String>>{};
    for (int i = 0; i < 7; i++) {
      final date = nowWall().add(Duration(days: i));
      final row = WorkoutScheduleService.instance.getScheduleForDate(date);
      final status = calendarDayStatusOf(row, isPast: false, isToday: i == 0);
      if (row == null || !isStripTrainingDay(status)) continue;
      final dateStr = istDateStr(date);
      final name = DaySwapCopy.titleOf(row);
      final exercises = ((row['exercises'] as List?) ?? const [])
          .whereType<Map>()
          .map((ex) => <String, dynamic>{
                // Both schedule writers and the restore store
                // `exercise_name`; `name` is read only for a legacy row, as
                // the template service reads it.
                'name': ex['exercise_name'] ?? ex['name'],
                'sets': ex['sets'],
                // A time says its unit: the coach's template stores "45" for a
                // hold and "10" for a run (OI-759). A distance is said in the
                // app's unit (OI-760).
                'reps': switch (ex['logging_type']) {
                  'timed' || 'cardio' || 'distance' => plannedRepsText(
                      ex['logging_type'] as String, '${ex['reps'] ?? ''}'),
                  _ => ex['reps'],
                },
              })
          .toList();
      final key = jsonEncode([name, exercises]);
      final seenDates = sessionDates[key];
      if (seenDates != null) {
        seenDates.add(dateStr);
        continue;
      }
      weeklySessionsMap[key] = <String, dynamic>{
        'name': name,
        'dates': sessionDates[key] = <String>[dateStr],
        'exercises': exercises,
      };
    }

    return {
      'phase': phase,
      'week': week,
      'days_per_week': daysPerWeek,
      'weekly_sessions': weeklySessionsMap.values.toList(),
    };
  }

  // ── Sleep, water, freezes, subscription, rank, cadence, ETA ──────────────

  List<Map<String, dynamic>> _getSleep7d() {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    return [
      for (final MapEntry(key: day, value: hours)
          in HealthReadService.instance.sleepHoursByDay().entries)
        if (!DateTime.parse(day).isBefore(cutoff)) {'date': day, 'hours': hours},
    ];
  }

  List<Map<String, dynamic>> _getWater7d() {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    final results = <Map<String, dynamic>>[];
    for (final key in _hive.healthBox.keys) {
      if (!key.toString().startsWith('water_ml_')) continue;
      final datePart = key.toString().substring('water_ml_'.length);
      final date = DateTime.tryParse(datePart);
      if (date == null || date.isBefore(cutoff)) continue;
      final raw = _hive.healthBox.get(key);
      final ml = (raw is int)
          ? raw
          : (raw is Map)
              ? ((raw['total_ml'] as num?)?.toInt() ?? 0)
              : 0;
      results.add({'date': datePart, 'ml': ml});
    }
    results.sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    return results;
  }

  String? _getStreakFreezesRefillDate() {
    final progress = _hive.userBox.get('progress') as Map?;
    return progress?['streak_freezes_last_refill'] as String?;
  }

  Map<String, dynamic> _getSubscriptionState(bool isPro) {
    final sub = SubscriptionService.instance;
    final mode = PurchaseMode.current;
    // OI-519 (hermes seat 1): all three fields through the service's
    // MigratedKey readers (the per-user box first). The raw configBox read of
    // `expiresAt` / `plan` came back null once a session was open, next to a
    // real `auto_renew`.
    return {
      'tier': isPro ? 'pro' : 'free',
      'expires_at': sub.expiresAt?.toIso8601String(),
      'plan': sub.currentPlan,
      // OI-519: the old read of config key `auto_renew` had no writer (always
      // false). The real value is the Play row's auto-renew flag.
      'auto_renew': SubscriptionService.instance.proAutoRenews,
      // OI-538 Landing 3b (N7): what this build sells (`none` = no purchase
      // UI at all), and, where it sells through Razorpay, the list prices the
      // paywall starts from (before any promo code). Nested here: the server
      // replaces `subscription` whole, so an absent price never lingers.
      'purchase_mode': mode.wireName,
      if (mode == PurchaseMode.razorpay)
        'list_price_inr': {
          'monthly': AppConstants.monthlyPriceInr,
          'yearly': AppConstants.yearlyPriceInr,
        },
    };
  }

  Map<String, dynamic> _getCurrentRankFromLadder() {
    // OI-231 (hygiene half): route through the canonical RankService reader
    // instead of duplicating its Hive read directly (rank_monotonic_current_code
    // SoT). Also fixes a dead field: this used to read Hive key
    // `current_rank_earned_at`, which nothing has ever written — the real
    // writer (rank_service.dart evaluateAndPromote) uses
    // `current_rank_achieved_at`, which is what getCurrentRank() reads.
    // OI-538 Landing 4b-ii-a: the workout count is the rank rule's own
    // (`totalWorkoutsDone()`, the Profile number), not a `wlog_` key count.
    final current = RankService.instance.getCurrentRank();
    return {
      'code': current.entry.code,
      'display': current.entry.displayName,
      'earned_at': current.achievedAt?.toIso8601String(),
      'total_workouts': RankService.instance.totalWorkoutsDone(),
    };
  }

  /// The pair the snapshot sends when the rank view could not be read: never
  /// `null` (that means "top rank").
  static const Map<String, dynamic> _rankReadFailed = {
    'inputs_not_ready': 'read_failed',
  };

  /// `next_rank` (OI-538 Landing 4b-ii-a, plan "4b-ii-a normative spec"):
  /// the next rung, the gates that apply to it (`requirements` / `remaining`
  /// carry exactly the keys whose gate is set) and what binds. The time and
  /// the not-ready flag live in [etaNextPromotionOf] only (both maps are
  /// never trimmed, so repeating them only spent the kept-set budget). Null
  /// only for the top rank; a read failure sends `{inputs_not_ready:
  /// 'read_failed'}`.
  @visibleForTesting
  static Map<String, dynamic>? nextRankSnapshotOf(NextRankView view) {
    switch (view) {
      case NextRankTop():
        return null;
      case NextRankFailed():
        return Map<String, dynamic>.of(_rankReadFailed);
      case NextRankReady():
        final gate = kRankGates[view.entry.code];
        final reqs = <String, int>{};
        final current = <String, int>{};
        if ((gate?.totalWorkoutsAtLeast ?? 0) > 0) {
          reqs['workouts'] = gate!.totalWorkoutsAtLeast!;
          current['workouts'] = view.totalWorkouts;
        }
        if ((gate?.streakAtLeast ?? 0) > 0) {
          reqs['streak_days'] = gate!.streakAtLeast!;
          current['streak_days'] = view.streak;
        }
        if ((gate?.minWeeksSinceSignup ?? 0) > 0) {
          reqs['weeks'] = gate!.minWeeksSinceSignup!;
          current['weeks'] = view.walkWeeks;
        }
        if ((gate?.deploymentsCompleteAtLeast ?? 0) > 0) {
          reqs['deployments'] = gate!.deploymentsCompleteAtLeast!;
          current['deployments'] = view.deployments;
        }
        final remaining = <String, int>{
          for (final e in reqs.entries)
            e.key: (e.value - current[e.key]!).clamp(0, e.value),
        };
        return {
          'code': view.entry.code,
          'display': view.entry.displayName,
          'requirements': Map<String, dynamic>.from(reqs),
          'current_state': {
            'workouts': view.totalWorkouts,
            'weeks': view.weeks,
          },
          'remaining': remaining,
          'binding_constraint': view.bindingConstraint,
        };
    }
  }

  /// `eta_next_promotion` (OI-538 Landing 4b-ii-a): the chip's days to the
  /// next rank ([nextRankEta]; null when weeks and streak are met),
  /// `days_capped: true` only when the number is the 365 cap, the rule's other
  /// open gates (`other_gates_open`, first), and `inputs_not_ready`: null when
  /// the app's promotion write guard does not hold, else why
  /// (`stamp_absent`, `restore_unsettled`, `read_failed`). Null only for the
  /// top rank.
  @visibleForTesting
  static Map<String, dynamic>? etaNextPromotionOf(NextRankView view) {
    switch (view) {
      case NextRankTop():
        return null;
      case NextRankFailed():
        return Map<String, dynamic>.of(_rankReadFailed);
      case NextRankReady():
        return {
          'other_gates_open': List<String>.of(view.otherGatesOpen),
          'days_until_eligible': view.daysUntilEligible,
          if (view.daysCapped) 'days_capped': true,
          'inputs_not_ready': view.inputsNotReadyReason,
        };
    }
  }

  /// Test seam: replaces the adherence read of `workout_adherence_4w` (a test
  /// makes it throw). Reset it in `tearDown`.
  @visibleForTesting
  static Map<String, int> Function()? debugWorkoutAdherence4w;

  /// The window of `workout_adherence_4w`, in days.
  static const int kSnapshotAdherenceDays = 28;

  /// `WorkoutRepository.getWorkoutAdherence` over [kSnapshotAdherenceDays];
  /// null when the read throws (the key is then omitted).
  Map<String, int>? _workoutAdherence4w() {
    try {
      final seam = debugWorkoutAdherence4w;
      if (seam != null) return seam();
      return WorkoutRepository.instance
          .getWorkoutAdherence(days: kSnapshotAdherenceDays);
    } catch (e) {
      debugPrint('[AiSnapshotBuilder] workout_adherence_4w unavailable: $e');
      return null;
    }
  }

  /// The profile's stored `days_per_week` (the app stores an int; the plan
  /// summary reads it as one), null when none is stored.
  int? _storedDaysPerWeek() {
    final profile = _hive.userBox.get('profile');
    final v = profile is Map ? profile['days_per_week'] : null;
    return v is int ? v : null;
  }

  double _computeWorkoutsPerWeekLast4Weeks() {
    final cutoff = DateTime.now().subtract(const Duration(days: 28));
    int count = 0;
    for (final key in _hive.workoutBox.keys) {
      if (!key.toString().startsWith('wlog_')) continue;
      final log = _hive.workoutBox.get(key);
      if (log is! Map) continue;
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null || date.isBefore(cutoff)) continue;
      count++;
    }
    return count / 4.0;
  }

  // ── Closeout snapshot-key helpers ─────────────────────────────────────────

  /// OI-538 4e-i-b2a-ii (plan v6 A): the app's PR rule over every exlog row,
  /// built once per [buildAiContext]. A box that cannot be read gives
  /// [DevicePrFlags.unavailable]: no PR key is sent.
  DevicePrFlags _snapshotPrFlags() => snapshotPrFlagsOf(
        build: debugPrFlagsBuildOverride ??
            () => prFlagDetailsOf(
                WorkoutReadService.keyedExlogRows(_hive.workoutBox).toList()),
      );

  /// Test seam (4e-i-b3-ii-a): replaces the rule's box read in
  /// [_snapshotPrFlags], so a test can make a whole [buildAiContext] see an
  /// unavailable rule (no box state makes only the rule's read throw).
  @visibleForTesting
  static Map<String, PrFlag> Function()? debugPrFlagsBuildOverride;

  /// The guard of [_snapshotPrFlags], pure so a test can make [build] throw
  /// (no box state makes only the rule's read throw: the same row breaks the
  /// PR list first). A throw gives [DevicePrFlags.unavailable] (never a
  /// rule with no flags, which would claim "no PR" everywhere).
  @visibleForTesting
  static DevicePrFlags snapshotPrFlagsOf({
    required Map<String, PrFlag> Function() build,
  }) {
    try {
      final builtAtMs = DateTime.now().millisecondsSinceEpoch;
      return DevicePrFlags(ruleOn: true, builtAtMs: builtAtMs, byKey: build());
    } catch (e) {
      debugPrint('[AiSnapshotBuilder] PR rule unavailable: $e');
      return DevicePrFlags.unavailable;
    }
  }

  /// The PR summary the coach and the morning push read (plan v6 D, v6.1,
  /// v6.2): the rule's flagged rows. Null when the rule is unavailable or the
  /// summary throws (4e-i-b3-ii-a): the builder then sends no PR summary key,
  /// so the server keeps the day's last good one (an empty summary would
  /// overwrite it and tell the coach "no PR").
  Map<String, dynamic>? _prTimelineSummary(DevicePrFlags prFlags) {
    if (!prFlags.ruleOn) return null;
    try {
      return _rulePrTimelineSummary(prFlags);
    } catch (e) {
      debugPrint('[AiSnapshotBuilder] PR summary unavailable: $e');
      return null;
    }
  }

  /// The guarded summary ([_prTimelineSummary]: null when unavailable or on a
  /// throw), for tests that pass hand-built flags.
  @visibleForTesting
  Map<String, dynamic>? prTimelineSummaryForTest(DevicePrFlags prFlags) =>
      _prTimelineSummary(prFlags);

  Map<String, dynamic> _rulePrTimelineSummary(DevicePrFlags prFlags) {
    final box = _hive.workoutBox;
    final totalPrs = countPrDays(prFlags.byKey.values);
    // name key -> (entry, day): the flagged row with the newest day; on the
    // same day the first unit by name, as the PR list picks (OI-761), then the
    // first walked. Its unit can be another than the PR list's; the entry says it.
    final newest = <String, ({Map<String, dynamic> entry, String day, String unit})>{};
    for (final key in box.keys) {
      final k = key.toString();
      if (!k.startsWith('exlog_')) continue;
      final flag = prFlags.byKey[k];
      final v = flag?.value;
      if (flag == null || !flag.isPr || v == null) continue;
      final raw = box.get(key);
      if (raw is! Map) continue;
      final row = Map<String, dynamic>.from(raw);
      final rawName = row['exercise_name'];
      final name = rawName is String ? rawName.trim() : '';
      if (name.isEmpty) continue;
      final day = exercisePrDayOfRow(row);
      if (day == null) continue;
      final nameKey = exercisePrNameKey(name);
      final cur = newest[nameKey];
      if (cur != null) {
        final byDay = cur.day.compareTo(day);
        final curUnit = cur.unit;
        if (byDay > 0 || byDay == 0 && v.unit.compareTo(curUnit) >= 0) continue;
      }
      final finite = v.value.isFinite;
      final weighted = v.loggingType == 'weight_reps' ||
          v.loggingType == 'weighted_bodyweight';
      newest[nameKey] = (
        day: day, unit: v.unit,
        entry: {
          'exercise': name,
          'set_date': day,
          'pr_value': finite ? v.value : null,
          'pr_unit': v.unit,
          'text': flag.text,
          'weight': weighted && finite ? v.value : null,
          'reps': finite ? exercisePrRepsAtValue(row, v.value) : null,
        },
      );
    }
    final ordered = newest.entries.toList()
      ..sort((a, b) {
        final byDay = b.value.day.compareTo(a.value.day);
        return byDay != 0 ? byDay : a.key.compareTo(b.key);
      });
    return {
      'total_prs': totalPrs,
      'recent_prs': [for (final e in ordered.take(5)) e.value.entry],
    };
  }

  /// OI-538 4e-i-b2a-ii (plan v6 E, v6.1): the app's PR rule over the rows
  /// of the exercises a coach question names, without copying the rest of
  /// the box. [detected] is `_detectExerciseName`'s lowercase name: the exact
  /// name key when the box holds one, else every name key containing it.
  @visibleForTesting
  List<Map<String, dynamic>> ruleExerciseHistoryForTest(String detected) =>
      _ruleExerciseHistory(detected);

  List<Map<String, dynamic>> _ruleExerciseHistory(String detected) {
    final box = _hive.workoutBox;
    final want = exercisePrNameKey(detected);
    String nameKeyOf(Object? raw) {
      if (raw is! Map) return '';
      final n = raw['exercise_name'];
      return exercisePrNameKey(n is String ? n : '');
    }

    final names = <String>{};
    for (final key in box.keys) {
      if (!key.toString().startsWith('exlog_')) continue;
      final nk = nameKeyOf(box.get(key));
      if (nk.isNotEmpty) names.add(nk);
    }
    final matched = names.contains(want)
        ? {want}
        : {for (final n in names) if (n.contains(want)) n};
    if (matched.isEmpty) return const [];

    final rows = <MapEntry<String, Map<String, dynamic>>>[];
    for (final key in box.keys) {
      final k = key.toString();
      if (!k.startsWith('exlog_')) continue;
      final raw = box.get(key);
      if (!matched.contains(nameKeyOf(raw))) continue;
      rows.add(MapEntry(k, Map<String, dynamic>.from(raw as Map)));
    }
    final details = prFlagDetailsOf(rows);
    final cutoff = istDateStr(nowWall().subtract(const Duration(days: 90)));

    // name key -> day -> the day's best valued row (first walked on a tie).
    final best =
        <String, Map<String, ({Map<String, dynamic> row, PrFlag flag})>>{};
    for (final e in rows) {
      final flag = details[e.key];
      final v = flag?.value;
      if (flag == null || v == null) continue;
      final day = exercisePrDayOfRow(e.value);
      if (day == null || day.compareTo(cutoff) < 0) continue;
      final days = best[nameKeyOf(e.value)] ??= {};
      final cur = days[day];
      // Kilos and reps are not compared (OI-761): the first unit by name, as
      // the PR list picks on one day.
      if (cur != null) {
        final byUnit = v.unit.compareTo(cur.flag.value!.unit);
        if (byUnit > 0 || byUnit == 0 && v.value <= cur.flag.value!.value) {
          continue;
        }
      }
      days[day] = (row: e.value, flag: flag);
    }

    final records = <({String day, String nameKey, Map<String, dynamic> rec})>[];
    for (final byName in best.entries) {
      final days = byName.value.keys.toList()..sort((a, b) => b.compareTo(a));
      for (final day in days.take(10)) {
        final hit = byName.value[day]!;
        final v = hit.flag.value!;
        final rawName = hit.row['exercise_name'];
        records.add((
          day: day,
          nameKey: byName.key,
          rec: {
            'exercise': rawName is String ? rawName.trim() : '',
            'date': day,
            'value': v.value.isFinite ? v.value : null,
            'unit': v.unit,
            'text': hit.flag.text,
            'is_pr': hit.flag.isPr,
          },
        ));
      }
    }
    records.sort((a, b) {
      final byDay = b.day.compareTo(a.day);
      return byDay != 0 ? byDay : a.nameKey.compareTo(b.nameKey);
    });
    return [for (final r in records.take(20)) r.rec];
  }

  /// The coach snapshot's `goal_changed_at` (OI-306): the IST DAY the goal last
  /// changed (`goalRestartDayKey`), never the raw instant:
  /// a model handed a UTC time reads the wrong day between 00:00 and 05:30 IST.
  String? _getGoalChangedAt() => goalRestartDayKey(
      _hive.userBox.get('profile') as Map?,
      todayKey: istTodayStr());

  /// `body_measurements`: the newest valid centimetre value per site, in
  /// registry order. Routed through `HealthReadService.latestBySite()` (L2b
  /// Landing A, OI-297), which drops out-of-range, non-finite, malformed-dated
  /// and future-dated values per site and cannot throw on a malformed record;
  /// the loop that stood here threw on a numeric-String site or a non-String
  /// date and put a stored NaN into the snapshot, where its size trim
  /// (`jsonEncode`) threw and every chat context build and snapshot push died.
  Map<String, dynamic> _getBodyMeasurements() {
    final latest = HealthReadService.instance.latestBySite();
    return {for (final e in latest.entries) e.key: e.value.cm};
  }

  String? _getOnboardingCompletedAt() {
    final profile = _hive.userBox.get('profile') as Map?;
    return profile?['onboarding_completed_at'] as String?;
  }

  List<Map<String, dynamic>> _getPhaseTransitions() {
    final progress = _hive.userBox.get('progress') as Map?;
    final history = progress?['phase_history'] as List?;
    if (history == null || history.isEmpty) return const [];
    return history
        .whereType<Map>()
        .take(3)
        .map((m) => {
              'from_phase': m['from_phase'],
              'to_phase': m['to_phase'],
              'transitioned_at': m['transitioned_at'],
            })
        .toList();
  }

  List<Map<String, dynamic>> _getRecentMealDeletes() {
    final raw = _hive.nutritionBox.get('recent_deletes');
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .take(5)
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }
}
