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

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/utils/diet_supplements_rule.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/gap_policy.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart';
import 'package:icanbefitter/features/train/services/active_workout_persistence.dart';
import 'package:icanbefitter/features/train/services/coach_day_completion.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import '../models/coach_memory.dart';
import 'package:icanbefitter/core/constants/equipment_defaults.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/core/utils/effective_macro_targets.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/nutrition/services/diet_supplements_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';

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

  /// Diet plan Unit 3a: null when [DietStrategyFlags.enabled] is false (no
  /// new key, raw `daily_targets`). With the flag on: the strategy the shown
  /// targets were made for, plus the carb/fat to send, which are the
  /// strategy's only when the stored pack is complete and the user is PRO
  /// (otherwise the raw stored values, carried unchanged, and Balanced).
  ({DietStrategy strategy, double? carbs, double? fat})? _dietStrategyTargets(
    Map<dynamic, dynamic> profile,
  ) {
    if (!DietStrategyFlags.enabled) return null;
    const balanced = (strategy: DietStrategy.balanced, carbs: null, fat: null);
    final calories = profile['daily_calories'] as num?;
    final protein = profile['protein_grams'] as num?;
    final carbs = (profile['carb_grams'] ?? profile['carbs_grams']) as num?;
    final fat = profile['fat_grams'] as num?;
    if (calories == null || protein == null || carbs == null || fat == null) {
      return balanced;
    }
    final effective = effectiveMacroTargets(
      (
        calories: calories.toDouble(),
        protein: protein.toDouble(),
        carbs: carbs.toDouble(),
        fat: fat.toDouble(),
      ),
      profile['diet_strategy'],
      pro: SubscriptionService.instance.proStateSnapshot(),
      enabled: true,
    )!;
    if (effective.strategy == DietStrategy.balanced) return balanced;
    return (
      strategy: effective.strategy,
      carbs: effective.carbs,
      fat: effective.fat,
    );
  }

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

    // Diet plan Unit 3a (docs/plans/diet-strategy.md §3.3/§3.9): the coach
    // sees the SHOWN carb/fat targets and the strategy they were made for.
    // null with the flag off: `daily_targets` keeps its raw reads and the new
    // keys are omitted, so the snapshot is byte-identical to before 3a.
    final dietStrategyTargets = _dietStrategyTargets(profile);

    final snapshot = <String, dynamic>{
      'is_first_ever_message': isFirstEverMessage,
      'profile': {
        'name': profile['full_name'] ?? '',
        'age': _calculateAge(profile['date_of_birth'] as String?),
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
        if (dietStrategyTargets != null) ...{
          'diet_strategy': dietStrategyTargets.strategy.storageKey,
          'diet_strategy_label': dietStrategyTargets.strategy.label,
        },
        // Diet plan Unit 4a: present (true) only while Supplements are ACTIVE
        // (flag, PRO, switch on, adult), so the coach manual's SECTION 5
        // passage applies only then. Absent otherwise: no new key for anyone
        // who did not opt in.
        if (dietSupplementsActive(
          profile: profile,
          pro: SubscriptionService.instance.proStateSnapshot(),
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
      // OBS-8b: read the REAL schedule-aware daily streak (now reliably stamped
      // by the reckon + train_provider, e9d4b7). The old `weeks*7` approximation
      // was wrong on any partial week (10-day streak → 7 or 14). Fall back to it
      // only if the real field is absent (legacy snapshots).
      'current_streak_days': (progress['current_streak_days'] as num?)?.toInt() ??
          (((progress['current_streak_weeks'] as num?)?.toInt() ?? 0) * 7),
      'total_workouts_done': progress['total_workouts_done'] ?? 0,
      'current_weight_kg': profile['current_weight_kg'] ?? 0,
      'target_weight_kg': profile['target_weight_kg'] ?? 0,
      'today_workout_name': _topLevelTodayWorkoutName(),
      'recent_pr_exercise': _topLevelRecentPrField('exercise_name'),
      'recent_pr_weight': _topLevelRecentPrField('weight_kg'),
      'yesterday_calories': _topLevelYesterdayCalories(),
      // Goal-adjusted target = canonical `daily_calories` (BmrCalculator.toMap /
      // onboarding / recalculateTargets), NOT `tdee` (maintenance). A fat-loss
      // user's target is tdee MINUS the deficit; sending tdee made the coach
      // advise hundreds of kcal too high. (morning-alert reads this field too.)
      'daily_calorie_target': (profile['daily_calories'] as num?)?.toInt() ??
          (profile['tdee'] as num?)?.toInt() ??
          0,
      // Canonical macro targets (BmrCalculator.toMap emit set). The legacy
      // `protein_g_target` / `protein_target_g` keys were NEVER written by any
      // writer → the coach saw a 0 g protein goal on every turn. Carbs/fat/calories
      // added so the coach can compute REMAINING macros vs `today_nutrition`.
      'daily_targets': {
        'calories': (profile['daily_calories'] as num?)?.toDouble() ?? 0,
        'protein': (profile['protein_grams'] as num?)?.toDouble() ?? 0,
        'carbs': dietStrategyTargets?.carbs ??
            ((profile['carb_grams'] ?? profile['carbs_grams']) as num?)
                ?.toDouble() ??
            0,
        'fat': dietStrategyTargets?.fat ??
            (profile['fat_grams'] as num?)?.toDouble() ??
            0,
      },
      'this_week_workouts': _getThisWeekWorkouts(),
      'today_nutrition': _getTodayNutrition(),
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
      'sleep_logs_count_7d': _countSleepLogsLast7Days(),

      'today_workout': _getTodayWorkout(),
      'yesterday_workout': _getYesterdayWorkout(),
      'week_lookahead': _getWeekLookahead(),
      'swaps_left': _getSwapsLeftForLookahead(),

      'current_plan_summary': _getCurrentPlanSummary(),

      'sleep_7d': _getSleep7d(),
      'water_7d': _getWater7d(),
      'streak_freezes_available': _getStreakFreezesAvailable(),
      'streak_freezes_refill_date': _getStreakFreezesRefillDate(),
      'subscription': _getSubscriptionState(),
      'current_rank': _getCurrentRankFromLadder(),
      'next_rank': _getNextRankFromLadder(),
      'eta_next_promotion': _getEtaNextPromotion(),
      'cadence': {
        'workouts_per_week_4w': _computeWorkoutsPerWeekLast4Weeks(),
        'plan_target': ((_hive.userBox.get('profile') as Map?)?['days_per_week'] as int?) ?? 4,
      },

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

      'pr_timeline_summary': _getPRTimelineSummary(),
      'goal_changed_at': _getGoalChangedAt(),
      'body_measurements': _getBodyMeasurements(),
      'onboarding_completed_at': _getOnboardingCompletedAt(),
      'phase_transitions': _getPhaseTransitions(),
      'recent_meal_deletes': _getRecentMealDeletes(),
    };
    _proactiveTrimLowSignalSeries(snapshot);
    return trimSnapshotToBudget(snapshot);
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
    // day-swapper-sync-load (plan D7): the trimmer's largest-non-keep-field
    // loop would otherwise halve a heavy user's 7-day lookahead (a List
    // branch) before ever touching genuinely bulky fields like
    // personal_records, and 'swaps_left' is tiny (~2 entries) but useless
    // without the lookahead it annotates.
    'week_lookahead', 'swaps_left',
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
          final history =
              WorkoutRepository.instance.getExercisePRHistory(exerciseName);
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
          final weights = NutritionRepository.instance.getWeightHistory(days: 90);
          if (weights.isNotEmpty) {
            context['weight_trend'] = weights;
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

  int _calculateAge(String? dateOfBirth) {
    if (dateOfBirth == null) return 0;
    final dob = DateTime.tryParse(dateOfBirth);
    if (dob == null) return 0;
    final now = DateTime.now();
    int age = now.year - dob.year;
    if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age;
  }

  Map<String, dynamic> _getThisWeekWorkouts() {
    final workoutBox = _hive.workoutBox;
    // OI-494 (diagnose 4f9b2e): day arithmetic on the WALL instant, the IST
    // weekday from istDateOf, and istDateStr applied once. Feeding istNow()
    // into istDateStr shifted twice: from 18:30 IST "today" was tomorrow.
    final wall = nowWall();
    final istWeekday = istDateOf(wall).weekday;
    final weekStart = wall.subtract(Duration(days: istWeekday - 1));
    final weekEnd = weekStart.add(const Duration(days: 6));
    final weekStartStr = istDateStr(weekStart);
    final weekEndStr = istDateStr(weekEnd);
    final todayStr = istDateStr(wall);

    int completed = 0;
    int planned = 0;
    bool completedToday = false;
    final exerciseNames = <String>[];

    // Drift fix · APK Test #8 / Theme D — WorkoutWriteService.logExercise writes
    // entries keyed exlog_* WITHOUT a 'type' field. Read Hive entry key directly
    // so all exlog_* rows are captured regardless of which writer produced them.
    final entries = workoutBox.toMap();
    for (final entry in entries.entries) {
      final keyStr = entry.key.toString();
      final raw = entry.value;
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);

      if (log['type'] == 'workout_log') {
        final date = log['date'] as String? ?? '';
        if (date.compareTo(weekStartStr) >= 0 && date.compareTo(weekEndStr) <= 0) {
          completed++;
          if (date == todayStr) completedToday = true;
        }
      }
      if (keyStr.startsWith('exlog_')) {
        final date = log['date'] as String? ?? '';
        if (date == todayStr) {
          exerciseNames.add(log['exercise_name'] as String? ?? '');
        }
      }
      // Planned workout days this week. The plan writer (workout_schedule_read_
      // service.dart:160 via upsertScheduled) stamps `type:'workout'` on each
      // scheduled workout day (the split — PUSH/PULL — lives in `workout_name`)
      // and `type:'rest'` on rest days, with the date in `log['date']`. So the
      // `type=='workout'` count is correct (planned was NOT always 0).
      if (log['type'] == 'workout') {
        final date = log['date'] as String? ?? '';
        if (date.compareTo(weekStartStr) >= 0 &&
            date.compareTo(weekEndStr) <= 0) {
          planned++;
        }
      }
    }

    return {
      'completed_this_week': completed,
      'planned_this_week': planned > 0 ? planned : 4,
      'completed_today': completedToday,
      'today_exercises': exerciseNames.take(5).toList(),
    };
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

  int _getTodaySteps() {
    final healthBox = _hive.healthBox;
    final todayStr = istDateStr(DateTime.now());

    for (final raw in healthBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['type'] == 'step_log' && log['date'] == todayStr) {
        return (log['steps'] as num?)?.toInt() ?? 0;
      }
    }

    final stepsDate = healthBox.get('steps_date') as String?;
    if (stepsDate == todayStr) {
      return (healthBox.get('steps_today') as num?)?.toInt() ?? 0;
    }

    return 0;
  }

  Map<String, dynamic> _getTodayNutrition() {
    final nutritionBox = _hive.nutritionBox;
    final todayStr = istTodayStr();

    double calories = 0, protein = 0, carbs = 0, fat = 0, fiber = 0;

    for (final raw in nutritionBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      final date = log['date'] as String? ?? '';
      if (date == todayStr) {
        calories += (log['total_calories'] as num?)?.toDouble() ?? 0;
        protein += (log['total_protein'] as num?)?.toDouble() ?? 0;
        carbs += (log['total_carbs'] as num?)?.toDouble() ?? 0;
        fat += (log['total_fat'] as num?)?.toDouble() ?? 0;
        fiber += (log['total_fiber'] as num?)?.toDouble() ?? 0;
      }
    }

    final healthBox = _hive.healthBox;
    final waterData = healthBox.get('water_ml_$todayStr');
    final waterMl = (waterData is int)
        ? waterData
        : (waterData is Map)
            ? ((waterData['total_ml'] as num?)?.toInt() ?? 0)
            : 0;

    final urineData = healthBox.get('urine_color_$todayStr');
    String? urineStatus;
    if (urineData is Map) {
      urineStatus = urineData['label'] as String?;
    }

    return {
      'calories_logged': calories.round(),
      'protein_g': protein.round(),
      'carbs_g': carbs.round(),
      'fat_g': fat.round(),
      'fiber_g': fiber.round(),
      'fiber_target_g': 30,
      'water_ml': waterMl,
      'urine_status': ?urineStatus,
    };
  }

  /// Reads today's nlog_* rows from nutritionBox, groups by meal_type,
  /// and returns a list of {slot, items, total_kcal, total_protein_g}
  /// maps. Up to 4 slots (breakfast/lunch/dinner/snacks).
  List<Map<String, dynamic>> _getMealsToday() {
    final nutritionBox = _hive.nutritionBox;
    final todayStr = istDateStr(DateTime.now());

    const slotOrder = ['breakfast', 'lunch', 'dinner', 'snacks'];
    final bySlot = <String, List<Map<String, dynamic>>>{};

    final entries = nutritionBox.toMap();
    for (final entry in entries.entries) {
      final keyStr = entry.key.toString();
      if (!keyStr.startsWith('nlog_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['date'] != todayStr) continue;
      final mealType = (log['meal_type'] as String?)?.toLowerCase();
      if (mealType == null || mealType.isEmpty) continue;
      final slot = _canonicalSlot(mealType);

      bySlot.putIfAbsent(slot, () => []).add({
        // OI-493: the writer keeps names in items[] (never a top-level
        // food_name), so this read every meal as "Unknown".
        'name': NutritionReadService.shortMealDisplayName(log),
        'kcal': (log['total_calories'] as num?)?.toInt() ?? 0,
        'protein_g': (log['total_protein'] as num?)?.toInt() ?? 0,
        'carbs_g': (log['total_carbs'] as num?)?.toInt() ?? 0,
        'fat_g': (log['total_fat'] as num?)?.toInt() ?? 0,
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
        'slot': slot,
        'items': rows,
        'total_kcal': totalK,
        'total_protein_g': totalP,
      });
    }
    return result;
  }

  String _canonicalSlot(String raw) {
    final s = raw.toLowerCase();
    if (s == 'snack' || s == 'snacks' || s == 'mid_morning' ||
        s == 'evening' || s == 'mid-morning' || s == 'evening_snack') {
      return 'snacks';
    }
    if (s == 'breakfast') return 'breakfast';
    if (s == 'lunch') return 'lunch';
    if (s == 'dinner') return 'dinner';
    return 'snacks';
  }

  List<Map<String, dynamic>> _getNutritionTrend7d() {
    final nutritionBox = _hive.nutritionBox;
    final now = nowWall();

    final windowDates = <String>[
      for (var i = 0; i < 7; i++) istDateStr(now.subtract(Duration(days: i))),
    ];
    final windowSet = windowDates.toSet();

    final byDate = <String, Map<String, int>>{};
    final entries = nutritionBox.toMap();
    for (final entry in entries.entries) {
      final keyStr = entry.key.toString();
      if (!keyStr.startsWith('nlog_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      final dateStr = log['date'] as String?;
      if (dateStr == null || !windowSet.contains(dateStr)) continue;

      final bucket = byDate.putIfAbsent(
        dateStr,
        () => {'calories': 0, 'protein_g': 0, 'carbs_g': 0, 'fat_g': 0, 'fiber_g': 0},
      );
      bucket['calories'] = bucket['calories']! + ((log['total_calories'] as num?)?.toInt() ?? 0);
      bucket['protein_g'] = bucket['protein_g']! + ((log['total_protein'] as num?)?.toInt() ?? 0);
      bucket['carbs_g'] = bucket['carbs_g']! + ((log['total_carbs'] as num?)?.toInt() ?? 0);
      bucket['fat_g'] = bucket['fat_g']! + ((log['total_fat'] as num?)?.toInt() ?? 0);
      bucket['fiber_g'] = bucket['fiber_g']! + ((log['total_fiber'] as num?)?.toInt() ?? 0);
    }

    return [
      for (final dateStr in windowDates)
        {
          'date': dateStr,
          'calories': byDate[dateStr]?['calories'] ?? 0,
          'protein_g': byDate[dateStr]?['protein_g'] ?? 0,
          'carbs_g': byDate[dateStr]?['carbs_g'] ?? 0,
          'fat_g': byDate[dateStr]?['fat_g'] ?? 0,
          'fiber_g': byDate[dateStr]?['fiber_g'] ?? 0,
        },
    ];
  }

  Map<String, dynamic> _getLatestWeight() {
    final healthBox = _hive.healthBox;
    String? latestDate;
    double? latestWeight;
    double? previousWeight;

    for (final raw in healthBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['type'] != 'weight_log') continue;
      final date = log['date'] as String? ?? '';
      final weight = (log['weight_kg'] as num?)?.toDouble();
      if (weight == null) continue;

      if (latestDate == null || date.compareTo(latestDate) > 0) {
        previousWeight = latestWeight;
        latestWeight = weight;
        latestDate = date;
      }
    }

    return {
      'current_kg': latestWeight ?? 0,
      'previous_kg': previousWeight ?? 0,
      'date': latestDate ?? '',
    };
  }

  Map<String, dynamic> _getPersonalRecords() {
    final workoutBox = _hive.workoutBox;
    final prs = <String, double>{};

    final entries = workoutBox.toMap();
    for (final entry in entries.entries) {
      final keyStr = entry.key.toString();
      if (!keyStr.startsWith('exlog_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      final name = log['exercise_name'] as String? ?? '';
      final weight = (log['weight_kg'] as num?)?.toDouble() ?? 0;
      if (name.isNotEmpty && weight > 0) {
        final best = prs[name] ?? 0;
        if (weight > best) prs[name] = weight;
      }
    }

    final sorted = prs.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = <String, double>{};
    for (final entry in sorted.take(5)) {
      top[entry.key] = entry.value;
    }
    return top;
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
      final mem = CoachMemory.readFromBox(_hive.coachBox);
      if (mem == null || mem.privateMode) return null;
      return mem.toJson();
    } catch (e) {
      debugPrint('[AiSnapshotBuilder] coach_memory read failed: $e');
      return null;
    }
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

  int _countSleepLogsLast7Days() {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    int count = 0;
    for (final key in _hive.healthBox.keys) {
      if (!key.toString().startsWith('sleep_log_')) continue;
      final log = _hive.healthBox.get(key);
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

  Map<String, dynamic>? _getTodayWorkout() {
    final today = istDateStr(DateTime.now());
    return _buildWorkoutSnapshotForDate(today);
  }

  String? _topLevelTodayWorkoutName() {
    final tw = _getTodayWorkout();
    if (tw == null) return null;
    final name = tw['workout_name'] as String?;
    if (name != null && name.isNotEmpty) return name;
    return tw['type'] as String?;
  }

  dynamic _topLevelRecentPrField(String field) {
    final summary = _getPRTimelineSummary();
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

  int _topLevelYesterdayCalories() {
    final yesterdayStr =
        istDateStr(DateTime.now().subtract(const Duration(days: 1)));
    double total = 0;
    for (final raw in _hive.nutritionBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['date'] == yesterdayStr) {
        total += (log['total_calories'] as num?)?.toDouble() ?? 0;
      }
    }
    return total.round();
  }

  Map<String, dynamic>? _getYesterdayWorkout() {
    final yesterday =
        istDateStr(DateTime.now().subtract(const Duration(days: 1)));
    return _buildWorkoutSnapshotForDate(yesterday);
  }

  Map<String, dynamic>? _buildWorkoutSnapshotForDate(String dateStr) {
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
  @visibleForTesting
  static Map<String, dynamic> snapshotLoggedExercise(
    Map<String, dynamic> log, {
    required bool cardioFields,
  }) {
    final sets = (log['sets'] as List?) ?? const [];
    final totalReps = sets.fold<int>(
      0,
      (a, s) => a + (((s is Map ? s['reps'] : null) as num?)?.toInt() ?? 0),
    );
    final loggingType = log['logging_type'] as String?;
    final isWeighted =
        loggingType == 'weight_reps' || loggingType == 'weighted_bodyweight';
    double topWeightOf() => sets
        .map((s) =>
            (((s is Map ? s['weight_kg'] : null) as num?) ?? 0).toDouble())
        .fold<double>(0, (a, b) => b > a ? b : a);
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
      'top_set_weight_kg': ?topWeight,
      'logging_type': loggingType,
      'is_pr': log['is_pr'] ?? false,
      if (durationMin > 0) 'duration_min': durationMin,
      if (km > 0) 'distance_km': km,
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
  Map<String, int> _getSwapsLeftForLookahead() {
    final isPro = SubscriptionService.instance.isPro();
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
                'reps': ex['reps'],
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
    final results = <Map<String, dynamic>>[];
    for (final key in _hive.healthBox.keys) {
      if (!key.toString().startsWith('sleep_log_')) continue;
      final log = _hive.healthBox.get(key);
      if (log is! Map) continue;
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null || date.isBefore(cutoff)) continue;
      final h = (log['sleep_hours'] as num?) ?? (log['hours'] as num?) ?? 0;
      results.add({'date': dateStr, 'hours': h.toDouble()});
    }
    results.sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    return results;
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

  int _getStreakFreezesAvailable() {
    final progress = _hive.userBox.get('progress') as Map?;
    return (progress?['streak_freezes_available'] as int?) ?? 0;
  }

  String? _getStreakFreezesRefillDate() {
    final progress = _hive.userBox.get('progress') as Map?;
    return progress?['streak_freezes_last_refill'] as String?;
  }

  Map<String, dynamic> _getSubscriptionState() {
    final sub = SubscriptionService.instance;
    final isPro = sub.isPro();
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
    };
  }

  Map<String, dynamic> _getCurrentRankFromLadder() {
    // OI-231 (hygiene half): route through the canonical RankService reader
    // instead of duplicating its Hive read directly (rank_monotonic_current_code
    // SoT). Also fixes a dead field: this used to read Hive key
    // `current_rank_earned_at`, which nothing has ever written — the real
    // writer (rank_service.dart evaluateAndPromote) uses
    // `current_rank_achieved_at`, which is what getCurrentRank() reads.
    final current = RankService.instance.getCurrentRank();
    final totalWorkouts = _hive.workoutBox.keys
        .where((k) => k.toString().startsWith('wlog_'))
        .length;
    return {
      'code': current.entry.code,
      'display': current.entry.displayName,
      'earned_at': current.achievedAt?.toIso8601String(),
      'total_workouts': totalWorkouts,
    };
  }

  Map<String, dynamic>? _getNextRankFromLadder() {
    final currentCode = RankService.instance.getCurrentRank().entry.code;
    final currentIdx = kRankLadder.indexWhere((r) => r.code == currentCode);
    if (currentIdx == -1 || currentIdx >= kRankLadder.length - 1) return null;

    final next = kRankLadder[currentIdx + 1];
    final gate = kRankGates[next.code];

    final totalWorkouts = _hive.workoutBox.keys
        .where((k) => k.toString().startsWith('wlog_'))
        .length;
    final grounding = _computeDataWindowGrounding();
    final weeksElapsed = ((grounding['data_window_days'] as int) / 7).floor();
    final currentStreak = WorkoutRepository.instance.currentStreak();

    final reqs = <String, int>{};
    if ((gate?.totalWorkoutsAtLeast ?? 0) > 0) {
      reqs['workouts'] = gate!.totalWorkoutsAtLeast!;
    }
    if ((gate?.streakAtLeast ?? 0) > 0) {
      reqs['streak_days'] = gate!.streakAtLeast!;
    }
    if ((gate?.minWeeksSinceSignup ?? next.minWeeks) > 0) {
      reqs['weeks'] = gate?.minWeeksSinceSignup ?? next.minWeeks;
    }
    if ((gate?.deploymentsCompleteAtLeast ?? 0) > 0) {
      reqs['deployments'] = gate!.deploymentsCompleteAtLeast!;
    }

    final remaining = <String, int>{};
    String binding = 'workouts';
    int maxRemaining = -1;

    reqs.forEach((k, required) {
      // `current` for 'deployments' stays 0 (never computed here) to match
      // RankService.getNextRank()'s own documented tradeoff
      // (rank_service.dart:439-444): an accurate count needs a network
      // call to count rank_promotions rows, so the client-side fast path
      // deliberately approximates it as 0 rather than risk a stale/wrong
      // signal flipping the gate early. Not fixed here — same call.
      int current = 0;
      if (k == 'workouts') {
        current = totalWorkouts;
      } else if (k == 'weeks') {
        current = weeksElapsed;
      } else if (k == 'streak_days') {
        current = currentStreak;
      }
      final rem = (required - current).clamp(0, required);
      remaining[k] = rem;
      if (rem > maxRemaining) {
        maxRemaining = rem;
        binding = k;
      }
    });

    return {
      'code': next.code,
      'display': next.displayName,
      'requirements': Map<String, dynamic>.from(reqs),
      'current_state': {
        'workouts': totalWorkouts,
        'weeks': weeksElapsed,
      },
      'remaining': remaining,
      'binding_constraint': binding,
    };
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

  Map<String, dynamic> _getPRTimelineSummary() {
    final box = _hive.workoutBox;
    final byExercise = <String, Map<String, dynamic>>{};
    int totalPrs = 0;

    for (final key in box.keys) {
      if (!key.toString().startsWith('exlog_')) continue;
      final log = box.get(key);
      if (log is! Map) continue;
      if (log['is_pr'] != true) continue;
      totalPrs++;
      final name = log['exercise_name'] as String?;
      final dateStr = log['date'] as String?;
      if (name == null || dateStr == null) continue;
      final existing = byExercise[name];
      if (existing == null ||
          (existing['set_date'] as String).compareTo(dateStr) < 0) {
        byExercise[name] = {
          'exercise': name,
          'weight': (log['weight_kg'] as num?)?.toDouble() ?? 0,
          // Drift-fix batch 2026-05-24 / F1 workout (P1):
          // reps_completed is SUM across sets per WriteService contract.
          // Use prSetRepsForExlog to find reps at the PR weight (heaviest
          // set), with legacy fallthrough. See AiCoachRepository helper.
          'reps':
              AiCoachRepository.prSetRepsForExlog(Map<String, dynamic>.from(log)) ??
                  0,
          'set_date': dateStr,
        };
      }
    }

    final recent = byExercise.values.toList()
      ..sort((a, b) =>
          (b['set_date'] as String).compareTo(a['set_date'] as String));

    return {
      'total_prs': totalPrs,
      'recent_prs': recent.take(5).toList(),
    };
  }

  String? _getGoalChangedAt() {
    final profile = _hive.userBox.get('profile') as Map?;
    return profile?['goal_changed_at'] as String? ??
        profile?['primary_goal_updated_at'] as String?;
  }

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

  /// Computes ETA to the next rank from the SAME binding constraint
  /// `_getNextRankFromLadder()` selected — not hardcoded to 'workouts'.
  /// OI-230: the old code read only `remaining['workouts']`, which
  /// `kRankGates` never populates (no rank sets `totalWorkoutsAtLeast` —
  /// see rank_service.dart:18-19), so that branch was unconditionally
  /// dead and every user with a next rank saw a false "promotion today."
  ///
  /// Officer/MCPO ranks are gated primarily by `completionRateMinimum`,
  /// which `_getNextRankFromLadder` does not model in `remaining` at all
  /// (filed separately — see docs/audit/open_issues.md). For those, any
  /// computed `binding_constraint` could be hiding a real, unmodeled
  /// blocker, so this returns an honest "cannot estimate" instead of a
  /// confident-looking but possibly-wrong number.
  Map<String, dynamic>? _getEtaNextPromotion() {
    final next = _getNextRankFromLadder();
    if (next == null) return null;

    final nextGate = kRankGates[next['code']];
    if (nextGate?.completionRateMinimum != null) {
      return _unknownEta();
    }

    final remaining = next['remaining'] as Map<String, int>;
    final binding = next['binding_constraint'] as String;
    final remainingForBinding = remaining[binding] ?? 0;

    if (remainingForBinding == 0) {
      final today = istDateStr(DateTime.now());
      return {
        'at_current_cadence': {'days': 0, 'date': today},
        'at_plan_cadence': {'days': 0, 'date': today},
      };
    }

    if (binding == 'weeks') {
      // Calendar-bound, not cadence-dependent — the same answer either way.
      final days = remainingForBinding * 7;
      final date = istDateStr(DateTime.now().add(Duration(days: days)));
      return {
        'at_current_cadence': {'days': days, 'date': date},
        'at_plan_cadence': {'days': days, 'date': date},
      };
    }

    if (binding == 'workouts') {
      // Currently unreachable (see class doc comment above) — kept correct
      // in case a future rank ever sets totalWorkoutsAtLeast again.
      final currentCadence = _computeWorkoutsPerWeekLast4Weeks();
      final profile = _hive.userBox.get('profile') as Map?;
      final planCadence = (profile?['days_per_week'] as int?) ?? 4;

      final daysAtCurrent = currentCadence > 0
          ? (remainingForBinding * 7 / currentCadence).ceil()
          : 999;
      final daysAtPlan = (remainingForBinding * 7 / planCadence).ceil();

      return {
        'at_current_cadence': {
          'days': daysAtCurrent,
          'date':
              istDateStr(DateTime.now().add(Duration(days: daysAtCurrent))),
        },
        'at_plan_cadence': {
          'days': daysAtPlan,
          'date': istDateStr(DateTime.now().add(Duration(days: daysAtPlan))),
        },
      };
    }

    // binding == 'streak_days' or 'deployments' — depends on future
    // adherence, not just a count remaining; not reliably estimable from
    // a cadence figure. Honest "cannot estimate" beats a fabricated date.
    return _unknownEta();
  }

  Map<String, dynamic> _unknownEta() => {
        'at_current_cadence': {'days': null, 'date': null},
        'at_plan_cadence': {'days': null, 'date': null},
      };
}
