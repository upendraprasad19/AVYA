// First month 3a (docs/plans/2026-12-29-first-month-3a-missed-card.md): Home's
// question about a missed workout moves that workout alone, without asking or
// spending the week's free move. Real Hive, the real engine. Week of Mon 21 to
// Sun 27 Sep 2026; "today" is Fri 25.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../../helpers/hive_test_setup.dart';
import '../../helpers/legacy_freeze_path.dart';

const mon = '2026-09-21';
const tue = '2026-09-22';
const wed = '2026-09-23';
const thu = '2026-09-24';
const fri = '2026-09-25'; // today
const sat = '2026-09-26';
const sun = '2026-09-27';
const nextMon = '2026-09-28';

// ignore: deprecated_member_use
SwapService get engine => SwapService.instance;

Map<String, dynamic> workout(String date, String name,
        {String status = 'planned'}) =>
    {
      'date': date,
      'week': 2,
      'phase': 3,
      'type': 'workout',
      'workout_name': name,
      'exercises': [
        {'exercise_name': '$name A', 'sets': 3}
      ],
      'status': status,
      'is_swapped': false,
      'original_date': null,
    };

Map<String, dynamic> rest(String date) => {
      'date': date,
      'week': 2,
      'phase': 3,
      'type': 'rest',
      'workout_name': 'Rest Day',
      'exercises': <Map<String, dynamic>>[],
      'status': 'rest',
    };

Future<void> put(String date, Map<String, dynamic> row) =>
    HiveService.instance.workoutBox.put('schedule_$date', row);

Map<String, dynamic>? row(String date) {
  final raw = HiveService.instance.workoutBox.get('schedule_$date');
  return raw is Map ? Map<String, dynamic>.from(raw) : null;
}

Future<void> progress({required int available, List<String> used = const []}) =>
    HiveService.instance.userBox.put('progress', {
      'streak_freezes_available': available,
      'streak_freeze_used_dates': used,
      'streak_freezes_last_refill': mon,
    });

Map<String, dynamic> prog() =>
    Map<String, dynamic>.from(UserRepository.instance.getProgress() ?? {});

List<String> ledger() =>
    (prog()['streak_freeze_used_dates'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();

void main() {
  // OI-674: this file pins the on-device freeze bodies (the old path).
  setUp(useLegacyFreezePath);
  late Directory dir;
  final nonFatals = <String>[];

  setUp(() async {
    dir = await setUpHiveForTests();
    setTestClockTo(DateTime.utc(2026, 9, 25, 4, 30)); // Fri 25, 10:00 IST
    nonFatals.clear();
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) {};
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, st, {required reason, extra}) => nonFatals.add(reason);
    DaySwapAllowance.debugConsumeForTests = (_) async => null;
    SwapService.debugOnPlanPushForTests = () {};
    SwapService.debugSwapWriteForTests = null;
    SwapService.debugRecordSwapForTests = null;
    SwapService.debugSettleRefundsForTests = null;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'onboarding_completed_at': '2026-09-01T10:00:00Z',
    });
    await put(mon, workout(mon, 'Push', status: 'completed'));
    await put(tue, rest(tue));
    await put(wed, workout(wed, 'Legs')); // missed
    await put(thu, workout(thu, 'Calisthenics', status: 'completed'));
    await put(fri, rest(fri)); // today, a rest day
    await put(sat, workout(sat, 'Legs + Core'));
    await put(sun, rest(sun));
    await progress(available: 0);
  });

  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    DaySwapAllowance.debugConsumeForTests = null;
    SwapService.debugOnPlanPushForTests = null;
    SwapService.debugSwapWriteForTests = null;
    SwapService.debugRecordSwapForTests = null;
    SwapService.debugSettleRefundsForTests = null;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  final week = DaySwapRules.mondayOf(fri);
  Future<DaySwapResult> move(String missed, String to,
          {DaySwapOrigin origin = DaySwapOrigin.missedCard}) =>
      engine.swapDays(dateA: missed, dateB: to, origin: origin, isPro: false);
  Future<void> spend() async {
    await DaySwapAllowance.instance.recordSwap(week, isPro: false);
    expect(DaySwapAllowance.instance.current(week, isPro: false).spent, isTrue);
  }

  test('yesterday to today: moved, marked, the freeze back, no move spent', () async {
    await put(thu, workout(thu, 'Pull'));
    await progress(available: 0, used: [thu]);
    var asked = 0;
    DaySwapAllowance.debugConsumeForTests = (_) async {
      asked++;
      return null;
    };
    final done = await move(thu, fri) as DaySwapDone;
    expect(row(fri)!['workout_name'], 'Pull');
    expect(row(thu)!['status'], 'rest');
    expect(row(thu)![DaySwapRules.rescuedIntoKey], fri);
    expect(row(fri)!['arranged_at_ms'], isA<int>());
    expect(done.freezeRefunded, isTrue);
    expect(done.allowanceAfter.used, 0);
    expect(DaySwapAllowance.instance.current(week, isPro: false).used, 0);
    expect(asked, 0, reason: 'the server is not asked to count it');
  });

  test('today to tomorrow the same evening', () async {
    await put(fri, workout(fri, 'Legs + Core'));
    await put(sat, rest(sat));
    expect(await move(fri, sat), isA<DaySwapDone>());
    expect(await move(fri, sat, origin: DaySwapOrigin.firstDay), isA<DaySwapRefused>());
    expect(row(sat)!['workout_name'], 'Legs + Core');
    expect(row(fri)!['status'], 'rest');
  });

  test('with the free move spent it still moves, and only for this card', () async {
    await spend();
    DaySwapPreview preview(DaySwapOrigin? origin) =>
        engine.preview(dateA: wed, dateB: fri, isPro: false, origin: origin);
    expect(preview(DaySwapOrigin.missedCard).refusal, isNull);
    expect(preview(DaySwapOrigin.finishCard).refusal, DaySwapRefusal.allowanceSpent);
    expect(preview(null).refusal, DaySwapRefusal.allowanceSpent);
    expect((await move(wed, fri, origin: DaySwapOrigin.homePicker) as DaySwapRefused).reason,
        DaySwapRefusal.allowanceSpent);
    expect(await move(wed, fri), isA<DaySwapDone>());
    expect(DaySwapAllowance.instance.current(week, isPro: false).used, 1);
  });

  test('a workout that was not missed never moves', () async {
    // Today became a workout day after the card was drawn.
    await put(fri, workout(fri, 'Arms'));
    expect(await move(fri, sat), isA<DaySwapRefused>());
    expect(row(sat)!['workout_name'], 'Legs + Core');
    expect(row(fri)!['workout_name'], 'Arms');
    // And two rest days have nothing to move.
    await put(fri, rest(fri));
    await put(sat, rest(sat));
    expect(await move(fri, sat), isA<DaySwapRefused>());
  });

  group('missedOn', () {
    test('a planned workout nobody logged, today too', () async {
      expect(engine.missedOn(wed), isTrue);
      await put(fri, workout(fri, 'Arms'));
      expect(engine.missedOn(fri), isTrue);
    });
    test('not a rest day, a done, moved or skipped one, nor an empty day', () async {
      expect(engine.missedOn(tue), isFalse);
      expect(engine.missedOn(thu), isFalse);
      for (final status in ['moved', 'dropped', 'skipped']) {
        await put(wed, workout(wed, 'Legs', status: status));
        expect(engine.missedOn(wed), isFalse, reason: status);
      }
      expect(engine.missedOn('2026-09-14'), isFalse);
    });
    test('not with a log of that day', () async {
      await HiveService.instance.workoutBox
          .put(WorkoutWriteService.wlogKey(DaySwapRules.utcDate(wed)), {'x': 1});
      expect(engine.missedOn(wed), isFalse);
    });
    test('not while it is being done', () async {
      expect(engine.missedOn(wed, inProgressDate: wed), isFalse);
      expect(engine.missedOn(wed, inProgressDate: fri), isTrue);
    });
    test('not before the first day', () async {
      await HiveService.instance.userBox.put(
          'profile', {'id': 'A', 'onboarding_completed_at': '2026-09-24T10:00:00Z'});
      await HiveService.instance.workoutBox.delete('schedule_$mon');
      expect(engine.missedOn(wed), isFalse);
    });
    test('not while its workout can still be finished', () async {
      await HiveService.instance.workoutBox.put(
          UnfinishedWorkoutStore.key,
          jsonEncode(UnfinishedWorkout(
            startedAt: DateTime.utc(2026, 9, 24, 14),
            lastSetAt: DateTime.utc(2026, 9, 25, 4),
            saveableSets: 1,
            session: const {},
          ).toMap()));
      expect(UnfinishedWorkoutStore.read()?.startDay, thu);
      await put(thu, workout(thu, 'Pull'));
      expect(engine.missedOn(thu), isFalse);
      expect(engine.missedOn(wed), isTrue);
    });
  });
}
