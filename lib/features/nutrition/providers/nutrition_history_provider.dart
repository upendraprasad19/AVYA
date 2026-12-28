// Everything the Nutrition History screen shows, built from Hive in one pass
// (plan docs/plans/nutrition-history.md 6.1). No network, no AI call.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/target_history_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show
        WeightEntryData,
        calendarWeekProvider,
        restoreCompletedTickProvider,
        weightHistoryProvider;
import 'package:icanbefitter/shared/providers/after_box_writes.dart';

import '../repositories/nutrition_repository.dart';
import '../services/nutrition_history.dart';
import '../services/water_day.dart';
import 'nutrition_provider.dart';

class NutritionHistoryData {
  /// IST today.
  final String todayKey;

  /// The first day of the history: the earlier of the onboarding day and the
  /// first meal day (today when there is neither).
  final String fromDay;

  /// Continuous, oldest first, [fromDay] .. [todayKey], each with its target
  /// and status.
  final List<JudgedDay> days;

  /// Whether any target is known (false: the screen hides its target-based
  /// sections and the statuses stay neutral).
  final bool hasTargets;

  /// The first day judged against its own recorded target; days before it
  /// use that first target ("assumed"). Null without targets.
  final String? firstTargetDay;

  final List<WeightEntryData> weights;
  final Set<String> trainingDays;
  final TopFoods foods;
  final List<String> insights;

  const NutritionHistoryData({
    required this.todayKey,
    required this.fromDay,
    this.days = const [],
    this.hasTargets = false,
    this.firstTargetDay,
    this.weights = const [],
    this.trainingDays = const {},
    this.foods = const TopFoods(),
    this.insights = const [],
  });

  /// Days with at least one meal (partial days and today included).
  int get daysLogged => days.where((j) => j.day.logged).length;

  bool get isEmpty => daysLogged == 0;
}

/// The target a day is judged against: the target in force on [day] in the
/// recorded history (a day before the first entry uses that first one,
/// `assumed`); null with no history or a calorie target of 0 (a zero target
/// judges nothing: every day would read "over"). The ONE app rule for a day's
/// target (OI-538 Landing 4c): Nutrition History, the Reports card and the
/// server's port (`supabase/functions/_shared/on_target.ts` `dayTargetOf`)
/// all use it.
DayTarget? dayTargetFor(String day, List<TargetEntry> entries) {
  final hit = TargetHistoryService.targetFor(day, entries);
  if (hit == null || hit.entry.calories <= 0) return null;
  return (
    calories: hit.entry.calories.toDouble(),
    protein: hit.entry.protein.toDouble(),
    carbs: hit.entry.carbs.toDouble(),
    fat: hit.entry.fat.toDouble(),
    assumed: hit.assumed,
  );
}

/// "Nutrition on target" over the last seven IST days ending today (the
/// window the weekly report uses, `istDatesEnding(7, now)`), by the History
/// screen's own day rule (founder decision 3, 2026-12-01: on-target days over
/// judged days). [judged] counts complete days that have a target (today and
/// a partial day are never judged); [hasTarget] says whether any day of the
/// window has one, so the card can tell "no target" from "nothing judged yet".
/// [avgCalories] and [avgProtein] are over the [completeDays], as in the weekly
/// AI report (`completeDayAverages`); null without one.
typedef WeekOnTarget = ({
  int daysLogged,
  int completeDays,
  int onTarget,
  int judged,
  bool hasTarget,
  double? avgCalories,
  double? avgProtein,
});

WeekOnTarget weekOnTarget(NutritionHistoryInputs inputs, String todayKey) {
  final today = parseDayKey(todayKey);
  if (today == null) {
    return (
      daysLogged: 0,
      completeDays: 0,
      onTarget: 0,
      judged: 0,
      hasTarget: false,
      avgCalories: null,
      avgProtein: null,
    );
  }
  final fromDay = dayKeyOf(today.subtract(const Duration(days: 6)));
  final series = buildNutritionDays(inputs.rows, inputs.waterByDay,
      fromDay: fromDay, toDay: todayKey);
  final days = judgeDays(
      series, (day) => dayTargetFor(day, inputs.targets), todayKey);
  final judged = days.where((j) => j.isComplete && j.target != null);
  return (
    daysLogged: days.where((j) => j.day.logged).length,
    completeDays: days.where((j) => j.isComplete).length,
    onTarget: judged.where((j) => j.status == DayStatus.onTarget).length,
    judged: judged.length,
    hasTarget: days.any((j) => j.target != null),
    avgCalories: averageOf(days, NutritionMetric.calories, todayKey).avg,
    avgProtein: averageOf(days, NutritionMetric.protein, todayKey).avg,
  );
}

/// The days of [recentDays], built alone: for a reader that does not need the
/// whole history (AS4b-3).
List<JudgedDay> recentNutritionDays(
    NutritionHistoryInputs inputs, String todayKey) {
  final today = parseDayKey(todayKey);
  if (today == null) return const [];
  final series = buildNutritionDays(inputs.rows, inputs.waterByDay,
      fromDay:
          dayKeyOf(today.subtract(const Duration(days: kLoggingWindowDays))),
      toDay: todayKey);
  return judgeDays(
      series, (day) => dayTargetFor(day, inputs.targets), todayKey);
}

/// The Reports card's figures and the averages of the Weekly Report's row;
/// rebuilt as the History screen's provider is, and after any write to the food
/// log (a sync writes a meal without telling [dailyNutritionProvider]).
final weekOnTargetProvider = Provider<WeekOnTarget?>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  if (token == '<anon>') return null;
  ref.watch(restoreCompletedTickProvider);
  ref.watch(dailyNutritionProvider);
  ref.watch(macroTargetsProvider);
  rebuildAfterWrites(ref, [HiveService.instance.nutritionBox]);
  return weekOnTarget(NutritionRepository.instance.loadHistoryInputs(),
      istTodayStr());
});

/// The longest history the screen builds (ten years).
const int kHistoryMaxDays = 3653;

/// Pure assembly (tested without Riverpod).
NutritionHistoryData buildNutritionHistoryData({
  required NutritionHistoryInputs inputs,
  required String todayKey,
  required List<WeightEntryData> weights,
  int Function(String day)? waterTargetOf,
}) {
  // Never further back than [kHistoryMaxDays]: one garbled row dated decades
  // ago must not build a series of hundreds of thousands of days.
  final today = parseDayKey(todayKey);
  final floor = today == null
      ? todayKey
      : dayKeyOf(today.subtract(const Duration(days: kHistoryMaxDays - 1)));
  var fromDay = todayKey;
  for (final candidate in [inputs.onboardingDay, firstMealDay(inputs.rows)]) {
    if (candidate != null && candidate.compareTo(fromDay) < 0) {
      fromDay = candidate;
    }
  }
  if (fromDay.compareTo(floor) < 0) fromDay = floor;
  final series = buildNutritionDays(inputs.rows, inputs.waterByDay,
      fromDay: fromDay, toDay: todayKey);
  final entries = inputs.targets;
  final days =
      judgeDays(series, (day) => dayTargetFor(day, entries), todayKey,
          waterTargetOf: waterTargetOf);
  return NutritionHistoryData(
    todayKey: todayKey,
    fromDay: fromDay,
    days: days,
    hasTargets: entries.isNotEmpty,
    firstTargetDay: entries.isEmpty ? null : entries.first.from,
    weights: weights,
    trainingDays: inputs.trainingDays,
    foods: topFoods(inputs.rows, fromDay: fromDay, toDay: todayKey),
    insights: nutritionInsights(days, inputs.trainingDays, todayKey),
  );
}

final nutritionHistoryProvider = Provider<NutritionHistoryData>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  final todayKey = istTodayStr();
  // '<anon>' = no session to read (sign-out / account-swap window).
  if (token == '<anon>') {
    return NutritionHistoryData(todayKey: todayKey, fromDay: todayKey);
  }
  // Rebuild triggers: a restore, a meal log or day rollover, a target change,
  // a water log, a weigh-in; for the water targets also the profile, the user's
  // own target and the plan's days.
  ref.watch(restoreCompletedTickProvider);
  ref.watch(dailyNutritionProvider);
  ref.watch(macroTargetsProvider);
  ref.watch(waterIntakeProvider);
  final weights = ref.watch(weightHistoryProvider);
  final water = ref.watch(waterNumbersProvider);
  ref.watch(calendarWeekProvider);
  final trainsOn = planDaysReader(ref);
  // Today's alone, as the card has it: the phone can tell more steps for a past
  // day weeks later, and a day that was met must not turn into a missed one.
  final todayMore = ref.watch(waterStepsProvider);
  return buildNutritionHistoryData(
    inputs: NutritionRepository.instance.loadHistoryInputs(),
    todayKey: todayKey,
    weights: weights,
    waterTargetOf: (day) =>
        waterOn(water, water.ownMl == null ? trainsOn(day) : null,
            moreMl: day == todayKey ? todayMore : 0),
  );
});
