// The chosen day of TODAY'S MEALS and what it reads
// (docs/plans/meal-history-by-day.md, task 3), on real Hive.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/meals_by_day_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';

import '../../nutrition_write_service/helpers/nws_test_setup.dart';

class _Token extends Notifier<String> {
  @override
  String build() => 'user-a';
  void set(String v) => state = v;
}

final _token = NotifierProvider<_Token, String>(_Token.new);

Future<void> _log(String day, num kcal, {String key = 'a'}) =>
    HiveService.instance.nutritionBox.put('nlog_${day}_lunch_$key', {
      'id': 'nlog_${day}_lunch_$key',
      'date': day,
      'meal_type': 'lunch',
      'total_calories': kcal,
      'total_protein': 20,
      'items': [
        {'name': 'Dal', 'quantity_g': 100, 'calories': kcal, 'protein': 20},
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer c;

  setUp(() async {
    await nwsTestSetup();
    setTestClockTo(DateTime.utc(2026, 12, 24, 6));
    await _log('2026-12-20', 1800);
    await _log('2026-12-22', 1500);
    await _log('2026-12-24', 400);
    c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(_token)),
    ]);
    c.listen(mealsViewDayProvider, (_, _) {});
    c.listen(mealDaysProvider, (_, _) {});
  });
  tearDown(() async {
    c.dispose();
    resetTestClock();
    await nwsTestTeardown();
  });

  MealsViewDayNotifier view() => c.read(mealsViewDayProvider.notifier);
  String? shown() => c.read(mealsViewDayProvider);

  test('it starts on today; one step at a time back, days without a meal '
      'included, and it stops at the first day', () {
    expect(shown(), isNull);
    final seen = <String?>[];
    for (var i = 0; i < 6; i++) {
      view().step(-1);
      seen.add(shown());
    }
    expect(seen, [
      '2026-12-23', '2026-12-22', '2026-12-21', '2026-12-20',
      '2026-12-20', '2026-12-20',
    ]);
  });

  test('forward ends on today, never after it', () {
    view().show('2026-12-23');
    view().step(1);
    expect(shown(), isNull);
    view().step(1);
    expect(shown(), isNull);
  });

  test('show: a day before the first is the first, today and later are today, '
      'an unreadable key changes nothing', () {
    view().show('2026-12-01');
    expect(shown(), '2026-12-20');
    view().show('23 December');
    expect(shown(), '2026-12-20');
    view().show('2026-12-24');
    expect(shown(), isNull);
    view().show('2026-12-22');
    view().show('2027-01-05');
    expect(shown(), isNull);
  });

  test('with no meal on an earlier day there is nowhere to go', () async {
    await HiveService.instance.nutritionBox.clear();
    c.invalidate(dailyNutritionProvider);
    view().step(-1);
    expect(shown(), isNull);
  });

  test('the past day follows a write to it', () async {
    c.listen(pastDayProvider('2026-12-22'), (_, _) {});
    expect(c.read(pastDayProvider('2026-12-22')).kcal, 1500);
    await _log('2026-12-22', 300, key: 'b');
    c.invalidate(dailyNutritionProvider); // what every nutrition write does
    expect(c.read(pastDayProvider('2026-12-22')).kcal, 1800);
    expect(c.read(mealDaysProvider).logged,
        {'2026-12-20', '2026-12-22', '2026-12-24'});
  });

  test('the target is the one recorded for that day', () async {
    await HiveService.instance.userBox.put('target_history', [
      {
        'from': '2026-12-01', 'calories': 2000, 'protein': 140, 'carbs': 200,
        'fat': 60, 'strategy': 'balanced', 'at_ms': 1,
      },
      {
        'from': '2026-12-23', 'calories': 2300, 'protein': 150, 'carbs': 200,
        'fat': 60, 'strategy': 'balanced', 'at_ms': 2,
      },
    ]);
    final d = c.read(pastDayProvider('2026-12-22'));
    expect((d.targetKcal, d.targetProtein), (2000, 140));
  });

  test('a restore, and a changed target, reach a day that is open', () async {
    c.listen(pastDayProvider('2026-12-22'), (_, _) {});
    expect(c.read(pastDayProvider('2026-12-22')).kcal, 1500);
    await _log('2026-12-19', 900);
    await _log('2026-12-22', 300, key: 'b');
    SyncService.instance.restoreCompletedTick.value++;
    expect(c.read(pastDayProvider('2026-12-22')).kcal, 1800);
    expect(c.read(mealDaysProvider).firstDay, '2026-12-19');

    expect(c.read(pastDayProvider('2026-12-22')).targetKcal, isNull);
    await HiveService.instance.userBox.put('target_history', [
      {
        'from': '2026-12-01', 'calories': 2000, 'protein': 140, 'carbs': 200,
        'fat': 60, 'strategy': 'balanced', 'at_ms': 1,
      },
    ]);
    c.invalidate(macroTargetsProvider);
    expect(c.read(pastDayProvider('2026-12-22')).targetKcal, 2000);
  });

  test('the calendar goes back years, not one', () async {
    await _log('2024-03-05', 700);
    c.invalidate(dailyNutritionProvider);
    expect(c.read(mealDaysProvider).firstDay, '2024-03-05');
  });

  test('signed out, or another account: back to today, nothing is read',
      () async {
    c.listen(pastDayProvider('2026-12-22'), (_, _) {});
    view().show('2026-12-22');
    c.read(_token.notifier).set('<anon>');
    expect(shown(), isNull);
    expect(c.read(mealDaysProvider).firstDay, isNull);
    expect(c.read(mealDaysProvider).logged, isEmpty);
    expect(c.read(pastDayProvider('2026-12-22')).isEmpty, isTrue);

    c.read(_token.notifier).set('user-a');
    view().show('2026-12-22');
    c.read(_token.notifier).set('user-b');
    expect(shown(), isNull);
  });

  test('the weekly chart below follows LOG AGAIN and its UNDO, which the '
      "writer's own refresh does not reach", () async {
    SyncService.pausedForSimulation = true;
    addTearDown(() => SyncService.pausedForSimulation = false);
    NutritionWriteService.undoNow = nowWall;
    addTearDown(() => NutritionWriteService.undoNow = DateTime.now);
    var builds = 0;
    c.listen(weeklyNutritionProvider, (_, _) => builds++);
    final relogger = c.read(mealReloggerProvider);

    final failed = await relogger.relog(logKeys: ['nlog_gone']);
    await c.pump();
    expect(failed.result.success, isFalse);
    expect(builds, 0);

    final done = await relogger.relog(logKeys: ['nlog_2026-12-22_lunch_a']);
    await c.pump();
    expect(done.result.success, isTrue);
    expect(builds, 1);

    expect(await relogger.undo(done.receipt!), 1);
    await c.pump();
    expect(builds, 2);
    expect(await relogger.undo(done.receipt!), 0);
    await c.pump();
    expect(builds, 2);
  });
}
