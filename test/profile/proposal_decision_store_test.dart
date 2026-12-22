// AS3b-1: the decision log on real Hive (plan
// docs/plans/athlete-state-as3b1-decision-log.md, D1 and D2).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';
const _n1 = ProposalCode.n1;
const _n2 = ProposalCode.n2;

String _id(int n) =>
    '3f2b8c1e-0a4d-4e6f-9b7a-${n.toRadixString(16).padLeft(12, '0')}';

Map<String, dynamic> _event(int n, {Map<String, dynamic> with_ = const {}}) => {
      'id': _id(n),
      'code': 'n1',
      'proposal_key': 'k',
      'kind': 'stop',
      'variant': null,
      'ist_day': '2026-12-22',
      'seq': 1,
      'accept_id': null,
      'payload': <String, dynamic>{},
      ...with_,
    };

/// A cloud row of [_event].
Map<String, dynamic> _row(int n,
        {String at = '2026-12-22T08:00:00+00:00',
        String user = kTestUserId,
        Object? deleted,
        Map<String, dynamic> with_ = const {}}) =>
    {
      'user_id': user,
      ..._event(n, with_: with_),
      'created_at': at,
      'updated_at': at,
      'deleted_at': deleted,
    };

void main() {
  late Directory tmp;
  late List<String> events;

  setUp(() async {
    tmp = await setUpHiveForTests();
    ProposalDecisionStore.resetForTests();
    setTestClockTo(DateTime.utc(2026, 12, 22, 6)); // 11:30 IST on the 22nd
    events = [];
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {message}) => events.add('$op|$message');
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  Object? raw() => HiveService.instance.userBox.get(kProposalDecisionsKey);
  List<Map> stored() => [
        for (final e in ((raw() as Map?)?['events'] as List?) ?? const [])
          e as Map,
      ];
  Future<bool> tap(ProposalDecisionKind k,
          {ProposalCode code = _n1,
          ProposalVariant? v,
          Map<String, dynamic> payload = const {}}) =>
      ProposalDecisionStore.append(
          ProposalDecisionStore.add(code, 'k', k, variant: v, payload: payload),
          expectedOwner: kTestUserId);
  Future<bool> merge(List<Map<String, dynamic>> rows) =>
      ProposalDecisionStore.mergeCloudRows(rows, expectedOwner: kTestUserId);
  List<Proposal> open({ProposalCode code = _n1, String? today}) => openProposals(
      candidates: [
        Proposal(code: code, key: 'k', reason: 'r', fullChange: 'f'),
      ],
      decisions: ProposalDecisionStore.ordered(),
      todayKey: today ?? istTodayStr());

  group('the order (D1.3)', () {
    List<String> order(List<Map<String, dynamic>> es) =>
        [for (final e in es..sort(compareProposalEvents)) e['id'] as String];
    Map<String, dynamic> e(int n, {int seq = 1, String? at, String? day}) =>
        _event(n, with_: {'seq': seq, 'server_at': at, 'ist_day': day ?? '2026-12-22'});

    test('confirmed events by the server time as an instant, whatever their '
        'seq or their own day', () {
      expect(
          order([
            e(1, seq: 1, at: '2026-12-22T10:00:00.5+00:00', day: '2020-01-01'),
            e(2, seq: 9, at: '2026-12-22T10:00:00+00:00', day: '2030-01-01'),
            e(3, seq: 5, at: '2026-12-22T09:00:00.123456+00:00'),
          ]),
          [_id(3), _id(2), _id(1)]);
    });
    test('one server time: seq, then id', () {
      const at = '2026-12-22T10:00:00+00:00';
      expect(order([e(3, seq: 2, at: at), e(2, seq: 1, at: at), e(1, seq: 2, at: at)]),
          [_id(2), _id(1), _id(3)]);
    });
    test('what only this device holds comes last, by seq, then id', () {
      expect(
          order([
            e(4, seq: 1),
            e(3, seq: 3),
            e(2, seq: 1),
            e(1, seq: 7, at: '2031-01-01T00:00:00+00:00'),
          ]),
          [_id(1), _id(2), _id(4), _id(3)]);
    });
    test('the engine gets the place, and only codes and kinds it knows', () {
      final ds = decisionsOf([
        _event(1, with_: {'seq': 40}),
        _event(2, with_: {'seq': 41, 'code': 'z9'}),
        _event(3, with_: {'seq': 42, 'kind': 'outcome', 'accept_id': _id(1)}),
        _event(4, with_: {'seq': 43, 'kind': 'revert', 'accept_id': _id(1)}),
        _event(5, with_: {'seq': 44, 'kind': 'someday'}),
        _event(6, with_: {
          'seq': 45,
          'kind': 'accepted',
          'variant': 'gentle',
          'payload': {'value': -8},
        }),
      ]);
      expect([for (final d in ds) (d.id, d.seq, d.kind, d.variant)], [
        (_id(1), 1, ProposalDecisionKind.stop, null),
        (_id(6), 2, ProposalDecisionKind.accepted, ProposalVariant.gentle),
      ]);
      expect(ds.last.payload, {'value': -8});
    });
    test('every kind the engine has is written and read back', () async {
      for (final k in ProposalDecisionKind.values) {
        expect(await tap(k, v: ProposalVariant.full), isTrue, reason: '$k');
      }
      expect([for (final d in ProposalDecisionStore.ordered()) d.kind],
          ProposalDecisionKind.values);
      expect([for (final e in stored()) e['kind']],
          ['accepted', 'not_now', 'too_much', 'stop', 'resume']);
    });
  });

  group('the return day (D1.3)', () {
    test('a clock a year ahead still holds a confirmed decline', () async {
      setTestClockTo(DateTime.utc(2027, 12, 22, 6));
      await tap(ProposalDecisionKind.notNow);
      setTestClockTo(DateTime.utc(2026, 12, 25, 6));
      expect(open(), isNotEmpty, reason: 'not confirmed yet: the stated limit');
      final e = Map<String, dynamic>.from(stored().single);
      await merge([
        {...ProposalDecisionStore.rowOf(e, kTestUserId),
          'created_at': '2026-12-22T06:00:00+00:00', 'deleted_at': null},
      ]);
      expect(ProposalDecisionStore.ordered().single.day, '2026-12-22');
      expect(open(), isEmpty);
    });
    test('the server day is the IST day', () async {
      await merge([
        _row(1, at: '2026-12-22T19:00:00+00:00', with_: {'ist_day': '2027-05-05'}),
      ]);
      expect(ProposalDecisionStore.ordered().single.day, '2026-12-23');
    });
    test('an earlier own day stays (offline for a week): the card comes back '
        'early, never late', () async {
      await merge([_row(1, with_: {'ist_day': '2026-12-15'})]);
      expect(ProposalDecisionStore.ordered().single.day, '2026-12-15');
    });
  });

  group('append', () {
    test('stores one event with the table\'s columns and shows it', () async {
      expect(
          await tap(ProposalDecisionKind.accepted,
              v: ProposalVariant.full, payload: {'value': -8, 'before': 0}),
          isTrue);
      expect((raw()! as Map)['v'], 1);
      final e = stored().single;
      expect(e.keys.toSet(), {
        'id', 'code', 'proposal_key', 'kind', 'variant', 'ist_day', 'seq', //
        'accept_id', 'payload',
      });
      expect((e['code'], e['kind'], e['variant'], e['ist_day'], e['seq']),
          ('n1', 'accepted', 'full', '2026-12-22', 1));
      expect(e['payload'], {'value': -8, 'before': 0});
      expect(ProposalDecisionStore.owed(), hasLength(1));
    });
    test('seq goes on from the highest the device has seen', () async {
      await merge([_row(1, with_: {'seq': 7})]);
      await tap(ProposalDecisionKind.stop);
      expect(stored().last['seq'], 8);
      await merge([_row(2, with_: {'seq': 0x7fffffff})]);
      expect(await tap(ProposalDecisionKind.stop), isTrue);
      expect(stored().last['seq'], 0x7fffffff, reason: 'stays in the column');
    });
    test('two at once, and one during a merge: nothing is lost', () async {
      final done = Future.wait([
        tap(ProposalDecisionKind.notNow),
        merge([_row(1)]),
        tap(ProposalDecisionKind.stop, code: _n2),
      ]);
      await done;
      expect(stored(), hasLength(3));
      expect({for (final e in stored()) if (e['server_at'] == null) e['seq']},
          {1, 2});
    });
    test('the same event twice is stored once', () async {
      final e = ProposalDecisionStore.add(_n1, 'k', ProposalDecisionKind.stop);
      expect(await ProposalDecisionStore.append(e, expectedOwner: kTestUserId),
          isTrue);
      expect(await ProposalDecisionStore.append(e, expectedOwner: kTestUserId),
          isFalse);
      expect(stored(), hasLength(1));
      expect(ProposalDecisionStore.ordered(), hasLength(1));
    });
    test('the fixture counts for the session and is never stored', () async {
      expect(await tap(ProposalDecisionKind.stop, code: ProposalCode.fixture),
          isFalse);
      expect(raw(), isNull);
      expect(ProposalDecisionStore.ordered(), hasLength(1));
      expect(events, isEmpty);
    });
    test('an event the table would refuse is not stored, is said once, and '
        'counts for the session', () async {
      expect(await tap(ProposalDecisionKind.accepted), isFalse);
      expect(raw(), isNull);
      expect(events, ['proposal_decision_dropped|not stored: variant']);
      expect(ProposalDecisionStore.ordered(), hasLength(1));
    });
    test('another owner at the put: nothing is written', () async {
      final e = ProposalDecisionStore.add(_n1, 'k', ProposalDecisionKind.stop);
      await HiveUserSession.openForUser(_other);
      expect(await ProposalDecisionStore.append(e, expectedOwner: kTestUserId),
          isFalse);
      expect(raw(), isNull);
      expect(ProposalDecisionStore.ordered(), isEmpty,
          reason: 'a new session starts empty');
    });
    test('the same user signing in again starts without the old session\'s '
        'unstored taps', () async {
      ProposalDecisionStore.add(_n1, 'k', ProposalDecisionKind.stop);
      expect(ProposalDecisionStore.ordered(), hasLength(1));
      await HiveUserSession.openForUser(_other);
      await HiveUserSession.openForUser(kTestUserId);
      expect(ProposalDecisionStore.ordered(), isEmpty);
    });
    test('a newer shape and garbage: a newer one is never written over',
        () async {
      final newer = {'v': 2, 'pulled': true, 'events': 'x'};
      await HiveService.instance.userBox.put(kProposalDecisionsKey, newer);
      expect(await tap(ProposalDecisionKind.stop), isFalse);
      expect(await merge([_row(1)]), isFalse);
      expect(raw(), newer);
      expect(ProposalDecisionStore.pulled, isFalse);
      expect(ProposalDecisionStore.ordered(), hasLength(1),
          reason: 'the tap still counts for the session');

      await HiveService.instance.userBox.put(kProposalDecisionsKey, {
        'v': 1,
        'events': ['x', {'id': 3}, _event(4)],
      });
      expect(ProposalDecisionStore.owed().map((e) => e['id']), [_id(4)]);
      await HiveService.instance.userBox.put(kProposalDecisionsKey, 'garbage');
      expect(await tap(ProposalDecisionKind.stop, code: _n2), isTrue);
    });
  });

  group('the checks of migration 218, mirrored', () {
    test('accepted', () {
      for (final ok in [
        _event(1),
        _event(1, with_: {'code': 'a' * 24}),
        _event(1, with_: {'proposal_key': 'k' * 200}),
        _event(1, with_: {'proposal_key': 'é 💪'}),
        _event(1, with_: {'kind': 'accepted', 'variant': 'full'}),
        _event(1, with_: {'kind': 'accepted', 'variant': 'gentle'}),
        _event(1, with_: {'kind': 'outcome', 'accept_id': _id(2)}),
        _event(1, with_: {'kind': 'revert', 'accept_id': _id(2)}),
        _event(1, with_: {'payload': {'n': 'x' * 1992}}), // 2,000 bytes
      ]) {
        expect(proposalEventRefusal(ok), isNull, reason: '$ok');
      }
    });
    test('refused, each for its own column', () {
      final bad = <(String, Map<String, dynamic>)>[
        ('id', {'id': 'x'}),
        ('id', {'id': _id(1).toUpperCase()}),
        ('code', {'code': 'fixture'}),
        ('code', {'code': ''}),
        ('code', {'code': 'N1'}),
        ('code', {'code': 'a' * 25}),
        ('proposal_key', {'proposal_key': ''}),
        ('proposal_key', {'proposal_key': 'k' * 201}),
        ('proposal_key', {'proposal_key': 'a\u0000'}),
        ('proposal_key', {'proposal_key': 'a\uD83D'}),
        ('proposal_key', {'proposal_key': '\uDCAAa'}),
        ('kind', {'kind': 'maybe'}),
        ('variant', {'kind': 'accepted'}),
        ('variant', {'kind': 'accepted', 'variant': 'half'}),
        ('variant', {'variant': 'full'}),
        ('accept_id', {'kind': 'outcome'}),
        ('accept_id', {'kind': 'revert', 'accept_id': 'x'}),
        ('accept_id', {'accept_id': _id(2)}),
        ('ist_day', {'ist_day': '2026-02-30'}),
        ('ist_day', {'ist_day': 'today'}),
        ('seq', {'seq': 0}),
        ('seq', {'seq': 0x80000000}),
        ('payload', {'payload': []}),
        ('payload', {'payload': {'n': double.nan}}),
        ('payload', {'payload': {'n': 'x' * 1993}}),
        ('payload', {'payload': {'n': 'é' * 1000}}),
        ('payload', {'payload': {'a': ['b', {'c\u0000': 1}]}}),
      ];
      for (final (column, change) in bad) {
        expect(proposalEventRefusal(_event(1, with_: change)), column,
            reason: '$change');
      }
    });
    test('the lists are the migration\'s', () {
      final sql =
          File('supabase/migrations/218_user_proposal_decisions.sql').readAsStringSync();
      final kinds = RegExp(r"kind IN \(('accepted'[^)]*)\)").firstMatch(sql)!.group(1)!;
      expect({for (final k in kinds.split(',')) k.trim().replaceAll("'", '')},
          kProposalEventKinds);
      expect(sql, contains(r"code ~ '^[a-z][a-z0-9_]{0,23}$' AND code <> 'fixture'"));
      expect(sql, contains('BETWEEN 1 AND 200'));
      expect(sql, contains('<= 4096'));
    });
    test('the widest payload the app stores fits the table with a space after '
        'every separator', () {
      // 2,000 bytes of the shortest entries: {"a":1,"b":1,...}.
      final p = <String, int>{};
      var i = 0;
      while (utf8.encode(jsonEncode(p)).length <= kProposalPayloadMaxBytes) {
        p['${i++}'] = 1;
      }
      final spaced = jsonEncode(p).replaceAll(':', ': ').replaceAll(',', ', ');
      expect(utf8.encode(spaced).length, lessThan(4096));
    });
  });

  group('mergeCloudRows', () {
    test('adds an unknown event, confirms a known one, leaves the owed',
        () async {
      await tap(ProposalDecisionKind.stop);
      await tap(ProposalDecisionKind.stop, code: _n2);
      final sent = Map<String, dynamic>.from(stored().first);
      await merge([
        {...ProposalDecisionStore.rowOf(sent, kTestUserId),
          'created_at': '2026-12-22T07:00:00+00:00', 'deleted_at': null},
        _row(1),
      ]);
      expect(stored(), hasLength(3));
      expect(ProposalDecisionStore.owed().map((e) => e['code']), ['n2']);
      expect(ProposalDecisionStore.pulled, isTrue);
    });
    test('a known event takes the cloud\'s content', () async {
      await HiveService.instance.userBox.put(kProposalDecisionsKey, {
        'v': 1,
        'events': [
          _event(1, with_: {'kind': 'outcome', 'accept_id': _id(9),
            'payload': {'moved': 1}, 'tries': 2}),
        ],
      });
      await merge([
        _row(1, with_: {'kind': 'outcome', 'accept_id': _id(9),
          'payload': {'moved': 2}}),
      ]);
      expect(stored().single['payload'], {'moved': 2});
      expect(stored().single.containsKey('tries'), isFalse);
    });
    test('a deleted row leaves; another user\'s and an unreadable one are '
        'ignored; an unknown code is kept', () async {
      await merge([_row(1), _row(2)]);
      await merge([
        _row(1, deleted: '2026-12-23T00:00:00+00:00'),
        _row(2),
        _row(3, user: _other),
        {..._row(4), 'seq': 'x'},
        {..._row(5), 'created_at': null},
        _row(6, with_: {'code': 'z9'}),
      ]);
      expect(stored().map((e) => e['id']), [_id(2), _id(6)]);
      expect(ProposalDecisionStore.ordered().map((d) => d.id), [_id(2)]);
    });
    test('no rows: pulled, once; the same rows again write nothing', () async {
      expect(ProposalDecisionStore.pulled, isFalse);
      expect(await merge([]), isTrue);
      expect(ProposalDecisionStore.pulled, isTrue);
      expect(await merge([]), isFalse);
      expect(await merge([_row(1)]), isTrue);
      expect(await merge([_row(1)]), isFalse);
      await tap(ProposalDecisionKind.stop, code: _n2);
      expect(ProposalDecisionStore.pulled, isTrue, reason: 'an append keeps it');
    });
    test('another owner: nothing', () async {
      await HiveUserSession.openForUser(_other);
      expect(await merge([_row(1)]), isFalse);
      expect(raw(), isNull);
    });
  });

  group('countRefusal', () {
    test('the fifth drops the event, is said once, and the card is back',
        () async {
      await tap(ProposalDecisionKind.stop);
      await tap(ProposalDecisionKind.stop, code: _n2);
      final id = stored().first['id'] as String;
      for (var i = 0; i < 4; i++) {
        await ProposalDecisionStore.countRefusal(id, expectedOwner: kTestUserId);
      }
      expect(open(), isEmpty);
      expect(events, isEmpty);
      await ProposalDecisionStore.countRefusal(id, expectedOwner: kTestUserId);
      await ProposalDecisionStore.countRefusal(id, expectedOwner: kTestUserId);
      expect(open(), isNotEmpty);
      expect(stored().map((e) => e['code']), ['n2']);
      expect(events, ['proposal_decision_dropped|refused by the server']);
    });
    test('another owner: nothing', () async {
      await tap(ProposalDecisionKind.stop);
      final id = stored().single['id'] as String;
      await HiveUserSession.openForUser(_other);
      await ProposalDecisionStore.countRefusal(id, expectedOwner: kTestUserId);
      await HiveUserSession.openForUser(kTestUserId);
      expect(stored().single.containsKey('tries'), isFalse);
    });
  });

  test('isDecisionRefusal: the event\'s data only', () {
    bool r(String? c) => isDecisionRefusal(PostgrestException(message: 'm', code: c));
    for (final c in ['23514', '23505', '22P02', '22003', 'PGRST102', '400']) {
      expect(r(c), isTrue, reason: c);
    }
    for (final c in ['23503', '42501', '42P01', 'PGRST205', 'PGRST301', '401', '404', '500',
        '503', 'P0001', '230', '', null]) {
      expect(r(c), isFalse, reason: '$c');
    }
  });

  test('no owner: empty, not pulled, nothing thrown', () async {
    await HiveUserSession.closeAll();
    expect(ProposalDecisionStore.ordered(), isEmpty);
    expect(ProposalDecisionStore.pulled, isFalse);
    expect(ProposalDecisionStore.owed(), isEmpty);
    expect(await tap(ProposalDecisionKind.stop), isFalse);
  });
}
