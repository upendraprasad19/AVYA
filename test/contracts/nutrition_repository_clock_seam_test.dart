// Diagnose d4c7a1 (2026-12-04): NutritionRepository's day windows read the
// app's clock seam (`nowWall()`), never the real clock, so a test that pins
// the clock with setTestClockTo sees the same window as the code it tests.
// server_text_snapshot_paths_test.dart pins 2026-11-27; getDailyMacros read
// DateTime.now(), and from 2026-12-04 the fixture's meals fell outside the
// real 7-day window (its seven_day_nutrition branch stopped running).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';

import '../nutrition_write_service/helpers/nws_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(nwsTestSetup);
  tearDown(() async {
    resetTestClock();
    await nwsTestTeardown();
  });

  test('getDailyMacros takes its window from the pinned clock (years before today)', () async {
    // A clock years in the PAST: a real-clock window (the last 7 real days)
    // can never reach a row dated then (a future clock would not do: the
    // window has no upper bound, so a future row passes either way).
    setTestClockTo(DateTime(2020, 3, 10, 9));
    final res = await NutritionWriteService.instance.logMeal(
      date: DateTime(2020, 3, 8),
      mealType: 'lunch',
      items: const [
        FoodItem(name: 'Dal', quantityG: 200, calories: 240, protein: 14, carbs: 30, fat: 6, fiber: 8),
      ],
      source: NutritionWriteSource.manualSearch,
    );
    expect(res.success, isTrue);
    final days = NutritionRepository.instance.getDailyMacros(days: 7);
    expect(days.map((d) => d['date']), contains('2020-03-08'));
  });

  test('no real-clock read is left in NutritionRepository (source pin)', () {
    final src = File('lib/features/nutrition/repositories/nutrition_repository.dart')
        .readAsStringSync()
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    expect(RegExp(r'DateTime\.now\(').allMatches(src), isEmpty);
    // 4 day-window methods read the seam. Was 5 until OI-538 4e-ii-a2-ii-b
    // deleted getWeightHistory (its last caller moved to the weight rule).
    expect(RegExp(r'final now = nowWall\(\);').allMatches(src).length, 4);
  });
}
