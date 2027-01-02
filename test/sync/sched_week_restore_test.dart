// OI-530 — restore and launch pull from week rows (docs/plans/oi530-per-day-schedule-sync.md 5.4, 5.5 and section 7;
// Landing C, docs/plans/oi530-landing-c-flip.md: the week rows are the only path, the switches and the plan bundle are
// gone). Drives the REAL `_restoreScheduleWeeks` / the sync-domain restore / `_pushScheduleWeeks` against the stub
// PostgREST server, whose `pagedTables` answer with real filter, order and range semantics.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';

import '../helpers/hive_test_setup.dart' show kTestUserId;
import '../helpers/sync_stub_server.dart' show StubReadReply;
import 'sync_domain_skip_harness.dart';

const _ghostTemplate = 'tmpl_11111111-1111-4111-8111-111111111111';
const _deleted = {'11111111-1111-4111-8111-111111111111'};

Map<String, dynamic> _day(String date, {String status = 'planned', String name = 'Push', int? arrangedAt, String? tmpl}) =>
    {
      'date': date,
      'type': 'workout',
      'status': status,
      'workout_name': name,
      'exercises': [
        {'name': '$name lift', 'sets': 3}
      ],
      if (arrangedAt != null) 'is_swapped': true,
      if (arrangedAt != null) 'arranged_at_ms': arrangedAt,
      if (tmpl != null) 'template_id': tmpl,
    };

/// [weeks] IST weeks from Monday [firstMonday], Mon-Fri each; past days completed. One ghost day in week 3.
Map<String, dynamic> _fixture(String firstMonday, int weeks) {
  final out = <String, dynamic>{};
  for (var w = 0; w < weeks; w++) {
    final monday = DaySwapRules.addDays(firstMonday, 7 * w);
    for (var d = 0; d < 5; d++) {
      final date = DaySwapRules.addDays(monday, d);
      out['schedule_$date'] = _day(date,
          status: w < weeks - 2 ? 'completed' : 'planned',
          name: ['Push', 'Pull', 'Legs', 'Upper', 'Lower'][d],
          tmpl: (w == 3 && d == 2) ? _ghostTemplate : null);
    }
  }
  return out;
}

const _plan = {'phase': 2, 'name': 'Strength'};

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..writeFailers.clear()
      ..pagedTables.clear()
      ..pagedErrors.clear();
    // Landing C (plan 7, round 4 P2-7): the Landing B switches are gone. A test device may still hold them; every
    // test in this file runs with both stored as `false`, so each one also shows they are inert.
    await HiveService.instance.configBox.put('enable_sched_week_restore', false);
    await HiveService.instance.configBox.put('enable_sched_week_push', false);
  });
  tearDown(h.tearDown);

  final wb = () => HiveService.instance.workoutBox;
  var clock = 0;
  // 10 minutes apart, so the 2-minute overlap re-reads only the newest row (as on a real account, where weeks change
  // days apart).
  String stamp() => DateTime.utc(2026, 11, 20, 10).add(Duration(minutes: 10 * clock++)).toIso8601String();

  /// Cloud state: week rows (one per IST week of [schedules]) and the plan row listing [manifest] (default: every
  /// week). Each row gets a distinct, increasing updated_at.
  void seedCloud(Map<String, dynamic> schedules, {List<String>? manifest, String? start, String? end}) {
    final grouped = SchedWeekRows.groupByWeek(schedules).byWeek;
    h.server.pagedTables['user_schedule_weeks'] = [
      for (final e in grouped.entries)
        {'user_id': kTestUserId, 'week_start': e.key, 'days': e.value, 'updated_at': stamp()},
    ];
    h.server.pagedTables['user_workout_plan'] = [
      {
        'user_id': kTestUserId,
        'plan': _plan,
        'plan_start_date': start ?? '2026-11-02',
        'plan_end_date': end ?? '2026-11-29',
        'weeks': manifest ?? (grouped.keys.toList()..sort()),
        'updated_at': stamp(),
      }
    ];
  }

  void upsertCloudWeek(String weekStart, Map<String, dynamic> days) {
    final rows = h.server.pagedTables['user_schedule_weeks']!..removeWhere((r) => r['week_start'] == weekStart);
    rows.add({'user_id': kTestUserId, 'week_start': weekStart, 'days': days, 'updated_at': stamp()});
  }

  void setCloudManifest(List<String> manifest) {
    final row = h.server.pagedTables['user_workout_plan']!.single;
    row['weeks'] = manifest;
    row['updated_at'] = stamp();
  }

  Map<String, Object?> localSchedule() => {
        for (final k in wb().keys)
          if (k is String && k.startsWith('schedule_')) k: wb().get(k),
      };

  Future<void> resetLocal(Map<String, dynamic> local) async {
    for (final k in wb().keys.toList()) {
      if (k is String && (k.startsWith('schedule_') || k.startsWith('sync_') || SchedWeekRows.resetKeys.contains(k))) {
        await wb().delete(k);
      }
    }
    await wb().delete('current_plan');
    await MigratedKey.delete('plan_start_date');
    await MigratedKey.delete('plan_end_date');
    for (final e in local.entries) {
      await wb().put(e.key, e.value);
    }
  }

  List<StubRequestView> weekReads() => [
        for (final r in h.server.requests)
          if (r.method == 'GET' && r.table == 'user_schedule_weeks') StubRequestView(r.queryAll),
      ];

  Future<void> launch() => SyncService.instance.restoreScheduleWeeksForTest(kTestUserId, full: false);
  Future<void> fullRestore() => SyncService.instance
      .restoreScheduleWeeksForTest(kTestUserId, full: true, preFetchedDeletedTemplateIds: _deleted);

  // Landing B's parity test compared this path with the plan-bundle restore on the same input (green on CI at main
  // 273b5f06); Landing C deleted the bundle path, so the same fixture now pins the merge rules it checked, explicitly.
  test('two-year fixture: from an empty device every cloud day except the ghost day lands verbatim; over a mixed local '
      'state the completed, rest-guard, newer-arrangement and ghost rules hold', () async {
    final cloud = _fixture('2024-12-02', 105);
    seedCloud(cloud);
    await resetLocal(const {});
    await fullRestore();
    expect(h.server.pagedErrors, isEmpty);
    final expected = Map<String, dynamic>.from(cloud)..remove('schedule_2024-12-25');
    expect(SyncFingerprint.canonicalJson(localSchedule()), SyncFingerprint.canonicalJson(expected),
        reason: 'every listed week arrives whole; the ghost day stays out');
    expect([MigratedKey.read<String>('plan_start_date'), MigratedKey.read<String>('plan_end_date')],
        ['2026-11-02', '2026-11-29']);
    expect(wb().get('current_plan'), _plan);

    await resetLocal({
      // a local completion of a day the cloud still has planned (completed preserve)
      'schedule_2026-11-24': _day('2026-11-24', status: 'completed', name: 'Pull'),
      // a local rest row the cloud has as a workout (L1 rest guard)
      'schedule_2026-11-26': {'date': '2026-11-26', 'type': 'rest', 'status': 'rest'},
      // a NEWER local arrangement of one week (L3: local wins the week)
      'schedule_2026-11-17': _day('2026-11-17', name: 'Legs', arrangedAt: 9000),
      'schedule_2026-11-19': _day('2026-11-19', name: 'Push', arrangedAt: 9000),
    });
    await fullRestore();
    expect((wb().get('schedule_2026-11-24') as Map)['status'], 'completed');
    expect((wb().get('schedule_2026-11-26') as Map)['type'], 'rest');
    expect((wb().get('schedule_2026-11-17') as Map)['workout_name'], 'Legs');
    expect((wb().get('schedule_2026-11-19') as Map)['workout_name'], 'Push');
    expect(localSchedule().containsKey('schedule_2024-12-25'), isFalse, reason: 'the ghost day stays out');
    expect(wb().get('schedule_2026-11-25'), cloud['schedule_2026-11-25'], reason: 'an untouched day lands verbatim');
  });

  test('sync-domain restore (round 1 P1-2): a FULL week-row restore that never reads the plan bundle', () async {
    seedCloud(_fixture('2026-11-02', 2));
    h.server.getResponders['user_progress'] = (_) => [
          {
            'user_id': kTestUserId,
            'plan_json': {
              'plan': {'phase': 9},
              'schedules': {'schedule_2026-01-05': _day('2026-01-05')},
            },
          }
        ];
    // A stale watermark that an incremental pull would honour.
    await wb().put(SchedWeekRows.weeksWatermarkKey, DateTime.utc(2030).toIso8601String());
    await wb().put(SchedWeekRows.planWatermarkKey, DateTime.utc(2030).toIso8601String());
    h.server.clear();
    await SyncService.instance.restoreWorkoutPlanForSyncDomain();
    expect(localSchedule().keys.toSet(), _fixture('2026-11-02', 2).keys.toSet());
    expect(wb().get('current_plan'), _plan);
    expect(h.server.requests.where((r) => r.table == 'user_progress'), isEmpty, reason: 'the bundle is never read');
    expect(weekReads(), isNotEmpty);
    expect(weekReads().every((r) => !r.hasKey('updated_at')), isTrue, reason: 'full: no watermark bound');
  });

  test('failure scope (round 4 P2-3): a failed plan-row read reports restore_workout_plan, never throws', () async {
    h.server.readReplies['user_workout_plan'] = const StubReadReply(500, {'message': 'stub', 'code': 'XX000'});
    addTearDown(h.server.readReplies.clear);
    final failures = <String>{};
    await RestoreFailureCollector.run(failures, () => SyncService.instance.restoreWorkoutPlanForSyncDomain());
    expect(failures, contains('restore_workout_plan'));
    expect(kStreakCriticalRestoreOpTypes, contains('restore_workout_plan'),
        reason: 'so the restore marker stays closed on this failure');
  });

  test('a swap inside one week arrives atomically: both days change together on the other device', () async {
    await resetLocal({
      'schedule_2026-11-17': _day('2026-11-17', name: 'Push', arrangedAt: 1000),
      'schedule_2026-11-19': _day('2026-11-19', name: 'Pull', arrangedAt: 1000),
    });
    seedCloud({
      'schedule_2026-11-17': _day('2026-11-17', name: 'Pull', arrangedAt: 2000),
      'schedule_2026-11-19': _day('2026-11-19', name: 'Push', arrangedAt: 2000),
    });
    await fullRestore();
    expect((wb().get('schedule_2026-11-17') as Map)['workout_name'], 'Pull');
    expect((wb().get('schedule_2026-11-19') as Map)['workout_name'], 'Push');
  });

  test('a week the manifest does not list is ignored; a listed week with no row merges nothing', () async {
    seedCloud(_fixture('2026-11-02', 2), manifest: ['2026-11-02', '2026-11-16']);
    await fullRestore();
    expect(localSchedule().keys.every((k) => k.compareTo('schedule_2026-11-09') < 0), isTrue,
        reason: 'week 2026-11-09 has a row but is not listed');
    expect(localSchedule(), isNotEmpty);
  });

  test('launch pull: a no-change launch merges nothing and makes no catch-up request; the overlap re-reads the newest '
      'week and the per-week skip makes it a no-op', () async {
    seedCloud(_fixture('2026-11-02', 3));
    await fullRestore();
    final before = SyncFingerprint.canonicalJson(localSchedule());
    h.server.clear();
    await launch();
    final reads = weekReads();
    expect(reads, hasLength(1), reason: 'only the incremental read; no catch-up `in` read');
    expect(reads.single.has('updated_at', 'gte.'), isTrue);
    expect(SyncFingerprint.canonicalJson(localSchedule()), before);
    expect(h.server.pagedErrors, isEmpty);
  });

  test('launch pull: a changed week arrives through the watermark; the 2-minute overlap is sent as a UTC Z bound',
      () async {
    seedCloud(_fixture('2026-11-02', 2));
    await fullRestore();
    final wm = wb().get(SchedWeekRows.weeksWatermarkKey) as String;
    // A day added to an existing week (a merge never deletes; a cloud `completed` over a local `planned` day with
    // exercises keeps the local row under today's mergeScheduleEntry rule, so a NEW day is the observable change).
    upsertCloudWeek('2026-11-09', {..._fixture('2026-11-09', 1), 'schedule_2026-11-14': _day('2026-11-14', name: 'Extra')});
    h.server.clear();
    await launch();
    expect((wb().get('schedule_2026-11-14') as Map)['workout_name'], 'Extra');
    final bound = weekReads().first.value('updated_at')!.substring('gte.'.length);
    expect(bound.endsWith('Z'), isTrue);
    expect(DateTime.parse(wm).difference(DateTime.parse(bound)), const Duration(minutes: 2));
    expect(DateTime.parse(wb().get(SchedWeekRows.weeksWatermarkKey) as String).isAfter(DateTime.parse(wm)), isTrue);
  });

  test('1000-row fallback: exactly 1000 incremental rows (a shared backfill stamp) switch to the full pull; no row is '
      'skipped, including a week cut off at row 1001 that this device had already confirmed', () async {
    // 1001 weeks restored and confirmed once (each has a keys-index entry, so the manifest catch-up cannot rescue
    // a week the incremental read cuts off).
    final rows = <Map<String, dynamic>>[];
    final manifest = <String>[];
    for (var i = 0; i < 1001; i++) {
      final ws = DaySwapRules.addDays('2000-01-03', 7 * i);
      manifest.add(ws);
      rows.add({'user_id': kTestUserId, 'week_start': ws, 'days': {'schedule_$ws': _day(ws)}, 'updated_at': stamp()});
    }
    seedCloud(const {}, manifest: manifest);
    h.server.pagedTables['user_schedule_weeks'] = rows;
    h.server.dbMaxRows = 5000;
    await fullRestore();
    expect(SchedWeekRows.readKeysIndex(wb()), hasLength(1001));
    // Every week changes under ONE shared, newer stamp (what a backfill does): the incremental read returns exactly
    // 1000 rows, ordered (updated_at, week_start), so the last week is past the limit.
    final shared = DateTime.utc(2027, 1, 1).toIso8601String();
    for (final r in rows) {
      final ws = r['week_start'] as String;
      final sat = DaySwapRules.addDays(ws, 5);
      r['days'] = {...(r['days'] as Map<String, dynamic>), 'schedule_$sat': _day(sat, name: 'Extra')};
      r['updated_at'] = shared;
    }
    h.server.clear();
    await launch();
    for (final ws in manifest) {
      expect(wb().containsKey('schedule_${DaySwapRules.addDays(ws, 5)}'), isTrue, reason: ws);
    }
  });

  test('manifest catch-up: a week row written before the manifest lists it arrives on the launch after the manifest; '
      'an interrupted catch-up is retried; a listed rowless week is fetched once, then never', () async {
    seedCloud(_fixture('2026-11-02', 1));
    await fullRestore();
    // A week row lands (and the watermark moves past it) before any manifest lists it.
    upsertCloudWeek('2026-11-09', {'schedule_2026-11-10': _day('2026-11-10')});
    await launch();
    expect(wb().containsKey('schedule_2026-11-10'), isFalse, reason: 'not listed yet: ignored');
    // The manifest now lists it plus a week with no row at all.
    setCloudManifest(['2026-11-02', '2026-11-09', '2026-11-16']);
    h.server.readReplies['user_schedule_weeks'] = const StubReadReply(500, {'message': 'stub'});
    try {
      await launch();
    } catch (_) {}
    h.server.readReplies.remove('user_schedule_weeks');
    expect(wb().containsKey('schedule_2026-11-10'), isFalse, reason: 'the catch-up failed this launch');
    await launch();
    expect(wb().containsKey('schedule_2026-11-10'), isTrue, reason: 'retried and merged on the next launch');
    expect(SchedWeekRows.readKeysIndex(wb())['2026-11-16'], isEmpty, reason: 'rowless listed week: empty entry');
    h.server.clear();
    await launch();
    expect(weekReads().where((r) => r.hasKey('week_start')), isEmpty, reason: 'no catch-up read any more');
  });

  test('ghost day: a restored week containing a ghost day, and a week of ONLY ghost days, make no catch-up read on the '
      'next launch', () async {
    seedCloud({
      ..._fixture('2026-11-02', 1),
      'schedule_2026-11-11': _day('2026-11-11', tmpl: _ghostTemplate),
    });
    await fullRestore();
    expect(SchedWeekRows.readKeysIndex(wb())['2026-11-09'], isEmpty, reason: 'all-ghost week: empty entry');
    h.server.clear();
    await launch();
    expect(weekReads().where((r) => r.hasKey('week_start')), isEmpty);
  });

  test('self-heal: one locally deleted row of a confirmed week refetches that week only', () async {
    seedCloud(_fixture('2026-11-02', 3));
    await fullRestore();
    await wb().delete('schedule_2026-11-11');
    h.server.clear();
    await launch();
    expect(wb().containsKey('schedule_2026-11-11'), isTrue);
    final catchUp = weekReads().where((r) => r.hasKey('week_start')).toList();
    expect(catchUp, hasLength(1));
    expect(catchUp.single.value('week_start'), matches(RegExp(r'^in\.\("?2026-11-09"?\)$')));
  });

  test('echo: a pure restore makes the next week push send nothing; a merge that kept a local completion pushes that '
      'week', () async {
    seedCloud(_fixture('2026-11-02', 2));
    await fullRestore();
    h.server.clear();
    await SyncService.instance.pushWorkoutPlanForSyncDomain();
    expect(h.server.writesTo('user_schedule_weeks'), isEmpty);
    expect(h.server.writesTo('user_workout_plan'), isEmpty);

    await resetLocal({'schedule_2026-11-12': _day('2026-11-12', status: 'completed', name: 'Legs')});
    await fullRestore();
    h.server.clear();
    await SyncService.instance.pushWorkoutPlanForSyncDomain();
    expect([for (final r in h.server.writesTo('user_schedule_weeks')) r.rows.single['week_start']], ['2026-11-09']);
  });

  test('owner change mid-pull writes no watermark, manifest or index', () async {
    seedCloud(_fixture('2026-11-02', 2));
    h.server.beforeWrite.clear();
    // Switch the account while the week read is in flight.
    h.server.getResponders.clear();
    var switched = false;
    final rows = h.server.pagedTables.remove('user_schedule_weeks')!;
    h.server.getResponders['user_schedule_weeks'] = (r) {
      if (!switched) {
        switched = true;
        HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      }
      return rows;
    };
    await fullRestore();
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    expect(wb().containsKey(SchedWeekRows.weeksWatermarkKey), isFalse);
    expect(SyncSkipIndex.readIndex(wb(), SyncSkipDomain.schedWeek.indexKey), isEmpty);
  });

  test('launch wiring: restoreLightweightAlways runs the week pull and ignores the bundle in the user_progress row it '
      'still downloads', () async {
    seedCloud(_fixture('2026-11-02', 1));
    h.server.getResponders['user_progress'] = (_) => [
          {
            'user_id': kTestUserId,
            'plan_json': {
              'plan': _plan,
              'schedules': {'schedule_2026-01-05': _day('2026-01-05')},
            },
          }
        ];
    await SyncService.instance.restoreLightweightAlways(kTestUserId);
    expect(wb().containsKey('schedule_2026-01-05'), isFalse, reason: 'the bundle is never merged (Landing C)');
    expect(localSchedule().keys.toSet(), _fixture('2026-11-02', 1).keys.toSet());
    expect(wb().containsKey(SchedWeekRows.weeksWatermarkKey), isTrue);
    // The launch path is the INCREMENTAL pull (a full restore would ignore the watermark).
    h.server.clear();
    await SyncService.instance.restoreLightweightAlways(kTestUserId);
    expect(weekReads(), hasLength(1));
    expect(weekReads().single.has('updated_at', 'gte.'), isTrue);
  });

  test('boot heal source: scheduleWeeksBundle returns the plan row and only the listed weeks in the bundle '
      'shape, writes nothing; null without a plan row', () async {
    seedCloud(_fixture('2026-11-02', 3), manifest: ['2026-11-02', '2026-11-16'], start: '2026-11-02', end: '2026-11-29');
    final keysBefore = wb().keys.toSet();
    final bundle = await SyncService.instance.scheduleWeeksBundle(kTestUserId);
    expect(bundle!['plan'], _plan);
    expect(bundle['plan_start_date'], '2026-11-02');
    expect(bundle['plan_end_date'], '2026-11-29');
    final keys = (bundle['schedules'] as Map).keys.toSet();
    expect(keys, {
      ..._fixture('2026-11-02', 1).keys,
      ..._fixture('2026-11-16', 1).keys,
    });
    expect(wb().keys.toSet(), keysBefore);
    expect(h.server.requests.where((r) => r.isWrite), isEmpty);
    h.server.pagedTables['user_workout_plan']!.clear();
    expect(await SyncService.instance.scheduleWeeksBundle(kTestUserId), isNull);
  });

  test('boot heal wiring: reconcile takes its snapshot from scheduleWeeksBundle and never reads plan_json (source pin; '
      'the bundle-shape behaviour is the test above)', () {
    final src = File('lib/core/services/plan_integrity_reconciler.dart').readAsStringSync();
    final i = src.indexOf('final bundle = await SyncService.instance.scheduleWeeksBundle(userId);');
    expect(i, greaterThan(0));
    expect(src.contains("select('plan_json')"), isFalse);
    expect(src.contains("'no_plan_json'"), isFalse);
    expect(src.contains('SyncFlags.schedWeekRestoreEnabled'), isFalse);
  });

  test('a sync_epoch reset (SyncSkipIndex.clearAll) clears the watermarks, manifest and keys index, so the next launch '
      'pulls in full', () async {
    seedCloud(_fixture('2026-11-02', 2));
    await fullRestore();
    expect(wb().containsKey(SchedWeekRows.weeksWatermarkKey), isTrue);
    final result = await SyncSkipIndex.clearAll((box) => switch (box) {
          SyncSkipBox.workout => HiveService.instance.workoutBox,
          SyncSkipBox.nutrition => HiveService.instance.nutritionBox,
          SyncSkipBox.health => HiveService.instance.healthBox,
          SyncSkipBox.custom => HiveService.instance.customBox,
        });
    expect(result.allSucceeded, isTrue);
    for (final k in SchedWeekRows.resetKeys) {
      expect(wb().containsKey(k), isFalse, reason: k);
    }
    h.server.clear();
    await launch();
    expect(weekReads().first.hasKey('updated_at'), isFalse, reason: 'no watermark: the full pull, no gte bound');
  });

  test('B-pass 3: a launch while a phase advance pins the window keeps the plan watermark, so the next launch re-reads '
      'the plan row and applies the cloud window (the bundle path re-applies it every launch)', () async {
    seedCloud(_fixture('2026-11-02', 2), start: '2026-11-02', end: '2026-11-29');
    await fullRestore();
    final planWm = wb().get(SchedWeekRows.planWatermarkKey);
    expect(MigratedKey.read<String>('plan_start_date'), '2026-11-02');
    // Another device advanced the phase: a later window, a higher phase.
    final row = h.server.pagedTables['user_workout_plan']!.single;
    row['plan'] = {'phase': 3, 'name': 'Strength'};
    row['plan_start_date'] = '2026-11-30';
    row['plan_end_date'] = '2026-12-27';
    row['updated_at'] = stamp();

    final release = Completer<void>();
    final advance = withPhaseAdvanceLock<bool>(() async {
      await release.future;
      return true;
    }, ifBusy: false);
    try {
      expect(planWindowPinnedByAdvance, isTrue, reason: 'the fixture must actually pin the window');
      await launch();
      expect(MigratedKey.read<String>('plan_start_date'), '2026-11-02', reason: 'pinned: the local window is kept');
      expect(wb().get(SchedWeekRows.planWatermarkKey), planWm, reason: 'the declined row must be read again');
    } finally {
      release.complete();
      await advance;
    }
    await launch();
    expect(MigratedKey.read<String>('plan_start_date'), '2026-11-30');
    expect(MigratedKey.read<String>('plan_end_date'), '2026-12-27');
    expect(wb().get(SchedWeekRows.planWatermarkKey), row['updated_at']);
  });

  test('single-call restore (week_rows): the rows the bundle carried are used instead of the two reads, with the same '
      'Hive result, manifest and watermarks as the network path', () async {
    final cloud = _fixture('2026-09-07', 12);
    seedCloud(cloud);
    // The network path, as the reference.
    await fullRestore();
    final viaNetwork = localSchedule();
    final wmNetwork = [wb().get(SchedWeekRows.weeksWatermarkKey), wb().get(SchedWeekRows.planWatermarkKey)];
    final manifestNetwork = SchedWeekRows.readManifest(wb());

    // What restore-user-snapshot returns with week_rows: true (restore_reads.ts): every week of the caller ordered by
    // week_start (week_start, days, updated_at), and the plan row.
    final weekRows = [
      for (final r in [...h.server.pagedTables['user_schedule_weeks']!]
        ..sort((a, b) => (a['week_start'] as String).compareTo(b['week_start'] as String)))
        {'week_start': r['week_start'], 'days': r['days'], 'updated_at': r['updated_at']},
    ];
    final planRow = h.server.pagedTables['user_workout_plan']!.single;
    final planRows = [
      {for (final k in ['plan', 'plan_start_date', 'plan_end_date', 'weeks', 'updated_at']) k: planRow[k]},
    ];

    await resetLocal(const {});
    h.server.clear();
    await SyncService.instance.restoreScheduleWeeksForTest(kTestUserId,
        full: true, preFetchedDeletedTemplateIds: _deleted, preFetchedPlanRows: planRows, preFetchedWeekRows: weekRows);
    expect(
        h.server.requests.where((r) => r.table == 'user_schedule_weeks' || r.table == 'user_workout_plan'),
        isEmpty,
        reason: 'the bundle already carried both');
    expect(localSchedule(), viaNetwork);
    expect([wb().get(SchedWeekRows.weeksWatermarkKey), wb().get(SchedWeekRows.planWatermarkKey)], wmNetwork);
    expect(SchedWeekRows.readManifest(wb()), manifestNetwork);
  });

  test('single-call wiring: week_rows is always sent, required and applied; the bundle key is never consumed', () {
    final src = File('lib/core/services/sync_service.dart').readAsStringSync();
    final start = src.indexOf('Future<RestoreResult?> _attemptSingleCallRestore(');
    final end = src.indexOf('static Map? validatedSnapshotTables(');
    expect(start, greaterThan(0));
    final body = src.substring(start, end);
    expect(SyncService.kSingleCallRestoreBody, {'week_rows': true}, reason: 'round 3 P2-8: the body is exactly the flag');
    expect(body, contains("callFunction('restore-user-snapshot', body: kSingleCallRestoreBody)"));
    expect(RegExp(r"callFunction\('restore-user-snapshot'").allMatches(body), hasLength(1), reason: 'one call, always with the body');
    expect(body, contains('validatedSnapshotTables(resp.status, resp.data)'));
    expect(body.contains('SyncFlags.schedWeekRestoreEnabled'), isFalse);
    final apply = body.indexOf("'workout_plan',");
    expect(apply, greaterThan(0));
    final applyBlock = body.substring(apply, body.indexOf('swA.stop();', apply));
    expect(applyBlock, contains('_restoreScheduleWeeksReported(userId,'));
    expect(applyBlock, contains("preFetchedPlanRows: row('user_workout_plan') as List?"));
    expect(applyBlock, contains("preFetchedWeekRows: row('user_schedule_weeks') as List?"));
    expect(applyBlock.contains("row('workout_plan')"), isFalse, reason: 'the bundle key is never consumed');
  });
}

/// A GET's query, read back by column.
class StubRequestView {
  StubRequestView(this.queryAll);
  final Map<String, List<String>> queryAll;
  bool hasKey(String column) => queryAll.containsKey(column);
  String? value(String column) => queryAll[column]?.first;
  bool has(String column, String prefix) => (queryAll[column] ?? const []).any((v) => v.startsWith(prefix));
}
