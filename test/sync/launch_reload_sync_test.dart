// Scale phase 4a-2: one full reload per app start. Runs the real launch restore and the real `restoreFromCloudForUser()`
// against the stub server and counts what they read.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _down = StubReadReply(500, {'message': 'stub', 'code': 'XX000'});

/// What the launch restore of a phone with history reads (`restoreLightweightAlways`).
const _light = {
  'user_profile', 'user_progress', 'user_custom_exercises', 'user_custom_foods', 'workout_templates',
  'user_preferences', 'user_workout_plan', 'user_schedule_weeks',
};

void main() {
  final h = SyncHarness();
  final sync = SyncService.instance;
  final events = <String>[];

  setUp(() async {
    await h.setUp();
    h.server.readReplies.clear();
    h.server.functionResponders.clear();
    h.server.clear();
    events.clear();
    sync.launchReload.reset();
    RestoreHealth.instance.ownerChanged(null, liveUid: null);
    RestoreHealth.instance.ownerChanged(HiveUserSession.currentOwnerFullId, liveUid: null);
    ErrorTelemetry.debugOnLogEventForTests = (op, {String? message}) {
      if (op.startsWith('launch_restore')) events.add('$op $message');
    };
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    sync.launchReload.reset();
    RestoreHealth.instance.ownerChanged(null, liveUid: null);
    await h.tearDown();
  });

  Future<void> withHistory() => HiveService.instance.workoutBox.put('wlog_2026-12-01', {'workout_name': 'Push'});
  Future<void> flag(String key) => HiveService.instance.configBox.put(key, true);

  /// Reads of [table], and calls of the reload function.
  int reads(String table) =>
      h.server.requests.where((r) => r.method == 'GET' && r.path.endsWith('/rest/v1/$table')).length;
  int reloads() => h.server.requests.where((r) => r.path.endsWith('/restore-user-snapshot')).length;
  int lightReads() => _light.fold(0, (sum, t) => sum + reads(t));

  /// The single call answers with empty tables except [tables], after [gate].
  /// It needs a session; without this call the single reads run.
  Future<void> singleCall([Map<String, Object?> tables = const {}, Future<void>? gate]) async {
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
    h.server.functionResponders['restore-user-snapshot'] = (_) async {
      if (gate != null) await gate;
      return StubRpcReply(200, {
        'schema_version': 1,
        'tables': {
          for (final k in SyncService.singleCallBundleKeys) k: null,
          for (final k in SyncService.singleCallWeekRowKeys) k: const <Object>[],
          ...tables,
        },
      });
    };
  }

  test('a normal start: the launch restore reads nothing of its own and goes on after the reload', () async {
    await withHistory();
    final gate = Completer<void>();
    await singleCall(const {}, gate.future);
    sync.launchReload.expect(kTestUserId);
    var done = false;
    final launch = sync.restoreIfNeededForTest(kTestUserId).then((_) => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final reload = sync.restoreFromCloudForUser();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(done, isFalse);
    expect(lightReads(), 0);
    gate.complete();
    expect((await reload).succeeded, isTrue);
    await launch;
    expect(reloads(), 1);
    expect(lightReads(), 0, reason: 'everything came with the one call');
    expect(events.single, startsWith('launch_restore_joined reload=success waited_ms='));
  });

  test('switched off: both read, as before', () async {
    await flag('disable_single_launch_restore');
    await withHistory();
    await singleCall();
    sync.launchReload.expect(kTestUserId);
    await Future.wait([sync.restoreIfNeededForTest(kTestUserId), sync.restoreFromCloudForUser()]);
    expect(reloads(), 1);
    for (final t in _light) {
      expect(reads(t), greaterThanOrEqualTo(t == 'user_workout_plan' || t == 'user_schedule_weeks' ? 0 : 1), reason: t);
    }
    expect(reads('user_profile'), greaterThan(0));
    expect(events, isEmpty);
  });

  test('no reload comes: the launch restore reads as before', () async {
    await withHistory();
    sync.launchReload.expect(kTestUserId);
    final launch = sync.restoreIfNeededForTest(kTestUserId);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(lightReads(), 0);
    sync.launchReload.withdraw();
    await launch;
    expect(reads('user_profile'), 1);
    expect(reloads(), 0);
    expect(events.single, startsWith('launch_restore_second reload=never'));
  });

  test('nobody announced one (a test, a tool): no waiting, no event', () async {
    await withHistory();
    await sync.restoreIfNeededForTest(kTestUserId);
    expect(reads('user_profile'), 1);
    expect(events, isEmpty);
  });

  test('a cancelled reload covers nothing', () async {
    await withHistory();
    final gate = Completer<void>();
    await singleCall(const {}, gate.future);
    final reload = sync.restoreFromCloudForUser();
    final launch = sync.restoreIfNeededForTest(kTestUserId);
    sync.cancelInflightRestore();
    gate.complete();
    expect((await reload).cancelled, isTrue);
    await launch;
    expect(reads('user_profile'), 1);
    expect(events.single, startsWith('launch_restore_second reload=cancelled'));
  });

  group('a reload that did not succeed belongs to the banner and Retry', () {
    setUp(() => h.server.readReplies['scheduled_workouts'] = _down);

    Future<int> profileReads() async {
      final reload = sync.restoreFromCloudForUser(); // no function answer: the single reads
      final launch = sync.restoreIfNeededForTest(kTestUserId);
      expect((await reload).outcome, RestoreOutcome.partial);
      await launch;
      return reads('user_profile');
    }

    test('with history', () async {
      await withHistory();
      expect(await profileReads(), 1);
      expect(events.single, startsWith('launch_restore_joined reload=incomplete'));
      expect(RestoreHealth.instance.status.value.issue, isNotNull);
    });

    test('an empty phone: not everything a second time either', () async {
      expect(await profileReads(), 1);
      expect(reads('workout_logs'), 1);
    });

    test('without the banner (switched off) the launch restore stays the second chance', () async {
      await flag('disable_restore_honest_result');
      await withHistory();
      final reload = sync.restoreFromCloudForUser();
      final launch = sync.restoreIfNeededForTest(kTestUserId);
      await reload;
      await launch;
      // Without the honest result a failed step still reads as a success.
      expect(events.single, contains('reload=success'));
    });
  });

  test('an empty phone: the download runs once, not twice', () async {
    final reload = sync.restoreFromCloudForUser();
    final launch = sync.restoreIfNeededForTest(kTestUserId);
    await Future.wait([reload, launch]);
    for (final t in ['workout_logs', 'nutrition_logs', 'user_profile', 'scheduled_workouts']) {
      expect(reads(t), 1, reason: t);
    }
  });

  test('the account changes while it waits: nothing is read for the old one', () async {
    await withHistory();
    sync.launchReload.expect(kTestUserId);
    final launch = sync.restoreIfNeededForTest(kTestUserId);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    HiveUserSession.debugCurrentUidResolverForTests = () => 'another-account';
    sync.launchReload.accountChanged('another-account');
    await launch;
    expect(lightReads(), 0);
    expect(events, isEmpty);
  });

  group('a second full reload', () {
    test('shares the one that is going, with its result, and counts once', () async {
      final gate = Completer<void>();
      await singleCall(const {}, gate.future);
      final first = sync.restoreFromCloudForUser();
      final second = sync.restoreFromCloudForUser();
      gate.complete();
      expect(identical(await first, await second), isTrue);
      expect(reloads(), 1);
      expect(RestoreHealth.instance.isRestoring, isFalse);
    });

    test('after the first one ended it is a new one', () async {
      await singleCall();
      await sync.restoreFromCloudForUser();
      await sync.restoreFromCloudForUser();
      expect(reloads(), 2);
    });

    test('does not share a cancelled one', () async {
      final gate = Completer<void>();
      await singleCall(const {}, gate.future);
      final first = sync.restoreFromCloudForUser();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      sync.cancelInflightRestore();
      final second = sync.restoreFromCloudForUser();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      gate.complete();
      await first;
      expect((await second).succeeded, isTrue);
      expect(reloads(), 2);
    });

    test('a run whose end throws still ends: nobody shares it for ever', () async {
      final gate = Completer<void>();
      await singleCall(const {}, gate.future);
      final first = sync.restoreFromCloudForUser();
      final second = sync.restoreFromCloudForUser();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      HiveUserSession.debugCurrentUidResolverForTests = () => throw StateError('no session');
      gate.complete();
      await expectLater(first, throwsStateError);
      expect((await second.timeout(const Duration(seconds: 5))).succeeded, isFalse);
      expect(sync.launchReload.running(kTestUserId, session: HiveUserSession.sessionOpenGeneration), isNull);
    });

    test('switched off: two beside each other, as before', () async {
      await flag('disable_single_launch_restore');
      await singleCall();
      await Future.wait([sync.restoreFromCloudForUser(), sync.restoreFromCloudForUser()]);
      expect(reloads(), 2);
    });
  });

  group('the sync_epoch lever, which only the launch restore read', () {
    Object? seen() => HiveService.instance.workoutBox.get(SyncService.kSyncEpochSeenKey);
    List<Object?> row(int epoch) => [
          {'user_id': kTestUserId, 'current_phase': 1, 'sync_epoch': epoch}
        ];

    test('from the one call: the first sight is the baseline, a higher one clears and is stored', () async {
      await singleCall({'user_progress': row(3)});
      await sync.restoreFromCloudForUser();
      expect(seen(), 3);
      await singleCall({'user_progress': row(5)});
      await sync.restoreFromCloudForUser();
      expect(seen(), 5);
    });

    test('from the single reads too, without another request', () async {
      h.server.readReplies['user_progress'] = StubReadReply(200, row(7));
      await sync.restoreFromCloudForUser();
      expect(seen(), 7);
      expect(reads('user_progress'), 2, reason: 'the row and the freezes, as before');
    });

    test('an incomplete reload applies it too: the row did arrive', () async {
      h.server.readReplies['user_progress'] = StubReadReply(200, row(7));
      h.server.readReplies['scheduled_workouts'] = _down;
      expect((await sync.restoreFromCloudForUser()).outcome, RestoreOutcome.partial);
      expect(seen(), 7);
    });

    test('the row of an earlier reload is not applied by one that read none', () async {
      h.server.readReplies['user_progress'] = StubReadReply(200, row(9));
      await sync.restoreFromCloudForUser();
      await HiveService.instance.workoutBox.delete(SyncService.kSyncEpochSeenKey);
      h.server.readReplies['user_progress'] = _down;
      expect((await sync.restoreFromCloudForUser()).outcome, RestoreOutcome.partial);
      expect(seen(), isNull);
    });

    test('the row another account left behind says nothing about this one', () async {
      h.server.readReplies['user_progress'] = StubReadReply(200, row(9));
      await sync.restoreFromCloudForUser();
      expect(seen(), 9);
      const other = 'bbbbbbbb-0000-4000-8000-00000000000b';
      HiveUserSession.debugCurrentUidResolverForTests = () => other;
      await HiveUserSession.openForUser(other);
      h.server.readReplies['user_progress'] = _down;
      expect((await sync.restoreFromCloudForUser()).outcome, RestoreOutcome.partial);
      expect(seen(), isNull);
    });

    test('switched off: untouched', () async {
      await flag('disable_single_launch_restore');
      await singleCall({'user_progress': row(3)});
      await sync.restoreFromCloudForUser();
      expect(seen(), isNull);
    });

    test('a row of another account says nothing', () async {
      final gate = Completer<void>();
      await singleCall({'user_progress': row(3)}, gate.future);
      final run = sync.restoreFromCloudForUser();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      HiveUserSession.debugCurrentUidResolverForTests = () => 'another-account';
      gate.complete();
      await run;
      expect(seen(), isNull);
    });
  });
}
