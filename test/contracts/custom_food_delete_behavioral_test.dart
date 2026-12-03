// test/contracts/custom_food_delete_behavioral_test.dart
//
// Programme step 4b (OI-577, plan docs/plans/custom-food-delete.md): deleting a
// custom food through ONE writer, `NutritionWriteService.deleteCustomFood`,
// with the cloud delete QUEUED FIRST (`PendingCustomFoodDeletes`) and judged by
// `settleQueuedCustomFoodDelete` under the writer's lock.
//
// Real Hive through `setUpHiveForTests`; the real writer, queue and repository.
// No Supabase client (the owner is 'anon'; the background sync a success fires
// returns at once: no live user). The drain, the slot and the restore are in
// test/sync/custom_food_delete_sync_test.dart.
//
// Mutants (each reddens a test below; the diagnose records the run): queue
// AFTER the key removal; settle without the lock; settle judging "any key
// holds the id"; the settle comparison direction (>= vs <); a lax digits parse;
// no cancel in create / edit; no drained.remove in create; cancel before the
// duplicate refusal; a failed removal that cancels by pair, or not at all;
// cancelFor swallowing its error; remove by id only; add replacing a queued
// entry; the growable copy replaced by read(); switch polarity.
//
// A plain test(), not testWidgets: real file I/O inside testWidgets hangs
// (CLAUDE.md section 4.9).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/pending_custom_food_deletes.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import '../helpers/hive_test_setup.dart';

const _uuidA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _uuidB = 'bbbbbbbb-1111-2222-3333-444444444444';
const _switch = 'disable_custom_food_delete';

Map<String, dynamic> _stored(String? id, String name) => {
      if (id != null) 'id': id,
      'name': name,
      'calories_per_100g': 120,
      'protein_per_100g': 5,
      'carbs_per_100g': 20,
      'fat_per_100g': 3,
      'standard_serving_g': 100,
      'submitted_to_db': false,
      'created_at': '2026-11-02T08:00:00+00:00',
    };

List<String> _foodKeys() => HiveService.instance.customBox.keys
    .whereType<String>()
    .where((k) => k.startsWith('custom_food_'))
    .toList();

Future<void> _put(String key, Map<String, dynamic> row) =>
    HiveService.instance.customBox.put(key, row);

Future<WriteResult> _create(String name) =>
    NutritionWriteService.instance.upsertCustomFood(
      name: name,
      caloriesPer100g: 120,
      proteinPer100g: 5,
      carbsPer100g: 20,
      fatPer100g: 3,
      servingG: 100,
    );

Future<WriteResult> _edit(String id, String name) =>
    NutritionWriteService.instance.upsertCustomFood(
      id: id,
      name: name,
      caloriesPer100g: 120,
      proteinPer100g: 5,
      carbsPer100g: 20,
      fatPer100g: 3,
      servingG: 100,
    );

Future<WriteResult> _delete(String id) =>
    NutritionWriteService.instance.deleteCustomFood(id);

/// The v5 id the writer mints for [name] ('anon' owner, no Supabase client).
String _mintedId(String name) => customFoodV5Id('anon', name);

List<Map<String, dynamic>> _queue() => PendingCustomFoodDeletes.read();

void main() {
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    PendingCustomFoodDeletes.drained.clear();
  });

  tearDown(() async {
    NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests = null;
    NutritionWriteService.debugRemoveCustomFoodKeyForTests = null;
    PendingCustomFoodDeletes.debugOnRemoveForTests = null;
    PendingCustomFoodDeletes.drained.clear();
    await tearDownHiveForTests(dir);
  });

  group('the queue', () {
    test('add is a no-op for a queued id: the older entry keeps its time '
        '(M: add replaces the entry)', () async {
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 100);
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 900);
      expect(_queue(), hasLength(1));
      expect(_queue().single['deleted_at_ms'], 100);
    });

    test('the first add on a fresh box works (the growable copy, OI-270) '
        '(M: _growable replaced by read(), the const [] throws)', () async {
      expect(_queue(), isEmpty);
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 5);
      await PendingCustomFoodDeletes.remove(_uuidB, 5); // remove on a non-entry
      expect(_queue(), hasLength(1));
    });

    test('read is total: an entry without a String id or an int time is not '
        'an entry', () async {
      await HiveService.instance.userBox.put('pending_custom_food_deletes', [
        {'id': 7, 'name': 'x', 'deleted_at_ms': 1},
        {'id': _uuidA, 'name': 'x'},
        {'id': _uuidB, 'name': 'ok', 'deleted_at_ms': 3},
        'junk',
      ]);
      expect(_queue().map((e) => e['id']), [_uuidB]);
    });

    test('remove takes the PAIR: a newer second entry of the id stays '
        '(M: remove by id only)', () async {
      await HiveService.instance.userBox.put('pending_custom_food_deletes', [
        {'id': _uuidA, 'name': 'A', 'deleted_at_ms': 100},
        {'id': _uuidA, 'name': 'A', 'deleted_at_ms': 200},
      ]);
      await PendingCustomFoodDeletes.remove(_uuidA, 100);
      expect(_queue().single['deleted_at_ms'], 200);
      expect(PendingCustomFoodDeletes.isQueued(_uuidA, 100), isFalse);
      expect(PendingCustomFoodDeletes.isQueued(_uuidA, 200), isTrue);
    });

    test('cancelFor takes every entry of the id and no other', () async {
      await HiveService.instance.userBox.put('pending_custom_food_deletes', [
        {'id': _uuidA, 'name': 'A', 'deleted_at_ms': 100},
        {'id': _uuidA, 'name': 'A', 'deleted_at_ms': 200},
        {'id': _uuidB, 'name': 'B', 'deleted_at_ms': 300},
      ]);
      await PendingCustomFoodDeletes.cancelFor(_uuidA);
      expect(_queue().map((e) => e['id']), [_uuidB]);
    });

    test('cancelFor does NOT swallow an error: a failed cancel fails the '
        'create BEFORE its put (M: cancelFor swallows)', () async {
      await PendingCustomFoodDeletes.add(
          id: _mintedId('Dal'), name: 'Dal', deletedAtMs: 5);
      await HiveService.instance.userBox.close();
      final r = await _create('Dal');
      expect(r.success, isFalse);
      expect(_foodKeys(), isEmpty,
          reason: 'a re-created food must never sit next to an entry that '
              'was not cancelled');
    });
  });

  group('the ordering around the put and the queue write (B-pass fold)', () {
    test('an EDIT whose cancel fails fails BEFORE its put: the stored row is '
        'untouched (M: the edit puts first and cancels second)', () async {
      await _put('custom_food_1', _stored(_uuidA, 'Dal'));
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'Dal', deletedAtMs: 5);
      await HiveService.instance.userBox.close();
      final r = await _edit(_uuidA, 'Dal Fry');
      expect(r.success, isFalse);
      expect((HiveService.instance.customBox.get('custom_food_1') as Map)['name'],
          'Dal',
          reason: 'a put that lands before a failed cancel leaves an edited '
              'row on a key the next settle calls a remainder');
    });

    test('a failing QUEUE step fails the delete with every key intact '
        '(M: the queue write wrapped in a catch that carries on)', () async {
      await _put('custom_food_1', _stored(_uuidA, 'Dal'));
      await HiveService.instance.userBox.close();
      final r = await _delete(_uuidA);
      expect(r.success, isFalse);
      expect(_foodKeys(), ['custom_food_1']);
      expect(FoodRepository.instance.getCustomFoods().single['name'], 'Dal');
    });

    test('shownCustomFoodId: the stored id, else the key suffix (the one rule '
        'of the writer, the settle and the drain)', () {
      expect(shownCustomFoodId('custom_food_5', {'id': _uuidA}), _uuidA);
      expect(shownCustomFoodId('custom_food_5', {'name': 'x'}), '5');
      expect(shownCustomFoodId('custom_food_$_uuidB', {}), _uuidB);
    });
  });

  group('deleteCustomFood', () {
    test('removes every local key of the id and queues ONE entry with the '
        'stored uuid, the name and the time', () async {
      await _put('custom_food_1', _stored(_uuidA, 'Dal'));
      await _put('custom_food_2', _stored(_uuidA, 'Dal'));
      await _put('custom_food_3', _stored(_uuidB, 'Rice'));
      final before = DateTime.now().millisecondsSinceEpoch;
      final r = await _delete(_uuidA);
      expect(r.success, isTrue);
      expect(_foodKeys(), ['custom_food_3']);
      expect(FoodRepository.instance.getCustomFoods().map((f) => f['name']),
          ['Rice']);
      final q = _queue();
      expect(q, hasLength(1));
      expect(q.single['id'], _uuidA);
      expect(q.single['name'], 'Dal');
      expect(q.single['deleted_at_ms'], greaterThanOrEqualTo(before));
    });

    test('a food with no stored uuid reached no cloud: nothing is queued; a '
        'second delete is not_found', () async {
      await _put('custom_food_5', _stored(null, 'Local only'));
      await _put('custom_food_6', _stored('1700000000', 'Odd id'));
      expect((await _delete('5')).success, isTrue);
      expect((await _delete('1700000000')).success, isTrue);
      expect(_queue(), isEmpty);
      expect(_foodKeys(), isEmpty);
      final again = await _delete('5');
      expect(again.success, isFalse);
      expect(again.errorMessage, 'not_found');
    });

    test('the cloud id comes from the STORED row, never the key suffix',
        () async {
      // Key suffix is a uuid but the row stores no id: shown id = suffix, the
      // stored id is null, so nothing may be sent to the cloud.
      await _put('custom_food_$_uuidB', _stored(null, 'Suffix only'));
      expect((await _delete(_uuidB)).success, isTrue);
      expect(_queue(), isEmpty);
    });

    test('QUEUE FIRST: at the hook between the two steps the entry exists and '
        'the keys are still there (M: queue after the removal)', () async {
      await _put('custom_food_1', _stored(_uuidA, 'Dal'));
      var queuedAtHook = false;
      var keysAtHook = -1;
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        queuedAtHook = PendingCustomFoodDeletes.isQueuedId(_uuidA);
        keysAtHook = _foodKeys().length;
      };
      expect((await _delete(_uuidA)).success, isTrue);
      expect(queuedAtHook, isTrue);
      expect(keysAtHook, 1);
    });

    test('a failed key removal returns fail, cancels the entry BY ID (an '
        'older entry too) and the food is still there '
        '(M: no cancel, cancel by pair)', () async {
      await _put('custom_food_1', _stored(_uuidA, 'Dal'));
      await _put('custom_food_2', _stored(_uuidA, 'Dal'));
      // An older entry of the same id: add keeps it (no-op), so a cancel by
      // the NEW pair would leave it behind.
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'Dal', deletedAtMs: 1);
      NutritionWriteService.debugRemoveCustomFoodKeyForTests = (k) {
        if (k == 'custom_food_2') throw StateError('disk full');
      };
      final r = await _delete(_uuidA);
      expect(r.success, isFalse);
      expect(_queue(), isEmpty,
          reason: 'the sheet says it failed: settle must not call the '
              'surviving key a remainder and delete a kept food');
      expect(_foodKeys(), ['custom_food_2']);
      expect(FoodRepository.instance.getCustomFoods().single['name'], 'Dal');
    });

    test('the delete runs under the ONE custom-food lock: a create queued '
        'behind it sees the food gone (M: no lock)', () async {
      await _put('custom_food_1', _stored(_mintedId('Dal'), 'Dal'));
      final gate = Completer<void>();
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final del = _delete(_mintedId('Dal'));
      await parked.future;
      var createDone = false;
      final create = _create('Dal').then((r) {
        createDone = true;
        return r;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(createDone, isFalse,
          reason: 'the create must wait for the delete\'s lock (a create '
              'that slips in would be refused as a duplicate name)');
      gate.complete();
      await del;
      final created = await create;
      expect(created.success, isTrue);
    });

    test('the switch SET: no delete, nothing queued (M: polarity inverted)',
        () async {
      await HiveService.instance.configBox.put(_switch, true);
      await _put('custom_food_1', _stored(_uuidA, 'Dal'));
      final r = await _delete(_uuidA);
      expect(r.success, isFalse);
      expect(_foodKeys(), ['custom_food_1']);
      expect(_queue(), isEmpty);
      expect(SyncFlags.customFoodDeleteEnabled, isFalse);
    });

    test('an unreadable configBox means ON (M: catch returns false)', () async {
      await HiveService.instance.configBox.close();
      expect(SyncFlags.customFoodDeleteEnabled, isTrue);
    });
  });

  group('create and edit cancel a queued delete', () {
    test('a re-create of the deleted name mints the SAME id and leaves the '
        'queue EMPTY right after it returns (M: no cancel in create)',
        () async {
      final created = await _create('Dal');
      expect(created.success, isTrue);
      final id = _mintedId('Dal');
      expect(FoodRepository.instance.getCustomFoods().single['id'], id);
      expect((await _delete(id)).success, isTrue);
      expect(PendingCustomFoodDeletes.isQueuedId(id), isTrue);
      // The id was drained earlier in the same run (a restore must not skip it).
      PendingCustomFoodDeletes.drained.add(id);

      final again = await _create('Dal');
      expect(again.success, isTrue);
      expect(_queue(), isEmpty,
          reason: 'queue empty right after the create, not later');
      expect(PendingCustomFoodDeletes.drained.contains(id), isFalse,
          reason: 'M: no drained.remove in create');
      expect(FoodRepository.instance.getCustomFoods().single['id'], id);
    });

    test('an edit of a half-deleted food keeps it: the entry is cancelled, '
        'the drained mark cleared (M: no cancel in edit)', () async {
      await _put('custom_food_1', _stored(_uuidA, 'Dal'));
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'Dal', deletedAtMs: 5);
      PendingCustomFoodDeletes.drained.add(_uuidA);
      final r = await _edit(_uuidA, 'Dal Fry');
      expect(r.success, isTrue);
      expect(_queue(), isEmpty);
      expect(PendingCustomFoodDeletes.drained.contains(_uuidA), isFalse);
    });

    test('a REFUSED create or edit cancels nothing (M: cancel before the '
        'refusal)', () async {
      // A half-deleted 'Dal' (entry + key) and the user tries to create 'Dal'
      // again: the name is taken, refused, and the delete still stands.
      await _put('custom_food_1', _stored(_mintedId('Dal'), 'Dal'));
      await PendingCustomFoodDeletes.add(
          id: _mintedId('Dal'), name: 'Dal', deletedAtMs: 5);
      final dup = await _create('Dal');
      expect(dup.success, isFalse);
      expect(dup.code, 'duplicate_name');
      expect(PendingCustomFoodDeletes.isQueuedId(_mintedId('Dal')), isTrue);

      // An edit of food B to the name of A is refused; B's entry stays.
      await _put('custom_food_2', _stored(_uuidB, 'Rice'));
      await PendingCustomFoodDeletes.add(id: _uuidB, name: 'Rice', deletedAtMs: 6);
      final clash = await _edit(_uuidB, 'Dal');
      expect(clash.success, isFalse);
      expect(PendingCustomFoodDeletes.isQueuedId(_uuidB), isTrue);
      final gone = await _edit(_uuidA, 'Whatever');
      expect(gone.errorMessage, 'not_found');
    });

    test('with the switch SET a create does not cancel (the old behaviour)',
        () async {
      await HiveService.instance.configBox.put(_switch, true);
      await PendingCustomFoodDeletes.add(
          id: _mintedId('Dal'), name: 'Dal', deletedAtMs: 5);
      expect((await _create('Dal')).success, isTrue);
      expect(PendingCustomFoodDeletes.isQueuedId(_mintedId('Dal')), isTrue);
    });
  });

  group('settleQueuedCustomFoodDelete: the keys decide, no clock', () {
    Future<String> settle() =>
        NutritionWriteService.instance.settleQueuedCustomFoodDelete(_uuidA);

    test('no entry is skip; an entry and no key is ready', () async {
      expect(await settle(), NutritionWriteService.kCustomFoodSettleSkip);
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 1000);
      expect(await settle(), NutritionWriteService.kCustomFoodSettleReady);
      expect(PendingCustomFoodDeletes.isQueuedId(_uuidA), isTrue);
    });

    test('a key whose digits are BELOW the entry time is the remainder of the '
        'delete: removed (M: settle judging "any key holds the id", the '
        'direction swapped)', () async {
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_food_999', _stored(_uuidA, 'A'));
      expect(await settle(), NutritionWriteService.kCustomFoodSettleReady);
      expect(_foodKeys(), isEmpty);
    });

    test('a key whose digits are AT or ABOVE the entry time is a RE-CREATE: '
        'the entry is cancelled, the food stays (M: >= becomes >)', () async {
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_food_1000', _stored(_uuidA, 'A'));
      expect(await settle(), NutritionWriteService.kCustomFoodSettleRecreated);
      expect(_queue(), isEmpty);
      expect(_foodKeys(), ['custom_food_1000']);

      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 1000);
      await HiveService.instance.customBox.delete('custom_food_1000');
      await _put('custom_food_1001', _stored(_uuidA, 'A'));
      expect(await settle(), NutritionWriteService.kCustomFoodSettleRecreated);
      expect(_queue(), isEmpty);
    });

    test('a restored custom_food_<uuid> key and a key of any other shape are '
        'remainders (M: a lax digits parse)', () async {
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_food_$_uuidA', _stored(_uuidA, 'A'));
      await _put('custom_food_5000abc', _stored(_uuidA, 'A'));
      expect(await settle(), NutritionWriteService.kCustomFoodSettleReady);
      expect(_foodKeys(), isEmpty,
          reason: 'only a whole-suffix integer is a writer-minted key');
    });

    test('created_at is never read: a far-future or garbled value does not '
        'change the verdict', () async {
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 1000);
      final row = _stored(_uuidA, 'A')..['created_at'] = '2099-01-01T00:00:00+05:30';
      await _put('custom_food_10', row);
      final row2 = _stored(_uuidA, 'A')..['created_at'] = 'not a date';
      await _put('custom_food_11', row2);
      expect(await settle(), NutritionWriteService.kCustomFoodSettleReady);
      expect(_foodKeys(), isEmpty);
    });

    test('another food\'s keys are never touched', () async {
      await PendingCustomFoodDeletes.add(id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_food_1', _stored(_uuidA, 'A'));
      await _put('custom_food_2', _stored(_uuidB, 'B'));
      await settle();
      expect(_foodKeys(), ['custom_food_2']);
    });

    test('settle waits for the writer\'s lock: it cannot judge a half-done '
        'delete (M: settle without the lock)', () async {
      await _put('custom_food_1', _stored(_uuidA, 'A'));
      final gate = Completer<void>();
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final del = _delete(_uuidA);
      await parked.future;
      var settled = false;
      final s = settle().then((v) {
        settled = true;
        return v;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(settled, isFalse,
          reason: 'the entry exists and the key is still there: judged '
              'without the lock it would be removed under the writer');
      expect(_foodKeys(), ['custom_food_1']);
      gate.complete();
      await del;
      expect(await s, NutritionWriteService.kCustomFoodSettleReady);
    });
  });
}
