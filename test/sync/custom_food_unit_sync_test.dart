// test/sync/custom_food_unit_sync_test.dart
//
// Programme step 6b (plan docs/plans/custom-food-unit.md, W3): the push sends the
// serving's unit as exactly 'g' or 'ml' for a food the writer made (the writer
// always states it, so a merge-duplicates upsert overwrites whatever the cloud
// holds), sends nothing for a legacy row that was never edited, sends nothing
// while the kill switch is engaged, and never sends a stray string (it would hit
// the column's CHECK and fail the row on every pass). The restore writes a cloud
// row whole, so an 'ml' round-trips to a new device and a null stays null.
//
// The stub server records the BODY only; that the cloud overwrites the column is
// PostgREST behaviour it does not emulate (the device check is that proof).
//
// Mutants (each reddens a test below): the projection never sends the key / sends
// any string / ignores the switch / sends a null; the writer omits the unit on a
// create or on an ml-to-g edit; the restore strips the key.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart' show kTestUserId;
import 'sync_domain_skip_harness.dart';

const _switch = 'disable_custom_food_unit';
const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';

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

  Future<String> create(String unit, {String name = 'Probe Coffee'}) async {
    final r = await NutritionWriteService.instance.upsertCustomFood(
      name: name,
      caloriesPer100g: 40,
      proteinPer100g: 2,
      carbsPer100g: 5,
      fatPer100g: 1,
      servingG: 250,
      servingUnit: unit,
    );
    expect(r.success, isTrue);
    final row = HiveService.instance.customBox.get(r.logKey) as Map;
    return row['id'] as String;
  }

  group('push projection (W3)', () {
    test('a created g food sends g, an ml food sends ml (M: the key is never '
        'sent)', () async {
      await create('g', name: 'Plain Dal');
      await create('ml', name: 'Probe Coffee');
      await SyncService.instance.pushCustomItemsForSyncDomain();
      final rows = foodWrites();
      expect(rows.firstWhere((r) => r['name'] == 'Plain Dal')['weight_unit'], 'g');
      expect(rows.firstWhere((r) => r['name'] == 'Probe Coffee')['weight_unit'],
          'ml');
    });

    test('an ml food edited back to g sends the explicit g on the SECOND pass '
        '(M: the writer omits the key on that edit)', () async {
      final id = await create('ml');
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(foodWrites().last['weight_unit'], 'ml');

      h.server.clear();
      final r = await NutritionWriteService.instance.upsertCustomFood(
        id: id,
        name: 'Probe Coffee',
        caloriesPer100g: 40,
        proteinPer100g: 2,
        carbsPer100g: 5,
        fatPer100g: 1,
        servingG: 250,
        servingUnit: 'g',
      );
      expect(r.success, isTrue);
      await SyncService.instance.pushCustomItemsForSyncDomain();
      final rows = foodWrites();
      expect(rows, isNotEmpty, reason: 'a unit change changes the fingerprint');
      expect(rows.last['weight_unit'], 'g',
          reason: 'an omitted key would leave the old ml in the cloud');
    });

    test('a legacy row that never held the key sends none (M: the key is '
        'always sent, even as a null)', () async {
      await HiveService.instance.customBox.put('custom_food_1', {
        'id': _idA,
        'name': 'Legacy',
        'calories_per_100g': 100,
        'standard_serving_g': 100,
        'created_at': '2026-11-02T08:00:00+00:00',
      });
      // A restored row carries the key as a null (the post-column cloud row).
      await HiveService.instance.customBox.put('custom_food_2', {
        'id': 'bbbbbbbb-1111-2222-3333-444444444444',
        'name': 'Restored',
        'calories_per_100g': 100,
        'standard_serving_g': 100,
        'weight_unit': null,
        'created_at': '2026-11-03T08:00:00+00:00',
      });
      await SyncService.instance.pushCustomItemsForSyncDomain();
      for (final r in foodWrites()) {
        expect(r.containsKey('weight_unit'), isFalse, reason: '${r['name']}');
      }
      expect(foodWrites(), hasLength(2));
    });

    test('only exactly g or ml goes out: a stray string, a number and a wrong '
        'case do not (M: any string is sent)', () async {
      var i = 0;
      for (final bad in ['oz', 'ML', '', 7]) {
        i++;
        await HiveService.instance.customBox.put('custom_food_$i', {
          'id': 'cccccccc-0000-0000-0000-00000000000$i',
          'name': 'Stray $i',
          'calories_per_100g': 100,
          'standard_serving_g': 100,
          'weight_unit': bad,
          'created_at': '2026-11-0${i}T08:00:00+00:00',
        });
      }
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(foodWrites(), hasLength(4));
      for (final r in foodWrites()) {
        expect(r.containsKey('weight_unit'), isFalse, reason: '${r['name']}');
      }
    });

    test('with the switch SET the key is omitted again and the getter reads '
        'false (M: the projection ignores the switch)', () async {
      await HiveService.instance.configBox.put(_switch, true);
      expect(SyncFlags.customFoodUnitEnabled, isFalse);
      await HiveService.instance.customBox.put('custom_food_1', {
        'id': _idA,
        'name': 'Stored Ml',
        'calories_per_100g': 100,
        'standard_serving_g': 100,
        'weight_unit': 'ml',
        'created_at': '2026-11-02T08:00:00+00:00',
      });
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(foodWrites().single.containsKey('weight_unit'), isFalse);
    });

    test('an unreadable box means ON and a stored true means OFF (M: the catch '
        'returns false)', () async {
      expect(SyncFlags.customFoodUnitEnabled, isTrue);
      await HiveService.instance.configBox.put(_switch, true);
      expect(SyncFlags.customFoodUnitEnabled, isFalse);
      await HiveService.instance.configBox.delete(_switch);
      expect(SyncFlags.customFoodUnitEnabled, isTrue);
      // A really unreadable box (closed): the getter's catch must answer ON.
      await Hive.box('configBox').close();
      try {
        expect(SyncFlags.customFoodUnitEnabled, isTrue);
      } finally {
        await Hive.openBox('configBox');
      }
    });
  });

  group('round trip through the cloud', () {
    test('an ml food pushed, served back as the cloud row to a NEW device, '
        'restores as ml (M: the restore strips the key)', () async {
      await create('ml');
      await SyncService.instance.pushCustomItemsForSyncDomain();
      final body = Map<String, dynamic>.from(foodWrites().last);
      expect(body['weight_unit'], 'ml');

      await HiveService.instance.customBox.clear();
      h.server.pagedTables['user_custom_foods'] = [body];
      h.server.pagedTables['user_custom_exercises'] = [];
      await SyncService.instance.restoreCustomItemsForSyncDomain();

      final keys = HiveService.instance.customBox.keys
          .whereType<String>()
          .where((k) => k.startsWith('custom_food_'))
          .toList();
      expect(keys, hasLength(1));
      final restored = Map<String, dynamic>.from(
          HiveService.instance.customBox.get(keys.single) as Map);
      expect(restored['weight_unit'], 'ml');
    });

    test('a cloud row with a null weight_unit restores with the null kept and '
        'a later g edit states g (the key is present, its value null)',
        () async {
      final cloud = <String, dynamic>{
        'id': _idA,
        'user_id': kTestUserId,
        'name': 'Cloud Dal',
        'calories_per_100g': 120,
        'protein_per_100g': 5,
        'carbs_per_100g': 20,
        'fat_per_100g': 3,
        'fiber_per_100g': 1,
        'standard_serving_desc': '1 bowl',
        'standard_serving_g': 150,
        'weight_unit': null,
        'created_at': '2026-11-02T08:00:00+00:00',
      };
      h.server.pagedTables['user_custom_foods'] = [cloud];
      h.server.pagedTables['user_custom_exercises'] = [];
      await SyncService.instance.restoreCustomItemsForSyncDomain();
      final key = HiveService.instance.customBox.keys
          .whereType<String>()
          .singleWhere((k) => k.startsWith('custom_food_'));
      final restored = Map<String, dynamic>.from(
          HiveService.instance.customBox.get(key) as Map);
      expect(restored.containsKey('weight_unit'), isTrue);
      expect(restored['weight_unit'], isNull);

      final r = await NutritionWriteService.instance.upsertCustomFood(
        id: _idA,
        name: 'Cloud Dal',
        caloriesPer100g: 120,
        proteinPer100g: 5,
        carbsPer100g: 20,
        fatPer100g: 3,
        fiberPer100g: 1,
        servingDesc: '1 bowl',
        servingG: 150,
        servingUnit: 'g',
      );
      expect(r.success, isTrue);
      final after = Map<String, dynamic>.from(
          HiveService.instance.customBox.get(key) as Map);
      expect(after['weight_unit'], 'g');
    });
  });
}
