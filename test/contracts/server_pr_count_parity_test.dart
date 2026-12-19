// OI-602 (rule 25, coach and app use one rule) — the coach's `pr_count` (`getProgressSummary`) counts PRs the way the
// app does: one per exercise name per workout day, the rows the app's PR rule (`prFlagDetailsOf` / `prFlagsOf`) flags.
//
// The fixture `supabase/functions/_shared/testdata/pr_count_fixture.json` holds exercise-log rows, the flag of each
// row and the count. This test proves the flags and the count are the app rule's OWN answers; the Deno test
// `supabase/functions/_shared/pr_count_test.ts` proves the server port `countPrRows` gives the same count for those
// flags. The cloud flag being the rule's answer is `exlog_push_pr_flag_behavioral_test.dart`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';

const _fixturePath = 'supabase/functions/_shared/testdata/pr_count_fixture.json';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture has cases', () => expect(cases.length, greaterThan(5)));

  for (final c in cases) {
    test('prFlagsOf: ${c['name']}', () {
      final rows = (c['rows'] as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
      final keyed = [
        for (var i = 0; i < rows.length; i++) MapEntry('exlog_$i', rows[i]),
      ];
      // `prFlagDetailsOf` is the walk the app's own PR counts read (the coach
      // snapshot's `total_prs` is its `isPr` count); `prFlagsOf` is the same
      // walk without the values.
      final details = prFlagDetailsOf(keyed);
      expect([for (final e in keyed) details[e.key]!.isPr], c['expected_flags']);
      expect(details.values.where((f) => f.isPr).length, c['expected_count']);
      final flags = prFlagsOf(keyed);
      expect([for (final e in keyed) flags[e.key]], c['expected_flags']);
    });
  }
}
