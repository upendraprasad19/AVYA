// test/contracts/custom_food_values_behavioral_test.dart
//
// Programme step 6a (OI-558 item 2, plan docs/plans/custom-food-values.md): the
// values of a custom food are entered for ONE serving and stored per 100 g; a
// BLANK value is UNKNOWN (null), never 0. The pure rules in
// `custom_food_rules.dart` and the one writer, `upsertCustomFood`.
//
// Mutants (each reddens a test below; the diagnose records the run): the
// conversion multiplies instead of divides; no rounding; `round()` for
// `roundToDouble`; the weight guard removed; a typed Infinity not rejected; the
// seed text rounds to more than one decimal; `customFoodValueKnown` ignores the
// serving value / reads fiber / reads std for fiber; `customFoodShareable`
// requires fiber / ignores calories; `customFoodContentChanged` folds null to 0
// (W3) / ignores `nullIsZero` / reads a stored weight of 0 as 0; the std fields
// drop an unknown key or turn it into 0; the writer coerces an unknown to 0 or
// stores no key; the share toggle ignored for an unknown; an approved + submitted
// food withdrawn; a submitted unshared-fiber food withdrawn; the engaged switch
// not read (coerce / contentChanged).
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
const _switch = 'disable_custom_food_unknown_values';

Map<String, dynamic> _row(String key) => Map<String, dynamic>.from(
    HiveService.instance.customBox.get(key) as Map);

String _soleKey() => HiveService.instance.customBox.keys
    .whereType<String>()
    .singleWhere((k) => k.startsWith('custom_food_'));

/// A shared (or approved) food as the cloud restore writes it.
Map<String, dynamic> _stored({
  num? protein = 6,
  num? fiber = 1,
  bool submitted = false,
  bool approved = false,
  num servingG = 200,
}) =>
    {
      'id': _idA,
      'user_id': kTestUserId,
      'name': 'Probe Dal',
      'calories_per_100g': 150,
      'protein_per_100g': protein,
      'carbs_per_100g': 18,
      'fat_per_100g': 5,
      'fiber_per_100g': fiber,
      'standard_serving_desc': '1 bowl',
      'standard_serving_g': servingG,
      'calories_std': 300,
      'protein_std': protein == null ? null : (protein * 2).round(),
      'carbs_std': 36,
      'fat_std': 10,
      'times_logged': 0,
      'approved': approved,
      'submitted_to_db': submitted,
      'created_at': '2026-11-02T08:00:00+00:00',
    };

Future<WriteResult> _edit({
  double? protein = 6,
  double? fiber = 1,
  bool share = false,
}) =>
    NutritionWriteService.instance.upsertCustomFood(
      id: _idA,
      name: 'Probe Dal',
      caloriesPer100g: 150,
      proteinPer100g: protein,
      carbsPer100g: 18,
      fatPer100g: 5,
      fiberPer100g: fiber,
      servingDesc: '1 bowl',
      servingG: 200,
      submittedToDb: share,
    );

void main() {
  group('pure rules', () {
    test('a blank, a lone dot and spaces are unknown; 0 and 0.0 are KNOWN zeros',
        () {
      expect(parseCustomFoodNumber(''), isNull);
      expect(parseCustomFoodNumber('   '), isNull);
      expect(parseCustomFoodNumber('.'), isNull);
      expect(parseCustomFoodNumber('0'), 0.0);
      expect(parseCustomFoodNumber('0.0'), 0.0);
      expect(parseCustomFoodNumber('5.'), 5.0);
      expect(parseCustomFoodNumber('12.5'), 12.5);
    });

    test('perHundredFromServing divides by the serving, at a weight other than '
        '100 (M: multiply; M: no conversion)', () {
      expect(perHundredFromServing(9, 30), 30.0);
      expect(perHundredFromServing(50.1, 150), 33.4);
      expect(perHundredFromServing(10, 250), 4.0);
      expect(perHundredFromServing(null, 150), isNull);
      expect(perHundredFromServing(0, 150), 0.0,
          reason: 'a typed 0 is a known zero, not unknown');
    });

    test('the result is rounded to 4 decimals with no float noise (M: no '
        'rounding)', () {
      // 12.3 * 100 / 150 is 8.200000000000001 in doubles.
      expect(perHundredFromServing(12.3, 150), 8.2);
      expect(perHundredFromServing(5, 3000), 0.1667);
    });

    test('a weight outside 1..10000 or not finite, and a typed value that is '
        'negative, not finite or above the maximum, THROW before any division '
        '(M: guards removed)', () {
      for (final w in [0.0, 0.5, 10001.0, double.nan, double.infinity, -5.0]) {
        expect(() => perHundredFromServing(5, w), throwsArgumentError,
            reason: 'weight $w');
      }
      for (final t in [
        -1.0,
        double.infinity,
        double.nan,
        kCustomFoodTypedMax + 1
      ]) {
        expect(() => perHundredFromServing(t, 100), throwsArgumentError,
            reason: 'typed $t');
      }
      // The bounds themselves are fine.
      expect(perHundredFromServing(1, 1), 100.0);
      expect(perHundredFromServing(1, 10000), 0.01);
    });

    test('servingTextFor: ONE decimal, no trailing .0, empty for unknown or a '
        'bad weight (M: 3 decimals: the formatter would cut the seed)', () {
      expect(servingTextFor(33.37, 150), '50.1');
      expect(servingTextFor(12.3, 30), '3.7');
      expect(servingTextFor(12.3, 7), '0.9');
      expect(servingTextFor(50, 100), '50');
      expect(servingTextFor(55, 200), '110');
      expect(servingTextFor(null, 100), '');
      expect(servingTextFor(10, 0), '');
      expect(servingTextFor(10, double.nan), '');
      // Idempotent: a function of (stored, weight), never of its own text.
      expect(servingTextFor(33.37, 150), servingTextFor(33.37, 150));
    });

    test('a value is KNOWN by its per-100 g number OR its serving number '
        '(exactly the diet chart macro() test); fiber has no serving value', () {
      expect(customFoodValueKnown({'protein_per_100g': 0}, 'protein'), isTrue,
          reason: 'zero is known');
      expect(customFoodValueKnown({'protein_per_100g': null}, 'protein'),
          isFalse);
      expect(customFoodValueKnown({'protein_std': 4}, 'protein'), isTrue,
          reason: 'M: the serving value ignored');
      expect(customFoodValueKnown({'protein_per_100g': '7.5'}, 'protein'),
          isFalse,
          reason: 'M: a numeric String counts as known: freePickItem.macro() '
              'tests `is num`, so the chart would count it as 0 silently');
      expect(
          customFoodValueKnown(
              {'protein_per_100g': '7.5', 'protein_std': 4}, 'protein'),
          isTrue,
          reason: 'the serving number still makes it known, as macro() reads it');
      expect(customFoodValueKnown({'protein_per_100g': ''}, 'protein'), isFalse);
      expect(customFoodValueKnown({'fiber_std': 3}, 'fiber'), isFalse,
          reason: 'there is no fiber_std column');
      expect(customFoodValueKnown({}, 'calories'), isFalse);
    });

    test('unknown fields are protein / carbs / fat in that order; fiber is '
        'never listed; shareable needs calories + the three', () {
      expect(
          customFoodUnknownFields({
            'protein_per_100g': null,
            'carbs_per_100g': 1,
            'fat_per_100g': null,
          }),
          ['protein', 'fat']);
      expect(
          customFoodUnknownFields({
            'protein_per_100g': 1,
            'carbs_per_100g': 1,
            'fat_per_100g': 1,
          }),
          isEmpty,
          reason: 'an unknown fiber is not listed (M: fiber listed)');
      final ok = {
        'calories_per_100g': 100,
        'protein_per_100g': 1,
        'carbs_per_100g': 1,
        'fat_per_100g': 1,
        'fiber_per_100g': null,
      };
      expect(customFoodShareable(ok), isTrue,
          reason: 'fiber is optional (M: fiber required)');
      expect(customFoodShareable({...ok, 'calories_per_100g': null}), isFalse,
          reason: 'M: calories ignored');
      expect(customFoodShareable({...ok, 'fat_per_100g': null}), isFalse);
    });

    test('the log-tap sentence names the unknown values', () {
      expect(customFoodUnknownNotice('Dal', ['protein']),
          'Protein is unknown for Dal and count as 0.');
      expect(customFoodUnknownNotice('Dal', ['protein', 'fat']),
          'Protein and fat are unknown for Dal and count as 0.');
      expect(customFoodUnknownNotice('Dal', ['protein', 'carbs', 'fat']),
          'Protein, carbs and fat are unknown for Dal and count as 0.');
    });

    test('std fields keep ALL four keys; an unknown macro is null, a known 0 is '
        '0 (M: key dropped; M: null turned into 0)', () {
      final std = customFoodStdFields(
        caloriesPer100g: 100,
        proteinPer100g: null,
        carbsPer100g: 0,
        fatPer100g: 10,
        servingG: 150,
      );
      expect(std.keys, containsAll(
          ['calories_std', 'protein_std', 'carbs_std', 'fat_std']));
      expect(std['protein_std'], isNull);
      expect(std['carbs_std'], 0);
      expect(std['calories_std'], 150);
      expect(std['fat_std'], 15);
    });

    test('content change: 0 <-> unknown IS a change, unknown = unknown is not, '
        'a stored weight of 0 reads as 100 (M: null folded to 0)', () {
      final a = {'name': 'x', 'protein_per_100g': 0, 'standard_serving_g': 100};
      final b = {'name': 'x', 'protein_per_100g': null, 'standard_serving_g': 100};
      expect(customFoodContentChanged(a, b), isTrue);
      expect(customFoodContentChanged(b, a), isTrue);
      expect(customFoodContentChanged(b, b), isFalse);
      expect(customFoodContentChanged(a, b, nullIsZero: true), isFalse,
          reason: 'the engaged switch reads an unknown as 0 (the old rule)');
      expect(
          customFoodContentChanged({...a, 'standard_serving_g': 0},
              {...a, 'standard_serving_g': 100}),
          isFalse,
          reason: 'a stored 0 weight is shown, and saved, as 100');
    });
  });

  group('the writer', () {
    late Directory tempDir;
    setUp(() async => tempDir = await setUpHiveForTests());
    tearDown(() async => tearDownHiveForTests(tempDir));

    test('CREATE with unknown protein and carbs: the keys are PRESENT and null, '
        'so are their serving values; a known 0 stays 0 (M: coerced to 0; M: key '
        'not stored)', () async {
      final r = await NutritionWriteService.instance.upsertCustomFood(
        name: 'Mystery Bowl',
        caloriesPer100g: 120,
        proteinPer100g: null,
        carbsPer100g: null,
        fatPer100g: 0,
        fiberPer100g: null,
        servingG: 150,
      );
      expect(r.success, isTrue);
      final row = _row(_soleKey());
      for (final k in [
        'protein_per_100g',
        'carbs_per_100g',
        'fiber_per_100g',
        'protein_std',
        'carbs_std',
      ]) {
        expect(row.containsKey(k), isTrue, reason: k);
        expect(row[k], isNull, reason: k);
      }
      expect(row['fat_per_100g'], 0);
      expect(row['fat_std'], 0);
      expect(row['calories_std'], 180, reason: '120 per 100 g x 150 g');
    });

    test('CREATE: a non-sheet caller that omits fiber still stores 0 (the '
        'default is unchanged)', () async {
      await NutritionWriteService.instance.upsertCustomFood(
        name: 'Plain',
        caloriesPer100g: 100,
        proteinPer100g: 1,
        carbsPer100g: 1,
        fatPer100g: 1,
      );
      expect(_row(_soleKey())['fiber_per_100g'], 0);
    });

    test('CREATE: the share toggle is honoured only when calories, protein, '
        'carbs and fat are known; an unknown fiber does not stop it '
        '(M: toggle ignored; M: fiber required)', () async {
      await NutritionWriteService.instance.upsertCustomFood(
        name: 'Shared Ok',
        caloriesPer100g: 100,
        proteinPer100g: 1,
        carbsPer100g: 1,
        fatPer100g: 1,
        fiberPer100g: null,
        submittedToDb: true,
      );
      await NutritionWriteService.instance.upsertCustomFood(
        name: 'Shared Unknown',
        caloriesPer100g: 100,
        proteinPer100g: null,
        carbsPer100g: 1,
        fatPer100g: 1,
        submittedToDb: true,
      );
      final rows = HiveService.instance.customBox.keys
          .whereType<String>()
          .map(_row)
          .toList();
      expect(rows.firstWhere((r) => r['name'] == 'Shared Ok')['submitted_to_db'],
          isTrue);
      expect(
          rows.firstWhere((r) => r['name'] == 'Shared Unknown')['submitted_to_db'],
          isFalse,
          reason: 'a food with an unknown protein is never offered for review');
    });

    test('EDIT blanking a known value stores null, and WITHDRAWS a shared, '
        'unapproved food (M: the edit keeps the old value; M: still shared)',
        () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(submitted: true));
      final r = await _edit(protein: null);
      expect(r.success, isTrue);
      final row = _row('custom_food_$_idA');
      expect(row['protein_per_100g'], isNull);
      expect(row.containsKey('protein_per_100g'), isTrue);
      expect(row['protein_std'], isNull);
      expect(row['submitted_to_db'], isFalse);
    });

    test('EDIT of a shared food that changes nothing, with a stored UNKNOWN '
        'fiber, stays shared: unknown = unknown is no change and fiber is '
        'optional (M: fiber required; M: null read as 0 against 0)', () async {
      await HiveService.instance.customBox.put(
          'custom_food_$_idA', _stored(submitted: true, fiber: null));
      final r = await _edit(fiber: null);
      expect(r.success, isTrue);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
    });

    test('an APPROVED, already submitted food blanked keeps submitted: 4a\'s '
        'rule stays with the step 4c lock switch engaged (the live lock '
        'refuses the edit) (M: the shareable guard '
        'applied to it)', () async {
      await HiveService.instance.configBox.put('disable_custom_food_lock', true);
      await HiveService.instance.customBox.put('custom_food_$_idA',
          _stored(submitted: true, approved: true));
      final r = await _edit(protein: null);
      expect(r.success, isTrue);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
      expect(_row('custom_food_$_idA')['protein_per_100g'], isNull);
    });

    test('EDIT of an UNSHARED food with the share toggle ON and an unknown value '
        'stays unshared; with every value known it becomes shared (M: the '
        'shareable guard missing on the edit path)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(submitted: false));
      await _edit(protein: null, share: true);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse);
      await _edit(protein: 6, share: true);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
    });

    test('EDIT: a known zero is not unknown; 6 -> 0 is a change that withdraws, '
        '0 -> 0 does not', () async {
      await HiveService.instance.customBox.put(
          'custom_food_$_idA', _stored(protein: 0, submitted: true));
      await _edit(protein: 0);
      expect(_row('custom_food_$_idA')['protein_per_100g'], 0);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue,
          reason: '0 against 0 is no change');
      // 6 -> 0 IS a change: a different known value withdraws the food.
      await HiveService.instance.customBox.put(
          'custom_food_$_idA', _stored(protein: 6, submitted: true));
      await _edit(protein: 0);
      expect(_row('custom_food_$_idA')['protein_per_100g'], 0);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse,
          reason: '6 -> 0 changes a shared value: withdrawn for review');
    });

    test('a submitted food whose protein 0 is edited to UNKNOWN is withdrawn '
        '(W3: 0 -> unknown is a change) (M: contentChanged folds null to 0)',
        () async {
      await HiveService.instance.customBox.put(
          'custom_food_$_idA', _stored(protein: 0, submitted: true));
      await _edit(protein: null);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse);
    });

    test('the engaged switch restores the OLD stored shape: an unknown is '
        'coerced to 0 before the serving values and the share check, and the '
        'withdrawal decision reads null as 0 (M: switch not read in the writer; '
        'M: nullIsZero not passed)', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await NutritionWriteService.instance.upsertCustomFood(
        name: 'Old Shape',
        caloriesPer100g: 100,
        proteinPer100g: null,
        carbsPer100g: null,
        fatPer100g: null,
        fiberPer100g: null,
        submittedToDb: true,
      );
      final row = _row(_soleKey());
      expect(row['protein_per_100g'], 0);
      expect(row['carbs_std'], 0);
      expect(row['fiber_per_100g'], 0);
      expect(row['submitted_to_db'], isTrue,
          reason: 'engaged: the toggle is honoured as before');

      // The withdrawal decision: stored protein 0, shared; edit to "unknown"
      // is coerced to 0 and is NO change, so it stays shared.
      await HiveService.instance.customBox.clear();
      await HiveService.instance.customBox.put(
          'custom_food_$_idA', _stored(protein: 0, submitted: true));
      await _edit(protein: null);
      expect(_row('custom_food_$_idA')['protein_per_100g'], 0);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
    });

    test('engaged: a shared food whose stored fiber is null (a restored row) '
        'is NOT withdrawn by an untouched save: the coerced 0 against the stored '
        'null is no change under the old rule (M: nullIsZero not passed to the '
        'content-change rule)', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await HiveService.instance.customBox.put(
          'custom_food_$_idA', _stored(submitted: true, fiber: null));
      await _edit(fiber: null);
      expect(_row('custom_food_$_idA')['fiber_per_100g'], 0);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);

      // The same save with the switch ON (default) keeps the null and stays
      // shared too: unknown = unknown is no change.
      await HiveService.instance.configBox.delete(_switch);
      await HiveService.instance.customBox.put(
          'custom_food_$_idA', _stored(submitted: true, fiber: null));
      await _edit(fiber: null);
      expect(_row('custom_food_$_idA')['fiber_per_100g'], isNull);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
    });
  });
}
