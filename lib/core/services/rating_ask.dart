// When the store's own rating box is asked for (docs/plans/
// 2026-12-30-ai-stops-after-week-four.md, unit A). The store decides whether it
// shows, and never says so: a stamp here means "asked", not "rated".

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';

import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

enum RatingAskKind { third, weekFour }

/// Which ask is due after a finished workout, or null. The first: from the
/// third workout day on, once. The second: once, on the Monday or Tuesday of
/// phase 1's fourth week, on a later day than the first. That week is the last
/// one before [aiEndsAt], which stays when a plan is made again; without an end
/// date it is counted from [planStart].
RatingAskKind? ratingAskDue({
  required int workoutDays,
  required int phase,
  required DateTime? planStart,
  required DateTime? aiEndsAt,
  required DateTime today,
  required String? firstAskedOn,
  required String? secondAskedOn,
}) {
  if (firstAskedOn == null) {
    return workoutDays >= 3 ? RatingAskKind.third : null;
  }
  if (secondAskedOn != null || firstAskedOn == istDateStr(today)) return null;
  final end = aiEndsAt == null ? null : istDateOf(aiEndsAt);
  final start = end == null
      ? planStart
      : DateTime.utc(end.year, end.month, end.day - 28);
  if (phase != 1 || start == null) return null;
  // Today in India, as the stamps are; the start is a stored calendar day.
  final ist = istDateOf(today);
  final day = DateTime.utc(ist.year, ist.month, ist.day)
      .difference(DateTime.utc(start.year, start.month, start.day))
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

  // Both live as long as the app runs, each for one account on one day.
  (String?, String)? _finished;
  (String?, String)? _paywallSeen;

  static (String?, String) get _now =>
      (HiveUserSession.currentOwnerFullId, istDateStr(nowWall()));

  /// A workout was finished and saved just now.
  void workoutFinished() => _finished = _now;

  /// The PRO sheet was opened: no rating request for the rest of the day.
  void paywallShown() => _paywallSeen = _now;

  /// This finished workout asks for nothing (a promotion has the moment).
  void skip() => _finished = null;

  bool get waiting =>
      !onWeb &&
      HiveUserSession.currentOwnerFullId != null &&
      _finished == _now;

  /// Asks when an ask is due. One finished workout is looked at once.
  Future<void> askIfDue() async {
    if (!waiting) return;
    _finished = null;
    try {
      final today = nowWall();
      if (_paywallSeen == _now) return;
      final due = ratingAskDue(
        workoutDays: WorkoutReadService.instance.completedWorkoutDayCount(),
        phase: (UserRepository.instance.getProgress()?['current_phase'] as num?)
                ?.toInt() ??
            1,
        planStart: WorkoutScheduleReadService.instance.getPlanStartDate(),
        aiEndsAt: FreeAiWindow.instance.endsAt,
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
    _finished = null;
    _paywallSeen = null;
    request = _requestFromStore;
    onWeb = kIsWeb;
  }
}
