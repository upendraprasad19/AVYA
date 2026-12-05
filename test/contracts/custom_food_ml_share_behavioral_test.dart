// test/contracts/custom_food_ml_share_behavioral_test.dart
//
// Programme step 6e (plan docs/plans/custom-food-ml-share.md, OI-590): a food or
// drink measured in ml can be shared for community review, and the review list
// names the unit. The pure rules (`customFoodShareable` with `unitSent`,
// `customFoodReviewSubtitle`) and the ONE writer (`upsertCustomFood`, create and
// edit, the real writer on real Hive reading the stored row back).
//
// Cells that CHANGE with step 6e (each reddens when the ml term is restored):
// an unshared ml food with the toggle on is submitted (create and edit); an
// UNTOUCHED pending ml row (a restored row or one from a pre-6b build) stays
// submitted. Cells that do NOT change (REGRESSION GUARDS, labelled: they pass
// before and after, their mutant is `customFoodContentChanged` ignoring the
// unit): a pending food edited g to ml or ml to g is withdrawn.
// Cells owned by the engaged `disable_custom_food_unit` switch (plan 2.3b):
// an engaged EDIT of a stored ml row is not shareable (`unitSent: unitOn`;
// mutant: `unitSent` true at the edit call); an engaged CREATE of an ml choice
// stores a grams row (no unit key) and is NOT shared (B-pass fold: the Switch is
// enabled for ml now, so the cell is reachable; mutant: no `unitSent` at the
// create call).
//
// Mutants (each reddens a test below): the ml term back in `customFoodShareable`;
// `unitSent` ignored at either writer call; the review subtitle reading the wrong key / printing grams
// for an absent key / dropping the unit; a present null key printing ml.
//
// A plain test(), not testWidgets (real file I/O hangs inside a testWidgets).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';

import '../helpers/hive_test_setup.dart';

const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _unitSwitch = 'disable_custom_food_unit';

Map<String, dynamic> _row(String key) => Map<String, dynamic>.from(
    HiveService.instance.customBox.get(key) as Map);

String _soleKey() => HiveService.instance.customBox.keys
    .whereType<String>()
    .singleWhere((k) => k.startsWith('custom_food_'));

Map<String, dynamic> _stored({
  Object? unit = _absent,
  bool submitted = false,
  num? protein = 2,
}) =>
    {
      'id': _idA,
      'user_id': kTestUserId,
      'name': 'Probe Coffee',
      'calories_per_100g': 40,
      'protein_per_100g': protein,
      'carbs_per_100g': 5,
      'fat_per_100g': 1,
      'fiber_per_100g': 0,
      'standard_serving_desc': '1 cup',
      'standard_serving_g': 250,
      'calories_std': 100,
      'protein_std': 5,
      'carbs_std': 13,
      'fat_std': 3,
      'times_logged': 0,
      'approved': false,
      'submitted_to_db': submitted,
      'created_at': '2026-11-02T08:00:00+00:00',
      if (!identical(unit, _absent)) 'weight_unit': unit,
    };
const Object _absent = Object();

Future<WriteResult> _edit({String? unit, bool share = false}) =>
    NutritionWriteService.instance.upsertCustomFood(
      id: _idA,
      name: 'Probe Coffee',
      caloriesPer100g: 40,
      proteinPer100g: 2,
      carbsPer100g: 5,
      fatPer100g: 1,
      fiberPer100g: 0,
      servingDesc: '1 cup',
      servingG: 250,
      submittedToDb: share,
      servingUnit: unit,
    );

Future<WriteResult> _create({String? unit, bool share = false}) =>
    NutritionWriteService.instance.upsertCustomFood(
      name: 'Probe Coffee',
      caloriesPer100g: 40,
      proteinPer100g: 2,
      carbsPer100g: 5,
      fatPer100g: 1,
      fiberPer100g: 0,
      servingDesc: '1 cup',
      servingG: 250,
      submittedToDb: share,
      servingUnit: unit,
    );

void main() {
  group('pure rules', () {
    test('an ml row is shareable when complete; an unknown macro still blocks '
        '(M: the ml term is back; M: the unknown rule dropped with it)', () {
      expect(customFoodShareable(_stored(unit: 'ml')), isTrue);
      // The client also accepts a serving value as "known", so blank both.
      Map<String, dynamic> blank(String unit) =>
          {..._stored(unit: unit, protein: null), 'protein_std': null};
      expect(customFoodShareable(blank('ml')), isFalse);
      expect(customFoodShareable(blank('g')), isFalse);
    });

    test('unitSent false refuses ONLY an ml row (M: unitSent ignored; M: it '
        'refuses g too)', () {
      expect(customFoodShareable(_stored(unit: 'ml'), unitSent: false), isFalse);
      expect(customFoodShareable(_stored(unit: 'ml'), unitSent: true), isTrue);
      expect(customFoodShareable(_stored(unit: 'g'), unitSent: false), isTrue);
      expect(customFoodShareable(_stored(), unitSent: false), isTrue,
          reason: 'a row with no unit key is grams');
    });

    test('the review subtitle names the unit by the one rule (M: wrong key; '
        'M: the absent key prints grams; M: the unit is dropped)', () {
      String s(Map m) => customFoodReviewSubtitle(m);
      expect(s({'calories_per_100g': 40, 'protein_per_100g': 2, 'weight_unit': 'ml'}),
          '40 kcal/100ml · 2g protein');
      expect(s({'calories_per_100g': 40, 'protein_per_100g': 2, 'weight_unit': 'g'}),
          '40 kcal/100g · 2g protein');
      // The deployed function after the redeploy sends the key with a null for
      // a pre-6b row: grams.
      expect(s({'calories_per_100g': 40, 'protein_per_100g': 2, 'weight_unit': null}),
          '40 kcal/100g · 2g protein');
      // Any other stored value is grams, as everywhere else.
      expect(s({'calories_per_100g': 40, 'protein_per_100g': 2, 'weight_unit': 'oz'}),
          '40 kcal/100g · 2g protein');
      // An Edge Function that has not been redeployed sends no key: no unit is
      // invented (never "100g" for a drink).
      final absent = s({'calories_per_100g': 40, 'protein_per_100g': 2});
      expect(absent, '40 kcal per 100 g or ml · 2g protein');
      expect(absent, isNot(contains('100g')));
      expect(absent, isNot(contains('100ml')));
      // Decimals print as sent; a missing number prints ? as it always did.
      expect(s({'calories_per_100g': 41.5, 'protein_per_100g': null, 'weight_unit': 'ml'}),
          '41.5 kcal/100ml · ?g protein');
      expect(s({'weight_unit': 'g'}), '? kcal/100g · ?g protein');
    });
  });

  group('the one writer', () {
    late Directory tempDir;
    setUp(() async => tempDir = await setUpHiveForTests());
    tearDown(() async => tearDownHiveForTests(tempDir));

    test('a NEW ml food with the toggle on is stored SUBMITTED with its unit '
        '(M: the ml term is back)', () async {
      expect((await _create(unit: 'ml', share: true)).success, isTrue);
      final row = _row(_soleKey());
      expect(row['weight_unit'], 'ml');
      expect(row['submitted_to_db'], isTrue);
    });

    test('an UNSHARED stored ml food edited with the toggle on is submitted '
        '(M: the ml term is back)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml'));
      expect((await _edit(unit: 'ml', share: true)).success, isTrue);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
    });

    test('an UNTOUCHED PENDING ml row (restored, or from a pre-6b build) '
        'stays submitted: the behaviour change of step 6e (M: the ml term is '
        'back, so the save withdraws it)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml', submitted: true));
      expect((await _edit(unit: 'ml')).success, isTrue);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
    });

    test('REGRESSION GUARD (passes before and after step 6e): a PENDING shared '
        'food edited g to ml, and ml to g, is withdrawn because the unit is a '
        'content change (M: contentChanged ignores the unit)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'g', submitted: true));
      await _edit(unit: 'ml');
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse);

      await HiveService.instance.customBox.clear();
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml', submitted: true));
      await _edit(unit: 'g');
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse);
    });

    test('a food with a blank macro is never shared, ml or g (the unknown '
        'rule is independent of the unit)', () async {
      final r = await NutritionWriteService.instance.upsertCustomFood(
        name: 'Blank Drink',
        caloriesPer100g: 40,
        proteinPer100g: null,
        carbsPer100g: 5,
        fatPer100g: 1,
        servingDesc: '1 cup',
        servingG: 250,
        submittedToDb: true,
        servingUnit: 'ml',
      );
      expect(r.success, isTrue);
      expect(_row(_soleKey())['submitted_to_db'], isFalse);
    });
  });

  group('the engaged unit switch (plan 2.3b)', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await setUpHiveForTests();
      await HiveService.instance.configBox.put(_unitSwitch, true);
    });
    tearDown(() async => tearDownHiveForTests(tempDir));

    test('an engaged EDIT of a stored ml food is NOT shared and an untouched '
        'PENDING ml row is withdrawn: its unit would reach the cloud as grams '
        '(M: `unitSent` true at the edit call)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml'));
      expect((await _edit(unit: 'ml', share: true)).success, isTrue);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse);
      expect(_row('custom_food_$_idA')['weight_unit'], 'ml');

      await HiveService.instance.customBox.clear();
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml', submitted: true));
      expect((await _edit(unit: 'ml')).success, isTrue);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse);
    });

    test('an engaged edit of a stored g food is shared as before', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'g'));
      expect((await _edit(unit: 'g', share: true)).success, isTrue);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
    });

    test('an engaged CREATE of an ml choice stores a GRAMS row (no unit key) '
        'and is NOT shared: a drink marked ml must not go to review as grams '
        '(M: no `unitSent` at the create call)', () async {
      expect((await _create(unit: 'ml', share: true)).success, isTrue);
      final row = _row(_soleKey());
      expect(row.containsKey('weight_unit'), isFalse);
      expect(row['submitted_to_db'], isFalse);
      expect(customFoodServingUnit(row), 'g');
    });

    test('an engaged CREATE of a g food is shared as before', () async {
      expect((await _create(unit: 'g', share: true)).success, isTrue);
      expect(_row(_soleKey())['submitted_to_db'], isTrue);
      await HiveService.instance.customBox.clear();
      expect((await _create(share: true)).success, isTrue,
          reason: 'no servingUnit at all = grams');
      expect(_row(_soleKey())['submitted_to_db'], isTrue);
    });
  });
}
