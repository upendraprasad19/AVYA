import 'dart:async';
import 'dart:math' as math;

import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart' show kHistoryMaxDays;
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart' show dayKeyOf, parseDayKey;
import 'package:icanbefitter/features/nutrition/services/past_meals.dart' show mealDaysOf;
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';
import 'package:icanbefitter/shared/models/achievement_badge.dart';

/// Tracks and unlocks achievement badges stored in Hive configBox.
class BadgeService {
  BadgeService._();
  static final BadgeService instance = BadgeService._();

  static const _badgesKey = 'unlockedBadges';

  // Use HiveService singleton instead of Hive.box() directly to avoid
  // HiveError if the box is not yet open.
  Box<dynamic> get _box => HiveService.instance.configBox;

  /// Checks milestones and unlocks any newly earned badges.
  /// Returns the list of newly unlocked BadgeIds (empty if none).
  ///
  /// OI-45 finding 3 / Unit 3a: downgraded from a claimed HIGH-severity race
  /// — confirmed by reading the body that there is genuinely no `await`
  /// between the `_getUnlocked()` read and the `_box.put()` write, so under
  /// Dart's single-threaded event loop nothing can interleave TODAY. This
  /// method and [checkAll] MUST stay fully synchronous (not `async`, no
  /// `await` in the body) to preserve that guarantee — adding one would
  /// reopen a real read-modify-write race with no lock to catch it.
  /// `test/contracts/badge_service_synchronous_invariant_test.dart` fails
  /// loudly if either method's signature ever becomes `async`.
  List<BadgeId> checkAndUnlock({
    required int totalWorkouts,
    required int totalPrs,
    required int currentStreakWeeks,
    required int weightLogCount,
    required bool phase1Complete,
    required bool hasChattedWithAI,
    required bool hasCustomExercise,
    required bool hasFoodWeek,
  }) {
    final unlocked = _getUnlocked();
    final newlyUnlocked = <BadgeId>[];

    void tryUnlock(BadgeId id, bool condition) {
      if (condition && !unlocked.containsKey(id.name)) {
        unlocked[id.name] = DateTime.now().toIso8601String();
        newlyUnlocked.add(id);
      }
    }

    tryUnlock(BadgeId.firstWorkout,   totalWorkouts >= 1);
    tryUnlock(BadgeId.workouts10,     totalWorkouts >= 10);
    tryUnlock(BadgeId.workouts50,     totalWorkouts >= 50);
    tryUnlock(BadgeId.firstPr,        totalPrs >= 1);
    tryUnlock(BadgeId.prs5,           totalPrs >= 5);
    tryUnlock(BadgeId.phase1Complete, phase1Complete);
    tryUnlock(BadgeId.streak4Weeks,   currentStreakWeeks >= 4);
    tryUnlock(BadgeId.streak8Weeks,   currentStreakWeeks >= 8);
    tryUnlock(BadgeId.streak12Weeks,  currentStreakWeeks >= 12);
    tryUnlock(BadgeId.nutritionWeek,  hasFoodWeek);
    tryUnlock(BadgeId.weightLogged30, weightLogCount >= 30);
    tryUnlock(BadgeId.aiCoachChat,    hasChattedWithAI);
    tryUnlock(BadgeId.customExercise, hasCustomExercise);
    // Every current user is an early adopter
    tryUnlock(BadgeId.earlyAdopter, true);

    if (newlyUnlocked.isNotEmpty) {
      _box.put(_badgesKey, unlocked);
    }
    return newlyUnlocked;
  }

  Map<String, String> _getUnlocked() {
    final raw = _box.get(_badgesKey);
    if (raw == null) return {};
    return Map<String, String>.from(raw as Map);
  }

  List<AchievementBadge> getAllWithStatus() {
    final unlocked = _getUnlocked();
    return AchievementBadge.all.map((b) {
      final iso = unlocked[b.id.name];
      return AchievementBadge(
        id: b.id,
        name: b.name,
        description: b.description,
        emoji: b.emoji,
        unlockedAt: iso != null ? DateTime.tryParse(iso) : null,
      );
    }).toList();
  }

  int get unlockedCount => _getUnlocked().length;

  /// PURE, synchronous. The number of exercise-log rows that RAISED an
  /// earlier record by the app's one PR rule (`prFlagDetailsOf`,
  /// `PrFlag.beaten`; OI-538 Landing 4e-i-b3-i): a row is counted when it is
  /// its name's PR for its day and strictly above what the PR list showed
  /// before that day (the earlier days' best or the undated best). Every
  /// logging type counts, one row per name per day; a first-ever log never
  /// counts; an undated row, or one whose date does not parse, is never
  /// counted (it raises the bar, as the PR list does). [keyedRows] are
  /// `WorkoutReadService.keyedExlogRows` (Hive key, row).
  static int countBeatenPrs(
      Iterable<MapEntry<String, Map<String, dynamic>>> keyedRows) {
    return countPrDays(
        prFlagDetailsOf(keyedRows).values.where((f) => f.beaten));
  }

  /// PURE. Whether [dayKeys] (IST `YYYY-MM-DD`) hold seven days in a row, now or at any time before (OI-427: "Log
  /// meals every day for a week").
  static bool sevenDaysInARow(Iterable<String> dayKeys) {
    final days = dayKeys.toSet();
    return days.any((key) {
      final first = parseDayKey(key);
      if (first == null) return false;
      return List.generate(6, (i) => dayKeyOf(DateTime.utc(first.year, first.month, first.day + i + 1)))
          .every(days.contains);
    });
  }

  /// Convenience: gathers all stats from Hive and checks all badge conditions.
  /// Call this after any trigger event (workout complete, meal logged, weight logged, etc.).
  /// Never throws: its callers have saved a meal, a weight or a workout, and that must not look failed.
  List<BadgeId> checkAll() {
    try {
      return _checkAll();
    } catch (e, st) {
      // Once per run of the app: a card asks again on every rebuild.
      if (!_failureReported) unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'badge_check'));
      _failureReported = true;
      return const [];
    }
  }

  static bool _failureReported = false;

  List<BadgeId> _checkAll() {
    final hive = HiveService.instance;

    // Rows come from the shared `exlog_` key predicate (the `type` field is
    // stamped only by the restore writer), and a PR is computed from the rows
    // themselves by the app's one rule, never from the stored `is_pr`.
    final int totalPrs = countBeatenPrs(
        WorkoutReadService.keyedExlogRows(hive.workoutBox).toList());
    bool hasCustomExercise = false;

    for (final key in hive.customBox.keys) {
      if (key is String && key.startsWith('custom_exercise_')) {
        hasCustomExercise = true;
        break;
      }
    }

    final progress = hive.userBox.get('progress') as Map? ?? {};
    final streakWeeks = (progress['current_streak_weeks'] as int?) ?? 0;
    final currentPhase = (progress['current_phase'] as int?) ?? 1;
    // OI-696: the lifetime total that the rank rule, the Profile count and the morning push state; it never falls, so a
    // deleted workout or a phone that holds fewer days keeps no badge back. The completed days on this phone count when
    // they are more (the total is healed up to them at the next completion).
    final total = progress['total_workouts_done'];
    final int totalWorkouts = math.max(total is num && total.isFinite ? total.toInt() : 0,
        WorkoutReadService.instance.completedWorkoutDayCount());
    // Phase 1 complete if user graduated to phase 2+
    final phase1Complete = currentPhase >= 2;

    int weightLogCount = 0;
    for (final key in hive.healthBox.keys) {
      if (key is String && key.startsWith('weight_')) weightLogCount++;
    }

    // A message of the user, not just any row: the sign-up writes its commitment into the same box, and a restore brings
    // the rows of a food scan and of app events, which are no chat.
    final hasChattedWithAI = hive.coachBox.values.any((v) =>
        v is Map &&
        '${v['user_message'] ?? ''}'.trim().isNotEmpty &&
        !CoachInteractionRepository.nonChatAnalysisChannels
            .contains(v['channel']));

    // The days with a dot in the meal calendar; read only while the badge is still open.
    final hasFoodWeek = !_getUnlocked().containsKey(BadgeId.nutritionWeek.name) &&
        sevenDaysInARow(mealDaysOf(
                NutritionRepository.instance.nutritionRows(), istTodayStr(),
                maxDays: kHistoryMaxDays)
            .logged);

    return checkAndUnlock(
      totalWorkouts: totalWorkouts,
      totalPrs: totalPrs,
      currentStreakWeeks: streakWeeks,
      weightLogCount: weightLogCount,
      phase1Complete: phase1Complete,
      hasChattedWithAI: hasChattedWithAI,
      hasCustomExercise: hasCustomExercise,
      hasFoodWeek: hasFoodWeek,
    );
  }
}
