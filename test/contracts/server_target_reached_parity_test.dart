// OI-638 unit 2 (rule 25, coach and app use one rule): the server's port
// `supabase/functions/_shared/target_reached.ts` and the app's `targetReached`
// answer the SAME hand-written cases. This side runs the app's own rule on
// `supabase/functions/_shared/testdata/target_reached_fixture.json`; the Deno
// test `_shared/target_reached_test.ts` runs the port on the same file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/target_reached_fixture.json';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  final gaps = (fixture['gaps'] as List).cast<Map<String, dynamic>>();

  test('the fixture states the app\'s window and is not empty', () {
    expect((fixture['window_kg'] as num).toDouble(), kTargetReachedWindowKg);
    expect(cases.length, greaterThanOrEqualTo(50));
    expect(gaps.length, greaterThanOrEqualTo(8));
    expect(cases.where((c) => c['reached'] == true), isNotEmpty);
    expect(cases.where((c) => c['reached'] == false), isNotEmpty);
  });

  for (final c in cases) {
    test("targetReached: '${c['goal']}' latest ${c['latest']} target "
        "${c['target']} -> ${c['reached']}", () {
      expect(
        targetReached(
          goal: c['goal'] as String,
          latest: (c['latest'] as num).toDouble(),
          target: (c['target'] as num).toDouble(),
        ),
        c['reached'] as bool,
      );
    });
  }

  for (final g in gaps) {
    test('weightGapTenths: ${g['current']} against ${g['target']} -> '
        '${g['tenths']}', () {
      expect(
        weightGapTenths((g['current'] as num).toDouble(),
            (g['target'] as num).toDouble()),
        g['tenths'] as int,
      );
    });
  }
}
