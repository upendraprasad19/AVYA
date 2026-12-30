// The welcome-back card (plan docs/plans/2026-12-30-welcome-back.md): a missed
// workout trades places with today's, or goes onto today's rest day. Real Hive,
// the real engine. Mon 9 to Sun 15 June 2031; today is Fri 13, 10:00 IST.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../../helpers/hive_test_setup.dart';
import '../../helpers/legacy_freeze_path.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11';
const thu = '2031-06-12', fri = '2031-06-13', sat = '2031-06-14', sun = '2031-06-15';

// ignore: deprecated_member_use
SwapService get engine => SwapService.instance;

Map<String, dynamic> workout(String date, String name, {String status = 'planned'}) => {
      'date': date,
      'type': 'workout',
      'status': status,
      'workout_name': name,
      'exercises': [
        {'exercise_name': '$name A', 'sets': 3}
      ],
    };
Map<String, dynamic> rest(String date) => {
      'date': date,
      'type': 'rest',
      'status': 'rest',
      'workout_name': 'Rest Day',
      'exercises': <Map<String, dynamic>>[],
    };

void main() {
  setUp(useLegacyFreezePath);
  late Directory dir;
  var settled = 0;

  Future<void> put(Map<String, dynamic> row) =>
      HiveService.instance.workoutBox.put('schedule_${row['date']}', row);
  Map<dynamic, dynamic> row(String day) =>
      HiveService.instance.workoutBox.get('schedule_$day') as Map;

  setUp(() async {
    dir = await setUpHiveForTests();
    setTestClockTo(DateTime.parse('${fri}T10:00:00+05:30'));
    settled = 0;
    DaySwapAllowance.debugConsumeForTests =
        (_) async => fail('no free move is asked for');
    SwapService.debugOnPlanPushForTests = () {};
    SwapService.debugSettleRefundsForTests = ({required bool isPro}) {
      settled++;
      return StreakProgressService.instance.settleRescueRefunds(isPro: isPro);
    };
    await HiveService.instance.userBox.put('profile',
        {'id': 'A', 'onboarding_completed_at': '2031-06-01T10:00:00Z'});
    await HiveService.instance.userBox.put('progress', {
      'streak_freezes_available': 0,
      'streak_freeze_used_dates': [tue],
      'streak_freezes_last_refill': mon,
    });
    await put(workout(mon, 'Push', status: 'completed'));
    await put(workout(tue, 'Pull'));
    await put(workout(wed, 'Legs'));
    await put(workout(thu, 'Upper'));
    await put(workout(fri, 'Lower'));
    await put(workout(sat, 'Arms'));
    await put(rest(sun));
  });
  tearDown(() async {
    DaySwapAllowance.debugConsumeForTests = null;
    SwapService.debugOnPlanPushForTests = null;
    SwapService.debugSettleRefundsForTests = null;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  Future<DaySwapResult> swap(String a, String b,
          [DaySwapOrigin origin = DaySwapOrigin.welcomeBack]) =>
      engine.swapDays(dateA: a, dateB: b, origin: origin, isPro: false);
  DaySwapRefusal? preview(String a, String b,
          [DaySwapOrigin origin = DaySwapOrigin.welcomeBack]) =>
      engine.preview(dateA: a, dateB: b, isPro: false, origin: origin).refusal;

  test('a workout day: the two trade places, nothing is rescued, no move spent', () async {
    final streak = WorkoutRepository.instance.currentStreak();
    final missed = engine.missedRun();
    expect(preview(tue, fri), isNull);
    final done = await swap(tue, fri) as DaySwapDone;
    expect((row(fri)['workout_name'], row(fri)['status']), ('Pull', 'planned'));
    expect((row(tue)['workout_name'], row(tue)['status']), ('Lower', 'planned'));
    expect(row(tue).containsKey(DaySwapRules.rescuedIntoKey), isFalse);
    expect((settled, done.freezeRefunded), (0, false));
    expect(StreakProgressService.rescueRefundsOwed([tue]), isEmpty);
    expect(UserRepository.instance.getProgress()!['streak_freezes_available'], 0);
    expect(engine.missedRun(), missed, reason: 'Tuesday still reads as missed');
    expect(WorkoutRepository.instance.currentStreak(), streak);
    expect(DaySwapAllowance.instance.current(mon, isPro: false).used, 0);
  });

  test('a rest day: the rescue as the question does it', () async {
    await put(rest(fri));
    final done = await swap(tue, fri) as DaySwapDone;
    expect(row(fri)['workout_name'], 'Pull');
    expect(row(tue)['status'], 'rest');
    expect(row(tue)[DaySwapRules.rescuedIntoKey], fri);
    expect((settled, done.freezeRefunded), (1, true));
  });

  test('nobody else may put a missed workout onto a workout day', () async {
    for (final origin in DaySwapOrigin.values) {
      if (origin == DaySwapOrigin.welcomeBack) continue;
      expect(preview(tue, fri, origin), DaySwapRefusal.past, reason: origin.name);
      expect(await swap(tue, fri, origin), isA<DaySwapRefused>(), reason: origin.name);
    }
    expect(row(tue)['workout_name'], 'Pull');
    final states = engine.weekStates(fri);
    expect(states.firstWhere((s) => s.date == tue).lock, DaySwapRefusal.past);
  });

  test('refused: not missed, not today, started, done, sick, another week', () async {
    Future<void> no(String a, String b, String why) async =>
        expect(await swap(a, b), isA<DaySwapRefused>(), reason: why);
    await no(mon, fri, 'Monday is done');
    await no(tue, sat, 'only today takes one');
    await no(sat, fri, 'tomorrow is not missed');
    await no(fri, sat, 'today is not missed');
    await no(fri, tue, 'the missed day comes first');
    await no('2031-06-07', fri, 'another week');
    await put({...workout(fri, 'Lower'), 'reason': 'sick'});
    await no(tue, fri, 'a sick day');
    await put(workout(fri, 'Lower', status: 'completed'));
    await no(tue, fri, 'today is done');
    await put(workout(fri, 'Lower', status: 'skipped'));
    await no(tue, fri, 'skipped');
    await put(workout(fri, 'Lower'));
    await HiveService.instance.workoutBox.put('exlog_${fri}_x', {'date': fri, 'exercise_name': 'Row'});
    await no(tue, fri, 'started');
    expect(row(tue)['workout_name'], 'Pull');
  });

  test('the run: back to the last trained day, rest and sick days passed over', () async {
    expect(engine.missedRun(), [thu, wed, tue]);
    await put({...workout(wed, 'Legs'), 'reason': 'sick'});
    await put(rest(thu));
    expect(engine.missedRun(), [tue]);
    await put(workout(thu, 'Upper'));
    await HiveService.instance.workoutBox.put('exlog_${wed}_x', {'date': wed, 'exercise_name': 'Row'});
    expect(engine.missedRun(), [thu], reason: 'a logged set is training, also on a sick day');
    await put(workout(fri, 'Lower', status: 'completed'));
    expect(engine.missedRun(), isEmpty, reason: 'today is trained');
  });

  test('the run: across weeks, 34 days at most, not before the first day', () async {
    await HiveService.instance.workoutBox.delete('schedule_$mon');
    await put(workout('2031-06-06', 'Old'));
    expect(engine.missedRun(), [thu, wed, tue, '2031-06-06']);
    await put(workout('2031-05-20', 'Before'));
    expect(engine.missedRun().last, '2031-06-06', reason: 'before the sign-up');
    await HiveService.instance.userBox.put('profile',
        {'id': 'A', 'onboarding_completed_at': '2031-01-01T10:00:00Z'});
    await put(workout('2031-05-10', 'Day 34'));
    await put(workout('2031-05-09', 'Day 35'));
    expect(engine.missedRun().last, '2031-05-10');
  });
}
