// Plan docs/plans/restore-honest-result.md 2.1-2.3: a full restore with a failed critical step is partial, never a
// success, on both paths. Runs the real `restoreFromCloudForUser()` against the stub server.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync/own_logs_back_marks.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/screens/restoring_screen.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _down = StubReadReply(500, {'message': 'stub', 'code': 'XX000'});

void main() {
  final h = SyncHarness();
  final sync = SyncService.instance;
  final completed = <String>[];
  setUp(() async {
    await h.setUp();
    h.server.readReplies.clear();
    h.server.functionResponders.clear();
    h.server.clear();
    completed.clear();
    sync.debugSetRestoreSettledUserIdForTest(null);
    RestoreHealth.instance.ownerChanged(null, liveUid: null);
    RestoreHealth.instance.ownerChanged(HiveUserSession.currentOwnerFullId, liveUid: null);
    ErrorTelemetry.debugOnLogEventForTests = (op, {String? message}) {
      if (op == 'restore_completed') completed.add(message ?? '');
    };
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    sync.debugSetRestoreSettledUserIdForTest(null);
    RestoreHealth.instance.ownerChanged(null, liveUid: null);
    await h.tearDown();
  });

  RestoreIssue? issue() => RestoreHealth.instance.status.value.issue;
  Object? stamp() => HiveService.instance.userBox.get(RestoreHealth.lastOkKey);

  /// The single call answers with every table empty except [tables].
  void singleCall(Map<String, Object?> tables) {
    h.server.functionResponders['restore-user-snapshot'] = (_) async => StubRpcReply(200, {
          'schema_version': 1,
          'tables': {
            for (final k in SyncService.singleCallBundleKeys) k: null,
            for (final k in SyncService.singleCallWeekRowKeys) k: const <Object>[],
            ...tables,
          },
        });
  }

  test('all steps fine: success, the time is stored, no issue', () async {
    final r = await sync.restoreFromCloudForUser();
    expect(r.succeeded, isTrue, reason: '${r.error}');
    expect(r.failedOps, isEmpty);
    expect(r.reachedEnd, isTrue);
    expect(completed.single, contains('status=success'));
    expect(completed.single, isNot(contains('failed=')));
    expect(issue(), isNull);
    expect(stamp(), isNotNull);
  });

  test('one critical read fails: partial, named, no time, no marker', () async {
    h.server.readReplies['scheduled_workouts'] = _down;
    final r = await sync.restoreFromCloudForUser();
    expect(r.succeeded, isFalse);
    expect(r.cancelled, isFalse);
    expect(r.outcome, RestoreOutcome.partial);
    expect(r.failedOps, {'restore_scheduled_workouts'});
    expect(r.reachedEnd, isTrue);
    expect(completed.single, contains('status=partial total_ms='));
    expect(completed.single, endsWith(' failed=restore_scheduled_workouts'));
    expect(issue()!.uid, kTestUserId);
    expect(issue()!.whole, isFalse);
    expect(stamp(), isNull);
    expect(sync.restoreSettledForCurrentUser, isFalse);
  });

  test('several fail: sorted names, and it reads as the whole', () async {
    for (final t in ['workout_logs', 'workout_schedule_completions', 'user_progress', 'scheduled_workouts']) {
      h.server.readReplies[t] = _down;
    }
    final r = await sync.restoreFromCloudForUser();
    expect(r.failedOps.length, greaterThanOrEqualTo(4));
    final names = completed.single.split(' failed=').last.split(',');
    expect(names, [...names]..sort());
    expect(issue()!.whole, isTrue);
  });

  test('a step that is not critical fails: still a success', () async {
    h.server.readReplies['weight_logs'] = _down;
    final r = await sync.restoreFromCloudForUser();
    expect(r.succeeded, isTrue);
    expect(issue(), isNull);
  });

  // OI-744: what judges the user's own logs asks whether every part of them came back to THIS phone in the last days.
  // The streak's answer, the result and the log line stay what they are.
  group('the user\'s own logs', () {
    tearDown(resetTestClock);

    // The next start of the app: nothing in memory, the marks in the boxes.
    void nextStart() => SingletonLifecycleRegistry.notifyUserChanged();
    Map<String, List<String>> marks() {
      final hive = HiveService.instance;
      List<String> of(Iterable<Object?> keys) => [
            for (final k in keys)
              if ('$k'.startsWith('own_logs_back_')) '$k'.substring('own_logs_back_'.length),
          ]..sort();
      return {
        'user': of(hive.userBox.keys),
        'workout': of(hive.workoutBox.keys),
        'nutrition': of(hive.nutritionBox.keys),
        'health': of(hive.healthBox.keys),
      };
    }

    test('all steps fine: they are back; each part has its mark in the box that holds its rows', () async {
      expect(sync.ownLogsBackForCurrentUser, isFalse, reason: 'before a restore');
      await sync.restoreFromCloudForUser();
      expect(sync.restoreSettledForCurrentUser, isTrue);
      expect(sync.ownLogsBackForCurrentUser, isTrue);
      // Written out on purpose: a box that is deleted after damage must take the marks of ITS rows with it.
      expect(marks(), {
        'user': ['restore_saved_diet_plan', 'restore_user_preferences', 'restore_user_profile', 'restore_user_progress'],
        'workout': [
          'restore_deleted_template_ids',
          'restore_exercise_log_sets_fetch',
          'restore_exercise_logs',
          'restore_schedule_completions',
          'restore_scheduled_workouts',
          'restore_workout_logs',
          'restore_workout_plan',
        ],
        'nutrition': ['restore_nutrition_logs', 'restore_nutrition_slots'],
        'health': ['restore_sleep_logs', 'restore_steps_logs', 'restore_water_logs', 'restore_weight_logs'],
      });
    });

    test('the next start: closed until its restore is over, then open, whatever it brought', () async {
      await sync.restoreFromCloudForUser();
      nextStart();
      expect(sync.ownLogsBackForCurrentUser, isFalse, reason: 'what another phone logged may be on its way');
      var over = false;
      final run = sync.restoreFromCloudForUser().whenComplete(() => over = true);
      var looks = 0;
      while (!over) {
        // the last look may fall between the end of the run and `whenComplete`
        if (sync.ownLogsBackForCurrentUser) break;
        looks++;
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await run;
      expect(looks, greaterThan(3));
      expect(sync.ownLogsBackForCurrentUser, isTrue);

      // without a network: nothing comes, and nothing newer is on its way
      nextStart();
      for (final t in ['workout_logs', 'nutrition_logs', 'weight_logs', 'user_profile']) {
        h.server.readReplies[t] = _down;
      }
      await sync.restoreFromCloudForUser();
      expect(sync.restoreSettledForCurrentUser, isFalse);
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });

    test('a restore that broke off opens what the phone already has, and says so', () async {
      await sync.restoreFromCloudForUser();
      nextStart();
      final quiet = sync.restoreGaveUpTick.value;
      final run = sync.restoreFromCloudForUser();
      sync.cancelInflightRestore();
      final heard = <bool>[];
      void listen() => heard.add(sync.ownLogsBackForCurrentUser);
      sync.restoreGaveUpTick.addListener(listen);
      addTearDown(() => sync.restoreGaveUpTick.removeListener(listen));
      expect((await run).reachedEnd, isFalse);
      expect(heard, [true], reason: 'the answer is there when the readers are called');
      expect(sync.restoreGaveUpTick.value, quiet + 1);
      await sync.restoreFromCloudForUser();
      expect(sync.restoreGaveUpTick.value, quiet + 1, reason: 'a restore that reached its end has the other tick');
    });

    test('a cold start: the restore opens the boxes itself, and what it brings counts', () async {
      await HiveUserSession.closeAll();
      expect(HiveUserSession.currentOwnerFullId, isNull);
      await sync.restoreFromCloudForUser();
      expect(sync.restoreSettledForCurrentUser, isTrue);
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });

    // The first restore waits for its weigh-ins; meanwhile the user signs out and in again.
    Future<({Future<RestoreResult> old, StubHold held})> outAndInAgain() async {
      h.server.pagedTables['weight_logs'] = [];
      final held = h.server.hold('weight_logs', method: 'GET');
      final old = sync.restoreFromCloudForUser();
      await held.arrived;
      await HiveUserSession.deleteAllFilesForCurrentUser();
      await HiveUserSession.openForUser(kTestUserId);
      return (old: old, held: held);
    }

    test('signed out and in again meanwhile: the new sign-in has a restore of its own, which opens it', () async {
      final (:old, :held) = await outAndInAgain();
      final r = await sync.restoreFromCloudForUser().timeout(const Duration(seconds: 20));
      expect(r.succeeded, isTrue);
      expect(marks().values.expand((m) => m), hasLength(kOwnLogsParts.length));
      expect(sync.restoreSettledForCurrentUser, isTrue);
      expect(sync.ownLogsBackForCurrentUser, isTrue);
      final quiet = sync.restoreGaveUpTick.value;
      held.release();
      expect(identical(await old, r), isFalse);
      expect(sync.restoreSettledForCurrentUser, isTrue, reason: 'the old one, ending late, takes nothing back');
      expect(sync.ownLogsBackForCurrentUser, isTrue);
      expect(sync.restoreGaveUpTick.value, quiet);
    });

    test('and the old restore ending first does not speak for the new one', () async {
      final (:old, :held) = await outAndInAgain();
      final heldAgain = h.server.hold('weight_logs', method: 'GET');
      final next = sync.restoreFromCloudForUser();
      await heldAgain.arrived;
      held.release();
      await old;
      expect(sync.restoreSettledForCurrentUser, isFalse);
      expect(sync.ownLogsBackForCurrentUser, isFalse);
      heldAgain.release();
      await next;
      expect(sync.restoreSettledForCurrentUser, isTrue);
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });

    test('signed out and in again as the same user while a restore runs: it says nothing', () async {
      h.server.pagedTables['weight_logs'] = [];
      final held = h.server.hold('weight_logs', method: 'GET');
      final run = sync.restoreFromCloudForUser();
      await held.arrived;
      await HiveUserSession.deleteAllFilesForCurrentUser();
      await HiveUserSession.openForUser(kTestUserId);
      held.release();
      await run;
      expect(marks().values.expand((m) => m), isEmpty, reason: 'its first parts went with the old boxes');
      expect(sync.restoreSettledForCurrentUser, isFalse, reason: 'nor may a day be judged from the emptied boxes');
      expect(sync.ownLogsBackForCurrentUser, isFalse);
    });

    test('a restore that ends late, after another account signed in, changes nothing for that one', () async {
      const other = 'bbbbbbbb-1111-4222-8333-444444444444';
      h.server.pagedTables['weight_logs'] = [];
      final held = h.server.hold('weight_logs', method: 'GET');
      final run = sync.restoreFromCloudForUser();
      await held.arrived;
      await HiveUserSession.closeAll();
      HiveUserSession.debugCurrentUidResolverForTests = () => other;
      await HiveUserSession.openForUser(other);
      sync.debugSetRestoreEndedUserIdForTest(other);
      OwnLogsBackMarks.record(failed: const {});
      expect(sync.ownLogsBackForCurrentUser, isTrue);
      final quiet = sync.restoreGaveUpTick.value;
      held.release();
      await run;
      expect(sync.ownLogsBackForCurrentUser, isTrue);
      expect(sync.restoreGaveUpTick.value, quiet);
    });

    test('whether the open boxes are the ones a restore wrote into: each clause', () {
      bool says({String? uid = 'a', String? live = 'a', String? owner = 'a', int now = 4}) =>
          SyncService.restoreWroteIntoOpenBoxes(uid: uid, liveUid: live, ownerUid: owner, session: 4, sessionNow: now);
      expect(says(), isTrue);
      expect(says(uid: null, live: null, owner: null), isFalse);
      expect(says(live: 'b'), isFalse);
      expect(says(live: null), isFalse);
      expect(says(owner: 'b'), isFalse);
      expect(says(owner: null), isFalse);
      expect(says(now: 5), isFalse);
    });

    for (final table in [
      'user_preferences',
      'nutrition_logs',
      'water_logs',
      'weight_logs',
      'workout_log_exercises',
      'workout_log_sets',
      'sleep_logs',
      'daily_steps',
      'saved_diet_plans',
    ]) {
      test('$table fails on a new phone: settled for the streak, not back for the log', () async {
        h.server.readReplies[table] = _down;
        final r = await sync.restoreFromCloudForUser();
        expect(r.succeeded, isTrue);
        expect(completed.single, contains('status=success'));
        expect(completed.single, isNot(contains('failed=')));
        expect(issue(), isNull);
        expect(sync.restoreSettledForCurrentUser, isTrue);
        expect(sync.ownLogsBackForCurrentUser, isFalse);
      });
    }

    for (final table in ['workout_logs', 'workout_schedule_completions', 'scheduled_workouts', 'user_progress', 'user_profile']) {
      test('$table fails on a new phone: neither', () async {
        h.server.readReplies[table] = _down;
        final r = await sync.restoreFromCloudForUser();
        expect(r.outcome, RestoreOutcome.partial);
        expect(sync.restoreSettledForCurrentUser, isFalse);
        expect(sync.ownLogsBackForCurrentUser, isFalse);
        h.server.readReplies.clear();
        await sync.restoreFromCloudForUser();
        expect(sync.ownLogsBackForCurrentUser, isTrue);
      });
    }

    test('a partial restore: the part that failed has no mark, the others have theirs', () async {
      h.server.readReplies['workout_logs'] = _down;
      expect((await sync.restoreFromCloudForUser()).outcome, RestoreOutcome.partial);
      final got = [for (final m in marks().values) ...m];
      expect(got, hasLength(kOwnLogsParts.length - 1));
      expect(got, isNot(contains('restore_workout_logs')));
      // what came today need not come again
      h.server.readReplies.clear();
      h.server.readReplies['nutrition_logs'] = _down;
      await sync.restoreFromCloudForUser();
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });

    test('another part fails (measurements, saved meals): they are back', () async {
      h.server.readReplies['body_measurements'] = _down;
      h.server.readReplies['saved_meals'] = _down;
      await sync.restoreFromCloudForUser();
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });

    test('two starts that lost different parts make a whole one', () async {
      h.server.readReplies['weight_logs'] = _down;
      await sync.restoreFromCloudForUser();
      expect(sync.ownLogsBackForCurrentUser, isFalse);
      h.server.readReplies.clear();
      h.server.readReplies['nutrition_logs'] = _down;
      await sync.restoreFromCloudForUser();
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });

    test('a later failure takes nothing back for a week, then the part counts as missing', () async {
      expect(kOwnLogsBackMaxAgeDays, 7);
      final first = DateTime.utc(2031, 3, 5, 6);
      setTestClockTo(first);
      await sync.restoreFromCloudForUser();
      h.server.readReplies['weight_logs'] = _down;
      h.server.readReplies['scheduled_workouts'] = _down;
      nextStart();
      setTestClockTo(first.add(const Duration(days: 7)));
      await sync.restoreFromCloudForUser();
      expect(sync.restoreSettledForCurrentUser, isFalse);
      expect(sync.ownLogsBackForCurrentUser, isTrue, reason: 'the rows are on the phone');
      setTestClockTo(first.add(const Duration(days: 8)));
      expect(sync.ownLogsBackForCurrentUser, isFalse);
      h.server.readReplies.clear();
      await sync.restoreFromCloudForUser();
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });

    test('a mark written under a clock that ran ahead says nothing', () async {
      setTestClockTo(DateTime.utc(2032, 3, 5, 6));
      await sync.restoreFromCloudForUser();
      expect(sync.ownLogsBackForCurrentUser, isTrue);
      setTestClockTo(DateTime.utc(2031, 3, 5, 6));
      expect(sync.ownLogsBackForCurrentUser, isFalse);
      await sync.restoreFromCloudForUser();
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });

    test('a restore that was stopped notes nothing', () async {
      final run = sync.restoreFromCloudForUser();
      sync.cancelInflightRestore();
      await run;
      expect(sync.ownLogsBackForCurrentUser, isFalse);
    });

    test('a box that was opened anew after damage has lost its part', () async {
      await sync.restoreFromCloudForUser();
      expect(sync.ownLogsBackForCurrentUser, isTrue);
      await HiveService.instance.nutritionBox.clear();
      expect(sync.ownLogsBackForCurrentUser, isFalse);
    });

    // The answers given on another phone (AS3b-1): a card that was answered there may not show again here.
    group('the answers given on another phone', () {
      Iterable<StubRequest> asked() => h.server.requests.where((r) => r.table == 'user_proposal_decisions');
      setUp(() async {
        ProposalDecisionStore.resetForTests();
        await CaptainsLogFlag.debugSet(true);
        await ProposalsFlag.debugSet(true);
        h.server.pagedTables['user_proposal_decisions'] = [];
      });
      tearDown(() => h.server.pagedTables.remove('user_proposal_decisions'));

      test('are read after a restore that lost a part', () async {
        h.server.readReplies['workout_logs'] = _down;
        expect((await sync.restoreFromCloudForUser()).outcome, RestoreOutcome.partial);
        await sync.syncProposalDecisions(kTestUserId); // the pass that is going, or one more
        expect(ProposalDecisionStore.pulled, isTrue);
        expect(asked().where((r) => r.method == 'GET').length, greaterThanOrEqualTo(2),
            reason: 'one by the restore, one by the line above');
      });

      test('not after one that broke off', () async {
        final run = sync.restoreFromCloudForUser();
        sync.cancelInflightRestore();
        await run;
        await pumpEventQueue();
        expect(asked(), isEmpty);
      });
    });

    group('switched off (disable_own_logs_back_marks): as before', () {
      setUp(() => HiveService.instance.configBox.put('disable_own_logs_back_marks', true));

      test('the answer is the one for the streak, and nothing is written', () async {
        h.server.readReplies['weight_logs'] = _down;
        await sync.restoreFromCloudForUser();
        expect(sync.restoreSettledForCurrentUser, isTrue);
        expect(sync.ownLogsBackForCurrentUser, isTrue, reason: 'with the weigh-ins missing');
        expect(marks().values.expand((m) => m), isEmpty);
        nextStart();
        h.server.readReplies['workout_logs'] = _down;
        await sync.restoreFromCloudForUser();
        expect(sync.ownLogsBackForCurrentUser, isFalse);
        expect(sync.lastRestoreWithheldReason,
            'succeeded=false cancelled=false failed=[restore_workout_logs] uidMatch=true');
      });

      test('marks of an earlier day say nothing', () async {
        await HiveService.instance.configBox.delete('disable_own_logs_back_marks');
        await sync.restoreFromCloudForUser();
        nextStart();
        await HiveService.instance.configBox.put('disable_own_logs_back_marks', true);
        h.server.readReplies['workout_logs'] = _down;
        await sync.restoreFromCloudForUser();
        expect(sync.ownLogsBackForCurrentUser, isFalse);
      });

      test('a restore that broke off has no signal', () async {
        final quiet = sync.restoreGaveUpTick.value;
        final run = sync.restoreFromCloudForUser();
        sync.cancelInflightRestore();
        await run;
        expect(sync.restoreGaveUpTick.value, quiet);
      });

      test('signed out and in again meanwhile: the new sign-in shares the old restore, and it settles', () async {
        h.server.pagedTables['weight_logs'] = [];
        final held = h.server.hold('weight_logs', method: 'GET');
        final old = sync.restoreFromCloudForUser();
        await held.arrived;
        final config = Map<Object?, Object?>.of(HiveService.instance.configBox.toMap());
        await HiveUserSession.deleteAllFilesForCurrentUser();
        await HiveUserSession.openForUser(kTestUserId);
        expect(HiveService.instance.configBox.toMap(), config, reason: 'the switch is still set');
        final next = sync.restoreFromCloudForUser();
        held.release();
        expect(identical(await old, await next), isTrue);
        expect(sync.restoreSettledForCurrentUser, isTrue);
      });

      test('the answers of another phone wait for a restore without a lost part', () async {
        ProposalDecisionStore.resetForTests();
        await CaptainsLogFlag.debugSet(true);
        await ProposalsFlag.debugSet(true);
        h.server.pagedTables['user_proposal_decisions'] = [];
        addTearDown(() => h.server.pagedTables.remove('user_proposal_decisions'));
        int asked() => h.server.requests.where((r) => r.table == 'user_proposal_decisions').length;
        h.server.readReplies['workout_logs'] = _down;
        await sync.restoreFromCloudForUser();
        await pumpEventQueue();
        expect(asked(), 0);
        h.server.readReplies.clear();
        await sync.restoreFromCloudForUser();
        await sync.syncProposalDecisions(kTestUserId);
        expect(asked(), greaterThanOrEqualTo(2));
      });
    });

    test('nobody signed in, or somebody else than the owner of the boxes: no', () async {
      await sync.restoreFromCloudForUser();
      HiveUserSession.debugCurrentUidResolverForTests = () => null;
      expect(sync.ownLogsBackForCurrentUser, isFalse);
      HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      expect(sync.ownLogsBackForCurrentUser, isFalse);
    });
  });

  test('a good restore after a partial one clears the issue', () async {
    h.server.readReplies['scheduled_workouts'] = _down;
    await sync.restoreFromCloudForUser();
    expect(issue(), isNotNull);
    h.server.readReplies.clear();
    await sync.restoreFromCloudForUser();
    expect(issue(), isNull);
    expect(stamp(), isNotNull);
  });

  test('cancelled stays cancelled and says nothing', () async {
    h.server.readReplies['scheduled_workouts'] = _down;
    final run = sync.restoreFromCloudForUser();
    expect(RestoreHealth.instance.isRestoring, isTrue);
    sync.cancelInflightRestore();
    final r = await run;
    expect(r.outcome, RestoreOutcome.cancelled);
    expect(r.reachedEnd, isFalse);
    expect(issue(), isNull);
    expect(RestoreHealth.instance.isRestoring, isFalse);
  });

  test('nobody signed in: failed, and no banner', () async {
    HiveUserSession.debugCurrentUidResolverForTests = () => null;
    final r = await sync.restoreFromCloudForUser();
    expect(r.outcome, RestoreOutcome.failed);
    expect(issue(), isNull);
  });

  test('the switch: the result, the log and the silence of before', () async {
    await HiveService.instance.configBox.put('disable_restore_honest_result', true);
    h.server.readReplies['scheduled_workouts'] = _down;
    final r = await sync.restoreFromCloudForUser();
    expect(r.succeeded, isTrue);
    expect(completed.single, contains('status=success'));
    expect(completed.single, isNot(contains('failed=')));
    expect(issue(), isNull);
    expect(stamp(), isNull);
    expect(sync.restoreSettledForCurrentUser, isFalse, reason: 'the marker never trusted it');
  });

  group('the single call', () {
    setUp(() async {
      // A fresh, crafted session: the single call needs a token.
      final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
      String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
      await SupabaseService.clientOverrideForTest!.auth.setInitialSession(jsonEncode({
        'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'exp': expiry, 'sub': kTestUserId})}.sig',
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': expiry,
        'refresh_token': 'refresh-1',
        'user': {
          'id': kTestUserId,
          'aud': 'authenticated',
          'role': 'authenticated',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'created_at': '2026-01-01T00:00:00Z',
        },
      }));
    });
    test('all fine: success', () async {
      singleCall({});
      final r = await sync.restoreFromCloudForUser();
      expect(completed.single, contains('path=singlecall'));
      expect(r.succeeded, isTrue);
      expect(sync.ownLogsBackForCurrentUser, isTrue);
    });
    test('the weigh-ins fail while they are applied: settled, not back (OI-744)', () async {
      singleCall({
        'weight_logs': [
          {'id': 1, 'date': 7}
        ]
      });
      final r = await sync.restoreFromCloudForUser();
      expect(completed.single, contains('path=singlecall'));
      expect(r.succeeded, isTrue);
      expect(sync.restoreSettledForCurrentUser, isTrue);
      expect(sync.ownLogsBackForCurrentUser, isFalse);
    });
    test('a critical step fails while it applies its rows: partial', () async {
      singleCall({
        'workout_logs': [
          {'id': 1, 'date': 7}
        ]
      });
      final r = await sync.restoreFromCloudForUser();
      expect(completed.single, contains('path=singlecall'));
      expect(completed.single, contains('status=partial'));
      expect(r.failedOps, {'restore_workout_logs'});
    });
  });

  group('the background heal', () {
    Future<int> heals(RestoreResult r) async {
      var n = 0;
      healAfterRestoreWhenSucceeded(Future.value(r), heal: () async => n++);
      await pumpEventQueue();
      return n;
    }

    test('runs when the restore reached its end, as before', () async {
      expect(await heals(RestoreResult.success()), 1);
      expect(await heals(RestoreResult.partial({'restore_freezes'})), 1);
      expect(await heals(RestoreResult.failed('x')), 0);
      expect(await heals(RestoreResult.cancelled()), 0);
    });
    test('the retry refreshes the tabs, after a partial restore too', () async {
      h.server.readReplies['scheduled_workouts'] = _down;
      final before = sync.restoreCompletedTick.value;
      await restoreAndHealForRetry();
      expect(sync.restoreCompletedTick.value, greaterThan(before));
      expect(issue(), isNotNull);
    });
  });
}
