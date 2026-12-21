// OI-598 (rule 25, coach and app use one rule; founder decision 2026-12-16):
// the app's "streak at risk" rule, `lib/features/ai_coach/services/
// streak_risk_rule.dart`, on `supabase/functions/_shared/testdata/
// streak_risk_fixture.json`; the Deno test `_shared/streak_risk_test.ts` runs
// the push's port `supabase/functions/_shared/streak_risk.ts` on the same file.
// Then the coach notice itself (`streakRiskInsightFor`): a 7-day live streak is
// warned whatever its finished weeks, a 6-day one is not.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart';
import 'package:icanbefitter/features/ai_coach/services/streak_risk_rule.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/streak_risk_fixture.json';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture states the app\'s threshold', () {
    expect(fixture['min_days'] as int, kStreakRiskMinDays);
  });

  for (final c in cases) {
    test("streakRiskEligible: ${c['days']} days -> ${c['eligible']}", () {
      expect(streakRiskEligible(c['days'] as int), c['eligible'] as bool);
    });
  }

  group('streakRiskInsightFor (the coach notice)', () {
    final evening = DateTime(2026, 12, 16, 19, 30);
    final planned = {'type': 'workout', 'status': 'planned'};

    test('a 7-day streak on a planned, unfinished day after 19:00 is warned, '
        'named in DAYS', () {
      final insight = streakRiskInsightFor(
          now: evening, todaySchedule: planned, streakDays: () => 7);
      expect(insight, isNotNull);
      expect(insight!.patternId, 'streak_risk');
      expect(insight.userMessage, 'Your 7-day streak is at risk! '
          "You haven't worked out today.");
      expect(insight.coachNotice, startsWith("User's 7-day streak at risk."));
    });

    test('a 6-day streak is not warned', () {
      expect(
          streakRiskInsightFor(
              now: evening, todaySchedule: planned, streakDays: () => 6),
          isNull);
    });

    test('the cheap gates come first: the walk is not read before 19:00, on a '
        'rest day, a done day or with no row', () {
      var reads = 0;
      int walk() {
        reads++;
        return 30;
      }

      expect(
          streakRiskInsightFor(
              now: DateTime(2026, 12, 16, 18, 59),
              todaySchedule: planned,
              streakDays: walk),
          isNull);
      expect(
          streakRiskInsightFor(
              now: evening,
              todaySchedule: {'type': 'rest', 'status': 'planned'},
              streakDays: walk),
          isNull);
      expect(
          streakRiskInsightFor(
              now: evening,
              todaySchedule: {'type': 'workout', 'status': 'completed'},
              streakDays: walk),
          isNull);
      expect(
          streakRiskInsightFor(
              now: evening, todaySchedule: null, streakDays: walk),
          isNull);
      expect(reads, 0);
    });
  });

  test('the detector reads the live streak walk, never the weeks counter', () {
    final src = File('lib/features/ai_coach/services/pattern_detector.dart')
        .readAsStringSync();
    expect(src, contains('streakDays: _workouts.currentStreak,'));
    expect(src.contains("progress['current_streak_weeks']"), isFalse,
        reason: 'OI-598: the notice used 3+ finished weeks, the push 2+; both '
            'now use a 7-day live streak');
  });
}
