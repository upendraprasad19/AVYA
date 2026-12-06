// Weight photo timeline, slice 2b-ii PR B (docs/plans/weight-photo-viewer-graph.md,
// section 4): the Journey card's "Lost Xkg in N weeks" / "At this rate: ~N weeks
// to goal" rule moved into ONE pure function, `journeyTrajectory`, which the
// photo viewer reuses. The card cannot be mounted in a test, so the proof is
// differential: `_oldInline` below is the card's block as it stood BEFORE the
// move, copied statement for statement, and the function must give the same two
// texts for every input.
//
// `_oldInline` is a FROZEN REFERENCE. Never edit it to match the function.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';

/// The Journey card's inline block at `main` 588579ac6
/// (lib/features/profile/screens/profile/journey_timeline.dart:33-62), verbatim.
/// [weightEntries] is the card's list after its sort by date.
(String?, String?) _oldInline(List<MapEntry<DateTime, double>> weightEntries,
    String goal, double targetWeight) {
    // Compute weekly rate and ETA
    String? trajectoryText;
    String? etaText;
    if (weightEntries.length >= 2 && targetWeight > 0) {
      final first = weightEntries.first;
      final last = weightEntries.last;
      final weeksDiff = last.key.difference(first.key).inDays / 7.0;
      if (weeksDiff > 0.5) {
        final totalChange = last.value - first.value;
        final weeklyRate = totalChange / weeksDiff;
        final remaining = targetWeight - last.value;

        if (weeklyRate.abs() > 0.05 && !weeklyRate.isNaN && !weeklyRate.isInfinite) {
          final changeStr = totalChange.abs().toStringAsFixed(1);
          final verb = totalChange < 0 ? 'Lost' : 'Gained';
          trajectoryText = '$verb ${changeStr}kg in ${weeksDiff.toStringAsFixed(0)} weeks';

          // ETA: if moving in the right direction
          final movingRight = (goal.contains('lose') && weeklyRate < 0) ||
              (goal.contains('build') && weeklyRate > 0) ||
              (remaining.abs() < 0.5);
          // OI-191: the date line is allowed only when the goal and the target
          // agree (judged on the last weigh-in); "Lost / Gained" is not gated.
          if (movingRight &&
              remaining.abs() > 0.5 &&
              weeklyRate != 0 &&
              journeyEtaAllowed(
                  goal: goal, lastValue: last.value, target: targetWeight)) {
            final weeksToGo = (remaining / weeklyRate).abs().ceil();
            etaText = 'At this rate: ~$weeksToGo weeks to goal';
          }
        }
      }
    }
  return (trajectoryText, etaText);
}

final _day0 = DateTime(2026, 1, 5);

/// Both implementations on one case: (old, new).
((String?, String?), (String?, String?)) _both(
    String goal, double target, double firstKg, double lastKg, int days) {
  final first = MapEntry(_day0, firstKg);
  final last = MapEntry(_day0.add(Duration(days: days)), lastKg);
  final n = journeyTrajectory(
      goal: goal,
      target: target,
      first: (first.key, first.value),
      last: (last.key, last.value));
  return (
    _oldInline([first, last], goal, target),
    (n.trajectoryText, n.etaText)
  );
}

void _same(String goal, double target, double firstKg, double lastKg, int days,
    {String? trajectory, String? eta, bool checkLiterals = true}) {
  final (old, now) = _both(goal, target, firstKg, lastKg, days);
  final why = '$goal target $target, $firstKg -> $lastKg over $days days';
  expect(now, old, reason: why);
  if (checkLiterals) {
    expect(now.$1, trajectory, reason: why);
    expect(now.$2, eta, reason: why);
  }
}

void main() {
  group('journeyTrajectory equals the card\'s old inline block', () {
    // Exactly representable numbers only (.0 / .5 / .25 / .75), so every
    // boundary below is hit exactly, not approximately.
    test('the table', () {
      // Cut, moving the right way: 90 -> 88 in 28 days, target 82.
      _same('lose_fat', 82, 90, 88, 28,
          trajectory: 'Lost 2.0kg in 4 weeks',
          eta: 'At this rate: ~12 weeks to goal');
      // Cut, the wrong way: the first line only.
      _same('lose_fat', 82, 88, 90, 28, trajectory: 'Gained 2.0kg in 4 weeks');
      // Build, both ways.
      _same('build_muscle', 65, 60, 61, 28,
          trajectory: 'Gained 1.0kg in 4 weeks',
          eta: 'At this rate: ~16 weeks to goal');
      _same('build_muscle', 65, 61, 60, 28, trajectory: 'Lost 1.0kg in 4 weeks');
      // ceil, not round: 6 kg to go at 5 kg a week is 1.2 -> 2 weeks.
      _same('lose_fat', 74, 85, 80, 7,
          trajectory: 'Lost 5.0kg in 1 weeks',
          eta: 'At this rate: ~2 weeks to goal');
      // Maintain and goals with no direction: an ETA only inside 0.5 kg of the
      // target, where "more than 0.5 kg remains" then refuses it.
      _same('general_fitness', 80, 82, 81, 28,
          trajectory: 'Lost 1.0kg in 4 weeks');
      _same('general_fitness', 81.25, 82, 81, 28,
          trajectory: 'Lost 1.0kg in 4 weeks');
      _same('Not set', 80, 82, 81, 28, trajectory: 'Lost 1.0kg in 4 weeks');
      _same('', 80, 82, 81, 28, trajectory: 'Lost 1.0kg in 4 weeks');
      // Three days is under half a week; four is over.
      _same('lose_fat', 82, 90, 89, 3);
      _same('lose_fat', 82, 90, 89, 4,
          trajectory: 'Lost 1.0kg in 1 weeks',
          eta: 'At this rate: ~4 weeks to goal');
      // A flat series.
      _same('lose_fat', 82, 90, 90, 28);
      // A rate of EXACTLY 0.05 kg a week (1 kg over 20 weeks) is not enough;
      // 1 kg over 19 weeks is.
      expect(1.0 / (140 / 7.0) == 0.05, isTrue);
      _same('build_muscle', 90, 80, 81, 140);
      _same('build_muscle', 90, 80, 81, 133,
          trajectory: 'Gained 1.0kg in 19 weeks',
          eta: 'At this rate: ~171 weeks to goal');
      // Remaining exactly 0.5, under it, over it.
      _same('lose_fat', 87.5, 90, 88, 28, trajectory: 'Lost 2.0kg in 4 weeks');
      _same('lose_fat', 87.75, 90, 88, 28,
          trajectory: 'Lost 2.0kg in 4 weeks');
      _same('lose_fat', 87.25, 90, 88, 28,
          trajectory: 'Lost 2.0kg in 4 weeks',
          eta: 'At this rate: ~2 weeks to goal');
      _same('general_fitness', 88.25, 90, 88, 28,
          trajectory: 'Lost 2.0kg in 4 weeks');
      // Goal and target disagree (Cut with a target above the last weigh-in).
      _same('lose_fat', 95, 90, 88, 28, trajectory: 'Lost 2.0kg in 4 weeks');
      // No target; the same day at both ends.
      _same('lose_fat', 0, 90, 88, 28);
      _same('lose_fat', 82, 90, 88, 0);
    });

    test('the old block with fewer than two entries is what the card now does '
        'without ends: no lines', () {
      expect(_oldInline([MapEntry(_day0, 90)], 'lose_fat', 82), (null, null));
      expect(_oldInline(const [], 'lose_fat', 82), (null, null));
      expect(journeyEndsOf(const []), isNull);
    });

    // The sweep's inputs, shared with the per-mutant counts in the plan.
    test('a seeded sweep of 5,000 cases', () {
      final rnd = Random(20261206);
      const goals = [
        'lose_fat', 'build_muscle', 'general_fitness', 'recomp', 'strength',
        'Not set', '', 'lose weight', 'build',
      ];
      const near = [-0.75, -0.5, -0.25, 0.0, 0.25, 0.5, 0.75];
      var withTrajectory = 0;
      var withEta = 0;
      for (var i = 0; i < 5000; i++) {
        final goal = goals[rnd.nextInt(goals.length)];
        final firstKg = 30 + rnd.nextInt(1701) / 10;
        // Half the cases end within 5 kg of the start (a realistic trend).
        final lastKg = rnd.nextBool()
            ? 30 + rnd.nextInt(1701) / 10
            : firstKg + (rnd.nextInt(101) - 50) / 10;
        final days = rnd.nextInt(4) == 0 ? rnd.nextInt(10) : rnd.nextInt(1101);
        final double target;
        switch (rnd.nextInt(4)) {
          case 0:
          case 1:
            target = lastKg + near[rnd.nextInt(near.length)];
          case 2:
            target = 30 + rnd.nextInt(1701) / 10;
          default:
            target = rnd.nextInt(5) == 0 ? 0 : lastKg + rnd.nextInt(41) - 20;
        }
        final (old, now) = _both(goal, target, firstKg, lastKg, days);
        expect(now, old,
            reason: 'case $i: $goal target $target, $firstKg -> $lastKg '
                'over $days days');
        if (old.$1 != null) withTrajectory++;
        if (old.$2 != null) withEta++;
      }
      // The sweep is not vacuous: both lines occur often.
      expect(withTrajectory, greaterThan(2500));
      expect(withEta, greaterThan(200)); // 278 with this seed
    });
  });

  group('journeyEndsOf', () {
    WeightEntryData w(String date, double kg) =>
        WeightEntryData(date: date, weight: kg);

    test('first and last by date, parsed as the card parsed them', () {
      final ends = journeyEndsOf([
        w('2026-11-01', 90),
        w('2026-11-10', 89),
        w('2026-12-01', 88),
      ])!;
      expect(ends.first, (DateTime(2026, 11, 1), 90.0));
      expect(ends.last, (DateTime(2026, 12, 1), 88.0));
    });

    test('fewer than two PARSEABLE entries: null', () {
      expect(journeyEndsOf([w('2026-11-01', 90)]), isNull);
      expect(journeyEndsOf([w('2026-11-01', 90), w('not a date', 88)]), isNull);
      expect(journeyEndsOf([w('soon', 90), w('later', 88)]), isNull);
    });

    test('an unparseable date between or after real ones is skipped', () {
      final ends = journeyEndsOf([
        w('2026-11-01', 90),
        w('2026-11-10', 89),
        w('zzz', 70),
      ])!;
      expect(ends.last, (DateTime(2026, 11, 10), 89.0));
    });

    test('the order is by parsed DATE, not list position; two rows on one '
        'date: the later row is the end', () {
      final ends = journeyEndsOf([
        w('2026-12-01', 88),
        w('2026-11-01', 90),
        w('2026-11-01', 90.4),
        w('2026-12-01', 87.6),
      ])!;
      expect(ends.first, (DateTime(2026, 11, 1), 90.0),
          reason: 'the earliest date; of its two rows the first in the list');
      expect(ends.last, (DateTime(2026, 12, 1), 87.6));
    });

    test('with the rows the app writes (ISO day keys, oldest first from '
        'weightEntriesOf) the ends are the list\'s first and last', () {
      final ends = journeyEndsOf(weightEntriesOf({
        'weight_2026-12-01': {
          'type': 'weight_log', 'date': '2026-12-01', 'weight_kg': 88.0,
        },
        'weight_2026-11-01': {
          'type': 'weight_log', 'date': '2026-11-01', 'weight_kg': 90.0,
        },
        // What the card's old raw loop kept and the shared list drops or adds:
        'weight_2026-12-05': {
          'type': 'weight_log', 'date': '2026-12-05', 'weight_kg': 0,
        },
        'weight_2026-12-06': {
          'type': 'weight_log', 'date': '2026-12-06', 'weight_kg': 'heavy',
        },
        'hc_2026-10-20': {'date': '2026-10-20', 'weight_kg': 91.0},
      }))!;
      expect(ends.first, (DateTime(2026, 10, 20), 91.0),
          reason: 'a row with weight_kg under another key counts, as on Home');
      expect(ends.last, (DateTime(2026, 12, 1), 88.0),
          reason: 'a zero weight and a non-number weight are no weigh-ins');
    });
  });

  group('the card and the rule', () {
    String src(String path) => File(path)
        .readAsLinesSync()
        .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
        .join('\n');

    test('the Journey card calls the shared function on the shared list and '
        'keeps no copy of the rule or a raw box read', () {
      final card =
          src('lib/features/profile/screens/profile/journey_timeline.dart');
      expect(card, contains('journeyTrajectory('));
      expect(card, contains('journeyEndsOf(ref.watch(weightHistoryProvider))'));
      for (final gone in ['weeklyRate', 'weeksDiff', 'healthBox', "'weight_'"]) {
        expect(card, isNot(contains(gone)), reason: gone);
      }
    });
  });
}
