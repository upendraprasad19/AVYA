// Diagnose 5d1e7c (2026-12-25): the Nutrition tab reads "today" through ONE
// clock. The days before today asked the seam (`istTodayStr`), the ring asked
// `DateTime.now()`: a test that pinned the clock to the day it was written
// (meals_by_day_on_screen_test.dart) went red at the next IST midnight, on
// main, with no change to the code.
//
// The clock here stands years ahead at an hour where the IST day is already
// the next one (20:00 UTC on the 5th is 01:30 IST on the 6th), so neither the
// real clock nor a UTC day can answer right by accident.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';

import '../nutrition_write_service/helpers/nws_test_setup.dart';

const _today = '2031-03-06';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer c;

  setUp(() async {
    await nwsTestSetup();
    setTestClockTo(DateTime.utc(2031, 3, 5, 20));
    c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('one-clock-user'),
    ]);
  });
  tearDown(() async {
    c.dispose();
    resetTestClock();
    await nwsTestTeardown();
  });

  test('the day shown opens on today and never steps past it', () {
    final day = c.read(selectedDateProvider.notifier);
    expect(istDateStr(c.read(selectedDateProvider)), _today);
    day.nextDay();
    expect(istDateStr(c.read(selectedDateProvider)), _today);
    day.previousDay();
    expect(istDateStr(c.read(selectedDateProvider)), '2031-03-05');
    day.nextDay();
    expect(istDateStr(c.read(selectedDateProvider)), _today);
  });

  test('the ring and the week chart read the meals of the same today', () async {
    await HiveService.instance.nutritionBox.put('nlog_${_today}_lunch_aaaaaaaa', {
      'id': 'nlog_${_today}_lunch_aaaaaaaa',
      'date': _today,
      'meal_type': 'lunch',
      'total_calories': 613,
      'total_protein': 20,
      'total_carbs': 50,
      'total_fat': 10,
      'total_fiber': 4,
      'items': const <Map<String, dynamic>>[],
    });
    expect(c.read(dailyNutritionProvider).calories, 613);
    // 2031-03-06 is a Thursday: the fourth bar of its Monday week.
    expect(c.read(weeklyNutritionProvider).calories, [0, 0, 0, 613, 0, 0, 0]);
  });

  test('water and urine are written to and read from the same today', () async {
    await c.read(waterIntakeProvider.notifier).addWater(500);
    c.read(urineColorProvider.notifier).select(1);
    await pumpEventQueue();
    final box = HiveService.instance.healthBox;
    expect(box.get('water_ml_$_today'), 500);
    expect((box.get('urine_color_$_today') as Map?)?['index'], 1);
    c
      ..invalidate(waterIntakeProvider)
      ..invalidate(urineColorProvider);
    expect(c.read(waterIntakeProvider), 500);
    expect(c.read(urineColorProvider), 1);
  });

  test('no day is decided by the real clock in the provider file (source pin)', () {
    final left = File('lib/features/nutrition/providers/nutrition_provider.dart')
        .readAsLinesSync()
        .where((l) => !l.trimLeft().startsWith('//'))
        .where((l) => l.contains('DateTime.now()'))
        .map((l) => l.trim())
        .toList();
    // Two measure how long ago a failed call was; one picks a meal slot by the
    // hour. None names a day.
    expect(left, [
      'final age = DateTime.now().difference(lastAt);',
      'serviceFailLastAt[text] = DateTime.now();',
      'String build() => inferMealSlot(DateTime.now());',
    ]);
  });

  test('no widget of the tab dates a meal by the real clock (source pin)', () {
    // The ring, the days before today and the week chart ask the app's clock:
    // a meal dated by the device clock would be written to a day they do not
    // show. Search, Saved Meals, the barcode and the photo scan each did.
    final files = Directory('lib/features/nutrition')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files.length, greaterThan(40), reason: 'the folder was read');
    int hits(RegExp r) =>
        files.fold(0, (n, f) => n + r.allMatches(f.readAsStringSync()).length);
    expect(hits(RegExp(r'date:\s*DateTime\.now\(')), 0);
    // Four in the widgets, seven in nutrition_provider.dart.
    expect(hits(RegExp(r'date:\s*nowWall\(')), 11);
  });
}
