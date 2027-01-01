// OI-530 Landing C step C1 (docs/plans/oi530-landing-c-flip.md section 2): Dart half of the backfill parity.
//
// The backfill (test/sql/oi530_week_rows_backfill.sql) turns each user's `user_progress.plan_json` bundle into week
// rows + a plan row. The new build's push turns the SAME local schedule into week rows through
// `SchedWeekRows.collectSchedules` -> `groupByWeek` -> `manifestOf`. Both must give the committed golden
// test/sql/fixtures/oi530_backfill_expected.json for the fixture bundles in test/sql/fixtures/oi530_backfill_bundles.json:
// this test asserts the Dart side (CI); test/sql/oi530_backfill_local.sh asserts the SQL side (local docker, run at the
// rehearsal and again before the apply). A drift on either side fails one of them.
//
// Each bundle's `schedules` is replayed as the workout box it came from (the old push built it with the same loop),
// with noise the box also holds: a non-String key, a non-schedule key, `current_plan`. A bundle qualifies exactly as
// in the SQL: `schedules` is a Map and `plan` is present and not null (the push sent a bundle only with a non-null
// `current_plan`, and always with a `schedules` object).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';

void main() {
  Map<String, dynamic> load(String path) {
    final m = Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);
    m.remove('_comment');
    return m;
  }

  final bundles = load('test/sql/fixtures/oi530_backfill_bundles.json');
  final golden = load('test/sql/fixtures/oi530_backfill_expected.json');

  Map<String, dynamic>? pushOf(Object? bundle) {
    if (bundle is! Map || bundle['plan'] == null || bundle['schedules'] is! Map) return null;
    final schedules = Map<String, dynamic>.from(bundle['schedules'] as Map);
    final box = <dynamic, Object?>{
      42: {'not': 'a schedule'},
      'current_plan': bundle['plan'],
      'displaced_2026-11-03': {'date': '2026-11-03'},
      ...schedules,
    };
    final collected = SchedWeekRows.collectSchedules(box.keys, (k) => box[k]);
    final byWeek = SchedWeekRows.groupByWeek(collected).byWeek;
    return {
      'plan': bundle['plan'],
      // The push reads the window with MigratedKey.read<String>: a non-String value goes out as null.
      'plan_start_date': bundle['plan_start_date'] is String ? bundle['plan_start_date'] : null,
      'plan_end_date': bundle['plan_end_date'] is String ? bundle['plan_end_date'] : null,
      'weeks': SchedWeekRows.manifestOf(byWeek.keys),
      'days_by_week': byWeek,
    };
  }

  test('the fixture set covers every case the plan names', () {
    expect(bundles.length, 12);
    expect(golden.keys.toSet(), {
      'a0000000-0000-0000-0000-000000000001',
      'a0000000-0000-0000-0000-000000000002',
      'a0000000-0000-0000-0000-000000000003',
      'a0000000-0000-0000-0000-000000000006',
      'a0000000-0000-0000-0000-000000000007',
      'a0000000-0000-0000-0000-000000000009',
      'a0000000-0000-0000-0000-000000000012',
    });
  });

  for (final uid in bundles.keys) {
    test('$uid: the push of the same schedule equals the backfill golden', () {
      final got = pushOf(bundles[uid]);
      expect(jsonDecode(jsonEncode(got)), golden[uid]);
    });
  }

  test('collectSchedules keeps the push loop exactly: String schedule_ keys only, nulls dropped, a Map copied '
      'shallowly, any other value kept', () {
    final inner = {'k': 1};
    final day = {'date': '2026-11-02', 'nested': inner};
    final box = <dynamic, Object?>{
      7: 'int key',
      'schedule_2026-11-02': day,
      'schedule_2026-11-03': null,
      'schedule_2026-11-04': 'legacy',
      'plan_start_date': '2026-11-02',
    };
    final out = SchedWeekRows.collectSchedules(box.keys, (k) => box[k]);
    expect(out.keys.toList(), ['schedule_2026-11-02', 'schedule_2026-11-04']);
    expect(out['schedule_2026-11-02'], day);
    expect(identical(out['schedule_2026-11-02'], day), isFalse, reason: 'a copy');
    expect(identical((out['schedule_2026-11-02'] as Map)['nested'], inner), isTrue, reason: 'shallow');
    expect(out['schedule_2026-11-04'], 'legacy');
  });
}
