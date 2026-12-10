// test/contracts/custom_exercise_delete_behavioral_test.dart
//
// Plan docs/plans/custom-exercise-delete.md (units C1): deleting a custom
// exercise through ONE writer, `WorkoutWriteService.deleteCustomExercise`, with
// the cloud delete QUEUED FIRST (`PendingCustomExerciseDeletes`) and judged by
// `settleQueuedCustomExerciseDelete` under the writer's lock. Twin of
// test/contracts/custom_food_delete_behavioral_test.dart.
//
// COMPLETE CONTRACT TABLE OF THE STUBS AND SEAMS USED (no fake object is
// built: real Hive via setUpHiveForTests, the real writer, queue, repository):
//   - Owner: 'anon' (no Supabase client). The background sync a success fires
//     (`syncCustomItemsNow`, `pushSnapshot`) returns at once with no live
//     user and touches no network; nothing here awaits it.
//   - WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests:
//     awaited ONCE per delete, after the queue add and BEFORE the first key
//     removal, while the writer lock is held. Not called when the delete is
//     refused (switch, not_found, locked) or when the queue add throws.
//   - WorkoutWriteService.debugRemoveCustomExerciseKeyForTests: called with
//     each key right before its `box.delete`, inside the removal's try, in
//     the order the keys were collected (box key order). A throw takes the
//     failed-removal branch; keys visited before the throw are already gone.
//   - PendingCustomExerciseDeletes.debugOnRemoveForTests: called with the
//     entry id at the top of `remove`, before its put (not used here: the
//     drain is unit C2's).
//   - Both seams are reset in tearDown; `drained` is cleared in setUp and
//     tearDown.
//   - A closed userBox makes every queue write throw (used for the failing
//     cancel / queue-step cases).
//
// Ordering rules the cases rely on: one writer lock (a promise tail) orders
// delete, upsert and settle in call order; the upsert checks `mustExist`
// first, then cancels a queued delete of a uuid id, then puts.
//
// A plain test(), not testWidgets: real file I/O inside testWidgets hangs
// (CLAUDE.md section 4.9).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_exercise_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/pending_custom_exercise_deletes.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';

import '../helpers/hive_test_setup.dart';

const _uuidA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _uuidB = 'bbbbbbbb-1111-2222-3333-444444444444';
const _switch = 'disable_custom_exercise_delete';

Map<String, dynamic> _stored(String? id, String name,
        {bool? approved, String loggingType = 'weight_reps'}) =>
    {
      'id': ?id,
      'name': name,
      'category': 'strength',
      'logging_type': loggingType,
      'default_sets': 3,
      'primary_muscles': <String>['chest'],
      'is_custom': true,
      'type': 'exercise',
      'submitted_to_library': false,
      'approved_for_library': ?approved,
      'created_at': '2026-11-02T08:00:00+00:00',
    };

List<String> _exKeys() => HiveService.instance.customBox.keys
    .whereType<String>()
    .where((k) => k.startsWith('custom_exercise_'))
    .toList();

Future<void> _put(String key, Map<String, dynamic> row) =>
    HiveService.instance.customBox.put(key, row);

Future<WriteResult> _upsert(String key, Map<String, dynamic> row,
        {bool mustExist = false}) =>
    WorkoutWriteService.instance.upsertCustomExercise(
      key: key,
      exercise: row,
      source: WriteSource.manual,
      mustExist: mustExist,
    );

Future<WriteResult> _delete(String key) =>
    WorkoutWriteService.instance.deleteCustomExercise(key);

List<Map<String, dynamic>> _queue() => PendingCustomExerciseDeletes.read();

void main() {
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    PendingCustomExerciseDeletes.drained.clear();
  });

  tearDown(() async {
    WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests = null;
    WorkoutWriteService.debugRemoveCustomExerciseKeyForTests = null;
    PendingCustomExerciseDeletes.debugOnRemoveForTests = null;
    PendingCustomExerciseDeletes.drained.clear();
    await tearDownHiveForTests(dir);
  });

  group('the rules', () {
    test('shownCustomExerciseId: the stored id, else the WHOLE key', () {
      expect(shownCustomExerciseId('custom_exercise_5', {'id': _uuidA}), _uuidA);
      expect(shownCustomExerciseId('custom_exercise_5', {'name': 'x'}),
          'custom_exercise_5');
      expect(shownCustomExerciseId('custom_exercise_5', {'id': ''}),
          'custom_exercise_5');
      expect(shownCustomExerciseId('custom_exercise_5', {'id': 7}),
          'custom_exercise_5');
    });

    test('customExerciseLocked: only a true flag locks', () {
      expect(customExerciseLocked({'approved_for_library': true}), isTrue);
      expect(customExerciseLocked({'approved_for_library': false}), isFalse);
      expect(customExerciseLocked({'approved_for_library': 'true'}), isFalse);
      expect(customExerciseLocked({}), isFalse);
    });
  });

  group('the queue', () {
    test('add is a no-op for a queued id: the older entry keeps its time',
        () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 100);
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 900);
      expect(_queue(), hasLength(1));
      expect(_queue().single['deleted_at_ms'], 100);
    });

    test('the first add on a fresh box works (the growable copy, OI-270)',
        () async {
      expect(_queue(), isEmpty);
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 5);
      await PendingCustomExerciseDeletes.remove(_uuidB, 5);
      expect(_queue(), hasLength(1));
    });

    test('read is total: an entry without a String id or an int time is not '
        'an entry', () async {
      await HiveService.instance.userBox
          .put('pending_custom_exercise_deletes', [
        {'id': 7, 'name': 'x', 'deleted_at_ms': 1},
        {'id': _uuidA, 'name': 'x'},
        {'id': _uuidB, 'name': 'ok', 'deleted_at_ms': 3},
        'junk',
      ]);
      expect(_queue().map((e) => e['id']), [_uuidB]);
    });

    test('remove takes the PAIR: a newer second entry of the id stays',
        () async {
      await HiveService.instance.userBox
          .put('pending_custom_exercise_deletes', [
        {'id': _uuidA, 'name': 'A', 'deleted_at_ms': 100},
        {'id': _uuidA, 'name': 'A', 'deleted_at_ms': 200},
      ]);
      await PendingCustomExerciseDeletes.remove(_uuidA, 100);
      expect(_queue().single['deleted_at_ms'], 200);
      expect(PendingCustomExerciseDeletes.isQueued(_uuidA, 100), isFalse);
      expect(PendingCustomExerciseDeletes.isQueued(_uuidA, 200), isTrue);
    });

    test('cancelFor takes every entry of the id and no other', () async {
      await HiveService.instance.userBox
          .put('pending_custom_exercise_deletes', [
        {'id': _uuidA, 'name': 'A', 'deleted_at_ms': 100},
        {'id': _uuidA, 'name': 'A', 'deleted_at_ms': 200},
        {'id': _uuidB, 'name': 'B', 'deleted_at_ms': 300},
      ]);
      await PendingCustomExerciseDeletes.cancelFor(_uuidA);
      expect(_queue().map((e) => e['id']), [_uuidB]);
    });

    test('resetForUser clears drained', () {
      PendingCustomExerciseDeletes.drained.add(_uuidA);
      PendingCustomExerciseDeletes.resetForUser();
      expect(PendingCustomExerciseDeletes.drained, isEmpty);
    });

    test('remove calls the seam with the id BEFORE its put', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 5);
      var queuedAtSeam = false;
      PendingCustomExerciseDeletes.debugOnRemoveForTests = (id) {
        queuedAtSeam = PendingCustomExerciseDeletes.isQueued(id, 5);
      };
      await PendingCustomExerciseDeletes.remove(_uuidA, 5);
      expect(queuedAtSeam, isTrue);
      expect(_queue(), isEmpty);
    });

    test('cancelFor does NOT swallow an error: a failed cancel fails the '
        'upsert BEFORE its put', () async {
      await HiveService.instance.customBox
          .put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'Dips', deletedAtMs: 5);
      await HiveService.instance.userBox.close();
      final r = await _upsert('custom_exercise_1',
          {..._stored(_uuidA, 'Dips'), 'default_sets': 9});
      expect(r.success, isFalse);
      expect(
          (HiveService.instance.customBox.get('custom_exercise_1')
              as Map)['default_sets'],
          3,
          reason: 'a put that lands before a failed cancel leaves an edited '
              'row beside an uncancelled entry');
    });
  });

  group('deleteCustomExercise', () {
    test('removes every key of the id and queues ONE entry with the stored '
        'uuid, the name and the time; the readers stop showing it', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      await _put('custom_exercise_2', _stored(_uuidA, 'Dips'));
      await _put('custom_exercise_3', _stored(_uuidB, 'Rows'));
      final before = DateTime.now().millisecondsSinceEpoch;
      final r = await _delete('custom_exercise_1');
      expect(r.success, isTrue);
      expect(_exKeys(), ['custom_exercise_3']);
      expect(ExerciseRepository.instance.getCustomExercises()
          .map((e) => e['name']), ['Rows']);
      final q = _queue();
      expect(q, hasLength(1));
      expect(q.single['id'], _uuidA);
      expect(q.single['name'], 'Dips');
      expect(q.single['deleted_at_ms'], greaterThanOrEqualTo(before));
    });

    test('the FIRST delete on a fresh userBox works (OI-270)', () async {
      expect(_queue(), isEmpty);
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      expect((await _delete('custom_exercise_1')).success, isTrue);
      expect(_queue(), hasLength(1));
    });

    test('an approved exercise is refused and nothing is queued or removed',
        () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips', approved: true));
      final r = await _delete('custom_exercise_1');
      expect(r.success, isFalse);
      expect(r.code, 'exercise_locked');
      expect(r.errorMessage, WorkoutWriteService.kCustomExerciseLockedMessage);
      expect(_queue(), isEmpty);
      expect(_exKeys(), ['custom_exercise_1']);
    });

    test('ANY key of the id approved locks the delete of the others too',
        () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      await _put('custom_exercise_2', _stored(_uuidA, 'Dips', approved: true));
      final r = await _delete('custom_exercise_1');
      expect(r.code, 'exercise_locked');
      expect(_queue(), isEmpty);
      expect(_exKeys(), hasLength(2));
    });

    test('a row with no stored uuid is removed and queues nothing; a second '
        'delete is not_found', () async {
      await _put('custom_exercise_5', _stored(null, 'Local only'));
      await _put('custom_exercise_6', _stored('1700000000', 'Odd id'));
      expect((await _delete('custom_exercise_5')).success, isTrue);
      expect((await _delete('custom_exercise_6')).success, isTrue);
      expect(_queue(), isEmpty);
      expect(_exKeys(), isEmpty);
      final again = await _delete('custom_exercise_5');
      expect(again.success, isFalse);
      expect(again.errorMessage, 'not_found');
    });

    test('a row with no id at all is found by its WHOLE key, and two such '
        'rows are two exercises', () async {
      await _put('custom_exercise_5', _stored(null, 'One'));
      await _put('custom_exercise_6', _stored(null, 'Two'));
      expect((await _delete('custom_exercise_5')).success, isTrue);
      expect(_exKeys(), ['custom_exercise_6']);
    });

    test('the cloud id comes from the STORED row, never the key suffix',
        () async {
      await _put('custom_exercise_$_uuidB', _stored(null, 'Suffix only'));
      expect((await _delete('custom_exercise_$_uuidB')).success, isTrue);
      expect(_queue(), isEmpty);
    });

    test('a key that is not a Map is not_found', () async {
      await HiveService.instance.customBox.put('custom_exercise_9', 'junk');
      final r = await _delete('custom_exercise_9');
      expect(r.errorMessage, 'not_found');
    });

    test('QUEUE FIRST: at the hook between the two steps the entry exists '
        'and the keys are still there', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      var queuedAtHook = false;
      var keysAtHook = -1;
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async {
        queuedAtHook = PendingCustomExerciseDeletes.isQueuedId(_uuidA);
        keysAtHook = _exKeys().length;
      };
      expect((await _delete('custom_exercise_1')).success, isTrue);
      expect(queuedAtHook, isTrue);
      expect(keysAtHook, 1);
    });

    test('a failing QUEUE step fails the delete with every key intact',
        () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      await HiveService.instance.userBox.close();
      final r = await _delete('custom_exercise_1');
      expect(r.success, isFalse);
      expect(_exKeys(), ['custom_exercise_1']);
    });

    test('a failed key removal returns fail, cancels the entry BY ID (an '
        'older entry too) and the exercise is still there', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      await _put('custom_exercise_2', _stored(_uuidA, 'Dips'));
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'Dips', deletedAtMs: 1);
      WorkoutWriteService.debugRemoveCustomExerciseKeyForTests = (k) {
        if (k == 'custom_exercise_2') throw StateError('disk full');
      };
      final r = await _delete('custom_exercise_1');
      expect(r.success, isFalse);
      expect(_queue(), isEmpty,
          reason: 'settle must not call the surviving key a remainder');
      expect(_exKeys(), ['custom_exercise_2']);
      expect(ExerciseRepository.instance.getCustomExercises().single['name'],
          'Dips');
    });

    test('crash between queue and removal: the entry and every key stay; '
        'settle then removes the remainder and answers ready', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async => throw StateError('process died');
      final r = await _delete('custom_exercise_1');
      expect(r.success, isFalse);
      expect(_queue(), hasLength(1));
      expect(_exKeys(), ['custom_exercise_1']);
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests = null;
      // The entry was queued at "now"; the key's digits (1) are far below it.
      expect(await WorkoutWriteService.instance
              .settleQueuedCustomExerciseDelete(_uuidA),
          WorkoutWriteService.kCustomExerciseSettleReady);
      expect(_exKeys(), isEmpty);
    });

    test('the delete runs under the ONE lock: an upsert queued behind it '
        'finds the row gone', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      final gate = Completer<void>();
      final parked = Completer<void>();
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final del = _delete('custom_exercise_1');
      await parked.future;
      var upsertDone = false;
      final up = _upsert('custom_exercise_1', _stored(_uuidA, 'Dips'),
              mustExist: true)
          .then((r) {
        upsertDone = true;
        return r;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(upsertDone, isFalse);
      gate.complete();
      await del;
      final r = await up;
      expect(r.errorMessage, 'not_found');
      expect(_exKeys(), isEmpty);
    });

    test('a delete and an upsert of ANOTHER key of the same id, started '
        'together, run in order (one lock, not a per-key lock)', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      await _put('custom_exercise_2', _stored(_uuidA, 'Dips'));
      final del = _delete('custom_exercise_1');
      final up = _upsert('custom_exercise_2', _stored(_uuidA, 'Dips'),
          mustExist: true);
      expect((await del).success, isTrue);
      expect((await up).errorMessage, 'not_found',
          reason: 'the delete removed both keys before the upsert ran');
      expect(_exKeys(), isEmpty);
    });

    test('the switch SET: no delete, nothing queued', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      final r = await _delete('custom_exercise_1');
      expect(r.success, isFalse);
      expect(r.errorMessage, 'custom_exercise_delete_disabled');
      expect(_exKeys(), ['custom_exercise_1']);
      expect(_queue(), isEmpty);
      expect(SyncFlags.customExerciseDeleteEnabled, isFalse);
    });

    test('an unreadable configBox means ON', () async {
      await HiveService.instance.configBox.close();
      expect(SyncFlags.customExerciseDeleteEnabled, isTrue);
    });

    test('no cascade: a day row and a template naming the exercise are '
        'byte-identical afterwards (logging_type included)', () async {
      await _put('custom_exercise_1',
          _stored(_uuidA, 'Dips', loggingType: 'bodyweight_reps'));
      final day = <String, dynamic>{
        'date': '2026-12-12',
        'exercises': [
          {'name': 'Dips', 'logging_type': 'bodyweight_reps', 'sets': 3},
        ],
      };
      final tmpl = <String, dynamic>{
        'name': 'Push',
        'exercises': [
          {'name': 'Dips', 'logging_type': 'bodyweight_reps'},
        ],
      };
      final box = HiveService.instance.workoutBox;
      await box.put('schedule_2026-12-12', day);
      await box.put('tmpl_x', tmpl);
      final dayBefore = Map<dynamic, dynamic>.of(box.get('schedule_2026-12-12'));
      final tmplBefore = Map<dynamic, dynamic>.of(box.get('tmpl_x'));
      expect((await _delete('custom_exercise_1')).success, isTrue);
      expect(box.get('schedule_2026-12-12'), dayBefore);
      expect(box.get('tmpl_x'), tmplBefore);
      final stillThere = (box.get('schedule_2026-12-12') as Map)['exercises']
          as List<dynamic>;
      expect((stillThere.single as Map)['logging_type'], 'bodyweight_reps');
    });

    test('stays gone after a restore that holds the cloud row: while the '
        'entry is queued AND after the drain confirmed it (drained)', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      expect((await _delete('custom_exercise_1')).success, isTrue);
      final cloudRow = {..._stored(_uuidA, 'Dips')..remove('is_custom'),
          'user_id': 'u1'};
      await SyncService.instance
          .restoreCustomExercisesFromRowsForTest('u1', [cloudRow]);
      expect(_exKeys(), isEmpty, reason: 'queued: the restore skips the row');

      // The drain confirmed the DELETE: the entry left, the id is drained.
      PendingCustomExerciseDeletes.drained.add(_uuidA);
      await PendingCustomExerciseDeletes.remove(
          _uuidA, _queue().single['deleted_at_ms'] as int);
      expect(_queue(), isEmpty);
      await SyncService.instance
          .restoreCustomExercisesFromRowsForTest('u1', [cloudRow]);
      expect(_exKeys(), isEmpty, reason: 'drained: the restore skips the row');
    });

    test('MIRROR: an exercise never deleted IS restored, and the switch SET '
        'restores a queued id too', () async {
      final cloudRow = {..._stored(_uuidA, 'Dips')..remove('is_custom'),
          'user_id': 'u1'};
      await SyncService.instance
          .restoreCustomExercisesFromRowsForTest('u1', [cloudRow]);
      expect(_exKeys(), ['custom_exercise_$_uuidA']);

      await HiveService.instance.customBox.delete('custom_exercise_$_uuidA');
      await HiveService.instance.configBox.put(_switch, true);
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'Dips', deletedAtMs: 5);
      await SyncService.instance
          .restoreCustomExercisesFromRowsForTest('u1', [cloudRow]);
      expect(_exKeys(), ['custom_exercise_$_uuidA']);
    });
  });

  group('upsertCustomExercise: mustExist and the cancel', () {
    test('mustExist on an absent key: not_found, no put, and a queued delete '
        'of the same id STAYS queued', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'Dips', deletedAtMs: 5);
      PendingCustomExerciseDeletes.drained.add(_uuidA);
      final r = await _upsert('custom_exercise_1', _stored(_uuidA, 'Dips'),
          mustExist: true);
      expect(r.success, isFalse);
      expect(r.errorMessage, 'not_found');
      expect(_exKeys(), isEmpty);
      expect(PendingCustomExerciseDeletes.isQueuedId(_uuidA), isTrue);
      expect(PendingCustomExerciseDeletes.drained.contains(_uuidA), isTrue);
    });

    test('mirror: an edit of a held row with mustExist saves', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      final r = await _upsert(
          'custom_exercise_1', {..._stored(_uuidA, 'Dips'), 'default_sets': 5},
          mustExist: true);
      expect(r.success, isTrue);
      expect(
          (HiveService.instance.customBox.get('custom_exercise_1')
              as Map)['default_sets'],
          5);
    });

    test('an edit after the delete returns not_found and writes nothing',
        () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      expect((await _delete('custom_exercise_1')).success, isTrue);
      final r = await _upsert('custom_exercise_1', _stored(_uuidA, 'Dips'),
          mustExist: true);
      expect(r.errorMessage, 'not_found');
      expect(_exKeys(), isEmpty);
      expect(PendingCustomExerciseDeletes.isQueuedId(_uuidA), isTrue,
          reason: 'the refused edit cancels nothing');
    });

    test('mustExist false (a create) puts a new key as before', () async {
      final r = await _upsert('custom_exercise_1', _stored(_uuidA, 'Dips'));
      expect(r.success, isTrue);
      expect(_exKeys(), ['custom_exercise_1']);
    });

    test('a re-create after delete cancels the entry and clears drained: the '
        'queue is empty right after it returns', () async {
      final createdId = _uuidA;
      await _put('custom_exercise_1', _stored(createdId, 'Dips'));
      expect((await _delete('custom_exercise_1')).success, isTrue);
      expect(PendingCustomExerciseDeletes.isQueuedId(createdId), isTrue);
      PendingCustomExerciseDeletes.drained.add(createdId);

      final again = await _upsert(
          'custom_exercise_${DateTime.now().millisecondsSinceEpoch + 10}',
          _stored(createdId, 'Dips'));
      expect(again.success, isTrue);
      expect(_queue(), isEmpty);
      expect(PendingCustomExerciseDeletes.drained.contains(createdId), isFalse);
      expect(ExerciseRepository.instance.getCustomExercises().single['id'],
          createdId);
    });

    test('an edit of a half-deleted exercise keeps it: the entry is '
        'cancelled, the drained mark cleared', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'Dips'));
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'Dips', deletedAtMs: 5);
      PendingCustomExerciseDeletes.drained.add(_uuidA);
      final r = await _upsert('custom_exercise_1', _stored(_uuidA, 'Dips'),
          mustExist: true);
      expect(r.success, isTrue);
      expect(_queue(), isEmpty);
      expect(PendingCustomExerciseDeletes.drained.contains(_uuidA), isFalse);
    });

    test('a row whose id is not a uuid cancels nothing', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'Dips', deletedAtMs: 5);
      expect((await _upsert('custom_exercise_1', _stored('123', 'Other')))
          .success, isTrue);
      expect(PendingCustomExerciseDeletes.isQueuedId(_uuidA), isTrue);
    });

    test('the switch SET: an upsert does not cancel (the old behaviour)',
        () async {
      await HiveService.instance.configBox.put(_switch, true);
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'Dips', deletedAtMs: 5);
      expect((await _upsert('custom_exercise_1', _stored(_uuidA, 'Dips')))
          .success, isTrue);
      expect(PendingCustomExerciseDeletes.isQueuedId(_uuidA), isTrue);
    });

    test('createCustomExercise then delete through the repository door, and '
        'the same name can be created again', () async {
      final id = await WorkoutRepository.instance.createCustomExercise(
        name: 'Zercher Hold',
        category: 'strength',
        loggingType: 'weight_reps',
      );
      final key = _exKeys().single;
      expect((await WorkoutRepository.instance.deleteCustomExercise(key))
          .success, isTrue);
      expect(_exKeys(), isEmpty);
      expect(PendingCustomExerciseDeletes.isQueuedId(id), isTrue);
      final again = await WorkoutRepository.instance.createCustomExercise(
        name: 'Zercher Hold',
        category: 'strength',
        loggingType: 'weight_reps',
      );
      expect(again, id, reason: 'the v5 id is the same');
      expect(_queue(), isEmpty);
    });
  });

  group('settleQueuedCustomExerciseDelete: the keys decide, no clock', () {
    Future<String> settle() => WorkoutWriteService.instance
        .settleQueuedCustomExerciseDelete(_uuidA);

    test('no entry is skip; an entry and no key is ready', () async {
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleSkip);
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleReady);
      expect(PendingCustomExerciseDeletes.isQueuedId(_uuidA), isTrue);
    });

    test('a key whose digits are BELOW the entry time is a remainder: '
        'removed', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_exercise_999', _stored(_uuidA, 'A'));
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleReady);
      expect(_exKeys(), isEmpty);
    });

    test('digits AT or ABOVE the entry time are a RE-CREATE: entry '
        'cancelled, the exercise stays', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_exercise_1000', _stored(_uuidA, 'A'));
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleRecreated);
      expect(_queue(), isEmpty);
      expect(_exKeys(), ['custom_exercise_1000']);

      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      await HiveService.instance.customBox.delete('custom_exercise_1000');
      await _put('custom_exercise_1001', _stored(_uuidA, 'A'));
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleRecreated);
      expect(_queue(), isEmpty);
    });

    test('a restored custom_exercise_<uuid> key and a key of any other shape '
        'are remainders (no lax digits parse)', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_exercise_$_uuidA', _stored(_uuidA, 'A'));
      await _put('custom_exercise_5000abc', _stored(_uuidA, 'A'));
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleReady);
      expect(_exKeys(), isEmpty);
    });

    test('created_at is never read', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_exercise_10',
          _stored(_uuidA, 'A')..['created_at'] = '2099-01-01T00:00:00+05:30');
      await _put('custom_exercise_11',
          _stored(_uuidA, 'A')..['created_at'] = 'not a date');
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleReady);
      expect(_exKeys(), isEmpty);
    });

    test('another exercise\'s keys are never touched', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      await _put('custom_exercise_1', _stored(_uuidA, 'A'));
      await _put('custom_exercise_2', _stored(_uuidB, 'B'));
      await settle();
      expect(_exKeys(), ['custom_exercise_2']);
    });

    test('two entries: each settles only its own id', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      await PendingCustomExerciseDeletes.add(
          id: _uuidB, name: 'B', deletedAtMs: 1000);
      await _put('custom_exercise_5', _stored(_uuidA, 'A'));
      await _put('custom_exercise_2000', _stored(_uuidB, 'B'));
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleReady);
      expect(await WorkoutWriteService.instance
              .settleQueuedCustomExerciseDelete(_uuidB),
          WorkoutWriteService.kCustomExerciseSettleRecreated);
      expect(PendingCustomExerciseDeletes.isQueuedId(_uuidA), isTrue);
      expect(PendingCustomExerciseDeletes.isQueuedId(_uuidB), isFalse);
      expect(_exKeys(), ['custom_exercise_2000']);
    });

    test('is total: a closed customBox answers skip, never throws', () async {
      await PendingCustomExerciseDeletes.add(
          id: _uuidA, name: 'A', deletedAtMs: 1000);
      await HiveService.instance.customBox.close();
      expect(await settle(), WorkoutWriteService.kCustomExerciseSettleSkip);
    });

    test('settle waits for the writer\'s lock: it cannot judge a half-done '
        'delete', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'A'));
      final gate = Completer<void>();
      final parked = Completer<void>();
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final del = _delete('custom_exercise_1');
      await parked.future;
      var settled = false;
      final s = settle().then((v) {
        settled = true;
        return v;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(settled, isFalse);
      expect(_exKeys(), ['custom_exercise_1']);
      gate.complete();
      await del;
      expect(await s, WorkoutWriteService.kCustomExerciseSettleReady);
    });
  });

  // Plan 2.3 (b), R1 P1: `approved_for_library` is server-owned, so an edit
  // built from a stale snapshot never writes the flag.
  group('the stored-flag rule (2.3 b)', () {
    const approvedSwitch = 'disable_custom_exercise_approved_sync';

    Map<String, dynamic> staleEdit(String? id, {Object? flag = false}) => {
          ..._stored(id, 'A'),
          'approved_for_library': flag,
          'default_sets': 5,
        };

    test('after the flag was raised in the box, an edit whose payload says '
        'false saves its other fields and the stored flag stays true (M: the '
        'rule removed)', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'A', approved: true));
      final r = await _upsert('custom_exercise_1', staleEdit(_uuidA),
          mustExist: true);
      expect(r.success, isTrue);
      final row = HiveService.instance.customBox.get('custom_exercise_1') as Map;
      expect(row['approved_for_library'], isTrue);
      expect(row['default_sets'], 5, reason: 'the other fields are saved');
    });

    test('MIRROR: an edit of a never-approved row keeps false', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'A', approved: false));
      await _upsert('custom_exercise_1', staleEdit(_uuidA, flag: true),
          mustExist: true);
      final row = HiveService.instance.customBox.get('custom_exercise_1') as Map;
      expect(row['approved_for_library'], isFalse,
          reason: 'a caller cannot raise the flag either');
      expect(row['default_sets'], 5);
    });

    test('a stored row with NO flag key stays without the key', () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'A'));
      expect((HiveService.instance.customBox.get('custom_exercise_1') as Map)
          .containsKey('approved_for_library'), isFalse);
      await _upsert('custom_exercise_1', staleEdit(_uuidA), mustExist: true);
      final row = HiveService.instance.customBox.get('custom_exercise_1') as Map;
      expect(row.containsKey('approved_for_library'), isFalse);
      expect(row['default_sets'], 5);
    });

    test('a create (no row at the key) still writes the caller value false',
        () async {
      final r = await _upsert('custom_exercise_9', staleEdit(_uuidB));
      expect(r.success, isTrue);
      final row = HiveService.instance.customBox.get('custom_exercise_9') as Map;
      expect(row['approved_for_library'], isFalse);
    });

    test('switch engaged: the caller value is written over the stored one',
        () async {
      await HiveService.instance.configBox.put(approvedSwitch, true);
      await _put('custom_exercise_1', _stored(_uuidA, 'A', approved: true));
      await _upsert('custom_exercise_1', staleEdit(_uuidA), mustExist: true);
      final row = HiveService.instance.customBox.get('custom_exercise_1') as Map;
      expect(row['approved_for_library'], isFalse);
    });

    test('the delete is still refused after such an edit (the lock holds)',
        () async {
      await _put('custom_exercise_1', _stored(_uuidA, 'A', approved: true));
      await _upsert('custom_exercise_1', staleEdit(_uuidA), mustExist: true);
      final r = await _delete('custom_exercise_1');
      expect(r.success, isFalse);
      expect(_exKeys(), ['custom_exercise_1']);
    });
  });
}
