// APK Test #12.6 / Obs 8 — pin the math fixes in `getProgressSummary`
// Edge Function tool.
//
// History: founder asked AI coach "show my progress this month" and got
// "Total volume lifted: 79,713 kg" + "Workouts: 2 of 28 planned" — both
// inflated. Two bugs:
//   1. Volume formula was `w * reps * sets` but `reps` is CUMULATIVE
//      across sets per docs/architecture/ai.md — multiplying by sets again
//      triple-counted (founder's actual ~$23k inflated to ~$80k).
//   2. Planned-workouts filter excluded only `paused` and `skipped`, not
//      `rest` — rest days counted as "planned workouts."
//
// These are source-grep tests on the Edge Function TS file. Deno tests
// for the handler require a seeded test DB and are deferred.

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late String source;

  setUpAll(() {
    final f = File(
      'supabase/functions/_shared/tools/progress/getProgressSummary.ts',
    );
    expect(f.existsSync(), isTrue, reason: 'tool source must exist');
    source = f.readAsStringSync();
  });

  group('getProgressSummary math fixes — Test #12.6', () {
    test('volume is the app rule (volumeOfLog over the restored logs), never x set_number', () {
      // The Test #12.6 bug: `totalVolume += w * reps * sets;` (reps is
      // already CUMULATIVE). OI-538 4e-ii-a1 replaced `w * reps` too: the
      // volume is the app's per-set sum over the restored logs
      // (`volumeOfLog`, set_rows.ts); behaviour is pinned by the Deno
      // getProgressSummary_test.ts 4e-ii-a1 cases (pyramid = 1100).
      expect(source, isNot(contains('* reps * sets')),
          reason: 'Volume must not multiply by set_number a third time.');
      expect(source, isNot(contains('totalVolume += w * reps')),
          reason: 'The row max weight x cumulative reps overstates a pyramid.');
      expect(source, contains('restoredExerciseLogs(summaries, sets, dayMap, today)'));
      expect(source, contains('volumeOfLog(log)'));
    });

    test('planned-workouts filter excludes rest days', () {
      // The bug: filter only excluded "paused" and "skipped".
      // The fix: also exclude "rest" (and null defensively). L1b moved the
      // status set into the shared constant `NON_WORKOUT_STATUSES` (parity with
      // rank_engine + the client pinned by workout_statuses_test.ts); the tool
      // must still null-guard and route through it.
      expect(source, contains('s.status !== null'));
      expect(source, contains('NON_WORKOUT_STATUSES.has(s.status)'),
          reason: 'Rest days must NOT count as planned workouts.');
      final statuses = File('supabase/functions/_shared/workout_statuses.ts')
          .readAsStringSync();
      for (final s in ['"skipped"', '"rest"', '"moved"', '"dropped"']) {
        expect(statuses, contains(s));
      }
      // ADR-0023 (2026-11-30): the pause feature is removed; its status word
      // is no longer a status the server knows.
      expect(statuses, isNot(contains('"paused"')));
    });
  });
}
