// test/nutrition/diet_plan_food_search_unknown_test.dart
//
// Programme step 6a (plan docs/plans/custom-food-values.md, R2): the Diet chart's
// "Search any food" does not offer an own food whose protein, carbs or fat is
// UNKNOWN (the plan's totals row would count the unknown as 0), tests an unknown
// exactly as `freePickItem.macro()` reads a value (per-100 g a number, else the
// serving value a number), still offers a food whose only blank is fiber, and
// `hiddenOwnFoodCount` tells the sheet how many were left out, whatever the
// query, so a food does not vanish without a word.
//
// Mutants (each reddens a test below): the exclusion checks protein only /
// carbs only; an unknown fiber hides the food; either number null hides it (a
// restored row with per-100 g and no serving values); the serving value alone is
// required; the hidden count counts fiber / counts every older row of an id /
// counts a nameless row / depends on the query; the sheet shows no line / the
// line at 0; the screen does not pass the count.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_food_search.dart';
import 'package:icanbefitter/features/nutrition/widgets/diet_plan_food_search_sheet.dart';

Map<String, dynamic> _own(String id, String name,
        {Object? protein = 6,
        Object? carbs = 18,
        Object? fat = 5,
        Object? fiber = 1,
        Object? proteinStd = 12,
        Object? carbsStd = 36,
        Object? fatStd = 10,
        String created = '2026-11-02T08:00:00'}) =>
    {
      'id': id,
      'name': name,
      'calories_per_100g': 150,
      'protein_per_100g': protein,
      'carbs_per_100g': carbs,
      'fat_per_100g': fat,
      'fiber_per_100g': fiber,
      'calories_std': 300,
      'protein_std': proteinStd,
      'carbs_std': carbsStd,
      'fat_std': fatStd,
      'standard_serving_desc': '1 bowl',
      'standard_serving_g': 200,
      'created_at': created,
    };

List<String> _ids(List<Map<String, dynamic>> own, {String query = 'dal'}) =>
    searchDietPlanFoods(
      query: query,
      foods: const [],
      customFoods: own,
      dietPreference: 'non-veg',
      adult: true,
      powdersAllowed: false,
    ).map((h) => h.id).toList();

void main() {
  testWidgets('typography warmup: GoogleFonts caches before the sheet renders',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        Text('w', style: AppTypography.body),
        Text('w', style: AppTypography.bodySm),
        Text('w', style: AppTypography.body.copyWith(fontWeight: FontWeight.w800)),
      ]),
    ));
    await tester.pumpAndSettle();
  });

  test('an own food with an unknown protein, carbs or fat (per-100 g AND serving '
      'value both null) is not offered; fiber never hides it', () {
    final own = [
      _own('p', 'Dal Protein', protein: null, proteinStd: null),
      _own('c', 'Dal Carbs', carbs: null, carbsStd: null),
      _own('f', 'Dal Fat', fat: null, fatStd: null),
      _own('b', 'Dal Fiber', fiber: null),
      _own('k', 'Dal Known'),
    ];
    expect(_ids(own).toSet(), {'b', 'k'},
        reason: 'M: protein-only check / carbs-only / fiber hides the food');
  });

  test('the unknown test is macro()\'s: a restored row with per-100 g values and '
      'NO serving values is offered; one with only the serving value is offered; '
      'a known zero is offered (M: either null hides; M: serving value required)',
      () {
    final own = [
      _own('r', 'Dal Restored', proteinStd: null, carbsStd: null, fatStd: null),
      _own('s', 'Dal Serving Only',
          protein: null, carbs: null, fat: null),
      _own('z', 'Dal Zero', protein: 0, proteinStd: 0),
    ];
    expect(_ids(own).toSet(), {'r', 's', 'z'});
  });

  test('hiddenOwnFoodCount counts the left-out foods once per id, newest row '
      'wins, ignores nameless rows and the query, never counts fiber', () {
    final own = [
      _own('p', 'Dal Protein', protein: null, proteinStd: null),
      // An OLDER unknown row of an id whose newest row is known: not counted.
      _own('x', 'Dal Old Unknown',
          protein: null, proteinStd: null, created: '2026-11-01T08:00:00'),
      _own('x', 'Dal Old Unknown',
          created: '2026-11-03T08:00:00'),
      _own('n', '', protein: null, proteinStd: null),
      _own('b', 'Dal Fiber', fiber: null),
    ];
    expect(hiddenOwnFoodCount(own), 1);
    expect(hiddenOwnFoodCount(const []), 0);
    // The query changes what is shown, never the count.
    expect(_ids(own, query: 'zzz'), isEmpty);
    expect(hiddenOwnFoodCount(own), 1);
    // A food already in the plan is left out for THAT reason, not counted
    // (M: excludeIds ignored: the line overstates).
    expect(hiddenOwnFoodCount(own, excludeIds: {'p'}), 0);
    expect(hiddenOwnFoodCount(own, excludeIds: {'other'}), 1);
  });

  testWidgets('the sheet says how many foods are hidden, also with an empty '
      'query, and shows nothing at 0', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Future<void> pump(int hidden) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 700,
            child: DietPlanFoodSearchSheet(
              role: null,
              hiddenCount: hidden,
              search: (q) => const [],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final line = find.byKey(const ValueKey('diet_search_hidden_unknown'));
    await pump(0);
    expect(line, findsNothing, reason: 'M: the line shown at 0');
    await pump(1);
    expect(tester.widget<Text>(line).data,
        '1 of your foods is hidden because some values are unknown');
    await pump(3);
    expect(tester.widget<Text>(line).data,
        '3 of your foods are hidden because some values are unknown');
  });

  test('the Diet chart screen passes the hidden count to the sheet (presence '
      'pin; the behaviour is the tests above)', () {
    final src =
        File('lib/features/nutrition/screens/diet_plan_screen_swap.dart')
            .readAsStringSync();
    expect(
        src,
        contains(
            'hiddenCount: hiddenOwnFoodCount(custom, excludeIds: others.toSet())'),
        reason: 'M: the screen drops the count: the sheet shows no line');
  });
}
