// Plan docs/plans/restore-honest-result.md 2.1-2.3: a full restore with a failed critical step is partial, never a
// success, on both paths. Runs the real `restoreFromCloudForUser()` against the stub server.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/screens/restoring_screen.dart';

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
