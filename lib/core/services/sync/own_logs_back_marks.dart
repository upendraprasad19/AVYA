// OI-744: which parts of the user's own history are on THIS phone. A full
// restore brings back all of what the phone lacks, so one good restore of a part
// is enough: from then on the phone holds it and writes to it itself. The marks
// say when each part last came back, and "the own logs are back" asks that every
// part did within the last [kOwnLogsBackMaxAgeDays] days.
//
//   * WRITER: `SyncService._settleRestoreMarker`, after a restore that reached
//     its end, for each part that reported no failure.
//   * READER: `SyncService.ownLogsBackForCurrentUser`, which also waits until
//     this run's restore is over.
//
// A mark lies in the box that holds its data (`own_logs_back_<op type>` = an IST
// day): a box that was damaged and is opened anew (`HiveUserSession._openRoot`)
// loses its marks with its rows. The boxes belong to one account, and so do the
// marks. They are never sent to the cloud.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../../utils/ist_date.dart';
import '../error_telemetry.dart';
import '../hive_service.dart';

/// After so many days without a good restore a part counts as missing again: a
/// phone that lay in a drawer does not know what was logged on another one.
const int kOwnLogsBackMaxAgeDays = 7;

/// The box a restored part lives in.
enum OwnLogsBox { user, workout, nutrition, health }

/// Every part the Captain's Log, the suggestions, the Progress Review and the
/// coach's log count from or ask, by the op type its restore reports a failure
/// under.
const Map<String, OwnLogsBox> kOwnLogsParts = {
  'restore_user_profile': OwnLogsBox.user,
  'restore_user_progress': OwnLogsBox.user,
  'restore_user_preferences': OwnLogsBox.user,
  'restore_saved_diet_plan': OwnLogsBox.user,
  'restore_workout_plan': OwnLogsBox.workout,
  'restore_workout_logs': OwnLogsBox.workout,
  'restore_schedule_completions': OwnLogsBox.workout,
  'restore_scheduled_workouts': OwnLogsBox.workout,
  'restore_deleted_template_ids': OwnLogsBox.workout,
  'restore_exercise_logs': OwnLogsBox.workout,
  'restore_exercise_log_sets_fetch': OwnLogsBox.workout,
  'restore_nutrition_logs': OwnLogsBox.nutrition,
  'restore_nutrition_slots': OwnLogsBox.nutrition,
  'restore_water_logs': OwnLogsBox.health,
  'restore_weight_logs': OwnLogsBox.health,
  'restore_sleep_logs': OwnLogsBox.health,
  'restore_steps_logs': OwnLogsBox.health,
};

abstract final class OwnLogsBackMarks {
  static String keyOf(String part) => 'own_logs_back_$part';

  static Box _box(OwnLogsBox b) {
    final hive = HiveService.instance;
    return switch (b) {
      OwnLogsBox.user => hive.userBox,
      OwnLogsBox.workout => hive.workoutBox,
      OwnLogsBox.nutrition => hive.nutritionBox,
      OwnLogsBox.health => hive.healthBox,
    };
  }

  /// Notes today's IST day for every part that is not in [failed]. The caller
  /// has checked that the open boxes belong to the account that was restored.
  /// At most one write a day for each part. TOTAL.
  static void record({required Set<String> failed}) {
    final today = istTodayStr();
    for (final MapEntry(key: part, value: where) in kOwnLogsParts.entries) {
      if (failed.contains(part)) continue;
      try {
        final box = _box(where);
        if (box.get(keyOf(part)) == today) continue;
        unawaited(box.put(keyOf(part), today).catchError(_report));
      } catch (e, st) {
        _report(e, st);
      }
    }
  }

  /// Whether every part came back within the last [kOwnLogsBackMaxAgeDays]
  /// days. A day still to come was written under a wrong clock and says nothing.
  /// PURE read; false when a box is closed.
  static bool get complete {
    try {
      final now = nowWall();
      final today = istDateStr(now);
      final oldest = istDateStr(
          now.subtract(const Duration(days: kOwnLogsBackMaxAgeDays)));
      for (final MapEntry(key: part, value: where) in kOwnLogsParts.entries) {
        final day = _box(where).get(keyOf(part));
        if (day is! String ||
            day.compareTo(oldest) < 0 ||
            day.compareTo(today) > 0) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static void _report(Object e, StackTrace st) {
    debugPrint('[OwnLogsBackMarks.record] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'own_logs_back_mark'));
  }
}
