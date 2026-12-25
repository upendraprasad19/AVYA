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
import 'package:icanbefitter/core/services/sync/own_logs_back_marks.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/ist_date.dart' show resetTestClock, setTestClock;
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/own_logs_back.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/calorie_safety.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';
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

  final back = Provider<bool>(ownLogsAreBack);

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

  test('nothing logged: five entries that each need more, and none for lifts, '
      'sleep and steps, nor a burn without a date of birth', () {
    final log = container().read(captainsLogProvider)!;
    expect([for (final e in log.entries) e.state],
        List.filled(5, CaptainsLogState.needsMore));
    expect([for (final e in log.entries) e.kind],
        CaptainsLogKind.values.where((k) => !const {
              CaptainsLogKind.liftProgress,
              CaptainsLogKind.dailyBurn,
              CaptainsLogKind.usualSleep,
              CaptainsLogKind.usualSteps,
            }.contains(k)));
  });

  test('the logs are back once the restore has settled for this account, and '
      'an open page hears it on the tick', () {
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    addTearDown(() {
      HiveUserSession.debugCurrentUidResolverForTests = null;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    });
    final c = container();
    final sub = c.listen(back, (_, _) {});
    expect(sub.read(), isFalse);
    SyncService.instance
        .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
    c.read(tick.notifier).bump();
    expect(sub.read(), isFalse,
        reason: 'food or weigh-ins did not come back (OI-744)');
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    c.read(tick.notifier).bump();
    expect(sub.read(), isTrue);
    c.read(token.notifier).set(_otherUser);
    expect(sub.read(), isFalse, reason: 'the boxes are of the first account');
    c.read(token.notifier).set('<anon>');
    expect(sub.read(), isFalse);
  });

  test('a start without a network: the marks of an earlier restore open the '
      'page once this one has given up, and the page hears it (OI-744)', () {
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    final sync = SyncService.instance;
    addTearDown(() {
      HiveUserSession.debugCurrentUidResolverForTests = null;
      sync.debugSetRestoreSettledUserIdForTest(null);
    });
    OwnLogsBackMarks.record(failed: const {});
    final sub = container().listen(back, (_, _) {});
    expect(sub.read(), isFalse, reason: 'the restore of this start still runs');
    sync.debugSetRestoreEndedUserIdForTest(kTestUserId);
    sync.restoreGaveUpTick.value++;
    expect(sub.read(), isTrue);
    expect(sync.restoreSettledForCurrentUser, isFalse);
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

  // AS2b2: the weight entry. Weigh-ins on 28 days, falling 0.4 kg a week.
  group('weight direction', () {
    Future<void> weighIns(
        {double perWeek = -0.4, int skipLast = 0, double from = 80}) async {
      for (var n = 27; n >= skipLast; n--) {
        final day = daysAgo(n);
        await hive().healthBox.put('weight_$day', {
          'type': 'weight_log',
          'date': day,
          'weight_kg': from + perWeek * (27 - n) / 7,
        });
      }
    }

    Future<void> profile([Map<String, dynamic> more = const {}]) =>
        hive().userBox.put('profile', {
          'primary_goal': 'lose_fat',
          'current_weight_kg': 80.0,
          'target_weight_kg': 70.0,
          'units_system': 'metric',
          ...more,
        });

    List<String> lines(CaptainsLog? log) =>
        captainsLogTextOf(entry(log, CaptainsLogKind.weightDirection)).lines;

    test('the rate from the box', () async {
      await weighIns();
      await profile();
      final log = container().read(captainsLogProvider);
      expect(lines(log), ['Going down about 0.4 kg a week']);
      expect(entry(log, CaptainsLogKind.weightDirection).confidence,
          FactConfidence.high);
    });

    test('the mark beside "down": an adult of a healthy weight only', () async {
      await weighIns(); // from 80 kg down
      const adult = {'date_of_birth': '1996-05-01', 'height_cm': 175.0};
      for (final (who, chip) in [
        (adult, 'STRONG READING'),
        ({...adult, 'date_of_birth': '${DateTime.now().year - 17}-01-01'}, null),
        // Thin at 78.5 kg, with a target that is not.
        ({...adult, 'height_cm': 210.0, 'target_weight_kg': 82.0}, null),
        ({...adult, 'target_weight_kg': 50.0}, null), // on the way to thin
        (const {'height_cm': 175.0}, null), // no date of birth
      ]) {
        await profile(who);
        final e = entry(container().read(captainsLogProvider),
            CaptainsLogKind.weightDirection);
        expect(captainsLogTextOf(e).lines, ['Going down about 0.4 kg a week']);
        expect(captainsLogTextOf(e).chip, chip, reason: '$who');
      }
    });

    test('the mark stays at the thin weight itself, and for a goal to gain: it '
        'says how sure the reading is', () async {
      const adult = {'date_of_birth': '1996-05-01'};
      Future<String?> chip(Map<String, dynamic> who) async {
        await profile(who);
        return captainsLogTextOf(entry(container().read(captainsLogProvider),
                CaptainsLogKind.weightDirection))
            .chip;
      }

      final thin = thinUnderKgAt(200); // 74 kg
      await weighIns(from: thin + 1.5);
      Future<void> today(double kg) => hive().healthBox.put(
          'weight_${daysAgo(0)}',
          {'type': 'weight_log', 'date': daysAgo(0), 'weight_kg': kg});
      const tall = {...adult, 'height_cm': 200, 'target_weight_kg': 74.0};
      await today(thin);
      expect(await chip(tall), 'STRONG READING');
      await today(thin - 0.1);
      expect(await chip(tall), isNull);
      await weighIns();
      expect(
          await chip({
            ...adult,
            'height_cm': 175.0,
            'primary_goal': 'build_muscle',
            'target_weight_kg': 85.0,
          }),
          'STRONG READING');
    });

    test('a weigh-in, a restore and a day rollover reach a watched log', () async {
      await weighIns(perWeek: 0);
      await profile();
      final c = container();
      final sub = c.listen(captainsLogProvider, (_, _) {});
      expect(lines(sub.read()), ['Holding steady']);
      await weighIns(perWeek: 0.5);
      c.invalidate(weightHistoryProvider);
      await c.pump();
      expect(lines(sub.read()), ['Going up about 0.5 kg a week']);
      // Home refreshes the weigh-ins on a restore (home_screen.dart).
      await weighIns(perWeek: -0.5);
      c.invalidate(weightHistoryProvider);
      c.read(tick.notifier).bump();
      await c.pump();
      expect(lines(sub.read()), ['Going down about 0.5 kg a week']);
      // Nine days on with no weigh-in: the last one is over a week old. The
      // rollover invalidates the forecast provider (day_rollover_service).
      final later = DateTime.now().add(const Duration(days: 9));
      setTestClock(() => later);
      addTearDown(resetTestClock);
      c.invalidate(goalForecastProvider);
      await c.pump();
      expect(lines(sub.read()).single,
          startsWith('Needs weigh-ins spread well over the last 28 days'));
    });

    test('a change of unit alone changes the words; another profile write does '
        'not rebuild', () async {
      await weighIns();
      await profile();
      final c = container();
      var calls = 0;
      final sub = c.listen(captainsLogProvider, (_, _) => calls++);
      expect(lines(sub.read()), ['Going down about 0.4 kg a week']);
      await profile({'full_name': 'New Name'});
      c.invalidate(userProfileProvider);
      await c.pump();
      expect(calls, 0);
      await profile({'units_system': 'imperial'});
      c.invalidate(userProfileProvider);
      await c.pump();
      expect(calls, 1);
      expect(lines(sub.read()), ['Going down about 0.9 lbs a week']);
    });

    test('a stored goal day cuts the window, and the words do not say the '
        'goal changed', () async {
      await weighIns();
      await profile({'goal_changed_at': '${daysAgo(10)}T12:00:00.000'});
      expect(lines(container().read(captainsLogProvider)), [
        'Counts from the day your goal was last set. Shows after about three '
            'weeks of regular weigh-ins.',
      ]);
    });

    test('another account does not see the first one\'s weight', () async {
      await weighIns();
      await profile();
      final c = container();
      final sub = c.listen(captainsLogProvider, (_, _) {});
      expect(entry(sub.read(), CaptainsLogKind.weightDirection).state,
          CaptainsLogState.known);
      await HiveUserSession.openForUser(_otherUser);
      c.read(token.notifier).set(_otherUser);
      expect(entry(sub.read(), CaptainsLogKind.weightDirection).state,
          CaptainsLogState.needsMore);
    });

    test('no forecast view: this entry fails, the others stand', () async {
      await seed();
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        goalForecastProvider.overrideWith((ref) => null),
      ]);
      addTearDown(c.dispose);
      final log = c.read(captainsLogProvider)!;
      expect([
        for (final e in log.entries)
          if (e.state != CaptainsLogState.known) (e.kind, e.state),
      ], [
        (CaptainsLogKind.weightDirection, CaptainsLogState.failed),
      ]);
    });
  });

  // AS4a-2: the counts of "What's coming", from the rows as the app stores them.
  group('how far each entry is', () {
    /// Two meals on each of the [days], enough for a full day.
    Future<void> food(Iterable<int> days) async {
      for (final n in days) {
        await hive().nutritionBox.putAll({
          'nlog_l_$n': mealRow(daysAgo(n), 'lunch', ['Rice']),
          'nlog_d_$n': mealRow(daysAgo(n), 'dinner', ['Roti'], kcal: 1300),
        });
      }
    }

    Future<void> weights(Iterable<int> days) async {
      for (final n in days) {
        await hive().healthBox.put('weight_${daysAgo(n)}', {
          'type': 'weight_log',
          'date': daysAgo(n),
          'weight_kg': 80.0,
        });
      }
    }

    Future<void> profile({int age = 28}) => hive().userBox.put('profile', {
          'date_of_birth': '${DateTime.now().year - age}-01-01',
          'gender': 'male',
          'height_cm': 178,
          'current_weight_kg': 80.0,
          'primary_goal': 'lose_fat',
          'activity_level': 'lightly_active',
          'fitness_experience': 'some_experience',
          'body_fat_pct': 18,
        });

    /// have, need and the meal of every entry of the log.
    Map<String, (int, int, String?)?> counts(CaptainsLog? log) => {
          for (final e in log!.entries)
            e.kind.name: e.progress == null
                ? null
                : (e.progress!.have, e.progress!.need, e.progress!.slot),
        };

    test('day 1: nothing but a profile', () async {
      await profile();
      await hive().userBox.put('target_history', kTargets);
      expect(counts(container().read(captainsLogProvider)), {
        'trainingDays': (0, 6, null),
        'weightDirection': null,
        'dailyBurn': (0, 14, null),
        'loggingDays': null,
        'proteinMeal': (0, 3, null),
        'favouriteFoods': (0, 7, 'breakfast'),
      });
    });

    test('day 3: two days behind them; today counts for training alone',
        () async {
      await profile();
      await hive().userBox.put('target_history', kTargets);
      await food([0, 1, 2]);
      await weights([0, 2]);
      for (final n in [0, 2]) {
        await hive()
            .workoutBox
            .put('wlog_${daysAgo(n)}', workoutRow(daysAgo(n)));
      }
      expect(counts(container().read(captainsLogProvider)), {
        'trainingDays': (3, 21, null),
        'weightDirection': null,
        'dailyBurn': (2, 14, null),
        'loggingDays': null,
        'proteinMeal': (2, 3, null),
        'favouriteFoods': (2, 7, 'lunch'),
      });
    });

    test('day 10: what is shown has no count, and the smaller share of the '
        'burn is named', () async {
      await profile();
      await hive().userBox.put('target_history', kTargets);
      await food([for (var n = 1; n <= 9; n++) n]);
      await weights([1, 5, 9]);
      for (final n in [1, 3, 5, 8]) {
        await hive()
            .workoutBox
            .put('wlog_${daysAgo(n)}', workoutRow(daysAgo(n)));
      }
      final log = container().read(captainsLogProvider);
      expect(counts(log), {
        'trainingDays': (8, 21, null),
        'weightDirection': null,
        'dailyBurn': (3, 8, null), // 9 of 14 food days are the larger share
        'loggingDays': null,
        'proteinMeal': null,
        'favouriteFoods': null,
      });
      expect(entry(log, CaptainsLogKind.proteinMeal).state,
          CaptainsLogState.known);
      expect(entry(log, CaptainsLogKind.favouriteFoods).state,
          CaptainsLogState.known);
    });

    test('full days of two months ago do not count', () async {
      await hive().userBox.put('target_history', kTargets);
      await food([1, 40, 41]);
      expect(
          counts(container().read(captainsLogProvider))['proteinMeal'],
          (1, 3, null));
    });

    test('no protein target: no count, however many days', () async {
      await food([1, 2]);
      expect(
          entry(container().read(captainsLogProvider),
                  CaptainsLogKind.proteinMeal)
              .progress,
          isNull);
    });

    test('a 17-year-old: no weigh-in is asked for or counted', () async {
      await profile(age: 17);
      await weights([1, 5, 9]);
      final log = container().read(captainsLogProvider)!;
      expect(counts(log), {
        'trainingDays': (0, 6, null),
        'weightDirection': null,
        'loggingDays': null,
        'proteinMeal': null,
        'favouriteFoods': (0, 7, 'breakfast'),
      });
    });
  });

  test('one fact that throws: the other entries stand, one report over two '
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
        CaptainsLogState.needsMore, // no weigh-ins seeded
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
