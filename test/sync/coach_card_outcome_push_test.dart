// BEHAVIORAL TEST, OI-663 (diagnose 6c3d9e; plan
// docs/plan-reviews/oi663-coach-card-outcome.md, section 4 items 4 and 5):
// the outbox, the push and the restore link, one piece at a time. The real
// Supabase client is pointed at a local stub server (SyncHarness), so every
// rpc below is a real PostgREST call.
//
// P  push (`pushCoachCardOutcomes`): an answer (true or false) removes the
//    entry; a refusal by the server counts a try and drops at 5; a dropped
//    connection keeps the entry untouched; an entry recorded WHILE a call is
//    in flight survives; one failure event per IST day; never the retry
//    controller; from sign-out the box is never written; an owner change
//    mid-call touches nothing.
// O  outbox rules: cap, age, same id replaces, a non-UUID id, an unknown
//    outcome and another owner are refused, the push fires only on a write.
// R  restore link (`coachRestoredCardLink`, through the real restore): every
//    `tool_calls` shape; a keyed and an unkeyed row get the link; an existing
//    local row is not touched.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/coach_card_outcome_outbox.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_retry_controller.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _rpc = 'set_coach_card_outcome';
const _other = 'eeeeeeee-0000-4000-8000-00000000000e';

String _id(int n) =>
    '${n.toRadixString(16).padLeft(8, '0')}-2222-4222-8222-222222222222';

void main() {
  final h = SyncHarness();
  final events = <String>[];

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..failWritesTo.clear();
    h.server.rpcResponders.clear();
    SyncRetryController.instance.reset();
    await HiveService.instance.syncBox.delete('sync_sweep_owed');
    CoachCardOutcomeOutbox.resetForTests();
    // No push from `record` unless a test asks for it.
    CoachCardOutcomeOutbox.debugPushOverride = (_) async {};
    events.clear();
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) {
      events.add('$op|${message ?? ''}');
    };
  });

  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    CoachCardOutcomeOutbox.resetForTests();
    SyncRetryController.instance.reset();
    await h.tearDown();
  });

  Iterable<StubRequest> rpcCalls() =>
      h.server.requests.where((r) => r.rpcName == _rpc);
  Object? raw() =>
      HiveService.instance.coachBox.get(CoachCardOutcomeOutbox.storeKey);
  List<Map<String, dynamic>> stored() {
    final r = raw();
    if (r == null) return const [];
    return [
      for (final e in (jsonDecode(r as String) as Map)['entries'] as List)
        Map<String, dynamic>.from(e as Map),
    ];
  }

  List<String> pendingIds() =>
      [for (final p in CoachCardOutcomeOutbox.pending()) p.id];
  Future<bool> record(int n, [String outcome = 'applied']) =>
      CoachCardOutcomeOutbox.record(_id(n), outcome,
          expectedOwner: kTestUserId);
  Future<void> push({bool fromSignOut = false}) => SyncService.instance
      .pushCoachCardOutcomes(kTestUserId, fromSignOut: fromSignOut);
  bool sweepOwed() =>
      HiveService.instance.syncBox.get('sync_sweep_owed') == true;

  group('P: push', () {
    test('true and false both remove the entry; oldest is sent first',
        () async {
      h.server.rpcResponders[_rpc] = (r) =>
          StubRpcReply(200, (r.body! as Map)['p_intent_id'] == _id(1));
      await record(1);
      await record(2, 'dismissed');
      await push();
      expect([for (final r in rpcCalls()) r.body], [
        {'p_intent_id': _id(1), 'p_outcome': 'applied'},
        {'p_intent_id': _id(2), 'p_outcome': 'dismissed'},
      ]);
      expect(pendingIds(), isEmpty);
      expect(events, isEmpty);
    });

    test('a refusal by the server counts a try, drops at 5, reports once a '
        'day, and never arms the retry controller', () async {
      h.server.rpcResponders[_rpc] = (_) => const StubRpcReply(404, {
            'code': 'PGRST202',
            'message': 'Could not find the function',
          });
      await record(1);
      for (var pass = 1; pass <= 4; pass++) {
        await push();
        expect(stored().single['tries'], pass, reason: 'pass $pass');
      }
      expect(events, ['coach_card_outcome_push_failed|PostgrestException PGRST202']);
      await push();
      expect(stored(), isEmpty, reason: 'dropped at the fifth refusal');
      expect(rpcCalls(), hasLength(5));
      expect(events, hasLength(1), reason: 'one event per IST day');
      expect(sweepOwed(), isFalse);

      // The next IST day may report again.
      final now = DateTime.now();
      CoachCardOutcomeOutbox.now = () => now.add(const Duration(days: 1));
      await record(2);
      await push();
      expect(events, hasLength(2));
    });

    test('an outage-shaped answer (503, PGRST002, 429, 401, an HTML gateway '
        'page) keeps the entry for ever: no try counted, no event', () async {
      final replies = <StubRpcReply>[
        const StubRpcReply(503, {'code': 'PGRST002', 'message': 'schema cache'}),
        const StubRpcReply(503, '<html>Service Unavailable</html>'),
        const StubRpcReply(429, {'message': 'Too Many Requests'}),
        const StubRpcReply(401, {'code': 'PGRST301', 'message': 'JWT expired'}),
        const StubRpcReply(521, 'Web server is down'),
        const StubRpcReply(500, {'code': 'XX000', 'message': 'internal'}),
        const StubRpcReply(503, {'code': 'PGRST002', 'message': 'schema cache'}),
      ];
      await record(1);
      await record(2);
      for (final reply in replies) {
        h.server.rpcResponders[_rpc] = (_) => reply;
        await push();
        expect(pendingIds(), [_id(1), _id(2)], reason: '${reply.status}');
        expect(stored().every((e) => !e.containsKey('tries')), isTrue,
            reason: '${reply.status} is not a refusal');
      }
      expect(events, isEmpty);
      expect(sweepOwed(), isFalse);
      expect(
          rpcCalls().map((r) => (r.body! as Map)['p_intent_id']).toSet(),
          {_id(1)},
          reason: 'each pass ends at the first outage-shaped answer');
    });

    test('isCardOutcomeRefusal: refusals count, outages do not', () {
      for (final c in ['PGRST202', 'PGRST203', 'PGRST204', 'PGRST100',
          '42883', '42501', 'P0001', '22P02', '23505', '400', '404', '422']) {
        expect(isCardOutcomeRefusal(c), isTrue, reason: c);
      }
      for (final c in <String?>[null, '', 'PGRST000', 'PGRST001', 'PGRST002',
          'PGRST003', 'PGRST301', 'PGRST302', '401', '403', '408', '429',
          '500', '502', '503', '504', '520', '521', 'XX000', '57014',
          '08006', '53300', '40001']) {
        expect(isCardOutcomeRefusal(c), isFalse, reason: '$c');
      }
    });

    test('single flight: a pass owed for the next account is not lost to a '
        'late call for the previous one', () async {
      final ran = <String>[];
      final gate = Completer<void>();
      Future<void> run(String u) async {
        ran.add(u);
        if (ran.length == 1) await gate.future;
      }

      final first = CoachCardOutcomeOutbox.singleFlight('A', run);
      unawaited(CoachCardOutcomeOutbox.singleFlight('B', run));
      unawaited(CoachCardOutcomeOutbox.singleFlight('A', run));
      gate.complete();
      await first;
      expect(ran.first, 'A');
      expect(ran.skip(1).toSet(), {'A', 'B'},
          reason: 'both owed passes run after the first');
      expect(ran, hasLength(3));
    });

    test('a dropped connection keeps the entry with its count and ends the '
        'pass', () async {
      h.server.rpcResponders[_rpc] =
          (_) => const StubRpcReply(200, null, dropConnection: true);
      await record(1);
      await record(2);
      await push();
      expect(pendingIds(), [_id(1), _id(2)]);
      expect(stored().every((e) => !e.containsKey('tries')), isTrue);
      expect(events, isEmpty);
      expect(sweepOwed(), isFalse);
      expect(rpcCalls().map((r) => (r.body! as Map)['p_intent_id']).toSet(),
          {_id(1)},
          reason: 'the pass ends at the first call that got no answer');
    });

    test('an entry recorded WHILE a call is in flight survives the removal, '
        'and is sent by the pass the single flight owes', () async {
      final release = Completer<void>();
      final arrived = Completer<void>();
      h.server.rpcResponders[_rpc] = (r) async {
        if ((r.body! as Map)['p_intent_id'] == _id(1)) {
          if (!arrived.isCompleted) arrived.complete();
          await release.future;
        }
        return const StubRpcReply(200, true);
      };
      await record(1);
      final first = push();
      await arrived.future;
      // The tap's own push, while the first call is still in flight.
      CoachCardOutcomeOutbox.debugPushOverride = null;
      await record(2, 'dismissed');
      expect(pendingIds(), [_id(1), _id(2)]);
      release.complete();
      await first;
      expect(pendingIds(), isEmpty);
      expect([for (final r in rpcCalls()) (r.body! as Map)['p_intent_id']],
          [_id(1), _id(2)],
          reason: 'each entry is sent exactly once');
    });

    test('from sign-out the box is never written: not on success, not on a '
        'refusal', () async {
      await record(1);
      final before = raw();
      h.server.rpcResponders[_rpc] = (_) => const StubRpcReply(200, true);
      await push(fromSignOut: true);
      expect(rpcCalls(), hasLength(1));
      expect(raw(), before, reason: 'a success removes nothing');

      h.server.rpcResponders[_rpc] =
          (_) => const StubRpcReply(400, {'code': 'P0001', 'message': 'no'});
      await push(fromSignOut: true);
      expect(rpcCalls(), hasLength(2));
      expect(raw(), before, reason: 'a refusal counts nothing, stamps nothing');
      expect(events, ['coach_card_outcome_push_failed|fromSignOut=true: PostgrestException P0001']);
    });

    test('a sign-out push that lands after the NEXT account signed in '
        'touches nothing of theirs', () async {
      final release = Completer<void>();
      final arrived = Completer<void>();
      h.server.rpcResponders[_rpc] = (_) async {
        if (!arrived.isCompleted) arrived.complete();
        await release.future;
        return const StubRpcReply(200, true);
      };
      await record(1);
      await record(2);
      final late = push(fromSignOut: true);
      await arrived.future;

      // The departing user's box is wiped and the next account signs in.
      await HiveService.instance.coachBox.clear();
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
      const theirs = '{"v":1,"entries":[{"id":"x","outcome":"applied",'
          '"at":"2026-12-08T00:00:00.000Z"}]}';
      await HiveService.instance.coachBox
          .put(CoachCardOutcomeOutbox.storeKey, theirs);

      release.complete();
      await late;
      expect(raw(), theirs);
      expect(rpcCalls(), hasLength(1),
          reason: 'the pass stops at the owner check before the second send');
    });

    test('an owner change during a normal push removes nothing', () async {
      final release = Completer<void>();
      final arrived = Completer<void>();
      h.server.rpcResponders[_rpc] = (_) async {
        if (!arrived.isCompleted) arrived.complete();
        await release.future;
        return const StubRpcReply(200, true);
      };
      await record(1);
      final before = raw();
      final run = push();
      await arrived.future;
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
      release.complete();
      await run;
      expect(raw(), before);
    });

    test('nothing pending, or the kill switch: no request', () async {
      await push();
      expect(rpcCalls(), isEmpty);
      await record(1);
      await HiveService.instance.configBox
          .put(kDisableCardOutcomeSyncKey, true);
      addTearDown(() =>
          HiveService.instance.configBox.delete(kDisableCardOutcomeSyncKey));
      await push();
      await push(fromSignOut: true);
      expect(rpcCalls(), isEmpty);
      expect(await record(2), isFalse);
      expect(pendingIds(), [_id(1)]);
    });

    test('the sync pass of coach interactions is a retry leg', () async {
      h.server.rpcResponders[_rpc] = (_) => const StubRpcReply(200, true);
      await record(1);
      await SyncService.instance.pushCoachInteractionsForSyncDomain();
      expect(rpcCalls(), hasLength(1));
      expect(pendingIds(), isEmpty);
    });

    test('the sign-out teardown pushes BEFORE the wipe, bounded, from '
        'sign-out', () {
      final src = File('lib/features/auth/providers/auth_provider.dart')
          .readAsStringSync();
      final start = src.indexOf('Future<void> _teardown(TeardownGate gate)');
      final end = src.indexOf('\n  /// OI-51', start);
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final body = src.substring(start, end);
      final at = body.indexOf('pushCoachCardOutcomes(');
      expect(at, greaterThan(0));
      expect(at, lessThan(body.indexOf('clearAllData(')));
      final call = body.substring(at, body.indexOf(';', at));
      expect(call, contains('fromSignOut: true'));
      expect(call, contains('.timeout(const Duration(seconds: 2))'));
    });
  });

  group('O: outbox rules', () {
    test('same id replaces; newest first in the box, oldest first to send',
        () async {
      await record(1);
      await record(2);
      await record(1, 'dismissed');
      expect([for (final e in stored()) '${e['id']}=${e['outcome']}'],
          ['${_id(1)}=dismissed', '${_id(2)}=applied']);
      expect(pendingIds(), [_id(2), _id(1)]);
    });

    test('refused: a device-made id, an unknown outcome, "unrecorded", '
        'another owner, no session', () async {
      var pushes = 0;
      CoachCardOutcomeOutbox.debugPushOverride = (_) async => pushes++;
      Future<bool> rec(String id, String outcome, String? owner) =>
          CoachCardOutcomeOutbox.record(id, outcome, expectedOwner: owner);
      expect(await rec('sheet_log_1765000000000_0', 'applied', kTestUserId),
          isFalse);
      expect(await rec('sheet_swap_1765000000000', 'applied', kTestUserId),
          isFalse);
      expect(await rec('ABCDEF00-2222-4222-8222-222222222222', 'applied', kTestUserId), isFalse);
      expect(await rec(_id(1), 'failed', kTestUserId), isFalse);
      expect(await rec(_id(1), CoachCardOutcome.unrecorded, kTestUserId),
          isFalse);
      expect(await rec(_id(1), 'applied', _other), isFalse);
      expect(await rec(_id(1), 'applied', null), isFalse);
      expect(raw(), isNull);
      expect(pushes, 0, reason: 'no write, no push');

      expect(await rec(_id(1), 'applied', kTestUserId), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(pushes, 1);
    });

    test('at most 50 entries, none older than 7 days', () async {
      final t0 = DateTime.utc(2026, 12, 1, 6);
      CoachCardOutcomeOutbox.now = () => t0;
      await record(1000);
      CoachCardOutcomeOutbox.now = () => t0.add(const Duration(days: 6));
      for (var i = 0; i < 55; i++) {
        await record(i);
      }
      expect(stored(), hasLength(CoachCardOutcomeOutbox.maxEntries));
      expect(stored().first['id'], _id(54));
      CoachCardOutcomeOutbox.now =
          () => t0.add(const Duration(days: 7, minutes: 1));
      expect(pendingIds(), isNot(contains(_id(1000))));
      CoachCardOutcomeOutbox.now =
          () => t0.add(const Duration(days: 13, minutes: 1));
      expect(pendingIds(), isEmpty, reason: 'every entry is past 7 days');
      await record(2000);
      expect(stored(), hasLength(1), reason: 'a write prunes the stale ones');
    });

    test('an unreadable stored value is an empty outbox, then overwritten',
        () async {
      await HiveService.instance.coachBox
          .put(CoachCardOutcomeOutbox.storeKey, 'not json');
      expect(pendingIds(), isEmpty);
      await record(1);
      expect(pendingIds(), [_id(1)]);
    });
  });

  group('R: restore link', () {
    Map<String, dynamic> queued(int n, {Object? outcome, Object? status}) => {
          'name': 'logSet',
          'status': status ?? 'queued',
          'args': {},
          'intent_id': _id(n),
          'intent_type': 'log_set',
          'outcome': ?outcome,
        };

    test('every tool_calls shape', () {
      expect(coachRestoredCardLink(null), isEmpty);
      expect(coachRestoredCardLink('queued'), isEmpty);
      expect(coachRestoredCardLink({'intent_id': _id(1), 'status': 'queued'}),
          isEmpty,
          reason: 'the object another function writes there');
      expect(coachRestoredCardLink(const []), isEmpty);
      expect(
        coachRestoredCardLink([
          null,
          7,
          'x',
          {'name': 'getFormCues', 'status': 'ok'},
          {'name': 'legacy_log_actions', 'status': 'queued', 'args': {}},
          {'name': 'requestCompletionTile', 'status': 'tile_requested'},
          {'name': 'logSet', 'status': 'queued', 'intent_id': 12},
          {'name': 'logSet', 'status': 'queued', 'intent_id': ''},
          queued(9, status: 'invalid_args'),
        ]),
        isEmpty,
      );
      expect(
        coachRestoredCardLink([
          queued(1, outcome: 'applied'),
          queued(2, outcome: 'applied_in_part'),
          queued(3, outcome: 'nothing_changed'),
          queued(4, outcome: 'dismissed'),
          queued(5),
          queued(6, outcome: 'failed'),
          queued(7, outcome: 3),
          {'name': 'x', 'status': 'queued', 'intent_id': _id(8)},
        ]),
        {
          'tool_intents': [
            {'id': _id(1), 'type': 'log_set', 'outcome': 'applied'},
            {'id': _id(2), 'type': 'log_set', 'outcome': 'applied_in_part'},
            {'id': _id(3), 'type': 'log_set', 'outcome': 'nothing_changed'},
            {'id': _id(4), 'type': 'log_set', 'outcome': 'dismissed'},
            {'id': _id(5), 'type': 'log_set', 'outcome': 'unrecorded'},
            {'id': _id(6), 'type': 'log_set', 'outcome': 'unrecorded'},
            {'id': _id(7), 'type': 'log_set', 'outcome': 'unrecorded'},
            {'id': _id(8), 'type': '', 'outcome': 'unrecorded'},
          ],
        },
      );
    });

    Map<String, dynamic> cloudRow(int n, {String? clientKey, Object? calls}) =>
        {
          'id': _id(7000 + n),
          'user_id': kTestUserId,
          'user_message': 'message $n',
          'ai_response': 'Queued. Tap APPLY to log it.',
          'model_used': 'gemini-3.1-flash-lite',
          'channel': 'app',
          'created_at': DateTime.utc(2026, 12, 1, 6, n).toIso8601String(),
          'client_key': clientKey,
          'tool_calls': calls,
        };
    Map? local(String message) => HiveService.instance.coachBox.values
        .whereType<Map>()
        .where((m) => m['user_message'] == message)
        .firstOrNull;

    test('a keyed and an unkeyed row get the link; a row with no card and '
        'the kill switch give a row without the key', () async {
      const key = 'coach_1764569000000';
      await SyncService.instance
          .restoreCoachInteractionsForTest(kTestUserId, preFetched: [
        cloudRow(1, clientKey: key, calls: [queued(1, outcome: 'applied')]),
        cloudRow(2, calls: [queued(2)]),
        cloudRow(3, calls: null),
      ]);
      expect((HiveService.instance.coachBox.get(key) as Map)['tool_intents'], [
        {'id': _id(1), 'type': 'log_set', 'outcome': 'applied'},
      ]);
      expect(local('message 2')!['tool_intents'], [
        {'id': _id(2), 'type': 'log_set', 'outcome': 'unrecorded'},
      ]);
      final plain = Map<String, dynamic>.from(local('message 3')!);
      expect(plain.containsKey('tool_intents'), isFalse);

      // Kill switch: the row with a card restores to the SAME map shape as a
      // row that never had one.
      await HiveService.instance.coachBox.clear();
      await HiveService.instance.configBox
          .put(kDisableCardOutcomeSyncKey, true);
      addTearDown(() =>
          HiveService.instance.configBox.delete(kDisableCardOutcomeSyncKey));
      await SyncService.instance
          .restoreCoachInteractionsForTest(kTestUserId, preFetched: [
        cloudRow(2, calls: [queued(2, outcome: 'applied')]),
      ]);
      expect(local('message 2')!.keys.toSet(), plain.keys.toSet());
    });

    test('a local row that already exists is not touched', () async {
      const key = 'coach_1764569000000';
      final mine = {
        'id': key,
        'user_message': 'message 1',
        'ai_response': 'Queued. Tap APPLY to log it.',
        'model_used': 'gemini-3.1-flash-lite',
        'mode': 'quick',
        'is_user_message': true,
        'created_at': DateTime.utc(2026, 12, 1, 6, 1).toIso8601String(),
        'tool_intents': [
          {'id': _id(1), 'type': 'log_set'},
        ],
      };
      await HiveService.instance.coachBox.put(key, mine);
      await SyncService.instance
          .restoreCoachInteractionsForTest(kTestUserId, preFetched: [
        cloudRow(1, clientKey: key, calls: [queued(1, outcome: 'dismissed')]),
      ]);
      expect((HiveService.instance.coachBox.get(key) as Map)['tool_intents'], [
        {'id': _id(1), 'type': 'log_set'},
      ], reason: 'this device wrote the row: its own markers are the truth');
    });
  });
}
