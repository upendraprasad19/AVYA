import 'dart:async';

import 'package:flutter/foundation.dart';

import '../utils/day_key.dart';
import '../utils/ist_date.dart';
import 'error_telemetry.dart';
import 'health_write_service.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';

/// The step count between two instants, or null when there is no answer.
typedef StepsReader = Future<int?> Function(DateTime from, DateTime to);

/// The instants at which the IST day [dayKey] starts and ends, on a device in
/// any zone. Null when [dayKey] is not a day.
({DateTime from, DateTime to})? istDayInterval(String dayKey) {
  final day = parseDayKey(dayKey);
  if (day == null) return null;
  final from = istMidnightUtc(day);
  return (from: from, to: from.add(const Duration(days: 1)));
}

/// OI-724 (diagnose 5d2a7e): a sync stores "midnight to now", so a day kept the
/// count of its last sync. Once a day this reads the last [kDays] IST days
/// again and raises the counts that were too low. Every day of the window is
/// read each time: a watch can hand its steps over days later.
class StepsReread {
  StepsReread._();
  static final StepsReread instance = StepsReread._();

  /// `healthBox`: the IST day of the last pass in which every day was answered.
  static const String markerKey = 'steps_reread_on';
  static const int kDays = 14;
  static const Duration kReadLimit = Duration(seconds: 5);

  /// Between a pass that did not finish and the next one of the same owner.
  static const Duration kRetryAfter = Duration(hours: 1);

  Future<void>? _running;
  String? _runningOwner;
  String? _waitOwner;
  DateTime? _waitUntil;

  @visibleForTesting
  void debugReset() {
    _running = null;
    _runningOwner = null;
    _waitOwner = null;
    _waitUntil = null;
  }

  /// Never throws. A second call of the same owner joins the pass that runs.
  /// [limit] is a parameter for the tests.
  Future<void> run(StepsReader read, {Duration limit = kReadLimit}) {
    final owner = HiveUserSession.currentOwnerFullId;
    if (owner == null) return Future<void>.value();
    final running = _running;
    if (running != null && _runningOwner == owner) return running;
    late final Future<void> pass;
    pass = _pass(owner, read, limit).whenComplete(() {
      if (identical(_running, pass)) _running = null;
    });
    _runningOwner = owner;
    return _running = pass;
  }

  Future<void> _pass(String owner, StepsReader read, Duration limit) async {
    try {
      final now = nowWall();
      final today = istDateStr(now);
      if (HiveService.instance.healthBox.get(markerKey) == today) return;
      final wait = _waitUntil;
      if (_waitOwner == owner && wait != null && now.isBefore(wait)) return;

      final todayDate = parseDayKey(today)!;
      var answered = 0;
      Object? error;
      StackTrace? stack;
      for (var ago = 1; ago <= kDays; ago++) {
        final day = dayKeyOf(todayDate.subtract(Duration(days: ago)));
        final span = istDayInterval(day)!;
        int? steps;
        try {
          // The plugin's call cannot be stopped: an answer after the limit is
          // dropped with this future.
          steps = await read(span.from, span.to).timeout(limit);
        } catch (e, st) {
          error ??= e;
          stack ??= st;
        }
        if (HiveUserSession.currentOwnerFullId != owner) return;
        if (steps == null) continue;
        // The plugin answers 0 for a day with no data. That backs no stored
        // count: a restore onto a new phone (or deleted data) leaves rows this
        // phone cannot confirm, and the marker would vouch for them (diagnose
        // 3c8e1f). The day stays unanswered until it leaves the window.
        if (steps == 0 && _storedSteps(day) > 0) continue;
        final stored = await HealthWriteService.instance
            .raisePastSteps(dayKey: day, steps: steps, owner: owner);
        if (stored.success) answered++;
      }
      if (answered == kDays) {
        await HealthWriteService.instance
            .markStepsReread(dayKey: today, owner: owner);
        return;
      }
      _waitOwner = owner;
      _waitUntil = now.add(kRetryAfter);
      if (error != null) {
        unawaited(ErrorTelemetry.recordNonFatal(error, stack,
            reason: 'steps_reread'));
      }
    } catch (e, st) {
      debugPrint('[StepsReread] $e');
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'steps_reread_pass'));
    }
  }

  /// The steps the stored row of [day] holds; 0 without a row or a count.
  static num _storedSteps(String day) {
    final raw = HiveService.instance.healthBox.get('step_$day');
    final steps = raw is Map ? raw['steps'] : null;
    return steps is num ? steps : 0;
  }
}
