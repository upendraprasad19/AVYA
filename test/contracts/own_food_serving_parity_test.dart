// OI-623 (docs/plans/coach-suggest-own-foods.md), CLAUDE.md rule 25: the coach's
// `suggestMeal` offers the user's own saved foods and says what the app shows.
//
// Two fixtures under `supabase/functions/_shared/testdata/` are read here through
// the app's own functions and by the Deno tests through the server port:
//   - `own_food_serving_fixture.json` -> `customFoodStdFields` (the values of one
//     serving; server port `ownFoodServingValues`, `_shared/own_food_serving_test.ts`).
//   - `saved_food_fixture.json` -> `customFoodValueKnown` (a blank macro is unknown;
//     server port `ownFoodCandidatesOf`, `_shared/saved_foods_test.ts`).
// A row with `divergence: true` is a STATED difference (the `own:` row of
// docs/architecture/coach-one-rule.md): the Dart side checks its own answer.
//
// Run: flutter test test/contracts/own_food_serving_parity_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';

Map<String, dynamic> _read(String name) => jsonDecode(
        File('supabase/functions/_shared/testdata/$name').readAsStringSync())
    as Map<String, dynamic>;

double? _d(Object? v) => v == null ? null : (v as num).toDouble();

void main() {
  final serving = _read('own_food_serving_fixture.json');
  final saved = _read('saved_food_fixture.json');

  group('serving values: customFoodStdFields gives the fixture answer', () {
    for (final r in (serving['rows'] as List).cast<Map>()) {
      test(r['name'] as String, () {
        final p = (r['per100'] as Map).cast<String, dynamic>();
        final std = customFoodStdFields(
          caloriesPer100g: _d(p['calories']),
          proteinPer100g: _d(p['protein']),
          carbsPer100g: _d(p['carbs']),
          fatPer100g: _d(p['fat']),
          servingG: _d(r['serving_g']),
        );
        final got = {
          'calories': std['calories_std'],
          'protein': std['protein_std'],
          'carbs': std['carbs_std'],
          'fat': std['fat_std'],
        };
        final want = (r['divergence'] == true ? r['expect_app'] : r['expect'])
            as Map<String, dynamic>;
        expect(got, want);
        if (r['divergence'] == true) {
          // A stated difference: the app answer is not the server's.
          expect(got, isNot(r['expect_server']));
        }
      });
    }
  });

  test('the fixture holds the divergence rows the registry names', () {
    final div = (serving['rows'] as List)
        .cast<Map>()
        .where((r) => r['divergence'] == true)
        .toList();
    expect(div.length, greaterThanOrEqualTo(4));
  });

  group('unknown macro: customFoodValueKnown names the fixture app_unknown', () {
    for (final c in (saved['rows'] as List).cast<Map>()) {
      test(c['case'] as String, () {
        final row = (c['row'] as Map).cast<String, dynamic>();
        final unknown = [
          for (final f in const ['protein', 'carbs', 'fat'])
            if (!customFoodValueKnown(row, f)) f,
        ];
        expect(unknown, (c['app_unknown'] as List).cast<String>());
      });
    }
  });
}
