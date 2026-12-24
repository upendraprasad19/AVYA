// The amount of a logged food in words ("2 rotis"), plan
// docs/plans/food-amount-text.md, task 1: the one rule that cleans it, and the
// item that carries it.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/logged_amount_rules.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';

FoodItem _roti({String? amount}) => FoodItem(
      name: 'Roti',
      quantityG: 100,
      calories: 200,
      protein: 6,
      carbs: 40,
      fat: 1,
      fiber: 4,
      amountText: amount,
    );

String _chr(int code) => String.fromCharCode(code);

void main() {
  group('cleanAmountText', () {
    test('keeps what the AI said, spaces tidied', () {
      expect(cleanAmountText('2 rotis'), '2 rotis');
      expect(cleanAmountText('  2 \n  rotis\t'), '2 rotis');
      expect(cleanAmountText('${_chr(0xBD)} cup'), '${_chr(0xBD)} cup');
      expect(cleanAmountText('आधा कप'), 'आधा कप');
      expect(cleanAmountText('250 ml'), '250 ml');
      expect(cleanAmountText('12 servings'), '12 servings');
      expect(cleanAmountText('2 naan'), '2 naan');
      expect(cleanAmountText('0.5 plate'), '0.5 plate');
    });

    test('drops what is no text or says nothing', () {
      for (final v in <Object?>[
        null, 2, 2.5, true, const ['2 rotis'], const {'q': '2'}, '', '   ',
        '1 serving', '1 Serving', '1  serving', '1 serving (estimated)',
        '-', '~ ',
        '1 serving.', '1.0 serving', 'one serving', 'serving', '0',
        'N/A', 'n/a', 'NA', 'None', 'null', 'unknown', 'Not specified',
        _chr(0x200B), // invisible, and not a space for trim()
        _chr(0x2800), // an empty braille cell
      ]) {
        expect(cleanAmountText(v), isNull, reason: '$v');
      }
    });

    test('drops what Postgres refuses in a jsonb value, or the whole meal slot '
        'would never be backed up', () {
      expect(cleanAmountText('2${_chr(0)} rotis'), isNull);
      expect(cleanAmountText('2 rotis${_chr(0x1B)}'), isNull);
      expect(cleanAmountText('2 rotis ${_chr(0xD83C)}'), isNull);
      expect(cleanAmountText('${_chr(0xDF5E)}2 rotis'), isNull);
      // A whole emoji is fine.
      expect(cleanAmountText('2 ${String.fromCharCode(0x1F35E)}'),
          '2 ${String.fromCharCode(0x1F35E)}');
    });

    test('at most 40 characters, counted after the spaces are tidied', () {
      final fits = 'a' * 40;
      expect(cleanAmountText(fits), fits);
      expect(cleanAmountText('${fits}a'), isNull);
      final emoji = String.fromCharCode(0x1F35E);
      expect(cleanAmountText('2 ${emoji * 38}'), '2 ${emoji * 38}',
          reason: 'characters, not the halves they are stored in');
      expect(cleanAmountText('${'a' * 19}${' ' * 7}${'b' * 19}'),
          '${'a' * 19} ${'b' * 19}');
    });
  });

  test('a number as an amount: more than nothing, at most two decimals', () {
    for (final (n, text) in <(num, String?)>[
      (2, '2'), (2.0, '2'), (1.5, '1.5'), (0.25, '0.25'), (0.75, '0.75'),
      (33.333, '33.33'), (0, null), (-1, null), (0.001, null),
      (double.infinity, null), (double.nan, null),
    ]) {
      expect(amountTextOf(n), text, reason: '$n');
    }
  });

  group('FoodItem', () {
    test('an item without an amount is the same map as before', () {
      expect(_roti().toMap().keys, [
        'name', 'quantity_g', 'calories', 'protein', 'carbs', 'fat', 'fiber',
      ]);
      expect(FoodItem.fromMap(_roti().toMap()).amountText, isNull);
    });

    test('the amount goes through a map and back', () {
      final m = _roti(amount: '2 rotis').toMap();
      expect(m[kItemAmountKey], '2 rotis');
      expect(FoodItem.fromMap(m).amountText, '2 rotis');
    });

    test('it is cleaned on the way in and on the way out', () {
      final junk = 'x' * 300;
      expect(_roti(amount: junk).toMap().containsKey(kItemAmountKey), isFalse);
      expect(
          FoodItem.fromMap({..._roti().toMap(), kItemAmountKey: junk})
              .amountText,
          isNull);
      expect(
          FoodItem.fromMap({..._roti().toMap(), kItemAmountKey: 7}).amountText,
          isNull);
    });

    test('it is a label: the key of the meal does not know it', () {
      String key(FoodItem i) => NutritionWriteService.computeLogKey(
          istDate: DateTime.utc(2026, 12, 24, 6),
          mealType: 'lunch',
          items: [i]);
      expect(key(_roti(amount: '2 rotis')), key(_roti()));
    });
  });

  test('the two key names are stored data: they never change', () {
    expect(kItemAmountKey, 'amount_text');
    expect(kEntryCloudItemAmountKey, 'qi');
  });
}
