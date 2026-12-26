// Diagnose 60e11c (founder observation 2026-12-08): the Home Today card of a
// DONE day printed "0 MIN · 6 EX" for a 45-minute workout with 3 logged
// exercises. Writer/reader drift: `WorkoutWriteService.markCompleted` stores
// the time on `wlog_<date>` only, and the card read `duration_seconds` off the
// SCHEDULE row (never written by any live completion door) and the PLAN row's
// exercise list.
//
// Real Hive, the real writers (`logExercise`, `markCompleted`, `deleteLog`) and
// the readers the card and the Train row now use.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/done_day_numbers.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/services/logged_exercise_count.dart';
import 'package:icanbefitter/features/train/services/past_week_days.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';

import '../helpers/hive_test_setup.dart';

const _ymd = '2026-11-10';
const _next = '2026-11-11';
final _day = pastWeekDateTime(_ymd);

Future<String> _log(String name, {DateTime? on}) async {
  final r = await WorkoutWriteService.instance.logExercise(
    date: on ?? _day,
    exerciseName: name,
    sets: [
      ExerciseSet(
          weightKg: 50, reps: 8, loggedAtMs: DateTime.now().millisecondsSinceEpoch),
    ],
    source: WriteSource.aiCoach,
  );
  expect(r.success, isTrue, reason: r.errorMessage);
  return r.logKey!;
}

Future<void> _planRow() => HiveService.instance.workoutBox.put('schedule_$_ymd', {
      'date': _ymd,
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'Legs',
      'exercises': [
        for (final n in ['Squat', 'Leg Press', 'Leg Extension', 'Leg Curl', 'Calf Raise', 'Plank'])
          {'exercise_name': n, 'sets': 3, 'reps': '8'},
      ],
    });

void main() {
  late Directory dir;
  final events = <String>[];

  setUp(() async {
    dir = await setUpHiveForTests();
    events.clear();
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {message}) => events.add('$op $message');
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    await tearDownHiveForTests(dir);
  });

  test('the fixture date round-trips (UTC noon names the same IST day)', () {
    expect(istDateStr(_day), _ymd);
  });

  test("the founder's day: 6 planned, 3 logged, 2727 s reads 45 MIN and 3 EX", () async {
    await _planRow();
    for (final n in ['Squat', 'Leg Extension', 'Plank']) {
      await _log(n);
    }
    final mark = await WorkoutWriteService.instance
        .markCompleted(date: _day, workoutName: 'Legs', durationSec: 2727);
    expect(mark.success, isTrue);

    // The writer contract the old reader got wrong: the time is on the workout
    // log row, and NOT on the schedule row.
    final sched = HiveService.instance.workoutBox.get('schedule_$_ymd') as Map;
    expect(sched['status'], 'completed');
    expect(sched.containsKey('duration_seconds'), isFalse,
        reason: 'the Home card read this key: always absent, so always 0 MIN');
    final secs = WorkoutReadService.instance.workoutLogDurationSecondsForIstDate(_ymd);
    expect(secs, 2727);

    final logged = loggedExerciseCountForYmd(_ymd);
    final n = doneDayNumbers(
        plannedCount: (sched['exercises'] as List).length,
        loggedCount: logged,
        durationSeconds: secs);
    expect(n.minutes, 45);
    expect(n.exerciseCount, 3, reason: 'not the 6 the plan lists');
  });

  test('a one-tap completion (0 s) records no minutes; nothing logged keeps the plan count',
      () async {
    await _planRow();
    final mark = await WorkoutWriteService.instance.markCompleted(
        date: _day, workoutName: 'Legs', durationSec: 0, completedVia: 'train_tap');
    expect(mark.success, isTrue);
    final secs = WorkoutReadService.instance.workoutLogDurationSecondsForIstDate(_ymd);
    expect(secs, isNull);
    expect(doneDayMinutes(secs), isNull);
    expect(loggedExerciseCountForYmd(_ymd), 0);
    expect(doneDayExerciseCount(plannedCount: 6, loggedCount: 0), 6);
  });

  test('no workout log row at all reads no minutes', () {
    expect(WorkoutReadService.instance.workoutLogDurationSecondsForIstDate(_ymd), isNull);
  });

  group('the logged count is the workout card list', () {
    test('equals the receipt, and a deleted log lowers it', () async {
      final keys = [for (final n in ['Squat', 'Leg Extension', 'Plank']) await _log(n)];
      expect(loggedExerciseCountForYmd(_ymd), 3);
      expect(WorkoutReceiptData.fromExerciseLogs(_day)!.exercises.length, 3);

      final del = await WorkoutWriteService.instance
          .deleteLog(logKey: keys.first, allowUndo: false, source: WriteSource.aiCoach);
      expect(del.success, isTrue, reason: del.errorMessage);
      expect(loggedExerciseCountForYmd(_ymd), 2);
      expect(WorkoutReceiptData.fromExerciseLogs(_day)!.exercises.length, 2);
    });

    test('two rows of one exercise count once (a raw row count would say 3)', () async {
      await _log('Squat');
      await _log('Plank');
      // A second row of the same exercise under another key, as a restore or a
      // legacy writer can leave it. Same day index.
      final wb = HiveService.instance.workoutBox;
      final index = List<dynamic>.from(wb.get('exercise_log_index_$_ymd') as List);
      final first = Map<String, dynamic>.from(wb.get(index.first) as Map);
      await wb.put('exlog_dup_$_ymd', {...first, 'exercise_name': ' squat '});
      await wb.put('exercise_log_index_$_ymd', [...index, 'exlog_dup_$_ymd']);

      expect(WorkoutReadService.instance.exerciseLogsForIstDate(_ymd).length, 3);
      expect(loggedExerciseCountForYmd(_ymd), 2);
      expect(WorkoutReceiptData.fromExerciseLogs(_day)!.exercises.length, 2);
    });

    test('a dangling index counts 0 (the receipt has no list)', () async {
      await HiveService.instance.workoutBox
          .put('exercise_log_index_$_ymd', ['exlog_gone_1', 'exlog_gone_2']);
      expect(WorkoutReceiptData.fromExerciseLogs(_day), isNull);
      expect(loggedExerciseCountForYmd(_ymd), 0);
      expect(events, isEmpty);
    });

    test('reads the day it was asked for, not a neighbour', () async {
      await _log('Squat');
      await _log('Row', on: pastWeekDateTime(_next));
      await _log('Curl', on: pastWeekDateTime(_next));
      expect(loggedExerciseCountForYmd(_ymd), 1);
      expect(loggedExerciseCountForYmd(_next), 2);
      // The date the function hands the receipt is UTC noon: its IST date is
      // the asked day in every device zone. LOCAL midnight is not (east of IST
      // it is the previous IST day), which is why `DateTime.parse` is banned.
      expect(istDateStr(pastWeekDateTime(_next)), _next);
      final localMidnightUtcPlus9 = DateTime.utc(2026, 11, 10, 15); // 11 Nov 00:00 at UTC+9
      expect(istDateStr(localMidnightUtcPlus9), _ymd,
          reason: 'a UTC+9 device asking for the 11th would read the 10th');
    });

    test('a malformed row or a bad date string counts 0, never throws, reports once', () async {
      await _log('Squat');
      final wb = HiveService.instance.workoutBox;
      final index = List<dynamic>.from(wb.get('exercise_log_index_$_ymd') as List);
      await wb.put('exlog_bad_$_ymd', {'date': _ymd, 'exercise_name': 42, 'sets': []});
      await wb.put('exercise_log_index_$_ymd', [...index, 'exlog_bad_$_ymd']);
      expect(() => WorkoutReceiptData.fromExerciseLogs(_day), throwsA(anything),
          reason: 'the fixture must really break the receipt builder');

      expect(loggedExerciseCountForYmd(_ymd), 0);
      expect(loggedExerciseCountForYmd(_ymd), 0);
      expect(events.where((e) => e.startsWith('logged_count_failed')).length, 1,
          reason: 'once per date per process');
      expect(loggedExerciseCountForYmd('not-a-date'), 0);
    });
  });

  // The zone half of 'reads the day it was asked for' cannot fail under the
  // IST zone CI pins (local midnight IST is the same IST day), so the date
  // construction is pinned in source too. Mutated once under TZ=Asia/Tokyo:
  // `DateTime.parse(ymd)` there reddens five of the tests above.
  test('the count builds its date with pastWeekDateTime, never DateTime.parse (source)', () {
    final src = File('lib/features/train/services/logged_exercise_count.dart')
        .readAsStringSync()
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    expect(src.contains('fromExerciseLogs(pastWeekDateTime(ymd))'), isTrue);
    expect(src.contains('DateTime.parse'), isFalse);
  });

  // Presence only (the behaviour is above and in
  // test/widgets/today_workout_card_view_card_button_test.dart): the Home
  // completed branch reads the workout log and the workout card list, and no
  // longer reads the schedule row for either number.
  group('home_screen completed branch (source)', () {
    final src = File('lib/features/home/screens/home_screen.dart').readAsStringSync();
    final start = src.indexOf('if (isCompleted) {');
    final end = src.indexOf('// Estimate duration:', start);
    final branch = src.substring(start, end);

    test('the branch is found', () {
      expect(start, isNot(-1));
      expect(end, greaterThan(start));
    });
    test('minutes come from the workout log row', () {
      expect(branch.contains('.workoutLogDurationSecondsForIstDate(doneYmd)'), isTrue);
      expect(branch.contains('durationMin: doneDayMinutes(durationSecs),'), isTrue);
      expect(src.contains("schedule?['duration_seconds']"), isFalse,
          reason: 'no completion door writes that key on the schedule row');
    });
    test('the count is the workout card list, the plan count only as the fallback', () {
      expect(
          RegExp(r'exerciseCount: doneDayExerciseCount\(\s*plannedCount: exercises\.length,\s*'
                  r'loggedCount: receiptData\?\.exercises\.length \?\? 0\)')
              .hasMatch(branch),
          isTrue);
      expect(branch.contains('exerciseCount: exercises.length'), isFalse);
    });
  });
}
