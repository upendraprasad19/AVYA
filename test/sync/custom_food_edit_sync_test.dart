// test/sync/custom_food_edit_sync_test.dart
//
// Programme step 4a (docs/plans/custom-food-manage.md): the two sync-side
// changes behind `disable_custom_food_edit_sync`, on the wire.
//
//   (1) The push projection NEVER sends `approved: false`. The local value is a
//       default that nothing writes back from the cloud, whose trigger owns the
//       transition; sending the stale `false` after an edit overwrote an
//       approved row (promote-community-item then failed on its duplicate-id
//       insert every tick).
//   (2) The restore skips a cloud row whose id ANY local food key already holds
//       (after a rename the old-name row of the same id would be written as a
//       second key; since OI-579 a held food ADOPTS another device's edit, but
//       only when its stored fingerprint proves no unpushed edit, which these
//       fixtures never have: see custom_food_adopt_edit_test.dart) and stamps `type: 'food'` (the coach snapshot read a
//       restored food as an exercise).
//
// Also pins: a rename keeps the id on the wire; a 23505 (the unique name index)
// on the first pass is retried by the second.
//
// Mutants (each reddens a test below): approved sent when false; the projection
// ignores the switch; skip-by-id removed; skip by name only; type stamp removed;
// the restore ignores the switch; the switch polarity inverted.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import '../helpers/hive_test_setup.dart';
import 'sync_domain_skip_harness.dart';

const _switch = 'disable_custom_food_edit_sync';
const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _idB = 'bbbbbbbb-1111-2222-3333-444444444444';
const _at = '2026-11-02T08:00:00+00:00';

Map<String, dynamic> _local(String id, String name,
        {bool? approved, bool submitted = false}) =>
    {
      'id': id,
      'name': name,
      'calories_per_100g': 120,
      'protein_per_100g': 5,
      'carbs_per_100g': 20,
      'fat_per_100g': 3,
      'standard_serving_g': 100,
      'submitted_to_db': submitted,
      if (approved != null) 'approved': approved,
      'created_at': _at,
    };

Map<String, dynamic> _cloud(String id, String name) => {
      'id': id,
      'user_id': kTestUserId,
      'name': name,
      'calories_per_100g': 120,
      'protein_per_100g': 5,
      'carbs_per_100g': 20,
      'fat_per_100g': 3,
      'standard_serving_g': 100,
      'approved': false,
      'submitted_to_db': false,
      'created_at': _at,
    };

void main() {
  late SyncHarness h;
  setUp(() async {
    h = SyncHarness();
    await h.setUp();
    h.server.clear();
  });
  tearDown(() async => h.tearDown());

  List<Map<String, dynamic>> foodWrites() => [
        for (final r in h.server.writesTo('user_custom_foods')) ...r.rows,
      ];

  group('push projection', () {
    test('step 4c: `approved` is server-owned and never sent, true or false '
        '(M: the projection still sends a local true)', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _local(_idA, 'Plain', approved: false));
      await box.put('custom_food_2', _local(_idB, 'Approved', approved: true));
      await SyncService.instance.pushCustomItemsForSyncDomain();

      final rows = foodWrites();
      expect(rows, hasLength(2));
      final plain = rows.firstWhere((r) => r['id'] == _idA);
      final approved = rows.firstWhere((r) => r['id'] == _idB);
      expect(plain.containsKey('approved'), isFalse,
          reason: 'a stale local false must not overwrite a cloud true');
      expect(approved.containsKey('approved'), isFalse,
          reason: 'a local true can only have come from the cloud: sending '
              'it back re-asserts it (step 4c)');
      expect(plain['submitted_to_db'], isFalse,
          reason: 'an edit\'s reset of submitted_to_db IS a decision, sent');
    });

    test('with the LOCK switch set 4a\'s body goes out: approved false never, '
        'approved true yes (M: the lock term ignores its switch)', () async {
      await HiveService.instance.configBox
          .put('disable_custom_food_lock', true);
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _local(_idA, 'Plain', approved: false));
      await box.put('custom_food_2', _local(_idB, 'Approved', approved: true));
      await SyncService.instance.pushCustomItemsForSyncDomain();
      final rows = foodWrites();
      expect(rows.firstWhere((r) => r['id'] == _idA).containsKey('approved'),
          isFalse);
      expect(rows.firstWhere((r) => r['id'] == _idB)['approved'], isTrue);
    });

    test('with the switch SET the old body goes out: approved sent as stored '
        '(M: projection ignores the switch); the lock switch is set too, or '
        'the live lock omits the key whatever 4a says', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Plain', approved: false));
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(foodWrites().single.containsKey('approved'), isFalse,
          reason: 'lock live: omitted even with the 4a switch engaged');

      h.server.clear();
      await HiveService.instance.configBox
          .put('disable_custom_food_lock', true);
      await HiveService.instance.customBox.clear();
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Plain', approved: false));
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(foodWrites().single['approved'], isFalse);
    });

    test('an unreadable box means ON (the getter catches) (M: catch returns '
        'false)', () async {
      await Hive.box('configBox').close();
      try {
        expect(SyncFlags.customFoodEditSyncEnabled, isTrue);
      } finally {
        await Hive.openBox('configBox');
      }
    });

    test('a rename keeps the id on the wire (the edit does not mint a new row)',
        () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal'));
      await SyncService.instance.pushCustomItemsForSyncDomain();
      h.server.clear();

      final r = await NutritionWriteService.instance.upsertCustomFood(
        id: _idA,
        name: 'Dal Fry',
        caloriesPer100g: 130,
        proteinPer100g: 5,
        carbsPer100g: 20,
        fatPer100g: 3,
        servingG: 100,
      );
      expect(r.success, isTrue);
      await SyncService.instance.pushCustomItemsForSyncDomain();

      final rows = foodWrites();
      expect(rows, isNotEmpty);
      expect(rows.map((r) => r['id']).toSet(), {_idA});
      expect(rows.last['name'], 'Dal Fry');
    });

    test('a 23505 on the first pass (the unique name index) is retried by the '
        'second pass', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Taken Name'));
      var failed = false;
      h.server.writeFailers['user_custom_foods'] = (req) {
        if (!failed) {
          failed = true;
          return {
            'code': '23505',
            'message': 'duplicate key value violates unique constraint '
                '"uniq_user_custom_foods_user_name"',
          };
        }
        return null;
      };
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(failed, isTrue);

      h.server.clear();
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(foodWrites().map((r) => r['id']), contains(_idA),
          reason: 'the failed row is unconfirmed, so the next pass pushes it');
    });
  });

  group('restore', () {
    Future<void> restore(List<Map<String, dynamic>> cloudRows) async {
      h.server.pagedTables['user_custom_foods'] = cloudRows;
      h.server.pagedTables['user_custom_exercises'] = [];
      await SyncService.instance.restoreCustomItemsForSyncDomain();
    }

    List<String> keys() => HiveService.instance.customBox.keys
        .whereType<String>()
        .where((k) => k.startsWith('custom_food_'))
        .toList();

    test('a restored row is stamped type food and is found by the repository '
        '(M: stamp removed)', () async {
      await restore([_cloud(_idA, 'Cloud Dal')]);
      expect(keys(), ['custom_food_$_idA']);
      expect(
          (HiveService.instance.customBox.get('custom_food_$_idA') as Map)['type'],
          'food');
      expect(FoodRepository.instance.getCustomFoods().single['name'], 'Cloud Dal');
    });

    test('a cloud row whose id a local key holds is skipped, whatever its '
        'name: the renamed food is not duplicated by its old-name row '
        '(M: skip-by-id removed, skip by name only)', () async {
      // Locally renamed to "Dal Fry", not pushed yet: the cloud still says "Dal".
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _local(_idA, 'Dal Fry'));
      await restore([_cloud(_idA, 'Dal')]);
      expect(keys(), ['custom_food_$_idA']);
      expect(FoodRepository.instance.getCustomFoods().map((f) => f['name']),
          ['Dal Fry']);
    });

    test('the id the repository INJECTS for an id-less local row also counts',
        () async {
      // An id-less row under a key whose suffix is the cloud id.
      await HiveService.instance.customBox.put('custom_food_$_idB', {
        'name': 'Khichdi Home',
        'calories_per_100g': 100,
        'created_at': _at,
      });
      await restore([_cloud(_idB, 'Khichdi Cloud')]);
      expect(keys(), ['custom_food_$_idB']);
      // The same key would be OVERWRITTEN by the cloud row if the id were not
      // counted (M: the injected id not counted): the local row must survive.
      expect(
          (HiveService.instance.customBox.get('custom_food_$_idB') as Map)['name'],
          'Khichdi Home');
    });

    test('a custom EXERCISE row of the same name does not hold the food\'s '
        'name or id (M: the restore scan widened to custom_)', () async {
      await HiveService.instance.customBox.put('custom_exercise_x',
          {'id': _idA, 'name': 'Plank', 'type': 'exercise'});
      await restore([_cloud(_idA, 'Plank')]);
      expect(keys(), ['custom_food_$_idA']);
    });

    test('an unheld id is restored; a held NAME is still skipped', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _local(_idA, 'Rice'));
      await restore([_cloud(_idB, 'rice'), _cloud('cccccccc-1111-2222-3333-444444444444', 'Curd')]);
      expect(keys().toSet(),
          {'custom_food_$_idA', 'custom_food_cccccccc-1111-2222-3333-444444444444'});
    });

    test('with the switch SET the restore is as before: name only, no stamp '
        '(M: restore ignores the switch)', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await HiveService.instance.customBox
          .put('custom_food_$_idA', _local(_idA, 'Dal Fry'));
      await restore([_cloud(_idA, 'Dal')]);
      // The old rule wrote the old-name row over the SAME key (same id).
      final row = HiveService.instance.customBox.get('custom_food_$_idA') as Map;
      expect(row['name'], 'Dal');
      expect(row.containsKey('type'), isFalse);
    });
  });
}
