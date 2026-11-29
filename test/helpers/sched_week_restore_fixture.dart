// test/helpers/sched_week_restore_fixture.dart
//
// OI-530 Landing C (docs/plans/oi530-landing-c-flip.md 3.3): the plan bundle restore (`_restoreWorkoutPlan`) and its
// test seam are gone; every plan restore is the week-row restore. Tests that seeded a `user_progress.plan_json`-shaped
// bundle now hand the SAME fixture to [restorePlanFromBundle], which groups it exactly as the push does
// (`SchedWeekRows.groupByWeek` / `manifestOf`), builds the plan row whose `weeks` lists those weeks, and runs the REAL
// full restore through `restoreScheduleWeeksForTest`. Without the plan row the restore returns before the merge, so the
// helper asserts the plan row was applied (the stored manifest equals the one it built): an assertion of the old test
// can then never pass because nothing ran. The stored manifest is deleted before the call (B-pass seat A finding 2), so
// that proof can only come from THIS call: a second call with the same bundle, or an empty one (`[]`), cannot pass on a
// manifest an earlier call left behind.

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

/// The `updated_at` every fixture row carries (any valid UTC string; a full restore ignores the watermarks).
const String kSchedWeekFixtureUpdatedAt = '2026-01-01T00:00:00.000Z';

/// The plan row and week rows a push of [bundle] (`{plan, plan_start_date, plan_end_date, schedules}`, any key may be
/// absent) would leave in the cloud.
({List<Map<String, dynamic>> planRows, List<Map<String, dynamic>> weekRows, List<String> manifest})
    schedWeekRowsFromBundle(Map<String, dynamic> bundle) {
  final raw = bundle['schedules'];
  final schedules = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  final grouped = SchedWeekRows.groupByWeek(schedules);
  final manifest = SchedWeekRows.manifestOf(grouped.byWeek.keys);
  return (
    planRows: [
      {
        'plan': bundle['plan'],
        'plan_start_date': bundle['plan_start_date'],
        'plan_end_date': bundle['plan_end_date'],
        'weeks': manifest,
        'updated_at': kSchedWeekFixtureUpdatedAt,
      }
    ],
    weekRows: [
      for (final w in manifest)
        {'week_start': w, 'days': grouped.byWeek[w], 'updated_at': kSchedWeekFixtureUpdatedAt},
    ],
    manifest: manifest,
  );
}

/// Runs the real FULL week-row restore of [bundle] for [userId] and asserts the plan row was applied.
Future<void> restorePlanFromBundle(
  String userId,
  Map<String, dynamic> bundle, {
  Set<String>? deletedTemplateIds,
}) async {
  final rows = schedWeekRowsFromBundle(bundle);
  // The week-row restore re-checks the live owner at every write (the deleted bundle path did not); a test with no
  // Supabase session resolves no owner, so the owner is [userId] for the call unless the test already set one.
  await HiveService.instance.workoutBox.delete(SchedWeekRows.manifestKey);
  final previous = HiveUserSession.debugCurrentUidResolverForTests;
  HiveUserSession.debugCurrentUidResolverForTests = previous ?? () => userId;
  try {
    await SyncService.instance.restoreScheduleWeeksForTest(userId,
        full: true,
        preFetchedDeletedTemplateIds: deletedTemplateIds,
        preFetchedPlanRows: rows.planRows,
        preFetchedWeekRows: rows.weekRows);
  } finally {
    HiveUserSession.debugCurrentUidResolverForTests = previous;
  }
  expect(SchedWeekRows.readManifest(HiveService.instance.workoutBox), rows.manifest,
      reason: 'the plan row was applied, so the week merge ran');
}
