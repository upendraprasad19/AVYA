@Timeout(Duration(minutes: 10))
library;

// OI-538 Landing 4e-i-a (diagnose 4e1a7c) — the server's PR value rule (`supabase/functions/_shared/pr_value.ts`)
// and the app agree on the SAME raw cloud rows.
//
// The app side runs for real: a fresh device per case restores the fixture's `workout_log_exercises` /
// `workout_log_sets` rows through the sync-domain restore (`restoreExerciseLogsForSyncDomain`: `selectLiveSummaries`,
// the day from the v5 id, one Hive row per (day, name), the per-set join and its rank cut), and the app's own code
// values what landed: `cardioExercisesWithKm` over every restored row, `exercisePrValueOfRow`,
// `ExercisePR.formattedValue` and `WorkoutRepository.loadAllExercisePRs`.
//
// Expectations are hand-written in `supabase/functions/_shared/testdata/pr_value_fixture.json`
// (`gen_pr_value_fixture.py`); the Deno test `_shared/pr_value_test.ts` checks the port against the same ones.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_series.dart';

import '../sync/sync_domain_skip_harness.dart';

const _fixturePath = 'supabase/functions/_shared/testdata/pr_value_fixture.json';

Object? _mapLogId(Object? v) {
  if (v is! String || !v.startsWith('wl:')) return v;
  return SyncService.workoutLogIdForDate(v.substring(3));
}

List<Map<String, dynamic>> _cloudRows(List rows) => [
      for (final r in rows)
        {
          ...Map<String, dynamic>.from(r as Map),
          if ((r).containsKey('workout_log_id')) 'workout_log_id': _mapLogId(r['workout_log_id']),
        },
    ];

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void main() {
  final fixture = jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final today = fixture['today'] as String;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  // 12:00 IST on the fixture's day, whatever the host zone.
  final noonIst = DateTime.parse('${today}T06:30:00Z');

  test('the host runs in IST (the fixture rows carry IST instants)', () {
    expect(DateTime(2026, 12, 2).timeZoneOffset, const Duration(hours: 5, minutes: 30),
        reason: 'run this file with TZ=Asia/Kolkata');
  });

  for (final c in cases) {
    group('fixture case ${c['name']}', () {
      final h = SyncHarness();
      setUp(() async {
        await h.setUp();
        setTestClockTo(noonIst);
        // The fixture holds logs with totals but too few set rows: the server reads them as they are. The app's restore
        // leaves such a log out until its sets come (OI-782), so that rule is off here: this file compares values.
        await HiveService.instance.configBox.put('disable_exlog_keep_sets', true);
        h.server.pagedTables['workout_log_exercises'] = _cloudRows(c['summaries'] as List);
        h.server.pagedTables['workout_log_sets'] = _cloudRows(c['sets'] as List);
        h.server.clear();
        await SyncService.instance
            .restoreExerciseLogsForSyncDomain(since: '2020-01-01T00:00:00Z')
            .timeout(const Duration(minutes: 2));
        expect(h.server.pagedErrors, isEmpty,
            reason: 'every restore read must be one the stub models (else it answered 400 and restored nothing)');
      });
      tearDown(() async {
        resetTestClock();
        await h.tearDown();
      });

      test('each restored log\'s value and text, and the PR, equal the fixture', () {
        final expect_ = c['expect'] as Map<String, dynamic>;
        final rows = WorkoutReadService.exlogRows(HiveService.instance.workoutBox).toList();
        final withKm = cardioExercisesWithKm(rows);

        final got = <String, Object?>{};
        for (final log in rows) {
          final nameKey = exercisePrNameKey(log['exercise_name'] as String? ?? '');
          final day = exercisePrDayOfRow(log);
          final v = exercisePrValueOfRow(log, cardioHasKm: withKm.contains(nameKey));
          got['$day|$nameKey'] = v == null
              ? null
              : {
                  'value': v.value,
                  'unit': v.unit,
                  'text': ExercisePR(
                    exerciseName: log['exercise_name'] as String,
                    loggingType: v.loggingType,
                    bestValue: v.value,
                    date: DateTime(2020),
                    unit: v.statedUnit,
                  ).formattedValue,
                };
        }
        final wantLogs = (expect_['logs'] as Map<String, dynamic>).map((k, v) => MapEntry(
            k,
            v == null
                ? null
                : {...(v as Map<String, dynamic>), 'value': (v['value'] as num).toDouble()}));
        expect(got, wantLogs);

        // B-pass A3: the restored row's own fields, the ones the server readers sort and filter by. The
        // fixture's `is_pr` is the CLOUD row's (the Deno test checks it); since OI-538 4e-i-b3-ii-b the
        // restore stores no `is_pr` on the Hive row, so here the key must be absent.
        final meta = <String, Object?>{
          for (final log in rows)
            '${exercisePrDayOfRow(log)}|${exercisePrNameKey(log['exercise_name'] as String? ?? '')}': {
              'created_at': log['created_at'],
              'set_number': log['set_number'],
            },
        };
        final wantMeta = (expect_['meta'] as Map<String, dynamic>).map((k, v) => MapEntry(
            k, {for (final f in (v as Map<String, dynamic>).entries) if (f.key != 'is_pr') f.key: f.value}));
        expect(meta, wantMeta);
        for (final log in rows) {
          expect(log.containsKey('is_pr'), isFalse,
              reason: 'the restore stores no PR flag (4e-i-b3-ii-b): ${log['exercise_name']}');
        }

        // OI-761: the rows the PR list and the chart walk are those in the record's unit.
        for (final r in exercisePrRowsOf(rows)) {
          final want = (expect_['pr'] as Map<String, dynamic>)[r.nameKey] as Map<String, dynamic>?;
          if (want != null) expect(r.value.unit, want['unit'], reason: '${r.day} ${r.nameKey}');
        }

        final prs = {for (final p in WorkoutRepository.instance.loadAllExercisePRs()) p.exerciseName.toLowerCase(): p};
        for (final e in (expect_['pr'] as Map<String, dynamic>).entries) {
          final want = e.value as Map<String, dynamic>?;
          final pr = prs[e.key];
          if (want == null) {
            expect(pr, isNull, reason: e.key);
            continue;
          }
          expect(pr, isNotNull, reason: e.key);
          expect({'value': pr!.bestValue, 'unit': pr.unit, 'text': pr.formattedValue, 'day': _day(pr.date)},
              {...want, 'value': (want['value'] as num).toDouble()},
              reason: e.key);
        }
      });
    });
  }
}
