// The Sunday recap and the weekly aim on Home (first month 5): free users only,
// PRO has its weekly report.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/weekly_aim_store.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/services/rest_day_line.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';
import 'package:icanbefitter/shared/providers/after_box_writes.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_show_context.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_estimate.dart';

import '../services/week_recap.dart';
import 'profile_provider.dart';

typedef WeekRecap = ({
  String monday,
  WeekFacts week,

  /// This week, on its Sunday: today's food does not count yet.
  bool running,
  bool openToday,

  /// No workout before this week.
  bool first,
  bool everTrained,
  String? seal,
  BestLift? best,
  int? proteinGrams,
  AimResult? result,

  /// Taken for the coming week; else [offer] is asked.
  WeeklyAim? taken,
  WeeklyAim? offer,

  /// The coming week's first workout.
  RecapWorkout? next,
});

typedef HomeAim = ({AimResult result, String? line});

final _aimRevision = Provider<int>((ref) {
  final revision = WeeklyAimStore.instance.revision;
  void onChange() => ref.invalidateSelf();
  revision.addListener(onChange);
  ref.onDispose(() => revision.removeListener(onChange));
  return revision.value;
});

/// Signed in, free, and not switched off.
final hasWeekRecapProvider = Provider<bool>((ref) =>
    ref.watch(authUserIdTokenProvider) != '<anon>' &&
    !ref.watch(subscriptionInfoProvider).isPro &&
    WeeklyAimStore.enabled);

/// What the week's numbers are read from.
void _watchTheWeek(Ref ref) {
  ref.watch(_aimRevision);
  ref.watch(restoreCompletedTickProvider);
  ref.watch(todayWorkoutProvider);
  ref.watch(userProfileProvider);
  ref.watch(dailyNutritionProvider);
  ref.watch(macroTargetsProvider);
  rebuildAfterWrites(ref, [HiveService.instance.nutritionBox]);
}

({WeekFacts week, List<JudgedDay> food}) _factsOf(Ref ref, String monday) {
  final rowFor =
      ref.read(workoutScheduleReadServiceProvider).getScheduleForDate;
  final from = DaySwapRules.utcDate(monday);
  final held = UnfinishedWorkoutStore.heldDay();
  final days = [
    for (var i = 0; i < 7; i++)
      stripDayOf(
          rowFor, DateTime(from.year, from.month, from.day + i), nowWall(),
          heldDay: held),
  ];
  final counts = weekTrainingCounts(days.map((d) => d.status));
  final inputs = NutritionRepository.instance.loadHistoryInputs();
  final today = istTodayStr();
  final food = judgeDays(
      buildNutritionDays(inputs.rows, inputs.waterByDay,
          fromDay: monday, toDay: DaySwapRules.addDays(monday, 6)),
      (day) => dayTargetFor(day, inputs.targets),
      today);
  return (
    week: (
      days: days,
      done: counts.done,
      planned: counts.planned,
      meals: food.where((d) => d.day.logged).length,
      protein: proteinDaysOf(food, today),
      doneNames: {
        for (final d in days)
          if (d.status == CalendarDayStatus.completed)
            dayKeyOf(d.date): '${d.row?['workout_name'] ?? ''}'.trim(),
      },
    ),
    food: food,
  );
}

/// Null for whoever has no recap.
final weekRecapProvider = Provider.autoDispose<WeekRecap?>((ref) {
  if (!ref.watch(hasWeekRecapProvider)) return null;
  _watchTheWeek(ref);
  final now = istMidnight(nowWall());
  final today = istTodayStr();
  final monday = recapMonday(now);
  final coming = mondayAfter(monday);
  final (:week, :food) = _factsOf(ref, monday);
  final aims = WeeklyAimStore.instance.aims;
  final aim = aims[monday];
  final result = aim == null ? null : aimResultOf(aim, week);
  final sunday = DaySwapRules.addDays(monday, 6);

  // Its first day is the last one to choose what the week is for. A phase that
  // is being built has no days to promise.
  final mayAsk = today.compareTo(coming) <= 0 &&
      !ref.watch(phaseBuildRunningProvider);
  final next = mayAsk ? _firstWorkout(ref, coming) : null;
  final trained = WorkoutReadService.instance.datesWithExerciseLogs();
  double? grams;
  for (final d in food) {
    if ((d.target?.protein ?? 0) > 0) grams = d.target!.protein;
  }
  return (
    monday: monday,
    week: week,
    running: today == sunday,
    openToday: week.days.any((d) =>
        d.isToday &&
        d.status == CalendarDayStatus.planned &&
        !isSickRow(d.row)),
    first: !trained.any((d) => d.compareTo(monday) < 0),
    everTrained: trained.isNotEmpty,
    seal: weekSeal(week.days),
    best: bestLiftOf(
        WorkoutReadService.exlogRows(HiveService.instance.workoutBox).toList(),
        monday,
        sunday),
    proteinGrams: grams?.round(),
    result: result,
    taken: mayAsk ? aims[coming] : null,
    offer: mayAsk ? aimToOffer(week, last: result, next: next) : null,
    next: next,
  );
});

RecapWorkout? _firstWorkout(Ref ref, String monday) {
  final rowFor =
      ref.read(workoutScheduleReadServiceProvider).getScheduleForDate;
  final from = DaySwapRules.utcDate(monday);
  for (var i = 0; i < 7; i++) {
    final d = stripDayOf(
        rowFor, DateTime(from.year, from.month, from.day + i), nowWall());
    if (d.status != CalendarDayStatus.planned || isSickRow(d.row)) continue;
    final minutes = homeShownMinutes(d.row, FinisherShowContextReader.read());
    final name = '${d.row?['workout_name'] ?? ''}'.trim();
    return (
      day: dayKeyOf(d.date),
      name: name.isEmpty ? 'Workout' : name,
      minutes: minutes < 1 ? null : minutes,
    );
  }
  return null;
}

/// This week's aim, for Home. Null without one.
final homeAimProvider = Provider<HomeAim?>((ref) {
  if (!ref.watch(hasWeekRecapProvider)) return null;
  ref.watch(_aimRevision);
  final now = istMidnight(nowWall());
  final monday = dayKeyOf(mondayOfIst(nowWall()));
  final aim = WeeklyAimStore.instance.aims[monday];
  ref.watch(todayWorkoutProvider);
  if (aim == null) return null;
  _watchTheWeek(ref);
  final (:week, :food) = _factsOf(ref, monday);
  ({String name, String? when})? next;
  for (final d in week.days) {
    if (d.status != CalendarDayStatus.planned || isSickRow(d.row)) continue;
    next = (
      name: '${d.row?['workout_name'] ?? 'Workout'}'.trim(),
      when: d.isToday ? null : whenWords(now, d.date),
    );
    break;
  }
  final result = aimResultOf(aim, week);
  JudgedDay? today;
  for (final d in food) {
    if (d.date == istTodayStr()) today = d;
  }
  return (result: result, line: homeAimLine(result, today: today, next: next));
});
