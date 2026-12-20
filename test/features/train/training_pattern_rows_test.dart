// AS1c pattern (OI-719): the session days read from the REAL workout box.
// Plan: docs/plans/athlete-state-as1c-pattern.md (T2).
//
// The rule itself is pinned in training_pattern_test.dart. This file holds
// the chain a reader will use (AS2): rows written by the real
// `markCompleted` -> `WorkoutRepository.getWorkoutLogs()` -> `sessionDaysOf`
// -> `trainingPattern`.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';

import '../../workout_write_service/helpers/wws_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(wwsTestSetup);
  tearDown(wwsTestTeardown);

  test('a real completion is a session on its IST day', () async {
    // 20:00 UTC on the 19th is 01:30 IST on the 20th: the day key is the
    // IST day of the date passed in. (The row's `completed_at` is the real
    // clock at the write, so nothing here reads it; the next case pins that
    // the day is not taken from the stamp.)
    final res = await WorkoutWriteService.instance.markCompleted(
      date: DateTime.utc(2026, 12, 19, 20, 0),
      workoutName: 'Pull A',
      durationSec: 1500,
    );
    expect(res.success, isTrue);
    final rows = WorkoutRepository.instance.getWorkoutLogs();
    expect(rows, hasLength(1));
    expect(rows.single['date'], '2026-12-20');
    expect(sessionDaysOf(rows), ['2026-12-20']);
  });

  test('the day is the row\'s date, not the date of its stamp', () async {
    await HiveService.instance.workoutBox.put('wlog_2026-12-20', {
      'type': 'workout_log',
      'workout_name': 'Push',
      'date': '2026-12-20',
      'completed_at': '2026-12-19T20:00:00.000Z',
    });
    final rows = WorkoutRepository.instance.getWorkoutLogs();
    expect(sessionDaysOf(rows), ['2026-12-20']);
  });

  test('an exercise row of the same box is not a session', () async {
    final box = HiveService.instance.workoutBox;
    await box.put('wlog_2026-12-14', {
      'type': 'workout_log',
      'workout_name': 'Push',
      'date': '2026-12-14',
      'completed_at': '2026-12-14T13:00:00.000Z',
    });
    await box.put('exlog_2026-12-15_abcd1234', {
      'exercise_name': 'Squat',
      'date': '2026-12-15',
      'sets': const [],
    });
    await box.put('schedule_2026-12-16', {
      'type': 'workout',
      'status': 'completed',
      'date': '2026-12-16',
    });
    // Through the repository, as a reader will call it.
    expect(sessionDaysOf(WorkoutRepository.instance.getWorkoutLogs()),
        ['2026-12-14']);
    // And straight from the box: the adapter itself refuses the other rows.
    expect(sessionDaysOf(box.values.toList()), ['2026-12-14']);
  });

  test('the whole chain: completions over three weeks give the pattern',
      () async {
    // Mondays and Thursdays from 2026-11-30 to 2026-12-17 (IST noon each).
    const days = [
      '2026-11-30', '2026-12-03', '2026-12-07', //
      '2026-12-10', '2026-12-14', '2026-12-17',
    ];
    for (final d in days) {
      final res = await WorkoutWriteService.instance.markCompleted(
        date: DateTime.parse('${d}T06:30:00Z'), // 12:00 IST
        workoutName: 'Session',
        durationSec: 0,
      );
      expect(res.success, isTrue, reason: d);
    }
    final p = trainingPattern(
        sessionDaysOf(WorkoutRepository.instance.getWorkoutLogs()),
        '2026-12-20');
    expect(p.sessions, 6);
    expect(p.fromDay, '2026-11-30');
    expect(p.lastDay, '2026-12-17');
    expect(p.spanDays, 18);
    expect(p.byWeekday, {1: 3, 4: 3});
    expect(p.usualWeekdays, [1, 4]);
    // 6 sessions over 18 days: not yet 21.
    expect(p.confidence.name, 'low');
  });
}
