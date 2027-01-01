// Gate 9 contract: sync_workout_plan_payload_hash_index (day-swapper +
// sync-load Task 20; RETIRED by OI-530 Landing C, docs/plans/oi530-landing-c-flip.md 3.3).
//
// Until Landing C, _syncWorkoutPlan stored the fingerprint of the whole
// `user_progress.plan_json` bundle under row 'bundle' of the `plan` skip
// domain (workoutBox `sync_plan_payload_hash_index`), and the bundle restore
// read it back (spec §5.7 L2). Landing C deleted both: the plan goes out as
// week rows + the plan row (their own skip domains,
// sync_schedule_week_payload_hash_index and sync_plan_row_payload_hash_index).
// Landing D (docs/plans/oi530-landing-d-cleanup.md 3.2) retired the domain:
// the key lives on only in kRetiredSkipIndexKeys, so SyncSkipIndex.clearAll
// still removes a value an older build left behind.
//
// Behavioural (real push against the stub server, real Hive index), reusing
// the Task 5 harness.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../sync/sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  Future<void> seedPlan() async {
    await HiveService.instance.workoutBox.put('current_plan', {'phase': 1});
    await HiveService.instance
        .workoutBox
        .put('schedule_2026-09-28', {'type': 'workout', 'status': 'planned'});
  }

  Iterable<String?> tablesWritten() => h.server.requests
      .where((r) => r.method != 'GET')
      .map((r) => r.table);

  test(
      'Landing C: a plan push sends no user_progress request and writes no '
      'bundle fingerprint; the week row and the plan row carry the plan',
      () async {
    await seedPlan();
    h.server.clear();
    await SyncService.instance.pushWorkoutPlanForSyncDomain();
    expect(h.server.requests.where((r) => r.table == 'user_progress'), isEmpty,
        reason: 'the plan_json bundle is never written again');
    expect(
        HiveService.instance.workoutBox
            .containsKey('sync_plan_payload_hash_index'),
        isFalse,
        reason: 'no writer of the bundle fingerprint remains');
    expect(tablesWritten(), contains('user_schedule_weeks'));
    expect(tablesWritten(), contains('user_workout_plan'));
  });

  test(
      'a bundle fingerprint an older build left behind is still removed by '
      'SyncSkipIndex.clearAll (kRetiredSkipIndexKeys, Landing D)', () async {
    expect(kRetiredSkipIndexKeys, contains('sync_plan_payload_hash_index'));
    await HiveService.instance.workoutBox.put(
        'sync_plan_payload_hash_index', {'bundle': 'stale-fingerprint'});
    final result = await SyncSkipIndex.clearAll((box) => switch (box) {
          SyncSkipBox.workout => HiveService.instance.workoutBox,
          SyncSkipBox.nutrition => HiveService.instance.nutritionBox,
          SyncSkipBox.health => HiveService.instance.healthBox,
          SyncSkipBox.custom => HiveService.instance.customBox,
        });
    expect(result.allSucceeded, isTrue);
    expect(
        HiveService.instance.workoutBox
            .containsKey('sync_plan_payload_hash_index'),
        isFalse);
  });
}
