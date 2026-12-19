// OI-594 (rule 25, coach and app use one rule; founder 2026-12-16: 8 weeks
// on both sides): the app's horizon rule, `DaySwapRules.swapHorizonOf`
// (`lib/core/services/day_swap/day_swap_rules.dart`), on
// `supabase/functions/_shared/testdata/day_swap_horizon_fixture.json`; the
// Deno test `consume-day-swap/horizon_fixture_test.ts` runs the server's
// `validateWeekStart` (`supabase/functions/consume-day-swap/logic.ts`) on the
// same file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/day_swap_horizon_fixture.json';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture states the app\'s limit and covers all three answers', () {
    expect(fixture['max_weeks_ahead'] as int, DaySwapRules.maxWeeksAhead);
    for (final r in ['past', 'ok', 'tooFar']) {
      expect(cases.where((c) => c['result'] == r), isNotEmpty, reason: r);
    }
  });

  for (final c in cases) {
    test("swapHorizonOf: ${c['note']} -> ${c['result']}", () {
      final today = istDateStr(DateTime.parse(c['now_iso'] as String));
      final got =
          DaySwapRules.swapHorizonOf(date: c['date'] as String, today: today);
      expect(got.name, c['result'] as String);
    });
  }

  test('the swap-time refusal is the far side only; a past week keeps the '
      'past lock', () {
    const today = '2026-12-16';
    expect(DaySwapRules.horizonRefusal('2027-02-15', today: today),
        DaySwapRefusal.tooFarAhead);
    expect(DaySwapRules.horizonRefusal('2027-02-08', today: today), isNull);
    expect(DaySwapRules.horizonRefusal('2026-12-07', today: today), isNull);
    expect(DaySwapRefusal.tooFarAhead.code, 'too_far_ahead');
  });
}
