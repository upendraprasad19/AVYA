// First month, piece 1c (plan
// docs/plans/2026-12-29-first-month-1c-finish-moments.md): the first-workout
// medal, "Four weeks done" and the rank row are only claimed when true.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/finish_moments.dart';

import '../helpers/hive_test_setup.dart';

class _Seeded extends ActiveWorkoutNotifier {
  @override
  ActiveWorkoutData build() => ActiveWorkoutData(
        exercises: [ExerciseData(name: 'Squat', loggingType: 'weight_reps')],
        checkedSets: const {'0-0': true},
        setInputValues: const {'0-0': SetInputValues(weight: 40, reps: 5)},
      );
}

class _Streak extends StreakNotifier {
  @override
  int build() => 3;
}

// Plan from Monday 3 March 2031: week 4 is 24 to 30 March.
final _planStart = DateTime(2031, 3, 3);

String _day(int offset) => istDateStr(
    DateTime(_planStart.year, _planStart.month, _planStart.day + offset));

/// Mon / Wed / Fri training, the rest rest; [open] = day offsets not done.
List<List<Map<String, dynamic>>> _weeks({Set<int> open = const {}}) => [
      for (var w = 0; w < 4; w++)
        [
          for (var d = 0; d < 7; d++)
            {
              'date': _day(w * 7 + d),
              'week': w + 1,
              'phase': 1,
              'type': d == 0 || d == 2 || d == 4 ? 'workout' : 'rest',
              'status': d != 0 && d != 2 && d != 4
                  ? 'rest'
                  : open.contains(w * 7 + d)
                      ? 'planned'
                      : 'completed',
            },
        ],
    ];

FourWeeks? _four(int sessionOffset,
        {List<List<Map<String, dynamic>>>? weeks, int? phase = 1}) =>
    fourWeeksOf(
      sessionDate:
          DateTime(2031, 3, 3).add(Duration(days: sessionOffset)),
      weeks: weeks ?? _weeks(),
      currentPhase: phase,
    );

const _lastDay = 25; // Friday of week 4

NextRankReady _ready({
  int streak = 3,
  int weeks = 1,
  List<String> other = const [],
  bool notReady = false,
  String code = 'SD1',
}) =>
    NextRankReady(
      entry: rankByCode(code)!,
      daysUntilEligible: 4,
      daysCapped: false,
      otherGatesOpen: other,
      weeks: weeks,
      walkWeeks: weeks,
      streak: streak,
      totalWorkouts: 3,
      deployments: 0,
      bindingConstraint: null,
      inputsNotReady: notReady,
      inputsNotReadyReason: null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('fourWeeksOf', () {
    test('the last training day of week 4', () {
      final r = _four(_lastDay)!;
      expect((r.done, r.planned), (12, 12));
      expect(r.weekDone, [true, true, true, true]);
    });

    test('a later open training day holds it back; a skipped one does not', () {
      expect(_four(23, weeks: _weeks(open: {_lastDay})), isNull);
      final skipped = _weeks(open: {_lastDay});
      skipped[3][4]['status'] = 'skipped';
      expect(_four(23, weeks: skipped), isNotNull);
    });

    test('a missed earlier day lowers the count', () {
      final r = _four(_lastDay, weeks: _weeks(open: {0}))!;
      expect((r.done, r.planned), (11, 12));
    });

    test('a day done on a rest row counts, and never past the plan', () {
      final w = _weeks(open: {0});
      w[0][1]['status'] = 'completed';
      expect(_four(_lastDay, weeks: w)!.done, 12);
      final all = _weeks();
      all[0][1]['status'] = 'completed';
      expect(_four(_lastDay, weeks: all)!.done, 12);
    });

    test('week 3, phase 2 and hold rows', () {
      expect(_four(18), isNull);
      final later = _weeks();
      for (final r in later[3]) {
        r['phase'] = 2;
      }
      expect(_four(_lastDay, weeks: later), isNull);
      final held = _weeks();
      held[3][4]['is_hold'] = true;
      expect(_four(_lastDay, weeks: held), isNull);
      held[3][4]['is_hold'] = false;
      held[0][0]['is_hold'] = true;
      expect(_four(_lastDay, weeks: held)!.planned, 11);
    });

    test('a logged row without a week, inside week 4, closes it', () {
      final w = _weeks();
      w[3][5] = {'date': _day(26), 'type': 'logged', 'status': 'completed'};
      expect(_four(26, weeks: w), isNotNull);
    });
  });

  group('finishRankRow', () {
    test('the three lines', () {
      expect(finishRankRow(_ready())!.line,
          '4 more streak days and you are promoted.');
      expect(finishRankRow(_ready(weeks: 0))!.line,
          '4 more streak days and 1 more week of service.');
      expect(finishRankRow(_ready(streak: 9, weeks: 0))!.line,
          'Keep your streak: 1 more week of service.');
      final r = finishRankRow(_ready(streak: 9, weeks: 0))!;
      expect((r.have, r.need), (7, 7));
    });

    test('silent whenever something else holds the rank back', () {
      expect(finishRankRow(const NextRankFailed()), isNull);
      expect(finishRankRow(const NextRankTop()), isNull);
      expect(finishRankRow(_ready(notReady: true)), isNull);
      expect(finishRankRow(_ready(other: const ['deployments'])), isNull);
      expect(finishRankRow(_ready(code: 'SubLt')), isNull);
      expect(finishRankRow(_ready(streak: 7)), isNull);
    });
  });

  group('on a real box', () {
    late Directory dir;

    setUp(() async {
      dir = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      setTestClockTo(DateTime(2031, 3, 28, 18));
    });

    tearDown(() async {
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      ActiveWorkoutNotifier.debugAccountCreatedAt = null;
      SyncService.pausedForSimulation = false;
      resetTestClock();
      await tearDownHiveForTests(dir);
    });

    Future<ActiveWorkoutData> finish() async {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue('u'),
        activeWorkoutProvider.overrideWith(_Seeded.new),
      ]);
      addTearDown(c.dispose);
      await c.read(activeWorkoutProvider.notifier).completeWorkout();
      return c.read(activeWorkoutProvider);
    }

    Future<bool> first() async => (await finish()).finishSummary!.firstWorkout;

    Future<void> earlierDay() =>
        HiveService.instance.workoutBox.put('wlog_2031-03-20', {
          'type': 'workout_log',
          'date': '2031-03-20',
        });

    test('the first workout ever', () async {
      expect(await first(), isTrue);
      expect(await first(), isFalse, reason: 'a second session the same day');
    });

    test('an earlier day on record, badge still locked: not the first',
        () async {
      await earlierDay();
      expect(await first(), isFalse);
    });

    test('a badge already earned is not earned again', () async {
      await HiveService.instance.configBox
          .put('unlockedBadges', {'firstWorkout': '2031-01-01T10:00:00'});
      expect(await first(), isFalse);
    });

    test('history not back: no medal for an old account, a medal for a new one',
        () async {
      SyncService.instance
          .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
      ActiveWorkoutNotifier.debugAccountCreatedAt = '2030-01-01T00:00:00Z';
      expect(await first(), isFalse);
      await HiveService.instance.workoutBox.clear();
      await HiveService.instance.configBox.delete('unlockedBadges');
      ActiveWorkoutNotifier.debugAccountCreatedAt = '2031-03-27T00:00:00Z';
      expect(await first(), isTrue);
    });

    Future<void> seedPlan() async {
      await HiveService.instance.userBox
          .put('plan_start_date', istDateStr(_planStart));
      await HiveService.instance.userBox.put('progress', {'current_phase': 1});
      for (final week in _weeks(open: {_lastDay, 26})) {
        for (final row in week) {
          await HiveService.instance.workoutBox
              .put('schedule_${row['date']}', row);
        }
      }
    }

    test('week 4: shown once, and only for a newly completed day', () async {
      await seedPlan();
      await earlierDay();
      // Saturday of week 4 is a rest row; only Friday is open after Thursday.
      final s = (await finish()).finishSummary!;
      expect(s.fourWeeks, isNotNull);
      expect((s.fourWeeks!.done, s.fourWeeks!.planned), (12, 12));
      expect(HiveService.instance.userBox.get(kFourWeeksShownKey), true);
      // A newly completed rest day after it: the flag holds it back.
      setTestClockTo(DateTime(2031, 3, 29, 18));
      expect((await finish()).finishSummary!.fourWeeks, isNull);
      // The flag gone, the same day again: not newly completed.
      await HiveService.instance.userBox.delete(kFourWeeksShownKey);
      expect((await finish()).finishSummary!.fourWeeks, isNull);
    });

    test('week 4 with the history not back: nothing, and no flag', () async {
      await seedPlan();
      await earlierDay();
      SyncService.instance
          .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
      expect((await finish()).finishSummary!.fourWeeks, isNull);
      expect(HiveService.instance.userBox.get(kFourWeeksShownKey), isNull);
    });

    test('a first workout that also closes week 4: the medal, and the four '
        'weeks are not spent', () async {
      await seedPlan();
      for (final key in HiveService.instance.workoutBox.keys.toList()) {
        final row = HiveService.instance.workoutBox.get(key) as Map;
        if (row['status'] == 'completed') {
          await HiveService.instance.workoutBox
              .put(key, {...row, 'status': 'planned'});
        }
      }
      final s = (await finish()).finishSummary!;
      expect(s.firstWorkout, isTrue);
      expect(s.fourWeeks, isNull);
      expect(HiveService.instance.userBox.get(kFourWeeksShownKey), isNull);
    });

    test('the rank row waits for the restore, then shows', () async {
      await HiveService.instance.userBox.put('profile', {
        'onboarding_completed_at': '2031-03-01T00:00:00Z',
      });
      await HiveService.instance.userBox
          .put('progress', {'last_workout_date': '2031-03-27'});
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue('u'),
        streakProvider.overrideWith(_Streak.new),
      ]);
      addTearDown(c.dispose);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      final sub = c.listen(finishRankProvider, (_, _) {});
      expect(sub.read(), isNull);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      c.invalidate(nextRankViewProvider);
      expect(sub.read()?.line, '4 more streak days and you are promoted.');
    });
  });
}
