// Gate 9 contract: sync_plan_row_payload_hash_index (OI-530 Landing B,
// docs/plans/oi530-per-day-schedule-sync.md 5.3 and section 8).
//
// `_pushScheduleWeeks` (inside `_syncWorkoutPlan`; no switch since OI-530 Landing C) records the user_workout_plan
// fingerprint under SyncSkipDomain.planRow (row key SchedWeekRows.planRowKey), only after every changed week of the
// pass confirmed. Behavioural (write -> push -> read index) through the shared skip-contract harness.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../sync/sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..writeFailers.clear();
    // The Landing B switch is gone; a stored value is inert (Landing C), so it is stored false here.
    await HiveService.instance.configBox.put('enable_sched_week_push', false);
  });
  tearDown(h.tearDown);

  Future<void> seed() async {
    await HiveService.instance.workoutBox.put('current_plan', {'phase': 1});
    await HiveService.instance.workoutBox.put('schedule_2026-09-28', {'type': 'workout', 'status': 'planned'});
  }

  Future<void> runPass() => SyncService.instance.pushWorkoutPlanForSyncDomain();

  test('plan row: unchanged plan, window and manifest send nothing; a plan edit re-sends exactly once; the kill switch '
      'restores the sweep', () async {
    await expectSkipContract(
      h: h,
      domain: SyncSkipDomain.planRow,
      table: 'user_workout_plan',
      seed: seed,
      runPass: runPass,
      editOne: (generation) => HiveService.instance.workoutBox.put('current_plan', {'phase': 1, 'gen': generation}),
    );
  });

  test('the stored row is keyed by SchedWeekRows.planRowKey', () async {
    await seed();
    await runPass();
    expect(SyncSkipIndex.readIndex(HiveService.instance.workoutBox, SyncSkipDomain.planRow.indexKey).keys,
        [SchedWeekRows.planRowKey]);
  });
}
