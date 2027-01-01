// AS1b3 (OI-711), T5: the Home "Target reached" card (`goalReachedFor`) and
// the ONE forecast cannot disagree. Whenever the card's rule gives a card, the
// forecast's kind is `reached`.
//
// Why it holds: the card needs the reached run (the unbroken stretch of
// weigh-ins past the target that ends at the latest one) to have begun today
// or at most 6 days ago. The forecast reads the last weigh-in dated on or
// before today; that weigh-in is at most 6 days old (inside the 27-day rule)
// and lies inside the run, also when a later weigh-in is dated after today.
// The forecast asks the same `targetReached` on it before anything else.
// Pure: no pump, no Hive.
// Plan docs/plans/athlete-state-as1b3.md.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast_view.dart';
import 'package:icanbefitter/features/profile/services/goal_reached.dart';

final _now = DateTime.utc(2026, 6, 21, 6, 30); // 21 June 2026, 12:00 IST
const _today = '2026-06-21';

String _day(int daysAgo) {
  final d = DateTime.utc(2026, 6, 21).subtract(Duration(days: daysAgo));
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

void main() {
  test('over a grid: a card implies the forecast says reached', () {
    // Offsets from the target, in kg, on the goal's "not there yet" side when
    // positive for a Cut (and mirrored for a Build).
    const offsets = [3.0, 1.0, 0.6, 0.5, 0.2, 0.0, -0.4, -2.0];
    // Day patterns, oldest first, as days before today.
    const patterns = [
      [0],
      [3, 0],
      [8, 2],
      [10, 6, 0],
      [12, 7, 3],
      [30, 9, 1],
      [20, 14, 8],
      [40, 33],
      [9, 6, 4, 1],
      // A weigh-in dated after today (a device clock moved back).
      [2, -1],
      [8, 1, -1],
      [4, -1, -2],
    ];
    var cards = 0;
    var noCards = 0;
    var reachedWithoutCard = 0;
    for (final goal in const ['lose_fat', 'build_muscle']) {
      final sign = goal == 'lose_fat' ? 1.0 : -1.0;
      for (final target in const [70.0, 75.5]) {
        for (final pattern in patterns) {
          // Every assignment of an offset to each day of the pattern.
          final n = pattern.length;
          var combos = 1;
          for (var i = 0; i < n; i++) {
            combos *= offsets.length;
          }
          for (var c = 0; c < combos; c++) {
            var rest = c;
            final ins = <(String, double)>[];
            for (var i = 0; i < n; i++) {
              final off = offsets[rest % offsets.length];
              rest ~/= offsets.length;
              ins.add((_day(pattern[i]), target + sign * off));
            }
            for (final profileKg in <double?>[null, target + sign * 5]) {
              final card = goalReachedFor(
                  goal: goal, target: target, ins: ins, todayKey: _today);
              final view = goalForecastViewOf(
                profile: {
                  'primary_goal': goal,
                  'target_weight_kg': target,
                  'current_weight_kg': ?profileKg,
                },
                ins: ins,
                now: _now,
              );
              if (card != null) {
                cards++;
                expect(view.forecast.kind, ForecastKind.reached,
                    reason: '$goal $target $ins profile=$profileKg');
                expect(forecastReachedOverride(view.forecast.kind), isTrue);
              } else {
                noCards++;
                if (view.forecast.kind == ForecastKind.reached) {
                  reachedWithoutCard++;
                }
              }
            }
          }
        }
      }
    }
    // Both sides are populated, and the counts are pinned: a change to either
    // rule that empties one side cannot pass unnoticed.
    expect((cards, noCards, reachedWithoutCard), (_cards, _noCards, _reachedNoCard));
  });

  test('a weigh-in dated after today: the card\'s day rule and the '
      'forecast still agree', () {
    GoalForecastView view(List<(String, double)> ins) => goalForecastViewOf(
          profile: const {'primary_goal': 'lose_fat', 'target_weight_kg': 70.0},
          ins: ins,
          now: _now,
        );
    // 80 yesterday, 69.8 dated tomorrow: the target was "reached" on a day
    // after today, so there is no card; the forecast skips the future
    // weigh-in and reads yesterday's 80.
    final early = [(_day(1), 80.0), ('2026-06-22', 69.8)];
    expect(
        goalReachedFor(
            goal: 'lose_fat', target: 70.0, ins: early, todayKey: _today),
        isNull);
    expect(view(early).weightKg, 80.0);
    expect(view(early).forecast.kind, isNot(ForecastKind.reached));
    // 80, then 69.8 yesterday, then 69.9 dated tomorrow: the run began
    // yesterday, so there IS a card; the forecast reads yesterday's 69.8.
    final run = [(_day(3), 80.0), (_day(1), 69.8), ('2026-06-22', 69.9)];
    expect(
        goalReachedFor(
            goal: 'lose_fat', target: 70.0, ins: run, todayKey: _today),
        isNotNull);
    expect(view(run).weightKg, 69.8);
    expect(view(run).forecast.kind, ForecastKind.reached);
  });
}

// Measured on the first run of this grid and pinned.
const _cards = 19800;
const _noCards = 39656;
const _reachedNoCard = 17200;
