import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plateau_scan.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/schedule_day_eligibility.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';

import 'streak_risk_rule.dart';

/// How far back [PatternDetector]'s weight alert reads weigh-ins (OI-538
/// 4e-ii-a2-ii-a): the 14-day period plus at most 14 days for its anchor.
const int kWeightAlertLookbackDays = 28;

/// Severity level for a coaching insight.
enum InsightSeverity { high, medium, low }

/// A single coaching insight detected from local Hive data.
///
/// Carries two texts:
/// - [coachNotice] is injected into the AI system prompt so the coach
///   can proactively address the issue.
/// - [userMessage] is the same finding in words for the user. No screen shows
///   it today; the parity tests of the server pushes read it.
class CoachingInsight {
  final String patternId;
  final InsightSeverity severity;

  /// Injected into the AI coach system prompt.
  final String coachNotice;

  /// The finding in words for the user (no screen shows it today).
  final String userMessage;

  /// Whether this insight should trigger a push notification.
  final bool pushWorthy;

  const CoachingInsight({
    required this.patternId,
    required this.severity,
    required this.coachNotice,
    required this.userMessage,
    this.pushWorthy = false,
  });

  @override
  String toString() => 'CoachingInsight($patternId, $severity)';
}

/// Detects 13 coaching patterns from local Hive data.
///
/// All patterns read from Hive only — zero network cost.
class PatternDetector {
  PatternDetector._();
  static final PatternDetector _instance = PatternDetector._();
  static PatternDetector get instance => _instance;

  final WorkoutRepository _workouts = WorkoutRepository.instance;
  final NutritionRepository _nutrition = NutritionRepository.instance;
  final UserRepository _user = UserRepository.instance;

  /// Run all 13 patterns and return detected insights.
  ///
  /// Each pattern catches its own errors silently — partial data is OK.
  /// Results are cached in userBox['pattern_insights'] with today's date
  /// (migrated from configBox in Test #11.1).
  List<CoachingInsight> analyze() {
    final insights = <CoachingInsight>[];
    // The weight alert and the nudge's dedup on it read ONE instant, so a run
    // that straddles IST midnight cannot judge the two at different days
    // (4e-ii-a2-ii-a B-pass A-F2).
    final weightNow = nowWall();

    _tryAdd(insights, _streakRisk);
    _tryAdd(insights, _plateauDetector);
    _tryAdd(insights, _proteinDeficit);
    _tryAdd(insights, () => _weightTrendAlert(weightNow));
    _tryAdd(insights, _sleepDeficit);
    _tryAdd(insights, _hydrationDeficit);
    _tryAdd(insights, _missedWorkouts);
    _tryAdd(insights, _goalDrift);
    _tryAdd(insights, _recoveryEnforcer);
    _tryAdd(insights, _dayOfWeekPattern);
    _tryAdd(insights, _milestoneCountdown);
    _tryAdd(insights, _weekendNutrition);
    _tryAdd(insights, () => _bodyweightTrendNudge(weightNow));

    // Sort by severity: high first, then medium, then low.
    insights.sort((a, b) => a.severity.index.compareTo(b.severity.index));

    // Cache results.
    // APK Test #12.6 IST sweep — see feedback_use_ist_throughout.md
    MigratedKey.write('pattern_insights', {
      'date': istDateStr(DateTime.now()),
      'count': insights.length,
      'top_pattern': insights.isNotEmpty ? insights.first.patternId : null,
      'pattern_ids': insights.map((i) => i.patternId).toList(),
    });

    return insights;
  }

  /// Try to run a detector function and add result to list if non-null.
  void _tryAdd(
    List<CoachingInsight> list,
    CoachingInsight? Function() detector,
  ) {
    try {
      final result = detector();
      if (result != null) list.add(result);
    } catch (e) {
      // Partial data is OK — skip this pattern silently.
      debugPrint('[PatternDetector._tryAdd] $e');
    }
  }

  // ── 1. Streak Risk ───────────────────────────────────────── HIGH

  /// A live streak of 7+ days (OI-598, [streakRiskEligible], the push's rule
  /// too) AND today's planned workout not done AND after 7 pm.
  CoachingInsight? _streakRisk() => streakRiskInsightFor(
        now: DateTime.now(),
        todaySchedule: _workouts.getTodaySchedule(),
        // The live walk Home shows (read-only), asked only after the cheap gates.
        streakDays: _workouts.currentStreak,
      );

  // ── 2. Plateau Detector ──────────────────────────────────── HIGH

  /// How recent a flat lift's last session must be for the insight (D7): a
  /// lifter who stopped training it is not told to "adjust".
  static const int plateauRecentDays = 14;

  /// A compound lift whose estimated 1RM has stayed flat (8300e1): the plan
  /// engine's ONE scan, `PlateauScan.flatCompoundLifts` (best-set Epley e1RM per
  /// session, >= 3 sessions over >= 28 days in 63, within 5 %, exact library
  /// names), so reps count and a lift is judged on its own. Readiness fatigue
  /// means recover, not plateau. The longest flat span wins, ties by name.
  CoachingInsight? _plateauDetector() {
    if (PlanEngineFlags.readinessEnabled && PlateauScan.fatiguePresent()) {
      return null;
    }
    final lifts =
        PlateauScan.flatCompoundLifts(recentWithinDays: plateauRecentDays);
    if (lifts.isEmpty) return null;
    final lift = pickPlateauLift(lifts);
    return plateauInsightFor(lift);
  }

  /// The lift the insight names: the longest flat span, ties by name.
  @visibleForTesting
  static FlatLift pickPlateauLift(List<FlatLift> lifts) {
    final sorted = [...lifts]..sort((a, b) {
        final c = b.spanDays.compareTo(a.spanDays);
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    return sorted.first;
  }

  /// The insight text for [lift] (D7: "over your last N weeks").
  @visibleForTesting
  static CoachingInsight plateauInsightFor(FlatLift lift) {
    final weeks = lift.spanDays ~/ 7;
    final best = (lift.bestE1rm * 2).round() / 2;
    final bestText =
        best == best.roundToDouble() ? best.toStringAsFixed(0) : '$best';
    return CoachingInsight(
      patternId: 'plateau_${lift.name.toLowerCase()}',
      severity: InsightSeverity.high,
      coachNotice: '${lift.name} est. 1RM flat at ~${bestText}kg across '
          '${lift.sessions} sessions over the last $weeks weeks.',
      userMessage: '${lift.name}: no real progress over your last $weeks '
          'weeks (est. 1RM ~$bestText kg). Time to adjust!',
      pushWorthy: true,
    );
  }

  // ── 3. Protein Deficit ───────────────────────────────────── HIGH

  /// IF protein < target*0.8 for 4+ consecutive days.
  CoachingInsight? _proteinDeficit() {
    final streak = _nutrition.getProteinDeficitStreak();
    if (streak < 4) return null;

    final profile = _user.getProfile();
    final target = (profile?['protein_grams'] as num?)?.toInt() ??
        (profile?['protein_target'] as num?)?.toInt() ??
        0;
    if (target <= 0) return null;

    // Calculate average protein for the deficit period.
    final dailyData = _nutrition.getDailyMacros(days: streak);
    double totalProtein = 0;
    int count = 0;
    for (final day in dailyData) {
      totalProtein += (day['protein'] as num?)?.toDouble() ?? 0;
      count++;
    }
    final avg = count > 0 ? (totalProtein / count).round() : 0;

    return CoachingInsight(
      patternId: 'protein_deficit',
      severity: InsightSeverity.high,
      coachNotice: "Protein below target $streak days straight. "
          "Avg: ${avg}g. Target: ${target}g.",
      userMessage: 'Protein has been low for $streak days. '
          "You're averaging ${avg}g vs your ${target}g target.",
      pushWorthy: true,
    );
  }

  // ── 4. Weight Trend Alert ────────────────────────────────── HIGH

  /// IF (goal=lose_fat AND the rounded change over the last 14 IST days is
  /// above +1.0 kg) OR (goal=build_muscle AND below -1.0 kg).
  ///
  /// OI-538 4e-ii-a2-ii-a (founder ruling (c)): the change is the app's ONE
  /// weight-change rule ([weightChangeOver], Nutrition History's rule) over
  /// [deviceWeighIns] from the last [kWeightAlertLookbackDays] days: the last
  /// weigh-in of the 14-day period minus the last one before it (at most 14
  /// days earlier), else first to last inside the period. It fires on the
  /// ROUNDED change, so the words it shows always cross the threshold.
  CoachingInsight? _weightTrendAlert(DateTime now) {
    final profile = _user.getProfile();
    if (profile == null) return null;
    final goal = profile['primary_goal'] as String? ?? '';
    if (goal != 'lose_fat' && goal != 'build_muscle') return null;

    final lookbackFrom = istDateStr(
        now.subtract(const Duration(days: kWeightAlertLookbackDays - 1)));
    final recent = [
      for (final e in deviceWeighIns(HiveService.instance.healthBox.toMap()))
        if (e.$1.compareTo(lookbackFrom) >= 0) e,
    ];
    final wc = weightChangeOver(
      recent,
      istDateStr(now.subtract(const Duration(days: 13))),
      istDateStr(now),
      keyLength: 10,
    );
    if (wc == null) return null;
    final rounded = roundChange(wc.change);
    final line = weightChangeLine(wc);

    if (goal == 'lose_fat' && rounded > 1.0) {
      return CoachingInsight(
        patternId: 'weight_trend_up',
        severity: InsightSeverity.high,
        coachNotice: 'Weight $line. Opposite of fat loss goal.',
        userMessage: 'Weight $line. Review calories and activity.',
      );
    }

    if (goal == 'build_muscle' && rounded < -1.0) {
      return CoachingInsight(
        patternId: 'weight_trend_down',
        severity: InsightSeverity.high,
        coachNotice: 'Weight $line. Opposite of muscle building goal.',
        userMessage: 'Weight $line. You may need to eat more.',
      );
    }

    return null;
  }

  // ── 5. Sleep Deficit ─────────────────────────────────────── MEDIUM

  /// IF avg sleep < 7h for 3+ days.
  CoachingInsight? _sleepDeficit() {
    final stats = _nutrition.getSleepStats(days: 7);
    final avgHours = (stats['avg_hours'] as num?)?.toDouble() ?? 0;
    final belowSeven = (stats['nights_below_7h'] as num?)?.toInt() ?? 0;

    if (avgHours <= 0 || belowSeven < 3) return null;

    return CoachingInsight(
      patternId: 'sleep_deficit',
      severity: InsightSeverity.medium,
      coachNotice: "Sleep avg ${avgHours.toStringAsFixed(1)}h over last "
          "7 days. $belowSeven nights below 7h threshold.",
      userMessage: 'Sleep averaging ${avgHours.toStringAsFixed(1)}h. '
          '$belowSeven nights below 7 hours this week.',
    );
  }

  // ── 6. Hydration Deficit ─────────────────────────────────── MEDIUM

  /// IF water < 2000ml for 3+ consecutive days.
  CoachingInsight? _hydrationDeficit() {
    final streak = _nutrition.getHydrationDeficitStreak();
    if (streak < 3) return null;

    return CoachingInsight(
      patternId: 'hydration_deficit',
      severity: InsightSeverity.medium,
      coachNotice: "Hydration below 2L for $streak consecutive days.",
      userMessage: "You've had less than 2L water for "
          '$streak days in a row.',
    );
  }

  // ── 7. Missed Workouts ───────────────────────────────────── MEDIUM

  /// IF no workout for 4+ days.
  CoachingInsight? _missedWorkouts() {
    final daysSince = _workouts.getDaysSinceLastWorkout();
    if (daysSince < 4) return null;

    return CoachingInsight(
      patternId: 'missed_workouts',
      severity: InsightSeverity.medium,
      coachNotice: "No workout logged in $daysSince days.",
      userMessage: "It's been $daysSince days since your last workout. "
          "Time to get moving!",
    );
  }

  // ── 8. Goal Drift ────────────────────────────────────────── MEDIUM

  /// IF goal=fat_loss AND calories > TDEE for 4+ days this week. Where the least
  /// the app plans holds the target above the TDEE (a small user, or a burn
  /// correction), a day that keeps to the target is no drift: a day counts when
  /// it is above both (d7a3f0).
  CoachingInsight? _goalDrift() {
    final profile = _user.getProfile();
    if (profile == null) return null;
    final goal = profile['primary_goal'] as String? ?? '';
    if (goal != 'lose_fat') return null;

    final tdee = (profile['tdee'] as num?)?.toInt() ?? 0;
    if (tdee <= 0) return null;
    final target = (profile['daily_calories'] as num?)?.toInt() ?? 0;
    final limit = target > tdee ? target : tdee;

    final now = DateTime.now();
    int daysAbove = 0;

    for (int i = 0; i < 7; i++) {
      final date = now.subtract(Duration(days: i));
      final dateStr = _formatDate(date);
      final cal = _nutrition.getCaloriesForDate(dateStr);

      // Only count days with actual logging.
      if (cal > 0 && cal > limit) {
        daysAbove++;
      }
    }

    if (daysAbove < 4) return null;

    return CoachingInsight(
      patternId: 'goal_drift',
      severity: InsightSeverity.medium,
      coachNotice: "Goal: fat loss. Calories above maintenance "
          "$daysAbove of last 7 days.",
      userMessage: 'You exceeded your calorie target $daysAbove of '
          'the last 7 days. Stay on track with your fat loss goal!',
    );
  }

  // ── 9. Recovery Enforcer ─────────────────────────────────── MEDIUM

  /// IF 6+ workouts in last 7 days.
  CoachingInsight? _recoveryEnforcer() {
    final count = _workouts.getWorkoutsInLastDays(days: 7);
    if (count < 6) return null;

    return CoachingInsight(
      patternId: 'recovery_enforcer',
      severity: InsightSeverity.medium,
      coachNotice: "$count workouts in 7 days. No rest day. "
          "Recovery risk.",
      userMessage: "$count workouts in 7 days! "
          "Take a rest day for proper recovery.",
    );
  }

  // ── 10. Day-of-Week Pattern ──────────────────────────────── MEDIUM

  /// OI-390 U3: fires for weekday D only when D is genuinely singled out:
  /// (1) `eligible >= 3`; (2) `completed / eligible < 0.5`; (3) at least 2
  /// ISOLATED misses, a pending D in an IST Mon–Sun week whose other walked
  /// eligible days number at least 2 with at least 2/3 of them completed;
  /// (4) an eligible D in the last 14 walked days. Choice: most isolated
  /// misses, then lowest rate, then Mon→Sun. A weekday with nothing scheduled
  /// has no entry, so it can never read as "skipped 100%". A week is judged on
  /// its WALKED days only: the window's first week and the current week
  /// (Monday to yesterday) can hide a miss until enough of the week is walked,
  /// which errs toward silence (T3f).
  CoachingInsight? _dayOfWeekPattern() =>
      dayOfWeekInsight(_workouts.getDayOfWeekCompletionStats(weeks: 8),
          recentFromIstDate: istDateStr(nowWall().subtract(
              const Duration(days: 14))));

  static const _dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// The weekday (1 = Monday) that is singled out by the four conditions of
  /// [_dayOfWeekPattern], or null. [recentFromIstDate] is the oldest IST date
  /// inside the last 14 walked days (condition 4). The Progress Review names the
  /// same day (OI-793).
  static int? singledOutWeekday(DayOfWeekStats stats,
      {required String recentFromIstDate}) {
    final byWeek = <String, List<EligibleScheduleDay>>{};
    for (final d in stats.days) {
      (byWeek[d.weekMondayIstDate] ??= []).add(d);
    }
    final isolated = <int, int>{};
    final recent = <int>{};
    for (final d in stats.days) {
      if (d.istDate.compareTo(recentFromIstDate) >= 0) recent.add(d.isoWeekday);
      if (d.kind != ScheduleDayKind.pending) continue;
      final others = byWeek[d.weekMondayIstDate]!
          .where((o) => o.istDate != d.istDate)
          .toList();
      final done =
          others.where((o) => o.kind == ScheduleDayKind.completed).length;
      if (others.length >= 2 && 3 * done >= 2 * others.length) {
        isolated[d.isoWeekday] = (isolated[d.isoWeekday] ?? 0) + 1;
      }
    }

    int? pick;
    for (var w = 1; w <= 7; w++) {
      final c = stats.byIsoWeekday[w];
      if (c == null) continue;
      final misses = isolated[w] ?? 0;
      if (c.eligible < 3 ||
          c.completed / c.eligible >= 0.5 ||
          misses < 2 ||
          !recent.contains(w)) {
        continue;
      }
      if (pick == null) {
        pick = w;
        continue;
      }
      final p = stats.byIsoWeekday[pick]!;
      final pMisses = isolated[pick] ?? 0;
      final rate = c.completed / c.eligible;
      final pRate = p.completed / p.eligible;
      if (misses > pMisses || (misses == pMisses && rate < pRate)) pick = w;
    }
    return pick;
  }

  /// Pure core of [_dayOfWeekPattern].
  @visibleForTesting
  static CoachingInsight? dayOfWeekInsight(DayOfWeekStats stats,
      {required String recentFromIstDate}) {
    final pick = singledOutWeekday(stats, recentFromIstDate: recentFromIstDate);
    if (pick == null) return null;

    final c = stats.byIsoWeekday[pick]!;
    final day = _dayNames[pick - 1];
    final missed = c.eligible - c.completed;
    final pct = (c.completed * 100 / c.eligible).round();
    return CoachingInsight(
      patternId: 'day_of_week_pattern',
      severity: InsightSeverity.medium,
      coachNotice: 'Missed $missed of ${c.eligible} scheduled $day workouts '
          'since ${c.firstIstDate}.',
      userMessage: 'You tend to skip $day workouts '
          '(only $pct% completion). Consider swapping that day.',
    );
  }

  // ── 11. Milestone Countdown ──────────────────────────────── LOW

  /// IF total_workouts within 3 of 50/100/200/365.
  CoachingInsight? _milestoneCountdown() {
    final progress = _user.getProgress();
    if (progress == null) return null;

    return milestoneInsight(
        (progress['total_workouts_done'] as num?)?.toInt() ?? 0);
  }

  @visibleForTesting
  static CoachingInsight? milestoneInsight(int total) {
    if (total <= 0) return null;

    const milestones = [50, 100, 200, 365, 500, 1000];

    for (final milestone in milestones) {
      final remaining = milestone - total;
      if (remaining > 0 && remaining <= 3) {
        return CoachingInsight(
          patternId: 'milestone_$milestone',
          severity: InsightSeverity.low,
          coachNotice: "${countLabel(remaining, 'workout')} from $milestone total.",
          userMessage: 'Just $remaining more ${remaining == 1 ? 'workout' : 'workouts'} to hit $milestone! '
              "You're at $total now.",
        );
      }
    }

    return null;
  }

  // ── 12. Weekend Nutrition ────────────────────────────────── LOW

  /// IF weekend avg > weekday avg by 25%+ for 4+ weeks.
  CoachingInsight? _weekendNutrition() {
    final data = _nutrition.getWeekdayVsWeekendCalories(weeks: 4);
    final delta = (data['delta_percent'] as num?)?.toDouble() ?? 0;
    final weekdayAvg = (data['weekday_avg'] as num?)?.toDouble() ?? 0;
    final weekendAvg = (data['weekend_avg'] as num?)?.toDouble() ?? 0;

    // Need real data in both groups.
    if (weekdayAvg <= 0 || weekendAvg <= 0) return null;
    if (delta < 25) return null;

    final pct = delta.round();

    return CoachingInsight(
      patternId: 'weekend_nutrition',
      severity: InsightSeverity.low,
      coachNotice: "Weekend calories consistently $pct% higher "
          "than weekdays. Weekday avg: ${weekdayAvg.round()}, "
          "Weekend avg: ${weekendAvg.round()}.",
      userMessage: 'Weekend eating is $pct% higher than weekdays '
          '(${weekendAvg.round()} vs ${weekdayAvg.round()} cal).',
    );
  }

  // ── 13. Bodyweight-Trend Nudge (W2.6) ────────────────────────── LOW

  /// Surfaces the 28d-vs-prior-28d MEAN bodyweight trend as a gentle,
  /// informational insight — the one weight signal for the 3 goals the
  /// high-severity [_weightTrendAlert] never fires for (strength /
  /// general_fitness / recompose).
  ///
  /// `severity: low` is LOAD-BEARING: `_getCoachNotices`
  /// (ai_snapshot_builder.dart) drops `low` insights before the AI prompt, so
  /// this never pollutes the coach snapshot. A future bump to `medium` would
  /// silently start feeding it into the prompt — a conscious decision, not a
  /// tweak.
  CoachingInsight? _bodyweightTrendNudge(DateTime now) {
    // Kill-switch (§4.6). Missing flag ⇒ enabled (the `disable_*` convention).
    if (HiveService.instance.configBox.get('disable_bodyweight_trend_nudge') ==
        true) {
      return null;
    }

    // Dedup ON THE OUTCOME, not a re-derived threshold: the high-severity
    // goal-conflict alert (14-day, 2-point) and this nudge (28d mean) use
    // different metrics, so re-deriving its condition here would both
    // double-fire and leave gaps. If the alert fires it already owns the
    // weight card. `_weightTrendAlert` is pure-read, so this extra call is
    // side-effect-free.
    if (_weightTrendAlert(now) != null) return null;

    final signal = TrainingHistoryAnalyzer.bodyweightTrendSignal(now: now);
    // 0.0 = insufficient data (a 28-day window was empty);
    // < 0.8kg over 4 weeks = not a meaningful trend.
    if (signal == 0.0 || signal.abs() < 0.8) return null;

    final profile = _user.getProfile();
    final goal = (profile?['primary_goal'] as String?) ?? '';
    final up = signal > 0;
    final mag = signal.abs().toStringAsFixed(1);

    return CoachingInsight(
      patternId: up ? 'bodyweight_trend_up' : 'bodyweight_trend_down',
      severity: InsightSeverity.low,
      coachNotice: 'Bodyweight ${up ? 'up' : 'down'} ~${mag}kg over the last '
          '4 weeks (28-day mean vs the prior 28).',
      userMessage: _bodyweightTrendMessage(goal, up: up, mag: mag),
    );
  }

  /// Goal-aware, never-shame copy for every `FitnessGoals` token
  /// (build_muscle / lose_fat / strength / general_fitness / recompose) plus a
  /// goal-neutral fallback for an empty/unknown goal.
  String _bodyweightTrendMessage(String goal,
      {required bool up, required String mag}) {
    final dir = up ? 'up' : 'down';
    switch (goal) {
      // Surplus goals: gaining is on-track, losing means eat more.
      case 'build_muscle':
      case 'strength':
        return up
            ? 'Weight up ~${mag}kg this month — on track for building. Keep the surplus steady.'
            : 'Weight down ~${mag}kg this month — for building, you may need to eat a bit more.';
      // Deficit goals: losing is on-track, gaining means review calories.
      case 'lose_fat':
      case 'recompose':
        return up
            ? 'Weight up ~${mag}kg this month — worth a look at calories to stay on target.'
            : 'Weight down ~${mag}kg this month — on track. Keep it steady and protein high.';
      // Neutral: informational either direction.
      case 'general_fitness':
        return "Weight $dir ~${mag}kg this month — worth a look at calories if this wasn't the plan.";
      // Empty / unknown goal — factual, non-alarming.
      default:
        return 'Weight $dir ~${mag}kg this month (4-week trend).';
    }
  }

  // ── Helpers ──────────────────────────────────────────────────────

  // IST date key — matches the IST-keyed nutrition rows this helper queries
  // (was device-local '${date.year}-...', drifting on off-IST devices).
  String _formatDate(DateTime date) => istDateStr(date);
}

/// The "streak at risk" coach notice (OI-598): pure, so the rule is testable.
/// [streakDays] is read only when the day itself qualifies (a planned,
/// unfinished `workout` day, after 19:00), so the walk is not run for nothing.
/// The notice names the DAYS number: a 7-day streak may have counted 0 finished
/// weeks.
@visibleForTesting
CoachingInsight? streakRiskInsightFor({
  required DateTime now,
  required Map<dynamic, dynamic>? todaySchedule,
  required int Function() streakDays,
}) {
  if (todaySchedule == null) return null;
  if (todaySchedule['type'] != 'workout') return null;
  if (todaySchedule['status'] == 'completed') return null;
  // Only alert after 7pm.
  if (now.hour < 19) return null;

  final days = streakDays();
  if (!streakRiskEligible(days)) return null;

  final timeStr = '${now.hour}:${now.minute.toString().padLeft(2, '0')}';
  return CoachingInsight(
    patternId: 'streak_risk',
    severity: InsightSeverity.high,
    coachNotice: "User's $days-day streak at risk. "
        "No workout today. It's $timeStr.",
    userMessage: 'Your $days-day streak is at risk! '
        "You haven't worked out today.",
    pushWorthy: true,
  );
}
