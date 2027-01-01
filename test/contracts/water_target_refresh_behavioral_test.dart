// c8e4f1: the water target follows the profile it is worked out from, and the
// urine colour is today's. The REAL providers, listened to as a mounted screen
// does, on real Hive. And (AS4b-1 landing 2, plan
// docs/plans/athlete-state-as4b1-water-target.md) it follows the plan's day,
// here and in Nutrition History; the pure rule is in
// test/services/water_target_service_test.dart.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/water_target_refresh_behavioral_test.dart
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/conversational_log_handler.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/onboarding/providers/onboarding_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';

import '../helpers/hive_test_setup.dart';

/// The week strip of a day the test chooses: what the midnight rollover does to
/// the real one.
class _Week extends CalendarWeekNotifier {
  _Week(this.today);
  DateTime today;
  int builds = 0;
  @override
  List<CalendarDayData> build() {
    builds++;
    return [
      CalendarDayData(
          date: today,
          dayName: 'M',
          status: CalendarDayStatus.rest,
          isToday: true),
    ];
  }
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
  });

  tearDown(() async {
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  /// A man of 80 kg with a desk job: 80 x 40 = 3200 ml.
  Map<String, dynamic> profile({bool complete = false}) {
    final p = <String, dynamic>{
      'current_weight_kg': 80.0,
      'lifestyle_activity': 'desk_job',
      'days_per_week': 3,
    };
    if (!complete) return p;
    p.addAll({
      'height_cm': 178.0,
      'date_of_birth': '1995-06-15',
      'gender': 'male',
      'primary_goal': 'lose_fat',
      'pace_preference': 'balanced',
      'target_weight_kg': 70.0,
    });
    p.addAll(recomputeDerivedTargets(p, now: DateTime.now())!);
    return p;
  }

  Future<void> store(Map<String, dynamic> p) =>
      HiveService.instance.userBox.put('profile', p);

  group('the water target', () {
    ProviderContainer container({List<dynamic> extra = const []}) {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
        ...extra.cast(),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    /// What a mounted screen shows.
    int Function() shown(ProviderContainer c) {
      final sub = c.listen(waterTargetProvider, (_, _) {});
      return sub.read;
    }

    test('a weigh-in moves it at once (no target of the diet moves)', () async {
      await store(profile());
      final c = container();
      final target = shown(c);
      final profileShown = c.listen(userProfileProvider, (_, _) {});
      expect(target(), 3200);
      expect(profileShown.read()['current_weight_kg'], 80.0);
      final r = await c.read(weightLogNotifierProvider.notifier).logWeight(90);
      expect((r.wrote, r.targetsMoved), (true, false));
      expect(target(), 3600, reason: '90 kg x 40');
      expect(profileShown.read()['current_weight_kg'], 90.0);
    });

    test('a weigh-in that also recomputes the diet targets moves it',
        () async {
      await store(profile(complete: true));
      final c = container();
      final target = shown(c);
      expect(target(), 3200);
      await c.read(weightLogNotifierProvider.notifier).logWeight(90);
      expect(target(), 3600);
    });

    test('the gender and the job, saved in the profile, move it', () async {
      await store(profile());
      final c = container();
      final target = shown(c);
      final notifier = c.read(userProfileProvider.notifier);
      await notifier.updateProfile({'lifestyle_activity': 'very_active_job'});
      expect(target(), 4000);
      await notifier.updateProfile({'gender': 'female'});
      expect(target(), 3600, reason: '80 x 35 + 800');
      await notifier.updateProfile({'days_per_week': 6});
      expect(target(), 3600, reason: 'the days of the plan count, not this');
    });

    test('a finished restore moves it, though the profile provider stays as it '
        'was', () async {
      await store(profile());
      final tick = _newTick();
      final c = container(extra: [
        restoreCompletedTickProvider.overrideWith((ref) => ref.watch(tick)),
      ]);
      final target = shown(c);
      expect(target(), 3200);
      await store({...profile(), 'current_weight_kg': 70.0});
      expect(target(), 3200, reason: 'a write behind the providers');
      c.read(tick.notifier).bump();
      expect(target(), 2800);
    });

    test("the user's own target stays through all of it", () async {
      await store(profile());
      await WaterTargetService.instance.setUserOverride(3000);
      final c = container();
      final target = shown(c);
      await c.read(weightLogNotifierProvider.notifier).logWeight(90);
      expect(target(), 3000);
    });
  });

  group("the plan's day", () {
    String key(int back) => dayKeyOf(
        parseDayKey(istTodayStr())!.subtract(Duration(days: back)));
    Future<void> row(int back, String type, String status) =>
        HiveService.instance.workoutBox.put('schedule_${key(back)}',
            {'date': key(back), 'type': type, 'status': status});

    ProviderContainer container() {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    tearDown(() {
      resetTestClock();
      ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    });

    test('500 ml more on a day the strip draws as a training day', () async {
      await store(profile());
      final c = container();
      final shown = c.listen(waterTodayProvider, (_, _) {}).read;
      expect(shown(), (ml: 3200, training: null, stepsMl: 0), reason: 'no plan');
      for (final (type, status, want) in const [
        ('workout', 'planned', (ml: 3700, training: true, stepsMl: 0)),
        ('workout', 'completed', (ml: 3700, training: true, stepsMl: 0)),
        ('rest', 'rest', (ml: 3200, training: false, stepsMl: 0)),
        ('workout', 'rest', (ml: 3200, training: false, stepsMl: 0)),
        ('rest', 'completed', (ml: 3700, training: true, stepsMl: 0)),
        ('workout', 'moved', (ml: 3200, training: null, stepsMl: 0)),
        ('workout', 'dropped', (ml: 3200, training: null, stepsMl: 0)),
      ]) {
        await row(0, type, status);
        c.invalidate(calendarWeekProvider); // what every workout write does
        expect(shown(), want, reason: '$type $status');
      }
    });

    test('many steps: the target moves at a border, not with every step', () async {
      await store({...profile(), 'lifestyle_activity': 'desk_job'});
      final c = container();
      var builds = 0;
      final shown = c.listen(waterTodayProvider, (_, _) => builds++).read;
      expect(shown(), (ml: 3200, training: null, stepsMl: 0));
      Future<void> walk(int steps) async {
        await HiveService.instance.healthBox.put('step_${key(0)}',
            {'type': 'step_log', 'date': key(0), 'steps': steps});
        c.invalidate(todayStepsProvider);
        c.read(todayStepsProvider);
        await Future<void>.delayed(Duration.zero);
      }

      await walk(9999);
      expect((shown().ml, builds), (3200, 0));
      await walk(10000);
      expect((shown().ml, builds), (3500, 1));
      await walk(14000);
      expect((shown().ml, builds), (3500, 1));
      await walk(15000);
      expect((shown().ml, builds), (3700, 2));
      // On your feet all day: those steps are in the number already.
      await c
          .read(userProfileProvider.notifier)
          .updateProfile({'lifestyle_activity': 'lightly_active'});
      expect(shown().ml, 3800);
      await WaterTargetService.instance.setUserOverride(3000);
      c.invalidate(waterNumbersProvider);
      expect((shown().ml, c.read(waterStepsProvider)), (3000, 0));
    });

    test('at the ceiling the steps add what is left, and that is said', () async {
      await store({
        ...profile(),
        'current_weight_kg': 95.0,
        'gender': 'male',
        'lifestyle_activity': 'very_active_job',
      });
      await row(0, 'workout', 'planned');
      await HiveService.instance.healthBox.put('step_${key(0)}',
          {'type': 'step_log', 'date': key(0), 'steps': 26000});
      expect(container().read(waterTodayProvider),
          (ml: 5000, training: true, stepsMl: 100));
    });

    test('signed out the steps add nothing', () {
      final c = ProviderContainer(
          overrides: [authUserIdTokenProvider.overrideWithValue('<anon>')]);
      addTearDown(c.dispose);
      expect(c.read(waterStepsProvider), 0);
      expect(c.read(waterTargetProvider), 2500);
    });

    test('midnight: the next day by its own row', () async {
      await store(profile());
      // 23:50 and 00:10 IST.
      setTestClock(() => DateTime.utc(2026, 12, 21, 18, 20));
      await HiveService.instance.workoutBox.putAll({
        'schedule_2026-12-21': {'type': 'workout', 'status': 'planned'},
        'schedule_2026-12-22': {'type': 'rest', 'status': 'rest'},
      });
      final c = container();
      final shown = c.listen(waterTargetProvider, (_, _) {}).read;
      expect(shown(), 3700);
      setTestClock(() => DateTime.utc(2026, 12, 21, 18, 40));
      c.invalidate(calendarWeekProvider);
      expect(shown(), 3200);
    });

    test('the own target counts every day, whoever the user is', () async {
      await store({...profile(), 'gender': 'female'});
      await WaterTargetService.instance.setUserOverride(2000);
      await row(0, 'workout', 'planned');
      final c = container();
      final shown = c.listen(waterTodayProvider, (_, _) {}).read;
      expect(shown(), (ml: 2000, training: null, stepsMl: 0));
      await c
          .read(userProfileProvider.notifier)
          .updateProfile({'gender': 'male'});
      expect(shown(), (ml: 2000, training: null, stepsMl: 0),
          reason: 'under what a man can set, and still their own');
      await WaterTargetService.instance.setUserOverride(null);
      c.invalidate(waterNumbersProvider);
      expect(shown(), (ml: 3700, training: true, stepsMl: 0));
    });

    test('Nutrition History judges each day by its own target', () async {
      await store(profile());
      // Rest, trained, missed, no row: 3300 ml drunk on each.
      await row(1, 'rest', 'rest');
      await row(2, 'workout', 'completed');
      await row(3, 'workout', 'planned');
      for (var back = 1; back <= 4; back++) {
        await HiveService.instance.healthBox.put('water_ml_${key(back)}', 3300);
        await HiveService.instance.nutritionBox.put('nlog_$back', {
          'type': 'food_log',
          'date': key(back),
          'meal_type': 'lunch',
          'total_calories': 600,
        });
      }
      final c = container();
      final days = c.listen(nutritionHistoryProvider, (_, _) {}).read;
      List<int> targets() => [
            for (final j in days().days) j.waterTargetMl,
          ];
      expect(targets(), [3200, 3700, 3700, 3200, 3200]);
      final stats =
          hitStats(days().days, HitKind.water, days().todayKey);
      expect((stats.counted, stats.hits, stats.bestRun, stats.currentRun),
          (4, 2, 1, 1));
      // The own target, set to the very number today shows.
      await WaterTargetService.instance.setUserOverride(3200);
      c.invalidate(waterNumbersProvider);
      expect(targets(), everyElement(3200));
      await WaterTargetService.instance.setUserOverride(null);
      c.invalidate(waterNumbersProvider);
      expect(targets(), [3200, 3700, 3700, 3200, 3200]);
      // A past day that changes, and the profile.
      await row(1, 'workout', 'completed');
      c.invalidate(calendarWeekProvider);
      expect(targets(), [3200, 3700, 3700, 3700, 3200]);
      await c
          .read(userProfileProvider.notifier)
          .updateProfile({'lifestyle_activity': 'lightly_active'});
      expect(targets(), [3500, 4000, 4000, 4000, 3500]);
      // Today by its steps as they come. A past day by the rule without them: the
      // phone can tell more of them weeks later.
      await HiveService.instance.healthBox.put('step_${key(2)}',
          {'type': 'step_log', 'date': key(2), 'steps': 16000});
      await HiveService.instance.healthBox.put('step_${key(0)}',
          {'type': 'step_log', 'date': key(0), 'steps': 20000});
      // Read again: today's stays what the card has.
      c.invalidate(calendarWeekProvider);
      expect(targets(), [3500, 4000, 4000, 4000, 3500]);
      expect(c.read(waterTargetProvider), 3500);
      c.invalidate(todayStepsProvider);
      expect(targets(), [3500, 4000, 4000, 4000, 4000]);
      expect(c.read(waterTargetProvider), 4000);
      // A count that crosses no border reads nothing again.
      var builds = 0;
      c.listen(nutritionHistoryProvider, (_, _) => builds++);
      await HiveService.instance.healthBox.put('step_${key(0)}',
          {'type': 'step_log', 'date': key(0), 'steps': 20500});
      c.invalidate(todayStepsProvider);
      expect(targets(), [3500, 4000, 4000, 4000, 4000]);
      await c.pump();
      expect(builds, 0);
    });

    test('a row that cannot be read is no training day, reported once a build',
        () async {
      await store(profile());
      await HiveService.instance.nutritionBox.put('nlog_a', {
        'type': 'food_log',
        'date': key(3),
        'meal_type': 'lunch',
        'total_calories': 600,
      });
      for (var back = 0; back <= 3; back++) {
        await HiveService.instance.workoutBox
            .put('schedule_${key(back)}', 'not a row');
      }
      final reports = <String>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (error, stack, {required reason, extra}) => reports.add(reason);
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
        // The strip itself cannot read such a row either.
        calendarWeekProvider.overrideWith(() => _Week(DateTime(2026, 12, 21))),
      ]);
      addTearDown(c.dispose);
      expect(c.read(nutritionHistoryProvider).days.map((j) => j.waterTargetMl),
          [3200, 3200, 3200, 3200]);
      expect(reports.where((r) => r == 'water_target_plan_day'), hasLength(1));
    });
  });

  test('onboarding stores the number of the woman, the job and a rest day '
      '(c1f7a3)', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(onboardingProvider.notifier);
    for (final MapEntry(:key, :value) in {
      'full_name': 'A',
      'date_of_birth': '1995-06-15',
      'gender': 'female',
      'height_cm': 165,
      'current_weight_kg': 72,
      'target_weight_kg': 68,
      'primary_goal': 'lose_fat',
      'fitness_experience': 'beginner',
      'days_per_week': 5,
      'equipment_access': 'bodyweight',
      // The Plan screen's own mapping of its four pills.
      'lifestyle_activity': BmrCalculator.lifestyleFromActivityLevel('heavy'),
    }.entries) {
      n.setAnswer(key, value);
    }
    await n.completeOnboarding();
    final p = HiveService.instance.userBox.get('profile') as Map;
    expect(p['water_target_ml'], 3300, reason: '72 x 35 = 2520, and 800');
    expect(WaterTargetService.instance.numbers().restMl, 3300);
  });

  testWidgets('a weight told to the coach moves the target on screen',
      (tester) async {
    await tester.runAsync(() => store(profile()));
    late WidgetRef ref;
    await tester.pumpWidget(ProviderScope(
      overrides: [authUserIdTokenProvider.overrideWithValue(kTestUserId)],
      child: MaterialApp(home: Consumer(builder: (_, r, _) {
        ref = r;
        return Text('${r.watch(waterTargetProvider)} ml');
      })),
    ));
    expect(find.text('3200 ml'), findsOneWidget);
    final ok = await tester.runAsync(
        () => ConversationalLogHandler(ref).executeAction(PendingLogAction(
              id: 'w',
              type: LogActionType.weight,
              data: const {'weight_kg': 90},
              displayText: '90 kg',
            )));
    expect(ok, isTrue);
    await tester.pump();
    expect(find.text('3600 ml'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  group('the urine colour', () {
    final day = DateTime(2026, 12, 21);
    String key() => 'urine_color_${istDateStr(DateTime.now())}';
    Future<void> storeColour(int i) =>
        HiveService.instance.healthBox.put(key(), {'index': i});

    ({ProviderContainer c, _Week week, NotifierProvider<_Tick, int> tick, int Function() shown})
        open() {
      final week = _Week(day);
      final tick = _newTick();
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
        calendarWeekProvider.overrideWith(() => week),
        restoreCompletedTickProvider.overrideWith((ref) => ref.watch(tick)),
      ]);
      addTearDown(c.dispose);
      return (
        c: c,
        week: week,
        tick: tick,
        shown: c.listen(urineColorProvider, (_, _) {}).read,
      );
    }

    test('a new day starts without one', () async {
      await storeColour(3);
      final o = open();
      expect(o.shown(), 3);
      // The stored row carries its day in the key: on the new day there is none.
      await HiveService.instance.healthBox.delete(key());
      expect(o.shown(), 3, reason: 'nothing has asked again yet');
      o.week.today = day.add(const Duration(days: 1));
      o.c.invalidate(calendarWeekProvider);
      expect(o.shown(), -1);
    });

    test('a week that changed within the day leaves a tap alone', () async {
      final o = open();
      expect(o.shown(), -1);
      o.c.read(urineColorProvider.notifier).state = 4; // tapped, not stored yet
      final builds = o.week.builds;
      o.c.invalidate(calendarWeekProvider); // a workout was saved
      expect(o.shown(), 4);
      expect(o.week.builds, builds + 1, reason: 'the week was built again');
    });

    test('a finished restore brings it back', () async {
      final o = open();
      expect(o.shown(), -1);
      await storeColour(2);
      o.c.read(o.tick.notifier).bump();
      expect(o.shown(), 2);
    });
  });
}

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

NotifierProvider<_Tick, int> _newTick() =>
    NotifierProvider<_Tick, int>(_Tick.new);
