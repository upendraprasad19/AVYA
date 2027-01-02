// test/sync/custom_exercise_delete_sync_test.dart
//
// Plan docs/plans/custom-exercise-delete.md (unit C2, section 3 delete half):
// the sync side of deleting a custom exercise, on the wire (the paging stub
// server). Twin BY NAME of test/sync/custom_food_delete_sync_test.dart.
//
// COMPLETE CONTRACT TABLE OF THE STUB SERVER AND THE FAKES USED
// (real Hive via SyncHarness, the real writer / queue / settle / SyncService;
// the only fake is `SyncStubServer`, a local HttpServer behind a real
// SupabaseClient, installed by `SyncHarness.setUp`):
//
//   Request shape                      Answers                    Records
//   ---------------------------------  -------------------------  ---------------------
//   DELETE user_custom_exercises       setUp's responder: 200     every request, in
//     (the drain)                      with [{id: <eq value>}],   arrival order, with
//                                      i.e. "the row I removed";  `query` (last value
//                                      the cloud model below      per key), `body`,
//                                      answers [] for an id the   `headers`
//                                      test marked approved in
//                                      the cloud AND a request
//                                      that carries the `or=`
//                                      approved filter (it is
//                                      the third filter's
//                                      effect); with
//                                      `writeResponders` removed
//                                      the default answer is []
//                                      (the zero-row path)
//   POST user_custom_exercises         default (no responder      the body rows (`rows`)
//     (the push loop's upsert)         match): 2xx, no rows
//   DELETE answered by `writeFailers`  409 + the given JSON,      still recorded
//                                      the SDK throws
//   hold('user_custom_exercises',      the FIRST matching write   `arrived` completes
//     method: ...)                     waits until `release()`;   when it lands; a
//                                      one-shot (later requests   hold NEVER matches
//                                      pass)                      a second request
//   beforeWrite[table]                 runs BEFORE the hold and   n/a
//                                      the answer, awaited (a
//                                      test can mutate the world
//                                      while the request is on
//                                      the wire)
//   GET user_custom_exercises          `pagedTables` rows, newest ids first (the
//     (the restore)                    paging order), clamped; a table that is not
//                                      listed answers []
//   POST functions/v1/log-client-error `functionResponders` or the default; recorded
//                                      with `functionName` (the failure report)
//
// Ordering rules the cases rely on:
//   - `beforeWrite` runs first, then a hold, then `writeFailers`, then the
//     answer: a hook sees the request BEFORE the server applies it.
//   - A hold is matched by (method, table) in registration order and only the
//     FIRST request that satisfies it is held.
//   - The drain runs BEFORE the push loop inside one pass; one pass at a time
//     per account while either delete switch is live (`customItemsSerialised`).
//   - `debugAfterCustomExerciseSettleForTests` is awaited between the settle's
//     return and the synchronous pre-send checks; null means NO await there.
//   - `ErrorTelemetry.debugOnLogEventForTests` sees `logEvent` op names only.
//   - `quiet()` holds the live user at null for the body, so the unawaited
//     pass a write fires returns at once and sends nothing.
//
// Writer / queue / settle rules: test/contracts/custom_exercise_delete_behavioral_test.dart.
//
// Mutants (each reddens a test below; the diagnose records the run): no slot;
// the user id read after the ticket without the re-check; no timeout on the
// DELETE and on the upserts; the drained add AFTER the entry remove; no sink
// guard after the await; the pre-send isQueued and any-key checks removed; no
// owner check before the send; the `user_id` term removed; the approved `or`
// filter removed; `.select('id')` removed; a non-uuid entry kept; the drain
// failure skipping the push loop; a report per failing entry; no queued-id
// restore skip; no drained-id restore skip; `_onUserChanged` not resetting
// the drained set; the switch ignored by the drain; `_boundCustomItemRequest`
// or `_syncCustomItems` reading the food switch instead of
// `customItemsSerialised`.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/pending_custom_exercise_deletes.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _idB = 'bbbbbbbb-1111-2222-3333-444444444444';
const _idC = 'cccccccc-1111-2222-3333-444444444444';
const _at = '2026-11-02T08:00:00+00:00';
const _switch = 'disable_custom_exercise_delete';
const _foodSwitch = 'disable_custom_food_delete';

Map<String, dynamic> _local(String? id, String name) => {
      'id': ?id,
      'name': name,
      'category': 'strength',
      'logging_type': 'weight_reps',
      'default_sets': 3,
      'primary_muscles': <String>['chest'],
      'is_custom': true,
      'type': 'exercise',
      'submitted_to_library': false,
      'approved_for_library': false,
      'created_at': _at,
    };

Map<String, dynamic> _cloud(String id, String name) => {
      ..._local(id, name)..remove('is_custom')..remove('type'),
      'user_id': kTestUserId,
    };

void main() {
  late SyncHarness h;

  /// Ids the cloud model holds as approved: a DELETE that carries the `or=`
  /// approved filter matches no row for them.
  late Set<String> cloudApproved;

  setUp(() async {
    h = SyncHarness();
    await h.setUp();
    h.server.clear();
    PendingCustomExerciseDeletes.drained.clear();
    cloudApproved = <String>{};
    // Every DELETE answers the row it removed (a bare default would answer
    // [], the zero-row path), except an approved row behind the approved filter.
    h.server.writeResponders['user_custom_exercises'] = (req) {
      if (req.method != 'DELETE') return null;
      final id = (req.query['id'] ?? '').replaceFirst('eq.', '');
      final filtered = (req.query['or'] ?? '').contains('approved_for_library');
      if (filtered && cloudApproved.contains(id)) return <Object>[];
      return [
        {'id': id}
      ];
    };
  });

  tearDown(() async {
    SyncService.customItemRequestTimeoutForTests = null;
    SyncService.debugAfterCustomExerciseSettleForTests = null;
    PendingCustomExerciseDeletes.debugOnRemoveForTests = null;
    WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests = null;
    ErrorTelemetry.debugOnLogEventForTests = null;
    PendingCustomExerciseDeletes.drained.clear();
    await h.tearDown();
  });

  // ── helpers ────────────────────────────────────────────────────────────

  Future<void> putEx(String key, String? id, String name) =>
      HiveService.instance.customBox.put(key, _local(id, name));

  List<String> exKeys() => HiveService.instance.customBox.keys
      .whereType<String>()
      .where((k) => k.startsWith('custom_exercise_'))
      .toList();

  /// A write that must NOT start a sync pass of its own (no live user while it
  /// runs: the unawaited pass it fires returns at once).
  Future<T> quiet<T>(Future<T> Function() body) async {
    HiveUserSession.debugCurrentUidResolverForTests = () => null;
    try {
      return await body();
    } finally {
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    }
  }

  List<StubRequest> deletes() => h.server
      .writesTo('user_custom_exercises')
      .where((r) => r.method == 'DELETE')
      .toList();

  List<StubRequest> upserts() => h.server
      .writesTo('user_custom_exercises')
      .where((r) => r.method == 'POST')
      .toList();

  Future<void> pass() => SyncService.instance.syncCustomItemsNow();

  Future<void> pump([int ms = 120]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  /// Queue entry as the writer would, WITHOUT touching the keys.
  Future<void> queue(String id, {int at = 1000, String name = 'X'}) =>
      PendingCustomExerciseDeletes.add(id: id, name: name, deletedAtMs: at);

  Future<WriteResult> writerUpsert(String key, Map<String, dynamic> row) =>
      WorkoutWriteService.instance.upsertCustomExercise(
          key: key, exercise: row, source: WriteSource.manual);

  group('the drain', () {
    test('sends DELETE id AND user_id AND the approved filter with select=id; '
        'the drained id is in the set BEFORE the entry leaves the queue; the '
        'entry is removed (M: user_id term removed, or filter removed, select '
        'removed, drained add after remove)', () async {
      await putEx('custom_exercise_1', _idA, 'Dips');
      final del = await quiet(
          () => WorkoutWriteService.instance.deleteCustomExercise('custom_exercise_1'));
      expect(del.success, isTrue);
      var drainedWhenEntryLeft = false;
      PendingCustomExerciseDeletes.debugOnRemoveForTests = (id) =>
          drainedWhenEntryLeft =
              PendingCustomExerciseDeletes.drained.contains(id);

      await pass();

      final d = deletes();
      expect(d, hasLength(1));
      expect(d.single.query['id'], 'eq.$_idA');
      expect(d.single.query['user_id'], 'eq.$kTestUserId');
      expect(d.single.query['or'],
          '(approved_for_library.is.null,approved_for_library.eq.false)');
      expect(d.single.query['select'], 'id');
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
      expect(PendingCustomExerciseDeletes.drained, {_idA});
      expect(drainedWhenEntryLeft, isTrue,
          reason: 'a restore must never see an empty queue and an empty set');
    });

    test('a DELETE that matches no row is a success and logs the LOW event '
        '(M: select removed)', () async {
      h.server.writeResponders.remove('user_custom_exercises');
      final events = <String>[];
      ErrorTelemetry.debugOnLogEventForTests =
          (op, {String? message}) => events.add(op);
      await queue(_idA);
      await pass();
      expect(deletes(), hasLength(1));
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
      expect(events, contains('custom_exercise_delete_no_row'));
    });

    test('a row the cloud approved while this device held the stale false '
        'answers empty: the entry leaves, the event is logged, and the row is '
        'NOT deleted (M: the or filter removed)', () async {
      cloudApproved.add(_idA);
      final events = <String>[];
      ErrorTelemetry.debugOnLogEventForTests =
          (op, {String? message}) => events.add(op);
      await queue(_idA);
      await pass();
      expect(deletes(), hasLength(1));
      expect(deletes().single.query['or'], contains('approved_for_library'));
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
      expect(events, contains('custom_exercise_delete_no_row'));
    });

    test('MIRROR: an id the cloud did NOT approve answers its row and logs '
        'no event', () async {
      final events = <String>[];
      ErrorTelemetry.debugOnLogEventForTests =
          (op, {String? message}) => events.add(op);
      await queue(_idA);
      await pass();
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
      expect(events, isNot(contains('custom_exercise_delete_no_row')));
    });

    test('an entry whose id is not a uuid is dropped, never sent '
        '(M: a non-uuid entry kept)', () async {
      await queue('17000000');
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
    });

    test('a failing DELETE keeps its entry, the push loop still runs and ONE '
        'failure is reported for two failing entries (M: the drain skips the '
        'push loop, a report per entry)', () async {
      h.server.writeFailers['user_custom_exercises'] = (req) =>
          req.method == 'DELETE' ? {'code': 'XX000', 'message': 'boom'} : null;
      await putEx('custom_exercise_7', _idC, 'Still here');
      await queue(_idA);
      await queue(_idB);
      await pass();
      await pump(300);

      expect(
          PendingCustomExerciseDeletes.read().map((e) => e['id']).toSet(),
          {_idA, _idB});
      expect(deletes(), hasLength(2),
          reason: 'a failing entry must not stop the next one (M: the failure '
              'propagates out of the loop)');
      expect(PendingCustomExerciseDeletes.drained, isEmpty);
      expect(upserts().expand((r) => r.rows).map((r) => r['id']), [_idC],
          reason: 'the push loop ran after the failed drain');
      final reports = h.server.requests
          .where((r) =>
              r.functionName == 'log-client-error' &&
              jsonEncode(r.body).contains('delete_custom_exercise'))
          .length;
      expect(reports, 1,
          reason: 'exactly one report for two failing entries (a bound that '
              'allows 0 would pass with the report path broken)');
    });

    test('a DELETE that never answers times out, keeps the entry and frees '
        'the slot (M: no timeout on the DELETE)', () async {
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 300);
      h.server.hold('user_custom_exercises', method: 'DELETE');
      await queue(_idA);
      final watch = Stopwatch()..start();
      await pass().timeout(const Duration(seconds: 8));
      expect(watch.elapsedMilliseconds, lessThan(2500),
          reason: 'the SDK aborts the attempt at the bound (M: no SDK-level '
              'timeout, only the 5 s backstop)');
      expect(PendingCustomExerciseDeletes.isQueuedId(_idA), isTrue);
      expect(PendingCustomExerciseDeletes.drained, isEmpty);
      // The slot is free: a further pass is not stuck behind the dead one.
      await pass().timeout(const Duration(seconds: 8));
    });

    test('the switch SET: no drain, the entry stays (M: the drain ignores '
        'the switch)', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await queue(_idA);
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomExerciseDeletes.isQueuedId(_idA), isTrue);
    });

    test('a crash remainder (entry, keys still there) is healed by the next '
        'pass: the keys go and the DELETE is sent; both key shapes', () async {
      await putEx('custom_exercise_1', _idA, 'Dips');
      await putEx('custom_exercise_$_idA', _idA, 'Dips');
      await queue(_idA, at: 5000);
      await pass();
      expect(exKeys(), isEmpty);
      expect(deletes(), hasLength(1));
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
    });

    test('a crash remainder with NO stored id (the whole key is the shown id) '
        'is NOT touched by an entry of another id: nothing removed, one '
        'DELETE (M: the settle reads the key suffix)', () async {
      // The exercise rule shows the WHOLE key for an id-less row, so a row
      // keyed by a uuid suffix without a stored id is a DIFFERENT exercise.
      await putEx('custom_exercise_$_idA', null, 'Dips');
      await queue(_idA, at: 5000);
      await pass();
      expect(exKeys(), ['custom_exercise_$_idA'],
          reason: 'the exercise shows its whole key, not the suffix');
      expect(deletes(), hasLength(1));
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
    });

    test('the WRITER parked between its queue step and its key removal: the '
        'drain sends NOTHING and touches no key; after the release the delete '
        'completes and one DELETE goes out (M: settle without the lock)',
        () async {
      await putEx('custom_exercise_1', _idA, 'Dips');
      final gate = Completer<void>();
      final parked = Completer<void>();
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      // NOT through quiet(): that holds the live user at null until the
      // delete returns, so the pass would return before it reached the settle
      // and the test would pass for the wrong reason.
      final del =
          WorkoutWriteService.instance.deleteCustomExercise('custom_exercise_1');
      await parked.future;
      final run = pass();
      await pump();
      expect(deletes(), isEmpty);
      expect(exKeys(), ['custom_exercise_1']);
      gate.complete();
      expect((await del).success, isTrue);
      await run;
      await pass();
      expect(deletes(), hasLength(1));
      expect(exKeys(), isEmpty);
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
    });
  });

  group('a hung writer', () {
    test('the settle is bounded: a writer that never lets go of its lock '
        'costs the pass one timeout, not the slot (M: the settle timeout '
        'removed)', () async {
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 300);
      await putEx('custom_exercise_1', _idA, 'Dips');
      final gate = Completer<void>();
      final parked = Completer<void>();
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      // NOT through quiet(): see the drain group.
      final del =
          WorkoutWriteService.instance.deleteCustomExercise('custom_exercise_1');
      await parked.future;
      await pass().timeout(const Duration(seconds: 8));
      expect(deletes(), isEmpty);
      gate.complete();
      await del;
    });
  });

  group('the drain stops early', () {
    test('the FIRST settle timeout ends the pass\'s drain: four entries cost '
        'one bound, not four (M: no break on the timeout)', () async {
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 400);
      await putEx('custom_exercise_1', _idA, 'Dips');
      final gate = Completer<void>();
      final parked = Completer<void>();
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final del =
          WorkoutWriteService.instance.deleteCustomExercise('custom_exercise_1');
      await parked.future;
      await queue(_idB);
      await queue(_idC);
      await queue('dddddddd-1111-2222-3333-444444444444');
      final watch = Stopwatch()..start();
      await pass().timeout(const Duration(seconds: 8));
      expect(watch.elapsedMilliseconds, lessThan(1200),
          reason: 'four settles behind a hung writer would take 4 x 400 ms');
      expect(deletes(), isEmpty);
      gate.complete();
      await del;
    });

    test('an account change inside entry one\'s DELETE (which then FAILS, so '
        'the loop goes on) ends the drain at the TOP of entry two: its settle '
        'never runs (M: no owner check at the loop top)', () async {
      h.server.writeFailers['user_custom_exercises'] = (req) {
        if (req.method != 'DELETE') return null;
        HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
        return {'code': 'XX000', 'message': 'boom'};
      };
      await queue(_idA);
      await queue(_idB);
      var settles = 0;
      SyncService.debugAfterCustomExerciseSettleForTests = () async => settles++;
      await pass();
      expect(settles, 1,
          reason: 'entry two\'s settle must not run for a departed account');
      expect(PendingCustomExerciseDeletes.isQueuedId(_idB), isTrue);
    });

    test('an account change inside the settle seam ends the pass before the '
        'send (the pre-send owner check)', () async {
      await queue(_idA);
      SyncService.debugAfterCustomExerciseSettleForTests = () async {
        HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      };
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomExerciseDeletes.isQueuedId(_idA), isTrue);
    });
  });

  test('_onUserChanged resets the slot and the drained set BEFORE the '
      'statements that may throw (source order pin; M: the two lines moved '
      'below them)', () {
    final src = File('lib/core/services/sync_service.dart').readAsStringSync();
    final body = src.substring(src.indexOf('void _onUserChanged() {'));
    final food = body.indexOf('PendingCustomFoodDeletes.resetForUser();');
    final drained = body.indexOf('PendingCustomExerciseDeletes.resetForUser();');
    final slot = body.indexOf('_customItemsSlot.reset();');
    final tracker = body.indexOf('ExlogPushState.replaceTracker();');
    final inFlight = body.indexOf('CoachInteractionRepository.clearInFlight();');
    expect(drained, greaterThan(-1));
    expect(slot, greaterThan(-1));
    expect(drained, greaterThan(food),
        reason: 'the exercise reset sits right after the food reset');
    expect(drained, lessThan(tracker));
    expect(slot, lessThan(tracker));
    expect(slot, lessThan(inFlight));
  });

  group('the checks around the send', () {
    test('an account change between the settle and the send sends nothing and '
        'RETURNS (M: no owner check before the send)', () async {
      await queue(_idA);
      await queue(_idB);
      SyncService.debugAfterCustomExerciseSettleForTests = () async {
        HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      };
      await pass();
      expect(deletes(), isEmpty,
          reason: 'a RETURN: the second entry is not sent either');
      expect(PendingCustomExerciseDeletes.read(), hasLength(2));
    });

    test('the id-less arm: a key with NO stored id shows its WHOLE key, so it '
        'never blocks the send of a uuid entry; a key that stores the id '
        'does (M: the drain\'s any-key check reads the key suffix)', () async {
      await queue(_idA, at: 1000);
      SyncService.debugAfterCustomExerciseSettleForTests = () async {
        await putEx('custom_exercise_$_idA', null, 'Dips');
      };
      await pass();
      expect(deletes(), hasLength(1),
          reason: 'the id-less row is another exercise (its id is its key)');
      expect(exKeys(), ['custom_exercise_$_idA']);
    });

    test('an entry cancelled between the settle and the send is not sent '
        '(M: the pre-send isQueued check removed)', () async {
      await queue(_idA);
      SyncService.debugAfterCustomExerciseSettleForTests =
          () => PendingCustomExerciseDeletes.cancelFor(_idA);
      await pass();
      expect(deletes(), isEmpty);
    });

    test('a key that holds the id between the settle and the send blocks the '
        'send and keeps the entry (M: the pre-send any-key check removed)',
        () async {
      await queue(_idA, at: 1000);
      SyncService.debugAfterCustomExerciseSettleForTests = () => putEx(
          'custom_exercise_${DateTime.now().millisecondsSinceEpoch + 99999}',
          _idA,
          'Dips');
      await pass();
      expect(deletes(), isEmpty);
      expect(exKeys(), hasLength(1));
    });

    test('a create waiting on the lock that lands between the settle and the '
        'send: no DELETE goes out (M: both pre-send checks removed)', () async {
      await queue(_idA, at: 1000, name: 'Dips');
      SyncService.debugAfterCustomExerciseSettleForTests = () async {
        HiveUserSession.debugCurrentUidResolverForTests = () => null;
        await writerUpsert(
            'custom_exercise_${DateTime.now().millisecondsSinceEpoch + 99999}',
            _local(_idA, 'Dips'));
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      };
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
      expect(exKeys(), hasLength(1));
    });

    test('a re-create DURING the DELETE\'s await: the entry is gone, the id '
        'is NOT drained, and the stub saw the DELETE then the upsert '
        '(M: no sink guard after the await)', () async {
      await putEx('custom_exercise_1', _idA, 'Dips');
      await quiet(() =>
          WorkoutWriteService.instance.deleteCustomExercise('custom_exercise_1'));
      h.server.beforeWrite['user_custom_exercises'] = (req) async {
        if (req.method != 'DELETE') return;
        h.server.beforeWrite.remove('user_custom_exercises');
        await writerUpsert(
            'custom_exercise_${DateTime.now().millisecondsSinceEpoch + 99999}',
            _local(_idA, 'Dips'));
      };
      await pass();
      await pass(); // the pass the create fired runs behind this one
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
      expect(PendingCustomExerciseDeletes.drained.contains(_idA), isFalse);
      final order = h.server
          .writesTo('user_custom_exercises')
          .map((r) => r.method)
          .toList();
      expect(order.first, 'DELETE');
      expect(order, contains('POST'));
      expect(order.indexOf('POST'), greaterThan(order.indexOf('DELETE')));
    });

    test('an account change DURING the await drains nothing and keeps the '
        'entry (M: no owner sink guard after the await)', () async {
      await queue(_idA);
      h.server.beforeWrite['user_custom_exercises'] = (req) async {
        if (req.method == 'DELETE') {
          HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
        }
      };
      await pass();
      expect(deletes(), hasLength(1));
      expect(PendingCustomExerciseDeletes.drained, isEmpty);
      expect(PendingCustomExerciseDeletes.isQueuedId(_idA), isTrue,
          reason: 'the new account must not mark or remove the old one\'s entry');
    });

    test('an entry cancelled DURING the await is not drained and not removed '
        'twice (M: the entry sink guard removed)', () async {
      await queue(_idA);
      h.server.beforeWrite['user_custom_exercises'] = (req) async {
        if (req.method == 'DELETE') {
          await PendingCustomExerciseDeletes.cancelFor(_idA);
        }
      };
      await pass();
      expect(PendingCustomExerciseDeletes.drained, isEmpty);
    });

    test('a key that appears DURING the await keeps the entry and drains '
        'nothing (M: the any-key sink guard removed)', () async {
      await queue(_idA, at: 1000);
      h.server.beforeWrite['user_custom_exercises'] = (req) async {
        if (req.method == 'DELETE') {
          await putEx(
              'custom_exercise_${DateTime.now().millisecondsSinceEpoch + 99999}',
              _idA,
              'Dips');
        }
      };
      await pass();
      expect(PendingCustomExerciseDeletes.drained, isEmpty);
      expect(PendingCustomExerciseDeletes.isQueuedId(_idA), isTrue);
    });
  });

  group('the single-flight slot', () {
    test('two overlapping passes serialise: one request on the wire while '
        'the first is held (M: no slot)', () async {
      await putEx('custom_exercise_1', _idA, 'Dips');
      final hold = h.server.hold('user_custom_exercises');
      final first = pass();
      await hold.arrived;
      final second = pass();
      await pump();
      expect(upserts(), hasLength(1),
          reason: 'the second pass must wait for the first');
      hold.release();
      await Future.wait([first, second]).timeout(const Duration(seconds: 8));
    });

    test('a hung upsert times out and frees the slot (M: no timeout on the '
        'upserts)', () async {
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 300);
      await putEx('custom_exercise_1', _idA, 'Dips');
      h.server.hold('user_custom_exercises');
      final watch = Stopwatch()..start();
      await pass().timeout(const Duration(seconds: 8));
      expect(watch.elapsedMilliseconds, lessThan(2500),
          reason: 'aborted at the SDK bound, not at the 5 s backstop');
      await pass().timeout(const Duration(seconds: 8));
    });

    test('a failure report that never answers does not hold the slot '
        '(M: the report awaited inside the slot)', () async {
      final never = Completer<StubRpcReply>();
      h.server.functionResponders['log-client-error'] = (_) => never.future;
      await putEx('custom_exercise_1', _idA, 'Dips');
      // The pass's own tail throws (the sync box is closed), which is the outer
      // catch: its report is the call that hangs.
      await Hive.box('syncBox').close();
      // NOT awaited: `syncCustomItemsNow` itself awaits the report, which is
      // the point (the caller waits, the slot must not).
      final first = pass();
      await pump(400);
      await Hive.openBox('syncBox');
      await pass().timeout(const Duration(seconds: 8));
      never.complete(const StubRpcReply(200, {}));
      await first.timeout(const Duration(seconds: 8));
    });

    test('tickets waiting across an account swap send nothing (M: the user '
        'read after the ticket without the re-check)', () async {
      await putEx('custom_exercise_1', _idA, 'Dips');
      final hold = h.server.hold('user_custom_exercises');
      final first = pass();
      await hold.arrived;
      final w1 = pass();
      final w2 = pass();
      HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      hold.release();
      await Future.wait([first, w1, w2]).timeout(const Duration(seconds: 8));
      expect(upserts(), hasLength(1),
          reason: 'only the pass that was already on the wire');
    });

    test('an account change resets the slot and the drained set '
        '(M: _onUserChanged resets neither)', () async {
      await putEx('custom_exercise_1', _idA, 'Dips');
      PendingCustomExerciseDeletes.drained.add(_idB);
      final hold = h.server.hold('user_custom_exercises');
      final first = pass();
      await hold.arrived;
      HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      SingletonLifecycleRegistry.notifyUserChanged();
      expect(PendingCustomExerciseDeletes.drained, isEmpty);
      // A pass for the NEW account starts at once, not behind the old one.
      await pass().timeout(const Duration(seconds: 8));
      hold.release();
      await first.timeout(const Duration(seconds: 8));
    });

    test('resetForUser clears the drained set', () {
      PendingCustomExerciseDeletes.drained.add(_idA);
      PendingCustomExerciseDeletes.resetForUser();
      expect(PendingCustomExerciseDeletes.drained, isEmpty);
    });
  });

  group('the two switches share the pass', () {
    test('the FOOD switch engaged, the exercise switch live: the pass is '
        'still single flight (M: _syncCustomItems reads the food switch)',
        () async {
      await HiveService.instance.configBox.put(_foodSwitch, true);
      await putEx('custom_exercise_1', _idA, 'Dips');
      final hold = h.server.hold('user_custom_exercises');
      final first = pass();
      await hold.arrived;
      final second = pass();
      await pump();
      expect(upserts(), hasLength(1),
          reason: 'the second pass must wait for the first');
      hold.release();
      await Future.wait([first, second]).timeout(const Duration(seconds: 8));
    });

    test('the FOOD switch engaged, the exercise switch live: a hung request '
        'is still bounded (M: _boundCustomItemRequest reads the food switch)',
        () async {
      await HiveService.instance.configBox.put(_foodSwitch, true);
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 300);
      h.server.hold('user_custom_exercises', method: 'DELETE');
      await queue(_idA);
      final watch = Stopwatch()..start();
      await pass().timeout(const Duration(seconds: 8));
      expect(watch.elapsedMilliseconds, lessThan(2500),
          reason: 'aborted at the SDK bound, not at the 5 s backstop');
      expect(PendingCustomExerciseDeletes.isQueuedId(_idA), isTrue);
    });

    test('the FOOD switch engaged, the exercise switch live: the exercise '
        'drain still runs', () async {
      await HiveService.instance.configBox.put(_foodSwitch, true);
      await queue(_idA);
      await pass();
      expect(deletes(), hasLength(1));
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
    });

    test('BOTH engaged: the old body, no slot, no bound, no drain '
        '(two overlapping passes both reach the wire)', () async {
      await HiveService.instance.configBox.put(_foodSwitch, true);
      await HiveService.instance.configBox.put(_switch, true);
      await putEx('custom_exercise_1', _idA, 'Dips');
      await queue(_idB);
      final hold = h.server.hold('user_custom_exercises');
      final first = pass();
      await hold.arrived;
      final second = pass();
      await pump(300);
      expect(upserts(), hasLength(2),
          reason: 'unserialised: the second pass does not wait');
      hold.release();
      await Future.wait([first, second]).timeout(const Duration(seconds: 8));
      expect(deletes(), isEmpty);
      expect(PendingCustomExerciseDeletes.isQueuedId(_idB), isTrue);
    });
  });

  group('the restore', () {
    Future<void> restore(List<Map<String, dynamic>> rows) async {
      h.server.pagedTables['user_custom_exercises'] = rows;
      h.server.pagedTables['user_custom_foods'] = [];
      await SyncService.instance.restoreCustomItemsForSyncDomain();
    }

    test('a queued id is not written back (M: no queued-id skip)', () async {
      await queue(_idA);
      await restore([_cloud(_idA, 'Dips'), _cloud(_idB, 'Rows')]);
      expect(exKeys(), ['custom_exercise_$_idB']);
    });

    test('a drained id is not written back (M: no drained-id skip)', () async {
      PendingCustomExerciseDeletes.drained.add(_idA);
      await restore([_cloud(_idA, 'Dips'), _cloud(_idB, 'Rows')]);
      expect(exKeys(), ['custom_exercise_$_idB']);
    });

    test('an id that became drained DURING the loop is skipped at its own '
        'put (M: the drained set read once before the loop)', () async {
      // The restore walks the rows highest id first (the paging order), so the
      // trigger row is the first one put and the target the last.
      const trigger = 'ffffffff-0000-0000-0000-000000000000';
      final sub = HiveService.instance.customBox
          .watch(key: 'custom_exercise_$trigger')
          .listen((_) => PendingCustomExerciseDeletes.drained.add(_idA));
      try {
        await restore([
          _cloud(trigger, 'Trigger'),
          for (var i = 0; i < 3; i++)
            _cloud('cccccccc-0000-0000-0000-00000000000$i', 'Filler $i'),
          _cloud(_idA, 'Rows'),
        ]);
      } finally {
        await sub.cancel();
      }
      expect(exKeys(), contains('custom_exercise_$trigger'));
      expect(exKeys(), isNot(contains('custom_exercise_$_idA')));
    });

    test('with nothing queued the rows land as before', () async {
      await restore([_cloud(_idA, 'Dips'), _cloud(_idB, 'Rows')]);
      expect(exKeys().toSet(),
          {'custom_exercise_$_idA', 'custom_exercise_$_idB'});
    });

    test('the switch SET: the restore does not skip a queued id', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await queue(_idA);
      await restore([_cloud(_idA, 'Dips')]);
      expect(exKeys(), ['custom_exercise_$_idA']);
    });

    test('a row restored after a delete queued mid-loop is healed by the next '
        'pass: the uuid key goes and the DELETE is sent', () async {
      await restore([_cloud(_idA, 'Dips')]);
      expect(exKeys(), ['custom_exercise_$_idA']);
      await queue(_idA, at: 1000);
      await pass();
      expect(exKeys(), isEmpty);
      expect(deletes(), hasLength(1));
    });

    test('the approved-in-cloud row: the drain empties its entry, and the '
        'NEXT restore writes the exercise back (stated behaviour)', () async {
      cloudApproved.add(_idA);
      await queue(_idA);
      await pass();
      expect(PendingCustomExerciseDeletes.read(), isEmpty);
      // The id is drained in this run: a restore in the SAME run still skips it.
      await restore([_cloud(_idA, 'Dips')..['approved_for_library'] = true]);
      expect(exKeys(), isEmpty);
      // A relaunch starts with an empty drained set: the restore adopts the row.
      PendingCustomExerciseDeletes.resetForUser();
      await restore([_cloud(_idA, 'Dips')..['approved_for_library'] = true]);
      expect(exKeys(), ['custom_exercise_$_idA']);
    });
  });
}
