// OI-530 Landing B — the week-row push (docs/plans/oi530-per-day-schedule-sync.md 5.3, section 7 "Push" and
// "Partial failure"). Drives the REAL `_syncWorkoutPlan` through `pushWorkoutPlanForSyncDomain` against the stub
// PostgREST server and reads what it sent.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import 'sync_domain_skip_harness.dart';

Map<String, dynamic> _day(String date, {String status = 'planned', String name = 'Push'}) => {
      'date': date,
      'type': 'workout',
      'status': status,
      'workout_name': name,
      'exercises': [
        {'name': '$name lift'}
      ],
    };

/// Two weeks: Mon 2026-11-16 (two days) and Mon 2026-11-23 (one day).
Future<void> _seed() async {
  final wb = HiveService.instance.workoutBox;
  await wb.put('current_plan', {'phase': 1});
  await MigratedKey.write('plan_start_date', '2026-11-16');
  await MigratedKey.write('plan_end_date', '2026-12-13');
  await wb.put('schedule_2026-11-17', _day('2026-11-17'));
  await wb.put('schedule_2026-11-19', _day('2026-11-19', name: 'Pull'));
  await wb.put('schedule_2026-11-24', _day('2026-11-24', name: 'Legs'));
}

Future<void> _push() => SyncService.instance.pushWorkoutPlanForSyncDomain();

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
    // One stub server serves every test in this file: start each from an empty request log and no failure hook.
    h.server
      ..clear()
      ..writeFailers.clear();
    await HiveService.instance.configBox.delete('enable_sched_week_push');
  });
  tearDown(h.tearDown);

  Future<void> enable() => HiveService.instance.configBox.put('enable_sched_week_push', true);

  List<String> weeksSent() =>
      [for (final r in h.server.writesTo('user_schedule_weeks')) for (final row in r.rows) row['week_start'] as String];

  test('switch OFF: no week or plan-row request, and no new Hive key (byte-identical to today)', () async {
    await _seed();
    final keysBefore = HiveService.instance.workoutBox.keys.toSet();
    await _push();
    expect(h.server.writesTo('user_progress'), hasLength(1), reason: 'the bundle push is unchanged');
    expect(h.server.writesTo('user_schedule_weeks'), isEmpty);
    expect(h.server.writesTo('user_workout_plan'), isEmpty);
    final added = HiveService.instance.workoutBox.keys.toSet().difference(keysBefore);
    expect(added, {SyncSkipDomain.plan.indexKey},
        reason: 'only the existing bundle skip index may appear; no week index, manifest or keys index');
  });

  test('switch ON: the first pass sends every week once and the plan row with the manifest; a second pass sends '
      'nothing', () async {
    await _seed();
    await enable();
    await _push();
    expect(weeksSent()..sort(), ['2026-11-16', '2026-11-23']);
    final week16 = h.server.writesTo('user_schedule_weeks')
        .expand((r) => r.rows)
        .singleWhere((row) => row['week_start'] == '2026-11-16');
    expect((week16['days'] as Map).keys.toSet(), {'schedule_2026-11-17', 'schedule_2026-11-19'});
    expect(week16.containsKey('updated_at'), isFalse, reason: 'the server stamps updated_at; the client never sends it');
    final plan = h.server.writesTo('user_workout_plan').single.rows.single;
    expect(plan['weeks'], ['2026-11-16', '2026-11-23']);
    expect(plan['plan'], {'phase': 1});
    expect(plan['plan_start_date'], '2026-11-16');
    expect(plan['plan_end_date'], '2026-12-13');
    expect(h.server.writesTo('user_progress'), hasLength(1), reason: 'dual write: the bundle still goes');

    final wb = HiveService.instance.workoutBox;
    expect(SchedWeekRows.readManifest(wb), ['2026-11-16', '2026-11-23'],
        reason: 'the confirmed manifest is stored, so its own echo is not new on the next launch pull');
    expect(SchedWeekRows.readKeysIndex(wb), {
      '2026-11-16': ['schedule_2026-11-17', 'schedule_2026-11-19'],
      '2026-11-23': ['schedule_2026-11-24'],
    });

    h.server.clear();
    await _push();
    expect(h.server.writesTo('user_schedule_weeks'), isEmpty);
    expect(h.server.writesTo('user_workout_plan'), isEmpty);
  });

  test('a one-day change sends that one week and NOT the plan row (plan, window and manifest unchanged)', () async {
    await _seed();
    await enable();
    await _push();
    h.server.clear();
    await HiveService.instance.workoutBox.put('schedule_2026-11-24', _day('2026-11-24', status: 'completed', name: 'Legs'));
    await _push();
    expect(weeksSent(), ['2026-11-23']);
    expect(h.server.writesTo('user_workout_plan'), isEmpty);
  });

  test('a week that loses all its local keys is not pushed; it leaves the manifest and the plan row is re-sent',
      () async {
    await _seed();
    await enable();
    await _push();
    h.server.clear();
    await HiveService.instance.workoutBox.delete('schedule_2026-11-24');
    await _push();
    expect(h.server.writesTo('user_schedule_weeks'), isEmpty);
    expect(h.server.writesTo('user_workout_plan').single.rows.single['weeks'], ['2026-11-16']);
    final wb = HiveService.instance.workoutBox;
    expect(SchedWeekRows.readManifest(wb), ['2026-11-16']);
    expect(SchedWeekRows.readKeysIndex(wb).keys, ['2026-11-16'],
        reason: 'the keys index is pruned against the stored manifest');
  });

  test('a day added in a new week sends that week and the plan row with the longer manifest', () async {
    await _seed();
    await enable();
    await _push();
    h.server.clear();
    await HiveService.instance.workoutBox.put('schedule_2026-12-01', _day('2026-12-01'));
    await _push();
    expect(weeksSent(), ['2026-11-30']);
    expect(h.server.writesTo('user_workout_plan').single.rows.single['weeks'],
        ['2026-11-16', '2026-11-23', '2026-11-30']);
  });

  test('partial failure: one week upsert fails -> no plan-row push this pass; the next pass retries both', () async {
    await _seed();
    await enable();
    h.server.writeFailers['user_schedule_weeks'] = (r) =>
        r.rows.any((row) => row['week_start'] == '2026-11-23') ? {'code': '57014', 'message': 'stub timeout'} : null;
    await _push();
    expect(h.server.writesTo('user_workout_plan'), isEmpty,
        reason: 'the manifest must never list a week the cloud does not hold in its new form');
    expect(SchedWeekRows.readManifest(HiveService.instance.workoutBox), isNull);

    h.server
      ..clear()
      ..writeFailers.remove('user_schedule_weeks');
    await _push();
    expect(weeksSent(), ['2026-11-23'], reason: 'the confirmed week is skipped, the failed one retried');
    expect(h.server.writesTo('user_workout_plan').single.rows.single['weeks'], ['2026-11-16', '2026-11-23']);
  });

  test('a schedule key whose date does not round-trip (schedule_2026-02-30) is never grouped or listed', () async {
    await _seed();
    await HiveService.instance.workoutBox.put('schedule_2026-02-30', _day('2026-02-30'));
    await enable();
    await _push();
    expect(weeksSent()..sort(), ['2026-11-16', '2026-11-23']);
    expect(h.server.writesTo('user_workout_plan').single.rows.single['weeks'], ['2026-11-16', '2026-11-23']);
  });

  test('timing pin (round 5 P0, OI-189): with the switch ON, the syncWorkoutData fan-out sends NO week row and NO '
      'plan row; a fresh device that generated a local plan before its restore cannot overwrite the cloud copy',
      () async {
    // The state generateAndSchedule leaves on a fresh device (a plan and its schedule rows), then the fan-out it fires.
    await _seed();
    await enable();
    await SyncService.instance.syncWorkoutDataNow();
    expect(h.server.writesTo('user_schedule_weeks'), isEmpty);
    expect(h.server.writesTo('user_workout_plan'), isEmpty);
    expect(h.server.writesTo('user_progress'), isEmpty, reason: 'the bundle push is not in the fan-out either (OI-189)');
  });

  test('the week kill switch (disable_sched_week_hash_skip) re-sends every week each pass', () async {
    await _seed();
    await enable();
    await _push();
    h.server.clear();
    await HiveService.instance.configBox.put('disable_sched_week_hash_skip', true);
    try {
      await _push();
      expect(weeksSent()..sort(), ['2026-11-16', '2026-11-23']);
    } finally {
      await HiveService.instance.configBox.delete('disable_sched_week_hash_skip');
    }
  });
}
