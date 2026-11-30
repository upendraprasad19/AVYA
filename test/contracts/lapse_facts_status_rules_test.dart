// `WorkoutScheduleReadService.lapseFacts().missedInPhase`: which past days of
// the current plan window count as missed. It feeds the coach snapshot's
// `plan_status.missed_days_in_phase` (ai_snapshot_builder `_getPlanStatus`).
//
// Written for the B-pass of the pause / Travel Mode removal (ADR-0023,
// 2026-11-30, seat A2): the removal edited this walk and no test pinned its
// status rules (deleting the `completed` skip reddened nothing).
//
// The rule, one row per status:
//   counted as missed:  planned, skipped, and a leftover row with a removed
//                       status word (paused, travel: an unknown status is a
//                       day that was due and not done);
//   not counted:        completed, a rest day (by type or by status), `off`,
//                       moved, dropped, a pre-onboarding placeholder, a day
//                       with no row, today, any day before the plan start.
//
// Clock pinned to Thu 2026-11-12 10:00 IST so the fixtures are date-literal.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    setTestClockTo(DateTime.utc(2026, 11, 12, 4, 30)); // Thu 12 Nov, 10:00 IST
    await MigratedKey.write(
        'plan_start_date', DateTime(2026, 11, 2).toIso8601String());
  });

  tearDown(() async {
    resetTestClock();
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tempDir);
  });

  Future<void> row(String date, Map<String, dynamic> fields) =>
      HiveService.instance.workoutBox.put('schedule_$date', {
        'date': date,
        'type': 'workout',
        'workout_name': 'Push',
        ...fields,
      });

  int missed() => WorkoutScheduleReadService.instance.lapseFacts().missedInPhase;

  test('no row in the window: nothing is missed', () {
    expect(missed(), 0);
  });

  // One test per status, so a wrong rule names itself.
  final cases = <String, (Map<String, dynamic>, int)>{
    'planned': ({'status': 'planned'}, 1),
    'skipped': ({'status': 'skipped'}, 1),
    'a leftover paused row (ADR-0023)': ({'status': 'paused'}, 1),
    'a leftover travel row (ADR-0023)': ({'status': 'travel'}, 1),
    'completed': ({'status': 'completed'}, 0),
    'rest by type': ({'type': 'rest', 'status': 'rest'}, 0),
    'rest by status only': ({'status': 'rest'}, 0),
    'off': ({'type': 'off', 'status': 'planned'}, 0),
    'moved': ({'status': 'moved', 'moved_to': '2026-11-06'}, 0),
    'dropped': ({'status': 'dropped'}, 0),
    'pre-onboarding placeholder': (
      {'status': 'planned', 'reason': 'pre_onboarding'},
      0
    ),
  };
  cases.forEach((name, c) {
    test('a past "$name" day counts ${c.$2}', () async {
      await row('2026-11-04', c.$1);
      expect(missed(), c.$2);
    });
  });

  test('today and the days before the plan start are never counted',
      () async {
    await row('2026-11-12', {'status': 'planned'}); // today
    await row('2026-11-01', {'status': 'planned'}); // the day before the start
    expect(missed(), 0);
    // The first day of the window and yesterday both count.
    await row('2026-11-02', {'status': 'planned'});
    await row('2026-11-11', {'status': 'planned'});
    expect(missed(), 2);
  });

  test('a mixed week adds up: 4 missed of 9 rows', () async {
    await row('2026-11-02', {'status': 'completed'});
    await row('2026-11-03', {'status': 'planned'});
    await row('2026-11-04', {'type': 'rest', 'status': 'rest'});
    await row('2026-11-05', {'status': 'moved', 'moved_to': '2026-11-06'});
    await row('2026-11-06', {'status': 'dropped'});
    await row('2026-11-07', {'status': 'paused'});
    await row('2026-11-08', {'status': 'travel'});
    await row('2026-11-09', {'status': 'skipped'});
    await row('2026-11-10', {'status': 'completed'});
    expect(missed(), 4);
  });
}
