// BEHAVIORAL TEST, OI-663 (diagnose 6c3d9e; plan
// docs/plan-reviews/oi663-coach-card-outcome.md, section 4 items 3 and 7).
//
// The outcome of a coach card (Applied, Applied in part, No changes,
// Dismissed) lived only in the coach box, which a sign-out wipes; the cloud
// kept the tool call as `queued`, so the restored bubble could only say "That
// card is no longer open.". This is the OI's own Done-when, end to end:
//
//   apply (or dismiss) a card through the REAL notifier and dispatcher
//   -> the outbox -> the REAL push (the real Supabase client against a stub
//   server whose rpc keeps the cloud row the way `set_coach_card_outcome`
//   does: one element, first write wins)
//   -> the coach box is wiped (a sign-out)
//   -> the REAL restore (`_restoreCoachInteractions` with the cloud rows)
//   -> the bubble's text (`settledReplyText`).
//
// Seams: the stub server, the write service's forced result, the hotel
// planner's cache (as the preview seeds it).
//
// The stub rpc models ONLY "the queued element with this intent id, first write
// wins". The function's other rules (the caller's own rows, the 8-day bound,
// the array guard, the uuid type, the grants) are proven on the real SQL by
// test/sql/coach_card_outcome_local.sh, not here.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/coach_card_outcome_outbox.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_action_log.dart';
import 'package:icanbefitter/features/ai_coach/services/hotel_workout_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import '../sync/sync_domain_skip_harness.dart';

const _rpc = 'set_coach_card_outcome';
const _reply = 'Roger. Queued. Tap APPLY to confirm.';
const _replyEach = 'Two options. Queued. Tap APPLY on each card.';

String _uuid(int n) =>
    '${n.toRadixString(16).padLeft(8, '0')}-1111-4111-8111-111111111111';

ToolIntent _intent(int n) => ToolIntent(
      id: _uuid(n),
      type: 'generate_hotel_workout',
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.destructive,
      previewSummary: '2-day hotel plan',
      createdAt: DateTime.now(),
    );

/// Waits until the outbox has no queued step and no push pass is running (a
/// condition, not a wall-clock guess), and fails if that takes over 20 s.
Future<void> _settle() =>
    CoachCardOutcomeOutbox.debugIdle().timeout(const Duration(seconds: 20));

void main() {
  final h = SyncHarness();
  final today = nowWall();
  String day(int offset) => istDateStr(today.add(Duration(days: offset)));

  /// The cloud's chat rows, kept the way the SQL function keeps them.
  late List<Map<String, dynamic>> cloud;

  Map<String, dynamic> cloudRow(int n, String reply, List<int> cards) => {
        'id': _uuid(9000 + n),
        'user_id': kTestUserId,
        'user_message': 'plan my trip $n',
        'ai_response': reply,
        'model_used': 'gemini-3.1-flash-lite',
        'channel': 'app',
        'created_at': DateTime.now()
            .toUtc()
            .subtract(Duration(minutes: 10 - n))
            .toIso8601String(),
        'tool_calls': [
          {'name': 'getFormCues', 'status': 'ok', 'args': {}},
          for (final c in cards)
            {
              'name': 'generateHotelWorkout',
              'status': 'queued',
              'args': {},
              'intent_id': _uuid(c),
              'intent_type': 'generate_hotel_workout',
            },
        ],
      };

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..failWritesTo.clear();
    h.server.rpcResponders.clear();
    SyncService.pausedForSimulation = true;
    CoachCardOutcomeOutbox.resetForTests();
    CoachActionLog.resetForTests();
    cloud = [];
    // `set_coach_card_outcome` as the migration defines it: the element with
    // this intent id, status queued and no outcome yet gets the outcome.
    h.server.rpcResponders[_rpc] = (r) {
      final body = Map<String, dynamic>.from(r.body! as Map);
      var wrote = false;
      for (final row in cloud) {
        for (final e in row['tool_calls'] as List) {
          if (e is Map &&
              e['intent_id'] == body['p_intent_id'] &&
              e['status'] == 'queued' &&
              !e.containsKey('outcome')) {
            e['outcome'] = body['p_outcome'];
            e['outcome_at'] = DateTime.now().toUtc().toIso8601String();
            wrote = true;
          }
        }
      }
      return StubRpcReply(200, wrote);
    };
  });

  tearDown(() async {
    WorkoutWriteService.debugUpsertScheduledResultForTests = null;
    SyncService.pausedForSimulation = false;
    CoachCardOutcomeOutbox.resetForTests();
    CoachActionLog.resetForTests();
    await h.tearDown();
  });

  void cacheHotel(String id, List<String> days) =>
      HotelWorkoutPlanner.instance.cache(
        id,
        const <HotelWorkoutDay>[],
        [
          for (final d in days)
            <String, dynamic>{
              'date': d,
              'type': 'workout',
              'workout_name': 'Hotel',
              'status': 'planned',
              'exercises': const <Map<String, dynamic>>[],
            },
        ],
      );

  void failWritesOn(Set<String> dates) {
    WorkoutWriteService.debugUpsertScheduledResultForTests =
        (date, source) => dates.contains(istDateStr(date))
            ? WriteResult.fail('forced write failure')
            : null;
  }

  /// A sign-out wipes the coach box; the next sign-in restores from the cloud.
  /// Returns the restored bubble text of the row whose reply is [reply].
  Future<String> signOutSignInAndRead(String reply) async {
    await HiveService.instance.coachBox.clear();
    await SyncService.instance
        .restoreCoachInteractionsForTest(kTestUserId, preFetched: cloud);
    final rows = HiveService.instance.coachBox.values
        .whereType<Map>()
        .where((m) => m['ai_response'] == reply)
        .toList();
    expect(rows, hasLength(1), reason: 'the reply row was restored once');
    expect(rows.single['source'], 'cloud_restore');
    return settledReplyText(
      text: reply,
      refs: ToolIntentRef.parseList(rows.single['tool_intents']),
      // A new session: provider state starts empty.
      liveIntents: const <ToolIntent>[],
    );
  }

  Iterable<StubRequest> rpcCalls() =>
      h.server.requests.where((r) => r.rpcName == _rpc);

  ProviderContainer newContainer() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  test('applied -> sign out -> sign in: the bubble reads "Applied."',
      () async {
    cloud.add(cloudRow(1, _reply, [1]));
    final notifier = newContainer().read(pendingToolIntentsProvider.notifier);
    notifier.addIntents([_intent(1)]);
    cacheHotel(_uuid(1), [day(1), day(2)]);

    final result = await notifier.confirm(_uuid(1));
    expect(result.success, isTrue);
    await _settle();

    expect(rpcCalls(), hasLength(1));
    expect(rpcCalls().single.body,
        {'p_intent_id': _uuid(1), 'p_outcome': 'applied'});
    expect(CoachCardOutcomeOutbox.pending(), isEmpty,
        reason: 'an answered entry leaves the outbox');

    expect(await signOutSignInAndRead(_reply), 'Roger. Applied.');
  });

  test('applied in part -> "Applied in part."', () async {
    cloud.add(cloudRow(1, _reply, [2]));
    final notifier = newContainer().read(pendingToolIntentsProvider.notifier);
    notifier.addIntents([_intent(2)]);
    cacheHotel(_uuid(2), [day(1), day(2)]);
    failWritesOn({day(2)});

    await notifier.confirm(_uuid(2));
    await _settle();

    expect(rpcCalls().single.body,
        {'p_intent_id': _uuid(2), 'p_outcome': 'applied_in_part'});
    expect(await signOutSignInAndRead(_reply), 'Roger. Applied in part.');
  });

  test('nothing changed -> "No changes were made."', () async {
    cloud.add(cloudRow(1, _reply, [3]));
    final notifier = newContainer().read(pendingToolIntentsProvider.notifier);
    notifier.addIntents([_intent(3)]);
    cacheHotel(_uuid(3), const []);

    await notifier.confirm(_uuid(3));
    await _settle();

    expect(rpcCalls().single.body,
        {'p_intent_id': _uuid(3), 'p_outcome': 'nothing_changed'});
    expect(await signOutSignInAndRead(_reply), 'Roger. No changes were made.');
  });

  test('dismissed -> "Dismissed."', () async {
    cloud.add(cloudRow(1, _reply, [4]));
    final notifier = newContainer().read(pendingToolIntentsProvider.notifier);
    notifier.addIntents([_intent(4)]);

    notifier.reject(_uuid(4));
    await _settle();

    expect(rpcCalls().single.body,
        {'p_intent_id': _uuid(4), 'p_outcome': 'dismissed'});
    expect(await signOutSignInAndRead(_reply), 'Roger. Dismissed.');
  });

  test('a FAILED apply records nothing; the restored bubble stays neutral '
      'and never claims the card was applied', () async {
    cloud.add(cloudRow(1, _reply, [5]));
    final notifier = newContainer().read(pendingToolIntentsProvider.notifier);
    notifier.addIntents([_intent(5)]);
    cacheHotel(_uuid(5), [day(1)]);
    failWritesOn({day(1)});

    final result = await notifier.confirm(_uuid(5));
    expect(result.success, isFalse, reason: 'precondition: the apply failed');
    await _settle();

    expect(rpcCalls(), isEmpty);
    expect(CoachCardOutcomeOutbox.pending(), isEmpty);
    final text = await signOutSignInAndRead(_reply);
    expect(text, 'Roger. $kQueuedSettledNoCard');
    expect(text, isNot(contains('Applied')));
    expect(text, isNot(contains('Not applied')));
  });

  test('a never-tapped card restores as the neutral line, never '
      '"Not applied." (the cloud cannot tell it from a lost push)', () async {
    cloud.add(cloudRow(1, _reply, [6]));
    final text = await signOutSignInAndRead(_reply);
    expect(text, 'Roger. $kQueuedSettledNoCard');
  });

  test('two cards on one reply: applied + dismissed -> "Applied in part."; '
      'applied + never tapped -> the neutral line', () async {
    cloud
      ..add(cloudRow(1, _replyEach, [7, 8]))
      ..add(cloudRow(2, _reply, [9, 10]));
    final notifier = newContainer().read(pendingToolIntentsProvider.notifier);
    notifier.addIntents([_intent(7), _intent(8), _intent(9), _intent(10)]);
    cacheHotel(_uuid(7), [day(1)]);
    cacheHotel(_uuid(9), [day(3)]);

    await notifier.confirm(_uuid(7));
    notifier.reject(_uuid(8));
    await notifier.confirm(_uuid(9));
    await _settle();

    expect(rpcCalls(), hasLength(3));
    final calls = cloud.first['tool_calls'] as List;
    expect((calls[1] as Map)['outcome'], 'applied');
    expect((calls[2] as Map)['outcome'], 'dismissed');
    expect((calls[0] as Map).containsKey('outcome'), isFalse,
        reason: 'the read tool record is not a card');

    expect(await signOutSignInAndRead(_replyEach),
        'Two options. Applied in part.');
    final second = HiveService.instance.coachBox.values
        .whereType<Map>()
        .singleWhere((m) => m['ai_response'] == _reply);
    expect(
      settledReplyText(
        text: _reply,
        refs: ToolIntentRef.parseList(second['tool_intents']),
        liveIntents: const <ToolIntent>[],
      ),
      'Roger. $kQueuedSettledNoCard',
      reason: 'one applied, one with no recorded outcome: not "Applied."',
    );
  });

  test('a replay of an applied card and a card made on the device '
      '(sheet id) record nothing', () async {
    cloud.add(cloudRow(1, _reply, [11]));
    final notifier = newContainer().read(pendingToolIntentsProvider.notifier);
    notifier.addIntents([_intent(11)]);
    cacheHotel(_uuid(11), [day(1)]);
    await notifier.confirm(_uuid(11));
    await _settle();
    expect(rpcCalls(), hasLength(1));

    // A second container is a restart: the same intent arrives again and the
    // dispatcher answers the replay with a bare success.
    final again = newContainer().read(pendingToolIntentsProvider.notifier);
    again.addIntents([_intent(11)]);
    cacheHotel(_uuid(11), [day(1)]);
    await again.confirm(_uuid(11));
    await _settle();
    expect(rpcCalls(), hasLength(1), reason: 'a replay sends nothing');

    final sheet = ToolIntent(
      id: 'sheet_log_1765000000000_0',
      type: 'generate_hotel_workout',
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.destructive,
      previewSummary: 'sheet',
      createdAt: DateTime.now(),
    );
    again.addIntents([sheet]);
    cacheHotel(sheet.id, [day(2)]);
    final r = await again.confirm(sheet.id);
    expect(r.success, isTrue);
    again.addIntents([
      sheet.copyWith(status: ToolIntentStatus.pending),
    ]);
    await _settle();
    expect(rpcCalls(), hasLength(1), reason: 'a sheet card has no cloud row');
    expect(CoachCardOutcomeOutbox.pending(), isEmpty);
  });

  test('kill switch: nothing recorded, nothing pushed, the restored row has '
      'no link (the bubble before this unit)', () async {
    await HiveService.instance.configBox
        .put(kDisableCardOutcomeSyncKey, true);
    addTearDown(() =>
        HiveService.instance.configBox.delete(kDisableCardOutcomeSyncKey));
    cloud.add(cloudRow(1, _reply, [12]));
    // The cloud already holds an outcome (written by another device).
    ((cloud.single['tool_calls'] as List)[1] as Map)['outcome'] = 'applied';
    final notifier = newContainer().read(pendingToolIntentsProvider.notifier);
    notifier.addIntents([_intent(12)]);
    notifier.reject(_uuid(12));
    await _settle();

    expect(rpcCalls(), isEmpty);
    expect(HiveService.instance.coachBox.get(CoachCardOutcomeOutbox.storeKey),
        isNull);
    expect(await signOutSignInAndRead(_reply), 'Roger. $kQueuedSettledNoCard');
    final row = HiveService.instance.coachBox.values
        .whereType<Map>()
        .singleWhere((m) => m['ai_response'] == _reply);
    expect(row.containsKey('tool_intents'), isFalse);
  });

  group('one list of outcome words', () {
    test('the SQL file accepts exactly CoachCardOutcome.recorded', () {
      final migration = Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((f) => RegExp(r'[/\\]\d{3}_coach_card_outcome\.sql$')
              .hasMatch(f.path))
          .toList();
      // The migration once it is applied; the reviewed draft until then.
      final file = migration.isNotEmpty
          ? migration.single
          : File('test/sql/coach_card_outcome_draft.sql');
      final sql = file.readAsStringSync();
      final m = RegExp(r"p_outcome NOT IN\s*\(([^)]*)\)").firstMatch(sql);
      expect(m, isNotNull, reason: 'the outcome check was not found');
      final accepted = RegExp(r"'([a-z_]+)'")
          .allMatches(m!.group(1)!)
          .map((x) => x.group(1)!)
          .toList();
      expect(accepted, CoachCardOutcome.recorded);
      expect(accepted, isNot(contains(CoachCardOutcome.unrecorded)));
    });

    test('every CoachActionResult has an answer; only "failed" has none', () {
      final src = File('lib/features/ai_coach/services/coach_action_log.dart')
          .readAsStringSync();
      final start = src.indexOf('abstract final class CoachActionResult');
      final body = src.substring(start, src.indexOf('\n}', start));
      final values = RegExp(r"static const \w+ = '([a-z_]+)';")
          .allMatches(body)
          .map((x) => x.group(1)!)
          .toList();
      expect(values, hasLength(6), reason: 'the six results of the card');
      expect({
        for (final v in values) v: CoachCardOutcome.fromActionResult(v),
      }, {
        CoachActionResult.applied: CoachCardOutcome.applied,
        CoachActionResult.appliedInPart: CoachCardOutcome.appliedInPart,
        CoachActionResult.changedNotFinished: CoachCardOutcome.appliedInPart,
        CoachActionResult.nothingChanged: CoachCardOutcome.nothingChanged,
        CoachActionResult.failed: null,
        CoachActionResult.declined: CoachCardOutcome.dismissed,
      });
    });

    test('the kill switch is read in exactly three places', () {
      // record (the notifier's one call), the push, the restore link.
      final reads = <String, int>{};
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final src = f.readAsStringSync();
        final n = RegExp(r'\bcardOutcomeSyncEnabled\b').allMatches(src).length;
        if (n > 0) reads[f.path.replaceAll(r'\', '/')] = n;
      }
      expect(reads, {
        // the getter's own declaration + record + coachRestoredCardLink
        'lib/core/services/coach_card_outcome_outbox.dart': 3,
        'lib/core/services/sync/sync_coach.dart': 1,
      });
      final outbox = File('lib/core/services/coach_card_outcome_outbox.dart')
          .readAsStringSync();
      expect(
          RegExp(RegExp.escape(kDisableCardOutcomeSyncKey))
              .allMatches(outbox.replaceAll(RegExp(r'//.*'), ''))
              .length,
          1,
          reason: 'the key is named once, in its constant');
    });
  });
}
