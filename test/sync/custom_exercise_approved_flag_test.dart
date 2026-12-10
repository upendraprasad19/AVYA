// test/sync/custom_exercise_approved_flag_test.dart
//
// Plan docs/plans/custom-exercise-delete.md (unit C3): `approved_for_library`
// of a custom exercise is SERVER-OWNED. The push never sends it, the restore
// mirrors the cloud's value into a held row (both directions), and the writer
// never lets a caller change it on an existing row. Twin of
// test/sync/custom_food_lock_sync_test.dart (adoption) and of the measurement
// fingerprint precedent (shipping re-pushes nothing).
//
// COMPLETE CONTRACT TABLE OF THE STUB SERVER AND THE FAKES USED
// (real Hive via SyncHarness, the real writer / queue / SyncService; the only
// fake is `SyncStubServer`, a local HttpServer behind a real SupabaseClient):
//
//   Request shape                      Answers                  Records
//   ---------------------------------  -----------------------  -----------------
//   POST user_custom_exercises         2xx, no rows (default)   `rows` = the body
//     (the push loop's upsert)                                  rows, in order
//   DELETE user_custom_exercises       none queued in these     recorded; the
//     (the drain)                      cases: not sent          cases assert none
//   GET user_custom_exercises          `pagedTables` rows,      n/a
//     (the restore)                    newest ids first; a
//                                      table not listed: []
//   POST functions/v1/log-client-error default                  recorded
//
// Ordering rules the cases rely on:
//   - `quiet()` holds the live user at null for its body, so the unawaited
//     pass a write fires returns at once and sends nothing; every push below
//     is an explicit `pass()` (`syncCustomItemsNow`).
//   - The restore runs through `restoreCustomItemsForSyncDomain` with the rows
//     in `pagedTables`; the owner is `kTestUserId` (the Hive session owner).
//   - The skip index entry of an exercise is `exercise:<id>` in the customItem
//     index; its fingerprint is the hash of the projection WITH the flag as
//     stored (today's content). Engaging the approved-sync switch for one
//     pass records exactly the fingerprint the OLD body recorded.
//   - An adoption changes only `approved_for_library` of a held row, so the
//     row's fingerprint changes once: the next pass pushes it once (without
//     the flag), the pass after that nothing.
//
// Mutants (each reddens a test below; the diagnose records the run): the
// projection sends the flag again; the fingerprint is taken from the sent
// body; the stored-flag rule removed (behavioral test); the adoption call
// removed from the restore; the adoption ignoring the queued / drained skip.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/pending_custom_exercise_deletes.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';

import '../helpers/hive_test_setup.dart';
import 'sync_domain_skip_harness.dart';

const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _idB = 'bbbbbbbb-1111-2222-3333-444444444444';
const _at = '2026-11-02T08:00:00+00:00';
const _flag = 'approved_for_library';
const _approvedSwitch = 'disable_custom_exercise_approved_sync';

Map<String, dynamic> _local(String id, String name, {Object? approved = false}) =>
    {
      'id': id,
      'name': name,
      'category': 'strength',
      'logging_type': 'weight_reps',
      'default_sets': 3,
      'primary_muscles': <String>['chest'],
      'is_custom': true,
      'type': 'exercise',
      'submitted_to_library': false,
      if (approved != 'absent') _flag: approved,
      'created_at': _at,
    };

Map<String, dynamic> _cloud(String id, String name, {Object? approved = true}) =>
    {
      ..._local(id, name, approved: approved)
        ..remove('is_custom')
        ..remove('type'),
      'user_id': kTestUserId,
    };

void main() {
  late SyncHarness h;

  setUp(() async {
    h = SyncHarness();
    await h.setUp();
    h.server.clear();
    PendingCustomExerciseDeletes.drained.clear();
  });

  tearDown(() async {
    PendingCustomExerciseDeletes.drained.clear();
    await h.tearDown();
  });

  // ── helpers ────────────────────────────────────────────────────────────

  Future<T> quiet<T>(Future<T> Function() body) async {
    HiveUserSession.debugCurrentUidResolverForTests = () => null;
    try {
      return await body();
    } finally {
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    }
  }

  Map<String, dynamic> row(String key) => Map<String, dynamic>.from(
      HiveService.instance.customBox.get(key) as Map);

  Future<void> putEx(String key, Map<String, dynamic> r) =>
      HiveService.instance.customBox.put(key, r);

  List<Map<String, dynamic>> sentRows() => [
        for (final r in h.server
            .writesTo('user_custom_exercises')
            .where((r) => r.method == 'POST'))
          ...r.rows,
      ];

  Future<void> pass() => SyncService.instance.syncCustomItemsNow();

  Future<void> restore(List<Map<String, dynamic>> cloudRows) async {
    h.server.pagedTables['user_custom_exercises'] = cloudRows;
    h.server.pagedTables['user_custom_foods'] = [];
    await SyncService.instance.restoreCustomItemsForSyncDomain();
  }

  Future<WriteResult> edit(String key, Map<String, dynamic> r) => quiet(() =>
      WorkoutWriteService.instance.upsertCustomExercise(
          key: key, exercise: r, source: WriteSource.manual, mustExist: true));

  group('the push never sends the flag', () {
    test('an edit of a locally-false exercise pushes an upsert body with NO '
        '`approved_for_library` key (M: the projection sends the flag again)',
        () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      final r = await edit(
          'custom_exercise_1', {..._local(_idA, 'Dips'), 'default_sets': 5});
      expect(r.success, isTrue);
      await pass();
      final sent = sentRows();
      expect(sent, hasLength(1));
      expect(sent.single['default_sets'], 5);
      expect(sent.single.containsKey(_flag), isFalse);
    });

    test('a create pushes none either', () async {
      final r = await quiet(() => WorkoutWriteService.instance
          .upsertCustomExercise(
              key: 'custom_exercise_2',
              exercise: _local(_idB, 'Rows'),
              source: WriteSource.manual));
      expect(r.success, isTrue);
      await pass();
      final sent = sentRows();
      expect(sent, hasLength(1));
      expect(sent.single['id'], _idB);
      expect(sent.single.containsKey(_flag), isFalse);
    });

    test('switch engaged: the flag is sent as stored (today\'s body)',
        () async {
      await HiveService.instance.configBox.put(_approvedSwitch, true);
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await pass();
      final sent = sentRows();
      expect(sent, hasLength(1));
      expect(sent.single[_flag], isFalse);
    });
  });

  group('shipping re-pushes nothing', () {
    test('a row confirmed under the OLD body\'s fingerprint is skipped on the '
        'first pass of the new body (M: the fingerprint is taken from the '
        'sent body)', () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await putEx('custom_exercise_2', _local(_idB, 'Rows', approved: true));
      // The OLD body: the switch engaged sends and fingerprints the flag.
      await HiveService.instance.configBox.put(_approvedSwitch, true);
      await pass();
      expect(sentRows(), hasLength(2));
      expect(
          SyncSkipIndex.readIndex(HiveService.instance.customBox,
              SyncSkipDomain.customItem.indexKey),
          isNotEmpty);
      // Ship: the switch goes away, the new body runs.
      await HiveService.instance.configBox.delete(_approvedSwitch);
      h.server.clear();
      await pass();
      expect(sentRows(), isEmpty,
          reason: 'a mass re-push would put back an exercise another device '
              'had deleted');
    });
  });

  group('adoption on restore', () {
    test('a HELD row the cloud approved is raised on EVERY key of the id, '
        'ONLY the flag changes, and the delete is then refused (M: the '
        'adoption call removed from the restore)', () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await putEx('custom_exercise_2', _local(_idA, 'Dips'));
      final before = row('custom_exercise_1');
      await restore([_cloud(_idA, 'Dips Renamed')]);
      expect(row('custom_exercise_1')[_flag], isTrue);
      expect(row('custom_exercise_2')[_flag], isTrue);
      expect({...row('custom_exercise_1')}..remove(_flag),
          {...before}..remove(_flag),
          reason: 'no updated_at bump, no content replaced');
      final del =
          await WorkoutWriteService.instance.deleteCustomExercise('custom_exercise_1');
      expect(del.success, isFalse);
      expect(del.code, 'exercise_locked');
    });

    test('a cloud false (or null) lowers a local true', () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips', approved: true));
      await putEx('custom_exercise_2', _local(_idB, 'Rows', approved: true));
      await restore([
        _cloud(_idA, 'Dips', approved: false),
        _cloud(_idB, 'Rows', approved: null),
      ]);
      expect(row('custom_exercise_1')[_flag], isFalse);
      expect(row('custom_exercise_2')[_flag], isFalse);
    });

    test('a cloud row WITHOUT the key says nothing: a local true stays',
        () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips', approved: true));
      await restore([_cloud(_idA, 'Dips', approved: 'absent')]);
      expect(row('custom_exercise_1')[_flag], isTrue);
    });

    test('a queued id and a drained id are NOT adopted (M: the skip ignored)',
        () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await putEx('custom_exercise_2', _local(_idB, 'Rows'));
      await PendingCustomExerciseDeletes.add(
          id: _idA, name: 'Dips', deletedAtMs: 1);
      PendingCustomExerciseDeletes.drained.add(_idB);
      await WorkoutWriteService.instance
          .adoptCloudApprovedExercises(kTestUserId, {_idA: true, _idB: true});
      expect(row('custom_exercise_1')[_flag], isFalse);
      expect(row('custom_exercise_2')[_flag], isFalse);
    });

    test('another owner: nothing is written', () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await WorkoutWriteService.instance.adoptCloudApprovedExercises(
          '99999999-aaaa-bbbb-cccc-dddddddddddd', {_idA: true});
      expect(row('custom_exercise_1')[_flag], isFalse);
    });

    test('only the sync owner view changed (Hive owner unchanged): nothing '
        'is written', () async {
      const other = '99999999-aaaa-bbbb-cccc-dddddddddddd';
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      HiveUserSession.debugCurrentUidResolverForTests = () => other;
      try {
        await WorkoutWriteService.instance
            .adoptCloudApprovedExercises(kTestUserId, {_idA: true});
      } finally {
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      }
      expect(row('custom_exercise_1')[_flag], isFalse);
    });

    test('only the Hive owner differs (the sync view names the caller): '
        'nothing is written', () async {
      const other = '99999999-aaaa-bbbb-cccc-dddddddddddd';
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      HiveUserSession.debugCurrentUidResolverForTests = () => other;
      try {
        await WorkoutWriteService.instance
            .adoptCloudApprovedExercises(other, {_idA: true});
      } finally {
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      }
      expect(row('custom_exercise_1')[_flag], isFalse);
    });

    test('the owner changes while the adoption waits for the lock: nothing '
        'is written', () async {
      const other = '99999999-aaaa-bbbb-cccc-dddddddddddd';
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await putEx('custom_exercise_2', _local(_idB, 'Rows'));
      final gate = Completer<void>();
      final parked = Completer<void>();
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final parkedDelete =
          WorkoutWriteService.instance.deleteCustomExercise('custom_exercise_2');
      await parked.future;
      final adoption = WorkoutWriteService.instance
          .adoptCloudApprovedExercises(kTestUserId, {_idA: true});
      HiveUserSession.debugCurrentUidResolverForTests = () => other;
      gate.complete();
      try {
        await parkedDelete;
        await adoption;
      } finally {
        WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests = null;
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      }
      expect(row('custom_exercise_1')[_flag], isFalse);
    });

    test('a writer stuck in its lock does not stall the restore past the '
        'bound (M: no .timeout)', () async {
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 200);
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await putEx('custom_exercise_2', _local(_idB, 'Rows'));
      final gate = Completer<void>();
      final parked = Completer<void>();
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final parkedDelete =
          WorkoutWriteService.instance.deleteCustomExercise('custom_exercise_2');
      await parked.future;
      try {
        final sw = Stopwatch()..start();
        await restore([_cloud(_idA, 'Dips')])
            .timeout(const Duration(seconds: 10));
        expect(sw.elapsed, lessThan(const Duration(seconds: 5)),
            reason: 'the restore returned although the lock was held');
      } finally {
        gate.complete();
        await parkedDelete;
        WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests = null;
        SyncService.customItemRequestTimeoutForTests = null;
      }
    });

    test('an empty map writes nothing and returns', () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await WorkoutWriteService.instance
          .adoptCloudApprovedExercises(kTestUserId, const {});
      expect(row('custom_exercise_1')[_flag], isFalse);
    });

    test('switch engaged: no adoption', () async {
      await HiveService.instance.configBox.put(_approvedSwitch, true);
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await restore([_cloud(_idA, 'Dips')]);
      expect(row('custom_exercise_1')[_flag], isFalse);
    });

    test('after an adoption the next pass pushes that row exactly once, '
        'without the flag, and the pass after that pushes nothing',
        () async {
      await putEx('custom_exercise_1', _local(_idA, 'Dips'));
      await pass();
      expect(sentRows(), hasLength(1));
      await restore([_cloud(_idA, 'Dips')]);
      expect(row('custom_exercise_1')[_flag], isTrue);
      h.server.clear();
      await pass();
      final sent = sentRows();
      expect(sent, hasLength(1));
      expect(sent.single.containsKey(_flag), isFalse);
      h.server.clear();
      await pass();
      expect(sentRows(), isEmpty, reason: 'no loop');
    });
  });
}
