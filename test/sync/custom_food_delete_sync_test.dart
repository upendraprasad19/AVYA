// test/sync/custom_food_delete_sync_test.dart
//
// Programme step 4b (OI-577, plan docs/plans/custom-food-delete.md): the sync
// side of deleting a custom food, on the wire (the paging stub server).
//
//   - the drain: `DELETE ... id AND user_id` with `.select('id')`, the drained
//     id joins the in-memory set BEFORE the entry leaves the queue, the sink
//     guards after the await, the pre-send checks, a failing DELETE keeps its
//     entry and the push loop still runs, a timed-out DELETE releases the slot;
//   - the single-flight slot: two overlapping passes serialise, a hung request
//     and a hung failure report never hold it, a ticket waiting across an
//     account swap sends nothing, `_onUserChanged` resets the slot and the
//     drained set;
//   - the restore skips a queued and a drained id and a crash remainder is
//     healed by the next pass.
//
// Writer / queue / settle rules: test/contracts/custom_food_delete_behavioral_test.dart.
//
// Mutants (each reddens a test below; the diagnose records the run): no slot;
// no release in finally; the release missing on the post-turn early return;
// the user id read after the ticket without the re-check; the failure report
// awaited inside the slot; no timeout on the DELETE and on the upserts;
// the drained add AFTER the entry remove; no sink guard after the await (the
// entry check, the any-key check); the pre-send isQueued check and the pre-send
// any-key check removed; no owner check before the send; the `user_id` term
// removed; `.select('id')` removed; a non-uuid entry kept; the drain failure
// skipping the push loop; a report per failing entry; no queued-id restore
// skip; no drained-id restore skip; `_onUserChanged` not resetting the slot or
// the drained set; the switch ignored by the drain.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/pending_custom_food_deletes.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _idA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _idB = 'bbbbbbbb-1111-2222-3333-444444444444';
const _idC = 'cccccccc-1111-2222-3333-444444444444';
const _at = '2026-11-02T08:00:00+00:00';
const _switch = 'disable_custom_food_delete';

Map<String, dynamic> _local(String id, String name) => {
      'id': id,
      'name': name,
      'calories_per_100g': 120,
      'protein_per_100g': 5,
      'carbs_per_100g': 20,
      'fat_per_100g': 3,
      'standard_serving_g': 100,
      'submitted_to_db': false,
      'created_at': _at,
    };

Map<String, dynamic> _cloud(String id, String name) => {
      ..._local(id, name),
      'user_id': kTestUserId,
      'approved': false,
    };

void main() {
  late SyncHarness h;

  setUp(() async {
    h = SyncHarness();
    await h.setUp();
    h.server.clear();
    PendingCustomFoodDeletes.drained.clear();
    // Every DELETE answers the row it removed (a bare default would answer
    // [], the zero-row path).
    h.server.writeResponders['user_custom_foods'] = (req) {
      if (req.method != 'DELETE') return null;
      final id = (req.query['id'] ?? '').replaceFirst('eq.', '');
      return [
        {'id': id}
      ];
    };
  });

  tearDown(() async {
    SyncService.customItemRequestTimeoutForTests = null;
    SyncService.debugAfterCustomFoodSettleForTests = null;
    PendingCustomFoodDeletes.debugOnRemoveForTests = null;
    NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests = null;
    ErrorTelemetry.debugOnLogEventForTests = null;
    PendingCustomFoodDeletes.drained.clear();
    await h.tearDown();
  });

  // ── helpers ────────────────────────────────────────────────────────────

  Future<void> putFood(String key, String id, String name) =>
      HiveService.instance.customBox.put(key, _local(id, name));

  List<String> foodKeys() => HiveService.instance.customBox.keys
      .whereType<String>()
      .where((k) => k.startsWith('custom_food_'))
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
      .writesTo('user_custom_foods')
      .where((r) => r.method == 'DELETE')
      .toList();

  List<StubRequest> upserts() => h.server
      .writesTo('user_custom_foods')
      .where((r) => r.method == 'POST')
      .toList();

  Future<void> pass() => SyncService.instance.syncCustomItemsNow();

  Future<void> pump([int ms = 120]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  /// Queue entry as the writer would, WITHOUT touching the keys.
  Future<void> queue(String id, {int at = 1000, String name = 'X'}) =>
      PendingCustomFoodDeletes.add(id: id, name: name, deletedAtMs: at);

  group('the drain', () {
    test('sends DELETE id AND user_id with select=id; the drained id is in '
        'the set BEFORE the entry leaves the queue; the entry is removed '
        '(M: user_id term removed, select removed, drained add after remove)',
        () async {
      await putFood('custom_food_1', _idA, 'Dal');
      final del = await quiet(() => NutritionWriteService.instance
          .deleteCustomFood(_idA));
      expect(del.success, isTrue);
      var drainedWhenEntryLeft = false;
      PendingCustomFoodDeletes.debugOnRemoveForTests =
          (id) => drainedWhenEntryLeft = PendingCustomFoodDeletes.drained.contains(id);

      await pass();

      final d = deletes();
      expect(d, hasLength(1));
      expect(d.single.query['id'], 'eq.$_idA');
      expect(d.single.query['user_id'], 'eq.$kTestUserId');
      expect(d.single.query['select'], 'id');
      expect(PendingCustomFoodDeletes.read(), isEmpty);
      expect(PendingCustomFoodDeletes.drained, {_idA});
      expect(drainedWhenEntryLeft, isTrue,
          reason: 'a restore must never see an empty queue and an empty set');
    });

    test('a DELETE that matches no row is a success and logs the LOW event '
        '(M: select removed)', () async {
      h.server.writeResponders.remove('user_custom_foods');
      final events = <String>[];
      ErrorTelemetry.debugOnLogEventForTests =
          (op, {String? message}) => events.add(op);
      await queue(_idA);
      await pass();
      expect(deletes(), hasLength(1));
      expect(PendingCustomFoodDeletes.read(), isEmpty);
      expect(events, contains('custom_food_delete_no_row'));
    });

    test('an entry whose id is not a uuid is dropped, never sent '
        '(M: a non-uuid entry kept)', () async {
      await queue('17000000');
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomFoodDeletes.read(), isEmpty);
    });

    test('a failing DELETE keeps its entry, the push loop still runs and ONE '
        'failure is reported for two failing entries (M: the drain skips the '
        'push loop, a report per entry)', () async {
      h.server.writeFailers['user_custom_foods'] =
          (req) => req.method == 'DELETE' ? {'code': 'XX000', 'message': 'boom'} : null;
      await putFood('custom_food_7', _idC, 'Still here');
      await queue(_idA);
      await queue(_idB);
      await pass();
      await pump(300);

      expect(PendingCustomFoodDeletes.read().map((e) => e['id']).toSet(),
          {_idA, _idB});
      expect(deletes(), hasLength(2),
          reason: 'a failing entry must not stop the next one (M: the failure '
              'propagates out of the loop)');
      expect(PendingCustomFoodDeletes.drained, isEmpty);
      expect(upserts().expand((r) => r.rows).map((r) => r['id']), [_idC],
          reason: 'the push loop ran after the failed drain');
      final reports = h.server.requests
          .where((r) =>
              r.functionName == 'log-client-error' &&
              jsonEncode(r.body).contains('delete_custom_food'))
          .length;
      expect(reports, 1,
          reason: 'exactly one report for two failing entries (a bound that '
              'allows 0 would pass with the report path broken)');
    });

    test('a DELETE that never answers times out, keeps the entry and frees '
        'the slot (M: no timeout on the DELETE)', () async {
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 300);
      h.server.hold('user_custom_foods', method: 'DELETE');
      await queue(_idA);
      final watch = Stopwatch()..start();
      await pass().timeout(const Duration(seconds: 8));
      expect(watch.elapsedMilliseconds, lessThan(2500),
          reason: 'the SDK aborts the attempt at the bound (M: no SDK-level '
              'timeout, only the 5 s backstop)');
      expect(PendingCustomFoodDeletes.isQueuedId(_idA), isTrue);
      expect(PendingCustomFoodDeletes.drained, isEmpty);
      // The slot is free: a further pass is not stuck behind the dead one.
      await pass().timeout(const Duration(seconds: 8));
    });

    test('the switch SET: no drain, the entry stays (M: the drain ignores '
        'the switch)', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await queue(_idA);
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomFoodDeletes.isQueuedId(_idA), isTrue);
    });

    test('a crash remainder (entry, keys still there) is healed by the next '
        'pass: the keys go and the DELETE is sent; both key shapes', () async {
      await putFood('custom_food_1', _idA, 'Dal');
      await putFood('custom_food_$_idA', _idA, 'Dal');
      await queue(_idA, at: 5000);
      await pass();
      expect(foodKeys(), isEmpty);
      expect(deletes(), hasLength(1));
      expect(PendingCustomFoodDeletes.read(), isEmpty);
    });

    test('a crash remainder with NO stored id (the key suffix is the shown id) '
        'is settled as a remainder: removed, one DELETE (M: the settle reads '
        'the stored id only)', () async {
      final row = _local(_idA, 'Dal')..remove('id');
      await HiveService.instance.customBox.put('custom_food_$_idA', row);
      await queue(_idA, at: 5000);
      await pass();
      expect(foodKeys(), isEmpty);
      expect(deletes(), hasLength(1));
      expect(PendingCustomFoodDeletes.read(), isEmpty);
    });

    test('the WRITER parked between its queue step and its key removal: the '
        'drain sends NOTHING and touches no key; after the release the delete '
        'completes and one DELETE goes out (M: settle without the lock)',
        () async {
      await putFood('custom_food_1', _idA, 'Dal');
      final gate = Completer<void>();
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      // NOT through quiet(): that holds the live user at null until the
      // delete returns, so the pass would return before it reached the settle
      // and the test would pass for the wrong reason.
      final del = NutritionWriteService.instance.deleteCustomFood(_idA);
      await parked.future;
      final run = pass();
      await pump();
      expect(deletes(), isEmpty);
      expect(foodKeys(), ['custom_food_1']);
      gate.complete();
      expect((await del).success, isTrue);
      await run;
      await pass();
      expect(deletes(), hasLength(1));
      expect(foodKeys(), isEmpty);
      expect(PendingCustomFoodDeletes.read(), isEmpty);
    });
  });

  group('a hung writer', () {
    test('the settle is bounded: a writer that never lets go of its lock '
        'costs the pass one timeout, not the slot (M: the settle timeout '
        'removed)', () async {
      SyncService.customItemRequestTimeoutForTests =
          const Duration(milliseconds: 300);
      await putFood('custom_food_1', _idA, 'Dal');
      final gate = Completer<void>();
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      // NOT through quiet(): that holds the live user at null until the
      // delete returns, so the pass would return before it reached the settle
      // and the test would pass for the wrong reason.
      final del = NutritionWriteService.instance.deleteCustomFood(_idA);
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
      await putFood('custom_food_1', _idA, 'Dal');
      final gate = Completer<void>();
      final parked = Completer<void>();
      NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests =
          () async {
        parked.complete();
        await gate.future;
      };
      final del = NutritionWriteService.instance.deleteCustomFood(_idA);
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
      // The only path that reaches the loop top with the owner changed: a
      // failed send continues the loop and the sink guard sits on the
      // success path only.
      h.server.writeFailers['user_custom_foods'] = (req) {
        if (req.method != 'DELETE') return null;
        HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
        return {'code': 'XX000', 'message': 'boom'};
      };
      await queue(_idA);
      await queue(_idB);
      var settles = 0;
      SyncService.debugAfterCustomFoodSettleForTests = () async => settles++;
      await pass();
      expect(settles, 1,
          reason: 'entry two\'s settle must not run for a departed account');
      expect(PendingCustomFoodDeletes.isQueuedId(_idB), isTrue);
    });

    test('an account change inside the settle seam ends the pass before the '
        'send (the pre-send owner check)', () async {
      await queue(_idA);
      SyncService.debugAfterCustomFoodSettleForTests = () async {
        HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      };
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomFoodDeletes.isQueuedId(_idA), isTrue);
    });
  });

  test('_onUserChanged resets the slot and the drained set BEFORE the '
      'statements that may throw (source order pin; M: the two lines moved '
      'below them)', () {
    final src = File('lib/core/services/sync_service.dart').readAsStringSync();
    final body = src.substring(src.indexOf('void _onUserChanged() {'));
    final drained = body.indexOf('PendingCustomFoodDeletes.resetForUser();');
    final slot = body.indexOf('_customItemsSlot.reset();');
    final tracker = body.indexOf('ExlogPushState.replaceTracker();');
    final inFlight = body.indexOf('CoachInteractionRepository.clearInFlight();');
    expect(drained, greaterThan(-1));
    expect(slot, greaterThan(-1));
    expect(drained, lessThan(tracker));
    expect(slot, lessThan(tracker));
    expect(slot, lessThan(inFlight));
  });

  group('the checks around the send', () {
    test('an account change between the settle and the send sends nothing and '
        'RETURNS (M: no owner check before the send)', () async {
      await queue(_idA);
      await queue(_idB);
      SyncService.debugAfterCustomFoodSettleForTests = () async {
        HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      };
      await pass();
      expect(deletes(), isEmpty,
          reason: 'a RETURN: the second entry is not sent either');
      expect(PendingCustomFoodDeletes.read(), hasLength(2));
    });

    test('the id-less arm: a key that shows the id by its SUFFIX blocks the '
        'send too (M: the drain\'s any-key check reads only the stored id)',
        () async {
      await queue(_idA, at: 1000);
      SyncService.debugAfterCustomFoodSettleForTests = () async {
        final row = _local(_idA, 'Dal')..remove('id');
        await HiveService.instance.customBox.put('custom_food_$_idA', row);
      };
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomFoodDeletes.isQueuedId(_idA), isTrue);
    });

    test('an entry cancelled between the settle and the send is not sent '
        '(M: the pre-send isQueued check removed)', () async {
      await queue(_idA);
      SyncService.debugAfterCustomFoodSettleForTests =
          () => PendingCustomFoodDeletes.cancelFor(_idA);
      await pass();
      expect(deletes(), isEmpty);
    });

    test('a key that holds the id between the settle and the send blocks the '
        'send and keeps the entry (M: the pre-send any-key check removed)',
        () async {
      await queue(_idA, at: 1000);
      SyncService.debugAfterCustomFoodSettleForTests = () =>
          putFood('custom_food_${DateTime.now().millisecondsSinceEpoch + 99999}',
              _idA, 'Dal');
      await pass();
      expect(deletes(), isEmpty);
      expect(foodKeys(), hasLength(1));
    });

    test('a create waiting on the lock that lands between the settle and the '
        'send: no DELETE goes out (M: both pre-send checks removed)', () async {
      final id = customFoodV5Id('anon', 'Dal');
      await queue(id, at: 1000, name: 'Dal');
      SyncService.debugAfterCustomFoodSettleForTests = () async {
        HiveUserSession.debugCurrentUidResolverForTests = () => null;
        await NutritionWriteService.instance.upsertCustomFood(
            name: 'Dal',
            caloriesPer100g: 100,
            proteinPer100g: 5,
            carbsPer100g: 10,
            fatPer100g: 2);
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      };
      await pass();
      expect(deletes(), isEmpty);
      expect(PendingCustomFoodDeletes.read(), isEmpty);
      expect(foodKeys(), hasLength(1));
    });

    test('a re-create DURING the DELETE\'s await: the entry is gone, the id '
        'is NOT drained, and the stub saw the DELETE then the upsert '
        '(M: no sink guard after the await)', () async {
      final id = customFoodV5Id('anon', 'Dal');
      await putFood('custom_food_1', id, 'Dal');
      await quiet(() => NutritionWriteService.instance.deleteCustomFood(id));
      h.server.beforeWrite['user_custom_foods'] = (req) async {
        if (req.method != 'DELETE') return;
        h.server.beforeWrite.remove('user_custom_foods');
        await NutritionWriteService.instance.upsertCustomFood(
            name: 'Dal',
            caloriesPer100g: 100,
            proteinPer100g: 5,
            carbsPer100g: 10,
            fatPer100g: 2);
      };
      await pass();
      await pass(); // the pass the create fired runs behind this one
      expect(PendingCustomFoodDeletes.read(), isEmpty);
      expect(PendingCustomFoodDeletes.drained.contains(id), isFalse);
      final order = h.server
          .writesTo('user_custom_foods')
          .map((r) => r.method)
          .toList();
      expect(order.first, 'DELETE');
      expect(order, contains('POST'));
      expect(order.indexOf('POST'), greaterThan(order.indexOf('DELETE')));
    });

    test('an account change DURING the await drains nothing and keeps the '
        'entry (M: no owner sink guard after the await)', () async {
      await queue(_idA);
      h.server.beforeWrite['user_custom_foods'] = (req) async {
        if (req.method == 'DELETE') {
          HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
        }
      };
      await pass();
      expect(deletes(), hasLength(1));
      expect(PendingCustomFoodDeletes.drained, isEmpty);
      expect(PendingCustomFoodDeletes.isQueuedId(_idA), isTrue,
          reason: 'the new account must not mark or remove the old one\'s entry');
    });

    test('an entry cancelled DURING the await is not drained and not removed '
        'twice (M: the entry sink guard removed)', () async {
      await queue(_idA);
      h.server.beforeWrite['user_custom_foods'] = (req) async {
        if (req.method == 'DELETE') {
          await PendingCustomFoodDeletes.cancelFor(_idA);
        }
      };
      await pass();
      expect(PendingCustomFoodDeletes.drained, isEmpty);
    });

    test('a key that appears DURING the await keeps the entry and drains '
        'nothing (M: the any-key sink guard removed)', () async {
      await queue(_idA, at: 1000);
      h.server.beforeWrite['user_custom_foods'] = (req) async {
        if (req.method == 'DELETE') {
          await putFood('custom_food_${DateTime.now().millisecondsSinceEpoch + 99999}',
              _idA, 'Dal');
        }
      };
      await pass();
      expect(PendingCustomFoodDeletes.drained, isEmpty);
      expect(PendingCustomFoodDeletes.isQueuedId(_idA), isTrue);
    });
  });

  group('the single-flight slot', () {
    test('two overlapping passes serialise: one request on the wire while '
        'the first is held (M: no slot)', () async {
      await putFood('custom_food_1', _idA, 'Dal');
      final hold = h.server.hold('user_custom_foods');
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
      await putFood('custom_food_1', _idA, 'Dal');
      h.server.hold('user_custom_foods');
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
      await putFood('custom_food_1', _idA, 'Dal');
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
      await putFood('custom_food_1', _idA, 'Dal');
      final hold = h.server.hold('user_custom_foods');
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
      await putFood('custom_food_1', _idA, 'Dal');
      PendingCustomFoodDeletes.drained.add(_idB);
      final hold = h.server.hold('user_custom_foods');
      final first = pass();
      await hold.arrived;
      HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      SingletonLifecycleRegistry.notifyUserChanged();
      expect(PendingCustomFoodDeletes.drained, isEmpty);
      // A pass for the NEW account starts at once, not behind the old one.
      await pass().timeout(const Duration(seconds: 8));
      hold.release();
      await first.timeout(const Duration(seconds: 8));
    });
  });

  group('the restore', () {
    Future<void> restore(List<Map<String, dynamic>> rows) async {
      h.server.pagedTables['user_custom_foods'] = rows;
      h.server.pagedTables['user_custom_exercises'] = [];
      await SyncService.instance.restoreCustomItemsForSyncDomain();
    }

    test('a queued id is not written back (M: no queued-id skip)', () async {
      await queue(_idA);
      await restore([_cloud(_idA, 'Dal'), _cloud(_idB, 'Rice')]);
      expect(foodKeys(), ['custom_food_$_idB']);
    });

    test('a drained id is not written back (M: no drained-id skip)', () async {
      PendingCustomFoodDeletes.drained.add(_idA);
      await restore([_cloud(_idA, 'Dal'), _cloud(_idB, 'Rice')]);
      expect(foodKeys(), ['custom_food_$_idB']);
    });

    test('an id that became drained DURING the loop is skipped at its own '
        'put (M: the drained set read once before the loop)', () async {
      // The restore walks the rows highest id first (the paging order), so the
      // trigger row is the first one put and the target the last.
      const trigger = 'ffffffff-0000-0000-0000-000000000000';
      final sub = HiveService.instance.customBox
          .watch(key: 'custom_food_$trigger')
          .listen((_) => PendingCustomFoodDeletes.drained.add(_idA));
      try {
        await restore([
          _cloud(trigger, 'Trigger'),
          for (var i = 0; i < 3; i++)
            _cloud('cccccccc-0000-0000-0000-00000000000$i', 'Filler $i'),
          _cloud(_idA, 'Rice'),
        ]);
      } finally {
        await sub.cancel();
      }
      expect(foodKeys(), contains('custom_food_$trigger'));
      expect(foodKeys(), isNot(contains('custom_food_$_idA')));
    });

    test('with nothing queued the rows land as before', () async {
      await restore([_cloud(_idA, 'Dal'), _cloud(_idB, 'Rice')]);
      expect(foodKeys().toSet(), {'custom_food_$_idA', 'custom_food_$_idB'});
    });

    test('the switch SET: the restore does not skip a queued id', () async {
      await HiveService.instance.configBox.put(_switch, true);
      await queue(_idA);
      await restore([_cloud(_idA, 'Dal')]);
      expect(foodKeys(), ['custom_food_$_idA']);
    });

    test('a row restored after a delete queued mid-loop is healed by the next '
        'pass: the uuid key goes and the DELETE is sent', () async {
      await restore([_cloud(_idA, 'Dal')]);
      expect(foodKeys(), ['custom_food_$_idA']);
      await queue(_idA, at: 1000);
      await pass();
      expect(foodKeys(), isEmpty);
      expect(deletes(), hasLength(1));
    });
  });
}
