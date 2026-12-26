@Timeout(Duration(minutes: 10))
library;

// OI-603 (rule 25, coach and app use one rule) — the coach's progression note (`getExerciseHistory`,
// `getPRTimeline`) is the app's journey line: `prJourneyLine` over the FULL series, "now" the standing PR.
//
// The app side runs for real: a fresh device per case restores the fixture's cloud rows through the sync-domain
// restore, then the app's own code builds the PR list (`loadAllExercisePRs`), the series (`buildExercisePrSeries`)
// and the line (`prJourneyLine`). The Deno test `supabase/functions/_shared/pr_journey_test.ts` checks the server
// port `prJourneyNote` against the same `expected_line` of
// `supabase/functions/_shared/testdata/pr_journey_fixture.json`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/widgets/pr_trend_sheet.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_series.dart';

import '../sync/sync_domain_skip_harness.dart';

const _fixturePath = 'supabase/functions/_shared/testdata/pr_journey_fixture.json';

/// The sheet's text when there is no trend; the server adds no note then.
const _noTrend = 'Log it again to see your trend';

List<Map<String, dynamic>> _cloudRows(List rows) => [
      for (final r in rows)
        {
          ...Map<String, dynamic>.from(r as Map),
          'workout_log_id': SyncService.workoutLogIdForDate(
              ((r)['workout_log_id'] as String).substring(3)),
        },
    ];

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final today = fixture['today'] as String;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  final noonIst = DateTime.parse('${today}T06:30:00Z');

  test('the host runs in IST (the fixture rows carry IST instants)', () {
    expect(DateTime(2026, 12, 2).timeZoneOffset,
        const Duration(hours: 5, minutes: 30),
        reason: 'run this file with TZ=Asia/Kolkata');
  });

  for (final c in cases) {
    group('fixture case ${c['name']}', () {
      final h = SyncHarness();
      setUp(() async {
        await h.setUp();
        setTestClockTo(noonIst);
        h.server.pagedTables['workout_log_exercises'] =
            _cloudRows(c['summaries'] as List);
        h.server.pagedTables['workout_log_sets'] = _cloudRows(c['sets'] as List);
        h.server.clear();
        await SyncService.instance
            .restoreExerciseLogsForSyncDomain(since: '2020-01-01T00:00:00Z')
            .timeout(const Duration(minutes: 2));
        expect(h.server.pagedErrors, isEmpty);
      });
      tearDown(() async {
        resetTestClock();
        await h.tearDown();
      });

      test('the app\'s journey line equals the fixture', () {
        final nameKey = exercisePrNameKey(c['exercise'] as String);
        final rows = WorkoutReadService.exlogRows(HiveService.instance.workoutBox)
            .toList();
        final prs = WorkoutRepository.instance.loadAllExercisePRs();
        final mine = [
          for (final p in prs)
            if (exercisePrNameKey(p.exerciseName) == nameKey) p,
        ];
        final want = c['expected_line'] as String?;
        if (mine.isEmpty) {
          expect(want, isNull, reason: 'no PR for the asked exercise');
          return;
        }
        final series = buildExercisePrSeries(rows, prs)[nameKey] ??
            ExercisePrSeries.empty;
        expect(prJourneyLine(series, mine.single), want ?? _noTrend);
      });
    });
  }
}
