// test/sync/custom_food_lock_sync_test.dart
//
// Programme step 4c (OI-588, plan docs/plans/custom-food-lock.md 2.3 and 2.4):
// what the cloud holds for `approved` reaches a HELD food on a restore
// (`NutritionWriteService.adoptCloudApprovedFoods`, called by
// `_restoreCustomFoods`), and the push never sends `approved` again.
//
// Mutants (each reddens a test below): collect AFTER the name / id skips;
// collect `approved == false` rows only / true rows only (no lowering); the
// copy bumps `updated_at` or touches `type`; the loop stops at the first key
// of the id; the row is read BEFORE the lock (resurrects a deleted food); a
// queued or drained id is adopted; no owner re-check; the switch ignored; no
// `.timeout` on the restore's call; the push still sends a local true.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/pending_custom_food_deletes.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart';
import 'sync_domain_skip_harness.dart';

const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _idB = 'bbbbbbbb-1111-2222-3333-444444444444';
const _at = '2026-11-02T08:00:00+00:00';

Map<String, dynamic> _local(String id, String name, {bool? approved}) => {
      'id': id,
      'name': name,
      'calories_per_100g': 120,
      'protein_per_100g': 5,
      'carbs_per_100g': 20,
      'fat_per_100g': 3,
      'standard_serving_g': 100,
      'times_logged': 7,
      'type': 'food',
      'submitted_to_db': true,
      if (approved != null) 'approved': approved,
      'created_at': _at,
      'updated_at': '2026-11-03T08:00:00+00:00',
    };

Map<String, dynamic> _cloud(String id, String name, {Object? approved = true}) =>
    {
      'id': id,
      'user_id': kTestUserId,
      'name': name,
      'calories_per_100g': 120,
      'protein_per_100g': 5,
      'carbs_per_100g': 20,
      'fat_per_100g': 3,
      'standard_serving_g': 100,
      'submitted_to_db': true,
      if (approved != 'absent') 'approved': approved,
      'created_at': _at,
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
    NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests = null;
    SyncService.customItemRequestTimeoutForTests = null;
    PendingCustomFoodDeletes.drained.clear();
    await h.tearDown();
  });

  Future<void> restore(List<Map<String, dynamic>> cloudRows) async {
    h.server.pagedTables['user_custom_foods'] = cloudRows;
    h.server.pagedTables['user_custom_exercises'] = [];
    await SyncService.instance.restoreCustomItemsForSyncDomain();
  }

  Map<String, dynamic> row(String key) => Map<String, dynamic>.from(
      HiveService.instance.customBox.get(key) as Map);

  List<Map<String, dynamic>> foodWrites() => [
        for (final r in h.server.writesTo('user_custom_foods')) ...r.rows,
      ];

  group('adoption on restore', () {
    test('a HELD food the cloud approved becomes approved locally and ONLY '
        '`approved` changes (M: updated_at bumped, type touched, content '
        'replaced)', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _local(_idA, 'Dal', approved: false));
      final before = row('custom_food_1');
      await restore([_cloud(_idA, 'Dal')]);
      final after = row('custom_food_1');
      expect(after['approved'], isTrue);
      expect({...after}..remove('approved'), {...before}..remove('approved'),
          reason: 'every other byte of the row stays (no updated_at bump, no '
              'type stamp, the content is the device copy)');
    });

    test('a food the cloud approved is adopted even when its NAME or id is '
        'held and the loop skips it, and when the device holds a row with NO '
        'approved key (M: collected after the skips)', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal'));
      await restore([_cloud(_idA, 'Dal Old Name')]);
      expect(row('custom_food_1')['approved'], isTrue);
    });

    test('EVERY key of the id is adopted (4a stale keys) (M: stops at the '
        'first key)', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _local(_idA, 'Dal', approved: false));
      await box.put('custom_food_2', _local(_idA, 'Dal', approved: false));
      await restore([_cloud(_idA, 'Dal')]);
      expect(row('custom_food_1')['approved'], isTrue);
      expect(row('custom_food_2')['approved'], isTrue);
    });

    test('the cloud MIRRORS both ways: false lowers a local true, null counts '
        'as false (M: true only)', () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _local(_idA, 'Dal', approved: true));
      await box.put('custom_food_2', _local(_idB, 'Roti', approved: true));
      await restore([
        _cloud(_idA, 'Dal', approved: false),
        _cloud(_idB, 'Roti', approved: null),
      ]);
      expect(row('custom_food_1')['approved'], isFalse);
      expect(row('custom_food_2')['approved'], isFalse);
    });

    test('a cloud row WITHOUT the approved key says nothing: a local true '
        'stays (M: absent read as false)', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: true));
      await restore([_cloud(_idA, 'Dal', approved: 'absent')]);
      expect(row('custom_food_1')['approved'], isTrue);
    });

    test('an equal value writes nothing (no churn on every launch)', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: true));
      final before = row('custom_food_1');
      await restore([_cloud(_idA, 'Dal')]);
      expect(row('custom_food_1'), before);
    });

    test('an equal value is not even PUT again: the box is silent (M: the '
        'equal-value skip removed, one Hive write and one UI wake per launch)',
        () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: true));
      var events = 0;
      final sub = HiveService.instance.customBox
          .watch()
          .listen((_) => events++);
      await restore([_cloud(_idA, 'Dal')]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();
      expect(events, 0);
    });

    test('with the DELETE switch engaged a queue entry is not read: the id is '
        'adopted (M: the queue always read)', () async {
      await HiveService.instance.configBox
          .put('disable_custom_food_delete', true);
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: false));
      await PendingCustomFoodDeletes.add(
          id: _idA, name: 'Dal', deletedAtMs: 1);
      await NutritionWriteService.instance
          .adoptCloudApprovedFoods(kTestUserId, {_idA: true});
      expect(row('custom_food_1')['approved'], isTrue);
    });

    test('a NOT held row still lands whole, approved included', () async {
      await restore([_cloud(_idA, 'Cloud Dal')]);
      expect(row('custom_food_$_idA')['approved'], isTrue);
    });

    test('a queued delete id and a drained id are NOT adopted (M: adopted)',
        () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _local(_idA, 'Dal', approved: false));
      await box.put('custom_food_2', _local(_idB, 'Roti', approved: false));
      await PendingCustomFoodDeletes.add(
          id: _idA, name: 'Dal', deletedAtMs: 1);
      PendingCustomFoodDeletes.drained.add(_idB);
      await NutritionWriteService.instance.adoptCloudApprovedFoods(
          kTestUserId, {_idA: true, _idB: true});
      expect(row('custom_food_1')['approved'], isFalse);
      expect(row('custom_food_2')['approved'], isFalse);
    });

    test('a call for ANOTHER owner changes nothing (M: no owner re-check)',
        () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: false));
      await NutritionWriteService.instance.adoptCloudApprovedFoods(
          '99999999-aaaa-bbbb-cccc-dddddddddddd', {_idA: true});
      expect(row('custom_food_1')['approved'], isFalse);
    });

    test('the live account and the Hive owner are BOTH checked: each alone '
        'stops the adoption (M: one of the two checks removed)', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: false));
      const other = '77777777-aaaa-bbbb-cccc-dddddddddddd';
      try {
        // The account says "other" while the Hive owner is still the test user.
        HiveUserSession.debugCurrentUidResolverForTests = () => other;
        await NutritionWriteService.instance
            .adoptCloudApprovedFoods(kTestUserId, {_idA: true});
        expect(row('custom_food_1')['approved'], isFalse,
            reason: 'the account changed (ownerChangedSince)');
        // The account and the call agree on "other"; the Hive owner is not.
        await NutritionWriteService.instance
            .adoptCloudApprovedFoods(other, {_idA: true});
        expect(row('custom_food_1')['approved'], isFalse,
            reason: 'the Hive owner is not the caller');
      } finally {
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      }
      await NutritionWriteService.instance
          .adoptCloudApprovedFoods(kTestUserId, {_idA: true});
      expect(row('custom_food_1')['approved'], isTrue,
          reason: 'control: the right owner adopts');
    });

    test('the switch SET: nothing is adopted (M: switch ignored)', () async {
      await HiveService.instance.configBox
          .put('disable_custom_food_lock', true);
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: false));
      await restore([_cloud(_idA, 'Dal')]);
      expect(row('custom_food_1')['approved'], isFalse);
    });

    test('adoption re-reads INSIDE the lock: a delete parked in its lock '
        'while adoption is queued behind it leaves no food back '
        '(M: row read before the lock)', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: false));
      final gate = Completer<void>();
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final del = NutritionWriteService.instance.deleteCustomFood(_idA);
      await parked.future;
      final adopt = NutritionWriteService.instance
          .adoptCloudApprovedFoods(kTestUserId, {_idA: true});
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(row('custom_food_1')['approved'], isFalse,
          reason: 'adoption waits for the writer lock (M: no lock)');
      gate.complete();
      expect((await del).success, isTrue);
      await adopt;
      expect(
          HiveService.instance.customBox.keys
              .whereType<String>()
              .where((k) => k.startsWith('custom_food_')),
          isEmpty,
          reason: 'the food was deleted first: adoption must not bring it back');
    });

    test('adoption WAITS for the writer lock: while a delete of ANOTHER food '
        'holds it, nothing is adopted; once released it is (M: no lock)',
        () async {
      final box = HiveService.instance.customBox;
      await box.put('custom_food_1', _local(_idA, 'Dal', approved: false));
      await box.put('custom_food_2', _local(_idB, 'Roti', approved: false));
      final gate = Completer<void>();
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final del = NutritionWriteService.instance.deleteCustomFood(_idB);
      await parked.future;
      final adopt = NutritionWriteService.instance
          .adoptCloudApprovedFoods(kTestUserId, {_idA: true});
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(row('custom_food_1')['approved'], isFalse,
          reason: 'the lock is held by the parked delete');
      gate.complete();
      await del;
      await adopt;
      expect(row('custom_food_1')['approved'], isTrue);
    });

    test('a writer stuck in its lock does not stall the restore past the '
        'bound (M: no .timeout)', () async {
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 200);
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: false));
      final gate = Completer<void>();
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      await HiveService.instance.customBox
          .put('custom_food_2', _local(_idB, 'Roti', approved: false));
      final parkedDelete = NutritionWriteService.instance.deleteCustomFood(_idB);
      await parked.future;
      final sw = Stopwatch()..start();
      await restore([_cloud(_idA, 'Dal')]).timeout(const Duration(seconds: 10));
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)),
          reason: 'the restore returned although the lock was held');
      gate.complete();
      await parkedDelete;
    });
  });

  group('push', () {
    test('adoption does not change the push fingerprint: no re-push after '
        'an adoption (M: approved in the payload)', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', _local(_idA, 'Dal', approved: false));
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(foodWrites(), hasLength(1));
      h.server.clear();

      await restore([_cloud(_idA, 'Dal')]);
      expect(row('custom_food_1')['approved'], isTrue);
      h.server.clear();
      await SyncService.instance.pushCustomItemsForSyncDomain();
      expect(foodWrites(), isEmpty,
          reason: 'only `approved` changed locally and it is not sent');
    });
  });
}
