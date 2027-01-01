// OI-594 (founder 2026-12-16: 8 weeks on both sides): a swap in a week more
// than 8 weeks ahead (reachable through a coach-scheduled template day) is
// refused by the ONE entry point before anything is written or counted, and
// the preview names the same refusal; a week exactly 8 weeks ahead still
// swaps. Before the fix the swap went through and the server never counted
// it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../../helpers/hive_test_setup.dart';

// Today: Thu 24 Sep 2026 (week of Mon 21). +56 days = Mon 16 Nov (allowed),
// +63 days = Mon 23 Nov (refused).
const okWed = '2026-11-18';
const okThu = '2026-11-19';
const farWed = '2026-11-25';
const farThu = '2026-11-26';

// ignore: deprecated_member_use
SwapService get engine => SwapService.instance;

Map<String, dynamic> workout(String date, String name) => {
      'date': date,
      'day_of_week': 0,
      'week': 1,
      'phase': 4,
      'type': 'workout',
      'workout_name': name,
      'exercises': [
        {'exercise_name': '$name A', 'sets': 3}
      ],
      'status': 'planned',
      'is_swapped': false,
      'original_date': null,
    };

Future<void> put(String date, Map<String, dynamic> row) =>
    HiveService.instance.workoutBox.put('schedule_$date', row);

String? nameOf(String date) {
  final raw = HiveService.instance.workoutBox.get('schedule_$date');
  return raw is Map ? raw['workout_name'] as String? : null;
}

void main() {
  late Directory dir;
  var recorded = 0;
  var planPushes = 0;

  setUp(() async {
    dir = await setUpHiveForTests();
    setTestClockTo(DateTime.utc(2026, 9, 24, 4, 30)); // Thu 24, 10:00 IST
    recorded = 0;
    planPushes = 0;
    DaySwapAllowance.debugConsumeForTests = (_) async => null;
    SwapService.debugOnPlanPushForTests = () => planPushes++;
    SwapService.debugSwapWriteForTests = null;
    SwapService.debugRecordSwapForTests = (weekStart, {required isPro}) async {
      recorded++;
      return DayAllowance(weekStart: weekStart, used: recorded, limit: 3);
    };
    await put(okWed, workout(okWed, 'Push'));
    await put(okThu, workout(okThu, 'Pull'));
    await put(farWed, workout(farWed, 'Legs'));
    await put(farThu, workout(farThu, 'Core'));
  });

  tearDown(() async {
    DaySwapAllowance.debugConsumeForTests = null;
    SwapService.debugOnPlanPushForTests = null;
    SwapService.debugRecordSwapForTests = null;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  Future<DaySwapResult> swap(String a, String b) => engine.swapDays(
      dateA: a, dateB: b, origin: DaySwapOrigin.coach, isPro: true);

  test('9 weeks ahead: refused tooFarAhead, nothing written, nothing counted',
      () async {
    final r = await swap(farWed, farThu);
    expect(r, isA<DaySwapRefused>());
    expect((r as DaySwapRefused).reason, DaySwapRefusal.tooFarAhead);
    expect(r.date, farWed);
    expect(nameOf(farWed), 'Legs');
    expect(nameOf(farThu), 'Core');
    expect(recorded, 0);
    expect(planPushes, 0);
    expect(DaySwapCopy.errorFor(r, isPro: true, limit: 3),
        'Wednesday is more than 8 weeks ahead. Nothing was changed.');
  });

  test('the preview names the same refusal', () {
    final p = engine.preview(dateA: farWed, dateB: farThu, isPro: true);
    expect(p.refusal, DaySwapRefusal.tooFarAhead);
  });

  test('exactly 8 weeks ahead still swaps and counts once', () async {
    final r = await swap(okWed, okThu);
    expect(r, isA<DaySwapDone>());
    expect(nameOf(okWed), 'Pull');
    expect(nameOf(okThu), 'Push');
    expect(recorded, 1);
  });
}
