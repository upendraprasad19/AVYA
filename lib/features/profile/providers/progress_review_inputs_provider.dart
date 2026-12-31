// AS6e-1c (OI-300): the facts a Progress Review is written from, off the phone's
// own data. Plan docs/plans/athlete-state-as6e1b-review-app.md, section 3.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show weightHistoryProvider;
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart'
    show JudgedDay, loggingConsistency;
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart'
    show proteinShortFact, recentDays;
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/muscle_week_sets.dart';
import 'package:icanbefitter/features/train/services/training_days_mover.dart';
import 'package:icanbefitter/features/train/services/volume_step_accepts.dart'
    show volumeStepKeyOf;
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress_reader.dart';

import '../repositories/progress_photo_repository.dart';
import '../services/captains_log.dart';
import '../services/progress_review_findings.dart';
import '../services/progress_review_sections.dart';
import 'body_measurements_provider.dart';
import 'captains_log_provider.dart';
import 'goal_forecast_provider.dart';
import 'own_logs_back.dart';
import 'photo_timeline_provider.dart';
import 'profile_provider.dart' show userProfileProvider;
import 'proposals_provider.dart' show proposalsProvider;

sealed class ReviewInputs {
  const ReviewInputs();
}

/// Nobody is signed in, or the user's logs are not all back on this phone: nothing may be said about them.
class ReviewInputsWaiting extends ReviewInputs {
  const ReviewInputsWaiting();
}

/// The profile, the weigh-ins or the food log cannot be read.
class ReviewInputsFailed extends ReviewInputs {
  const ReviewInputsFailed();
}

class ReviewInputsRead extends ReviewInputs {
  const ReviewInputsRead({
    required this.owner,
    required this.material,
    required this.flags,
    required this.gapSpot,
    required this.partFailed,
    this.sections = const [],
  });

  /// Whose facts these are: a request must not carry them for anybody else.
  final String owner;

  final ReviewMaterial material;

  /// The safety flags of the phone; with one of them a review is reduced.
  final List<String> flags;

  /// The date of birth, the height or every weight is missing in the profile:
  /// asked of the profile, since the flags for it have other causes too.
  /// The first figure a review misses in the profile.
  final String? gapSpot;
  bool get profileGap => gapSpot != null;

  /// An entry of the log that a review looks at could not be read: a review with
  /// a hole would be the one for life.
  final bool partFailed;

  /// The lines of the six sections (OI-793).
  final List<ReviewSectionLine> sections;
}

/// Brings the list of the user's photos to this phone. Never throws, and no
/// longer than [_photosWait]: without a network a review is written without them.
final reviewPhotosProvider = Provider<Future<void> Function()>((ref) => () async {
      try {
        await ProgressPhotoRepository.instance
            .refreshIndexIfStale()
            .timeout(_photosWait);
      } catch (_) {
        // The index says on its own what went wrong.
      }
    });
const _photosWait = Duration(seconds: 6);

const _looksAt = {
  CaptainsLogKind.trainingDays,
  CaptainsLogKind.liftProgress,
  CaptainsLogKind.usualSleep,
  CaptainsLogKind.usualSteps,
};

/// The one place that puts the safety flags together.
List<String> _flagsOf(Ref ref) {
  final food = ref.watch(nutritionHistoryProvider);
  return reviewFlags(
    profile: ref.watch(userProfileProvider),
    ins: weighIns(
        [for (final e in ref.watch(weightHistoryProvider)) (e.date, e.weight)]),
    days: food.days,
    todayKey: food.todayKey,
  );
}

/// The safety flags alone, for who asks nothing else (the farewell on Profile).
/// Null while they cannot be known: the logs are not all back, or a read failed.
final reviewFlagsProvider = Provider.autoDispose<List<String>?>((ref) {
  try {
    return ownLogsAreBack(ref) ? _flagsOf(ref) : null;
  } catch (e) {
    debugPrint('[reviewFlagsProvider] ${e.runtimeType}');
    return null;
  }
});

/// Watched by the screen alone, so nothing of it is worked out all day.
final progressReviewInputsProvider = Provider.autoDispose<ReviewInputs>((ref) {
  ref.watch(authUserIdTokenProvider); // c4055a: rebuilt on a change of account
  if (!ownLogsAreBack(ref)) return const ReviewInputsWaiting();
  try {
    final log = ref.watch(captainsLogProvider);
    final goal = ref.watch(goalForecastProvider);
    if (log == null || goal == null) return const ReviewInputsWaiting();
    final food = ref.watch(nutritionHistoryProvider);
    final profile = ref.watch(userProfileProvider);
    final ins = weighIns(
        [for (final e in ref.watch(weightHistoryProvider)) (e.date, e.weight)]);
    final recent = recentDays(food.days, food.todayKey);
    final material = reviewMaterial(
      log: log,
      goal: goal,
      ins: ins,
      logging:
          loggingConsistency([for (final j in food.days) j.day], food.todayKey),
      protein: proteinShortFact(recent),
      todayKey: food.todayKey,
    );
    return ReviewInputsRead(
      owner: HiveUserSession.currentOwnerFullId!, // of the boxes just read
      material: material,
      sections: _sections(ref,
          profile: profile,
          ins: ins,
          recent: recent,
          logsWell: material.findings.any((f) => f.code == 'logging_good'),
          todayKey: food.todayKey),
      flags: _flagsOf(ref),
      gapSpot: _missing(profile['date_of_birth'])
          ? Spot.dateOfBirth
          : _missing(profile['height_cm'])
              ? Spot.height
              : _missing(profile['current_weight_kg']) && ins.isEmpty
                  ? Spot.weight
                  : null,
      partFailed: log.entries.any((e) =>
          e.state == CaptainsLogState.failed && _looksAt.contains(e.kind)),
    );
  } catch (e, st) {
    // Its type alone: the text of an error can hold a value of the user's.
    debugPrint('[progressReviewInputsProvider] ${e.runtimeType}');
    unawaited(ErrorTelemetry.recordNonFatal(
        StateError('the facts of a review: ${e.runtimeType}'), st,
        reason: 'progress_review_inputs'));
    return const ReviewInputsFailed();
  }
});

/// Throws where a box cannot be read: the inputs are then `failed`. A review
/// with a hole would be the one for life.
List<ReviewSectionLine> _sections(
  Ref ref, {
  required Map<dynamic, dynamic> profile,
  required List<(String, double)> ins,
  required List<JudgedDay> recent,
  required bool logsWell,
  required String todayKey,
}) {
  final repo = WorkoutRepository.instance;
  final box = HiveService.instance.workoutBox;
  final stats = repo.getDayOfWeekCompletionStats(weeks: kReviewWalkDays ~/ 7);
  final tape = ref.watch(bodyMeasurementsProvider);
  if (!tape.loaded) throw StateError('the tape measurements');
  final asked = {for (final p in ref.watch(proposalsProvider)) p.key};
  final gender = profile['gender'];
  return [
    ...trainingLines(
        stats,
        PatternDetector.singledOutWeekday(stats,
            recentFromIstDate: dayKeyOf(parseDayKey(todayKey)!
                .subtract(const Duration(days: 14)))),
        todayKey),
    ...strengthLines(liftsProgress(box, todayKey), repo.loadAllExercisePRs(),
        isCompound: ExerciseRepository.instance.isCompoundByExactName),
    ...muscleLines(
        muscleWeekSetsOf(
          todayKey: todayKey,
          dueDays: [for (final d in stats.days) d.istDate],
          rowOf: TrainingDaysMover.rowOf,
          logs: WorkoutReadService.exlogRows(box),
          groupsOf: libraryGroupsOf,
        ),
        (group) => asked.contains(volumeStepKeyOf(group))),
    ...bodyLines(
      ins: ins,
      profile: profile,
      first: HealthReadService.firstBySiteOf(tape.entries),
      latest: tape.latest,
      photos: ref.watch(photoTimelineProvider),
      todayKey: todayKey,
    ),
    ...foodLines(recent,
        logsWell: logsWell,
        gender: gender is String ? gender : null,
        todayKey: todayKey),
  ];
}

bool _missing(Object? v) => v == null || v == '' || v == 0;
