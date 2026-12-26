// OI-644 (founder web observation 4, decision W4, 2026-12-07; diagnose 8b6b26):
// the Reports "This Week" tile and the Workout Frequency bars count DAYS
// trained per IST Monday-to-Sunday week. Before, getWeeklyWorkoutCounts used
// rolling 7-day windows and counted rows, so a Monday morning showed last
// week's workouts as "This Week".
//
// Earlier fixes on the same reader: c2e8b4 (lifetime total under a "This
// Week" label), e7a2c4 (device clock instead of the IST date; the clock-seam
// case below keeps that pin in its new shape).

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../workout_write_service/helpers/wws_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('weeklyTrainedDayCounts (pure)', () {
    // 2026-12-07 is a Monday.
    const monday = '2026-12-07';

    test('the founder case: a Sunday workout is LAST week on Monday', () {
      expect(weeklyTrainedDayCounts(monday, ['2026-12-06']), [0, 1, 0, 0]);
    });

    test('week boundaries around a Monday today', () {
      expect(weeklyTrainedDayCounts(monday, [monday]), [1, 0, 0, 0]);
      // Monday three weeks back is the oldest counted day.
      expect(weeklyTrainedDayCounts(monday, ['2026-11-16']), [0, 0, 0, 1]);
      // The Sunday before it is in no week.
      expect(weeklyTrainedDayCounts(monday, ['2026-11-15']), [0, 0, 0, 0]);
      // Tuesday to Sunday of last week are all last week.
      expect(
          weeklyTrainedDayCounts(monday, [
            '2026-12-01', '2026-12-02', '2026-12-03', //
            '2026-12-04', '2026-12-05', '2026-12-06',
          ]),
          [0, 6, 0, 0]);
    });

    test('a day after today counts nowhere, even in this week', () {
      expect(weeklyTrainedDayCounts(monday, ['2026-12-08']), [0, 0, 0, 0]);
      expect(weeklyTrainedDayCounts(monday, ['2026-12-14']), [0, 0, 0, 0]);
    });

    test('on a Sunday the whole Monday-to-Sunday week is this week', () {
      const sunday = '2026-12-13';
      expect(
          weeklyTrainedDayCounts(sunday, [
            '2026-12-07', '2026-12-08', '2026-12-09', '2026-12-10', //
            '2026-12-11', '2026-12-12', '2026-12-13',
          ]),
          [7, 0, 0, 0]);
    });

    test('a day counts once, whatever the rows and spellings', () {
      expect(weeklyTrainedDayCounts(monday, [monday, monday]), [1, 0, 0, 0]);
      expect(
          weeklyTrainedDayCounts(monday, [monday, '2026-12-07T10:00:00']),
          [1, 0, 0, 0]);
      expect(weeklyTrainedDayCounts(monday, ['2026-12-07T23:59:59']),
          [1, 0, 0, 0]);
    });

    test('unreadable dates count nowhere', () {
      expect(weeklyTrainedDayCounts(monday, [null, '', 'garbage', '2026-12-7']),
          [0, 0, 0, 0]);
      expect(weeklyTrainedDayCounts('garbage', [monday]), [0, 0, 0, 0]);
    });

    test('a date that is not a real day is judged as the day it rolls to', () {
      // 2026-02-31 rolls to 3 March: after a today of 1 March, so nowhere;
      // and the same day as a stored 2026-03-03.
      expect(weeklyTrainedDayCounts('2026-03-01', ['2026-02-31']),
          [0, 0, 0, 0]);
      expect(
          weeklyTrainedDayCounts('2026-03-04', ['2026-02-31', '2026-03-03']),
          [1, 0, 0, 0]);
    });

    test('a year boundary', () {
      // 2027-01-01 is a Friday; its week starts Monday 2026-12-28.
      expect(
          weeklyTrainedDayCounts('2027-01-01', ['2026-12-28', '2026-12-27']),
          [1, 1, 0, 0]);
    });
  });

  group('getWeeklyWorkoutCounts through Hive and the clock seam', () {
    setUp(() async {
      await wwsTestSetup();
    });

    tearDown(() async {
      resetTestClock();
      await wwsTestTeardown();
    });

    Future<void> seed(String key, String dateKey,
        {String type = 'workout_log'}) async {
      await HiveService.instance.workoutBox.put(key, {
        'type': type,
        'workout_name': 'W $dateKey',
        'date': dateKey,
        'duration_seconds': 1200,
      });
    }

    test('Sunday 23:59 IST to Monday 00:00 IST moves the row a week back',
        () async {
      await seed('wlog_2026-12-06', '2026-12-06'); // a Sunday
      // 18:29Z on the Sunday = 23:59 IST the same Sunday.
      setTestClockTo(DateTime.utc(2026, 12, 6, 18, 29));
      expect(WorkoutRepository.instance.getWeeklyWorkoutCounts(), [1, 0, 0, 0]);
      // One minute later it is Monday 00:00 IST.
      setTestClockTo(DateTime.utc(2026, 12, 6, 18, 30));
      expect(WorkoutRepository.instance.getWeeklyWorkoutCounts(), [0, 1, 0, 0]);
    });

    test('rows of another type are ignored; a legacy double row is one day',
        () async {
      setTestClockTo(DateTime.utc(2026, 12, 9, 6)); // Wednesday 11:30 IST
      await seed('wlog_2026-12-08', '2026-12-08');
      // A row of the dead per-instant writer, same day.
      await seed('wlog_1796700000000', '2026-12-08');
      await seed('exlog_2026-12-09_abcd1234', '2026-12-09',
          type: 'exercise_log');
      expect(WorkoutRepository.instance.getWeeklyWorkoutCounts(), [1, 0, 0, 0]);
    });
  });
}
