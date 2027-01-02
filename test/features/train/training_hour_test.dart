// AS1c1 (OI-704): the training hour in IST, the usual hour, the streak
// warning's one rule. Literal cases for every rule, the repository on a real
// box, and the Home notifier on the test clock.
//
// What this file cannot show: that an instant's hour no longer follows the
// device zone (in an IST process the old code agrees). That is
// test/contracts/training_hour_zone_probe_test.dart.
//
// Plan: docs/plans/athlete-state-as1c1.md (T2).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/training_hour.dart';

import '../../workout_write_service/helpers/wws_test_setup.dart';

class _TodaySchedule extends TodayWorkoutNotifier {
  @override
  Map<String, dynamic>? build() => {'type': 'workout', 'status': 'planned'};
}

class _Streak extends StreakNotifier {
  @override
  int build() => 5;
}

/// A `wlog_` row as stored, put straight into the box: `markCompleted` stamps
/// the real clock and has no seam, so a chosen instant can only be written
/// this way.
Future<void> putLog(String day, Object? completedAt) =>
    HiveService.instance.workoutBox.put('wlog_$day', {
      'type': 'workout_log',
      'workout_name': 'Push',
      'date': day,
      'duration_seconds': 1800,
      'completed_at': completedAt,
    });

String _two(int n) => n.toString().padLeft(2, '0');

/// Day [d] of December 2026 at [istHour]:10 IST, stored as a UTC instant.
String zAt(int d, int istHour) => DateTime.utc(2026, 12, d, istHour, 10)
    .subtract(const Duration(hours: 5, minutes: 30))
    .toIso8601String();

ProviderContainer _container() {
  final c = ProviderContainer(overrides: [
    todayWorkoutProvider.overrideWith(_TodaySchedule.new),
    streakProvider.overrideWith(_Streak.new),
    authUserIdTokenProvider.overrideWithValue('as1c1-test-user'),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the rules', () {
    test('istHourOfCompletion: every stored form', () {
      // Instants: shifted to IST, whatever the offset they were written with.
      expect(istHourOfCompletion('2026-12-20T14:45:00.000Z'), 20);
      expect(istHourOfCompletion('2026-12-20T14:45:00+00:00'), 20);
      expect(istHourOfCompletion('2026-12-20T20:15:00+05:30'), 20);
      expect(istHourOfCompletion('2026-12-20T23:45:00+09:00'), 20);
      expect(istHourOfCompletion('2026-12-20T18:29:59Z'), 23);
      expect(istHourOfCompletion('2026-12-20T18:30:00Z'), 0);
      // No zone: the hour as written.
      expect(istHourOfCompletion('2026-12-20T19:10:00'), 19);
      expect(istHourOfCompletion('2026-12-20 06:05:00'), 6);
      expect(istHourOfCompletion('2026-12-20'), 0);
      // Not a readable time.
      for (final bad in <Object?>[null, '', 'x', '19:10', 1766241900000, 19]) {
        expect(istHourOfCompletion(bad), isNull, reason: '$bad');
      }
    });

    test('recentCompletionHours: order, the limit, unreadable rows', () {
      final rows = <Map<String, Object?>>[
        {'completed_at': '2026-12-20T14:45:00Z'}, // 20
        {'completed_at': ''},
        {'completed_at': null},
        {'completed_at': '2026-12-19T19:10:00'}, // 19
        {'no': 'field'},
        {'completed_at': 1766241900000},
        {'completed_at': '2026-12-18T01:00:00Z'}, // 6
        {'completed_at': '2026-12-17T12:00:00Z'}, // 17
      ];
      expect(recentCompletionHours(rows), [20, 19, 6, 17]);
      // An unreadable row does not use up the limit.
      expect(recentCompletionHours(rows, limit: 3), [20, 19, 6]);
      expect(recentCompletionHours(rows, limit: 1), [20]);
      // A limit under 1 still gives one hour (the method it replaced did).
      expect(recentCompletionHours(rows, limit: 0), [20]);
      expect(recentCompletionHours(rows, limit: -3), [20]);
      expect(recentCompletionHours(const []), isEmpty);
      expect(kUsualHourSessions, 10);
      expect(
          recentCompletionHours([
            for (var i = 0; i < 12; i++) {'completed_at': zAt(1 + i, i)},
          ]),
          [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
    });

    test('usualTrainingHour: the median, null under 3', () {
      expect(kUsualHourMinSessions, 3);
      expect(usualTrainingHour(const []), isNull);
      expect(usualTrainingHour(const [7, 23]), isNull);
      expect(usualTrainingHour(const [6, 20, 7]), 7);
      expect(usualTrainingHour(const [18, 19, 20, 21]), 20); // 19.5
      expect(usualTrainingHour(const [6, 6, 7, 7]), 7); // 6.5
      expect(usualTrainingHour(const [18, 18, 20, 20]), 19);
      expect(usualTrainingHour(const [23, 0, 5, 19, 19, 6, 6, 20, 21, 7]), 13);
      final hours = [22, 5, 19];
      expect(usualTrainingHour(hours), 19);
      expect(hours, [22, 5, 19], reason: 'the input is not sorted in place');
    });

    test('the streak warning: from which hour, and when it is due', () {
      expect(kStreakWarningDefaultHour, 19);
      expect(kStreakWarningLeadHours, 3);
      expect(kStreakWarningEarliestHour, 18);
      expect(kStreakWarningLatestHour, 23);
      const want = {null: 22, 6: 18, 14: 18, 15: 18, 16: 19, 19: 22, 20: 23, 23: 23};
      want.forEach((usual, from) {
        expect(streakWarningFromHour(usual), from, reason: 'usual $usual');
      });
      bool due(int current,
              {int? usual = 19,
              int streak = 5,
              bool workoutDay = true,
              bool completed = false}) =>
          streakWarningDue(
            streakDays: streak,
            isWorkoutDayToday: workoutDay,
            isTodayCompleted: completed,
            usualHour: usual,
            currentHour: current,
          );
      expect(due(21), isFalse);
      expect(due(22), isTrue);
      expect(due(23), isTrue);
      expect(due(22, usual: null), isTrue);
      expect(due(21, usual: null), isFalse);
      expect(due(17, usual: 6), isFalse);
      expect(due(18, usual: 6), isTrue);
      expect(due(23, streak: 0), isFalse);
      expect(due(23, workoutDay: false), isFalse);
      expect(due(23, completed: true), isFalse);
    });

    test('hours left in the day', () {
      expect(streakWarningHoursLeft(0), 23);
      expect(streakWarningHoursLeft(12), 11);
      expect(streakWarningHoursLeft(22), 1);
      expect(streakWarningHoursLeft(23), 0);
      expect(streakWarningHoursLeft(24), 0);
      expect(streakWarningHoursLeft(-1), 23);
    });
  });

  group('on a real box', () {
    setUp(wwsTestSetup);
    tearDown(() async {
      resetTestClock();
      await wwsTestTeardown();
    });

    test('stored rows come back as their IST hours, newest first', () async {
      await putLog('2026-12-14', zAt(14, 6)); // an instant, 06:10 IST
      await putLog('2026-12-15', '2026-12-15T20:10:00+05:30');
      await putLog('2026-12-16', zAt(16, 23)); // 17:40Z
      await putLog('2026-12-17', zAt(17, 0)); // the day before, 18:40Z
      await putLog('2026-12-18', ''); // a restored row with no time
      await putLog('2026-12-19', null);
      final hours = WorkoutRepository.instance.getRecentWorkoutCompletionHours();
      expect(hours, [0, 23, 20, 6]);
      expect(
          WorkoutRepository.instance.getRecentWorkoutCompletionHours(limit: 2),
          [0, 23]);
    });

    test('a value stored with no zone is read as written', () async {
      await putLog('2026-12-10', '2026-12-10T19:10:00');
      await putLog('2026-12-11', '2026-12-11T05:55:00');
      expect(WorkoutRepository.instance.getRecentWorkoutCompletionHours(),
          [5, 19]);
    });

    test('a real completion: the hour is the IST hour of the clock', () async {
      final before = istDateOf(DateTime.now()).hour;
      final res = await WorkoutWriteService.instance.markCompleted(
        date: DateTime.now(),
        workoutName: 'Pull A',
        durationSec: 1500,
      );
      final after = istDateOf(DateTime.now()).hour;
      expect(res.success, isTrue);
      final hours = WorkoutRepository.instance.getRecentWorkoutCompletionHours();
      expect(hours, hasLength(1));
      expect(hours.single, anyOf(before, after));
    });

    test('the notifier: the newest 10 decide, an older outlier does not',
        () async {
      // Eleven rows in ONE stored form, so text order is time order. The
      // oldest is at 05:10 IST; the newest ten are at 20:10.
      await putLog('2026-12-01', zAt(1, 5));
      for (var d = 2; d <= 11; d++) {
        await putLog('2026-12-${_two(d)}', zAt(d, 20));
      }
      expect(WorkoutRepository.instance.getRecentWorkoutCompletionHours(),
          List.filled(10, 20));
      expect(_container().read(streakWarningEligibilityProvider).medianWorkoutHour,
          20);
    });

    test('the notifier: ten rows mixed, the median of exactly those', () async {
      // Newest ten: five at 06 and five at 21 -> (6 + 21) / 2 = 13.5 -> 14.
      await putLog('2026-12-01', zAt(1, 23)); // the eleventh, left out
      for (var d = 2; d <= 6; d++) {
        await putLog('2026-12-${_two(d)}', zAt(d, 6));
      }
      for (var d = 7; d <= 11; d++) {
        await putLog('2026-12-${_two(d)}', zAt(d, 21));
      }
      expect(_container().read(streakWarningEligibilityProvider).medianWorkoutHour,
          14);
    });

    test('the notifier: under 3 sessions it assumes 19', () async {
      await putLog('2026-12-10', zAt(10, 6));
      await putLog('2026-12-11', zAt(11, 6));
      setTestClockTo(DateTime.utc(2026, 12, 20, 16, 30)); // 22:00 IST
      final e = _container().read(streakWarningEligibilityProvider);
      expect(e.medianWorkoutHour, 19);
      expect(e.shouldShow, isTrue); // due from 22 with the default
      setTestClockTo(DateTime.utc(2026, 12, 20, 15, 30)); // 21:00 IST
      expect(_container().read(streakWarningEligibilityProvider).shouldShow,
          isFalse);
    });

    test('the notifier: the usual hour moves the hour the warning is due from',
        () async {
      // Usual hour 17: due from 20 IST, two hours before the default's 22.
      for (var d = 10; d <= 12; d++) {
        await putLog('2026-12-${_two(d)}', zAt(d, 17));
      }
      setTestClockTo(DateTime.utc(2026, 12, 20, 14, 30)); // 20:00 IST
      final early = _container().read(streakWarningEligibilityProvider);
      expect(early.medianWorkoutHour, 17);
      expect(early.shouldShow, isTrue);
      setTestClockTo(DateTime.utc(2026, 12, 20, 14, 29)); // 19:59 IST
      expect(_container().read(streakWarningEligibilityProvider).shouldShow,
          isFalse);
      // Usual hour 21 (three newer rows): due from 23 IST, an hour after the
      // default's 22.
      for (var d = 13; d <= 17; d++) {
        await putLog('2026-12-${_two(d)}', zAt(d, 21));
      }
      setTestClockTo(DateTime.utc(2026, 12, 20, 17, 0)); // 22:30 IST
      final late = _container().read(streakWarningEligibilityProvider);
      expect(late.medianWorkoutHour, 21);
      expect(late.shouldShow, isFalse);
      setTestClockTo(DateTime.utc(2026, 12, 20, 17, 30)); // 23:00 IST
      expect(_container().read(streakWarningEligibilityProvider).shouldShow,
          isTrue);
    });

    test('the notifier reads the IST hour of the clock, not the device hour '
        'and not the UTC hour', () async {
      for (var d = 10; d <= 12; d++) {
        await putLog('2026-12-${_two(d)}', zAt(d, 19));
      }
      // Usual hour 19: due from 22 IST.
      // 12:00 IST. Its UTC hour is 6.
      setTestClockTo(DateTime.utc(2026, 12, 20, 6, 30));
      final noon = _container().read(streakWarningEligibilityProvider);
      expect(noon.medianWorkoutHour, 19);
      expect(noon.isWorkoutDayToday, isTrue);
      expect(noon.shouldShow, isFalse);
      // 22:00 IST. Its UTC hour is 16: a reader of the test clock's own hour
      // sees 16 and says no; a reader of the real clock cannot give both
      // answers of this test.
      setTestClockTo(DateTime.utc(2026, 12, 20, 16, 30));
      expect(_container().read(streakWarningEligibilityProvider).shouldShow,
          isTrue);
      // 21:59 IST is not yet due; 23:00 IST is.
      setTestClockTo(DateTime.utc(2026, 12, 20, 16, 29));
      expect(_container().read(streakWarningEligibilityProvider).shouldShow,
          isFalse);
      setTestClockTo(DateTime.utc(2026, 12, 20, 17, 30));
      expect(_container().read(streakWarningEligibilityProvider).shouldShow,
          isTrue);
      // 00:30 IST the next day (19:00 UTC): a new day, not due.
      setTestClockTo(DateTime.utc(2026, 12, 20, 19, 0));
      expect(_container().read(streakWarningEligibilityProvider).shouldShow,
          isFalse);
    });
  });
}
