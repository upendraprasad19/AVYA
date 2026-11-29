// OI-530 — the week-row push (docs/plans/oi530-per-day-schedule-sync.md 5.3, section 7 "Push" and "Partial
// failure"; Landing C, docs/plans/oi530-landing-c-flip.md 3.1-3.3: the only plan push, no switch, no bundle, and the
// plan row goes even while a week keeps failing). Drives the REAL `_syncWorkoutPlan` through
// `pushWorkoutPlanForSyncDomain` against the stub PostgREST server and reads what it sent.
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
    // The Landing B switch is gone; a test device may still store it. Every test here runs with it stored `false`
    // (round 4 P2-7: inert).
    await HiveService.instance.configBox.put('enable_sched_week_push', false);
  });
  tearDown(h.tearDown);

  List<String> weeksSent() =>
      [for (final r in h.server.writesTo('user_schedule_weeks')) for (final row in r.rows) row['week_start'] as String];

  test('the plan bundle is never sent: no user_progress request, no bundle skip index (Landing C)', () async {
    await _seed();
    final keysBefore = HiveService.instance.workoutBox.keys.toSet();
    await _push();
    expect(h.server.writesTo('user_progress'), isEmpty, reason: 'the plan_json upsert is deleted');
    expect(h.server.requests.where((r) => r.table == 'user_progress'), isEmpty);
    expect(weeksSent()..sort(), ['2026-11-16', '2026-11-23'], reason: 'a stored enable_sched_week_push=false is inert');
    final added = HiveService.instance.workoutBox.keys.toSet().difference(keysBefore);
    expect(added.contains(SyncSkipDomain.plan.indexKey), isFalse, reason: 'the bundle skip index has no writer');
  });

  test('the first pass sends every week once and the plan row with the manifest; a second pass sends '
      'nothing', () async {
    await _seed();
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
    expect(h.server.writesTo('user_progress'), isEmpty, reason: 'no bundle (Landing C)');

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
    await _push();
    h.server.clear();
    await HiveService.instance.workoutBox.put('schedule_2026-12-01', _day('2026-12-01'));
    await _push();
    expect(weeksSent(), ['2026-11-30']);
    expect(h.server.writesTo('user_workout_plan').single.rows.single['weeks'],
        ['2026-11-16', '2026-11-23', '2026-11-30']);
  });

  test('partial failure with NO stored manifest (first launch of the build, after clearAll / sign-out): one week '
      'fails -> no plan-row push this pass (the cloud listing is unknown); the next pass retries both', () async {
    await _seed();
    h.server.writeFailers['user_schedule_weeks'] = (r) =>
        r.rows.any((row) => row['week_start'] == '2026-11-23') ? {'code': '57014', 'message': 'stub timeout'} : null;
    await _push();
    expect(h.server.writesTo('user_workout_plan'), isEmpty,
        reason: 'with no stored manifest a partial manifest could hide a week the backfill holds (round 1 P1-1)');
    expect(SchedWeekRows.readManifest(HiveService.instance.workoutBox), isNull);

    h.server
      ..clear()
      ..writeFailers.remove('user_schedule_weeks');
    await _push();
    expect(weeksSent(), ['2026-11-23'], reason: 'the confirmed week is skipped, the failed one retried');
    expect(h.server.writesTo('user_workout_plan').single.rows.single['weeks'], ['2026-11-16', '2026-11-23']);
  });

  test('plan-row rule (Landing C 3.1): with a stored manifest, a week that keeps failing never holds the plan row '
      'back; a listed failing week stays listed, a NEW failing week is left out until it confirms', () async {
    await _seed();
    await _push(); // confirms both weeks and stores the manifest
    final wb = HiveService.instance.workoutBox;
    expect(SchedWeekRows.readManifest(wb), ['2026-11-16', '2026-11-23']);

    // Week 23 keeps failing, a NEW week (Mon 2026-11-30) fails too, while the window moves on every pass.
    h.server.writeFailers['user_schedule_weeks'] = (r) => r.rows
            .any((row) => row['week_start'] == '2026-11-23' || row['week_start'] == '2026-11-30')
        ? {'code': '57014', 'message': 'stub timeout'}
        : null;
    for (final end in ['2026-12-20', '2026-12-27']) {
      h.server.clear();
      await wb.put('schedule_2026-11-24', _day('2026-11-24', status: 'completed', name: 'Legs'));
      await wb.put('schedule_2026-12-01', _day('2026-12-01', name: 'Upper $end'));
      await MigratedKey.write('plan_end_date', end);
      await _push();
      final plan = h.server.writesTo('user_workout_plan').single.rows.single;
      expect(plan['plan_end_date'], end, reason: 'the window edit reaches the cloud although a week failed');
      expect(plan['weeks'], ['2026-11-16', '2026-11-23'],
          reason: 'week 23 was listed (the cloud holds its previous version); week 30 is new and not held yet');
    }

    h.server
      ..clear()
      ..writeFailers.remove('user_schedule_weeks');
    await _push();
    expect(weeksSent()..sort(), ['2026-11-23', '2026-11-30']);
    expect(h.server.writesTo('user_workout_plan').single.rows.single['weeks'], ['2026-11-16', '2026-11-23', '2026-11-30']);
    expect(SchedWeekRows.readManifest(wb), ['2026-11-16', '2026-11-23', '2026-11-30']);
  });

  test('a schedule key whose date does not round-trip (schedule_2026-02-30) is never grouped or listed', () async {
    await _seed();
    await HiveService.instance.workoutBox.put('schedule_2026-02-30', _day('2026-02-30'));
    await _push();
    expect(weeksSent()..sort(), ['2026-11-16', '2026-11-23']);
    expect(h.server.writesTo('user_workout_plan').single.rows.single['weeks'], ['2026-11-16', '2026-11-23']);
  });

  test('timing pin (round 5 P0, OI-189): the syncWorkoutData fan-out sends NO week row and NO '
      'plan row; a fresh device that generated a local plan before its restore cannot overwrite the cloud copy',
      () async {
    // The state generateAndSchedule leaves on a fresh device (a plan and its schedule rows), then the fan-out it fires.
    await _seed();
    await SyncService.instance.syncWorkoutDataNow();
    expect(h.server.writesTo('user_schedule_weeks'), isEmpty);
    expect(h.server.writesTo('user_workout_plan'), isEmpty);
    expect(h.server.writesTo('user_progress'), isEmpty, reason: 'the bundle push is not in the fan-out either (OI-189)');
  });

  test('the week kill switch (disable_sched_week_hash_skip) re-sends every week each pass', () async {
    await _seed();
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
