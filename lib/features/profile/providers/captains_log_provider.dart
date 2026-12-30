// AS2b1 (OI-299): the Captain's Log of the signed-in user. Plan
// docs/plans/athlete-state-as2b-captains-log-screen.md, D4, D5; the weight entry:
// athlete-state-as2b2-weight-direction.md, D1, D4; usual sleep and steps:
// athlete-state-as2d4-bonus-entries.md, D3; lift progress:
// athlete-state-as5a2-lift-progress.md, D5; daily burn:
// athlete-state-as4a1-daily-burn.md, D3.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/target_inputs.dart' show plannedBurnOf;
import 'package:icanbefitter/core/utils/unit_prefs_rule.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show calendarWeekProvider, weightHistoryProvider;
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/training_hour.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress_reader.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../services/calorie_safety.dart';
import '../services/captains_log.dart';
import '../services/health_habits.dart';
import 'daily_burn_provider.dart';
import 'goal_forecast_provider.dart';
import 'profile_provider.dart';

/// Kinds already reported in this app run: the provider rebuilds on every log,
/// and one broken fact must not send a report each time.
final Set<CaptainsLogKind> _reported = <CaptainsLogKind>{};

@visibleForTesting
void debugResetCaptainsLogReports() => _reported.clear();

/// Tests only: thrown while the entry of this kind is built.
@visibleForTesting
CaptainsLogKind? debugFailCaptainsLogKind;

/// Null when signed out or while the session is closing.
///
/// Nothing is stored: the provider is the cache and lives while a reader
/// watches it. It follows the food history (meals, targets, a restore, the day
/// rollover), the weight trend of `goalForecastProvider` (weigh-ins, goal, a
/// restore, the day rollover), the burn the calorie target stands on, the units
/// setting and the calendar week (a new
/// list after every workout write; the streak number is no signal, it often
/// stays equal). The weight entry takes its today with the trend, the others
/// theirs from the food history, so those speak of one day; when that history
/// cannot be read, the five that need it are `failed` (the burn one through
/// `dailyBurnProvider`). Usual sleep and steps
/// have no signal: they are read anew each time the log is built, which is when
/// it opens and when Home looks. They and lift progress (which follows the
/// calendar week) take today from the clock, not from the
/// food history, so they do not fail with it; between midnight and the day
/// rollover (which rebuilds every entry) a build can see them a day ahead of
/// the others. That moves the edges of their windows only: no entry names a
/// day.
final captainsLogProvider = Provider.autoDispose<CaptainsLog?>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  if (token == '<anon>') return null;
  if (HiveUserSession.currentOwnerFullId == null) return null;
  ref.watch(calendarWeekProvider);

  // Inside the guards: a failure here fails the entries that need it.
  late final history = ref.watch(nutritionHistoryProvider);
  late final logging = loggingConsistency(
      [for (final j in history.days) j.day], history.todayKey);

  CaptainsLogEntry? build(CaptainsLogKind kind) {
    if (debugFailCaptainsLogKind == kind) throw StateError('test: $kind');
    switch (kind) {
      case CaptainsLogKind.trainingDays:
        final workouts = WorkoutRepository.instance;
        return trainingDaysEntry(
          trainingPattern(
              sessionDaysOf(workouts.getWorkoutLogs()), history.todayKey),
          usualTrainingHour(workouts.getRecentWorkoutCompletionHours()),
        );
      case CaptainsLogKind.liftProgress:
        return liftProgressEntry(
            liftsProgress(HiveService.instance.workoutBox, istTodayStr()));
      case CaptainsLogKind.weightDirection:
        // Watched on its own: a change of unit leaves the forecast view equal.
        ref.watch(userProfileProvider.select((p) => p[kUnitsSystemKey]));
        final view = ref.watch(goalForecastProvider);
        if (view == null) throw StateError('weight trend: no forecast view');
        final fromKg = ref.watch(userProfileProvider
            .select((p) => lessCaloriesFromKg(p, nowWall())));
        return weightDirectionEntry(view.trend,
            metric: UserRepository.instance.getUnitsMetric(),
            mayLose: fromKg != null && (view.weightKg ?? 0) >= fromKg);
      case CaptainsLogKind.dailyBurn:
        final burn = ref.watch(dailyBurnProvider);
        // When to look again; the value comes from the box, as on MY TARGETS: a
        // restore writes the box alone, and rebuilds the log by its food history.
        ref.watch(userProfileProvider
            .select((p) => (plannedBurnOf(p), plannedTargetOf(p))));
        final profile = UserRepository.instance.getProfile() ?? const {};
        return burn == null
            ? null
            : dailyBurnEntry(burn.reading,
                floorKcal: burn.floorKcal,
                tooLow: burn.tooLow,
                planned: plannedBurnOf(profile),
                target: plannedTargetOf(Map<String, dynamic>.from(profile)));
      case CaptainsLogKind.loggingDays:
        return loggingDaysEntry(logging);
      case CaptainsLogKind.proteinMeal:
        final days = recentDays(history.days, history.todayKey);
        return proteinMealEntry(proteinShortFact(days), slotProteinLine(days),
            fullDays: proteinFullDays(days));
      case CaptainsLogKind.favouriteFoods:
        final from = logging.fromDay, to = logging.toDay;
        if (from == null || to == null) {
          return favouriteFoodsEntry(const {}, windowDays: 0);
        }
        final rows = NutritionRepository.instance.loadHistoryInputs().rows;
        return favouriteFoodsEntry(
          {
            for (final slot in kMealSlots)
              slot: topFoods(rows, fromDay: from, toDay: to, slot: slot),
          },
          windowDays: logging.windowDays,
        );
      case CaptainsLogKind.usualSleep:
        return usualSleepEntry(usualSleep(
            HealthReadService.instance.sleepHoursByDay(), istTodayStr()));
      case CaptainsLogKind.usualSteps:
        final health = HealthReadService.instance;
        return usualStepsEntry(usualSteps(health.stepsByDay(), istTodayStr(),
            checkedOn: health.stepsCheckedOn()));
    }
  }

  return captainsLogOf(build, onError: (kind, e, st) {
    debugPrint('[captainsLogProvider] ${kind.name}: $e');
    if (!_reported.add(kind)) return;
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'captains_log_${kind.name}'));
  });
});

/// Reads everything the log is made from again. A provider that threw keeps its
/// error until it is told to go, so refreshing the log alone would repeat it.
void retryCaptainsLog(WidgetRef ref) {
  ref.invalidate(weightHistoryProvider);
  ref.invalidate(goalForecastProvider);
  ref.invalidate(nutritionHistoryProvider);
  ref.invalidate(dailyBurnProvider);
  ref.invalidate(captainsLogProvider);
}
