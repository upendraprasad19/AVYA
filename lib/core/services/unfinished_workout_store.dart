import 'dart:async';
import 'dart:convert';

import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

/// After midnight an unfinished workout can be resumed this long after its
/// last logged set (founder 2026-12-27).
const Duration kUnfinishedWorkoutWindow = Duration(hours: 3);

/// The one rule for how long a workout stays unfinished rather than missed:
/// all of the IST day it started, then [kUnfinishedWorkoutWindow] after its
/// last logged set. An open and a closed app ask the same question.
bool unfinishedWorkoutLives({
  required DateTime startedAt,
  required DateTime lastSetAt,
  required DateTime now,
}) =>
    istDateStr(startedAt) == istDateStr(now) ||
    now.difference(lastSetAt) < kUnfinishedWorkoutWindow;

/// What the store reads of a draft. [session] belongs to the train feature
/// (`unfinished_workout_codec.dart`).
class UnfinishedWorkout {
  const UnfinishedWorkout({
    required this.startedAt,
    required this.lastSetAt,
    required this.saveableSets,
    required this.session,
  });

  final DateTime startedAt;
  final DateTime lastSetAt;
  final int saveableSets;
  final Map<String, dynamic> session;

  String get startDay => istDateStr(startedAt);

  bool livesAt(DateTime now) => unfinishedWorkoutLives(
      startedAt: startedAt, lastSetAt: lastSetAt, now: now);

  Map<String, dynamic> toMap() => {
        'v': UnfinishedWorkoutStore.version,
        'started_at': startedAt.toUtc().toIso8601String(),
        'last_set_at': lastSetAt.toUtc().toIso8601String(),
        'saveable_sets': saveableSets,
        'session': session,
      };

  /// Null for anything this version did not write.
  static UnfinishedWorkout? parse(Object? raw) {
    if (raw is! String) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map<String, dynamic>) return null;
      if (m['v'] != UnfinishedWorkoutStore.version) return null;
      return UnfinishedWorkout(
        startedAt: DateTime.parse(m['started_at'] as String),
        lastSetAt: DateTime.parse(m['last_set_at'] as String),
        saveableSets: (m['saveable_sets'] as num).toInt(),
        session: m['session'] as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }
}

/// The unfinished workout of this account on this phone: one JSON string in
/// `workoutBox`, never history and never synced. A string, so the walks that
/// take every Map of the box do not see it.
///
/// While a workout of an earlier day can still be finished, that day is HELD:
/// it is not judged as missed, and Monday's freeze is not given
/// (`WorkoutRepository._calculateStreak`, `StreakSettle.historyReady`,
/// `StreakProgressService.refillIfNewWeek`).
class UnfinishedWorkoutStore {
  UnfinishedWorkoutStore._();

  static const String key = 'unfinished_workout';
  static const String missedKey = 'unfinished_workout_missed';
  static const String killSwitch = 'disable_unfinished_workout';
  static const int version = 1;

  /// Called in a microtask when a draft of an earlier day went away, so what
  /// waited for it runs. Set by `DayRolloverObserver`.
  static void Function()? onHeldDayReleased;

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(killSwitch) != true;
    } catch (_) {
      return false;
    }
  }

  static bool get _open =>
      enabled && HiveUserSession.currentOwnerFullId != null;

  static Object? _raw(String k, {bool alsoOff = false}) {
    if (!(_open || alsoOff && HiveUserSession.currentOwnerFullId != null)) {
      return null;
    }
    try {
      return HiveService.instance.workoutBox.get(k);
    } catch (_) {
      return null;
    }
  }

  static void write(UnfinishedWorkout draft) {
    if (!_open) return;
    final before = UnfinishedWorkout.parse(_raw(key));
    _put(key, jsonEncode(draft.toMap()));
    if (before != null && before.startDay != draft.startDay) _released(before);
  }

  /// The draft, when it can still be finished.
  static UnfinishedWorkout? read() {
    final d = UnfinishedWorkout.parse(_raw(key));
    return d != null && d.livesAt(nowWall()) ? d : null;
  }

  /// The earlier day (`yyyy-MM-dd`) whose workout can still be finished, unless
  /// that day was completed another way.
  static String? heldDay() {
    final d = read();
    if (d == null || d.startDay == istTodayStr()) return null;
    return _dayCompleted(d.startDay) ? null : d.startDay;
  }

  /// When a draft of an earlier day runs out; null for one of today, whose end
  /// midnight decides.
  static DateTime? endsAt() {
    final d = read();
    if (d == null || d.startDay == istTodayStr()) return null;
    return d.lastSetAt.add(kUnfinishedWorkoutWindow);
  }

  /// Removes a draft that ran out or cannot be read. A workout with sets whose
  /// day nobody completed is then remembered as missed, for the one line that
  /// says so. True when a draft was removed.
  static bool sweep() {
    final raw = _raw(key);
    if (raw == null) return false;
    final d = UnfinishedWorkout.parse(raw);
    if (d == null) {
      _delete(key);
      unawaited(ErrorTelemetry.logEvent('unfinished_workout_unreadable'));
      return true;
    }
    if (d.livesAt(nowWall())) return false;
    if (d.saveableSets > 0 &&
        !_dayCompleted(d.startDay) &&
        !_partlySaved(d.startDay)) {
      _put(missedKey, d.startDay);
    }
    _delete(key);
    _released(d);
    return true;
  }

  /// The train feature could not read the session inside the draft.
  static void removeUnreadable() {
    unawaited(ErrorTelemetry.logEvent('unfinished_workout_unreadable'));
    remove();
  }

  /// Also with the kill switch on: a discarded or finished workout must not
  /// come back when the switch is turned off again.
  static void remove() {
    final raw = _raw(key, alsoOff: true);
    if (raw == null) return;
    final d = UnfinishedWorkout.parse(raw);
    _delete(key);
    if (d != null) _released(d);
  }

  static String? missedDay() {
    final v = _raw(missedKey);
    // Logged another way since: the line would be false.
    return v is String && !_dayCompleted(v) ? v : null;
  }

  static void clearMissed() {
    if (_raw(missedKey) != null) _delete(missedKey);
  }

  static bool _dayCompleted(String day) {
    final row = _raw('schedule_$day');
    return row is Map && row['status'] == 'completed';
  }

  /// The app was closed inside COMPLETE: some of its sets are in the history,
  /// so "it wasn't saved" would be false.
  static bool _partlySaved(String day) {
    final index = _raw('exercise_log_index_$day');
    return index is List &&
        index.any((k) {
          final row = _raw('$k');
          return row is Map && row['source'] == WriteSource.activeWorkout.code;
        });
  }

  static void _released(UnfinishedWorkout d) {
    if (d.startDay == istTodayStr()) return;
    scheduleMicrotask(() => onHeldDayReleased?.call());
  }

  static void _put(String k, String v) =>
      _guard(() => HiveService.instance.workoutBox.put(k, v));

  static void _delete(String k) =>
      _guard(() => HiveService.instance.workoutBox.delete(k));

  /// In the root zone: nobody waits for these writes, and a caller's zone (a
  /// fake clock) must not be able to stall the box. A box that refuses at once
  /// (sign-in and Hive disagree) must not break the LOG tap either.
  static void _guard(Future<void> Function() write) {
    Zone.root.run(() async {
      try {
        await write();
      } catch (e, st) {
        // Caught in here: an error does not cross from one zone to another.
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'unfinished_workout_write'));
      }
    });
  }
}
