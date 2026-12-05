// test/contracts/logged_unknown_behavioral_test.dart
//
// Contract: nutrition_logged_unknown (programme step 6d-i, OI-587, plan
// docs/plans/custom-food-logged-unknown.md). Writers: logFood -> logMeal (the
// marker), the copiers that keep it (moveMealLog, delete + UNDO, saved-meal
// template + relog, relogItem, split), editLog / updateFoodLog /
// moveMealLog(statedFields) (the Edit Macros save). Real Hive.
//
// FAILS when: the marker is dropped by `FoodItem.fromMap` / a copier; a split
// gives both rows the union or leaves a stale key; an untouched unknown field's
// stored total is rewritten from the sheet's rounded prefill; a typed value does
// not clear the ENTRY key (on any of the three routes) or clears the ITEM keys;
// the switch strips nothing; a row that holds no unknown gains a key.
//
// Mutants run (each reddens a test below): fromMap drops `unknown`; relogItem's
// 0 g branch drops it; the source key of a split computed from the MOVED item,
// and a stale source key left when the remainder is clean; appendItemsToMeal /
// editLog(items:) overwrite instead of union; updateFoodLog always sends the
// field; each of the three routes ignoring statedFields; stated also clearing the
// item keys; the switch read nowhere / only stripping the entry key.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart'
    show nutritionMergedSlotRow;
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/log_food_modes/search_mode_body.dart'
    show relogItem;

import '../helpers/hive_test_setup.dart';

const _day = '2026-12-05';
final _dayDate = DateTime(2026, 12, 5, 12);

Map<String, dynamic> _own({
  Object? protein = 'absent',
  Object? carbs = 5,
  Object? fat = 1,
}) => {
  'name': 'Home dal',
  'is_custom': true,
  'calories_per_100g': 100,
  if (protein != 'absent') 'protein_per_100g': protein,
  'carbs_per_100g': carbs,
  'fat_per_100g': fat,
  'fiber_per_100g': 0,
};

Map<String, dynamic> _item(
  String name,
  double q,
  double cal,
  double p, {
  List<String> unknown = const [],
}) => {
  'name': name,
  'quantity_g': q,
  'calories': cal,
  'protein': p,
  'carbs': 0.0,
  'fat': 0.0,
  'fiber': 0.0,
  if (unknown.isNotEmpty) 'unknown': unknown,
};

Map<String, dynamic> _row(
  String key,
  List<Map<String, dynamic>> items, {
  List<String>? unknownFields,
  String slot = 'breakfast',
  num protein = 0,
  String entryId = 'e-1',
}) => {
  'id': key,
  'log_key': key,
  'date': _day,
  'meal_type': slot,
  'total_calories': items.fold<double>(
    0,
    (a, i) => a + (i['calories'] as double),
  ),
  'total_protein': protein,
  'total_carbs': 0,
  'total_fat': 0,
  'total_fiber': 0,
  'items': items,
  'source': 'manualSearch',
  'logged_at': '2026-12-05T03:00:00.000Z',
  'created_at': '2026-12-05T02:30:00.000Z',
  'entry_id': entryId,
  if (unknownFields != null && unknownFields.isNotEmpty)
    'unknown_fields': unknownFields,
};

Map<String, dynamic> _get(String key) => Map<String, dynamic>.from(
  HiveService.instance.nutritionBox.get(key) as Map,
);

Map<String, dynamic> _onlyRow() {
  final box = HiveService.instance.nutritionBox;
  final rows = box.keys
      .where((k) => k.toString().startsWith('nlog_'))
      .map((k) => Map<String, dynamic>.from(box.get(k) as Map))
      .toList();
  expect(rows, hasLength(1));
  return rows.single;
}

List<Map<String, dynamic>> _itemsOf(Map<String, dynamic> row) => [
  for (final i in row['items'] as List) Map<String, dynamic>.from(i as Map),
];

void main() {
  late Directory tempDir;
  late ProviderContainer container;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    container = ProviderContainer();
  });
  tearDown(() async {
    container.dispose();
    NutritionWriteService.onStateChanged = null;
    await tearDownHiveForTests(tempDir);
  });

  Future<void> logOwn(Map<String, dynamic> food) async {
    final r = await container
        .read(foodLogProvider.notifier)
        .logFood(food: food, mealType: 'Breakfast', quantityG: 150);
    expect(r.success, isTrue, reason: '${r.error}');
  }

  group('A. logFood remembers an own food\'s unknown values', () {
    test(
      'a null protein is stored on the entry and the item, total stays 0',
      () async {
        await logOwn(_own(protein: null));
        final row = _onlyRow();
        expect(row['unknown_fields'], ['protein']);
        expect(_itemsOf(row).single['unknown'], ['protein']);
        expect(row['total_protein'], 0, reason: 'the day total counts 0');
        expect(row['total_calories'], greaterThan(0));
      },
    );

    test(
      'an ABSENT key is unknown too (the 6a rule) and the order is canonical',
      () async {
        await logOwn({
          'name': 'Plain',
          'is_custom': true,
          'calories_per_100g': 80,
        });
        expect(_onlyRow()['unknown_fields'], ['protein', 'carbs', 'fat']);
      },
    );

    test(
      'a fully known own food, a known zero and a library food store NO key',
      () async {
        for (final food in [
          _own(protein: 7),
          _own(protein: 0),
          {
            'name': 'Library dal',
            'calories_per_100g': 100,
            'protein_per_100g': 5,
          },
          // a library row has no protein key but is NOT an own food
          {'name': 'Library thing', 'calories_per_100g': 100},
        ]) {
          await HiveService.instance.nutritionBox.clear();
          await logOwn(food);
          final row = _onlyRow();
          expect(
            row.containsKey('unknown_fields'),
            isFalse,
            reason: 'M: a clean row gained a key: $food',
          );
          expect(_itemsOf(row).single.containsKey('unknown'), isFalse);
        }
      },
    );

    test('switch engaged: no entry key and the item key is STRIPPED', () async {
      await HiveService.instance.configBox.put(
        'disable_logged_unknown_marker',
        true,
      );
      await logOwn(_own(protein: null));
      final row = _onlyRow();
      expect(
        row.containsKey('unknown_fields'),
        isFalse,
        reason: 'M: the switch is read nowhere',
      );
      expect(
        _itemsOf(row).single.containsKey('unknown'),
        isFalse,
        reason: 'M: the switch strips only the entry key',
      );
    });

    test(
      'a stored marker is untouched by the switch (it gates creation only)',
      () async {
        await HiveService.instance.nutritionBox.put(
          'nlog_x',
          _row(
            'nlog_x',
            [
              _item('a', 100, 100, 0, unknown: ['protein']),
            ],
            unknownFields: ['protein'],
          ),
        );
        await HiveService.instance.configBox.put(
          'disable_logged_unknown_marker',
          true,
        );
        final r = await NutritionWriteService.instance.editLog(
          logKey: 'nlog_x',
          updates: {'total_calories': 120},
        );
        expect(r.success, isTrue);
        expect(_get('nlog_x')['unknown_fields'], ['protein']);
      },
    );
  });

  group('B. FoodItem and relogItem keep the item marker', () {
    test('toMap / fromMap round trip; the key is absent when empty', () {
      const withIt = FoodItem(
        name: 'a',
        quantityG: 100,
        calories: 1,
        protein: 0,
        carbs: 0,
        fat: 0,
        fiber: 0,
        unknown: ['fat', 'protein'],
      );
      final m = withIt.toMap();
      expect(m['unknown'], ['protein', 'fat'], reason: 'canonical order');
      expect(FoodItem.fromMap(m).unknown, [
        'protein',
        'fat',
      ], reason: 'M: fromMap drops it');
      const clean = FoodItem(
        name: 'a',
        quantityG: 100,
        calories: 1,
        protein: 0,
        carbs: 0,
        fat: 0,
        fiber: 0,
      );
      expect(clean.toMap().containsKey('unknown'), isFalse);
    });

    test('relogItem 0 g branch (the 100 g sentinel copy) keeps it', () {
      const stored = FoodItem(
        name: 'a',
        quantityG: 0,
        calories: 50,
        protein: 0,
        carbs: 0,
        fat: 0,
        fiber: 0,
        unknown: ['protein'],
      );
      final copy = relogItem(stored);
      expect(copy.quantityG, 100.0);
      expect(copy.unknown, ['protein'], reason: 'M: the fresh item drops it');
    });
  });

  group('C. whole-row copiers keep both keys', () {
    final marked = _row(
      'nlog_2026-12-05_breakfast_aaaaaaaa',
      [
        _item('a', 100, 100, 0, unknown: ['protein']),
      ],
      unknownFields: ['protein'],
    );

    Future<void> seed() => HiveService.instance.nutritionBox.put(
      marked['log_key'] as String,
      Map<String, dynamic>.from(marked),
    );

    test('moveMealLog (retag) keeps them', () async {
      await seed();
      final r = await NutritionWriteService.instance.moveMealLog(
        logKey: marked['log_key'] as String,
        newMealType: 'lunch',
      );
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final row = _onlyRow();
      expect(row['meal_type'], 'lunch');
      expect(row['unknown_fields'], ['protein']);
      expect(_itemsOf(row).single['unknown'], ['protein']);
    });

    test('delete then UNDO keeps them', () async {
      await seed();
      final key = marked['log_key'] as String;
      await NutritionWriteService.instance.deleteLog(logKey: key);
      expect(HiveService.instance.nutritionBox.get(key), isNull);
      final r = await NutritionWriteService.instance.restoreLastDeleted(
        expectedKey: key,
      );
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final row = _onlyRow();
      expect(row['unknown_fields'], ['protein']);
      expect(_itemsOf(row).single['unknown'], ['protein']);
    });

    test(
      'a saved-meal template keeps the item key and a relog re-marks the entry',
      () async {
        await seed();
        final t = await NutritionWriteService.instance.saveMealAsTemplate(
          sourceLogKey: marked['log_key'] as String,
        );
        expect(t.success, isTrue, reason: '${t.errorMessage}');
        final tplKey = t.logKey!;
        final tpl = _get(tplKey);
        expect(
          _itemsOf(tpl).single['unknown'],
          ['protein'],
          reason: 'the template copies the item map whole',
        );
        final r = await NutritionWriteService.instance.relogSavedMeal(
          savedMealKey: tplKey,
          date: _dayDate,
          mealType: 'dinner',
        );
        expect(r.success, isTrue, reason: '${r.errorMessage}');
        final relogged = HiveService.instance.nutritionBox.keys
            .map((k) => k.toString())
            .where((k) => k.contains('dinner'))
            .map(_get)
            .single;
        expect(
          relogged['unknown_fields'],
          ['protein'],
          reason: 'M: relog (fromMap -> logMeal) lost the marker',
        );
      },
    );
  });

  group('D. split keeps each row to ITS items', () {
    Future<Map<String, dynamic>> mixed() async {
      final row = _row(
        'nlog_2026-12-05_breakfast_bbbbbbbb',
        [
          _item('Rice', 100, 130, 3),
          _item('Home dal', 150, 150, 0, unknown: ['protein']),
        ],
        unknownFields: ['protein'],
        protein: 3,
      );
      await HiveService.instance.nutritionBox.put(
        row['log_key'] as String,
        row,
      );
      return row;
    }

    Future<void> moveItem(Map<String, dynamic> row, int idx) async {
      final it = (row['items'] as List)[idx] as Map;
      final r = await NutritionWriteService.instance.moveMealItem(
        logKey: row['log_key'] as String,
        itemIndex: idx,
        newMealType: 'dinner',
        expectedName: it['name'] as String,
        expectedQuantityG: (it['quantity_g'] as num).toDouble(),
        expectedKcal: (it['calories'] as num).toDouble(),
      );
      expect(r.success, isTrue, reason: '${r.errorMessage}');
    }

    Map<String, dynamic> slot(String s) {
      final box = HiveService.instance.nutritionBox;
      return box.keys
          .map((k) => Map<String, dynamic>.from(box.get(k) as Map))
          .singleWhere((r) => r['meal_type'] == s);
    }

    test(
      'the KNOWN food moved out: moved row clean, source stays marked',
      () async {
        await moveItem(await mixed(), 0);
        expect(
          slot('dinner').containsKey('unknown_fields'),
          isFalse,
          reason: 'M: the moved row got the union',
        );
        expect(slot('breakfast')['unknown_fields'], ['protein']);
      },
    );

    test(
      'the UNKNOWN food moved out: moved row marked, source key REMOVED',
      () async {
        await moveItem(await mixed(), 1);
        expect(
          slot('dinner')['unknown_fields'],
          ['protein'],
          reason: 'M: the moved row computed from the remainder',
        );
        expect(
          slot('breakfast').containsKey('unknown_fields'),
          isFalse,
          reason: 'M: a stale key left on the source',
        );
      },
    );
  });

  group('E. appendItemsToMeal and editLog(items:) union, never drop', () {
    const known = FoodItem(
      name: 'k',
      quantityG: 50,
      calories: 10,
      protein: 1,
      carbs: 0,
      fat: 0,
      fiber: 0,
    );
    const unk = FoodItem(
      name: 'u',
      quantityG: 50,
      calories: 10,
      protein: 0,
      carbs: 0,
      fat: 0,
      fiber: 0,
      unknown: ['carbs'],
    );

    test(
      'append adds an unknown item to the entry key and keeps the old key',
      () async {
        final row = _row(
          'nlog_a',
          [_item('a', 100, 100, 1)],
          unknownFields: ['fat'],
        );
        await HiveService.instance.nutritionBox.put('nlog_a', row);
        await NutritionWriteService.instance.appendItemsToMeal(
          existingLogKey: 'nlog_a',
          additionalItems: [unk],
        );
        expect(
          _get('nlog_a')['unknown_fields'],
          ['carbs', 'fat'],
          reason: 'M: overwrite instead of union',
        );
        await NutritionWriteService.instance.appendItemsToMeal(
          existingLogKey: 'nlog_a',
          additionalItems: [known],
        );
        expect(
          _get('nlog_a')['unknown_fields'],
          ['carbs', 'fat'],
          reason: 'a restored entry marker with clean items is never lost',
        );
      },
    );

    test('editLog(items:) unions too', () async {
      final row = _row(
        'nlog_b',
        [_item('a', 100, 100, 1)],
        unknownFields: ['fat'],
      );
      await HiveService.instance.nutritionBox.put('nlog_b', row);
      await NutritionWriteService.instance.editLog(
        logKey: 'nlog_b',
        updates: {
          'items': [unk.toMap()],
        },
      );
      expect(_get('nlog_b')['unknown_fields'], ['carbs', 'fat']);
    });
  });

  group('F. the Edit Macros save: three routes', () {
    const key = 'nlog_2026-12-05_breakfast_cccccccc';

    Future<void> seed({num protein = 20.7}) =>
        HiveService.instance.nutritionBox.put(
          key,
          _row(
            key,
            [
              _item('Rice', 100, 130, 20.7),
              _item('Home dal', 150, 150, 0, unknown: ['protein']),
            ],
            unknownFields: ['protein'],
            protein: protein,
          ),
        );

    // route 1: plain save through the notifier
    test('plain route: an UNTOUCHED unknown field is not rewritten from the '
        'rounded prefill', () async {
      await seed();
      await container
          .read(foodLogProvider.notifier)
          .updateFoodLog(
            logId: key,
            calories: 280,
            protein: null, // untouched: omitted
            carbs: 0,
            fat: 0,
          );
      final row = _get(key);
      expect(
        row['total_protein'],
        21,
        reason:
            'stored 20.7 -> the writer clamp rounds to 21, NOT the '
            'prefill 20 (M: the field is always sent)',
      );
      expect(row['unknown_fields'], ['protein']);
    });

    test('plain route: a TYPED protein (0 included) clears the entry key and '
        'keeps the item keys', () async {
      await seed();
      await container
          .read(foodLogProvider.notifier)
          .updateFoodLog(
            logId: key,
            calories: 280,
            protein: 0,
            carbs: 0,
            fat: 0,
            statedFields: {'protein'},
          );
      final row = _get(key);
      expect(row['total_protein'], 0);
      expect(
        row.containsKey('unknown_fields'),
        isFalse,
        reason: 'M: statedFields ignored on the plain route',
      );
      expect(
        _itemsOf(row)[1]['unknown'],
        ['protein'],
        reason: 'M: stating cleared the item markers too',
      );
    });

    // route 2: slot retag
    test('retag route: untouched omitted, typed clears', () async {
      await seed();
      final r = await NutritionWriteService.instance.moveMealLog(
        logKey: key,
        newMealType: 'lunch',
        macroUpdates: {'total_calories': 280.0},
      );
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      var row = _onlyRow();
      expect(row['meal_type'], 'lunch');
      expect(row['total_protein'], 21);
      expect(row['unknown_fields'], ['protein']);

      final k2 = row['log_key'] as String;
      final r2 = await NutritionWriteService.instance.moveMealLog(
        logKey: k2,
        newMealType: 'dinner',
        macroUpdates: {'total_calories': 280.0, 'total_protein': 5.0},
        statedFields: {'protein'},
      );
      expect(r2.success, isTrue, reason: '${r2.errorMessage}');
      row = _onlyRow();
      expect(row['total_protein'], 5);
      expect(
        row.containsKey('unknown_fields'),
        isFalse,
        reason: 'M: statedFields ignored on the retag route',
      );
    });

    // route 3: the same-slot no-op branch inside moveMealLog
    test('same-slot route: statedFields reach editLog', () async {
      await seed();
      final r = await NutritionWriteService.instance.moveMealLog(
        logKey: key,
        newMealType: 'breakfast',
        macroUpdates: {'total_calories': 280.0, 'total_protein': 9.0},
        statedFields: {'protein'},
      );
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final row = _get(key);
      expect(row['total_protein'], 9);
      expect(
        row.containsKey('unknown_fields'),
        isFalse,
        reason: 'M: the no-op branch drops statedFields',
      );
    });

    test(
      'same-slot route with ONLY statedFields (no macro map) still clears',
      () async {
        await seed();
        final r = await NutritionWriteService.instance.moveMealLog(
          logKey: key,
          newMealType: 'breakfast',
          statedFields: {'protein'},
        );
        expect(r.success, isTrue, reason: '${r.errorMessage}');
        expect(_get(key).containsKey('unknown_fields'), isFalse);
      },
    );

    test(
      'a caller can never forge the marker through an updates map',
      () async {
        await seed();
        await NutritionWriteService.instance.editLog(
          logKey: key,
          updates: {
            'unknown_fields': ['fat', 'carbs'],
          },
        );
        expect(_get(key)['unknown_fields'], [
          'protein',
        ], reason: 'the key is protected');
      },
    );

    test(
      'the retag route strips the marker from a macroUpdates map too',
      () async {
        await seed();
        final r = await NutritionWriteService.instance.moveMealLog(
          logKey: key,
          newMealType: 'lunch',
          macroUpdates: {'unknown_fields': <String>[], 'total_calories': 120},
        );
        expect(r.success, isTrue, reason: '${r.errorMessage}');
        final moved = _onlyRow();
        expect(moved['meal_type'], 'lunch');
        expect(moved['total_calories'], 120, reason: 'the real update lands');
        expect(
          moved['unknown_fields'],
          ['protein'],
          reason: 'M: the retag route let a map forge or clear the marker',
        );
      },
    );

    test('stated fields that were never unknown change nothing', () async {
      await seed();
      await NutritionWriteService.instance.editLog(
        logKey: key,
        updates: {'total_calories': 280},
        statedFields: {'carbs'},
      );
      expect(_get(key)['unknown_fields'], ['protein']);
    });
  });

  group('G. B-pass folds (step 6d-i)', () {
    test('plain route: an untouched unknown CARBS and FAT keep their stored '
        'fractional totals', () async {
      const key = 'nlog_2026-12-05_lunch_dddddddd';
      final row = _row(
        key,
        [
          _item('Home dal', 150, 150, 10, unknown: ['carbs', 'fat']),
        ],
        unknownFields: ['carbs', 'fat'],
        slot: 'lunch',
        protein: 10,
      );
      row['total_carbs'] = 8.4;
      row['total_fat'] = 3.6;
      await HiveService.instance.nutritionBox.put(key, row);
      await container
          .read(foodLogProvider.notifier)
          .updateFoodLog(
            logId: key,
            calories: 300,
            protein: 10,
            carbs: null,
            fat: null,
          );
      final out = _get(key);
      expect(
        out['total_carbs'],
        8,
        reason: 'stored 8.4 rounds to 8 (M: sent as 0 when null)',
      );
      expect(out['total_fat'], 4, reason: 'stored 3.6 rounds to 4');
      expect(out['unknown_fields'], ['carbs', 'fat']);
    });

    test('editLog(items:) with statedFields: the union first, THEN the stated '
        'field leaves the entry key', () async {
      const key = 'nlog_2026-12-05_lunch_eeeeeeee';
      await HiveService.instance.nutritionBox.put(
        key,
        _row(
          key,
          [
            _item('Home dal', 150, 150, 0, unknown: ['protein']),
          ],
          unknownFields: ['protein'],
          slot: 'lunch',
        ),
      );
      final r = await NutritionWriteService.instance.editLog(
        logKey: key,
        updates: {
          'items': [
            _item('Home dal', 150, 150, 0, unknown: ['protein']),
          ],
        },
        statedFields: {'protein'},
      );
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect(
        _get(key).containsKey('unknown_fields'),
        isFalse,
        reason: 'M: the stated step ran BEFORE the union, which re-added it',
      );
    });

    test('ENGAGED switch: a relog of a marked template creates a NEW entry '
        'through logMeal and loses the stored marker (documented)', () async {
      final marked = _row(
        'nlog_2026-12-05_breakfast_ffffffff',
        [
          _item('a', 100, 100, 0, unknown: ['protein']),
        ],
        unknownFields: ['protein'],
      );
      await HiveService.instance.nutritionBox.put(
        marked['log_key'] as String,
        marked,
      );
      final t = await NutritionWriteService.instance.saveMealAsTemplate(
        sourceLogKey: marked['log_key'] as String,
      );
      expect(t.success, isTrue, reason: '${t.errorMessage}');
      await HiveService.instance.configBox.put(
        'disable_logged_unknown_marker',
        true,
      );
      final r = await NutritionWriteService.instance.relogSavedMeal(
        savedMealKey: t.logKey!,
        date: _dayDate,
        mealType: 'dinner',
      );
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final relogged = HiveService.instance.nutritionBox.keys
          .map((k) => k.toString())
          .where((k) => k.contains('dinner'))
          .map(_get)
          .single;
      expect(relogged.containsKey('unknown_fields'), isFalse);
      expect(_itemsOf(relogged).single.containsKey('unknown'), isFalse);
    });

    test('the switch getter: stored true means OFF, an unreadable box means '
        'ON (M: the catch returns false)', () async {
      expect(SyncFlags.loggedUnknownMarkerEnabled, isTrue);
      await HiveService.instance.configBox.put(
        'disable_logged_unknown_marker',
        true,
      );
      expect(SyncFlags.loggedUnknownMarkerEnabled, isFalse);
      await HiveService.instance.configBox.delete(
        'disable_logged_unknown_marker',
      );
      expect(SyncFlags.loggedUnknownMarkerEnabled, isTrue);
      await Hive.box('configBox').close();
      try {
        expect(SyncFlags.loggedUnknownMarkerEnabled, isTrue);
      } finally {
        await Hive.openBox('configBox');
      }
    });

    group('nutritionMergedSlotRow (the legacy restore merge)', () {
      test('a local item that says unknown puts the key on the merged row, '
          'a cloud row with no key does not erase it', () {
        final row = nutritionMergedSlotRow(
          cloudRow: {'date': _day, 'meal_type': 'breakfast', 'items': []},
          mergedKey: 'nlog_m',
          unionItems: [
            _item('a', 100, 100, 5),
            _item('b', 100, 100, 0, unknown: ['protein']),
          ],
        );
        expect(
          row['unknown_fields'],
          ['protein'],
          reason: 'M: the entry key dropped while an item says unknown',
        );
        expect(row['total_calories'], 200);
        expect(row['total_protein'], 5);
        expect(row['id'], 'nlog_m');
      });

      test('the key is DERIVED from the items: a stale cloud key is removed, '
          'a row with no unknown stays byte-identical', () {
        final stale = nutritionMergedSlotRow(
          cloudRow: {
            'unknown_fields': ['fat'],
          },
          mergedKey: 'nlog_m',
          unionItems: [_item('a', 100, 100, 5)],
        );
        expect(stale.containsKey('unknown_fields'), isFalse);
        final clean = nutritionMergedSlotRow(
          cloudRow: {'date': _day},
          mergedKey: 'nlog_m',
          unionItems: [_item('a', 100, 100, 5)],
        );
        expect(clean.containsKey('unknown_fields'), isFalse);
      });
    });
  });
}
