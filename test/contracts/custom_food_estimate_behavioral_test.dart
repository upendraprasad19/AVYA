// test/contracts/custom_food_estimate_behavioral_test.dart
//
// Programme step 6c (plan docs/plans/custom-food-ai-estimate.md, E1): the pure
// rules of "Estimate with AI". The reply of `food_text_analysis` has NO server
// normaliser, so every untrusted shape is a fixture here; every value the rules
// keep must be saveable (`customFoodValidationError` accepts it).
//
// Mutants (each reddens a test below): a private limit copy instead of the
// shared constants, "first item only", the every-item rule dropped, a string
// number parsed, no clamp, rounding after the range test, the energy or sum
// check removed, the request text without the unit / the calories / the
// sanitising, `shouldFillMacros` with the denominator swapped.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/features/nutrition/services/custom_food_estimate.dart';
import 'package:icanbefitter/features/nutrition/widgets/custom_food_sheet.dart'
    show customFoodValidationError;

Map<String, Object?> item(
        {Object? calories = 100,
        Object? protein = 5,
        Object? carbs = 15,
        Object? fat = 2,
        Object? fiber = 1}) =>
    {
      'name': 'x',
      'quantity': '1',
      'calories': calories,
      'protein': protein,
      'carbs': carbs,
      'fat': fat,
      'fiber': fiber,
    };

Map<String, Object?> reply(List<Object?> items) =>
    {'meal_name': 'm', 'items': items};

void main() {
  group('estimateRequestText', () {
    test('exact strings for g, ml and a fractional amount', () {
      expect(
          estimateRequestText(
              name: 'Dal', servingDesc: '1 bowl', amount: 150, unit: 'g'),
          'Dal (1 bowl, 150 g)');
      expect(
          estimateRequestText(
              name: 'Probe Coffee',
              servingDesc: '1 cup',
              amount: 250,
              unit: 'ml'),
          'Probe Coffee (1 cup, 250 ml)');
      expect(
          estimateRequestText(
              name: 'Dal', servingDesc: '1 bowl', amount: 250.5, unit: 'g'),
          'Dal (1 bowl, 250.5 g)');
      expect(
          estimateRequestText(
              name: 'Dal', servingDesc: '', amount: 100, unit: 'oz'),
          'Dal (1 serving, 100 g)',
          reason: 'an empty description reads 1 serving; an odd unit reads g');
    });

    test('known calories above 0 are appended; 0, null and NaN are not', () {
      String t(double? k) => estimateRequestText(
          name: 'Dal',
          servingDesc: '1 bowl',
          amount: 150,
          unit: 'g',
          knownCalories: k);
      expect(t(240), 'Dal (1 bowl, 150 g), about 240 kcal');
      expect(t(240.46), 'Dal (1 bowl, 150 g), about 240.5 kcal');
      expect(t(0), 'Dal (1 bowl, 150 g)');
      expect(t(null), 'Dal (1 bowl, 150 g)');
      expect(t(double.nan), 'Dal (1 bowl, 150 g)');
    });

    test('control characters, quotes, brackets and length are sanitised', () {
      expect(
          estimateRequestText(
              name: 'Mom\'s "special"\n dal (v2) [x]',
              servingDesc: 'a\tb',
              amount: 100,
              unit: 'g'),
          'Moms special dal v2 x (a b, 100 g)');
      final long = estimateRequestText(
          name: 'a' * 6000, servingDesc: 'b' * 500, amount: 100, unit: 'g');
      expect(long.length, 80 + 2 + 40 + 2 + 5 + 1,
          reason: 'name 80, " (", desc 40, ", ", "100 g", ")"');
    });
  });

  group('parseEstimate', () {
    test('sums every item; one decimal; carries the amount', () {
      final e = parseEstimate(
          reply([
            item(calories: 100.04, protein: 5.04, carbs: 10, fat: 1, fiber: 1),
            item(calories: 50, protein: 2.5, carbs: 5, fat: 1, fiber: 0.5),
          ]),
          amount: 150)!;
      expect(e.amount, 150);
      expect(e.calories, 150);
      expect(e.protein, 7.5);
      expect(e.carbs, 15);
      expect(e.fat, 2);
      expect(e.fiber, 1.5);
    });

    test('a field missing in the SECOND item is null; the others still sum',
        () {
      final e = parseEstimate(
          reply([
            item(),
            item(fiber: null),
          ]),
          amount: 200)!;
      expect(e.fiber, isNull, reason: 'first-item-only would give 1');
      expect(e.protein, 10);
      expect(e.calories, 200);
      final missingKey = item()..remove('carbs');
      expect(parseEstimate(reply([item(), missingKey]), amount: 200)!.carbs,
          isNull);
    });

    test('a string number, a negative, NaN and a non-map item are unknown', () {
      expect(parseEstimate(reply([item(protein: '25')]), amount: 100)!.protein,
          isNull);
      expect(parseEstimate(reply([item(fat: -1)]), amount: 100)!.fat, isNull);
      expect(
          parseEstimate(reply([item(carbs: double.nan)]), amount: 100)!.carbs,
          isNull);
      final e = parseEstimate(reply([item(), 'banana']), amount: 100);
      expect(e, isNull, reason: 'a non-map item poisons calories too');
    });

    test('calories: missing, zero, negative or a string make the whole result '
        'null (a zero-calorie food gets no estimate)', () {
      expect(parseEstimate(reply([item(calories: 0)]), amount: 100), isNull);
      expect(parseEstimate(reply([item(calories: null)]), amount: 100), isNull);
      expect(parseEstimate(reply([item(calories: '90')]), amount: 100), isNull);
      expect(parseEstimate(reply([item(calories: -5)]), amount: 100), isNull);
      expect(parseEstimate(reply([item(calories: 0.04)]), amount: 100), isNull,
          reason: 'rounds to 0 before the range test');
    });

    test('shapes: a JSON String body, a root list, no items, an empty list, '
        'items not a list, garbage', () {
      expect(
          parseEstimate(
              '{"meal_name":"m","items":[{"calories":90,"protein":3,"carbs":10,"fat":2,"fiber":1}]}',
              amount: 100)!
              .calories,
          90);
      expect(parseEstimate([item()], amount: 100), isNull);
      expect(parseEstimate({'meal_name': 'm'}, amount: 100), isNull);
      expect(parseEstimate(reply([]), amount: 100), isNull);
      expect(parseEstimate({'items': 'nope'}, amount: 100), isNull);
      expect(parseEstimate('not json', amount: 100), isNull);
      expect(parseEstimate(null, amount: 100), isNull);
    });

    test('an unusable amount is null (no division)', () {
      for (final a in [0.0, -1.0, 10001.0, double.nan, double.infinity]) {
        expect(parseEstimate(reply([item()]), amount: a), isNull, reason: '$a');
      }
    });

    test('huge and non-finite numbers never throw and never fill', () {
      expect(parseEstimate(reply([item(calories: 1e308)]), amount: 100),
          isNull);
      expect(
          parseEstimate(reply([item(calories: double.infinity)]), amount: 100),
          isNull);
      expect(parseEstimate(reply([item(calories: 99999)]), amount: 100), isNull,
          reason: 'per-100 above the sheet calorie limit');
      final e = parseEstimate(reply([item(protein: 1e308)]), amount: 100)!;
      expect(e.protein, isNull);
    });

    test('per-100 limits are the sheet\'s: fiber 60 per 100 g drops, 50 stays',
        () {
      expect(parseEstimate(reply([item(fiber: 60)]), amount: 100)!.fiber,
          isNull);
      expect(parseEstimate(reply([item(fiber: 50)]), amount: 100)!.fiber, 50);
      expect(kCustomFoodFiberPer100Max, 50);
    });

    test('a 2 g spice serving: values are per serving, limits per 100', () {
      // 6 kcal / 1 g protein / 1 g carbs / 0 fat for 2 g is 300 / 50 / 50 / 0
      // per 100 g: real, inside every limit.
      final e = parseEstimate(
          reply([item(calories: 6, protein: 1, carbs: 1, fat: 0, fiber: 0.5)]),
          amount: 2)!;
      expect(e.calories, 6);
      expect(e.protein, 1);
    });

    test('set-level checks drop ALL macros: sum above 105 and energy above '
        '1.4 x calories; fiber and calories survive', () {
      // 60 + 40 + 20 = 120 per 100 g: impossible.
      var e = parseEstimate(
          reply([item(calories: 400, protein: 60, carbs: 40, fat: 20)]),
          amount: 100)!;
      expect([e.protein, e.carbs, e.fat], [null, null, null]);
      expect(e.calories, 400);
      expect(e.fiber, 1);
      // 25 / 3 / 2 with 20 kcal: energy 4*25 + 4*3 + 9*2 = 130 > 28.
      e = parseEstimate(
          reply([item(calories: 20, protein: 25, carbs: 3, fat: 2)]),
          amount: 100)!;
      expect([e.protein, e.carbs, e.fat], [null, null, null]);
      // Honest values stay: 400 kcal, 20/50/15: energy 4*20+4*50+9*15 = 415.
      e = parseEstimate(
          reply([item(calories: 400, protein: 20, carbs: 50, fat: 15)]),
          amount: 100)!;
      expect([e.protein, e.carbs, e.fat], [20, 50, 15]);
      // Oil: 900 kcal, 100 g fat per 100 g.
      e = parseEstimate(
          reply([item(calories: 884, protein: 0, carbs: 0, fat: 100, fiber: 0)]),
          amount: 100)!;
      expect(e.fat, 100);
      expect(e.calories, 884);
    });

    test('every fill is saveable: per-100 passes the sheet validator', () {
      final fixtures = <(Object?, double)>[
        (reply([item()]), 100),
        (reply([item(calories: 7, protein: 0.5, carbs: 1, fat: 0.1)]), 150),
        (reply([item(calories: 2, protein: 0, carbs: 0.4, fat: 0, fiber: 0)]), 250),
        (reply([item(), item(calories: 300, protein: 20, carbs: 30, fat: 10)]), 400),
        (reply([item(fiber: 60)]), 100),
        (reply([item(calories: 6, protein: 1, carbs: 1, fat: 0)]), 2),
        (reply([item(calories: 884, protein: 0, carbs: 0, fat: 100, fiber: 0)]), 100),
      ];
      for (final (data, amount) in fixtures) {
        final e = parseEstimate(data, amount: amount);
        expect(e, isNotNull);
        double? p100(double? v) => perHundredFromServing(v, amount);
        expect(
            customFoodValidationError(
              calories: p100(e!.calories)!,
              protein: p100(e.protein),
              carbs: p100(e.carbs),
              fat: p100(e.fat),
              fiber: p100(e.fiber),
              servingG: amount,
            ),
            isNull,
            reason: '$data at $amount');
      }
    });
  });

  group('shouldFillMacros (against the KNOWN number, per 100)', () {
    bool f(double? known, double ai) =>
        shouldFillMacros(knownCaloriesPer100: known, aiCaloriesPer100: ai);

    test('no known calories fills', () {
      expect(f(null, 500), isTrue);
      expect(f(0, 500), isTrue);
      expect(f(-3, 500), isTrue);
    });

    test('25 % is the edge, measured against the known number', () {
      expect(f(100, 125), isTrue, reason: '0.25 exactly fills');
      expect(f(100, 126), isFalse,
          reason: 'swapped denominator would give 0.206 and fill');
      expect(f(125, 100), isTrue, reason: '20 % of 125');
      expect(f(80, 100), isTrue, reason: '25 % of 80');
      expect(f(79, 100), isFalse);
      expect(f(100, 74), isFalse);
      expect(f(100, 75), isTrue);
    });

    test('a non-finite AI number never fills against known calories', () {
      expect(f(100, double.nan), isFalse);
    });
  });

  group('the name in the request text (B-pass, seat B)', () {
    test('a name with nothing left after cleaning is not usable', () {
      expect(estimateNameUsable('()'), isFalse);
      expect(estimateNameUsable(' "[]" '), isFalse);
      expect(estimateNameUsable('\u200B\u202E'), isFalse,
          reason: 'zero-width and bidi characters are not a name');
      expect(estimateNameUsable('Dal'), isTrue);
    });

    test('invisible characters are removed from a usable name', () {
      final text = estimateRequestText(
          name: 'D\u200Bal\u202E',
          servingDesc: '1 cup',
          amount: 100,
          unit: 'g');
      expect(text, 'Dal (1 cup, 100 g)');
    });

    test('the cut never splits a surrogate pair', () {
      // 79 letters, then an emoji (two UTF-16 units) across the 80 limit.
      final name = '${'a' * 79}\u{1F35B}';
      final text = estimateRequestText(
          name: name, servingDesc: 'x', amount: 1, unit: 'g');
      for (final u in text.codeUnits) {
        expect(u >= 0xD800 && u <= 0xDFFF, isFalse,
            reason: 'M: a lone surrogate half was sent');
      }
    });
  });
}
