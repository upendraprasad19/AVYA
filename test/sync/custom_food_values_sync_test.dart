// test/sync/custom_food_values_sync_test.dart
//
// Programme step 6a (plan docs/plans/custom-food-values.md, W2): an UNKNOWN value
// (a null in the stored row) is sent to the cloud as an explicit null, so a
// blank saved over a known value CLEARS the column. PostgREST's merge-duplicates
// upsert updates only the columns in the body, so an omitted key would leave the
// old value in the cloud (the e4a1b7 / d8a2f6 class). A row that lacks a key
// (restored, legacy) still omits it.
//
// The stub server records the BODY only: that the cloud clears a column on a
// null is PostgREST behaviour it does not emulate. The device check is that
// proof (the programme's device-check list).
//
// Mutants (each reddens a test below): the projection back to `!= null`; a key
// sent that the row does not have; the fingerprint strips nulls (the second pass
// sends nothing); the restore strips nulls; the engaged switch not read; the
// switch polarity inverted.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import 'sync_domain_skip_harness.dart';

const _switch = 'disable_custom_food_unknown_values';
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

  Future<String> createWithProtein(double? protein) async {
    final r = await NutritionWriteService.instance.upsertCustomFood(
      name: 'Probe Dal',
      caloriesPer100g: 120,
      proteinPer100g: protein,
      carbsPer100g: 20,
      fatPer100g: 3,
      servingG: 150,
    );
    expect(r.success, isTrue);
    final row = HiveService.instance.customBox.get(r.logKey) as Map;
    return row['id'] as String;
  }

  group('push projection (W2)', () {
    test('blanking a KNOWN value sends an explicit null on the SECOND pass '
        '(M: back to `!= null` drops the key; M: the fingerprint strips nulls '
        'so nothing is sent)', () async {
      final id = await createWithProtein(5);
      await SyncService.instance.pushCustomItemsForSyncDomain();
      final first = foodWrites().last;
      expect(first['protein_per_100g'], 5);
      expect(first['protein_std'], 8, reason: '5 per 100 g x 150 g, rounded');

      h.server.clear();
      final r = await NutritionWriteService.instance.upsertCustomFood(
        id: id,
        name: 'Probe Dal',
        caloriesPer100g: 120,
        proteinPer100g: null,
        carbsPer100g: 20,
        fatPer100g: 3,
        servingG: 150,
      );
      expect(r.success, isTrue);
      await SyncService.instance.pushCustomItemsForSyncDomain();

      final rows = foodWrites();
      expect(rows, isNotEmpty,
          reason: 'a known -> unknown edit changes the fingerprint, so it pushes');
      final second = rows.last;
      expect(second.containsKey('protein_per_100g'), isTrue,
          reason: 'an OMITTED key would leave the old 5 in the cloud');
      expect(second['protein_per_100g'], isNull);
      expect(second.containsKey('protein_std'), isTrue);
      expect(second['protein_std'], isNull);
      // Known values still go as numbers.
      expect(second['carbs_per_100g'], 20);
      expect(second['calories_per_100g'], 120);
    });

    test('a row that LACKS a key still omits it (M: every key sent)', () async {
      await HiveService.instance.customBox.put('custom_food_1', {
        'id': _idA,
        'name': 'Legacy',
        'calories_per_100g': 100,
        'standard_serving_g': 100,
        'submitted_to_db': false,
        'created_at': '2026-11-02T08:00:00+00:00',
      });
      await SyncService.instance.pushCustomItemsForSyncDomain();
      final row = foodWrites().single;
      for (final k in [
        'protein_per_100g',
        'carbs_per_100g',
        'fat_per_100g',
        'fiber_per_100g',
        'calories_std',
        'protein_std',
      ]) {
        expect(row.containsKey(k), isFalse, reason: k);
      }
      expect(row['calories_per_100g'], 100);
    });

    test('with the switch SET a null key is omitted again, the old body '
        '(M: the projection ignores the switch)', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await HiveService.instance.customBox.put('custom_food_1', {
        'id': _idA,
        'name': 'Unknown Protein',
        'calories_per_100g': 100,
        'protein_per_100g': null,
        'protein_std': null,
        'standard_serving_g': 100,
        'created_at': '2026-11-02T08:00:00+00:00',
      });
      await SyncService.instance.pushCustomItemsForSyncDomain();
      final row = foodWrites().single;
      expect(row.containsKey('protein_per_100g'), isFalse);
      expect(row.containsKey('protein_std'), isFalse);
    });

    test('an unreadable box means ON, and a stored true means OFF (M: catch '
        'returns false; M: polarity inverted)', () async {
      expect(SyncFlags.customFoodUnknownValuesEnabled, isTrue);
      await HiveService.instance.configBox.put(_switch, true);
      expect(SyncFlags.customFoodUnknownValuesEnabled, isFalse);
      await HiveService.instance.configBox.delete(_switch);
      await Hive.box('configBox').close();
      try {
        expect(SyncFlags.customFoodUnknownValuesEnabled, isTrue);
      } finally {
        await Hive.openBox('configBox');
      }
    });
  });

  group('round trip through the cloud', () {
    test('the pushed body, served back as the cloud row to a NEW device, '
        'restores with the unknown still unknown: key present and null (M: the '
        'restore strips nulls)', () async {
      await createWithProtein(null);
      await SyncService.instance.pushCustomItemsForSyncDomain();
      final body = Map<String, dynamic>.from(foodWrites().last);
      expect(body.containsKey('protein_per_100g'), isTrue);
      expect(body['protein_per_100g'], isNull);

      // A NEW device: nothing held locally.
      await HiveService.instance.customBox.clear();
      h.server.pagedTables['user_custom_foods'] = [body];
      h.server.pagedTables['user_custom_exercises'] = [];
      await SyncService.instance.restoreCustomItemsForSyncDomain();

      final keys = HiveService.instance.customBox.keys
          .whereType<String>()
          .where((k) => k.startsWith('custom_food_'))
          .toList();
      expect(keys, hasLength(1));
      final restored =
          Map<String, dynamic>.from(HiveService.instance.customBox.get(keys.single) as Map);
      expect(restored.containsKey('protein_per_100g'), isTrue);
      expect(restored['protein_per_100g'], isNull);
      expect(restored['calories_per_100g'], 120);
      expect(restored['carbs_per_100g'], 20);
    });
  });
}
