// AS5b-2 landing B (plan docs/plans/athlete-state-as5b2-training-days.md, D2):
// moves the coming weeks' sessions to other weekdays, one exchange of two days
// at a time. Exercises, sets, swaps and template backups travel with the
// session; the week, the phase and the hold stamps stay with the date. It is
// the plan's new shape, not a day swap: no MOVED mark, no allowance spent.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';

import 'training_days_proposal.dart';

enum TrainingDaysMove {
  /// Every week that can be moved is on the days (also when it already was).
  moved,

  /// Some are; another run finishes.
  partly,

  /// Nothing was written.
  none,

  /// A phase is being built, or another run is on: nothing was tried.
  busy,
}

/// The write of one exchange: `WorkoutWriteService.swapScheduledDays`.
typedef ScheduledDaysWrite =
    Future<WriteResult> Function({
      required DateTime dateA,
      required DateTime dateB,
      required ScheduledDaySwapWrite? Function(ScheduledDaySwapLive live) build,
    });

class TrainingDaysMover {
  TrainingDaysMover._();

  /// One run at a time, also with the phase-advance lock switched off
  /// (`disable_phase_advance_lock`).
  static bool _running = false;

  /// Tests only: replaces the write of one exchange.
  @visibleForTesting
  static ScheduledDaysWrite? debugWriteForTests;

  /// Moves the sessions of the weeks from [fromMonday] (the Monday the card
  /// showed) to the plan's end onto [days] (ISO, ascending), for [owner] only.
  /// A stop leaves whole sessions on real dates; another run goes on from the
  /// rows. One plan push at the end, not waited for.
  static Future<TrainingDaysMove> move({
    required List<int> days,
    required String fromMonday,
    required String owner,
  }) async {
    if (_running) return TrainingDaysMove.busy;
    _running = true;
    var changed = false;
    final result = await withPhaseAdvanceLock(() async {
      try {
        return await _move(days, fromMonday, owner, () => changed = true);
      } catch (e, st) {
        debugPrint('[TrainingDaysMover] $e');
        unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'training_days_move'),
        );
        return changed ? TrainingDaysMove.partly : TrainingDaysMove.none;
      }
    }, ifBusy: TrainingDaysMove.busy).whenComplete(() => _running = false);
    if (changed) unawaited(_pushPlan());
    return result;
  }

  /// The schedule row of an IST date, as stored.
  static Map<String, dynamic>? rowOf(String date) {
    final raw = HiveService.instance.workoutBox.get('schedule_$date');
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  /// The plan's last date: the calendar date of the stored local time, never
  /// shifted to IST (`formatDateKey` would, east of it).
  static String? planEnd() =>
      _dateOf(WorkoutScheduleReadService.instance.getPlanEndDate());

  /// The plan's first date, read as [planEnd].
  static String? planStart() =>
      _dateOf(WorkoutScheduleReadService.instance.getPlanStartDate());

  static String? _dateOf(DateTime? t) =>
      t == null ? null : dayKeyOf(DateTime.utc(t.year, t.month, t.day));

  static bool _isOwner(String owner) =>
      HiveUserSession.currentOwnerFullId == owner;

  static Future<TrainingDaysMove> _move(
    List<int> days,
    String fromMonday,
    String owner,
    void Function() onChanged,
  ) async {
    final end = planEnd();
    if (end == null || fromMonday.compareTo(istTodayStr()) <= 0) {
      return TrainingDaysMove.none;
    }
    final weeks = movableWeeks(
      fromMonday: fromMonday,
      planEnd: end,
      count: days.length,
      rowOf: rowOf,
    );
    var wrote = false;
    outer:
    for (final week in weeks) {
      // A week needs at most one exchange per session.
      for (var i = 0; i < days.length; i++) {
        final sessions = sessionsOf(week, rowOf);
        if (sessions == null) break;
        final next = nextExchange(sessions, days);
        if (next == null) break;
        // Another owner's box is refused here, before anything is written.
        if (!await _exchange(week[next.from], week[next.to], owner)) {
          break outer;
        }
        wrote = true;
        onChanged();
      }
    }
    if (!_isOwner(owner)) return TrainingDaysMove.none;
    final all =
        weeks.isNotEmpty &&
        weeks.every((w) {
          final s = sessionsOf(w, rowOf);
          return s != null && nextExchange(s, days) == null;
        });
    if (all) return TrainingDaysMove.moved;
    return wrote ? TrainingDaysMove.partly : TrainingDaysMove.none;
  }

  /// The session of [from] and the rest day of [to] change places.
  static Future<bool> _exchange(String from, String to, String owner) async {
    final nowMs = nowWall().millisecondsSinceEpoch;
    ScheduledDaySwapWrite? build(ScheduledDaySwapLive live) {
      // A run can last over midnight: a week that has begun stays.
      if (!_isOwner(owner) ||
          DaySwapRules.mondayOf(from).compareTo(istTodayStr()) <= 0) {
        return null;
      }
      final a = live.rowA, b = live.rowB;
      if (a == null ||
          b == null ||
          !DaySwapRules.movableStatuses.contains(a['status']) ||
          !DaySwapRules.movableStatuses.contains(b['status']) ||
          DaySwapRules.isRest(a) ||
          !DaySwapRules.isRest(b)) {
        return null;
      }
      final w = DaySwapRules.buildSwap(
        dateA: from,
        dateB: to,
        rowA: a,
        rowB: b,
        displacedA: live.displacedA,
        displacedB: live.displacedB,
        nowMs: nowMs,
      );
      return (
        rowA: {..._dateStampsOf(b, from), ..._unmarked(w.rowA)!},
        rowB: _unmarked(w.rowB)!,
        displacedA: _unmarked(w.displacedA),
        displacedB: _unmarked(w.displacedB),
      );
    }

    try {
      final write =
          debugWriteForTests ?? WorkoutWriteService.instance.swapScheduledDays;
      final result = await write(
        dateA: DaySwapRules.utcDate(from),
        dateB: DaySwapRules.utcDate(to),
        build: build,
      );
      return result.success;
    } catch (e, st) {
      debugPrint('[TrainingDaysMover] $e');
      unawaited(
        ErrorTelemetry.recordNonFatal(
          e,
          st,
          reason: 'training_days_move_write',
        ),
      );
      return false;
    }
  }

  /// What the rest row left on [date] carries of its date, read from [other], a
  /// row of the same week: a template's row holds a date and a week only, so
  /// the day it leaves would have no phase and no hold stamps.
  static Map<String, dynamic> _dateStampsOf(
    Map<String, dynamic> other,
    String date,
  ) => {
    for (final k in const [
      'week',
      'phase',
      'week_character',
      'is_hold',
      'hold_ordinal',
    ])
      if (other.containsKey(k)) k: other[k],
    'day_of_week': DaySwapRules.utcDate(date).weekday - 1,
  };

  static Map<String, dynamic>? _unmarked(Map<String, dynamic>? row) => row
    ?..remove('is_swapped')
    ..remove('original_date');

  static Future<void> _pushPlan() async {
    try {
      await SyncService.instance.pushWorkoutPlanForSyncDomain().timeout(
        const Duration(seconds: 20),
      );
    } catch (e, st) {
      // The next sweep pushes the plan again.
      debugPrint('[TrainingDaysMover] plan push: $e');
      unawaited(
        ErrorTelemetry.recordNonFatal(e, st, reason: 'training_days_move_push'),
      );
    }
  }
}
