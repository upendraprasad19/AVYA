// AS1b (OI-703): the ONE goal forecast. Plan docs/plans/athlete-state-as1b.md
// §3, T2. The trend is built by hand here, so each step of the decision order
// is tested on its own; test/core/weight_trend_test.dart covers the trend.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast.dart';

const _today = '2026-12-19';

String _daysAgo(int n) =>
    dayKeyOf(parseDayKey(_today)!.subtract(Duration(days: n)));

WeightTrend _trend({
  double? rate,
  double? now,
  FactConfidence confidence = FactConfidence.medium,
}) =>
    (
      confidence: confidence,
      kgPerWeek: rate,
      kgPerWeekError: rate == null ? null : 0.05,
      nowKg: now,
      earlyDays: 4,
      lateDays: 4,
      centreGapDays: 14.0,
      fromKey: '2026-11-22',
      toKey: _today,
    );

final WeightTrend _noTrend = _trend(confidence: FactConfidence.notEnoughData);

GoalForecast _f({
  String goal = 'lose_fat',
  double? target = 72.0,
  double? latestKg = 80.0,
  String? day = _today,
  String pace = 'balanced',
  WeightTrend? trend,
  String today = _today,
}) =>
    goalForecast(
      goal: goal,
      targetKg: target,
      latest: latestKg == null ? null : (kg: latestKg, dayKey: day),
      pacePreference: pace,
      trend: trend ?? _noTrend,
      todayKey: today,
    );

void main() {
  group('forecastWeightKg', () {
    test('1. the last weigh-in, when it is inside the 28-day window', () {
      expect(
        forecastWeightKg([(_daysAgo(40), 85.0), (_daysAgo(27), 81.0)],
            profileKg: 79.0, todayKey: _today),
        (kg: 81.0, dayKey: _daysAgo(27)),
      );
      expect(
        forecastWeightKg([(_today, 80.4)], profileKg: 79.0, todayKey: _today),
        (kg: 80.4, dayKey: _today),
      );
    });

    test('2. else the profile weight: a weigh-in 28 days old is outside', () {
      expect(
        forecastWeightKg([(_daysAgo(28), 81.0)],
            profileKg: 79.0, todayKey: _today),
        (kg: 79.0, dayKey: null),
      );
      expect(forecastWeightKg(const [], profileKg: 79.0, todayKey: _today),
          (kg: 79.0, dayKey: null));
    });

    test('3. else the older weigh-in; else nothing', () {
      for (final profile in <double?>[null, 0.0, -3.0, double.nan]) {
        expect(
          forecastWeightKg([(_daysAgo(200), 81.0)],
              profileKg: profile, todayKey: _today),
          (kg: 81.0, dayKey: _daysAgo(200)),
        );
        expect(forecastWeightKg(const [], profileKg: profile, todayKey: _today),
            isNull);
      }
    });

    test('a weigh-in of 0 or less, or not finite, is no weigh-in', () {
      for (final bad in [0.0, -5.0, double.nan, double.infinity]) {
        // Skipped: the earlier good weigh-in is the last one.
        expect(
          forecastWeightKg([(_daysAgo(4), 81.0), (_daysAgo(1), bad)],
              profileKg: 79.0, todayKey: _today),
          (kg: 81.0, dayKey: _daysAgo(4)),
          reason: '$bad',
        );
        // Alone: the profile weight; with no profile weight, nothing.
        expect(
          forecastWeightKg([(_daysAgo(1), bad)],
              profileKg: 79.0, todayKey: _today),
          (kg: 79.0, dayKey: null),
          reason: '$bad',
        );
        expect(
            forecastWeightKg([(_daysAgo(1), bad)],
                profileKg: null, todayKey: _today),
            isNull,
            reason: '$bad');
      }
    });

    test('of two entries on one day the last wins, as in weighIns', () {
      expect(
        forecastWeightKg([(_daysAgo(2), 82.0), (_daysAgo(2), 81.0)],
            profileKg: 79.0, todayKey: _today),
        (kg: 81.0, dayKey: _daysAgo(2)),
      );
    });

    test('a weigh-in dated after today is not "the last"', () {
      expect(
        forecastWeightKg([(_daysAgo(3), 80.0), ('2026-12-20', 70.0)],
            profileKg: 79.0, todayKey: _today),
        (kg: 80.0, dayKey: _daysAgo(3)),
      );
    });

    test('an unreadable today: no weigh-in can be placed, so the profile', () {
      expect(
        forecastWeightKg([(_today, 80.0)], profileKg: 79.0, todayKey: 'x'),
        (kg: 79.0, dayKey: null),
      );
      expect(forecastWeightKg([(_today, 80.0)], profileKg: null, todayKey: 'x'),
          isNull);
    });
  });

  group('decision order', () {
    final usable = _trend(rate: -0.4, now: 80.0);

    test('1. no target, no weight or no today: none', () {
      for (final target in <double?>[null, 0.0, -5.0, double.nan]) {
        expect(_f(target: target, trend: usable).kind, ForecastKind.none);
      }
      expect(_f(latestKg: null, trend: usable).kind, ForecastKind.none);
      expect(_f(latestKg: double.nan, trend: usable).kind, ForecastKind.none);
      // A weight of 0 or less is no weight: never "reached" (a Cut would
      // otherwise read any such weight as past its target).
      for (final goal in ['lose_fat', 'build_muscle', 'general_fitness']) {
        for (final kg in [0.0, -5.0]) {
          expect(_f(goal: goal, latestKg: kg, trend: usable).kind,
              ForecastKind.none,
              reason: '$goal $kg');
        }
      }
      expect(_f(today: 'today', trend: usable).kind, ForecastKind.none);
    });

    test('2. Maintain is judged by distance, before anything else', () {
      final on = _f(
          goal: 'general_fitness', target: 75, latestKg: 76.2, trend: usable);
      expect(on.kind, ForecastKind.maintainOnTarget);
      expect(on.gapTenths, weightGapTenths(76.2, 75));
      expect(on.gapTenths, -12);
      expect(on.asOfDayKey, _today);
      expect((on.days, on.weeks, on.dateKey), (null, null, null));

      final off = _f(
          goal: 'general_fitness',
          target: 75,
          latestKg: 78.4,
          day: null,
          trend: usable);
      expect(off.kind, ForecastKind.maintainOffTarget);
      expect(off.gapTenths, -34);
      // A profile weight has no day.
      expect(off.asOfDayKey, isNull);

      // The window edge is the pinned rule's: 3.0 kg is inside.
      expect(_f(goal: 'general_fitness', target: 75, latestKg: 78.0).kind,
          ForecastKind.maintainOnTarget);
    });

    test('3. a goal that is neither Cut nor Build: none', () {
      for (final goal in ['strength', 'recompose', '', 'maintain']) {
        expect(_f(goal: goal, trend: usable).kind, ForecastKind.none,
            reason: goal);
      }
    });

    test('4. reached is asked before the trend', () {
      // 0.4 kg short with a healthy trend: reached, not a date.
      final f = _f(latestKg: 72.4, trend: _trend(rate: -0.4, now: 72.4));
      expect(f.kind, ForecastKind.reached);
      expect((f.days, f.dateKey), (null, null));
      // The tenths edge of the pinned rule.
      expect(_f(target: 70, latestKg: 70.5).kind, ForecastKind.reached);
      expect(_f(target: 70, latestKg: 70.6).kind, ForecastKind.planOnly);
      expect(_f(goal: 'build_muscle', target: 75, latestKg: 74.5).kind,
          ForecastKind.reached);
      expect(_f(goal: 'build_muscle', target: 75, latestKg: 74.4).kind,
          ForecastKind.planOnly);
    });

    test('4. a target on the wrong side of the weight is "reached"', () {
      expect(_f(target: 90, latestKg: 80, trend: usable).kind,
          ForecastKind.reached);
      expect(
          _f(goal: 'build_muscle', target: 70, latestKg: 80, trend: usable)
              .kind,
          ForecastKind.reached);
    });

    test('5. a usable trend gives its own date', () {
      // 8 kg at 0.4 kg a week = 20 weeks = 140 days.
      final f = _f(trend: usable);
      expect(f.kind, ForecastKind.onTrack);
      expect((f.days, f.weeks, f.dateKey), (140, 20, '2027-05-08'));
      expect(f.beyondHorizon, isFalse);
      expect((f.gapTenths, f.asOfDayKey), (null, null));
    });

    test('5. mirrored for a Build', () {
      // 5 kg at 0.25 kg a week = 20 weeks.
      final f = _f(
          goal: 'build_muscle',
          target: 75,
          latestKg: 70,
          trend: _trend(rate: 0.25, now: 70));
      expect((f.kind, f.days), (ForecastKind.onTrack, 140));
      // Losing on a Build, gaining on a Cut: no movement toward the target.
      expect(
          _f(
                  goal: 'build_muscle',
                  target: 75,
                  latestKg: 70,
                  trend: _trend(rate: -0.3, now: 70))
              .kind,
          ForecastKind.notMoving);
      expect(_f(trend: _trend(rate: 0.3, now: 80)).kind,
          ForecastKind.notMoving);
    });

    test('6. a trend that is not usable: the plan date', () {
      for (final c in [FactConfidence.notEnoughData, FactConfidence.low]) {
        final f = _f(trend: _trend(rate: -0.2, now: 76, confidence: c));
        expect(f.kind, ForecastKind.planOnly, reason: '$c');
        // From the LAST WEIGH-IN (80), at the chosen pace: 8 / 0.4 = 20 weeks.
        expect(f.days, 140);
      }
      // A usable confidence with no numbers cannot be forecast from either.
      expect(_f(trend: _trend()).kind, ForecastKind.planOnly);
    });

    test('the plan-date gate is open whenever a Cut or Build is not reached',
        () {
      // Why step 6's "else none" has no case of its own: after steps 1 to 4
      // (finite positive weights, Cut or Build, not reached) the app's gate
      // `canProjectGoalDate` cannot be closed. If this fails, a rule changed
      // and the forecast's last `none` became reachable: give it a case.
      var checked = 0;
      for (final goal in ['lose_fat', 'build_muscle']) {
        for (var latest = 40.0; latest <= 150.0; latest += 0.7) {
          for (var target = 40.0; target <= 150.0; target += 0.3) {
            if (targetReached(goal: goal, latest: latest, target: target)) {
              continue;
            }
            checked++;
            expect(
                canProjectGoalDate(goal: goal, current: latest, target: target),
                isTrue,
                reason: '$goal $latest -> $target');
            expect(_f(goal: goal, target: target, latestKg: latest).kind,
                ForecastKind.planOnly,
                reason: '$goal $latest -> $target');
          }
        }
      }
      expect(checked, greaterThan(20000));
    });
  });

  group('the floor', () {
    test('at or under 0.1 kg a week toward the goal: not moving', () {
      expect(_f(trend: _trend(rate: -0.099, now: 80)).kind,
          ForecastKind.notMoving);
      expect(
          _f(trend: _trend(rate: -0.1, now: 80)).kind, ForecastKind.notMoving);
      expect(_f(trend: _trend(rate: -0.101, now: 80)).kind,
          isNot(ForecastKind.notMoving));
      expect(_f(trend: _trend(rate: 0.0, now: 80)).kind, ForecastKind.notMoving);
      final f = _f(trend: _trend(rate: -0.1, now: 80));
      expect((f.days, f.weeks, f.dateKey), (null, null, null));
    });
  });

  group('the cap', () {
    test('a rate above 1.5% of body weight a week is not forecast from', () {
      // 80 kg: the cap is 1.2 kg a week.
      final under = _f(trend: _trend(rate: -1.19, now: 80));
      expect(under.kind, ForecastKind.onTrack);
      expect(under.days, 47); // 8 / 1.19 weeks
      final over = _f(trend: _trend(rate: -1.21, now: 80));
      expect(over.kind, ForecastKind.planOnly);
      expect(over.days, 140);
    });

    test('the cap is a share of the trend line\'s weight, not the last '
        'weigh-in\'s', () {
      // Trend line at 70 kg: the cap is 1.05 kg a week. The last weigh-in
      // (80 kg) would allow 1.2. A rate of 1.1 is over the first only.
      final f = _f(target: 60, latestKg: 80, trend: _trend(rate: -1.1, now: 70));
      expect(f.kind, ForecastKind.planOnly);
      // And the plan date it falls back to starts from the last weigh-in:
      // 20 kg at 0.4 a week = 350 days.
      expect(f.days, 350);
    });
  });

  group('behind', () {
    // Balanced pace at 80 kg is 0.4 kg a week.
    test('needs more than twice the plan AND more than 14 days more', () {
      // Plan 7 days (0.4 kg), trend 21 days: three times, but only 14 more.
      final ratioOnly = _f(
          target: 79.6,
          latestKg: 80.2,
          trend: _trend(rate: -0.133, now: 80));
      expect((ratioOnly.kind, ratioOnly.days), (ForecastKind.onTrack, 21));

      // Plan 140 days, trend 160: 20 days more, but not twice.
      final daysOnly = _f(trend: _trend(rate: -0.35, now: 80));
      expect((daysOnly.kind, daysOnly.days), (ForecastKind.onTrack, 160));

      // Plan 140 days, trend 295: both.
      final both = _f(trend: _trend(rate: -0.19, now: 80));
      expect((both.kind, both.days), (ForecastKind.behind, 295));
      expect(both.beyondHorizon, isFalse);
    });

    test('exactly twice the plan is on track; one day more is behind', () {
      // Plan 28 days (1.6 kg at 0.4 a week).
      final twice =
          _f(target: 78.4, latestKg: 80, trend: _trend(rate: -0.2, now: 80));
      expect((twice.kind, twice.days), (ForecastKind.onTrack, 56));
      final over =
          _f(target: 78.4, latestKg: 80, trend: _trend(rate: -0.196, now: 80));
      expect((over.kind, over.days), (ForecastKind.behind, 57));
    });

    test('0.6 kg from the target at 0.3 kg a week is on track', () {
      final f =
          _f(target: 79.4, latestKg: 80, trend: _trend(rate: -0.3, now: 80));
      expect((f.kind, f.days, f.weeks), (ForecastKind.onTrack, 14, 2));
    });
  });

  group('the start weight is the trend line, not the last weigh-in', () {
    test('the days are counted from nowKg', () {
      // Last weigh-in 80, trend line 76: 4 kg at 0.4 a week = 70 days.
      final f = _f(trend: _trend(rate: -0.4, now: 76));
      expect((f.kind, f.days), (ForecastKind.onTrack, 70));
    });

    test('and nowKg decides the kind', () {
      // From 73 (1 kg to go): trend 37 days, plan 19: not twice. From the
      // last weigh-in (80) the same rate would be 295 against 140: behind.
      final f = _f(trend: _trend(rate: -0.19, now: 73));
      expect((f.kind, f.days), (ForecastKind.onTrack, 37));
    });

    test('the plan it is compared with starts from nowKg too', () {
      // From 73: trend 53 days against a plan of 19 (1 kg at 0.365 a week):
      // behind. A plan counted from the last weigh-in (80: 140 days) would
      // call the same trend on track.
      final f = _f(trend: _trend(rate: -0.133, now: 73));
      expect((f.kind, f.days), (ForecastKind.behind, 53));
    });

    test('the trend line past the target, or on it, with the last weigh-in '
        '0.6 kg short: on track, one week', () {
      for (final now in [71.8, 72.0]) {
        final f = _f(latestKg: 72.6, trend: _trend(rate: -0.4, now: now));
        expect((f.kind, f.days, f.weeks, f.dateKey),
            (ForecastKind.onTrack, 7, 1, '2026-12-26'),
            reason: 'nowKg $now');
      }
    });

    test('never under one week', () {
      // 0.2 kg at 0.4 a week is half a week: floored to 7 days.
      final f = _f(latestKg: 72.6, trend: _trend(rate: -0.4, now: 72.2));
      expect((f.kind, f.days), (ForecastKind.onTrack, 7));
    });
  });

  group('days, weeks, date, horizon', () {
    test('the week count is derived from the day count', () {
      // planOnly at 80 kg, balanced: days = gap x 17.5.
      final cases = <double, (int, int)>{
        79.4: (10, 1), // 0.6 kg: 10 days is 1 week, not 2
        79.37: (11, 2),
        75.2: (84, 12),
        75.143: (85, 12), // 85 days is still 12 weeks, not 13
      };
      cases.forEach((target, want) {
        final f = _f(target: target);
        expect((f.kind, f.days, f.weeks), (ForecastKind.planOnly, want.$1, want.$2),
            reason: 'target $target');
      });
    });

    test('the date is counted from the IST day key, across a year end', () {
      final f = _f(target: 75.2);
      expect((f.days, f.dateKey), (84, '2027-03-13'));
      final g = _f(target: 75.2, today: '2026-12-31');
      expect(g.dateKey, '2027-03-25');
      // The date follows the DAY count (85), not the rounded week count (12).
      final h = _f(target: 75.143);
      expect((h.days, h.weeks, h.dateKey), (85, 12, '2027-03-14'));
    });

    test('the plan date is the plan arithmetic, called', () {
      for (final pace in ['slow', 'balanced', 'aggressive', 'unknown']) {
        for (final (latest, target, goal) in [
          (80.0, 72.0, 'lose_fat'),
          (95.5, 70.0, 'lose_fat'),
          (60.0, 68.0, 'build_muscle'),
        ]) {
          final weeks = BmrCalculator.projectGoalDate(
            currentKg: latest,
            targetKg: target,
            pacePreference: pace,
          ).weeks;
          expect(
              _f(goal: goal, target: target, latestKg: latest, pace: pace).days,
              (weeks * 7).round(),
              reason: '$pace $latest -> $target');
        }
      }
    });

    test('a trend date is "more than a year" past 364 days', () {
      // 13 kg at 0.25 a week = 52 weeks = 364 days.
      final at = _f(latestKg: 85, trend: _trend(rate: -0.25, now: 85));
      expect((at.kind, at.days, at.beyondHorizon),
          (ForecastKind.onTrack, 364, false));
      final past = _f(latestKg: 85.035, trend: _trend(rate: -0.25, now: 85.035));
      expect((past.days, past.beyondHorizon), (365, true));
    });

    test('a plan date is "more than 2 years" past 728 days', () {
      // Slow pace at 80 kg is 0.2 kg a week: 20.8 kg = 104 weeks.
      final at = _f(target: 59.2, pace: 'slow');
      expect((at.kind, at.days, at.beyondHorizon),
          (ForecastKind.planOnly, 728, false));
      final past = _f(target: 59.17, pace: 'slow');
      expect((past.days, past.beyondHorizon), (729, true));
    });
  });

  // AS2b2 (OI-299): the Captain's Log names the same rates without a goal. Both
  // read the two numbers of weight_trend.dart; toward the goal they agree.
  test('toward the goal, the forecast and weightMovementOf agree', () {
    var seen = <WeightMovement>{};
    for (final cut in [true, false]) {
      for (var i = 0; i <= 200; i++) {
        final toward = i / 100; // 0 to 2 kg a week; the cap at 80 kg is 1.2
        final t = _trend(rate: cut ? -toward : toward, now: 80);
        final kind = _f(
          goal: cut ? 'lose_fat' : 'build_muscle',
          target: cut ? 60 : 100,
          trend: t,
        ).kind;
        final movement = weightMovementOf(t);
        seen.add(movement);
        final expected = switch (movement) {
          WeightMovement.steady => [ForecastKind.notMoving],
          WeightMovement.fastDown ||
          WeightMovement.fastUp =>
            [ForecastKind.planOnly],
          WeightMovement.down ||
          WeightMovement.up =>
            [ForecastKind.onTrack, ForecastKind.behind],
          WeightMovement.unknown => <ForecastKind>[],
        };
        expect(expected, contains(kind), reason: '$cut $toward $movement');
      }
    }
    expect(seen.length, 5, reason: 'every named movement was compared');

    // A trend that is not usable: no movement, and the plan's date.
    final low = _trend(rate: -0.5, now: 80, confidence: FactConfidence.low);
    expect(weightMovementOf(low), WeightMovement.unknown);
    expect(_f(trend: low).kind, ForecastKind.planOnly);
    // The trend line already at the target: dated a week out.
    final there = _trend(rate: -0.5, now: 72);
    expect(weightMovementOf(there), WeightMovement.down);
    expect(_f(trend: there).days, 7);
    // Away from the goal the forecast has one word for every rate, the Log
    // names the direction.
    final away = _trend(rate: 1.3, now: 80);
    expect(weightMovementOf(away), WeightMovement.fastUp);
    expect(_f(trend: away).kind, ForecastKind.notMoving);
  });
}
