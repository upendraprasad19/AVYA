// AS2b1 (OI-299): the Captain's Log of the signed-in user. Plan
// docs/plans/athlete-state-as2b-captains-log-screen.md, D4, D5.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show calendarWeekProvider;
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/training_hour.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';

import '../services/captains_log.dart';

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
/// rollover) and the calendar week (a new list after every workout write; the
/// streak number is no signal, it often stays equal). Every entry takes its
/// today from the food history, so all of them speak of one day; when that
/// history cannot be read, all of them are `failed`.
final captainsLogProvider = Provider.autoDispose<CaptainsLog?>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  if (token == '<anon>') return null;
  if (HiveUserSession.currentOwnerFullId == null) return null;
  ref.watch(calendarWeekProvider);

  // Inside the guards: a failure here fails the entries that need it.
  late final history = ref.watch(nutritionHistoryProvider);
  late final logging = loggingConsistency(
      [for (final j in history.days) j.day], history.todayKey);

  CaptainsLogEntry build(CaptainsLogKind kind) {
    if (debugFailCaptainsLogKind == kind) throw StateError('test: $kind');
    switch (kind) {
      case CaptainsLogKind.trainingDays:
        final workouts = WorkoutRepository.instance;
        return trainingDaysEntry(
          trainingPattern(
              sessionDaysOf(workouts.getWorkoutLogs()), history.todayKey),
          usualTrainingHour(workouts.getRecentWorkoutCompletionHours()),
        );
      case CaptainsLogKind.loggingDays:
        return loggingDaysEntry(logging);
      case CaptainsLogKind.proteinMeal:
        return proteinMealEntry(
            proteinShortFact(history.days), slotProteinLine(history.days));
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
    }
  }

  return captainsLogOf(build, onError: (kind, e, st) {
    debugPrint('[captainsLogProvider] ${kind.name}: $e');
    if (!_reported.add(kind)) return;
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'captains_log_${kind.name}'));
  });
});
