// OI-652 (diagnose 9c1e4b): the REAL writers stamp `created_at` in UTC, and the
// REAL readers choose the newer row by instant.
//
// Real Hive through `setUpHiveForTests`, the real writer and repository (as
// custom_food_edit_behavioral_test.dart). There is no clock seam (the writers
// call DateTime.now()), so a "non-UTC clock" is the process zone: the suite runs
// TZ=Asia/Kolkata on CI, the VPS is UTC.
//
//   * UNCONDITIONAL (fails on the old code in EVERY zone: the old stamp had no
//     `Z`): the stored stamp ends in `Z` and parses as UTC.
//   * ZONE-GATED (asserted only under a non-zero offset): the stored instant is
//     within 5 s of `DateTime.now().toUtc()`.
//   * The reader cases need an offset above 10 minutes (the CI zone) to separate
//     the old string compare from the instant compare, and say so.
//
// Mutants: a writer back to `now.toIso8601String()` (the create, the saved meal,
// the edit fallback); `food_repository` back to a string compare; the edit
// winner choice back to a string compare; `_newestOwnById` back to a string
// compare; `>= 0` flipped to `> 0` in `food_repository` only.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_food_search.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import '../helpers/hive_test_setup.dart';

const _uuidA = 'aaaaaaaa-1111-2222-3333-444444444444';

Map<String, dynamic> _foodRow(String key, String id, String name, String created) =>
    {
      'id': id,
      'user_id': kTestUserId,
      'name': name,
      'calories_per_100g': 150,
      'protein_per_100g': 6,
      'carbs_per_100g': 18,
      'fat_per_100g': 5,
      'fiber_per_100g': 0,
      'standard_serving_desc': '1 bowl',
      'standard_serving_g': 200,
      'calories_std': 300,
      'times_logged': 0,
      'approved': false,
      'submitted_to_db': false,
      'created_at': created,
    };

void _expectUtcStamp(Object? stamp, DateTime before) {
  final s = stamp.toString();
  expect(s.endsWith('Z'), isTrue, reason: 'stored "$s" has no Z');
  final parsed = DateTime.parse(s);
  expect(parsed.isUtc, isTrue);
  if (DateTime.now().timeZoneOffset != Duration.zero) {
    expect(parsed.difference(before.toUtc()).inSeconds.abs(), lessThan(5),
        reason: 'the stored instant is the real UTC instant, not the local '
            'clock read as UTC');
  }
}

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  final repo = FoodRepository.instance;

  group('writers stamp UTC', () {
    test('a created custom food', () async {
      final before = DateTime.now();
      final r = await NutritionWriteService.instance.upsertCustomFood(
        name: 'Probe Chaat',
        caloriesPer100g: 120,
        proteinPer100g: 5,
        carbsPer100g: 20,
        fatPer100g: 3,
        servingG: 100,
      );
      expect(r.success, isTrue);
      final row = Map<String, dynamic>.from(
          HiveService.instance.customBox.get(r.logKey!) as Map);
      _expectUtcStamp(row['created_at'], before);
    });

    test('a saved meal', () async {
      final before = DateTime.now();
      final r = await NutritionWriteService.instance.saveMealPreset(
        name: 'Probe Shake',
        totalCalories: 300,
        totalProtein: 30,
        totalCarbs: 20,
        totalFat: 5,
        items: const [],
      );
      expect(r.success, isTrue);
      final row = Map<String, dynamic>.from(HiveService.instance.nutritionBox
          .get(NutritionWriteService.savedMealKey('Probe Shake')) as Map);
      _expectUtcStamp(row['created_at'], before);
    });

    test('an edit of a row that had no created_at stamps UTC; an edit of a row '
        'WITH one keeps it byte for byte', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _foodRow('custom_food_1', _uuidA, 'Old Dal', ''));
      final before = DateTime.now();
      final r = await NutritionWriteService.instance.upsertCustomFood(
        id: _uuidA,
        name: 'Old Dal',
        caloriesPer100g: 160,
        proteinPer100g: 6,
        carbsPer100g: 18,
        fatPer100g: 5,
        servingG: 100,
      );
      expect(r.success, isTrue);
      final keys = box.keys.whereType<String>().where((k) => k.startsWith('custom_food_'));
      final row = Map<String, dynamic>.from(box.get(keys.single) as Map);
      _expectUtcStamp(row['created_at'], before);

      const keep = '2026-11-02T08:00:00+00:00';
      await box.put(keys.single, {...row, 'created_at': keep});
      final r2 = await NutritionWriteService.instance.upsertCustomFood(
        id: _uuidA,
        name: 'Old Dal',
        caloriesPer100g: 170,
        proteinPer100g: 6,
        carbsPer100g: 18,
        fatPer100g: 5,
        servingG: 100,
      );
      expect(r2.success, isTrue);
      final keys2 = box.keys.whereType<String>().where((k) => k.startsWith('custom_food_'));
      expect((box.get(keys2.single) as Map)['created_at'], keep);
    });
  });

  group('readers choose by instant (fixtures from the runtime zone; the old '
      'string compare is wrong only under a zone offset above 10 minutes)', () {
    final local = DateTime(2026, 12, 7, 16, 50);
    final oldLocal = local.toIso8601String(); // no offset
    final newer = local.toUtc().add(const Duration(minutes: 10));
    final newerZ = newer.toIso8601String();
    final newerPlus = '${newerZ.substring(0, newerZ.length - 1)}+00:00';

    test('FoodRepository collapses two rows of one id to the later INSTANT', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _foodRow('custom_food_1', _uuidA, 'Same Food', oldLocal));
      await box.put('custom_food_2', _foodRow('custom_food_2', _uuidA, 'Same Food', newerZ));
      final foods = repo.getCustomFoods();
      expect(foods, hasLength(1));
      expect(foods.single['created_at'], newerZ);
    });

    test('a Z and a +00:00 row of the SAME instant: the later key wins in the '
        'repository (>= 0), the first wins in the diet search (> 0)', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _foodRow('custom_food_1', _uuidA, 'Same Food', newerZ));
      await box.put('custom_food_2', _foodRow('custom_food_2', _uuidA, 'Same Food', newerPlus));
      expect(repo.getCustomFoods().single['created_at'], newerPlus,
          reason: 'repository: equal instants keep the later key');
      final rows = [
        _foodRow('custom_food_1', _uuidA, 'Same Food', newerZ),
        _foodRow('custom_food_2', _uuidA, 'Same Food', newerPlus),
      ];
      expect(newestOwnByIdForTest(rows)[_uuidA]!['created_at'], newerZ,
          reason: 'diet search: equal instants keep the first');
    });

    test('the diet search keeps the later INSTANT, whatever the strings say', () {
      final rows = [
        _foodRow('custom_food_1', _uuidA, 'Same Food', oldLocal),
        _foodRow('custom_food_2', _uuidA, 'Same Food', newerZ),
      ];
      expect(newestOwnByIdForTest(rows)[_uuidA]!['created_at'], newerZ);
    });

    test('the edit writes the sorted-last key carrying the later INSTANT '
        'winner\'s created_at', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _foodRow('custom_food_1', _uuidA, 'Same Food', newerZ));
      await box.put('custom_food_2', _foodRow('custom_food_2', _uuidA, 'Same Food', oldLocal));
      final r = await NutritionWriteService.instance.upsertCustomFood(
        id: _uuidA,
        name: 'Same Food',
        caloriesPer100g: 155,
        proteinPer100g: 6,
        carbsPer100g: 18,
        fatPer100g: 5,
        servingG: 100,
      );
      expect(r.success, isTrue);
      final keys = box.keys.whereType<String>().where((k) => k.startsWith('custom_food_'));
      expect((box.get(keys.single) as Map)['created_at'], newerZ,
          reason: 'the winner is the later instant (the Z row), although the '
              'strings sort the other way under a zone offset');
    });
  });
}
