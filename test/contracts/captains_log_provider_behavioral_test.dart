// AS2b1 (OI-299), T3: `captainsLogProvider` over real Hive with the REAL source
// providers. Expected values are written out, never computed with the fact
// functions. Plan docs/plans/athlete-state-as2b-captains-log-screen.md.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/train/providers/workout_surface_invalidation.dart';

import '../helpers/captains_log_fixture.dart';
import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';

void main() {
  late Directory tmp;
  HiveService hive() => HiveService.instance;

  setUp(() async {
    tmp = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    debugResetCaptainsLogReports();
  });

  tearDown(() async {
    debugFailCaptainsLogKind = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tmp);
  });

  Future<void> seed() async {
    final rows = eightWeeks();
    await hive().nutritionBox.putAll(rows.food);
    await hive().workoutBox.putAll(rows.workouts);
    await hive().userBox.put('target_history', kTargets);
  }

  final tick = NotifierProvider<_Tick, int>(_Tick.new);
  final token = NotifierProvider<_Token, String>(_Token.new);

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      restoreCompletedTickProvider.overrideWith((ref) => ref.watch(tick)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  CaptainsLogEntry entry(CaptainsLog? log, CaptainsLogKind kind) =>
      log!.entries.singleWhere((e) => e.kind == kind);

  test('eight weeks of logs: every entry, against values written by hand',
      () async {
    await seed();
    final log = container().read(captainsLogProvider);

    final training = entry(log, CaptainsLogKind.trainingDays);
    expect(training.confidence, FactConfidence.high);
    final days = training.reading! as TrainingDaysReading;
    expect(days.weekdays, eightWeeksWeekdays());
    expect(days.hour, 19);

    final logging = entry(log, CaptainsLogKind.loggingDays);
    expect(logging.confidence, FactConfidence.high);
    final good = logging.reading! as LoggingDaysReading;
    expect((good.goodDays, good.windowDays), (11, 28));

    // 11 full days of 2,000 kcal; average protein 20 + 60 = 80 g of 120.
    // 90 % is 108: 28 g short, rounded up to 30; breakfast is the lowest.
    final protein = entry(log, CaptainsLogKind.proteinMeal);
    expect(protein.state, CaptainsLogState.known);
    expect((protein.reading! as ProteinMealReading).sentence,
        startsWith('Breakfast is your lowest-protein meal. Adding 30 g there'));

    // Upma ended 40 days ago; Dosa's third day is today: neither counts.
    final foods = entry(log, CaptainsLogKind.favouriteFoods);
    final reading = foods.reading! as FavouriteFoodsReading;
    expect([for (final m in reading.meals) m.slot], ['lunch', 'dinner']);
    expect(reading.meals[0].foods.toSet(), {'Rice', 'Rajma'});
    expect(reading.meals[1].foods, ['Roti']);
    expect(reading.windowDays, 28);
    expect(foods.confidence, FactConfidence.medium,
        reason: 'dinner has 11 days, lunch 14');
  });

  test('nothing logged: four entries that each need more', () {
    final log = container().read(captainsLogProvider)!;
    expect([for (final e in log.entries) e.state],
        List.filled(4, CaptainsLogState.needsMore));
  });

  test('signed out, and a token with no open session: null, and no source is '
      'read', () async {
    await seed();
    final c = container();
    c.read(token.notifier).set('<anon>');
    expect(c.read(captainsLogProvider), isNull);
    expect(c.exists(nutritionHistoryProvider), isFalse);
    expect(c.exists(calendarWeekProvider), isFalse);

    await HiveUserSession.closeAll();
    final d = container();
    expect(d.read(captainsLogProvider), isNull);
    expect(d.exists(nutritionHistoryProvider), isFalse);
  });

  test('another account reads its own logs', () async {
    await seed();
    final c = container();
    final sub = c.listen(captainsLogProvider, (_, _) {});
    expect(sub.read()!.hasKnown, isTrue);
    await HiveUserSession.openForUser(_otherUser);
    c.read(token.notifier).set(_otherUser);
    expect(sub.read()!.hasKnown, isFalse);
  });

  group('while it is watched', () {
    late ProviderContainer c;
    late ProviderSubscription<CaptainsLog?> sub;
    var calls = 0;

    setUp(() async {
      await seed();
      calls = 0;
      c = container();
      sub = c.listen(captainsLogProvider, (_, _) => calls++);
      sub.read();
    });

    Future<void> settle() => c.pump();

    int goodDays() => (entry(sub.read(), CaptainsLogKind.loggingDays).reading!
            as LoggingDaysReading)
        .goodDays;
    int? hour() => (entry(sub.read(), CaptainsLogKind.trainingDays).reading!
            as TrainingDaysReading)
        .hour;

    test('a meal logged for an earlier day', () async {
      await hive()
          .nutritionBox
          .put('nlog_new', mealRow(daysAgo(12), 'dinner', ['Dal']));
      c.invalidate(dailyNutritionProvider);
      await settle();
      expect(calls, 1);
      expect(goodDays(), 12);
    });

    test('workouts written with the streak unchanged', () async {
      final streak = c.read(streakProvider);
      // Ten newest sessions an hour later: only the usual hour moves.
      final box = hive().workoutBox;
      for (final key in box.keys.toList()) {
        final row = box.get(key);
        if (row is Map && row['type'] == 'workout_log') {
          await box.put(
              key, workoutRow(row['date'] as String, at: '06:10:00'));
        }
      }
      invalidateWorkoutSurfaces(c.invalidate, source: 'test');
      await settle();
      expect(c.read(streakProvider), streak);
      expect(calls, 1);
      expect(hour(), 6);
    });

    test('a second workout on a day that has one, and one the coach logged',
        () async {
      // Two rows of one day, each written with the refresh of its own door
      // (the coach's log goes through the same one).
      final streak = c.read(streakProvider);
      for (final key in ['wlog_${daysAgo(3)}_2', 'wlog_${daysAgo(3)}_coach']) {
        for (var n = 0; n < 6; n++) {
          await hive().workoutBox.put(
              '${key}_$n', workoutRow(daysAgo(3), at: '23:59:0$n'));
        }
      }
      invalidateWorkoutSurfaces(c.invalidate, source: 'test');
      await settle();
      expect(c.read(streakProvider), streak);
      expect(calls, 1);
      expect(hour(), 23);
      expect(
          (entry(sub.read(), CaptainsLogKind.trainingDays).reading!
                  as TrainingDaysReading)
              .weekdays,
          eightWeeksWeekdays(),
          reason: 'one day trained twice is one training day');
    });

    test('a restore', () async {
      await hive()
          .nutritionBox
          .put('nlog_restored', mealRow(daysAgo(13), 'dinner', ['Dal']));
      c.read(tick.notifier).bump();
      await settle();
      expect(calls, greaterThanOrEqualTo(1));
      expect(goodDays(), 12);
    });

    test('nobody watching: it is dropped, not kept', () async {
      expect(c.exists(captainsLogProvider), isTrue);
      sub.close();
      await settle();
      expect(c.exists(captainsLogProvider), isFalse);
    });
  });

  test('one fact that throws: the other three stand, one report over two '
      'rebuilds, and it is back once the cause is gone', () async {
    await seed();
    final reasons = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, st, {required reason, extra}) => reasons.add(reason);
    debugFailCaptainsLogKind = CaptainsLogKind.proteinMeal;
    final c = container();
    CaptainsLog read() => c.read(captainsLogProvider)!;
    for (var i = 0; i < 2; i++) {
      expect([for (final e in read().entries) e.state], [
        CaptainsLogState.known,
        CaptainsLogState.known,
        CaptainsLogState.failed,
        CaptainsLogState.known,
      ]);
      c.invalidate(captainsLogProvider);
    }
    expect(reasons, ['captains_log_proteinMeal']);
    debugFailCaptainsLogKind = null;
    c.invalidate(captainsLogProvider);
    expect(read().hasFailed, isFalse);
  });
}

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String v) => state = v;
}
