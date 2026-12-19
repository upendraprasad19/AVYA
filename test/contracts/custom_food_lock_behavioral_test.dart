// test/contracts/custom_food_lock_behavioral_test.dart
//
// Programme step 4c (OI-588, plan docs/plans/custom-food-lock.md 2.1, 2.2, 2.7):
// a community-approved custom food is LOCKED. The ONE writer refuses its edit
// and its delete (`food_locked`), over ANY key of the id, before anything is
// written, cancelled or queued; an unapproved food edits and deletes as before;
// the switch `disable_custom_food_lock` restores the old behaviour.
//
// Real Hive through `setUpHiveForTests`; the real writer and repository.
//
// Mutants (each reddens a test below): the refusal placed after
// `_cancelQueuedCustomFoodDelete`; the refusal on the winning row only; the
// refusal after the duplicate-name loop; the delete refusal removed; the
// switch ignored by the edit or by the delete; `customFoodLocked` true for an
// unapproved row; the lock read from `submitted_to_db`.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/pending_custom_food_deletes.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/write_result.dart';

import '../helpers/hive_test_setup.dart';

const _uuidA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _uuidB = 'bbbbbbbb-1111-2222-3333-444444444444';

Map<String, dynamic> _cloudRow(String id, String name,
        {String created = '2026-11-02T08:00:00+00:00',
        bool submitted = true,
        bool approved = false}) =>
    {
      'id': id,
      'user_id': kTestUserId,
      'name': name,
      'calories_per_100g': 150,
      'protein_per_100g': 6,
      'carbs_per_100g': 18,
      'fat_per_100g': 5,
      'fiber_per_100g': 0,
      'standard_serving_desc': '1 bowl',
      'standard_serving_g': 200,
      'calories_std': 300,
      'times_logged': 3,
      'approved': approved,
      'submitted_to_db': submitted,
      'created_at': created,
    };

Map<String, dynamic>? _row(String key) {
  final v = HiveService.instance.customBox.get(key);
  return v is Map ? Map<String, dynamic>.from(v) : null;
}

Map<String, Map<String, dynamic>> _snapshot() => {
      for (final k in HiveService.instance.customBox.keys.whereType<String>())
        k: Map<String, dynamic>.from(HiveService.instance.customBox.get(k) as Map),
    };

Future<WriteResult> _edit(String id, String name, {double cal = 999}) =>
    NutritionWriteService.instance.upsertCustomFood(
      id: id,
      name: name,
      caloriesPer100g: cal,
      proteinPer100g: 6,
      carbsPer100g: 18,
      fatPer100g: 5,
      servingDesc: '1 bowl',
      servingG: 200,
    );

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  group('the pure rule', () {
    test('locked only for an approved row, only with the switch on', () {
      expect(customFoodLocked({'approved': true}, enabled: true), isTrue);
      expect(customFoodLocked({'approved': true}, enabled: false), isFalse);
      expect(customFoodLocked({'approved': false}, enabled: true), isFalse);
      expect(customFoodLocked({'approved': null}, enabled: true), isFalse);
      expect(customFoodLocked(<String, dynamic>{}, enabled: true), isFalse);
      expect(
          customFoodLocked({'approved': false, 'submitted_to_db': true},
              enabled: true),
          isFalse,
          reason: 'submitted is not approved (M: the lock read from submitted)');
      expect(customFoodLocked({'approved': 'true'}, enabled: true), isFalse,
          reason: 'only the bool true');
    });

    test('the switch reads ON by default and OFF when set', () async {
      expect(SyncFlags.customFoodLockEnabled, isTrue);
      await HiveService.instance.configBox.put('disable_custom_food_lock', true);
      expect(SyncFlags.customFoodLockEnabled, isFalse);
    });
  });

  group('edit', () {
    test('a locked edit returns food_locked and changes NOTHING: the row, the '
        'keys, the queue (M: no refusal)', () async {
      await HiveService.instance.customBox.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Shared Dal', approved: true));
      final before = _snapshot();
      final r = await _edit(_uuidA, 'Shared Dal');
      expect(r.success, isFalse);
      expect(r.code, 'food_locked');
      expect(_snapshot(), before);
    });

    test('the refusal is BEFORE the queued-delete cancel: a queued delete '
        'for the id survives a refused edit (M: refusal after the cancel)',
        () async {
      await HiveService.instance.customBox.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Shared Dal', approved: true));
      await PendingCustomFoodDeletes.add(
          id: _uuidA, name: 'Shared Dal', deletedAtMs: 5);
      PendingCustomFoodDeletes.drained.add(_uuidA);
      final r = await _edit(_uuidA, 'Shared Dal');
      expect(r.code, 'food_locked');
      expect(PendingCustomFoodDeletes.isQueuedId(_uuidA), isTrue);
      expect(PendingCustomFoodDeletes.drained, contains(_uuidA));
    });

    test('ANY key decides: only the NON-winning key is approved (M: the '
        'winning row only)', () async {
      final box = HiveService.instance.customBox;
      // The newer created_at wins; it is not approved. The older key is.
      await box.put('custom_food_1',
          _cloudRow(_uuidA, 'Shared Dal', approved: true));
      await box.put(
          'custom_food_2',
          _cloudRow(_uuidA, 'Shared Dal',
              created: '2026-11-09T08:00:00+00:00', approved: false));
      final before = _snapshot();
      final r = await _edit(_uuidA, 'Shared Dal');
      expect(r.code, 'food_locked');
      expect(_snapshot(), before);
    });

    test('a locked food saved under ANOTHER food\'s name answers '
        'food_locked, not duplicate_name (M: refusal after the duplicate '
        'loop)', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Shared Dal', approved: true));
      await box.put('custom_food_$_uuidB', _cloudRow(_uuidB, 'Plain Roti'));
      final r = await _edit(_uuidA, 'Plain Roti');
      expect(r.code, 'food_locked');
    });

    test('a submitted but NOT approved food edits as before', () async {
      await HiveService.instance.customBox.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Shared Dal', approved: false));
      final r = await _edit(_uuidA, 'Shared Dal');
      expect(r.success, isTrue);
      expect(_row('custom_food_$_uuidA')!['calories_per_100g'], 999);
    });

    test('the switch SET: an approved food edits as before (M: switch '
        'ignored by the edit)', () async {
      await HiveService.instance.configBox.put('disable_custom_food_lock', true);
      await HiveService.instance.customBox.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Shared Dal', approved: true));
      final r = await _edit(_uuidA, 'Shared Dal');
      expect(r.success, isTrue);
      expect(_row('custom_food_$_uuidA')!['calories_per_100g'], 999);
    });

    test('a food that does not exist is still not_found (the lock does not '
        'change the old answers)', () async {
      final r = await _edit(_uuidB, 'Nope');
      expect(r.success, isFalse);
      expect(r.errorMessage, 'not_found');
    });
  });

  group('delete', () {
    test('a locked delete returns food_locked, the keys stay and NOTHING is '
        'queued (M: delete refusal removed)', () async {
      await HiveService.instance.customBox.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Shared Dal', approved: true));
      final before = _snapshot();
      final r = await NutritionWriteService.instance.deleteCustomFood(_uuidA);
      expect(r.success, isFalse);
      expect(r.code, 'food_locked');
      expect(_snapshot(), before);
      expect(PendingCustomFoodDeletes.read(), isEmpty);
    });

    test('ANY key of the id decides for a delete too', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _cloudRow(_uuidA, 'Dal'));
      await box.put('custom_food_2', _cloudRow(_uuidA, 'Dal', approved: true));
      final r = await NutritionWriteService.instance.deleteCustomFood(_uuidA);
      expect(r.code, 'food_locked');
      expect(_snapshot().keys, containsAll(['custom_food_1', 'custom_food_2']));
    });

    test('an unapproved food deletes as before', () async {
      await HiveService.instance.customBox.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Plain Dal'));
      final r = await NutritionWriteService.instance.deleteCustomFood(_uuidA);
      expect(r.success, isTrue);
      expect(_row('custom_food_$_uuidA'), isNull);
    });

    test('the switch SET: an approved food deletes as before (M: switch '
        'ignored by the delete)', () async {
      await HiveService.instance.configBox.put('disable_custom_food_lock', true);
      await HiveService.instance.customBox.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Shared Dal', approved: true));
      final r = await NutritionWriteService.instance.deleteCustomFood(_uuidA);
      expect(r.success, isTrue);
    });
  });
}
