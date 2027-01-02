// A mark on an answer of the coach (docs/plans/coach-helpful.md): kept in the
// row, sent by the phone's key or the cloud id, and never undone by a restore.
// Real Hive, the real Supabase client against a local stub server.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _table = 'ai_coach_interactions';
const _uuid = '11111111-2222-4222-8222-222222222222';

void main() {
  final h = SyncHarness();
  final repo = CoachInteractionRepository.instance;
  final ms = DateTime.now().millisecondsSinceEpoch - 60000;
  final key = 'coach_$ms';
  final at = DateTime.fromMillisecondsSinceEpoch(
    ms,
    isUtc: true,
  ).toIso8601String();
  Map<String, dynamic> row(String k) =>
      Map<String, dynamic>.from(HiveService.instance.coachBox.get(k) as Map);

  /// What the cloud holds; null: no such row.
  Object? answer;

  setUp(() async {
    await h.setUp();
    h.server.clear();
    answer = [
      {'id': _uuid},
    ];
    h.server.writeResponders[_table] = (r) =>
        r.method == 'PATCH' ? answer : null;
  });
  tearDown(() async {
    h.server.writeResponders.clear();
    h.server.failWritesTo.clear();
    await h.tearDown();
  });

  Future<void> put([Map<String, dynamic> more = const {}]) =>
      HiveService.instance.coachBox.put(key, {
        'id': key,
        'user_message': 'hi',
        'ai_response': 'Hello.',
        'model_used': 'gemini',
        'created_at': at,
        ...more,
      });
  List<StubRequest> patches() => [
    for (final r in h.server.writesTo(_table))
      if (r.method == 'PATCH') r,
  ];

  /// Waits for the pass the tap itself began.
  Future<void> sent() => SyncService.instance.pushCoachHelpful();

  group('the row', () {
    test('marked, changed, taken away', () async {
      await put();
      expect(repo.helpfulOf(key), (can: true, helpful: null));
      await repo.markHelpful(key, true);
      expect(repo.helpfulOf(key).helpful, isTrue);
      await repo.markHelpful(key, false);
      expect(repo.helpfulOf(key).helpful, isFalse);
      await repo.markHelpful(key, null);
      expect(repo.helpfulOf(key), (can: true, helpful: null));
      await sent();
      expect(
        [for (final r in patches()) (r.body! as Map)['was_helpful']].last,
        isNull,
      );
    });

    test('only a real answer', () async {
      expect(repo.helpfulOf(null).can, isFalse);
      expect(repo.helpfulOf('coach_1').can, isFalse);
      for (final no in <Map<String, dynamic>>[
        {'ai_response': ' '},
        {'failed': true},
        {'pending': true},
        {'had_hard_failure': true},
        {'model_used': 'gated'},
        {'model_used': 'paywall'},
      ]) {
        await put(no);
        expect(repo.helpfulOf(key).can, isFalse, reason: '$no');
        await repo.markHelpful(key, true);
        expect(row(key).containsKey('helpful'), isFalse, reason: '$no');
      }
    });

    test('a new answer under the same key takes the old mark away', () async {
      await put({'helpful': true});
      await repo.updateInteractionWithResponse(
        key,
        aiResponse: 'Another.',
        modelUsed: 'gemini',
      );
      expect(repo.helpfulOf(key), (can: true, helpful: null));
      await sent();
      expect(patches().single.body, {'was_helpful': null});
      await put();
      await repo.updateInteractionWithResponse(
        key,
        aiResponse: 'Another.',
        modelUsed: 'gemini',
      );
      expect(row(key).containsKey('helpful_owed'), isFalse);
    });
  });

  group('to the cloud', () {
    test(
      'by the phone\'s key while there is no cloud id, then by it',
      () async {
        await put();
        await repo.markHelpful(key, true);
        await sent();
        final r = patches().single;
        expect(r.body, {'was_helpful': true});
        expect(r.query['client_key'], 'eq.$key');
        expect(r.query['user_id'], 'eq.$kTestUserId');
        expect(r.query.containsKey('id'), isFalse);
        expect(row(key).containsKey('helpful_owed'), isFalse);

        await put({'id': _uuid});
        h.server.clear();
        await repo.markHelpful(key, false);
        await sent();
        expect(patches().single.query['id'], 'eq.$_uuid');
        expect(patches().single.query.containsKey('client_key'), isFalse);
      },
    );

    test('waits when it is refused or finds no row, 7 days at most', () async {
      await put();
      h.server.failWritesTo.add(_table);
      await repo.markHelpful(key, true);
      await sent();
      expect(row(key)['helpful_owed'], isA<String>());
      h.server.failWritesTo.clear();
      answer = <Object>[];
      await sent();
      expect(row(key)['helpful_owed'], isA<String>());
      await HiveService.instance.coachBox.put(
        key,
        row(key)
          ..['helpful_owed'] = DateTime.now()
              .toUtc()
              .subtract(const Duration(days: 8))
              .toIso8601String(),
      );
      await sent();
      expect(row(key).containsKey('helpful_owed'), isFalse);
      expect(row(key)['helpful'], isTrue, reason: 'the thumb stays');
    });

    test('one that is refused does not hold up the others', () async {
      await put({'helpful': true, 'helpful_owed': at});
      final later = 'coach_${ms + 1000}';
      await HiveService.instance.coachBox.put(
        later,
        row(key)..['helpful'] = false,
      );
      h.server.writeFailers[_table] = (r) => r.query['client_key'] == 'eq.$key'
          ? {'code': '22P02', 'message': 'no'}
          : null;
      addTearDown(h.server.writeFailers.clear);
      await sent();
      expect(row(key)['helpful_owed'], at);
      expect(row(later).containsKey('helpful_owed'), isFalse);
    });

    test('two quick changes arrive in their order', () async {
      await put();
      final hold = h.server.hold(_table, method: 'PATCH');
      await repo.markHelpful(key, true);
      await hold.arrived;
      await repo.markHelpful(key, null);
      hold.release();
      await sent();
      expect(
        [for (final r in patches()) (r.body! as Map)['was_helpful']],
        [true, null],
      );
      expect(row(key).containsKey('helpful_owed'), isFalse);
    });

    test('another account meanwhile: nothing is written', () async {
      await put({'helpful': true, 'helpful_owed': at});
      final hold = h.server.hold(_table, method: 'PATCH');
      final run = SyncService.instance.pushCoachHelpful(userId: kTestUserId);
      await hold.arrived;
      HiveUserSession.debugCurrentUidResolverForTests = () =>
          'eeeeeeee-0000-4000-8000-00000000000e';
      hold.release();
      await run;
      expect(row(key)['helpful_owed'], at);
    });

    test('at sign-out the box is only read', () async {
      await put({'helpful': true, 'helpful_owed': at});
      await SyncService.instance.pushCoachHelpful(
        userId: kTestUserId,
        fromSignOut: true,
      );
      expect(patches(), hasLength(1));
      expect(row(key)['helpful_owed'], at);
    });

    test('the coach sync sends it after its rows', () async {
      await put({'helpful': true, 'helpful_owed': at});
      await SyncService.instance.pushCoachInteractionsForSyncDomain();
      await sent();
      final writes = h.server.writesTo(_table);
      expect(writes.first.method, 'POST', reason: 'the row goes up first');
      expect(writes.last.method, 'PATCH');
      expect(row(key).containsKey('helpful_owed'), isFalse);
    });
  });

  group('back from the cloud', () {
    Map<String, dynamic> cloud(bool? mark, {bool keyed = true}) => {
      'id': _uuid,
      'user_message': 'hi',
      'ai_response': 'Hello.',
      'model_used': 'gemini',
      'channel': 'app',
      'created_at': at,
      if (keyed) 'client_key': key,
      'was_helpful': mark,
    };
    Future<void> restore(Map<String, dynamic> r) => SyncService.instance
        .restoreCoachInteractionsForTest(kTestUserId, preFetched: [r]);

    for (final keyed in [true, false]) {
      final how = keyed ? 'keyed' : 'unkeyed';
      test('$how: a new phone and an unmarked answer take it', () async {
        await restore(cloud(true, keyed: keyed));
        expect(repo.helpfulOf(key).helpful, isTrue);
        await put({'id': _uuid});
        await restore(cloud(false, keyed: keyed));
        expect(repo.helpfulOf(key).helpful, isFalse);
      });

      test('$how: the phone\'s own word wins, sent or not', () async {
        await put({'id': _uuid, 'helpful': null});
        await restore(cloud(true, keyed: keyed));
        expect(repo.helpfulOf(key).helpful, isNull, reason: 'taken away');
        await put({'id': _uuid, 'helpful': false, 'helpful_owed': at});
        await restore(cloud(true, keyed: keyed));
        expect(repo.helpfulOf(key).helpful, isFalse);
        expect(row(key)['helpful_owed'], at);
      });
    }
  });
}
