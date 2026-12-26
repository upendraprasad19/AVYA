@Timeout(Duration(minutes: 5))
library;

// OI-538 Landing 4e-i-b1 (plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b1", B1.2 / B1.6 and the round-9 folds): the cloud `is_pr` an
// exercise-log push sends is the app's ONE PR rule (`prFlagsOf`, then the
// reader-key twin OR), computed from one snapshot of the box at push time, and
// it converges under a concurrent restore or an overlapping pass through the
// `ExlogPushTracker` follow-up (no lock, no wait).
//
// Real SyncService against the local stub server. Row numbers are the plan's
// table (row 19 was dropped in round 9, L2). Passes are driven directly with
// `pushExerciseLogsForSyncDomain` (the exercise-log pass alone, so no other
// domain's writes interleave); restores with `restoreExerciseLogsForSyncDomain`.
//
// Timing note: the follow-up is fired inside a pass's or a restore's `finally`
// and needs at least one HTTP round trip to the stub before any write of its
// own is recorded. A test that reads `h.server` right after awaiting the pass
// runs in a microtask before any socket event, so it sees the pass's own
// writes only; `wait()` then drains the follow-ups.
//
// Diagnose docs/diagnoses/2026-12-03-exlog-push-pr-flag-one-rule-4e1b1a.md.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/pending_exlog_deletes.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_tracker.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _d0 = '2026-08-31';
const _d1 = '2026-09-01';
const _d2 = '2026-09-02';
const _d3 = '2026-09-03';
const _table = 'workout_log_exercises';

String _k(String day, String tag) => 'exlog_${day}_$tag';

/// A local exercise-log row: two equal sets of [w] kg x [reps].
Map<String, dynamic> _row(
  String name,
  String day,
  double w, {
  int reps = 5,
  bool? isPr,
  String type = 'weight_reps',
  Map<String, dynamic> extra = const {},
}) =>
    {
      'exercise_name': name,
      'date': day,
      'logging_type': type,
      'weight_kg': w,
      'reps_completed': reps * 2,
      'set_number': 2,
      'created_at': '${day}T10:00:00.000Z',
      if (isPr != null) 'is_pr': isPr,
      'sets': [
        {'weight_kg': w, 'reps': reps},
        {'weight_kg': w, 'reps': reps},
      ],
      ...extra,
    };

int _cloudIds = 0;
String _cid() =>
    '00000000-0000-4000-8000-${(++_cloudIds).toString().padLeft(12, '0')}';

/// A cloud summary row (one set of [w] kg x 5) and its per-set row.
({Map<String, dynamic> summary, Map<String, dynamic> set}) _cloud(
  String name,
  String day,
  double w, {
  required bool isPr,
  String? completedAt,
  Object? weightOverride,
}) {
  final at = completedAt ?? '${day}T10:00:00+00:00';
  return (
    summary: {
      'id': _cid(),
      'user_id': kTestUserId,
      'workout_log_id': SyncService.workoutLogIdForDate(day),
      'exercise_id': name,
      'exercise_name': name,
      'set_number': 1,
      'weight_kg': weightOverride ?? w,
      'reps': 5,
      'duration_seconds': 0,
      'logging_type': 'weight_reps',
      'is_pr': isPr,
      'completed_at': at,
      'created_at': at,
      'deleted_at': null,
    },
    set: {
      'id': _cid(),
      'user_id': kTestUserId,
      'workout_log_id': SyncService.workoutLogIdForDate(day),
      'exercise_id': name,
      'set_number': 1,
      'weight_kg': w,
      'reps': 5,
      'completed_at': at,
      'created_at': at,
    },
  );
}

/// Restores that wait at `debugRestoreEnteredHook` until released, one slot
/// per call in call order.
class _HeldRestores {
  final _entered = <Completer<void>>[];
  final _gates = <Completer<void>>[];
  int _calls = 0;

  void _ensure(int i) {
    while (_entered.length <= i) {
      _entered.add(Completer<void>());
      _gates.add(Completer<void>());
    }
  }

  void install() {
    ExlogPushState.debugRestoreEnteredHook = () async {
      final i = _calls++;
      _ensure(i);
      _entered[i].complete();
      await _gates[i].future;
    };
  }

  Future<void> entered(int i) {
    _ensure(i);
    return _entered[i].future.timeout(const Duration(seconds: 20));
  }

  void release(int i) {
    _ensure(i);
    if (!_gates[i].isCompleted) _gates[i].complete();
  }

  void releaseAll() {
    for (final g in _gates) {
      if (!g.isCompleted) g.complete();
    }
  }
}

void main() {
  final h = SyncHarness();
  late _HeldRestores held;

  setUp(() async {
    await h.setUp();
    h.server.pagedTables[_table] = [];
    h.server.pagedTables['workout_log_sets'] = [];
    h.server.clear();
    held = _HeldRestores();
  });
  tearDown(() async {
    held.releaseAll();
    ExlogPushState.debugBetweenRowsHook = null;
    ExlogPushState.debugRestoreEnteredHook = null;
    ExlogPushState.debugRulePauseHook = null;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await h.tearDown();
  });

  final box = () => HiveService.instance.workoutBox;
  Future<void> put(String key, Map<String, dynamic> row) => box().put(key, row);

  Future<void> push() => SyncService.instance
      .pushExerciseLogsForSyncDomain()
      .timeout(const Duration(minutes: 2));
  Future<void> restore() => SyncService.instance
      .restoreExerciseLogsForSyncDomain(since: '2020-01-01T00:00:00Z')
      .timeout(const Duration(minutes: 2));
  Future<void> wait([Duration t = const Duration(seconds: 10)]) =>
      ExlogPushState.debugAwaitExlogFollowUpsIfCreated(timeout: t);

  void seedCloud(
      List<({Map<String, dynamic> summary, Map<String, dynamic> set})> rows) {
    h.server.pagedTables[_table] = [for (final r in rows) r.summary];
    h.server.pagedTables['workout_log_sets'] = [for (final r in rows) r.set];
  }

  /// Summary upserts (POST) in arrival order.
  List<Map<String, dynamic>> upserts() => [
        for (final r in h.server.writesTo(_table))
          if (r.method == 'POST') ...r.rows,
      ];
  List<Map<String, dynamic>> upsertsOf(String name, String day) => [
        for (final r in upserts())
          if (r['exercise_id'] == name &&
              r['workout_log_id'] == SyncService.workoutLogIdForDate(day))
            r,
      ];
  bool isPostTo(StubRequest r, String name) =>
      r.rows.isNotEmpty && r.rows.first['exercise_id'] == name;
  Map<String, dynamic>? finalRow(String name, String day) =>
      h.server.finalUpsertRow(_table, {
        'workout_log_id': SyncService.workoutLogIdForDate(day),
        'exercise_id': name,
        'set_number': 2,
      });
  Map<String, dynamic> exlogIndex() => SyncSkipIndex.readIndex(
      box(), SyncSkipDomain.exlog.indexKey);

  test('stub self-test: two held writes released in reverse order are '
      'APPLIED in release order', () async {
    final client = h.server.client();
    final a = h.server.hold('t', where: (r) => r.rows.first['n'] == 1);
    final b = h.server.hold('t', where: (r) => r.rows.first['n'] == 2);
    // A builder sends only once awaited: `.then` starts it.
    final fa =
        client.from('t').upsert({'k': 1, 'n': 1}, onConflict: 'k').then((_) {});
    await a.arrived;
    final fb =
        client.from('t').upsert({'k': 1, 'n': 2}, onConflict: 'k').then((_) {});
    await b.arrived;
    b.release();
    await fb;
    a.release();
    await fa;
    expect([for (final x in h.server.applied) x.rows.first['n']], [2, 1]);
    expect(h.server.finalUpsertRow('t', {'k': 1})!['n'], 1);
  });

  // B-pass seat B F6: the apply log's own guards.
  test('stub self-test 2: the last row of a multi-row upsert wins; another '
      'conflict target and a representation upsert are logged as such',
      () async {
    final client = h.server.client();
    await client.from('t').upsert([
      {'k': 1, 'n': 1},
      {'k': 1, 'n': 2},
    ], onConflict: 'k');
    expect(h.server.finalUpsertRow('t', {'k': 1})!['n'], 2,
        reason: 'rows of one request apply in order: the last wins');
    await client.from('t').upsert({'k': 1, 'n': 3}, onConflict: 'other');
    expect(h.server.finalUpsertRow('t', {'k': 1})!['n'], 2,
        reason: 'a request on another conflict target is not this key');
    await client.from('t').upsert({'k': 1, 'n': 4}, onConflict: 'k').select();
    expect(h.server.finalUpsertRow('t', {'k': 1})!['n'], 4,
        reason: 'a return=representation upsert is applied too');
  });

  test('1: the pushed flag is the rule, not the stored flag', () async {
    // A first-ever bodyweight log stored false; a lower later log stored true.
    await put(_k(_d1, 'pu'), _row('Push Up', _d1, 0, reps: 10, isPr: false,
        type: 'bodyweight_reps'));
    await put(_k(_d2, 'pu'), _row('Push Up', _d2, 0, reps: 8, isPr: true,
        type: 'bodyweight_reps'));
    await push();
    await wait();
    expect(upsertsOf('Push Up', _d1).single['is_pr'], isTrue);
    expect(upsertsOf('Push Up', _d2).single['is_pr'], isFalse);
  });

  test('2: an unchanged pass sends nothing; a flag-only change re-sends one '
      'row with the same completed_at', () async {
    await put(_k(_d1, 'b'), _row('Bench', _d1, 60));
    await put(_k(_d2, 'b'), _row('Bench', _d2, 50));
    await push();
    await wait();
    final firstAt = upsertsOf('Bench', _d1).single['completed_at'];
    h.server.clear();
    await push();
    await wait();
    expect(upserts(), isEmpty);

    // An earlier, heavier log: d1 is no longer a PR (d2 stays false).
    await put(_k(_d0, 'b'), _row('Bench', _d0, 70));
    h.server.clear();
    await push();
    await wait();
    expect(upserts(), hasLength(2));
    expect(upsertsOf('Bench', _d0).single['is_pr'], isTrue);
    final d1 = upsertsOf('Bench', _d1).single;
    expect(d1['is_pr'], isFalse);
    expect(d1['completed_at'], firstAt);
  });

  test('3: a pass during a held restore pushes nothing; after the release one '
      'follow-up pushes the rule flags', () async {
    await put(_k(_d1, 'b'), _row('Bench', _d1, 60, isPr: false));
    seedCloud([_cloud('Squat', _d1, 100, isPr: true)]);
    held.install();
    final r = restore();
    await held.entered(0);
    final snapshots = ExlogPushState.debugSnapshotCount;
    await push();
    expect(upserts(), isEmpty);
    expect(ExlogPushState.debugSnapshotCount, snapshots,
        reason: 'the pass skipped before its snapshot');
    expect(ExlogPushState.tracker.dirty, isTrue);
    expect(ExlogPushState.debugFollowUpCount, 0);
    held.release(0);
    await r;
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(ExlogPushState.debugSnapshotCount, snapshots + 1);
    expect(upsertsOf('Bench', _d1).single['is_pr'], isTrue);
    expect(upsertsOf('Squat', _d1), isEmpty,
        reason: 'the restored row matches the rule and its fingerprint');
  });

  test('4: a restore that enters between two rows stops the pass; the '
      'follow-up pushes the rest', () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await put(_k(_d1, 'b'), _row('Row', _d1, 50));
    await put(_k(_d1, 'c'), _row('Squat', _d1, 80));
    held.install();
    Future<void>? r;
    ExlogPushState.debugBetweenRowsHook = () async {
      if (r != null) return;
      r = restore();
      await held.entered(0);
    };
    await push();
    expect(upserts(), hasLength(1), reason: 'the pass stopped after row 1');
    ExlogPushState.debugBetweenRowsHook = null;
    held.release(0);
    await r;
    await wait();
    for (final n in ['Bench', 'Row', 'Squat']) {
      expect(upsertsOf(n, _d1), hasLength(1), reason: n);
    }
    expect(ExlogPushState.debugFollowUpCount, 1);
  });

  test('4b: a restore that enters AND exits between two rows stops the pass; '
      'one follow-up after it pushes the rule flags', () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await put(_k(_d1, 'b'), _row('Row', _d1, 50));
    seedCloud([_cloud('Deadlift', _d1, 120, isPr: true)]);
    var ran = false;
    ExlogPushState.debugBetweenRowsHook = () async {
      if (ran) return;
      ran = true;
      await restore();
    };
    await push();
    expect(upserts(), hasLength(1), reason: 'the pass stopped after row 1');
    ExlogPushState.debugBetweenRowsHook = null;
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(upsertsOf('Row', _d1).single['is_pr'], isTrue);
    expect(upsertsOf('Bench', _d1), hasLength(1));
  });

  test('5: two live restores (one with zero rows): one follow-up, only after '
      'the second release', () async {
    seedCloud([_cloud('Squat', _d1, 100, isPr: false)]);
    held.install();
    final a = restore();
    await held.entered(0);
    seedCloud([]);
    final b = restore();
    await held.entered(1);
    held.release(0);
    await a;
    await wait(const Duration(milliseconds: 300));
    expect(ExlogPushState.debugFollowUpCount, 0,
        reason: 'nothing fires while a restore is live');
    held.release(1);
    await b;
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(upsertsOf('Squat', _d1).single['is_pr'], isTrue,
        reason: 'the cloud flag differed from the rule');
  });

  test('6: a restore that only re-keys a stale-key row owes a follow-up',
      () async {
    // The cloud row's workout day is d1, but it was last written on d3; an
    // older build restored it under the d3 key.
    final at = '${_d3}T10:00:00+00:00';
    final c = _cloud('Bench', _d1, 60, isPr: true, completedAt: at);
    seedCloud([c]);
    final staleKey = WorkoutWriteService.exlogKey(DateTime.parse(at), 'Bench');
    await put(staleKey, {
      ..._row('Bench', _d3, 60),
      'workout_log_id': SyncService.workoutLogIdForDate(_d1),
    });
    await restore();
    await wait();
    final newKey = WorkoutWriteService.exlogKey(
        DateTime.utc(2026, 9, 1).subtract(const Duration(hours: 5, minutes: 30)),
        'Bench');
    expect(box().get(newKey), isNotNull, reason: 'the restore re-keyed it');
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(upsertsOf('Bench', _d1).single['is_pr'], isTrue);
  });

  group('7: a restored row', () {
    test('whose cloud flag equals the rule is not pushed back', () async {
      seedCloud([_cloud('Squat', _d1, 100, isPr: true)]);
      await restore();
      await wait();
      expect(ExlogPushState.debugFollowUpCount, 1);
      expect(upserts(), isEmpty);
    });
    test('whose cloud flag differs is re-pushed once, by the follow-up',
        () async {
      seedCloud([_cloud('Squat', _d1, 100, isPr: false)]);
      await restore();
      await wait();
      expect(upserts(), hasLength(1));
      expect(upsertsOf('Squat', _d1).single['is_pr'], isTrue);
      h.server.clear();
      await push();
      await wait();
      expect(upserts(), isEmpty, reason: 'once only');
    });
    test('7b: an older, heavier restored row turns a local PR false',
        () async {
      await put(_k(_d2, 'b'), _row('Bench', _d2, 80));
      await push();
      await wait();
      expect(upsertsOf('Bench', _d2).single['is_pr'], isTrue);
      h.server.clear();
      seedCloud([_cloud('Bench', _d1, 100, isPr: true)]);
      await restore();
      await wait();
      expect(upsertsOf('Bench', _d2).single['is_pr'], isFalse);
    });
  });

  // Rows 8 / 8b: R is Bench on d2. X (Bench d1, 100 kg) makes R false until an
  // edit lifts R to 120 kg. L (Row d3) is a later row.
  Future<void> seed8() async {
    await put(_k(_d1, 'b'), _row('Bench', _d1, 100));
    await put(_k(_d2, 'b'), _row('Bench', _d2, 80));
    await put(_k(_d3, 'r'), _row('Row', _d3, 50));
  }

  Future<({Future<void> a, Future<void> b, StubHold holdL})> interleave8() async {
    final holdR = h.server.hold(_table,
        where: (r) => isPostTo(r, 'Bench') &&
            r.rows.first['workout_log_id'] ==
                SyncService.workoutLogIdForDate(_d2));
    final a = push();
    await holdR.arrived;
    expect(holdR.matched, isTrue);
    expect((await holdR.arrived).rows.first['is_pr'], isFalse);
    await put(_k(_d2, 'b'), _row('Bench', _d2, 120,
        extra: {'updated_at_ms': DateTime.utc(2026, 9, 2, 12).millisecondsSinceEpoch}));
    final holdL = h.server.hold(_table, where: (r) => isPostTo(r, 'Row'));
    final b = push();
    await holdL.arrived;
    expect(ExlogPushState.tracker.contested, contains(_k(_d2, 'b')),
        reason: 'B pushed R while A was live');
    // A's R upsert lands (after B's), A pushes L and commits.
    holdR.release();
    return (a: a, b: b, holdL: holdL);
  }

  test('8: a stale pass that applies and commits FIRST: the follow-up '
      'force-pushes R; the final row has the new flag', () async {
    await seed8();
    final x = await interleave8();
    await x.a;
    expect(finalRow('Bench', _d2)!['is_pr'], isFalse,
        reason: "premise: A's old flag was applied after B's");
    // B commits LAST: the stored fingerprint is the live row's.
    final followUpR = h.server.hold(_table,
        where: (r) => isPostTo(r, 'Bench') &&
            r.rows.first['workout_log_id'] ==
                SyncService.workoutLogIdForDate(_d2));
    x.holdL.release();
    await x.b;
    final atFollowUp = await followUpR.arrived;
    final storedThen = exlogIndex()[_k(_d2, 'b')];
    followUpR.release();
    await wait();
    expect(atFollowUp.rows.first['is_pr'], isTrue);
    expect(storedThen, exlogIndex()[_k(_d2, 'b')],
        reason: 'the stored fingerprint already equalled the live row, so '
            'only the force-push re-sent R');
    expect(finalRow('Bench', _d2)!['is_pr'], isTrue);
    expect(finalRow('Bench', _d2)!['weight_kg'], 120);
  });

  test('8b: the stale pass commits LAST: R is re-pushed (by fingerprint '
      'and force-push)', () async {
    await seed8();
    final holdR = h.server.hold(_table,
        where: (r) => isPostTo(r, 'Bench') &&
            r.rows.first['workout_log_id'] ==
                SyncService.workoutLogIdForDate(_d2));
    final a = push();
    await holdR.arrived;
    await put(_k(_d2, 'b'), _row('Bench', _d2, 120,
        extra: {'updated_at_ms': DateTime.utc(2026, 9, 2, 12).millisecondsSinceEpoch}));
    await push(); // B runs whole and commits first.
    holdR.release();
    await a; // A commits last.
    await wait();
    expect(finalRow('Bench', _d2)!['is_pr'], isTrue);
    expect(finalRow('Bench', _d2)!['weight_kg'], 120);
  });

  test('9: an edit between two rows: the pass pushes its snapshot; an '
      'overlapping pass and the follow-up push the new state', () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 100));
    await put(_k(_d2, 'b'), _row('Bench', _d2, 80));
    var ran = false;
    ExlogPushState.debugBetweenRowsHook = () async {
      if (ran) return;
      ran = true;
      await put(_k(_d2, 'b'), _row('Bench', _d2, 120, extra: {
        'updated_at_ms': DateTime.utc(2026, 9, 2, 12).millisecondsSinceEpoch,
      }));
      await push(); // the edit's own pass, while the first is live
    };
    await push();
    ExlogPushState.debugBetweenRowsHook = null;
    await wait();
    final r = upsertsOf('Bench', _d2);
    expect([for (final x in r) x['weight_kg']], [120, 80, 120],
        reason: 'overlapping pass (new), first pass (its snapshot), follow-up');
    expect([for (final x in r) x['is_pr']], [true, false, true]);
    expect(finalRow('Bench', _d2)!['weight_kg'], 120);
  });

  test('10: a row deleted between rows is not pushed', () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await put(_k(_d1, 'b'), _row('Row', _d1, 50));
    var ran = false;
    ExlogPushState.debugBetweenRowsHook = () async {
      if (ran) return;
      ran = true;
      await box().delete(_k(_d1, 'b'));
    };
    await push();
    ExlogPushState.debugBetweenRowsHook = null;
    await wait();
    expect(upsertsOf('Row', _d1), isEmpty);
    expect(upsertsOf('Bench', _d1), hasLength(1));
  });

  test('11: passes on the old tracker owe the new user nothing', () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    final holdA = h.server.hold(_table, where: (r) => isPostTo(r, 'Bench'));
    final a = push();
    await holdA.arrived;
    final holdB = h.server.hold(_table, where: (r) => isPostTo(r, 'Bench'));
    final b = push();
    await holdB.arrived;
    expect(ExlogPushState.tracker.active, 2);
    ExlogPushState.replaceTracker(); // the user changed
    holdA.release();
    holdB.release();
    await a;
    await b;
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 0);
    expect(ExlogPushState.tracker.dirty, isFalse);
  });

  test('12: 4e-i-b3-ii-a: a stored disable_exlog_push_pr_rule is ignored: '
      'the rule is pushed and a restore enters the tracker', () async {
    await HiveService.instance.configBox.put('disable_exlog_push_pr_rule', true);
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60, isPr: false));
    await push();
    expect(upsertsOf('Bench', _d1).single['is_pr'], isTrue,
        reason: 'the rule (a first log), never the stored false');
    expect(ExlogPushState.debugSnapshotCount, 1);
    final followUps = ExlogPushState.debugFollowUpCount;
    seedCloud([_cloud('Squat', _d1, 100, isPr: false)]);
    await restore();
    await wait();
    expect(ExlogPushState.tracker.active, 0);
    expect(ExlogPushState.debugFollowUpCount, followUps + 1,
        reason: 'the restore wrote a row, entered the tracker and owed one '
            'follow-up');
  });

  test('12d: 4e-i-b3-ii-a (24-F2): a pass that skips for a live restore still '
      'commits: a deleted row\'s fingerprint is pruned, its forced keys handed '
      'back', () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await put(_k(_d2, 'b'), _row('Row', _d2, 50));
    await push();
    await wait();
    expect(exlogIndex().keys, containsAll([_k(_d1, 'a'), _k(_d2, 'b')]));
    await box().delete(_k(_d2, 'b'));
    seedCloud([_cloud('Squat', _d1, 100, isPr: false)]);
    held.install();
    final r = restore();
    await held.entered(0);
    h.server.clear();
    await push();
    expect(upserts(), isEmpty, reason: 'skipped for the live restore');
    expect(exlogIndex().containsKey(_k(_d2, 'b')), isFalse,
        reason: 'the skip path still reached the commit, which prunes it');
    expect(exlogIndex().containsKey(_k(_d1, 'a')), isTrue);
    held.release(0);
    await r;
    await wait();
  });

  /// A follow-up owed for a contested R: pass A is held on R, pass B pushes
  /// R whole, then A is released. R is the LAST key, so A meets no more
  /// between-rows hooks after it.
  Future<void> contestR({void Function()? beforeReleaseA}) async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await put(_k(_d2, 'z'), _row('Row', _d2, 50));
    final holdA = h.server.hold(_table, where: (r) => isPostTo(r, 'Row'));
    final a = push();
    await holdA.arrived;
    await push(); // B
    expect(ExlogPushState.tracker.contested, contains(_k(_d2, 'z')));
    beforeReleaseA?.call();
    holdA.release();
    await a;
  }

  // B-pass seat B F2: a follow-up whose session await ends after a user
  // change must not push the old user's force-push keys.
  test('11b: a follow-up that resumes after a user change pushes nothing; '
      'the old tracker keeps R', () async {
    final gate = Completer<void>();
    var armed = false;
    ExlogPushState.debugFollowUpStartHook = () async {
      if (armed) await gate.future;
    };
    await contestR(beforeReleaseA: () => armed = true);
    // The follow-up is now waiting in its start hook (before its session).
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (ExlogPushState.debugFollowUpCount < 1 &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(ExlogPushState.debugFollowUpCount, 1);
    final oldT = ExlogPushState.tracker;
    ExlogPushState.replaceTracker();
    h.server.clear();
    gate.complete();
    await wait();
    expect(upsertsOf('Row', _d2), isEmpty,
        reason: "the old user's key is not pushed under the new tracker");
    expect(oldT.contested, contains(_k(_d2, 'z')),
        reason: 'R is handed back to the tracker it was claimed from');
    expect(ExlogPushState.tracker.contested, isEmpty);
  });

  // B-pass seat B F3: the fire-time guards leave the debt in place.
  // 4e-i-b3-ii-a: the kill-switch iteration (12c) went with the switch.
  for (final guard in ['simulation pause']) {
    test('12b: a restore that exits under the $guard fires nothing; the debt '
        'stays', () async {
      seedCloud([_cloud('Squat', _d1, 100, isPr: false)]);
      held.install();
      final r = restore();
      await held.entered(0);
      SyncService.pausedForSimulation = true;
      try {
        held.release(0);
        await r;
        await wait();
        expect(ExlogPushState.debugFollowUpCount, 0);
        expect(ExlogPushState.tracker.dirty, isTrue,
            reason: 'the restore wrote a row: the debt is kept, not claimed');
        expect(upserts(), isEmpty);
      } finally {
        SyncService.pausedForSimulation = false;
      }
    });
  }

  test('13: a follow-up skipped by a restore hands R back; the next '
      'follow-up still force-pushes it', () async {
    late StubHold holdP;
    await contestR(beforeReleaseA: () {
      // The follow-up's drain PATCH (A and B drained before this).
      unawaited(PendingExlogDeletes.add(
          workoutLogId: SyncService.workoutLogIdForDate(_d0),
          exerciseId: 'Gone',
          setNumber: 1));
      holdP = h.server.hold(_table, method: 'PATCH');
    });
    await holdP.arrived;
    expect(ExlogPushState.debugFollowUpCount, 1);
    held.install();
    final r = restore();
    await held.entered(0);
    holdP.release(); // the follow-up meets the restore and skips
    await Future<void>.delayed(const Duration(milliseconds: 300));
    h.server.clear();
    held.release(0);
    await r;
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 2);
    expect(upsertsOf('Row', _d2), hasLength(1),
        reason: 'force-pushed (its fingerprint is already current)');
  });

  // B-pass seat B F1: a follow-up that STOPS between rows (a restore entered)
  // did not finish its loop: it hands its force-push keys back.
  test('13b: a follow-up stopped between rows by a restore hands R back; the '
      'next follow-up force-pushes it', () async {
    var armed = false;
    var fired = false;
    ExlogPushState.debugBetweenRowsHook = () async {
      if (!armed || fired) return;
      fired = true; // the follow-up, after its first row (Bench)
      seedCloud([]);
      held.install();
      unawaited(restore());
      await held.entered(0);
    };
    await contestR(beforeReleaseA: () => armed = true);
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (ExlogPushState.followUps.isNotEmpty &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(fired, isTrue);
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(ExlogPushState.tracker.contested, contains(_k(_d2, 'z')),
        reason: 'the stopped follow-up handed R back');
    h.server.clear();
    held.release(0);
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 2);
    expect(upsertsOf('Row', _d2), hasLength(1),
        reason: 'force-pushed (its fingerprint is already current)');
  });

  group('14: a follow-up that throws before its loop ends', () {
    test('does not re-fire itself; the next ordinary exit claims R',
        () async {
      var throwing = false;
      ExlogPushState.debugBetweenRowsHook = () async {
        if (throwing) throw StateError('test: follow-up dies');
      };
      await contestR(beforeReleaseA: () => throwing = true);
      await wait();
      expect(ExlogPushState.debugFollowUpCount, 1);
      expect(ExlogPushState.tracker.contested, contains(_k(_d2, 'z')),
          reason: "the follow-up's finally handed R back");
      throwing = false;
      h.server.clear();
      await push(); // skips R by fingerprint, then claims {R}
      await wait();
      expect(ExlogPushState.debugFollowUpCount, 2);
      expect(upsertsOf('Row', _d2), hasLength(1));
    });

    test('14b: still throwing: one ordinary pass gives exactly one follow-up '
        'attempt', () async {
      var throwing = false;
      ExlogPushState.debugBetweenRowsHook = () async {
        if (throwing) throw StateError('test: always dies');
      };
      await contestR(beforeReleaseA: () => throwing = true);
      await wait();
      expect(ExlogPushState.debugFollowUpCount, 1);
      try {
        await push();
      } catch (_) {}
      await wait(const Duration(seconds: 2));
      expect(ExlogPushState.debugFollowUpCount, 2);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(ExlogPushState.debugFollowUpCount, 2, reason: 'no loop');
    });
  });

  // B-pass seat A F1: a follow-up that throws BEFORE its pass started (the
  // claim had already cleared the debt) hands the keys and the debt back.
  test('14c: a follow-up that throws before its pass hands R back',
      () async {
    var throwing = false;
    ExlogPushState.debugFollowUpStartHook = () async {
      if (throwing) throw StateError('test: session open fails');
    };
    await contestR(beforeReleaseA: () => throwing = true);
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(ExlogPushState.tracker.contested, contains(_k(_d2, 'z')),
        reason: 'the claim cleared R; the catch must hand it back');
    expect(ExlogPushState.tracker.dirty, isTrue,
        reason: 'and the debt the follow-up was fired for');
    throwing = false;
    h.server.clear();
    await push(); // skips R by fingerprint, then claims {R}
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 2);
    expect(upsertsOf('Row', _d2), hasLength(1),
        reason: 'force-pushed by the second follow-up');
  });

  test('15: a user change during the drain: the pass exits the OLD tracker',
      () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await PendingExlogDeletes.add(
        workoutLogId: SyncService.workoutLogIdForDate(_d0),
        exerciseId: 'Gone',
        setNumber: 1);
    final holdP = h.server.hold(_table, method: 'PATCH');
    final p = push();
    await holdP.arrived;
    final oldT = ExlogPushState.tracker;
    SingletonLifecycleRegistry.notifyUserChanged();
    final newT = ExlogPushState.tracker;
    expect(identical(oldT, newT), isFalse);
    expect(oldT.active, 1, reason: 'the pass entered before the drain');
    expect(newT.active, 0);
    holdP.release();
    try {
      await p;
    } catch (_) {}
    expect(oldT.active, 0);
    expect(newT.active, 0);
  });

  test('16: a non-String date among good rows: the good rows push', () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await put(_k(_d1, 'm'), {..._row('Row', _d1, 50), 'date': 20260901});
    await put(_k(_d2, 'a'), _row('Squat', _d2, 80));
    await push();
    await wait();
    expect(upsertsOf('Bench', _d1).single['is_pr'], isTrue);
    expect(upsertsOf('Squat', _d2).single['is_pr'], isTrue);
  });

  test('17: termination: a pass overlapping a held restore, both released',
      () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    seedCloud([_cloud('Squat', _d1, 100, isPr: true)]);
    final holdA = h.server.hold(_table, where: (r) => isPostTo(r, 'Bench'));
    final a = push();
    await holdA.arrived;
    held.install();
    final r = restore();
    await held.entered(0);
    holdA.release();
    // A finishes (and notes Bench as pushed) while the restore is still
    // held: releasing both at once raced A's note against the restore's exit
    // and left Bench uncontested in some runs.
    await a;
    held.release(0);
    await r;
    final sw = Stopwatch()..start();
    await wait(const Duration(seconds: 2));
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
    expect(ExlogPushState.followUps, isEmpty);
    expect(ExlogPushState.debugFollowUpCount, 1);
    // Bench was pushed while the restore was live, so it is contested and
    // the follow-up force-pushes it once more; nothing else is re-sent.
    expect(upsertsOf('Bench', _d1), hasLength(2));
    expect(upsertsOf('Squat', _d1), isEmpty);
  });

  test('18: a row skipped by its fingerprint during an overlap is not '
      'contested', () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await push();
    await wait();
    await put(_k(_d2, 'n'), _row('Row', _d2, 50));
    final holdA = h.server.hold(_table, where: (r) => isPostTo(r, 'Row'));
    final a = push();
    await holdA.arrived;
    await push(); // B: skips Bench, pushes Row
    expect(ExlogPushState.tracker.contested, {_k(_d2, 'n')});
    holdA.release();
    await a;
  });

  group('20: twins on one workout day', () {
    Future<void> twins(String legacyTag) async {
      final canonical = WorkoutWriteService.exlogKey(
          DateTime.utc(2026, 9, 1).subtract(const Duration(hours: 5, minutes: 30)),
          'Bench Press');
      await put(canonical, _row('Bench Press', _d1, 80));
      await put(_k(_d1, legacyTag), _row('Bench Press', _d1, 100));
      await push();
      await wait();
      final r = upsertsOf('Bench Press', _d1);
      expect(r, hasLength(2));
      expect([for (final x in r) x['is_pr']], [true, true]);
      expect(finalRow('Bench Press', _d1)!['is_pr'], isTrue);
    }

    test('one exact name, the legacy key walked first', () => twins('00000000l'));
    test('one exact name, the legacy key walked last', () => twins('zzzzzzzzl'));
    test('20b: case twins are two natural keys, both pushed true', () async {
      await put(_k(_d1, 'a'), _row('Bench Press', _d1, 100));
      await put(_k(_d1, 'b'), _row('bench press', _d1, 80));
      await push();
      await wait();
      expect(upsertsOf('Bench Press', _d1).single['is_pr'], isTrue);
      expect(upsertsOf('bench press', _d1).single['is_pr'], isTrue);
    });
  });

  // B-pass seat A F2: a restore whose every cloud row lost to a local row
  // wrote nothing, so it owes no follow-up.
  test('7c: a restore where every local row wins owes no follow-up',
      () async {
    seedCloud([_cloud('Squat', _d1, 100, isPr: true)]);
    await restore(); // a put: one follow-up
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 1);
    h.server.clear();
    await restore(); // the row is now local: it wins, nothing is written
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 1,
        reason: 'no box write, no follow-up');
    expect(ExlogPushState.tracker.dirty, isFalse);
    expect(upserts(), isEmpty);
  });

  test('21: no session when the follow-up resolves the user: the debt stays',
      () async {
    seedCloud([_cloud('Squat', _d1, 100, isPr: false)]);
    held.install();
    final r = restore();
    await held.entered(0);
    HiveUserSession.debugCurrentUidResolverForTests = () => null;
    held.release(0);
    await r;
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(ExlogPushState.tracker.dirty, isTrue);
    expect(upserts(), isEmpty);
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await push();
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 2);
    expect(upsertsOf('Squat', _d1).single['is_pr'], isTrue);
  });

  // B-pass seat B F4: the null-session branch hands the contested keys back.
  test('21b: no session when the follow-up resolves the user: R is handed '
      'back and the next follow-up force-pushes it', () async {
    await contestR(beforeReleaseA: () {
      HiveUserSession.debugCurrentUidResolverForTests = () => null;
    });
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(ExlogPushState.tracker.contested, contains(_k(_d2, 'z')));
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    h.server.clear();
    await push();
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 2);
    expect(upsertsOf('Row', _d2), hasLength(1));
  });

  test('22: a throw inside the restore loop still exits and fires', () async {
    // One good row is written first (it owes the follow-up), then the bad
    // row throws (seat A F2: a restore that wrote nothing owes nothing). The
    // restore walks the newer day first, so the good row is on d2.
    seedCloud([
      _cloud('Squat', _d2, 100, isPr: true),
      _cloud('Bench', _d0, 60, isPr: true, weightOverride: 'bad'),
    ]);
    await restore();
    await wait();
    expect(ExlogPushState.tracker.active, 0);
    expect(ExlogPushState.debugFollowUpCount, 1);
    expect(box().get(WorkoutWriteService.exlogKey(
            DateTime.utc(2026, 9, 2).subtract(
                const Duration(hours: 5, minutes: 30)),
            'Squat')),
        isNotNull,
        reason: 'the good row was written before the throw');
  });

  test('22b: a restore that throws before any write owes no follow-up',
      () async {
    seedCloud([_cloud('Squat', _d1, 100, isPr: true, weightOverride: 'bad')]);
    await restore();
    expect(ExlogPushState.tracker.active, 0);
    await wait();
    expect(ExlogPushState.debugFollowUpCount, 0);
    expect(ExlogPushState.tracker.dirty, isFalse);
  });

  // Round 10 cost fold, seat M F3: the window between the snapshot and the
  // first row (the rule pauses between name groups). Two names = one pause.
  group('23: the rule pause', () {
    Future<void> seed23() async {
      await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
      await put(_k(_d1, 'b'), _row('Row', _d1, 50));
    }

    test('a restore that enters and exits in the pause stops the pass before '
        'any push; the follow-up pushes', () async {
      await seed23();
      seedCloud([_cloud('Squat', _d1, 100, isPr: true)]);
      var ran = false;
      ExlogPushState.debugRulePauseHook = () async {
        if (ran) return;
        ran = true;
        await restore();
      };
      await push();
      expect(upserts(), isEmpty, reason: 'restoreSeq moved: stop at row 0');
      ExlogPushState.debugRulePauseHook = null;
      await wait();
      expect(ExlogPushState.debugFollowUpCount, 1);
      expect(upsertsOf('Bench', _d1).single['is_pr'], isTrue);
      expect(upsertsOf('Row', _d1).single['is_pr'], isTrue);
    });

    test('one name: the pause after the snapshot copy is a window too',
        () async {
      await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
      seedCloud([_cloud('Squat', _d1, 100, isPr: true)]);
      var calls = 0;
      ExlogPushState.debugRulePauseHook = () async {
        calls++;
        if (calls == 1) await restore();
      };
      await push();
      expect(calls, 1, reason: 'one group: only the post-snapshot pause');
      expect(upserts(), isEmpty);
      ExlogPushState.debugRulePauseHook = null;
      await wait();
      expect(upsertsOf('Bench', _d1).single['is_pr'], isTrue);
    });

    test('an edit (and its own pass) in the pause: the cloud ends with the '
        'edited content and flag', () async {
      await put(_k(_d0, 'a'), _row('Bench', _d0, 100));
      await put(_k(_d1, 'a'), _row('Bench', _d1, 80));
      await put(_k(_d1, 'b'), _row('Row', _d1, 50));
      var ran = false;
      ExlogPushState.debugRulePauseHook = () async {
        if (ran) return;
        ran = true;
        await put(_k(_d1, 'a'), _row('Bench', _d1, 120, extra: {
          'updated_at_ms': DateTime.utc(2026, 9, 1, 12).millisecondsSinceEpoch,
        }));
        await push(); // the edit's own pass, overlapping
      };
      await push();
      ExlogPushState.debugRulePauseHook = null;
      await wait();
      expect(finalRow('Bench', _d1)!['weight_kg'], 120);
      expect(finalRow('Bench', _d1)!['is_pr'], isTrue);
    });

    test('a row deleted in the pause is not pushed', () async {
      await seed23();
      ExlogPushState.debugRulePauseHook = () async {
        await box().delete(_k(_d1, 'b'));
      };
      await push();
      ExlogPushState.debugRulePauseHook = null;
      await wait();
      expect(upsertsOf('Row', _d1), isEmpty);
      expect(upsertsOf('Bench', _d1), hasLength(1));
    });

    test('a user change in the pause (boxes closed): the pass stops cleanly',
        () async {
      await seed23();
      ExlogPushState.debugRulePauseHook = () async {
        HiveUserSession.debugCurrentUidResolverForTests = () => 'another-user';
        await HiveUserSession.closeAll();
      };
      await push(); // must not throw on the closed box
      expect(upserts(), isEmpty);
      expect(ExlogPushState.tracker.active, 0);
    });
  });

  Future<void> seedOneName(int n) async {
    for (var k = 0; k < n; k++) {
      final day = DateTime.utc(2025, 1, 1).add(Duration(days: k));
      final d = '${day.year}-${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}';
      await put(_k(d, 'b'), _row('Bench', d, 50.0 + k));
    }
  }

  // B-pass seat B F6 (Z2): the rule's pauses between name groups go through
  // the same seam as the pause after the copy, so a test can land work there.
  test('23f: the pause hook runs after the copy and between name groups',
      () async {
    await put(_k(_d1, 'a'), _row('Bench', _d1, 60));
    await put(_k(_d1, 'b'), _row('Row', _d1, 50));
    await put(_k(_d1, 'c'), _row('Squat', _d1, 100));
    var calls = 0;
    ExlogPushState.debugRulePauseHook = () async => calls++;
    await push();
    await wait();
    expect(calls, 3, reason: 'one after the copy, two between three names');
  });

  test('24: a long unchanged history: the row loop yields to the event loop '
      'exactly every kExlogPushYieldEvery (25) rows', () async {
    expect(kExlogPushYieldEvery, 25);
    // One name (no rule pause between groups), every row fingerprinted.
    await seedOneName(80);
    await push();
    await wait();
    h.server.clear();
    var t1 = false, t2 = false;
    final seen = <int, (bool, bool)>{};
    var row = 0;
    ExlogPushState.debugBetweenRowsHook = () async {
      row++; // the hook runs before the yield check of loop index `row`
      if (row == 1) Timer.run(() => t1 = true);
      if (row == 26) Timer.run(() => t2 = true);
      seen[row] = (t1, t2);
    };
    await push();
    ExlogPushState.debugBetweenRowsHook = null;
    expect(upserts(), isEmpty, reason: 'every row skipped by fingerprint');
    expect(seen[25]!.$1, isFalse, reason: 'no yield before index 25');
    expect(seen[26]!.$1, isTrue, reason: 'the yield at index 25');
    expect(seen[50]!.$2, isFalse, reason: 'no yield between 26 and 50');
    expect(seen[51]!.$2, isTrue, reason: 'the yield at index 50');
  });

  test('24b: a user change during the row-loop yield stops the pass cleanly',
      () async {
    await seedOneName(40);
    await push();
    await wait();
    h.server.clear();
    var row = 0;
    ExlogPushState.debugBetweenRowsHook = () async {
      row++;
      if (row == 25) {
        HiveUserSession.debugCurrentUidResolverForTests = () => 'another-user';
        await HiveUserSession.closeAll();
      }
    };
    await push(); // must not throw on the closed box
    expect(upserts(), isEmpty);
    expect(ExlogPushState.tracker.active, 0);
  });

  test('24c: the loop yields every kExlogPushYieldEvery rows (presence; the '
      'OFF loop it once guarded against went in 4e-i-b3-ii-a)', () {
    final src = File('lib/core/services/sync/sync_workout.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'//.*'), '');
    expect(
        RegExp(r'if \(i > 0 && i % kExlogPushYieldEvery == 0\)')
            .allMatches(src)
            .length,
        1,
        reason: 'presence only: the behaviour is pinned by the yield tests');
  });
}
