// Gate 9 contract: sync_schedule_week_payload_hash_index (OI-530 Landing B,
// docs/plans/oi530-per-day-schedule-sync.md 5.3 and section 8).
//
// `_pushScheduleWeeks` (inside `_syncWorkoutPlan`; no switch since OI-530 Landing C) records a fingerprint per IST week
// under SyncSkipDomain.schedWeek (row key = the week's Monday). The plan row has its own file
// (sync_plan_row_payload_hash_index_writer_to_reader_test.dart). Behavioural (write -> push -> read index) through the shared skip-contract harness.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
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

  test('week rows: an unchanged week sends nothing on the second pass; an edited one re-sends exactly once; the kill '
      'switch restores the sweep', () async {
    await expectSkipContract(
      h: h,
      domain: SyncSkipDomain.schedWeek,
      table: 'user_schedule_weeks',
      seed: seed,
      runPass: runPass,
      editOne: (generation) => HiveService.instance.workoutBox
          .put('schedule_2026-09-28', {'type': 'workout', 'status': 'planned', 'workout_name': 'Push $generation'}),
    );
  });

  test('the stored rows are keyed by IST Monday', () async {
    await seed();
    await runPass();
    expect(SyncSkipIndex.readIndex(HiveService.instance.workoutBox, SyncSkipDomain.schedWeek.indexKey).keys,
        ['2026-09-28']);
  });
}
