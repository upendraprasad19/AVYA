// Gate 9 contract: schedule_week_sync_state (OI-530 Landing B, docs/plans/oi530-per-day-schedule-sync.md 5.3-5.5).
//
// The four workoutBox keys of SchedWeekRows: the push writes the manifest and the keys index; the restore writes the
// manifest, the keys index and both watermarks, and the NEXT launch pull reads the watermark back as its
// `updated_at=gte.` bound; SyncSkipIndex.clearAll deletes all four. Behavioural (write -> read) against the stub
// PostgREST server. The wider behaviour (parity, fallback, catch-up, ghost days) is in
// test/sync/sched_week_restore_test.dart.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart' show kTestUserId;
import '../sync/sync_domain_skip_harness.dart';

Map<String, dynamic> _day(String date) => {
      'date': date,
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'Push',
      'exercises': [
        {'name': 'Push lift'}
      ],
    };

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..writeFailers.clear()
      ..pagedTables.clear()
      ..pagedErrors.clear();
    // The Landing B switches are gone (OI-530 Landing C); a stored value is inert, so both are stored false here.
    final cb = HiveService.instance.configBox;
    await cb.put('enable_sched_week_push', false);
    await cb.put('enable_sched_week_restore', false);
  });
  tearDown(h.tearDown);

  final wb = () => HiveService.instance.workoutBox;
  const newest = '2026-11-20T10:30:00.000Z';

  void seedCloud() {
    h.server.pagedTables['user_schedule_weeks'] = [
      {
        'user_id': kTestUserId,
        'week_start': '2026-11-16',
        'days': {'schedule_2026-11-17': _day('2026-11-17')},
        'updated_at': '2026-11-20T10:00:00.000Z',
      },
      {
        'user_id': kTestUserId,
        'week_start': '2026-11-23',
        'days': {'schedule_2026-11-24': _day('2026-11-24')},
        'updated_at': newest,
      },
    ];
    h.server.pagedTables['user_workout_plan'] = [
      {
        'user_id': kTestUserId,
        'plan': {'phase': 1},
        'plan_start_date': '2026-11-16',
        'plan_end_date': '2026-12-13',
        'weeks': ['2026-11-16', '2026-11-23'],
        'updated_at': '2026-11-20T10:20:00.000Z',
      }
    ];
  }

  test('restore writes the manifest, the keys index and both watermarks; the next launch pull reads the week '
      'watermark back as its gte bound (minus the 2-minute overlap)', () async {
    seedCloud();
    await SyncService.instance.restoreScheduleWeeksForTest(kTestUserId, full: true);
    expect(SchedWeekRows.readManifest(wb()), ['2026-11-16', '2026-11-23']);
    expect(SchedWeekRows.readKeysIndex(wb()), {
      '2026-11-16': ['schedule_2026-11-17'],
      '2026-11-23': ['schedule_2026-11-24'],
    });
    expect(wb().get(SchedWeekRows.weeksWatermarkKey), newest);
    expect(wb().get(SchedWeekRows.planWatermarkKey), '2026-11-20T10:20:00.000Z');

    h.server.clear();
    await SyncService.instance.restoreScheduleWeeksForTest(kTestUserId, full: false);
    final weekRead = h.server.requests.firstWhere((r) => r.method == 'GET' && r.table == 'user_schedule_weeks');
    expect(weekRead.queryAll['updated_at'], contains('gte.2026-11-20T10:28:00.000Z'),
        reason: 'the stored watermark (10:30) minus the 2-minute overlap bounds the launch read');
  });

  test('the push writes the manifest and keys index the restore reads; clearAll deletes all four keys', () async {
    await wb().put('current_plan', {'phase': 1});
    await wb().put('schedule_2026-11-17', _day('2026-11-17'));
    await SyncService.instance.pushWorkoutPlanForSyncDomain();
    expect(SchedWeekRows.readManifest(wb()), ['2026-11-16']);
    expect(SchedWeekRows.readKeysIndex(wb()), {
      '2026-11-16': ['schedule_2026-11-17'],
    });

    seedCloud();
    await SyncService.instance.restoreScheduleWeeksForTest(kTestUserId, full: true);
    for (final k in SchedWeekRows.resetKeys) {
      expect(wb().containsKey(k), isTrue, reason: '$k is written by the push or the restore');
    }
    final result = await SyncSkipIndex.clearAll((box) => switch (box) {
          SyncSkipBox.workout => HiveService.instance.workoutBox,
          SyncSkipBox.nutrition => HiveService.instance.nutritionBox,
          SyncSkipBox.health => HiveService.instance.healthBox,
          SyncSkipBox.custom => HiveService.instance.customBox,
        });
    expect(result.allSucceeded, isTrue);
    for (final k in SchedWeekRows.resetKeys) {
      expect(wb().containsKey(k), isFalse, reason: 'clearAll must reset $k so a sync_epoch bump re-pulls every week');
    }
  });
}
