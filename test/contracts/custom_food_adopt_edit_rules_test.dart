// test/contracts/custom_food_adopt_edit_rules_test.dart
//
// OI-579 (plan docs/plans/custom-food-adopt-cloud-edit.md v3): the three PURE
// rules behind "a device that holds a food adopts another device's newer edit
// on restore": the comparable content, the edit stamp and the adopt decision.
//
// Mutants (each reddens a test below): the decision ignores one of its six
// inputs (baseline fingerprint, baseline stamp, stored == baseline, stamp now
// == baseline, local == stored, content differs); an absent key is not a null;
// 120 is not 120.0; the unit null is not 'g'; `created_at` or `approved` joins
// the comparison; the stamp is not order-free.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';

bool _adopt({
  String? baselineFp = 'f0',
  String? baselineStamp = 's0',
  String? storedFp = 'f0',
  String? stampNow = 's0',
  String? localFp = 'f0',
  bool contentDiffers = true,
}) =>
    shouldAdoptCloudFood(
      baselineFp: baselineFp,
      baselineStamp: baselineStamp,
      storedFp: storedFp,
      stampNow: stampNow,
      localFp: localFp,
      contentDiffers: contentDiffers,
    );

void main() {
  group('shouldAdoptCloudFood: the truth table', () {
    test('the one adopting row: everything agrees and the content differs',
        () {
      expect(_adopt(), isTrue);
    });
    test('no baseline fingerprint (null or empty): nothing is adopted', () {
      expect(_adopt(baselineFp: null, storedFp: null, localFp: null), isFalse);
      expect(_adopt(baselineFp: '', storedFp: '', localFp: ''), isFalse,
          reason: 'an empty string is not a confirmed state');
    });
    test('no baseline stamp or no stamp now: nothing is adopted', () {
      expect(_adopt(baselineStamp: null), isFalse);
      expect(_adopt(stampNow: null), isFalse);
    });
    test('a push confirmed since the baseline (stored != baseline): no', () {
      expect(_adopt(storedFp: 'f1', localFp: 'f1'), isFalse);
    });
    test('an edit since the baseline (stamp moved), even one that reverted '
        'the fingerprint to the baseline: no (the ABA hole)', () {
      expect(_adopt(stampNow: 's1'), isFalse);
    });
    test('an unpushed local edit (local != stored): no', () {
      expect(_adopt(localFp: 'f9'), isFalse);
      expect(_adopt(localFp: null), isFalse);
    });
    test('the content is equal: no', () {
      expect(_adopt(contentDiffers: false), isFalse);
    });
    test('a cleared index (stored null) with a baseline: no', () {
      expect(_adopt(storedFp: null), isFalse);
    });
  });

  group('normalizedCustomFoodContent', () {
    final local = <String, dynamic>{
      'id': 'a',
      'name': 'Dal',
      'calories_per_100g': 120,
      'protein_per_100g': 5,
      'standard_serving_g': 100,
      'times_logged': 7,
      'submitted_to_db': true,
      'created_at': '2026-11-02T08:00:00.123456',
      'updated_at': 'u',
      'type': 'food',
      'approved': true,
      'is_custom': true,
    };

    test('a cloud row with nulls, doubles and a +00:00 created_at is EQUAL to '
        'the device row it came from (the false-newer regression: raw '
        'fingerprints differ, content does not)', () {
      final cloud = <String, dynamic>{
        'id': 'a',
        'user_id': 'u1',
        'name': 'Dal',
        'calories_per_100g': 120.0,
        'protein_per_100g': 5.0,
        'carbs_per_100g': null,
        'fat_per_100g': null,
        'fiber_per_100g': null,
        'calories_std': null,
        'protein_std': null,
        'carbs_std': null,
        'fat_std': null,
        'standard_serving_desc': null,
        'standard_serving_g': 100.0,
        'weight_unit': null,
        'times_logged': 7,
        'submitted_to_db': true,
        'approved': false,
        'created_at': '2026-11-02T08:00:00.123456+00:00',
      };
      expect(customFoodContentDiffers(local, cloud), isFalse);
    });

    test('a numeric String equals the number (like the writer\'s _numOrNull)',
        () {
      expect(
          customFoodContentDiffers(
              {...local, 'calories_per_100g': '120'}, {...local}),
          isFalse);
    });

    test('the nine value columns are exactly these (the push projection '
        'iterates the same list: dropping one loses it from the push AND the '
        'adoption)', () {
      expect(kCustomFoodValueKeys, [
        'calories_per_100g',
        'protein_per_100g',
        'carbs_per_100g',
        'fat_per_100g',
        'fiber_per_100g',
        'calories_std',
        'protein_std',
        'carbs_std',
        'fat_std',
      ]);
      for (final k in kCustomFoodValueKeys) {
        expect(customFoodContentDiffers(local, {...local, k: 7}), isTrue,
            reason: k);
      }
    });

    test('a real change in any compared column is a difference', () {
      for (final e in <String, Object?>{
        'name': 'Dal Fry',
        'calories_per_100g': 121,
        'protein_per_100g': null,
        'carbs_per_100g': 3,
        'standard_serving_g': 150,
        'standard_serving_desc': 'bowl',
        'weight_unit': 'ml',
        'times_logged': 8,
        'submitted_to_db': false,
      }.entries) {
        expect(customFoodContentDiffers(local, {...local, e.key: e.value}),
            isTrue,
            reason: e.key);
      }
    });

    test('created_at, approved, updated_at, type, id and a local-only key are '
        'NOT compared', () {
      expect(
          customFoodContentDiffers(local, {
            ...local,
            'created_at': 'other',
            'approved': false,
            'updated_at': 'other',
            'type': 'x',
            'id': 'b',
            'is_custom': false,
          }),
          isFalse);
    });

    test('the unit: null, absent and "g" are grams, "ml" differs', () {
      expect(
          customFoodContentDiffers(
              {...local, 'weight_unit': 'g'}, {...local, 'weight_unit': null}),
          isFalse);
      expect(
          customFoodContentDiffers({...local, 'weight_unit': 'ml'}, {...local}),
          isTrue);
    });
  });

  group('adoptedCustomFoodRow', () {
    test('the cloud content lands, a cloud null as a PRESENT null, and the '
        'identity of the device row stays', () {
      final local = <String, dynamic>{
        'id': 'a',
        'name': 'Dal',
        'calories_per_100g': 120,
        'protein_per_100g': 5,
        'type': 'food',
        'approved': true,
        'created_at': 'c',
        'updated_at': 'u',
        'is_custom': true,
      };
      final out = adoptedCustomFoodRow(local, {
        'id': 'a',
        'name': 'Dal Fry',
        'calories_per_100g': 150.0,
        'protein_per_100g': null,
        'weight_unit': 'ml',
        'created_at': 'other',
        'approved': false,
        'updated_at': 'other',
      });
      expect(out['name'], 'Dal Fry');
      expect(out['calories_per_100g'], 150.0);
      expect(out.containsKey('protein_per_100g'), isTrue);
      expect(out['protein_per_100g'], isNull);
      expect(out['weight_unit'], 'ml');
      expect(out['id'], 'a');
      expect(out['type'], 'food');
      expect(out['approved'], isTrue);
      expect(out['created_at'], 'c');
      expect(out['updated_at'], 'u');
      expect(out['is_custom'], isTrue);
    });
    test('a cloud unit that is not ml is stored as g (the writer\'s words)',
        () {
      expect(adoptedCustomFoodRow({}, {'weight_unit': null})['weight_unit'],
          'g');
      expect(adoptedCustomFoodRow({}, {'weight_unit': 'x'})['weight_unit'],
          'g');
    });
  });

  group('customFoodEditStamp', () {
    test('order-free over the keys and moves with any updated_at', () {
      expect(
          customFoodEditStamp([
            {'updated_at': 'b'},
            {'updated_at': 'a'}
          ]),
          customFoodEditStamp([
            {'updated_at': 'a'},
            {'updated_at': 'b'}
          ]));
      expect(customFoodEditStamp([{'updated_at': 'a'}]),
          isNot(customFoodEditStamp([{'updated_at': 'b'}])));
      expect(customFoodEditStamp([{}]), '');
    });
  });
}
