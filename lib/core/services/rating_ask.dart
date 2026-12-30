// When the store's own rating box is asked for (docs/plans/
// 2026-12-30-ai-stops-after-week-four.md, unit A). The store decides whether it
// shows, and never says so: a stamp here means "asked", not "rated".

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';

import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

enum RatingAskKind { third, weekFour }

/// Which ask is due after a finished workout, or null. The first: from the
/// third workout day on, once. The second: once, on the Monday or Tuesday of
/// phase 1's fourth week, on a later day than the first.
RatingAskKind? ratingAskDue({
  required int workoutDays,
  required int phase,
  required DateTime? planStart,
  required DateTime today,
  required String? firstAskedOn,
  required String? secondAskedOn,
}) {
  if (firstAskedOn == null) {
    return workoutDays >= 3 ? RatingAskKind.third : null;
  }
  if (secondAskedOn != null || firstAskedOn == istDateStr(today)) return null;
  if (phase != 1 || planStart == null) return null;
  // Calendar days, whatever the zone of the two values.
  final day = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(planStart.year, planStart.month, planStart.day))
      .inDays;
  return day == 21 || day == 22 ? RatingAskKind.weekFour : null;
}

class RatingAsk {
  RatingAsk._();
  static final RatingAsk instance = RatingAsk._();

  static const firstKey = 'rating_first_asked_on';
  static const secondKey = 'rating_second_asked_on';

  /// Shows the store's box; false when this device has none.
  @visibleForTesting
  static Future<bool> Function() request = _requestFromStore;

  @visibleForTesting
  static bool onWeb = kIsWeb;

  static Future<bool> _requestFromStore() async {
    final review = InAppReview.instance;
    if (!await review.isAvailable()) return false;
    await review.requestReview();
    return true;
  }

  // Both live as long as the app runs, each for one account.
  String? _finishedBy;
  String? _paywallSeenOn;

  /// A workout was finished and saved just now.
  void workoutFinished() => _finishedBy = HiveUserSession.currentOwnerFullId;

  /// The PRO sheet was opened: no rating request for the rest of the day.
  void paywallShown() => _paywallSeenOn = istDateStr(nowWall());

  /// This finished workout asks for nothing (a promotion has the moment).
  void skip() => _finishedBy = null;

  bool get waiting =>
      !onWeb &&
      _finishedBy != null &&
      _finishedBy == HiveUserSession.currentOwnerFullId;

  /// Asks when an ask is due. One finished workout is looked at once.
  Future<void> askIfDue() async {
    if (!waiting) return;
    _finishedBy = null;
    try {
      final today = nowWall();
      if (_paywallSeenOn == istDateStr(today)) return;
      final due = ratingAskDue(
        workoutDays: WorkoutReadService.instance.completedWorkoutDayCount(),
        phase: (UserRepository.instance.getProgress()?['current_phase'] as num?)
                ?.toInt() ??
            1,
        planStart: WorkoutScheduleReadService.instance.getPlanStartDate(),
        today: today,
        firstAskedOn: MigratedKey.read<String>(firstKey),
        secondAskedOn: MigratedKey.read<String>(secondKey),
      );
      if (due == null) return;
      final owner = HiveUserSession.currentOwnerFullId;
      if (!await request()) return;
      if (HiveUserSession.currentOwnerFullId != owner) return;
      await MigratedKey.write(
          due == RatingAskKind.third ? firstKey : secondKey, istDateStr(today));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'rating_ask'));
    }
  }

  @visibleForTesting
  void reset() {
    _finishedBy = null;
    _paywallSeenOn = null;
    request = _requestFromStore;
    onWeb = kIsWeb;
  }
}
