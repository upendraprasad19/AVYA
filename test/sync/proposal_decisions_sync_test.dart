@Timeout(Duration(minutes: 3))
library;

// AS3b-1: the cloud copy of the decision log through the REAL SyncService
// against the stub server (plan docs/plans/athlete-state-as3b1-decision-log.md,
// D4). The stub is not a database: [cloud] models the insert-ignore and the
// receipt time; the table itself is proven by
// test/sql/user_proposal_decisions_local.sh.
//
// Run: TZ=Asia/Kolkata flutter test test/sync/proposal_decisions_sync_test.dart
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _table = 'user_proposal_decisions';
const _other = '7a1b2c3d-1111-2222-3333-444444444444';
const _n1 = ProposalCode.n1;
const _n2 = ProposalCode.n2;
const _t1 = ProposalCode.t1;

void main() {
  final h = SyncHarness();
  late List<Map<String, dynamic>> cloud;
  late List<String> events;
  late int minute;

  setUp(() async {
    await h.setUp();
    ProposalDecisionStore.resetForTests();
    cloud = h.server.pagedTables[_table] = [];
    minute = 0;
    // INSERT ... ON CONFLICT (user_id, id) DO NOTHING, stamped on receipt. An
    // answer the test fails is not applied.
    h.server.beforeWrite[_table] = (r) async {
      if (h.server.failWritesTo.contains(_table)) return;
      if (h.server.writeFailers[_table]?.call(r) != null) return;
      for (final row in r.rows) {
        if (cloud.any((c) => c['id'] == row['id'] && c['user_id'] == row['user_id'])) {
          continue;
        }
        final at = '2026-12-22T08:${(minute++).toString().padLeft(2, '0')}:00+00:00';
        cloud.add({...row, 'created_at': at, 'updated_at': at, 'deleted_at': null});
      }
    };
    events = [];
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {message}) => events.add('$op|$message');
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    SyncService.pausedForSimulation = false;
    expect(h.server.pagedErrors, isEmpty);
    h.server
      ..failWritesTo.clear()
      ..writeFailers.clear()
      ..readReplies.clear()
      ..pagedTables.clear()
      ..beforeWrite.clear()
      ..clear();
    await h.tearDown();
  });

  Future<Map<String, dynamic>> tap(ProposalCode c, ProposalDecisionKind k,
      {ProposalVariant? v, Map<String, dynamic> payload = const {}}) async {
    final e = ProposalDecisionStore.add(c, 'k', k, variant: v, payload: payload);
    expect(await ProposalDecisionStore.append(e, expectedOwner: kTestUserId),
        isTrue);
    return e;
  }

  Future<void> pass() => SyncService.instance.syncProposalDecisions(kTestUserId);
  List<Map<String, dynamic>> sent() =>
      [for (final w in h.server.writesTo(_table)) ...w.rows];
  Iterable<StubRequest> touching() =>
      h.server.requests.where((r) => r.table == _table);
  Iterable<StubRequest> reads() => touching().where((r) => r.method == 'GET');
  List<Object?> failures() => [
        for (final r in h.server.requests)
          if (r.functionName == 'log-client-error') (r.body! as Map)['op_type'],
      ];
  List<(ProposalCode, ProposalDecisionKind)> log() =>
      [for (final d in ProposalDecisionStore.ordered()) (d.code, d.kind)];
  Object? raw() => HiveService.instance.userBox.get(kProposalDecisionsKey);

  test('owed events go once, one row each, in order, with the table\'s own '
      'columns and no server time; the read confirms them', () async {
    final a = await tap(_n1, ProposalDecisionKind.accepted,
        v: ProposalVariant.gentle, payload: {'value': -4, 'before': 0});
    await tap(_n2, ProposalDecisionKind.stop);
    await pass();
    final writes = h.server.writesTo(_table);
    expect(writes, hasLength(2));
    for (final w in writes) {
      expect(w.query['on_conflict'], 'user_id,id');
      expect(w.headers['prefer'], contains('resolution=ignore-duplicates'));
      expect(w.query.containsKey('select'), isFalse);
    }
    expect(sent().first, {
      'user_id': kTestUserId,
      'id': a['id'],
      'code': 'n1',
      'proposal_key': 'k',
      'kind': 'accepted',
      'variant': 'gentle',
      'ist_day': a['ist_day'],
      'seq': 1,
      'accept_id': null,
      'payload': {'value': -4, 'before': 0},
    });
    expect(sent().map((r) => r['seq']), [1, 2]);
    expectWritesMatchLiveSchema(h.server);
    expect(ProposalDecisionStore.owed(), isEmpty);
    expect(ProposalDecisionStore.pulled, isTrue);
    h.server.clear();
    await pass();
    expect(sent(), isEmpty);
  });

  test('sent but the answer was lost: sent again, still one row', () async {
    await tap(_n1, ProposalDecisionKind.stop);
    await pass();
    // The device never learned of it.
    final m = Map<String, dynamic>.from(raw()! as Map);
    m['events'] = [
      for (final e in m['events'] as List) Map.of(e as Map)..remove('server_at'),
    ];
    await HiveService.instance.userBox.put(kProposalDecisionsKey, m);
    await pass();
    expect(sent(), hasLength(2));
    expect(cloud, hasLength(1));
    expect(ProposalDecisionStore.owed(), isEmpty);
  });

  test('device A to the cloud to an empty device B: the same order and the '
      'same open cards', () async {
    await tap(_n1, ProposalDecisionKind.stop);
    await tap(_n2, ProposalDecisionKind.stop);
    await tap(_n1, ProposalDecisionKind.resume);
    await pass();
    final onA = log();
    await HiveService.instance.userBox.clear();
    ProposalDecisionStore.resetForTests();
    expect(log(), isEmpty);
    await pass();
    expect(log(), onA);
    expect(
        openProposals(
          candidates: [
            for (final c in [_n1, _n2])
              Proposal(code: c, key: 'k', reason: 'r', fullChange: 'f'),
          ],
          decisions: ProposalDecisionStore.ordered(),
          todayKey: '2026-12-23',
        ).map((p) => p.code),
        [_n1]);
    expect(sent(), hasLength(3), reason: 'B owes nothing');
  });

  test('a refused event does not stop its neighbour; the fifth refusal drops '
      'it; a refusal reports no outage', () async {
    final bad = await tap(_n1, ProposalDecisionKind.stop);
    await tap(_n2, ProposalDecisionKind.stop);
    h.server.writeFailers[_table] = (r) => r.rows.first['id'] == bad['id']
        ? {'code': '23514', 'message': 'check'}
        : null;
    await pass();
    expect(cloud.map((r) => r['code']), ['n2']);
    expect(ProposalDecisionStore.owed().map((e) => e['code']), ['n1']);
    for (var i = 0; i < 3; i++) {
      await pass();
    }
    expect(ProposalDecisionStore.owed(), hasLength(1));
    await pass();
    expect(ProposalDecisionStore.owed(), isEmpty);
    expect(log(), [(_n2, ProposalDecisionKind.stop)]);
    expect(events.where((e) => e.startsWith('proposal_decision_dropped')),
        hasLength(1));
    expect(failures(), isNot(contains('sync_proposal_decisions')));
  });

  test('a missing table never drops an event, however often', () async {
    await tap(_n1, ProposalDecisionKind.stop);
    h.server.writeFailers[_table] =
        (_) => {'code': 'PGRST205', 'message': 'no table'};
    for (var i = 0; i < 6; i++) {
      await pass();
    }
    expect(ProposalDecisionStore.owed(), hasLength(1));
  });

  test('an outage stops the sending, not the read; all stays owed and is '
      'reported once; the next pass sends it', () async {
    await tap(_n1, ProposalDecisionKind.stop);
    await tap(_n2, ProposalDecisionKind.stop);
    cloud.add({
      ...ProposalDecisionStore.rowOf(
          ProposalDecisionStore.add(_t1, 'k', ProposalDecisionKind.stop),
          kTestUserId),
      'created_at': '2026-12-22T07:00:00+00:00',
      'updated_at': '2026-12-22T07:00:00+00:00',
      'deleted_at': null,
    });
    ProposalDecisionStore.resetForTests(); // that one was another device's
    h.server.failWritesTo.add(_table);
    await pass();
    expect(h.server.writesTo(_table), hasLength(1));
    expect(ProposalDecisionStore.owed(), hasLength(2));
    expect(ProposalDecisionStore.pulled, isTrue);
    expect(log().first, (_t1, ProposalDecisionKind.stop));
    expect(failures().where((f) => f == 'sync_proposal_decisions'), hasLength(1));
    h.server.failWritesTo.clear();
    await pass();
    expect(ProposalDecisionStore.owed(), isEmpty);
    expect(cloud, hasLength(3));
  });

  test('a failed read: not pulled, nothing lost, never throws', () async {
    await tap(_n1, ProposalDecisionKind.stop);
    h.server.readReplies[_table] =
        const StubReadReply(500, {'message': 'x', 'code': 'XX000'});
    await pass();
    expect(ProposalDecisionStore.pulled, isFalse);
    expect(ProposalDecisionStore.owed(), hasLength(1));
    expect(failures(), contains('sync_proposal_decisions'));
  });

  group('an account switch', () {
    Future<void> toOther() async {
      await HiveUserSession.openForUser(_other);
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
    }

    test('during a send: the pass ends, no read, nothing in the other box',
        () async {
      await tap(_n1, ProposalDecisionKind.stop);
      await tap(_n2, ProposalDecisionKind.stop);
      final hold = h.server.hold(_table);
      final run = pass();
      await hold.arrived;
      await toOther();
      hold.release();
      await run;
      expect(h.server.writesTo(_table), hasLength(1));
      expect(reads(), isEmpty);
      expect(raw(), isNull);
    });
    test('during a refused send: no refusal is counted, the pass ends',
        () async {
      await tap(_n1, ProposalDecisionKind.stop);
      h.server.writeFailers[_table] = (_) => {'code': '23514', 'message': 'c'};
      final hold = h.server.hold(_table);
      final run = pass();
      await hold.arrived;
      await toOther();
      hold.release();
      await run;
      expect(reads(), isEmpty);
      await HiveUserSession.openForUser(kTestUserId);
      expect(ProposalDecisionStore.owed().single.containsKey('tries'), isFalse);
    });
    test('during a send that fails for another reason: no read, no report',
        () async {
      await tap(_n1, ProposalDecisionKind.stop);
      h.server.failWritesTo.add(_table);
      final hold = h.server.hold(_table);
      final run = pass();
      await hold.arrived;
      // The uid alone: the box is still the old user's.
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
      hold.release();
      await run;
      expect(reads(), isEmpty);
      expect(failures(), isEmpty);
    });
    test('during the read: nothing is merged; there and back: nothing either',
        () async {
      cloud.add({
        ...ProposalDecisionStore.rowOf(
            ProposalDecisionStore.add(_n1, 'k', ProposalDecisionKind.stop),
            kTestUserId),
        'created_at': '2026-12-22T07:00:00+00:00',
        'updated_at': '2026-12-22T07:00:00+00:00',
        'deleted_at': null,
      });
      ProposalDecisionStore.resetForTests();
      final hold = h.server.hold(_table, method: 'GET');
      final run = pass();
      await hold.arrived;
      await toOther();
      await HiveUserSession.openForUser(kTestUserId);
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      hold.release();
      await run;
      expect(raw(), isNull);
      await pass();
      expect(log(), hasLength(1), reason: 'the control');
    });
    test('before the pass: nothing at all', () async {
      await tap(_n1, ProposalDecisionKind.stop);
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
      await pass();
      expect(touching(), isEmpty);
    });
  });

  test('one pass at a time; a tap during a pass is sent by the next one',
      () async {
    await tap(_n1, ProposalDecisionKind.stop);
    final hold = h.server.hold(_table);
    final run = pass();
    await hold.arrived;
    await tap(_n2, ProposalDecisionKind.stop);
    final second = pass();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(h.server.writesTo(_table), hasLength(1), reason: 'it waits');
    hold.release();
    await Future.wait([run, second]);
    expect(cloud.map((r) => r['code']), ['n1', 'n2']);
    expect(ProposalDecisionStore.owed(), isEmpty);
    expect(sent(), hasLength(2), reason: 'none twice');
  });

  group('a pass past its limit', () {
    setUp(() => ProposalsSync.flightLimit = const Duration(milliseconds: 150));
    tearDown(() => ProposalsSync.flightLimit = const Duration(seconds: 60));

    test('a hung send: the call returns, the next pass works, and the old one '
        'does nothing more when its answer comes', () async {
      await tap(_n1, ProposalDecisionKind.stop);
      await tap(_n2, ProposalDecisionKind.stop);
      final hold = h.server.hold(_table);
      await pass(); // returns although the answer never came
      expect(h.server.writesTo(_table), hasLength(1));
      expect(reads(), isEmpty);
      hold.release();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(h.server.writesTo(_table), hasLength(1), reason: 'n2 not sent');
      expect(reads(), isEmpty);
      ProposalsSync.flightLimit = const Duration(seconds: 60);
      await pass();
      expect(cloud.map((r) => r['code']), ['n1', 'n2']);
      expect(ProposalDecisionStore.owed(), isEmpty);
    });

    test('a hung send that ends in a refusal is not counted', () async {
      await tap(_n1, ProposalDecisionKind.stop);
      h.server.writeFailers[_table] = (_) => {'code': '23514', 'message': 'c'};
      final hold = h.server.hold(_table);
      await pass();
      hold.release();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(ProposalDecisionStore.owed().single.containsKey('tries'), isFalse);
      ProposalsSync.flightLimit = const Duration(seconds: 60);
      await pass();
      expect(ProposalDecisionStore.owed().single['tries'], 1,
          reason: 'the control');
    });
  });

  group('the sign-in restore', () {
    setUp(() {
      for (final t in [
        'user_progress', 'user_profile', 'user_custom_exercises', //
        'user_custom_foods', 'workout_templates', 'user_preferences',
      ]) {
        h.server.getResponders[t] = (_) => [];
      }
    });
    Future<bool> restore() async {
      final r = await SyncService.instance.restoreFromCloudForUser();
      await pass(); // joins the pass the restore started, if any
      return r.succeeded;
    }

    test('succeeded: the decisions are read', () async {
      expect(await restore(), isTrue);
      // The restore's own pass and the joined one.
      expect(reads(), hasLength(2));
      expect(ProposalDecisionStore.pulled, isTrue);
    });
    test('cancelled: no pass', () async {
      final run = SyncService.instance.restoreFromCloudForUser();
      SyncService.instance.cancelInflightRestore();
      final r = await run;
      expect(r.cancelled, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(touching(), isEmpty);
    });
  });

  test('a cloud row with an unreadable server time is not taken over',
      () async {
    cloud.add({
      ...ProposalDecisionStore.rowOf(
          ProposalDecisionStore.add(_n1, 'k', ProposalDecisionKind.stop),
          kTestUserId),
      'created_at': 'soon',
      'updated_at': 'soon',
      'deleted_at': null,
    });
    ProposalDecisionStore.resetForTests();
    await pass();
    expect(ProposalDecisionStore.pulled, isTrue);
    expect(ProposalDecisionStore.owed(), isEmpty);
    expect(log(), isEmpty);
  });

  group('the launch leg', () {
    Future<void> launch() =>
        SyncService.instance.syncProposalDecisionsAtLaunch(kTestUserId);
    test('never read: reads once; then nothing at an ordinary launch',
        () async {
      await launch();
      expect(reads(), hasLength(1));
      h.server.clear();
      await launch();
      expect(touching(), isEmpty);
    });
    test('something owed: sends it', () async {
      await launch();
      await tap(_n1, ProposalDecisionKind.stop);
      await launch();
      expect(cloud, hasLength(1));
    });
  });

  group('the first read, for a plan built right after a restore', () {
    Future<void> first() =>
        SyncService.instance.firstReadOfProposalDecisions(kTestUserId);
    test('not read yet: waits for it; read before: no request', () async {
      await first();
      expect(ProposalDecisionStore.pulled, isTrue);
      expect(reads(), hasLength(1));
      h.server.clear();
      await tap(_n1, ProposalDecisionKind.stop);
      await first();
      expect(touching(), isEmpty, reason: 'an answer owed can go later');
    });
    test('the restore\'s own read is on its way: waits for that one, asks for '
        'no second', () async {
      final restore = pass();
      expect(ProposalDecisionStore.pulled, isFalse);
      await first();
      expect(ProposalDecisionStore.pulled, isTrue);
      await restore;
      expect(reads(), hasLength(1));
    });
    test('another user\'s read is on its way: this user\'s is asked for',
        () async {
      final theirs = SyncService.instance.syncProposalDecisions('user-2');
      await first();
      await theirs;
      expect(ProposalDecisionStore.pulled, isTrue);
    });
    test('no answer from the cloud: it goes on after the limit', () async {
      final limit = ProposalsSync.firstReadLimit;
      final hangs = Completer<void>();
      ProposalsSync.firstReadLimit = const Duration(milliseconds: 50);
      ProposalsSync.debugFirstRead = (_) => hangs.future;
      addTearDown(() {
        ProposalsSync.firstReadLimit = limit;
        ProposalsSync.debugFirstRead = null;
        hangs.complete();
      });
      await first().timeout(const Duration(seconds: 5));
      expect(ProposalDecisionStore.pulled, isFalse);
    });
  });

  group('the simulation: no request and no write', () {
    Future<void> everyLeg() async {
      await pass();
      await SyncService.instance.syncProposalDecisionsAtLaunch(kTestUserId);
      await SyncService.instance.weeklyFullSync();
    }

    Future<void> expectSilent() async {
      final before = raw().toString();
      await everyLeg();
      expect(touching(), isEmpty);
      expect(raw().toString(), before);
    }

    test('the simulation', () async {
      await tap(_n1, ProposalDecisionKind.stop);
      SyncService.pausedForSimulation = true;
      await expectSilent();
      SyncService.pausedForSimulation = false;
      await SyncService.instance.weeklyFullSync();
      expect(cloud, hasLength(1), reason: 'the control: the sweep sends it');
    });
  });
}
