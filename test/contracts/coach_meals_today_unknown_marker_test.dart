// Programme step 6d-iii (OI-587, plan docs/plans/coach-unknown-marker.md): the
// coach's `meals_today` rows carry the unknown marker of a logged meal
// (`unknown_fields`, 6d-i), so the manual's sentence ("the number counts only
// the foods with a known value") has a key to point at.
//
// Behavioural, on real Hive, the snapshot built through
// `AiSnapshotBuilder.buildAiContext`. Meals are written by the app's own
// writer (`logMeal`, `editLog`); a row only another path can write (a meal
// with no type, a legacy marker shape) is put straight into the nutrition box,
// on purpose, in the shape the restore writes.
//
// ROW ORDER IS NOT INSERTION ORDER: `loggedRowsForDate` walks the nutrition
// box, which iterates in KEY order (`nlog_<date>_<slot>_<hash of name|qty>`,
// a repeat gets `_2`, `_3`). Every assertion finds a row BY NAME, and the one
// order-dependent case (a known row AFTER a marked one in the same slot, the
// mutant that hoists the list out of the loop) states its order as a
// precondition.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/ts_string_lexer.dart';

/// Friday 2026-11-27 10:00 IST.
final _clock = DateTime.utc(2026, 11, 27, 4, 30);

Map<String, dynamic> _ctx() => AiSnapshotBuilder.instance.buildAiContext();

FoodItem _item(
  String name, {
  double kcal = 200,
  double protein = 10,
  double carbs = 30,
  double fat = 5,
  List<String> unknown = const [],
}) => FoodItem(
  name: name,
  quantityG: 100,
  calories: kcal,
  protein: protein,
  carbs: carbs,
  fat: fat,
  fiber: 2,
  unknown: unknown,
);

Future<String> _log(String slot, List<FoodItem> items) async {
  final r = await NutritionWriteService.instance.logMeal(
    date: nowWall(),
    mealType: slot,
    items: items,
    source: NutritionWriteSource.manualSearch,
  );
  expect(r.success, isTrue, reason: r.errorMessage);
  return r.logKey!;
}

/// A meal row as another path stores it (no `meal_type`, or a hand-written
/// marker value): `loggedRowsForDate` keeps a row with a `date` string that is
/// not a saved meal.
Future<void> _handBuilt(
  String key,
  String name,
  Object? marker, {
  String? mealType,
}) {
  return HiveService.instance.nutritionBox.put(key, {
    'id': key,
    'log_key': key,
    'date': istDateStr(nowWall()),
    'meal_type': ?mealType,
    'total_calories': 100,
    'total_protein': 0,
    'total_carbs': 20,
    'total_fat': 1,
    'total_fiber': 0,
    'items': [
      {'name': name, 'calories': 100},
    ],
    'unknown_fields': ?marker,
  });
}

List<Map<String, dynamic>> _rows(Map<String, dynamic> ctx) => [
  for (final slot in (ctx['meals_today'] as List).cast<Map>())
    ...(slot['items'] as List).cast<Map>().map(Map<String, dynamic>.from),
];

Map<String, dynamic> _byName(Map<String, dynamic> ctx, String name) {
  final hits = _rows(ctx).where((r) => r['name'] == name).toList();
  expect(hits, hasLength(1), reason: 'exactly one row named $name');
  return hits.single;
}

Map<String, dynamic> _slot(Map<String, dynamic> ctx, String slot) =>
    (ctx['meals_today'] as List)
        .cast<Map>()
        .map(Map<String, dynamic>.from)
        .singleWhere((s) => s['slot'] == slot);

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    setTestClockTo(_clock);
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  group('a marked meal reaches its row', () {
    test('one marked meal per slot, each row an exact map', () async {
      await _log('breakfast', [
        _item('Bk unknown', kcal: 200, protein: 0, unknown: ['protein']),
      ]);
      await _log('lunch', [
        // Written out of canonical order on purpose: the row lists protein, fat.
        _item(
          'Lunch unknown',
          kcal: 160,
          protein: 0,
          carbs: 40,
          fat: 0,
          unknown: ['fat', 'protein'],
        ),
      ]);
      await _log('dinner', [
        _item('Dinner unknown', kcal: 300, carbs: 0, unknown: ['carbs']),
      ]);
      await _log('snacks', [
        _item('Snack unknown', kcal: 90, fat: 0, unknown: ['fat']),
      ]);
      // No meal_type: the card calls it a snack (`mealCardSlotOf`).
      await _handBuilt('nlog_typeless', 'Typeless', ['fat']);
      final ctx = _ctx();

      expect(_byName(ctx, 'Bk unknown'), {
        'name': 'Bk unknown',
        'kcal': 200,
        'protein_g': 0,
        'carbs_g': 30,
        'fat_g': 5,
        'unknown_fields': ['protein'],
      });
      expect(_byName(ctx, 'Lunch unknown')['unknown_fields'], [
        'protein',
        'fat',
      ]);
      expect(
        _byName(ctx, 'Lunch unknown')['protein_g'],
        0,
        reason: 'the sentence says it is 0 when no food has the value',
      );
      expect(_byName(ctx, 'Dinner unknown')['unknown_fields'], ['carbs']);
      expect(_byName(ctx, 'Snack unknown')['unknown_fields'], ['fat']);
      expect(_byName(ctx, 'Typeless')['unknown_fields'], ['fat']);
      // The snack slot holds the 'snacks' meal and the typeless row.
      expect(
        (_slot(ctx, 'snacks')['items'] as List).map((r) => (r as Map)['name']),
        unorderedEquals(['Snack unknown', 'Typeless']),
      );
    });

    test(
      'a mixed meal keeps the known food\'s protein and carries the key',
      () async {
        await _log('lunch', [
          _item('Mix A', kcal: 100, protein: 0, unknown: ['protein']),
          _item('Mix B', kcal: 150, protein: 12),
        ]);
        final row = _byName(_ctx(), 'Mix A · Mix B');
        expect(row['protein_g'], 12);
        expect(row['unknown_fields'], ['protein']);
      },
    );

    test(
      'a fully known meal carries no key (the key is absent, not empty)',
      () async {
        await _log('breakfast', [_item('Plain toast')]);
        final row = _byName(_ctx(), 'Plain toast');
        expect(row.containsKey('unknown_fields'), isFalse);
        expect(row, {
          'name': 'Plain toast',
          'kcal': 200,
          'protein_g': 10,
          'carbs_g': 30,
          'fat_g': 5,
        });
      },
    );

    test(
      'a known-only day: the whole meals_today is exactly today\'s output',
      () async {
        await _log('lunch', [_item('Plain dal')]);
        expect(_ctx()['meals_today'], [
          {
            'slot': 'lunch',
            'items': [
              {
                'name': 'Plain dal',
                'kcal': 200,
                'protein_g': 10,
                'carbs_g': 30,
                'fat_g': 5,
              },
            ],
            'total_kcal': 200,
            'total_protein_g': 10,
          },
        ]);
      },
    );
  });

  group('state never leaks from a marked row to the next one', () {
    test(
      'a known row AFTER a marked one in the same slot carries no key',
      () async {
        // Same name and quantity: the keys are <base>, <base>_2, <base>_3 and
        // base < base_2 < base_3, so the known rows are always AFTER the marked one.
        await _log('dinner', [
          _item('Same food', protein: 0, unknown: ['protein']),
        ]);
        await _log('dinner', [_item('Same food')]);
        await _log('dinner', [_item('Same food')]);
        final rows = (_slot(_ctx(), 'dinner')['items'] as List)
            .cast<Map>()
            .map(Map<String, dynamic>.from)
            .toList();
        // Precondition: the observed order is marked, known, known.
        expect(rows.map((r) => r.containsKey('unknown_fields')), [
          true,
          false,
          false,
        ]);
        expect(rows.map((r) => r['protein_g']), [0, 10, 10]);
      },
    );
  });

  group('the entry key is the one that counts', () {
    test('a meal whose protein the user then stated carries no key', () async {
      final key = await _log('breakfast', [
        _item('Edited', protein: 0, unknown: ['protein']),
      ]);
      expect(_byName(_ctx(), 'Edited')['unknown_fields'], ['protein']);
      final r = await NutritionWriteService.instance.editLog(
        logKey: key,
        updates: {'total_protein': 30},
        statedFields: {'protein'},
      );
      expect(r.success, isTrue, reason: r.errorMessage);
      // Precondition of the case: the entry key is gone, the item keeps its mark.
      final stored = Map<String, dynamic>.from(
        HiveService.instance.nutritionBox.get(key),
      );
      expect(stored.containsKey(kEntryUnknownKey), isFalse);
      expect(((stored['items'] as List).single as Map)[kItemUnknownKey], [
        'protein',
      ]);
      final row = _byName(_ctx(), 'Edited');
      expect(
        row.containsKey('unknown_fields'),
        isFalse,
        reason: 'read from the items it would still say protein is unknown',
      );
      expect(row['protein_g'], 30);
    });

    test('after a stated total is SPLIT, the coach row carries what the stored '
        'entry key holds, as the Edit Macros sheet reads it (6d-i: each row '
        'remembers what ITS items remember)', () async {
      // B-pass seat 1 P2 (stated, not a defect of this reader): `splitMealRows`
      // re-derives each row's entry key from the row's own items (6d-i), so the
      // item that kept its mark re-marks its row although the user stated the
      // whole entry's total before the split. The coach reads the SAME stored key
      // the app reads, so coach and app agree (rule 25).
      final key = await _log('lunch', [
        _item('Split A', protein: 0, unknown: ['protein']),
        _item('Split B', protein: 0, unknown: ['protein']),
      ]);
      final r = await NutritionWriteService.instance.editLog(
        logKey: key,
        updates: {'total_protein': 30},
        statedFields: {'protein'},
      );
      expect(r.success, isTrue, reason: r.errorMessage);
      final moved = await NutritionWriteService.instance.moveMealItem(
        logKey: key,
        itemIndex: 1,
        newMealType: 'dinner',
        expectedName: 'Split B',
        expectedQuantityG: 100,
        expectedKcal: 200,
      );
      expect(moved.success, isTrue, reason: moved.errorMessage);
      final ctx = _ctx();
      for (final name in ['Split A', 'Split B']) {
        final stored = HiveService.instance.nutritionBox.values
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .singleWhere(
              (m) => ((m['items'] as List).single as Map)['name'] == name,
            );
        final row = _byName(ctx, name);
        expect(
          row['unknown_fields'],
          stored[kEntryUnknownKey],
          reason: '$name: the coach row is the stored entry key, no more',
        );
      }
      // The stated 30 sits in the row that kept the allocation; the coach row
      // shows the number as stored (the rule it states is "counts only known").
      expect(_byName(ctx, 'Split A')['protein_g'], 30);
    });

    test('a hand-written marker is read as the sync reads it', () async {
      await _handBuilt('nlog_l1', 'Legacy canon', [
        'fat',
        'bogus',
        'protein',
        'fat',
      ], mealType: 'breakfast');
      await _handBuilt(
        'nlog_l2',
        'Legacy string',
        'protein',
        mealType: 'breakfast',
      );
      await _handBuilt('nlog_l3', 'Legacy numbers', [1], mealType: 'breakfast');
      await _handBuilt('nlog_l4', 'Legacy name', ['x'], mealType: 'breakfast');
      await _handBuilt(
        'nlog_l5',
        'Legacy empty',
        <String>[],
        mealType: 'breakfast',
      );
      final ctx = _ctx();
      expect(_byName(ctx, 'Legacy canon')['unknown_fields'], [
        'protein',
        'fat',
      ]);
      for (final n in [
        'Legacy string',
        'Legacy numbers',
        'Legacy name',
        'Legacy empty',
      ]) {
        expect(
          _byName(ctx, n).containsKey('unknown_fields'),
          isFalse,
          reason: n,
        );
      }
    });
  });

  group('only the meal rows are marked', () {
    test('slot maps and today_nutrition gain no key', () async {
      await _log('lunch', [_item('Plain dal')]);
      final before = _ctx();
      final slotKeys = _slot(before, 'lunch').keys.toSet();
      // Absolute sets (a comparison of the day with itself would pass a mutant
      // that adds the key to both snapshots).
      const todayKeys = {
        'calories_logged',
        'protein_g',
        'carbs_g',
        'fat_g',
        'fiber_g',
        'fiber_target_g',
        'water_ml',
      };
      expect((before['today_nutrition'] as Map).keys.toSet(), todayKeys);
      expect(slotKeys, {'slot', 'items', 'total_kcal', 'total_protein_g'});

      await _log('lunch', [
        _item('Marked', protein: 0, unknown: ['protein']),
      ]);
      final after = _ctx();
      // A slot and a day that CONTAIN a marked meal.
      expect(
        (_slot(after, 'lunch')['items'] as List).any(
          (r) => (r as Map).containsKey('unknown_fields'),
        ),
        isTrue,
      );
      expect(_slot(after, 'lunch').keys.toSet(), slotKeys);
      expect((after['today_nutrition'] as Map).keys.toSet(), todayKeys);
      expect(
        (after['nutrition_trend_7d'] as List).every(
          (d) => !(d as Map).containsKey('unknown_fields'),
        ),
        isTrue,
      );
    });
  });

  group('the coach manual names the key the app sends', () {
    test(
      'the manual literal holds the app constant, and the builder reads it',
      () {
        final src = File(
          'supabase/functions/_shared/captain_manual.ts',
        ).readAsStringSync();
        final at = src.indexOf('unknownValues:');
        expect(at, greaterThan(0));
        final lit = tsStringLiterals(
          src,
        ).firstWhere((l) => l.offset > at && l.text.contains('unknown_fields'));
        expect(
          lit.text,
          contains(kEntryUnknownKey),
          reason: 'renaming the app constant must break this test',
        );
        expect(
          lit.text,
          contains('snapshot.meals_today[].items[].unknown_fields'),
        );
        final builder = File(
          'lib/features/ai_coach/services/ai_snapshot_builder.dart',
        ).readAsStringSync();
        expect(builder, contains("'unknown_fields': unknown"));
        expect(
          builder,
          contains('normalizeUnknownFields(log[kEntryUnknownKey])'),
        );
      },
    );
  });
}
