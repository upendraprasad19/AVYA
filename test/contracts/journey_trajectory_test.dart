// The Journey card's "Lost Xkg in N weeks", one pure function:
// `journeyChangeSoFar`. The proof is differential: `_oldInline` below is the
// card's block as it stood before the rule was moved out of it (weight photo
// timeline, slice 2b-ii PR B), copied statement for statement, without its
// second half, the date line that the one forecast sentence replaced (OI-711).
// One word differs on purpose: "in 1 week", where the block said "1 weeks".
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
String? _oldInline(
    List<MapEntry<DateTime, double>> weightEntries, double targetWeight) {
    // Compute weekly rate and ETA
    String? trajectoryText;
    if (weightEntries.length >= 2 && targetWeight > 0) {
      final first = weightEntries.first;
      final last = weightEntries.last;
      final weeksDiff = last.key.difference(first.key).inDays / 7.0;
      if (weeksDiff > 0.5) {
        final totalChange = last.value - first.value;
        final weeklyRate = totalChange / weeksDiff;

        if (weeklyRate.abs() > 0.05 && !weeklyRate.isNaN && !weeklyRate.isInfinite) {
          final changeStr = totalChange.abs().toStringAsFixed(1);
          final verb = totalChange < 0 ? 'Lost' : 'Gained';
          trajectoryText = '$verb ${changeStr}kg in ${weeksDiff.toStringAsFixed(0)} weeks';
        }
      }
    }
  return trajectoryText;
}

final _day0 = DateTime(2026, 1, 5);

/// Both implementations on one case: (old, with its one word put right; new).
(String?, String?) _both(double target, double firstKg, double lastKg, int days) {
  final first = MapEntry(_day0, firstKg);
  final last = MapEntry(_day0.add(Duration(days: days)), lastKg);
  return (
    _oldInline([first, last], target)
        ?.replaceFirst(RegExp(r' in 1 weeks$'), ' in 1 week'),
    journeyChangeSoFar(
        target: target,
        first: (first.key, first.value),
        last: (last.key, last.value))
  );
}

void _same(double target, double firstKg, double lastKg, int days, String? line) {
  final (old, now) = _both(target, firstKg, lastKg, days);
  final why = 'target $target, $firstKg -> $lastKg over $days days';
  expect(now, old, reason: why);
  expect(now, line, reason: why);
}

void main() {
  group('journeyChangeSoFar equals the card\'s old inline block', () {
    // Exactly representable numbers only (.0 / .5 / .25 / .75), so every
    // boundary below is hit exactly, not approximately.
    test('the table', () {
      _same(82, 90, 88, 28, 'Lost 2.0kg in 4 weeks');
      _same(82, 88, 90, 28, 'Gained 2.0kg in 4 weeks');
      _same(65, 60, 61, 28, 'Gained 1.0kg in 4 weeks');
      // One week, from 4 to 10 days; two from 11.
      _same(74, 85, 80, 7, 'Lost 5.0kg in 1 week');
      _same(82, 90, 89, 10, 'Lost 1.0kg in 1 week');
      _same(82, 90, 89, 11, 'Lost 1.0kg in 2 weeks');
      // Three days is under half a week; four is over.
      _same(82, 90, 89, 3, null);
      _same(82, 90, 89, 4, 'Lost 1.0kg in 1 week');
      // A flat series.
      _same(82, 90, 90, 28, null);
      // A rate of EXACTLY 0.05 kg a week (1 kg over 20 weeks) is not enough;
      // 1 kg over 19 weeks is.
      expect(1.0 / (140 / 7.0) == 0.05, isTrue);
      _same(90, 80, 81, 140, null);
      _same(90, 80, 81, 133, 'Gained 1.0kg in 19 weeks');
      // At the target, past it, or away from it: the change is said all the same.
      _same(88, 90, 88, 28, 'Lost 2.0kg in 4 weeks');
      _same(95, 90, 88, 28, 'Lost 2.0kg in 4 weeks');
      // No target; the same day at both ends.
      _same(0, 90, 88, 28, null);
      _same(82, 90, 88, 0, null);
    });

    test('the old block with fewer than two entries is what the card now does '
        'without ends: no line', () {
      expect(_oldInline([MapEntry(_day0, 90)], 82), isNull);
      expect(_oldInline(const [], 82), isNull);
      expect(journeyEndsOf(const []), isNull);
    });

    test('a seeded sweep of 5,000 cases', () {
      final rnd = Random(20261206);
      var said = 0;
      for (var i = 0; i < 5000; i++) {
        final firstKg = 30 + rnd.nextInt(1701) / 10;
        // Half the cases end within 5 kg of the start (a realistic trend).
        final lastKg = rnd.nextBool()
            ? 30 + rnd.nextInt(1701) / 10
            : firstKg + (rnd.nextInt(101) - 50) / 10;
        final days = rnd.nextInt(4) == 0 ? rnd.nextInt(10) : rnd.nextInt(1101);
        final target =
            rnd.nextInt(20) == 0 ? 0.0 : 30 + rnd.nextInt(1701) / 10;
        final (old, now) = _both(target, firstKg, lastKg, days);
        expect(now, old,
            reason: 'case $i: target $target, $firstKg -> $lastKg '
                'over $days days');
        if (old != null) said++;
      }
      // The sweep is not vacuous: the line occurs often.
      expect(said, greaterThan(2500));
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
      expect(card, contains('journeyChangeSoFar('));
      expect(card, isNot(contains('goalForecast')), reason: 'nothing about the future');
      expect(card, contains('journeyEndsOf(ref.watch(weightHistoryProvider))'));
      for (final gone in ['weeklyRate', 'weeksDiff', 'healthBox', "'weight_'"]) {
        expect(card, isNot(contains(gone)), reason: gone);
      }
    });
  });
}
