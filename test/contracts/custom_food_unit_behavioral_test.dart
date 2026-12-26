// test/contracts/custom_food_unit_behavioral_test.dart
//
// Programme step 6b (plan docs/plans/custom-food-unit.md, diagnose 7d3f9a): a
// custom food or drink is measured in g or ml. Pure rules (`customFoodServingUnit`,
// `customFoodServingError`, `customFoodShareable`, `customFoodContentChanged`),
// the ONE writer (it always states the unit), the diet chart reader
// (`isLiquidFood`, created through the writer, never a hand-written row), the
// kill switch's two readers, and the migration source pin.
//
// Mutants (each reddens a test below): the unit rule reads anything but the
// exact 'ml'; the error copy ignores the unit;
// contentChanged ignores the unit; (step 6e: an ml food IS shareable now, the
// share rule only refuses an ml row whose unit would not reach the cloud,
// `unitSent`: custom_food_ml_share_behavioral_test); a create omits the key; an edit ml to g
// omits the key; a null `servingUnit` resets ml / omits on a keyless row; the
// unit added to the row AFTER `fields` (the edit's `unitSent` judged on keyless fields); an engaged
// switch still writing a key / changing a stored ml; the engaged edit judged on
// keyless `fields` (a spurious withdrawal); a third reader of the switch.
//
// A plain test(), not testWidgets (real file I/O hangs inside a testWidgets).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/pending_custom_food_deletes.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/nutrition/providers/diet_serving_view_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_free_item.dart';
import 'package:icanbefitter/features/nutrition/services/diet_serving_label.dart';

import '../helpers/hive_test_setup.dart';

const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _switch = 'disable_custom_food_unit';

Map<String, dynamic> _row(String key) => Map<String, dynamic>.from(
    HiveService.instance.customBox.get(key) as Map);

String _soleKey() => HiveService.instance.customBox.keys
    .whereType<String>()
    .singleWhere((k) => k.startsWith('custom_food_'));

/// A stored food as the cloud restore writes it (key `weight_unit` optional).
Map<String, dynamic> _stored({
  Object? unit = _absent,
  bool submitted = false,
  bool approved = false,
}) =>
    {
      'id': _idA,
      'user_id': kTestUserId,
      'name': 'Probe Coffee',
      'calories_per_100g': 40,
      'protein_per_100g': 2,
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
      'approved': approved,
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
    test('the unit is ml ONLY for the exact stored string ml, else g (M: any '
        'other value reads as ml)', () {
      expect(customFoodServingUnit({'weight_unit': 'ml'}), 'ml');
      expect(customFoodServingUnit({'weight_unit': 'g'}), 'g');
      expect(customFoodServingUnit({'weight_unit': null}), 'g');
      expect(customFoodServingUnit({}), 'g');
      expect(customFoodServingUnit({'weight_unit': 'ML'}), 'g');
      expect(customFoodServingUnit({'weight_unit': 5}), 'g');
      expect(normalizeCustomFoodUnit('ml'), 'ml');
      expect(normalizeCustomFoodUnit('oz'), 'g');
      expect(normalizeCustomFoodUnit(null), 'g');
      expect(kCustomFoodUnits, ['g', 'ml']);
    });

    test('the serving error is ONE copy in the food unit (M: always g)', () {
      expect(customFoodServingError('g'), 'Serving weight must be 1–10,000 g');
      expect(customFoodServingError('ml'), 'Serving volume must be 1–10,000 ml');
      expect(customFoodServingError('oz'), 'Serving weight must be 1–10,000 g');
    });

    test('an ml food IS shareable since step 6e, unless its unit would not '
        'reach the cloud (M: the ml term is back; M: unitSent ignored)', () {
      final full = _stored(unit: 'g');
      expect(customFoodShareable(full), isTrue);
      expect(customFoodShareable(_stored()), isTrue, reason: 'absent = grams');
      expect(customFoodShareable(_stored(unit: 'ml')), isTrue);
      expect(customFoodShareable(_stored(unit: 'ml'), unitSent: false), isFalse);
      expect(customFoodShareable(_stored(unit: 'g'), unitSent: false), isTrue);
    });

    test('a unit change IS a content change, absent equals g (M: the rule '
        'ignores the unit)', () {
      final g = _stored(unit: 'g');
      expect(customFoodContentChanged(_stored(), g), isFalse,
          reason: 'absent and g are the same food');
      expect(customFoodContentChanged(g, _stored(unit: 'ml')), isTrue);
      expect(customFoodContentChanged(_stored(unit: 'ml'), g), isTrue);
      expect(
          customFoodContentChanged(_stored(unit: 'ml'), _stored(unit: 'ml')),
          isFalse);
      expect(customFoodContentChanged(_stored(unit: null), _stored(unit: 'g')),
          isFalse);
    });
  });

  group('the writer always states the unit', () {
    late Directory tempDir;
    setUp(() async => tempDir = await setUpHiveForTests());
    tearDown(() async => tearDownHiveForTests(tempDir));

    test('CREATE g writes g, CREATE ml writes ml, a null unit on a create is g '
        '(M: no key on a create; M: ml not stored)', () async {
      expect((await _create(unit: 'g')).success, isTrue);
      expect(_row(_soleKey())['weight_unit'], 'g');
      await HiveService.instance.customBox.clear();
      expect((await _create(unit: 'ml')).success, isTrue);
      expect(_row(_soleKey())['weight_unit'], 'ml');
      await HiveService.instance.customBox.clear();
      expect((await _create()).success, isTrue);
      expect(_row(_soleKey())['weight_unit'], 'g');
    });

    test('EDIT ml to g writes the explicit g so the push overwrites the cloud '
        'ml (M: the edit omits the key)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml'));
      expect((await _edit(unit: 'g')).success, isTrue);
      expect(_row('custom_food_$_idA')['weight_unit'], 'g');
    });

    test('a null unit KEEPS the stored one: ml stays ml (M: the default resets '
        'it), a keyless or null row becomes an explicit g (M: omits the key)',
        () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml'));
      await _edit();
      expect(_row('custom_food_$_idA')['weight_unit'], 'ml');

      await HiveService.instance.customBox.clear();
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored()); // keyless
      await _edit();
      expect(_row('custom_food_$_idA')['weight_unit'], 'g');

      await HiveService.instance.customBox.clear();
      // A restored row: the key is PRESENT with a null (the post-column cloud).
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: null));
      await _edit(unit: 'g');
      expect(_row('custom_food_$_idA')['weight_unit'], 'g',
          reason: 'the writer states g; a restored null is not "holding" an ml');
    });

    test('a create that CANCELS a queued delete states g, so the push '
        'overwrites the old cloud ml (M: the key is omitted)', () async {
      expect((await _create(unit: 'ml')).success, isTrue);
      final id = _row(_soleKey())['id'] as String;
      expect((await NutritionWriteService.instance.deleteCustomFood(id)).success,
          isTrue);
      expect(PendingCustomFoodDeletes.read(), isNotEmpty,
          reason: 'the cloud delete is queued');
      expect((await _create(unit: 'g')).success, isTrue);
      expect(PendingCustomFoodDeletes.read(), isEmpty,
          reason: 'the re-create cancelled it');
      final row = _row(_soleKey());
      expect(row['id'], id, reason: 'the same v5 id');
      expect(row['weight_unit'], 'g');
    });

    test('an UNSHARED ml row with the toggle on is saved SUBMITTED since step '
        '6e, on an edit and on a create (M: the ml term is back)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml'));
      expect((await _edit(unit: 'ml', share: true)).success, isTrue);
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);
      // A create the same way.
      await HiveService.instance.customBox.clear();
      expect((await _create(unit: 'ml', share: true)).success, isTrue);
      expect(_row(_soleKey())['submitted_to_db'], isTrue);
      // The mirror: the same food in grams IS submitted.
      await HiveService.instance.customBox.clear();
      expect((await _create(unit: 'g', share: true)).success, isTrue);
      expect(_row(_soleKey())['submitted_to_db'], isTrue);
    });

    test('a PENDING shared food edited g to ml is withdrawn; a PENDING ml row '
        'edited back to g with nothing else changed is withdrawn too (the unit '
        'is a content change)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'g', submitted: true));
      await _edit(unit: 'ml');
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse);

      await HiveService.instance.customBox.clear();
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml', submitted: true));
      await _edit(unit: 'g');
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse,
          reason: 'M: contentChanged ignores the unit: the pure test pins it, '
              'this is the one writer fixture that isolates it');
    });

    test('an APPROVED and submitted g food edited to ml keeps its status (4a '
        'rule, reachable only with the step 4c lock switch engaged: the live '
        'lock refuses the edit, see custom_food_lock_behavioral_test) and the '
        'row now reads ml', () async {
      await HiveService.instance.configBox.put('disable_custom_food_lock', true);
      await HiveService.instance.customBox.put('custom_food_$_idA',
          _stored(unit: 'g', submitted: true, approved: true));
      await _edit(unit: 'ml');
      final row = _row('custom_food_$_idA');
      expect(row['weight_unit'], 'ml');
      expect(row['submitted_to_db'], isTrue);
      expect(row['approved'], isTrue);
    });

    test('an APPROVED and submitted ml food keeps its status on an untouched '
        'save (4a rule, lock switch engaged; the live lock refuses it)', () async {
      await HiveService.instance.configBox.put('disable_custom_food_lock', true);
      await HiveService.instance.customBox.put('custom_food_$_idA',
          _stored(unit: 'ml', submitted: true, approved: true));
      await _edit(unit: 'ml');
      final row = _row('custom_food_$_idA');
      expect(row['submitted_to_db'], isTrue);
      expect(row['approved'], isTrue);
    });
  });

  group('the engaged kill switch and the share decision', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await setUpHiveForTests();
      await HiveService.instance.configBox.put(_switch, true);
    });
    tearDown(() async => tearDownHiveForTests(tempDir));

    test('an engaged edit that asks to share a STORED ml food is not shared '
        '(the unit would not reach the cloud: the edit passes `unitSent: '
        'unitOn` and the decision reads the merged row; M: unitSent true; M: '
        'it reads the keyless fields)',
        () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml'));
      expect((await _edit(unit: 'ml', share: true)).success, isTrue);
      final row = _row('custom_food_$_idA');
      expect(row['weight_unit'], 'ml');
      expect(row['submitted_to_db'], isFalse);
    });
  });

  group('the engaged kill switch', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await setUpHiveForTests();
      await HiveService.instance.configBox.put(_switch, true);
    });
    tearDown(() async => tearDownHiveForTests(tempDir));

    test('writes NO key on a create and ignores ml (M: a key is written)',
        () async {
      expect((await _create(unit: 'ml')).success, isTrue);
      final row = _row(_soleKey());
      expect(row.containsKey('weight_unit'), isFalse);
    });

    test('an edit leaves a stored ml exactly as stored and does NOT withdraw '
        'a shared food for it (M: judged on keyless fields: a spurious change)',
        () async {
      await HiveService.instance.configBox.put('disable_custom_food_lock', true);
      await HiveService.instance.customBox.put('custom_food_$_idA',
          _stored(unit: 'ml', submitted: true, approved: true));
      await _edit(unit: 'g');
      expect(_row('custom_food_$_idA')['weight_unit'], 'ml');
      expect(_row('custom_food_$_idA')['submitted_to_db'], isTrue);

      // A PENDING shared g food edited while engaged is not withdrawn either.
      await HiveService.instance.customBox.clear();
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _stored(unit: 'ml', submitted: true));
      await _edit(unit: 'ml');
      // The stored ml row is unshareable while engaged (its unit would not
      // reach the cloud: `unitSent` false), so it is withdrawn by the share
      // rule, not by a spurious content change: nothing else about it changed,
      // and the stored key is untouched.
      expect(_row('custom_food_$_idA')['weight_unit'], 'ml');
      expect(_row('custom_food_$_idA')['submitted_to_db'], isFalse);
    });
  });

  group('the diet chart reads the unit the writer stored', () {
    late Directory tempDir;
    setUp(() async => tempDir = await setUpHiveForTests());
    tearDown(() async => tearDownHiveForTests(tempDir));

    test('isLiquidFood is true for a food CREATED through the writer as ml '
        'and false for g (never a hand-written row with the reader key)',
        () async {
      expect((await _create(unit: 'ml')).success, isTrue);
      final id = _row(_soleKey())['id'] as String;
      expect(isLiquidFood(id), isTrue);
      await HiveService.instance.customBox.clear();
      expect((await _create(unit: 'g')).success, isTrue);
      expect(isLiquidFood(_row(_soleKey())['id'] as String), isFalse);
    });

    test('the Grams view prints "250 ml" for a writer-created ml food and '
        '"250 g" for g (M: the unit never reaches isLiquidFood)', () async {
      expect((await _create(unit: 'ml')).success, isTrue);
      final ml = _row(_soleKey());
      expect(
          servingLabelFor(
              ml['id'] as String, '1 serving', 250, DietServingView.grams),
          '250 ml (1 serving)');
      expect(
          servingLabelFor(
              ml['id'] as String, '1 serving', 250, DietServingView.portions),
          '1 serving');
      await HiveService.instance.customBox.clear();
      expect((await _create(unit: 'g')).success, isTrue);
      final g = _row(_soleKey());
      expect(
          servingLabelFor(
              g['id'] as String, '1 serving', 250, DietServingView.grams),
          '250 g (1 serving)');
    });

    test('freePickItem names ml for an off-step multiple of an ml row (own '
        'food AND library liquid) and g otherwise (M: the fallback is "g")',
        () {
      Map<String, dynamic> row(String unit) => {
            'id': 'x1',
            'name': 'Probe',
            'standard_serving_desc': '1 glass',
            'standard_serving_g': 100,
            'calories_per_100g': 50,
            'weight_unit': unit,
          };
      expect(freePickItem(row: row('ml'), multiple: 1.3, role: null).servingDesc,
          '130 ml');
      expect(freePickItem(row: row('g'), multiple: 1.3, role: null).servingDesc,
          '130 g');
      final noKey = row('g')..remove('weight_unit');
      expect(freePickItem(row: noKey, multiple: 1.3, role: null).servingDesc,
          '130 g');
      // On a step the description scales and carries no unit of its own.
      expect(freePickItem(row: row('ml'), multiple: 2, role: null).servingDesc,
          '2 glasses');
    });
  });

  group('source pins', () {
    String src(String p) => File(p).readAsStringSync();

    test('the switch getter has exactly two non-test readers: the writer and '
        'the projection (M: a third reader)', () {
      final hits = <String>[];
      for (final e in Directory('lib').listSync(recursive: true)) {
        if (e is! File || !e.path.endsWith('.dart')) continue;
        final t = e.readAsStringSync();
        final n = 'customFoodUnitEnabled'.allMatches(t).length;
        if (n > 0 && !e.path.endsWith('sync_flags.dart')) {
          hits.add('${e.path.replaceAll(r'\', '/')}:$n');
        }
      }
      expect(hits.toSet(), {
        'lib/core/services/nutrition_write_service.dart:1',
        'lib/core/services/sync/sync_community.dart:1',
      });
    });

    test('exactly one of the migration and its draft exists, and it creates ONE '
        'nullable weight_unit column with the CHECK and no DEFAULT, nothing on '
        'food_database (presence only: the docker rehearsal is the behavior)',
        () {
      final draft = File('test/sql/custom_food_weight_unit_draft.sql');
      final mig = Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('_custom_food_weight_unit.sql'))
          .toList();
      expect(draft.existsSync() != mig.isNotEmpty, isTrue,
          reason: 'exactly one of {draft, migration}');
      final sql = draft.existsSync() ? draft.readAsStringSync() : mig.single.readAsStringSync();
      final code = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n');
      expect(code, contains('ALTER TABLE public.user_custom_foods'));
      expect(code, contains('ADD COLUMN IF NOT EXISTS weight_unit text;'));
      expect(code, contains("CHECK (weight_unit IS NULL OR weight_unit IN ('g', 'ml'))"));
      expect(code.toUpperCase(), isNot(contains('DEFAULT')));
      expect(code, isNot(contains('food_database')));
      expect('ALTER TABLE'.allMatches(code).length, 3,
          reason: 'add column, drop constraint, add constraint');
    });

    test('the writer, the projection and the sheet all go through the one '
        'rule (presence pins)', () {
      expect(src('lib/core/services/nutrition_write_service.dart'),
          contains("fields['weight_unit']"));
      expect(src('lib/core/services/sync/sync_community.dart'),
          contains("'weight_unit': src['weight_unit']"));
      expect(src('lib/features/nutrition/widgets/custom_food_sheet.dart'),
          contains('servingUnit: _unit'));
    });
  });
}
