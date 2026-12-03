// NutritionRepository reads "now" through the clock seam (diagnose f6c1d8).
//
// Five windowed reads (`getDailyMacros`, `getProteinDeficitStreak`,
// `getWeightHistory`, `getSleepStats`, `getHydrationDeficitStreak`) read
// `DateTime.now()` while every other coach snapshot reader used `nowWall()`.
// A test that pinned the seam to 2026-11-27 got a green run on the day it was
// written and went red at midnight IST on 2026-12-04, when its rows left the
// 7-day window of the REAL clock (server_text_snapshot_paths_test, CI shard 1).
//
// The seam here is pinned to 2020, a year the real clock is not in: a read of
// the real clock sees every row below as years old (or no row at all), a read
// of the seam sees the row, whatever day the suite runs.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;

  // 2020-06-10 20:00 UTC = 2020-06-11 01:30 IST: the UTC and IST days differ.
  final clock = DateTime.utc(2020, 6, 10, 20, 0);
  const today = '2020-06-11';
  const yesterday = '2020-06-10';

  setUp(() async {
    tempDir = await setUpHiveForTests();
    setTestClockTo(clock);
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  test('getDailyMacros windows on the seam clock, not the device clock',
      () async {
    await HiveService.instance.nutritionBox.put('nlog_a', {
      'date': yesterday,
      'total_calories': 500,
      'total_protein': 30,
      'total_carbs': 50,
      'total_fat': 10,
    });
    final days = NutritionRepository.instance.getDailyMacros(days: 7);
    expect(days, hasLength(1),
        reason: 'a row one day before the seam clock is inside its 7-day '
            'window; the real clock would call it years old');
    expect(days.single['calories'], 500);
  });

  test('getProteinDeficitStreak counts back from the seam day', () async {
    await HiveService.instance.userBox
        .put('profile', {'protein_grams': 150});
    await HiveService.instance.nutritionBox.put('nlog_a', {
      'date': today,
      'total_protein': 150,
    });
    expect(NutritionRepository.instance.getProteinDeficitStreak(), 0,
        reason: 'today (the seam day) meets the target, so the streak is 0; '
            'counting from the real clock finds no logged day: 90');
  });

  test('getWeightHistory windows on the seam clock', () async {
    await HiveService.instance.healthBox
        .put('weight_a', {'date': yesterday, 'weight_kg': 80.0});
    final rows = NutritionRepository.instance.getWeightHistory(days: 7);
    expect(rows, hasLength(1));
    expect(rows.single['weight_kg'], 80.0);
  });

  test('getSleepStats windows on the seam clock', () async {
    await HiveService.instance.healthBox
        .put('sleep_a', {'date': yesterday, 'duration_hrs': 6.0});
    final stats = NutritionRepository.instance.getSleepStats(days: 7);
    expect(stats['nights_below_7h'], 1);
    expect(stats['avg_hours'], 6.0);
  });

  test('getHydrationDeficitStreak counts back from the seam day', () async {
    await HiveService.instance.healthBox.put('water_ml_$today', 2500);
    expect(NutritionRepository.instance.getHydrationDeficitStreak(), 0,
        reason: 'today (the seam day) met 2000 ml, so no deficit streak; '
            'the real clock finds no water row: 90');
  });
}
