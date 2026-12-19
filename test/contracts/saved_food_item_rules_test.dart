// Programme step 7 (docs/plans/saved-food-values.md): the pure client rules.
//
// Mutants (each reddens a test below): `savedFoodExtrasOf` accepts `quantity_g`
// or `unknown` without a `saved_food_id` (or with a blank one); accepts grams of
// 0, negative, NaN/Infinity or over 10000; reads a wrong-typed value as present;
// `loggedUnknownItemCaption` loses the canonical order or the singular verb;
// `statedByWholeNumber` counts a sign or a word (number-field 3b: "3.5" is
// now a statement, Save stores 4), an empty text or an unchanged text as a
// statement; `unknownAfterStated` removes a field the user did not state.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/services/saved_food_item.dart';

void main() {
  group('savedFoodExtrasOf', () {
    const id = '11111111-1111-4111-8111-111111111111';

    test('a resolved item carries its grams and its unknown marker', () {
      final x = savedFoodExtrasOf({
        'saved_food_id': id,
        'quantity_g': 250,
        'unknown': ['fat', 'protein'],
      });
      expect(x.quantityG, 250.0);
      expect(x.unknown, ['protein', 'fat']);
    });

    test('a stray quantity_g / unknown with no saved_food_id is ignored', () {
      final x = savedFoodExtrasOf({
        'quantity_g': 250,
        'unknown': ['protein'],
      });
      expect(x.quantityG, isNull);
      expect(x.unknown, isEmpty);
    });

    test('a blank or wrong-typed saved_food_id is no saved food', () {
      for (final bad in <Object?>['', '   ', 7, null, true, <String>[]]) {
        final x = savedFoodExtrasOf({
          'saved_food_id': bad,
          'quantity_g': 250,
          'unknown': ['protein'],
        });
        expect(x.quantityG, isNull, reason: '$bad');
        expect(x.unknown, isEmpty, reason: '$bad');
      }
    });

    test('grams outside (0, 10000] or not a finite number read as absent', () {
      for (final bad in <Object?>[
        0,
        -5,
        double.nan,
        double.infinity,
        10001,
        '250',
        null,
      ]) {
        final x = savedFoodExtrasOf({'saved_food_id': id, 'quantity_g': bad});
        expect(x.quantityG, isNull, reason: '$bad');
      }
      expect(
        savedFoodExtrasOf({'saved_food_id': id, 'quantity_g': 10000})
            .quantityG,
        10000.0,
      );
    });

    test('total: a non-map item and a wrong-typed unknown never throw', () {
      expect(savedFoodExtrasOf(null).unknown, isEmpty);
      expect(savedFoodExtrasOf('x').quantityG, isNull);
      expect(
        savedFoodExtrasOf({'saved_food_id': id, 'unknown': 'protein'}).unknown,
        isEmpty,
      );
    });
  });

  group('loggedUnknownItemCaption', () {
    test('canonical order, singular and plural verb', () {
      expect(loggedUnknownItemCaption(['protein']),
          'Protein unknown, counts as 0');
      expect(loggedUnknownItemCaption(['fat', 'protein']),
          'Protein and fat unknown, count as 0');
      expect(loggedUnknownItemCaption(['fat', 'carbs', 'protein']),
          'Protein, carbs and fat unknown, count as 0');
    });

    test('nothing unknown is an empty caption', () {
      expect(loggedUnknownItemCaption(const []), '');
      expect(loggedUnknownItemCaption(['fiber']), '');
    });
  });

  group('statedByWholeNumber', () {
    const initial = {'protein': '', 'carbs': '20', 'fat': ''};

    test('a typed whole number is a statement, in a blank field', () {
      expect(
        statedByWholeNumber(
            initial: initial,
            current: {'protein': '12', 'carbs': '20', 'fat': ''}),
        {'protein'},
      );
    });

    test('a typed 0 is a statement', () {
      expect(
        statedByWholeNumber(
            initial: initial,
            current: {'protein': '0', 'carbs': '20', 'fat': ''}),
        {'protein'},
      );
    });

    test('a statement is exactly what Save would store: a padded number is one, 3.5 is one (Save stores 4), a sign or a word is not', () {
      // Save stores wholeNumberOf(text) ?? 0. Both sides use that one parse
      // (number-field 3b B-pass P2-2: they were int.tryParse vs parseNumberInput).
      for (final padded in [' 5', '5 ', ' 5 ']) {
        expect(wholeNumberOf(padded), 5, reason: 'the parse Save makes');
        expect(
          statedByWholeNumber(
              initial: initial,
              current: {'protein': padded, 'carbs': '20', 'fat': ''}),
          {'protein'},
          reason: 'Save stores 5 for "$padded", so the marker must clear',
        );
      }
      expect(wholeNumberOf('3.5'), 4);
      expect(
        statedByWholeNumber(
            initial: initial,
            current: {'protein': '3.5', 'carbs': '20', 'fat': ''}),
        {'protein'},
        reason: 'Save stores 4 for "3.5", so the marker clears',
      );
      for (final none in ['-5', '1e3', 'Infinity', 'abc', '.']) {
        expect(wholeNumberOf(none), isNull, reason: none);
      }
    });

    test('a sign, garbage, an empty text and an unchanged text are none', () {
      expect(
        statedByWholeNumber(
            initial: initial,
            current: {'protein': '-5', 'carbs': '20', 'fat': 'abc'}),
        isEmpty,
      );
      expect(statedByWholeNumber(initial: initial, current: initial), isEmpty);
    });
  });

  group('unknownAfterStated', () {
    test('removes only the stated fields, keeps the canonical order', () {
      expect(
        unknownAfterStated(['protein', 'carbs', 'fat'], {'carbs'}),
        ['protein', 'fat'],
      );
      expect(unknownAfterStated(['protein'], const <String>{}), ['protein']);
      expect(unknownAfterStated(['protein'], {'protein'}), isEmpty);
    });
  });
}
