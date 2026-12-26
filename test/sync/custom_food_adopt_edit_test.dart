// test/sync/custom_food_adopt_edit_test.dart
//
// OI-579 (plan docs/plans/custom-food-adopt-cloud-edit.md v3): a device that
// HOLDS a custom food adopts the content of another device's newer edit on a
// restore (`NutritionWriteService.adoptCloudFoodEdits`, called by
// `_restoreCustomFoods`), never over an edit it has not pushed. Honest
// fixtures: the cloud row is built from the payload a REAL push sent (so the
// device's stored fingerprint is real) and written the way PostgREST returns
// it (`+00:00` created_at, doubles, a null for every unknown column).
//
// Mutants (each reddens a test below): adopt without the unpushed-edit check
// (T2); adopt with a null baseline (T3b); decide "differs" by raw fingerprint
// (T9); drop the baseline capture / read it after the fetch / drop
// `storedFp == baselineFp` (T10); drop the stamp check (T10b); per-key instead
// of per-id (T8); record the cloud text instead of the local row (T1: the next
// push re-sends); skip the record (T1, T14); skip the owner re-check (T7);
// adopt a queued or drained id (T6); read the keys before the lock (T6c);
// write `approved` (T11); write `created_at` / bump `updated_at` / drop `type`
// / replace the row whole (T1); ignore the one-name rule (T5); ignore either
// switch (T15, T16); adopt a cloud null as the
// old local value (T4); skip the first-time record (T14).
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/pending_custom_food_deletes.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart';
import 'sync_domain_skip_harness.dart';

const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _idB = 'bbbbbbbb-1111-2222-3333-444444444444';
const _atLocal = '2026-11-02T08:00:00.123456'; // the writer: local time, no offset
const _atCloud = '2026-11-02T08:00:00.123456+00:00'; // PostgREST: timestamptz
const _u0 = '2026-11-03T08:00:00.000';

Map<String, dynamic> _local(String id, String name,
        {num cal = 120, String updatedAt = _u0, bool? approved}) =>
    {
      'id': id,
      'name': name,
      'calories_per_100g': cal,
      'protein_per_100g': 5,
      'carbs_per_100g': 20,
      'fat_per_100g': 3,
      'standard_serving_g': 100,
      'times_logged': 7,
      'type': 'food',
      'submitted_to_db': false,
      'is_custom': true,
      if (approved != null) 'approved': approved,
      'created_at': _atLocal,
      'updated_at': updatedAt,
    };

void main() {
  late SyncHarness h;
  setUp(() async {
    h = SyncHarness();
    await h.setUp();
    h.server.clear();
    PendingCustomFoodDeletes.drained.clear();
  });
  tearDown(() async {
    PendingCustomFoodDeletes.drained.clear();
    NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests = null;
    NutritionWriteService.onStateChanged = null;
    SyncService.customItemRequestTimeoutForTests = null;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    await h.tearDown();
  });

  Map<String, dynamic> row(String key) => Map<String, dynamic>.from(
      HiveService.instance.customBox.get(key) as Map);

  List<Map<String, dynamic>> foodWrites() => [
        for (final r in h.server.writesTo('user_custom_foods')) ...r.rows,
      ];

  String storedFpOf(String id) => SyncSkipIndex.readIndex(
      HiveService.instance.customBox,
      SyncSkipDomain.customItem.indexKey)['food:$id']!;

  Future<void> push() => SyncService.instance.pushCustomItemsForSyncDomain();

  Future<void> restore(List<Map<String, dynamic>> cloudRows) async {
    h.server.pagedTables['user_custom_foods'] = cloudRows;
    h.server.pagedTables['user_custom_exercises'] = [];
    await SyncService.instance.restoreCustomItemsForSyncDomain();
  }

  /// A device that PUSHED [local] under [key]: the stored fingerprint is real.
  /// Returns the cloud row as PostgREST would return what that push wrote.
  Future<Map<String, dynamic>> pushed(String key, Map<String, dynamic> local,
      {Map<String, Object?> over = const {}}) async {
    await HiveService.instance.customBox.put(key, local);
    await push();
    final id = local['id'] as String;
    final p = h.server.finalUpsertRow('user_custom_foods', {'id': id})!;
    final cloud = <String, dynamic>{
      ...p,
      for (final k in kCustomFoodValueKeys)
        k: p[k] is num ? (p[k] as num).toDouble() : null,
      'standard_serving_g': (p['standard_serving_g'] as num?)?.toDouble(),
      'standard_serving_desc': null,
      'weight_unit': null,
      'approved': false,
      'created_at': _atCloud,
      ...over,
    };
    h.server.clear();
    return cloud;
  }

  Future<List<BoxEvent>> watchDuring(String key, Future<void> Function() f) {
    final events = <BoxEvent>[];
    final sub = HiveService.instance.customBox
        .watch(key: key)
        .listen(events.add);
    return f().then((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();
      return events;
    });
  }

  group('adoption', () {
    test('T1 a pushed food takes the edit another device made: name and '
        'calories change; id, updated_at, type, created_at and a local-only '
        'key stay; the next push writes nothing (M: record the cloud text, '
        'skip the record, bump updated_at, write created_at, drop type, '
        'replace the whole row)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      final before = row('custom_food_1');
      final edited = {
        ...cloud,
        'name': 'Dal Fry',
        'calories_per_100g': 150.0
      };
      expect(customFoodContentDiffers(before, edited), isTrue);
      var wakes = 0;
      NutritionWriteService.onStateChanged = () => wakes++;
      final events = await watchDuring('custom_food_1', () => restore([edited]));
      expect(wakes, greaterThan(0),
          reason: 'an adoption that wrote refreshes the providers (M: '
              'the invalidation dropped: a late run after the request bound '
              'cannot rely on restoreCompletedTick)');
      final after = row('custom_food_1');
      expect(after['name'], 'Dal Fry');
      expect(after['calories_per_100g'], 150.0);
      for (final k in ['id', 'updated_at', 'type', 'created_at', 'is_custom']) {
        expect(after[k], before[k], reason: k);
      }
      expect(events, hasLength(1), reason: 'one write, no churn');
      await push();
      expect(foodWrites(), isEmpty,
          reason: 'the adopted row equals what the cloud holds: the recorded '
              'fingerprint is the LOCAL row\'s, so the push skips it');
    });

    test('T1b an unchanged food with the cloud\'s own formatting writes '
        'nothing (the false-newer regression: +00:00 created_at, 120.0 for 120, '
        'a null for every unknown column; M: raw fingerprint comparison)',
        () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      final before = row('custom_food_1');
      expect(customFoodContentDiffers(before, cloud), isFalse);
      var wakes = 0;
      NutritionWriteService.onStateChanged = () => wakes++;
      final events = await watchDuring('custom_food_1', () => restore([cloud]));
      expect(row('custom_food_1'), before);
      expect(events, isEmpty);
      expect(wakes, 0, reason: 'nothing written, nothing woken');
    });

    test('T2 an UNPUSHED local edit is never overwritten, and the next push '
        'sends it (M: no localFp == storedFp check)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await HiveService.instance.customBox.put('custom_food_1',
          _local(_idA, 'Dal', cal: 130, updatedAt: '2026-11-04T08:00:00.000'));
      final before = row('custom_food_1');
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]);
      expect(row('custom_food_1'), before);
      await push();
      expect(foodWrites().single['calories_per_100g'], 130);
      expect(foodWrites().single['name'], 'Dal');
    });

    test('T3 a food that was never pushed (no stored fingerprint) adopts '
        'nothing', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal'));
      final before = row('custom_food_1');
      await restore([
        {
          'id': _idA,
          'user_id': kTestUserId,
          'name': 'Dal Fry',
          'calories_per_100g': 150.0,
          'created_at': _atCloud,
        }
      ]);
      expect(row('custom_food_1'), before);
    });

    test('T3b a stored fingerprint PRESENT and a baseline of null (the '
        'preFetched call with no baseline): nothing adopted (M: a null '
        'baseline adopts)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      final before = row('custom_food_1');
      await SyncService.instance.restoreCustomFoodsFromRowsForTest(
          kTestUserId, [
        {...cloud, 'name': 'Dal Fry'}
      ]);
      expect(row('custom_food_1'), before);
      // control: the same rows WITH the baseline the restore would have read
      await SyncService.instance.restoreCustomFoodsFromRowsForTest(
          kTestUserId,
          [
            {...cloud, 'name': 'Dal Fry'}
          ],
          adoptBaseline: {
            _idA: CustomFoodBaselineEntry(
                storedFpOf(_idA), customFoodEditStamp([before])),
          });
      expect(row('custom_food_1')['name'], 'Dal Fry');
    });

    test('T4 a cloud null clears the local value, as a present null key '
        '(M: the old local value kept)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await restore([
        {...cloud, 'protein_per_100g': null}
      ]);
      expect(row('custom_food_1').containsKey('protein_per_100g'), isTrue);
      expect(row('custom_food_1')['protein_per_100g'], isNull);
    });

    test('T5 a rename onto a name another local food holds is skipped; a '
        'case-only rename of the same id is adopted (M: one-name rule '
        'ignored)', () async {
      final cloudA = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await HiveService.instance.customBox
          .put('custom_food_2', _local(_idB, 'Dal Fry'));
      await restore([
        {...cloudA, 'name': ' dal fry '}
      ]);
      expect(row('custom_food_1')['name'], 'Dal');
      await restore([
        {...cloudA, 'name': 'DAL'}
      ]);
      expect(row('custom_food_1')['name'], 'DAL');
    });

    test('T5b an empty cloud name adopts nothing', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await restore([
        {...cloud, 'name': '  ', 'calories_per_100g': 999.0}
      ]);
      expect(row('custom_food_1')['name'], 'Dal');
      expect(row('custom_food_1')['calories_per_100g'], 120);
    });

    test('T6 a queued delete id is NOT adopted (M: adopted)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await PendingCustomFoodDeletes.add(id: _idA, name: 'Dal', deletedAtMs: 1);
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]);
      expect(row('custom_food_1')['name'], 'Dal');
    });

    test('T6b a drained id is NOT adopted (M: adopted)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      PendingCustomFoodDeletes.drained.add(_idA);
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]);
      expect(row('custom_food_1')['name'], 'Dal');
    });

    test('T7 the account and the Hive owner are BOTH checked inside the lock '
        '(M: either removed)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      final before = row('custom_food_1');
      final base = {
        _idA: CustomFoodBaselineEntry('F', customFoodEditStamp([before])),
      };
      final rows = [
        {...cloud, 'name': 'Dal Fry'}
      ];
      Future<int> call(String user) =>
          NutritionWriteService.instance.adoptCloudFoodEdits(user, rows,
              baseline: base,
              fingerprint: (_) => 'F',
              readStored: () => {'food:$_idA': 'F'},
              recordConfirmed: (_) async {});
      const other = '77777777-aaaa-bbbb-cccc-dddddddddddd';
      HiveUserSession.debugCurrentUidResolverForTests = () => other;
      expect(await call(kTestUserId), 0, reason: 'the account changed');
      expect(await call(other), 0, reason: 'the Hive owner is not the caller');
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      expect(row('custom_food_1')['name'], 'Dal');
      expect(await call(kTestUserId), 1, reason: 'control: the owner adopts');
      expect(row('custom_food_1')['name'], 'Dal Fry');
    });

    test('T8 two keys holding one id, both equal to the stored state: BOTH '
        'adopted; one of them an unpushed edit: NEITHER (M: per key)',
        () async {
      final box = HiveService.instance.customBox;
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await box.put('custom_food_2', _local(_idA, 'Dal'));
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]);
      expect(row('custom_food_1')['name'], 'Dal Fry');
      expect(row('custom_food_2')['name'], 'Dal Fry');

      await box.put('custom_food_2',
          _local(_idA, 'Dal Fry', cal: 130, updatedAt: '2026-11-05T00:00:00'));
      final b1 = row('custom_food_1');
      final b2 = row('custom_food_2');
      await restore([
        {...cloud, 'name': 'Dal Tadka'}
      ]);
      expect(row('custom_food_1'), b1);
      expect(row('custom_food_2'), b2);
    });

    test('T8b two keys where one already holds the cloud content: only the '
        'other is written (M: a no-op row written)', () async {
      final box = HiveService.instance.customBox;
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await box.put('custom_food_2', _local(_idA, 'Dal'));
      final edited = {...cloud, 'name': 'Dal Fry'};
      await box.put('custom_food_2', {...row('custom_food_2'), 'name': 'Dal Fry'});
      // key 2 now differs from stored (it is "an unpushed edit"): nothing moves
      final events1 = await watchDuring('custom_food_1', () => restore([edited]));
      expect(events1, isEmpty);
    });

    test('T11 `approved` is never written by the content adoption: a cloud row '
        'WITHOUT the key leaves a local true; with the lock switch engaged a '
        'cloud true is not copied into a local false (M: approved written)',
        () async {
      final cloud = await pushed(
          'custom_food_1', _local(_idA, 'Dal', approved: true));
      final noKey = {...cloud, 'name': 'Dal Fry'}..remove('approved');
      await restore([noKey]);
      expect(row('custom_food_1')['name'], 'Dal Fry');
      expect(row('custom_food_1')['approved'], isTrue);

      await HiveService.instance.configBox
          .put('disable_custom_food_lock', true);
      await HiveService.instance.customBox.clear();
      h.server.clear();
      final c2 =
          await pushed('custom_food_1', _local(_idB, 'Roti', approved: false));
      await restore([
        {...c2, 'name': 'Roti 2', 'approved': true}
      ]);
      expect(row('custom_food_1')['name'], 'Roti 2');
      expect(row('custom_food_1')['approved'], isFalse,
          reason: 'step 4c\'s adoption owns approved; with its switch '
              'engaged the content adoption must not write it either');
    });

    test('T12 a throwing fingerprint closure and a throwing stored reader '
        'adopt nothing and do not throw', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      final before = row('custom_food_1');
      final base = {
        _idA: CustomFoodBaselineEntry('F', customFoodEditStamp([before])),
      };
      final rows = [
        {...cloud, 'name': 'Dal Fry'}
      ];
      expect(
          await NutritionWriteService.instance.adoptCloudFoodEdits(
              kTestUserId, rows,
              baseline: base,
              fingerprint: (_) => throw StateError('boom'),
              readStored: () => {'food:$_idA': 'F'},
              recordConfirmed: (_) async {}),
          0);
      expect(
          await NutritionWriteService.instance.adoptCloudFoodEdits(
              kTestUserId, rows,
              baseline: base,
              fingerprint: (_) => 'F',
              readStored: () => throw StateError('boom'),
              recordConfirmed: (_) async {}),
          0);
      expect(row('custom_food_1'), before);
    });

    test('T13 THE DONE-WHEN TEST: device 2 renamed, device 1 restores, device '
        '1 then edits the calories from the repository row and pushes: the '
        'wire payload carries the adopted name', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]);
      // The sheet is prefilled from the REPOSITORY row, never a literal.
      final shown = (HiveService.instance.customBox.get('custom_food_1') as Map);
      final res = await NutritionWriteService.instance.upsertCustomFood(
        id: shown['id'] as String,
        name: shown['name'] as String,
        caloriesPer100g: 140,
        proteinPer100g: (shown['protein_per_100g'] as num).toDouble(),
        carbsPer100g: (shown['carbs_per_100g'] as num).toDouble(),
        fatPer100g: (shown['fat_per_100g'] as num).toDouble(),
        servingG: 100,
      );
      expect(res.success, isTrue);
      await push();
      final sent = foodWrites().last;
      expect(sent['name'], 'Dal Fry');
      expect(sent['calories_per_100g'], 140);
    });

    test('T14 a row the restore writes for the first time is recorded as '
        'confirmed: the next push skips it and a changed cloud row is adopted '
        'with no push in between; put-if-absent keeps an existing entry '
        '(M: no first-time record)', () async {
      final cloud = {
        'id': _idA,
        'user_id': kTestUserId,
        'name': 'Roti',
        'calories_per_100g': 250.0,
        'protein_per_100g': 9.0,
        'carbs_per_100g': 40.0,
        'fat_per_100g': 3.0,
        'fiber_per_100g': null,
        'standard_serving_g': 100.0,
        'standard_serving_desc': null,
        'weight_unit': null,
        'times_logged': 0,
        'submitted_to_db': false,
        'approved': false,
        'created_at': _atCloud,
      };
      await restore([cloud]);
      expect(row('custom_food_$_idA')['name'], 'Roti');
      await push();
      expect(foodWrites(), isEmpty, reason: 'the restored row equals the cloud');
      await restore([
        {...cloud, 'name': 'Roti Plain'}
      ]);
      expect(row('custom_food_$_idA')['name'], 'Roti Plain',
          reason: 'a restored device adopts without ever having pushed');
    });

    test('T14b put-if-absent: an id that already has a stored entry keeps it '
        'when the restore writes its row for the first time (M: the record '
        'overwrites)', () async {
      final box = HiveService.instance.customBox;
      await box.put(SyncSkipDomain.customItem.indexKey,
          <String, String>{'food:$_idA': 'preexisting'});
      await restore([
        {
          'id': _idA,
          'user_id': kTestUserId,
          'name': 'Roti',
          'calories_per_100g': 250.0,
          'created_at': _atCloud,
        }
      ]);
      expect(row('custom_food_$_idA')['name'], 'Roti');
      expect(storedFpOf(_idA), 'preexisting');
    });

    test('T14c the customItem hash-skip kill switch on: nothing is recorded, '
        'by the first-time restore or by an adoption (M: recorded anyway)',
        () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await HiveService.instance.configBox
          .put(SyncSkipDomain.customItem.killSwitchKey, true);
      await HiveService.instance.customBox
          .delete(SyncSkipDomain.customItem.indexKey);
      await restore([
        {...cloud, 'id': _idB, 'name': 'Other'}
      ]);
      expect(
          SyncSkipIndex.readIndex(HiveService.instance.customBox,
              SyncSkipDomain.customItem.indexKey),
          isEmpty);
    });

    test('T14d the kill switch on: an ADOPTION records nothing either (the '
        'stored fingerprint stays the old one) (M: recorded anyway)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      final storedBefore = storedFpOf(_idA);
      await HiveService.instance.configBox
          .put(SyncSkipDomain.customItem.killSwitchKey, true);
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]);
      expect(row('custom_food_1')['name'], 'Dal Fry');
      expect(storedFpOf(_idA), storedBefore);
    });

    test('T6c the keys and their stamp are read INSIDE the lock: an edit '
        'queued before the adoption is seen by it, so the adoption skips and '
        'the edit stands (M: no lock / keys read before it)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      final before = row('custom_food_1');
      final base = {
        _idA: CustomFoodBaselineEntry('F', customFoodEditStamp([before])),
      };
      final editing = NutritionWriteService.instance.upsertCustomFood(
        id: _idA,
        name: 'Dal',
        caloriesPer100g: 135,
        proteinPer100g: 5,
        carbsPer100g: 20,
        fatPer100g: 3,
        servingG: 100,
      );
      final adopting = NutritionWriteService.instance.adoptCloudFoodEdits(
          kTestUserId,
          [
            {...cloud, 'name': 'Dal Fry'}
          ],
          baseline: base,
          fingerprint: (_) => 'F',
          readStored: () => {'food:$_idA': 'F'},
          recordConfirmed: (_) async {});
      expect((await editing).success, isTrue);
      expect(await adopting, 0, reason: 'the edit moved the stamp first');
      expect(row('custom_food_1')['name'], 'Dal');
      expect(row('custom_food_1')['calories_per_100g'], 135);
    });

    test('T18 THE LATE RUN: the writer lock is parked by another food\'s '
        'delete, a local edit queues behind it, the restore\'s adoption queues '
        'behind the edit and the restore\'s request bound fires; once the lock '
        'is released the late adoption sees the edit (the stamp moved) and '
        'changes nothing (M: no stamp check / keys read before the lock)',
        () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await HiveService.instance.customBox
          .put('custom_food_2', _local(_idB, 'Roti'));
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () => parked.future;
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 80);
      final deleting = NutritionWriteService.instance.deleteCustomFood(_idB);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final editing = NutritionWriteService.instance.upsertCustomFood(
        id: _idA,
        name: 'Dal',
        caloriesPer100g: 135,
        proteinPer100g: 5,
        carbsPer100g: 20,
        fatPer100g: 3,
        servingG: 100,
      );
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]); // returns after the bound, the adoption still queued
      expect(row('custom_food_1')['calories_per_100g'], 120,
          reason: 'the edit has not run yet: the lock is parked');
      expect(row('custom_food_1')['name'], 'Dal',
          reason: 'the adoption is queued behind the parked lock: it has not '
              'read or written anything yet (M: no lock)');
      parked.complete();
      await deleting;
      expect((await editing).success, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(row('custom_food_1')['name'], 'Dal');
      expect(row('custom_food_1')['calories_per_100g'], 135,
          reason: 'the late adoption must not undo the edit');
    });

    test('T19 the keys are written BEFORE the fingerprint is recorded: when '
        'the record runs the box already holds the adopted row (M: record '
        'first, then putAll: a failed write would leave the adopted '
        'fingerprint over the OLD row and the next push would re-send the old '
        'content over the other device\'s edit)', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      final before = row('custom_food_1');
      var seenAtRecord = '';
      final adopted = await NutritionWriteService.instance.adoptCloudFoodEdits(
          kTestUserId,
          [
            {...cloud, 'name': 'Dal Fry'}
          ],
          baseline: {
            _idA: CustomFoodBaselineEntry('F', customFoodEditStamp([before])),
          },
          fingerprint: (_) => 'F',
          readStored: () => {'food:$_idA': 'F'},
          recordConfirmed: (_) async {
            seenAtRecord = row('custom_food_1')['name'] as String;
          });
      expect(adopted, 1);
      expect(seenAtRecord, 'Dal Fry');
    });

    test('T20 the edit-sync switch engaged: a first-time restored row is NOT '
        'recorded (engaged = the old restore) (M: `editSync &&` dropped from '
        'the first-time record)', () async {
      await HiveService.instance.configBox
          .put('disable_custom_food_edit_sync', true);
      await restore([
        {
          'id': _idA,
          'user_id': kTestUserId,
          'name': 'Roti',
          'calories_per_100g': 250.0,
          'created_at': _atCloud,
        }
      ]);
      expect(
          SyncSkipIndex.readIndex(HiveService.instance.customBox,
              SyncSkipDomain.customItem.indexKey),
          isEmpty);
    });

    test('T15 the adopt switch engaged: today\'s restore, nothing adopted, '
        'nothing recorded', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await HiveService.instance.configBox
          .put('disable_custom_food_adopt_edit', true);
      final before = row('custom_food_1');
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]);
      expect(row('custom_food_1'), before);
      h.server.clear();
      await HiveService.instance.customBox.delete('custom_food_1');
      await restore([cloud]);
      await push();
      expect(foodWrites(), hasLength(1),
          reason: 'switch engaged: a first-time restored row is not recorded, '
              'so the push sends it as before');
    });

    test('T16 the edit-sync switch engaged: nothing adopted', () async {
      final cloud = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await HiveService.instance.configBox
          .put('disable_custom_food_edit_sync', true);
      final before = row('custom_food_1');
      await restore([
        {...cloud, 'name': 'Dal Fry'}
      ]);
      expect(row('custom_food_1'), before);
    });
  });

  group('the race and the ABA hole (a read held in the stub)', () {
    test('T10 the user\'s edit is pushed between the cloud read and the lock: '
        'nothing is adopted, local and cloud both keep the edit (M: baseline '
        'dropped, read after the fetch, or storedFp == baselineFp dropped)',
        () async {
      final c0 = await pushed('custom_food_1', _local(_idA, 'Dal'));
      h.server.pagedTables['user_custom_foods'] = [c0];
      h.server.pagedTables['user_custom_exercises'] = [];
      // C0 differs from what the user is about to push.
      final hold = h.server.hold('user_custom_foods', method: 'GET');
      final restoring = SyncService.instance.restoreCustomItemsForSyncDomain();
      await hold.arrived;
      await HiveService.instance.customBox.put('custom_food_1',
          _local(_idA, 'Dal', cal: 130, updatedAt: '2026-11-04T08:00:00.000'));
      await push();
      expect(foodWrites().single['calories_per_100g'], 130);
      hold.release();
      await restoring;
      expect(row('custom_food_1')['calories_per_100g'], 130,
          reason: 'the stale cloud read must not undo the pushed edit');
      h.server.clear();
      await push();
      expect(foodWrites(), isEmpty);
    });

    test('T10a an edit made BEFORE the restore started and still unpushed, '
        'whose push is confirmed while the cloud read is held: nothing is '
        'adopted (the stamp did not move: only the stored fingerprint '
        'did) (M: `storedFp == baselineFp` dropped)', () async {
      final c0 = await pushed('custom_food_1', _local(_idA, 'Dal'));
      await HiveService.instance.customBox.put('custom_food_1',
          _local(_idA, 'Dal', cal: 130, updatedAt: '2026-11-04T08:00:00.000'));
      h.server.pagedTables['user_custom_foods'] = [c0];
      h.server.pagedTables['user_custom_exercises'] = [];
      final hold = h.server.hold('user_custom_foods', method: 'GET');
      final restoring = SyncService.instance.restoreCustomItemsForSyncDomain();
      await hold.arrived;
      await push();
      expect(foodWrites().single['calories_per_100g'], 130);
      hold.release();
      await restoring;
      expect(row('custom_food_1')['calories_per_100g'], 130,
          reason: 'the cloud read predates the push of this very edit');
    });

    test('T10b the ABA: an edit and its revert, each pushed, return the stored '
        'fingerprint to the baseline\'s; the held read still carries the first '
        'edit: nothing is adopted (M: the stamp check dropped)', () async {
      final c0 = await pushed('custom_food_1', _local(_idA, 'Dal'));
      // What the cloud said when the restore read it: the first edit's content.
      h.server.pagedTables['user_custom_foods'] = [
        {...c0, 'calories_per_100g': 130.0}
      ];
      h.server.pagedTables['user_custom_exercises'] = [];
      final hold = h.server.hold('user_custom_foods', method: 'GET');
      final restoring = SyncService.instance.restoreCustomItemsForSyncDomain();
      await hold.arrived;
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1',
          _local(_idA, 'Dal', cal: 130, updatedAt: '2026-11-04T08:00:00.000'));
      await push();
      await box.put('custom_food_1',
          _local(_idA, 'Dal', cal: 120, updatedAt: '2026-11-04T09:00:00.000'));
      await push();
      final before = row('custom_food_1');
      hold.release();
      await restoring;
      expect(row('custom_food_1'), before,
          reason: 'the user\'s revert must not be undone by the first edit');
    });
  });

  test('T17 the keys of an id go in ONE putAll (source pin, presence only)',
      () {
    final src = File('lib/core/services/nutrition_write_service.dart')
        .readAsStringSync();
    final i = src.indexOf('Future<int> adoptCloudFoodEdits(');
    final body = src.substring(i, src.indexOf('/// APK Test #12.4', i));
    expect('await box.putAll(changes)'.allMatches(body).length, 1);
    expect(body.contains('await box.put('), isFalse);
  });
}
