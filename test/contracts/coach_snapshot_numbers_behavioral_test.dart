// OI-538 Landing 3b (ruling (c): the coach and the app follow one rule): the
// coach's numbers are the numbers the screens show.
//
// Behavioural, on real Hive, with the test clock on Friday 2026-11-27 10:00
// IST (a day the real `DateTime.now()` is not, so a read on the wrong clock
// shows). Rows are written by the app's own writers where one exists
// (`upsertScheduled`, `logMeal`, `logWeight`, `logExercise`); a row only
// another path can write (a restored meal with a fractional total, a legacy
// weigh-in with no type, a PR with no resolvable day) is seeded in that path's
// shape and says so. Each case compares the snapshot with the app's own value
// (a provider, or the shared function the provider calls) AND with a literal
// the old snapshot code did not produce.
//
// Plan docs/plans/coach-parity-l3b.md; diagnose
// docs/diagnoses/2026-12-01-coach-snapshot-numbers-as-shown-c7d4e2.md
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

/// Friday 2026-11-27 10:00 IST.
final _clock = DateTime.utc(2026, 11, 27, 4, 30);

DateTime _day(int offset) => nowWall().add(Duration(days: offset));

Map<String, dynamic> _ctx() => AiSnapshotBuilder.instance.buildAiContext();

Future<void> _setPro(bool on) async {
  await MigratedKey.write('isPro', on);
  await MigratedKey.write('expiresAt',
      DateTime.now().add(const Duration(days: 30)).toIso8601String());
}

Future<void> _schedule(int offset, String status,
    {String type = 'workout', String name = 'Push Day'}) async {
  final date = _day(offset);
  final r = await WorkoutWriteService.instance.upsertScheduled(
    date: date,
    entry: {
      'date': formatDateKey(date),
      'week': 1,
      'phase': 1,
      'type': type,
      'status': status,
      'workout_name': name,
      'exercises': type == 'rest'
          ? <Map<String, dynamic>>[]
          : [
              {'exercise_name': 'Bench Press', 'sets': 3, 'reps': '8-12'},
            ],
    },
    source: WriteSource.schedSwap,
  );
  expect(r.success, isTrue, reason: 'seed schedule $offset');
}

Future<void> _meal(int offset, String slot, double kcal) async {
  final r = await NutritionWriteService.instance.logMeal(
    date: _day(offset),
    mealType: slot,
    items: [
      FoodItem(
        name: 'Food $slot $kcal',
        quantityG: 100,
        calories: kcal,
        protein: 10,
        carbs: 10,
        fat: 5,
        fiber: 2,
      ),
    ],
    source: NutritionWriteSource.manualSearch,
  );
  expect(r.success, isTrue, reason: r.errorMessage);
}

void main() {
  late Directory tempDir;
  late ProviderContainer c;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    setTestClockTo(_clock);
    DietStrategyFlags.debugEnabledOverride = null;
    PurchaseMode.debugOverrideForTests = null;
    c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
    ]);
  });

  tearDown(() async {
    c.dispose();
    resetTestClock();
    DietStrategyFlags.debugEnabledOverride = null;
    PurchaseMode.debugOverrideForTests = null;
    await tearDownHiveForTests(tempDir);
  });

  test('the test clock is not the real day (so N10 can fail)', () {
    expect(istDateStr(nowWall()), '2026-11-27');
    expect(istDateStr(DateTime.now()), isNot('2026-11-27'));
  });

  group('N1 current_streak_days', () {
    test("is Home's streak walk, never the stored copy", () async {
      await UserRepository.instance.updateProgress({
        'current_streak_days': 9,
        'current_streak_weeks': 2,
      });
      await _schedule(-3, 'completed');
      await _schedule(-2, 'completed');
      await _schedule(-1, 'completed');
      final ctx = _ctx();
      final home = c.read(streakProvider);
      expect(home, WorkoutRepository.instance.currentStreak());
      expect(home, greaterThan(0));
      expect(ctx['current_streak_days'], home);
      expect(ctx['current_streak_days'], isNot(9),
          reason: 'the stored copy is not what Home shows');
    });
  });

  group('N2 streak freezes', () {
    Future<void> check(Map<String, dynamic>? progress, bool pro,
        {required int shown, required int max}) async {
      await _setPro(pro);
      if (progress == null) {
        await HiveService.instance.userBox.delete('progress');
      } else {
        await HiveService.instance.userBox.put('progress', progress);
      }
      final cc = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(cc.dispose);
      final ctx = _ctx();
      expect(cc.read(streakFreezeProvider), shown, reason: 'Home badge');
      expect(cc.read(streakFreezeMaxProvider), max, reason: 'Home cap');
      expect(ctx['streak_freezes_available'], shown);
      expect(ctx['streak_freezes_max'], max);
    }

    test('a fresh install (nothing stored) shows 1', () =>
        check(null, false, shown: 1, max: 1));
    test('a restored 8 on PRO shows 3', () =>
        check({'streak_freezes_available': 8}, true, shown: 3, max: 3));
    test("a lapsed PRO's 3 shows 1", () =>
        check({'streak_freezes_available': 3}, false, shown: 1, max: 1));
    test('a negative stock shows 0', () =>
        check({'streak_freezes_available': -2}, false, shown: 0, max: 1));
    test('PRO with 2 shows 2 of 3', () =>
        check({'streak_freezes_available': 2}, true, shown: 2, max: 3));
  });

  group('N3 nutrition targets', () {
    Future<void> profile(Map<String, dynamic> fields) =>
        UserRepository.instance.updateProfileFields(fields);

    test('a fractional stored pack is sent rounded, as every screen shows it',
        () async {
      await profile({
        'daily_calories': 2412.6,
        'protein_grams': 150.4,
        'carb_grams': 270.5,
        'fat_grams': 80.49,
      });
      final ctx = _ctx();
      final home = c.read(nutritionSummaryProvider);
      expect(ctx['daily_targets'], {
        'calories': 2413,
        'protein': 150,
        'carbs': 271,
        'fat': 80,
      });
      expect(ctx['daily_targets'], {
        'calories': home.calorieTarget.round(),
        'protein': home.proteinTarget.round(),
        'carbs': home.carbTarget.round(),
        'fat': home.fatTarget.round(),
      });
      expect(ctx['daily_calorie_target'], 2413);
      expect(ctx['targets_are_default'], isFalse);
    });

    test('no pack but BMR inputs: the recompute the screens show', () async {
      await profile({
        'current_weight_kg': 80,
        'height_cm': 178,
        'gender': 'male',
        'date_of_birth': '1995-03-10',
        'primary_goal': 'lose_fat',
        'activity_level': 'moderate',
      });
      final ctx = _ctx();
      final t = resolveNutritionTargets(
          UserRepository.instance.getProfile(),
          strategyEnabled: DietStrategyFlags.enabled,
          pro: false);
      expect(t.isFallback, isFalse);
      expect(ctx['daily_calorie_target'], t.calories.round());
      expect(ctx['daily_calorie_target'], isNot(0),
          reason: 'the old snapshot sent 0 with no stored daily_calories');
      expect((ctx['daily_targets'] as Map)['protein'], t.protein.round());
      expect(ctx['targets_are_default'], isFalse);
    });

    test('nothing to compute from: NO target (explicit null) and the flag',
        () async {
      await profile({'full_name': 'T', 'tdee': 2400});
      final ctx = _ctx();
      expect(c.read(nutritionSummaryProvider).calorieTarget,
          kFallbackNutritionTargets.calories,
          reason: 'the screen shows its placeholder');
      expect(ctx.containsKey('daily_targets'), isTrue);
      expect(ctx['daily_targets'], isNull);
      expect(ctx.containsKey('daily_calorie_target'), isTrue);
      expect(ctx['daily_calorie_target'], isNull);
      expect(ctx['targets_are_default'], isTrue);
      // The JSON the push sends keeps the explicit nulls.
      final wire = jsonDecode(jsonEncode(ctx)) as Map;
      expect(wire.containsKey('daily_targets'), isTrue);
      expect(wire['targets_are_default'], isTrue);
    });

    test('a partial pack with no inputs is the fallback too', () async {
      await profile({'daily_calories': 2200, 'protein_grams': 140});
      final ctx = _ctx();
      expect(ctx['daily_targets'], isNull);
      expect(ctx['daily_calorie_target'], isNull);
      expect(ctx['targets_are_default'], isTrue);
      expect((ctx['profile'] as Map)['diet_strategy'],
          DietStrategyFlags.enabled ? 'balanced' : null);
    });

    test('keto + PRO, flag on: the strategy targets Home shows', () async {
      DietStrategyFlags.debugEnabledOverride = true;
      await _setPro(true);
      await profile({
        'daily_calories': 2400,
        'protein_grams': 150,
        'carb_grams': 270,
        'fat_grams': 80,
        'diet_strategy': 'keto',
      });
      final ctx = _ctx();
      final home = c.read(nutritionSummaryProvider);
      final dt = ctx['daily_targets'] as Map;
      expect(dt['carbs'], home.carbTarget.round());
      expect(dt['fat'], home.fatTarget.round());
      expect(dt['carbs'], isNot(270), reason: 'keto changes the carbs');
      expect((ctx['profile'] as Map)['diet_strategy'], 'keto');
    });

    test('keto + FREE, flag on: Balanced, as Home', () async {
      DietStrategyFlags.debugEnabledOverride = true;
      await _setPro(false);
      await profile({
        'daily_calories': 2400,
        'protein_grams': 150,
        'carb_grams': 270,
        'fat_grams': 80,
        'diet_strategy': 'keto',
      });
      final ctx = _ctx();
      expect((ctx['daily_targets'] as Map)['carbs'], 270);
      expect((ctx['profile'] as Map)['diet_strategy'], 'balanced');
    });

    test('the flag off: no strategy keys, the Balanced pack', () async {
      DietStrategyFlags.debugEnabledOverride = false;
      await _setPro(true);
      await profile({
        'daily_calories': 2400,
        'protein_grams': 150,
        'carb_grams': 270,
        'fat_grams': 80,
        'diet_strategy': 'keto',
      });
      final ctx = _ctx();
      expect((ctx['daily_targets'] as Map)['carbs'], 270);
      expect((ctx['profile'] as Map).containsKey('diet_strategy'), isFalse);
    });

    test("the server merge: a placeholder push replaces a real one's targets, "
        'and the reverse', () async {
      // A Dart mirror of `mergeSnapshotJson` (`{...existing, ...incoming}`,
      // supabase/functions/_shared/snapshot_merge.ts; its Deno test covers
      // the literal shapes).
      Map<String, dynamic> merge(Map existing, Map incoming) =>
          {...existing, ...incoming}.cast<String, dynamic>();
      Map wire(Map<String, dynamic> m) => jsonDecode(jsonEncode(m)) as Map;

      await profile({
        'daily_calories': 2400,
        'protein_grams': 150,
        'carb_grams': 270,
        'fat_grams': 80,
      });
      final real = wire(_ctx());
      await HiveService.instance.userBox.put('profile', {'full_name': 'T'});
      final placeholder = wire(_ctx());

      final a = merge(real, placeholder);
      expect(a['daily_targets'], isNull);
      expect(a['daily_calorie_target'], isNull);
      expect(a['targets_are_default'], isTrue);

      final b = merge(placeholder, real);
      expect((b['daily_targets'] as Map)['calories'], 2400);
      expect(b['daily_calorie_target'], 2400);
      expect(b['targets_are_default'], isFalse);
    });
  });

  group('N4 nutrition totals', () {
    /// A meal row as the restore writes it (`sync_nutrition.dart`, the cloud
    /// columns copied as they are): the only path that stores a fractional
    /// total (`logMeal` stores whole numbers).
    Future<void> restored(String key, Map<String, dynamic> extra,
            {double kcal = 100.6}) =>
        HiveService.instance.nutritionBox.put(key, {
          'id': key,
          'log_key': key,
          'date': istDateStr(nowWall()),
          'total_calories': kcal,
          'total_protein': 10.6,
          'total_carbs': 12.4,
          'total_fat': 3.5,
          'total_fiber': 1.6,
          'items': [
            {'name': 'Restored dal', 'calories': kcal},
          ],
          ...extra,
        });

    test('today, the 7-day trend and the meal list agree, rounded once',
        () async {
      // 100.6 + 100.2 = 200.8: rounded once 201; truncated (per row, as the
      // old trend did, or the sum) 200; each meal rounded 101 and 100.
      await restored('nlog_r1', {'meal_type': 'lunch'});
      await restored('nlog_r2', {'meal_type': 'lunch'}, kcal: 100.2);
      final ctx = _ctx();
      final totals = NutritionReadService.instance.totalMacrosForDate(nowWall());
      final today = ctx['today_nutrition'] as Map;
      expect(today['calories_logged'], totals['calories']!.round());
      expect(today['calories_logged'], 201);
      final trend = (ctx['nutrition_trend_7d'] as List).cast<Map>();
      expect(trend.first['date'], '2026-11-27');
      expect(trend.first['calories'], 201,
          reason: 'was 200: the old trend summed per-row toInt()');
      final lunch = (ctx['meals_today'] as List)
          .cast<Map>()
          .firstWhere((m) => m['slot'] == 'lunch');
      expect((lunch['items'] as List).map((i) => (i as Map)['kcal']),
          [101, 100],
          reason: 'the card rounds each meal (was toInt: 100, 100)');
    });

    test('a saved meal is not eaten food (synthetic dated row)', () async {
      // A real saved-meal row carries no date (nutrition_write_service.dart
      // saveMeal), so this skip is latent; the row is dated here to pin it.
      await _meal(0, 'breakfast', 300);
      await HiveService.instance.nutritionBox.put('saved_x', {
        'date': istDateStr(nowWall()),
        'is_saved_meal': true,
        'meal_type': 'breakfast',
        'total_calories': 900,
        'items': [
          {'name': 'Template', 'calories': 900},
        ],
      });
      final ctx = _ctx();
      expect((ctx['today_nutrition'] as Map)['calories_logged'], 300);
      final meals = (ctx['meals_today'] as List).cast<Map>();
      expect(meals.single['items'], hasLength(1));
      expect(((ctx['nutrition_trend_7d'] as List).first as Map)['calories'], 300);
    });

    test('a meal with no type is listed under snacks, as the card shows it',
        () async {
      await restored('nlog_r3', {});
      final meals = (_ctx()['meals_today'] as List).cast<Map>();
      expect(meals.single['slot'], 'snacks',
          reason: 'the old list dropped a row with no meal_type');
    });

    test('yesterday is the screens\' sum for yesterday on the wall clock',
        () async {
      await _meal(-1, 'dinner', 640);
      await _meal(0, 'dinner', 100);
      final ctx = _ctx();
      expect(ctx['yesterday_calories'], 640);
      expect(
          ctx['yesterday_calories'],
          NutritionReadService.instance
              .totalMacrosForDate(_day(-1))['calories']!
              .round());
    });

    test('B-pass: the meal groups are the Nutrition tab\'s groups (one slot '
        'rule; mid_morning and an unknown type are snacks)', () async {
      // logMeal refuses a non-canonical type; a restore copies the cloud
      // row's type as it is, so these rows come in that way.
      await restored('nlog_lunch_cased', {'meal_type': 'Lunch'});
      await restored('nlog_mid_morning', {'meal_type': 'mid_morning'});
      await restored('nlog_brunch', {'meal_type': 'brunch'});
      final snapshot = <String, int>{};
      for (final m in (_ctx()['meals_today'] as List).cast<Map>()) {
        snapshot[m['slot'] as String] = (m['items'] as List).length;
      }
      // The tab shows the selected day (real now by default); the test clock
      // is another day, so select it as the date pager would.
      c.read(selectedDateProvider.notifier).select(nowWall());
      final screen = <String, int>{
        for (final e in c.read(dailyNutritionProvider).meals.entries)
          if (e.value.isNotEmpty) e.key: e.value.length,
      };
      expect(snapshot, {'lunch': 1, 'snacks': 2});
      expect(screen, {'lunch': 1, 'snacks': 2});
    });

    test("the fiber target is the Nutrition tab's rule", () async {
      await UserRepository.instance.updateProfileFields({'fiber_grams': 35});
      expect((_ctx()['today_nutrition'] as Map)['fiber_target_g'], 35,
          reason: 'was a fixed 30');
      expect(fiberTargetOf(UserRepository.instance.getProfile()), 35);
    });
  });

  group('N5 personal_records', () {
    Future<void> lift(int offset, String name, double kg, int reps) async {
      final r = await WorkoutWriteService.instance.logExercise(
        date: _day(offset),
        exerciseName: name,
        sets: [ExerciseSet(weightKg: kg, reps: reps)],
        source: WriteSource.manual,
      );
      expect(r.success, isTrue, reason: r.errorMessage);
    }

    test("is Home's PR list, up to 8, newest first, with the card's text",
        () async {
      const names = [
        'Bench Press', 'Squat', 'Deadlift', 'Overhead Press', 'Barbell Row',
        'Pull Up', 'Dip', 'Lunge', 'Leg Press',
      ];
      for (var i = 0; i < names.length; i++) {
        await lift(-(i + 1), names[i], 40.0 + i * 5, 8);
      }
      final ctx = _ctx();
      final prs = ctx['personal_records'];
      expect(prs, isA<List>(), reason: 'was a Map of top-5 weights');
      final list = (prs as List).cast<Map>();
      expect(list, hasLength(8));
      final app = c.read(allExercisePRsProvider).take(8).toList();
      expect(list.map((p) => p['exercise']), app.map((p) => p.exerciseName));
      expect(list.map((p) => p['value']), app.map((p) => p.formattedValue));
      expect(list.first['exercise'], 'Bench Press', reason: 'newest day');
      expect(list.first['date'], '2026-11-26');
      expect(() => jsonEncode(ctx), returnsNormally);
    });

    test('B-pass: a PR date is YYYY-MM-DD in a single-digit month and day',
        () async {
      // The test clock is 2026-11-27: 330 days earlier is 2026-01-01.
      await lift(-330, 'Squat', 100, 5);
      final squat = (_ctx()['personal_records'] as List)
          .cast<Map>()
          .firstWhere((p) => p['exercise'] == 'Squat');
      expect(squat['date'], '2026-01-01');
    });

    test('a PR with no resolvable day carries no date', () async {
      await lift(-1, 'Squat', 100, 5);
      // A row whose day cannot be resolved (an old shape with no date and an
      // unreadable key): the reader dates it DateTime(2020).
      final box = HiveService.instance.workoutBox;
      final key = box.keys.firstWhere((k) => k.toString().startsWith('exlog_'));
      final row = Map<String, dynamic>.from(box.get(key) as Map)
        ..remove('date')
        ..remove('created_at')
        ..['exercise_name'] = 'Farmer Carry';
      await box.put('exlog_legacy_farmer', row);
      final list = (_ctx()['personal_records'] as List).cast<Map>();
      final farmer = list.firstWhere((p) => p['exercise'] == 'Farmer Carry');
      expect(farmer.containsKey('date'), isFalse);
      final squat = list.firstWhere((p) => p['exercise'] == 'Squat');
      expect(squat['date'], '2026-11-26');
    });
  });

  group('N6 this_week_workouts', () {
    Map tw() => _ctx()['this_week_workouts'] as Map;

    test("the counts are Home's strip, day by day", () async {
      // Friday 27: Mon 23 .. Sun 29.
      await _schedule(-4, 'completed'); // Mon done
      await _schedule(-3, 'planned'); // Tue missed
      await _schedule(-2, 'rest', type: 'rest', name: 'Rest Day'); // Wed rest
      await _schedule(-1, 'rest'); // Thu rest hybrid (workout type, status rest)
      await _schedule(0, 'planned'); // Fri today planned
      await _schedule(1, 'planned'); // Sat planned
      final strip = c.read(calendarWeekProvider);
      final t = tw();
      expect(t['completed_this_week'],
          strip.where((d) => d.status == CalendarDayStatus.completed).length);
      expect(t['planned_this_week'],
          strip.where((d) => isStripTrainingDay(d.status)).length);
      expect(t['completed_this_week'], 1,
          reason: 'was 0: the old count read wlog_ rows');
      expect(t['planned_this_week'], 4,
          reason: 'Mon, Tue, Fri, Sat; was 5 (the rest hybrid counted)');
      expect(t['completed_today'], isFalse);
    });

    test('today done is completed_today, as the strip draws it', () async {
      await _schedule(0, 'completed');
      expect(tw()['completed_today'], isTrue,
          reason: 'was false: no wlog_ row');
    });

    test('an empty week is 0, never an invented 4', () async {
      expect(tw()['planned_this_week'], 0);
      expect(tw()['completed_this_week'], 0);
    });
  });

  group('N7 what this build sells', () {
    Map sub(PurchaseMode mode) {
      PurchaseMode.debugOverrideForTests = mode;
      return _ctx()['subscription'] as Map;
    }

    test('razorpay: the mode and the list prices', () {
      final s = sub(PurchaseMode.razorpay);
      expect(s['purchase_mode'], 'razorpay');
      expect(s['list_price_inr'], {
        'monthly': AppConstants.monthlyPriceInr,
        'yearly': AppConstants.yearlyPriceInr,
      });
    });

    test('none: the mode, no price', () {
      final s = sub(PurchaseMode.none);
      expect(s['purchase_mode'], 'none');
      expect(s.containsKey('list_price_inr'), isFalse);
    });

    test('play_billing: the mode, no Razorpay price', () {
      final s = sub(PurchaseMode.playBilling);
      expect(s['purchase_mode'], 'play_billing');
      expect(s.containsKey('list_price_inr'), isFalse);
    });
  });

  group('N8 today_steps', () {
    test('the legacy keys alone are not steps, as on Home', () async {
      final hb = HiveService.instance.healthBox;
      await hb.put('steps_today', 5000);
      await hb.put('steps_date', istDateStr(nowWall()));
      expect(_ctx()['today_steps'], isNull,
          reason: 'the sync is off and Home says CONNECT: no "0 steps" (OI-776)');
      expect(c.read(todayStepsProvider), 0);
      // B-pass: the Profile tile reads the same rule ("no data", not 5000).
      await HiveService.instance.configBox.put('health_sync_enabled', true);
      expect(c.read(biometricProvider).isSyncEnabled, isTrue);
      expect(c.read(biometricProvider).stepsToday, isNull, reason: 'was 5000');
      expect(_ctx()['today_steps'], 0, reason: 'on: a day without a step');
    });

    test("today's step_log row, as on Home", () async {
      await HiveService.instance.healthBox.put('step_2026-11-27', {
        'type': 'step_log',
        'date': '2026-11-27',
        'steps': 7421,
      });
      expect(_ctx()['today_steps'], 7421);
      expect(c.read(todayStepsProvider), 7421);
      // B-pass: the Profile tile, on the app's clock (the test day is not the
      // real day, so a DateTime.now() read finds no row).
      await HiveService.instance.configBox.put('health_sync_enabled', true);
      expect(c.read(biometricProvider).stepsToday, 7421);
    });
  });

  group('N9 latest_weight', () {
    test("the last two points of Home's weigh-in list", () async {
      for (final (offset, kg) in [(-9, 82.0), (-5, 81.2), (-2, 80.4)]) {
        final r = await HealthWriteService.instance.logWeight(
            date: _day(offset), weightKg: kg, source: WriteSource.manual);
        expect(r.success, isTrue);
      }
      // A legacy weigh-in with no type (counted by Home's filter, skipped by
      // the old snapshot read), on a later day.
      await HiveService.instance.healthBox.put('legacy_w', {
        'date': '2026-11-26',
        'weight_kg': 80.1,
      });
      final lw = _ctx()['latest_weight'] as Map;
      final chart = c.read(weightHistoryProvider);
      expect(lw['current_kg'], chart.last.weight);
      expect(lw['current_kg'], 80.1, reason: 'was 80.4');
      expect(lw['previous_kg'], chart[chart.length - 2].weight);
      expect(lw['previous_kg'], 80.4);
      expect(lw['date'], '2026-11-26');
    });

    test('a same-day pair: the row written later is the latest', () async {
      final hb = HiveService.instance.healthBox;
      // The key order is the reverse of the write order.
      await hb.put('a_weight', {
        'type': 'weight_log',
        'date': '2026-11-26',
        'weight_kg': 79.0,
        'updated_at_ms': 2000,
      });
      await hb.put('z_weight', {
        'type': 'weight_log',
        'date': '2026-11-26',
        'weight_kg': 78.0,
        'updated_at_ms': 1000,
      });
      final lw = _ctx()['latest_weight'] as Map;
      expect(lw['current_kg'], 79.0);
      expect(lw['previous_kg'], 78.0);
      expect(c.read(weightHistoryProvider).last.weight, 79.0);
    });
  });

  group('N10 the wall clock', () {
    test("today's and yesterday's workout follow the test clock", () async {
      await _schedule(0, 'planned', name: 'Push Day');
      await _schedule(-1, 'completed', name: 'Pull Day');
      final ctx = _ctx();
      // The old read used the real DateTime.now(), a day with no row: null.
      expect((ctx['today_workout'] as Map?)?['name'], 'Push Day');
      expect((ctx['today_workout'] as Map?)?['status'], 'planned');
      expect((ctx['yesterday_workout'] as Map?)?['name'], 'Pull Day');
      expect((ctx['yesterday_workout'] as Map?)?['status'], 'completed');
    });
  });

  test('B-pass: an over-budget snapshot keeps targets_are_default (the server '
      'merges key by key, so a dropped flag would leave an older value)',
      () async {
    final ctx = _ctx();
    expect(ctx['targets_are_default'], isA<bool>());
    final big = <String, dynamic>{
      ...ctx,
      for (var n = 0; n < 60; n++) 'pad_$n': 'p' * 200,
    };
    final trimmed = AiSnapshotBuilder.trimSnapshotToBudget(big);
    expect(trimmed['targets_are_default'], ctx['targets_are_default']);
    expect(jsonEncode(trimmed).length, lessThanOrEqualTo(8500));
    // The outcome above holds even without the keep entry: the trim stops
    // once the biggest field is under 60 chars, so a bool is never cut
    // (mutant F19 is equivalent). The entry guards a change to that floor;
    // pinned here as presence.
    expect(AiSnapshotBuilder.trimKeepKeys, contains('targets_are_default'));
  });

  test('PRO is read once per build (source pin)', () {
    final src = File('lib/features/ai_coach/services/ai_snapshot_builder.dart')
        .readAsStringSync()
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    expect('.isPro()'.allMatches(src).length, 1);
    expect(src.contains('proStateSnapshot'), isFalse);
  });
}
