// AS6e-1c (OI-300): the facts a Progress Review is written from, off the phone's
// own data. Plan docs/plans/athlete-state-as6e1b-review-app.md, section 3.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show weightHistoryProvider;
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart'
    show loggingConsistency;
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart'
    show proteinShortFact, recentDays;

import '../services/captains_log.dart';
import '../services/progress_review_findings.dart';
import '../services/progress_review_flag.dart';
import 'captains_log_provider.dart';
import 'goal_forecast_provider.dart';
import 'own_logs_back.dart';
import 'profile_provider.dart' show userProfileProvider;

sealed class ReviewInputs {
  const ReviewInputs();
}

/// The switch is off, nobody is signed in, or the user's logs are not all back
/// on this phone: nothing may be said about them.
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
    required this.profileGap,
    required this.partFailed,
  });

  /// Whose facts these are: a request must not carry them for anybody else.
  final String owner;

  final ReviewMaterial material;

  /// The safety flags of the phone; with one of them a review is reduced.
  final List<String> flags;

  /// The date of birth, the height or every weight is missing in the profile:
  /// asked of the profile, since the flags for it have other causes too.
  final bool profileGap;

  /// An entry of the log that a review looks at could not be read: a review with
  /// a hole would be the one for life.
  final bool partFailed;
}

const _looksAt = {
  CaptainsLogKind.trainingDays,
  CaptainsLogKind.liftProgress,
  CaptainsLogKind.usualSleep,
  CaptainsLogKind.usualSteps,
};

/// Watched by the screen alone, so nothing of it is worked out all day.
final progressReviewInputsProvider = Provider.autoDispose<ReviewInputs>((ref) {
  if (!ProgressReviewFlag.enabled || !ownLogsAreBack(ref)) {
    return const ReviewInputsWaiting();
  }
  try {
    final log = ref.watch(captainsLogProvider);
    final goal = ref.watch(goalForecastProvider);
    if (log == null || goal == null) return const ReviewInputsWaiting();
    final food = ref.watch(nutritionHistoryProvider);
    final profile = ref.watch(userProfileProvider);
    final ins = weighIns(
        [for (final e in ref.watch(weightHistoryProvider)) (e.date, e.weight)]);
    return ReviewInputsRead(
      owner: HiveUserSession.currentOwnerFullId!, // of the boxes just read
      material: reviewMaterial(
        log: log,
        goal: goal,
        ins: ins,
        logging:
            loggingConsistency([for (final j in food.days) j.day], food.todayKey),
        protein: proteinShortFact(recentDays(food.days, food.todayKey)),
        todayKey: food.todayKey,
      ),
      flags: reviewFlags(
          profile: profile, ins: ins, days: food.days, todayKey: food.todayKey),
      profileGap: _missing(profile['date_of_birth']) ||
          _missing(profile['height_cm']) ||
          _missing(profile['current_weight_kg']) && ins.isEmpty,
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

bool _missing(Object? v) => v == null || v == '' || v == 0;
