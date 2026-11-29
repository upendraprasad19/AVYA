// OI-530 Landing A (docs/plans/oi530-landing-a-one-plan-read.md) made the legacy
// full restore (restoreFromCloudForUser step A, and restoreFromCloud) read the
// `user_progress` row ONCE instead of twice (it carried the whole `plan_json`
// bundle). Landing C (docs/plans/oi530-landing-c-flip.md 3.3) removes the
// bundle read altogether: the plan comes from the week rows (a FULL week-row
// restore), so the one `user_progress` read is `_restoreUserProgress`'s own and
// the Landing A kill switch `disable_restore_single_plan_fetch` is gone with its
// subject.
//
// Pins: (1) one bare `user_progress` select, no `select=plan_json` read, and the
// plan row + week rows read; (2) failure scope (round 3 P2-6): a failed
// `user_progress` read fails `restore_user_progress` only, a failed plan-row read
// fails `restore_workout_plan` only, and either keeps the restore-settled marker
// closed; (3) restoreFromCloud keeps the plan restore awaited before the
// Future.wait (APK #12.9), source pin (no harness reaches restoreFromCloud: it
// runs only from checkAndSync on an empty Hive).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/sync_stub_server.dart' show StubReadReply, StubRequest;
import 'sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
    h.server.readReplies.clear();
    h.server.clear();
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
  });
  tearDown(() async {
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    await h.tearDown();
  });

  // The PostgREST `select` of each GET of [table] ('*' when absent).
  List<String> getsOf(String table) => [
        for (final StubRequest r in h.server.requests)
          if (r.method == 'GET' && r.path == '/rest/v1/$table')
            (r.query['select'] == null || r.query['select']!.isEmpty)
                ? '*'
                : r.query['select']!,
      ];

  test('restoreFromCloudForUser: ONE bare user_progress select, no plan_json '
      'select, and the plan from the week rows', () async {
    final r = await SyncService.instance.restoreFromCloudForUser();
    expect(r.succeeded, isTrue, reason: 'error=${r.error}');
    final gets = getsOf('user_progress');
    expect(gets.where((g) => g == '*'), hasLength(1),
        reason: "_restoreUserProgress's own read; the plan no longer shares it");
    expect(gets.where((g) => g == 'plan_json'), isEmpty,
        reason: 'the plan bundle is never read (Landing C)');
    expect(getsOf('user_workout_plan'), isNotEmpty,
        reason: 'the plan restore is the week-row restore');
    // Landing A's kill switch is gone: a stored value changes nothing.
    await HiveService.instance.configBox
        .put('disable_restore_single_plan_fetch', true);
    addTearDown(() => HiveService.instance.configBox
        .delete('disable_restore_single_plan_fetch'));
    h.server.clear();
    final r2 = await SyncService.instance.restoreFromCloudForUser();
    expect(r2.succeeded, isTrue, reason: 'error=${r2.error}');
    expect(getsOf('user_progress').where((g) => g == 'plan_json'), isEmpty);
  });

  test('a failed user_progress read fails restore_user_progress only (the plan '
      'reads its own tables); the marker is withheld', () async {
    h.server.readReplies['user_progress'] =
        const StubReadReply(500, {'message': 'stub', 'code': 'XX000'});
    final r = await SyncService.instance.restoreFromCloudForUser();
    expect(r.succeeded, isTrue, reason: 'error=${r.error}');
    expect(SyncService.instance.restoreSettledForCurrentUser, isFalse);
    final why = SyncService.instance.lastRestoreWithheldReason ?? '';
    expect(why, contains('restore_user_progress'));
    expect(why, isNot(contains('restore_workout_plan')));
  });

  test('a failed plan-row read fails restore_workout_plan; the marker is '
      'withheld', () async {
    h.server.readReplies['user_workout_plan'] =
        const StubReadReply(500, {'message': 'stub', 'code': 'XX000'});
    final r = await SyncService.instance.restoreFromCloudForUser();
    expect(r.succeeded, isTrue, reason: 'error=${r.error}');
    expect(SyncService.instance.restoreSettledForCurrentUser, isFalse);
    expect(SyncService.instance.lastRestoreWithheldReason ?? '',
        contains('restore_workout_plan'));
  });

  test('restoreFromCloud: the plan restore is awaited BEFORE the Future.wait '
      'that holds the scheduled_workouts overlay (APK #12.9), and the progress '
      'op reads its own row', () {
    final src =
        File('lib/core/services/sync_service.dart').readAsStringSync();
    final start = src.indexOf('Future<void> restoreFromCloud(String userId)');
    expect(start, greaterThan(0));
    final body = src.substring(start, src.indexOf('\n  }\n', start));
    final plan = body.indexOf("await _safeRestoreOp('workout_plan',\n"
        "          _restoreScheduleWeeksReported(userId, full: true))");
    final wait = body.indexOf('await Future.wait(');
    final progress =
        body.indexOf("_safeRestoreOp('user_progress', _restoreUserProgress(userId))");
    final overlay = body.indexOf("_safeRestoreOp('scheduled_workouts'");
    expect([plan, wait, progress, overlay].every((i) => i > 0), isTrue,
        reason: 'plan=$plan wait=$wait progress=$progress overlay=$overlay');
    expect(plan < wait && wait < progress && wait < overlay, isTrue);
    expect(body.contains('_legacyPlanAndProgressRestores'), isFalse);
  });
}
