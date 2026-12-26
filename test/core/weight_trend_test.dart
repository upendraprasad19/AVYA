// AS1b (OI-703): the ONE smoothed weight trend. Plan
// docs/plans/athlete-state-as1b.md §2, T1.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';

const _today = '2026-12-19';

/// The day key [index] days into a window of [length] days that ends on [today].
String _key(int index, {String today = _today, int length = 28}) =>
    dayKeyOf(parseDayKey(today)!.subtract(Duration(days: length - 1 - index)));

/// Weigh-ins by day index of the window (0 = its first day).
List<(String, double)> _ins(
  Map<int, double> byIndex, {
  String today = _today,
  int length = 28,
}) {
  final keys = byIndex.keys.toList()..sort();
  return [
    for (final i in keys) (_key(i, today: today, length: length), byIndex[i]!),
  ];
}

/// A steady series: [startKg] on day 0, changing [kgPerWeek], on [days].
Map<int, double> _steady(Iterable<int> days,
        {double startKg = 80, double kgPerWeek = -0.5}) =>
    {for (final d in days) d: startKg + kgPerWeek * d / 7};

Iterable<int> _range(int from, int to) =>
    [for (var i = from; i <= to; i++) i];

void main() {
  group('FactConfidence', () {
    test('storage names and usable', () {
      expect(
        {for (final c in FactConfidence.values) c: (c.storageName, c.usable)},
        {
          FactConfidence.notEnoughData: ('not_enough_data', false),
          FactConfidence.low: ('low', false),
          FactConfidence.medium: ('medium', true),
          FactConfidence.high: ('high', true),
        },
      );
    });
  });

  group('window', () {
    test('28 IST days ending today; keys reported', () {
      final t = weightTrend(_ins(_steady(_range(0, 27))), todayKey: _today);
      expect(t.fromKey, '2026-11-22');
      expect(t.toKey, _today);
      expect((t.earlyDays, t.lateDays), (14, 14));
    });

    test('an unparsable today: not enough data, no keys', () {
      final t = weightTrend(_ins(_steady(_range(0, 27))), todayKey: 'today');
      expect(t.confidence, FactConfidence.notEnoughData);
      expect((t.fromKey, t.toKey, t.kgPerWeek, t.nowKg), (null, null, null, null));
    });

    test('weigh-ins before the window and after today are ignored', () {
      final inside = _ins(_steady(_range(0, 27)));
      final t = weightTrend(
        [
          ('2026-11-21', 200.0), // the day before the window
          ...inside,
          ('2026-12-20', 10.0), // tomorrow
        ],
        todayKey: _today,
      );
      expect(t, weightTrend(inside, todayKey: _today));
    });

    test('a repeated day keeps its LAST entry and counts once', () {
      final inside = _ins(_steady(_range(0, 27)));
      final doubled = [
        for (final w in inside) ...[(w.$1, 500.0), w],
      ];
      final t = weightTrend(doubled, todayKey: _today);
      expect(t, weightTrend(inside, todayKey: _today));
      expect((t.earlyDays, t.lateDays), (14, 14));
    });

    test('a weight that is not a finite number above 0 is ignored', () {
      final inside = _ins(_steady([1, 4, 8, 12, 15, 19, 23, 27]));
      final clean = weightTrend(inside, todayKey: _today);
      for (final bad in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
        0.0,
        -80.0,
      ]) {
        final t = weightTrend(
          [...inside, (_key(6), bad), (_key(20), bad)]
            ..sort((a, b) => a.$1.compareTo(b.$1)),
          todayKey: _today,
        );
        expect(t, clean, reason: 'a weigh-in of $bad');
      }
    });

    test('sinceKey inside the window shortens it', () {
      // Goal changed 16 days ago (day index 12 of the 28): L = 16.
      final ins = _ins(_steady(_range(0, 27)));
      final t = weightTrend(ins, todayKey: _today, sinceKey: _key(12));
      expect(t.fromKey, _key(12));
      expect((t.earlyDays, t.lateDays), (8, 8));
      expect(t.centreGapDays, 8.0);
      expect(t.confidence, FactConfidence.low);
      expect(t.kgPerWeek, -0.5);
    });

    test('sinceKey before the window, absent or unparsable: the full window',
        () {
      final ins = _ins(_steady(_range(0, 27)));
      final full = weightTrend(ins, todayKey: _today);
      expect(weightTrend(ins, todayKey: _today, sinceKey: '2026-01-01'), full);
      expect(weightTrend(ins, todayKey: _today, sinceKey: 'not-a-day'), full);
      expect(weightTrend(ins, todayKey: _today, sinceKey: _key(0)), full);
    });

    test('sinceKey equal to today: one day, not enough data', () {
      final t = weightTrend(_ins(_steady(_range(0, 27))),
          todayKey: _today, sinceKey: _today);
      expect(t.confidence, FactConfidence.notEnoughData);
      expect((t.fromKey, t.toKey), (_today, _today));
      expect((t.earlyDays, t.lateDays), (0, 1));
    });

    test('sinceKey after today: not enough data, nothing counted', () {
      final t = weightTrend(_ins(_steady(_range(0, 27))),
          todayKey: _today, sinceKey: '2026-12-25');
      expect(t.confidence, FactConfidence.notEnoughData);
      expect((t.earlyDays, t.lateDays, t.kgPerWeek), (0, 0, null));
      expect((t.fromKey, t.toKey), ('2026-12-25', _today));
    });

    test('a window across a month end and a year end', () {
      const today = '2027-01-10';
      final t = weightTrend(
        _ins(_steady(_range(0, 27)), today: today),
        todayKey: today,
      );
      expect(t.fromKey, '2026-12-14');
      expect(t.kgPerWeek, -0.5);
      expect(t.confidence, FactConfidence.high);
    });
  });

  group('halves and medians', () {
    test('an odd window: the middle day belongs to the later half', () {
      // L = 27: early = days 0-12 (13 days), late = days 13-26 (14 days).
      final t = weightTrend(
        _ins(_steady(_range(0, 26)), length: 27),
        todayKey: _today,
        sinceKey: _key(0, length: 27),
      );
      expect((t.earlyDays, t.lateDays), (13, 14));
      // Day medians 6 and 19.5.
      expect(t.centreGapDays, 13.5);
      expect(t.kgPerWeek, -0.5);
    });

    test('an even count takes the mean of the two middle values', () {
      // Early weights 80, 81, 83, 90 on days 0, 2, 4, 6: medians 82 and 3.
      // Late weights 84 x4 on days 20, 22, 24, 26: medians 84 and 23.
      final t = weightTrend(
        _ins({0: 80, 2: 81, 4: 83, 6: 90, 20: 84, 22: 84, 24: 84, 26: 84}),
        todayKey: _today,
      );
      expect(t.centreGapDays, 20.0);
      expect(t.kgPerWeek, 0.7); // 2 kg over 20 days
    });

    test('an odd count takes the middle value', () {
      // Early 80, 81, 90 on days 0, 1, 13: medians 81 and 1.
      // Late 82, 82, 82 on days 15, 20, 27: medians 82 and 20.
      final t = weightTrend(
        _ins({0: 80, 1: 81, 13: 90, 15: 82, 20: 82, 27: 82}),
        todayKey: _today,
      );
      expect(t.centreGapDays, 19.0);
      expect(t.kgPerWeek, 0.368); // 1 kg over 19 days = 0.36842 a week
    });
  });

  group('the rate', () {
    test('steady 0.5 kg a week, daily', () {
      final t = weightTrend(_ins(_steady(_range(0, 27))), todayKey: _today);
      expect(t.kgPerWeek, -0.5);
      expect(t.centreGapDays, 14.0);
      expect(t.confidence, FactConfidence.high);
      // The line's value today equals the last weigh-in.
      expect(t.nowKg, closeTo(80 - 0.5 * 27 / 7, 1e-9));
    });

    test('bunched at the far ends (days 0-3 and 24-27): the true rate', () {
      final t = weightTrend(
        _ins(_steady([0, 1, 2, 3, 24, 25, 26, 27])),
        todayKey: _today,
      );
      expect(t.kgPerWeek, -0.5);
      expect(t.centreGapDays, 24.0);
      expect(t.confidence, FactConfidence.medium);
    });

    test('bunched at the boundary (days 10-13 and 14-17): the true rate, low',
        () {
      final t = weightTrend(
        _ins(_steady([10, 11, 12, 13, 14, 15, 16, 17])),
        todayKey: _today,
      );
      expect(t.kgPerWeek, -0.5);
      expect(t.centreGapDays, 4.0);
      expect(t.confidence, FactConfidence.low);
    });

    test('days 0-3 and 14-17, nothing since: low (last weigh-in 10 days old)',
        () {
      final t = weightTrend(
        _ins(_steady([0, 1, 2, 3, 14, 15, 16, 17])),
        todayKey: _today,
      );
      expect(t.centreGapDays, 14.0);
      expect(t.confidence, FactConfidence.low);
    });

    test('flat, 4 days a half, one day 2 kg high: no rate', () {
      final t = weightTrend(
        _ins({1: 82, 4: 80, 8: 80, 12: 80, 15: 80, 19: 80, 23: 80, 27: 80}),
        todayKey: _today,
      );
      expect(t.kgPerWeek, 0.0);
      expect(t.confidence, FactConfidence.medium);
    });

    test('flat, daily, one day 2 kg high: no rate', () {
      final byDay = {for (final d in _range(0, 27)) d: 80.0};
      byDay[5] = 82;
      final t = weightTrend(_ins(byDay), todayKey: _today);
      expect(t.kgPerWeek, 0.0);
      expect(t.confidence, FactConfidence.high);
    });

    test('one implausible weigh-in (600 kg) moves the rate by under 0.1 a week',
        () {
      // On a MOVING series an extra day shifts the half's median to a
      // neighbouring weigh-in, so the rate is not untouched: it moves by the
      // gap between two neighbours (0.067 kg a week here). A mean of the same
      // half would move it by more than 50 kg a week.
      final clean = _steady([1, 4, 8, 12, 15, 19, 23, 27]);
      expect(weightTrend(_ins(clean), todayKey: _today).kgPerWeek, -0.5);
      final t = weightTrend(_ins({...clean, 6: 600}), todayKey: _today);
      expect(t.kgPerWeek, -0.567);
      expect(t.confidence, FactConfidence.medium);
    });

    test('rounded to 3 decimals: a gain of 0.2 kg over two weeks is exactly 0.1',
        () {
      final up = {
        for (final d in _range(0, 13)) d: 80.0,
        for (final d in _range(14, 27)) d: 80.2,
      };
      final down = {
        for (final d in _range(0, 13)) d: 80.2,
        for (final d in _range(14, 27)) d: 80.0,
      };
      // Unrounded these are 0.10000000000000142 and -0.0999999999999987.
      expect(weightTrend(_ins(up), todayKey: _today).kgPerWeek, 0.1);
      expect(weightTrend(_ins(down), todayKey: _today).kgPerWeek, -0.1);
    });

    test('a zero rate is 0.0, never -0.0', () {
      final t = weightTrend(
        _ins({for (final d in _range(0, 27)) d: 80.0}),
        todayKey: _today,
      );
      expect(t.kgPerWeek!.isNegative, isFalse);
    });
  });

  group('the known limit: a step reads as a rate', () {
    test('80 kg for 14 days then 82: +1.0 a week, nowKg clamped to 82', () {
      final t = weightTrend(
        _ins({
          for (final d in _range(0, 13)) d: 80.0,
          for (final d in _range(14, 27)) d: 82.0,
        }),
        todayKey: _today,
      );
      expect(t.kgPerWeek, 1.0);
      // Unclamped the line would be at 82.93: above every logged weight.
      expect(t.nowKg, 82.0);
      expect(t.confidence, FactConfidence.high);
    });

    test('up 2 kg for a week and back: +0.5 a week, nowKg 81.46', () {
      final t = weightTrend(
        _ins({
          for (final d in _range(0, 13)) d: 80.0,
          for (final d in _range(14, 20)) d: 82.0,
          for (final d in _range(21, 27)) d: 80.0,
        }),
        todayKey: _today,
      );
      expect(t.kgPerWeek, 0.5);
      expect(t.nowKg, closeTo(81.4643, 1e-4));
    });

    test('the clamp also binds below: nowKg never under the late low', () {
      final t = weightTrend(
        _ins({
          for (final d in _range(0, 13)) d: 82.0,
          for (final d in _range(14, 27)) d: 80.0,
        }),
        todayKey: _today,
      );
      expect(t.kgPerWeek, -1.0);
      expect(t.nowKg, 80.0);
    });
  });

  // AS4a-1: what the scatter of the weigh-ins says about the rate, and a window
  // of another length.
  group('the error of the rate', () {
    test('weights on a line: none, whatever the rate', () {
      for (final rate in [-0.5, 0.0, 0.7]) {
        final t = weightTrend(_ins(_steady(_range(0, 27), kgPerWeek: rate)),
            todayKey: _today);
        expect(t.kgPerWeekError, 0.0, reason: '$rate');
      }
    });

    test('by hand: 81, 79, 81, 79 on four days of each half', () {
      final t = weightTrend(
          _ins({0: 81, 4: 79, 8: 81, 12: 79, 14: 81, 18: 79, 22: 81, 26: 79}),
          todayKey: _today);
      // Middle 80, rate 0, gap 14 days. A half: four squares of 1, over 3,
      // over 4: 1/3. 1.25 x sqrt(2/3) = 1.0206 kg in 2 weeks.
      expect((t.kgPerWeek, t.centreGapDays), (0.0, 14.0));
      expect(t.kgPerWeekError, 0.51);
    });

    test('by hand: scatter in one half, round a falling line', () {
      // 0.7 kg a week down; day 0 is 0.6 over the line, day 12 as much under.
      double line(int d) => 80 - 0.1 * d;
      final t = weightTrend(
          _ins({
            0: line(0) + 0.6,
            4: line(4),
            8: line(8),
            12: line(12) - 0.6,
            for (final d in [14, 18, 22, 26]) d: line(d),
          }),
          todayKey: _today);
      expect((t.kgPerWeek, t.centreGapDays), (-0.7, 14.0));
      // 2 x 0.36 over 3 over 4 = 0.06. 1.25 x sqrt(0.06) / 2 = 0.1531.
      expect(t.kgPerWeekError, 0.153);
    });

    test('set wherever a rate is, and only there', () {
      final low = weightTrend(_ins(_steady([0, 3, 20, 27])), todayKey: _today);
      expect(low.confidence, FactConfidence.low);
      expect((low.kgPerWeek == null, low.kgPerWeekError == null), (false, false));
      final none = weightTrend(_ins(_steady([0, 20, 27])), todayKey: _today);
      expect((none.kgPerWeek, none.kgPerWeekError), (null, null));
    });
  });

  group('a window of another length', () {
    test('56 days: its first day, its halves and its full length for high', () {
      List<(String, double)> daily(int n) => _ins(
          _steady(_range(56 - n, 55)), length: 56);
      final t = weightTrend(daily(56), todayKey: _today, windowDays: 56);
      expect(t.fromKey, _key(0, length: 56));
      expect((t.earlyDays, t.lateDays, t.centreGapDays), (28, 28, 28.0));
      expect((t.kgPerWeek, t.confidence), (-0.5, FactConfidence.high));
      // 40 days of the 56: the goal was set then.
      final cut = weightTrend(daily(56),
          todayKey: _today, windowDays: 56, sinceKey: _key(16, length: 56));
      expect(cut.fromKey, _key(16, length: 56));
      expect((cut.earlyDays, cut.lateDays), (20, 20));
      expect(cut.confidence, FactConfidence.medium);
    });

    test('28 is what a reader has that asks for none', () {
      final ins = _ins(_steady(_range(0, 55)), length: 56);
      expect(weightTrend(ins, todayKey: _today),
          weightTrend(ins, todayKey: _today, windowDays: 28));
      expect(weightTrend(ins, todayKey: _today).earlyDays, 14);
    });
  });

  group('confidence', () {
    WeightTrend at(Iterable<int> early, Iterable<int> late,
            {int length = 28}) =>
        weightTrend(
          _ins(_steady([...early, ...late]), length: length),
          todayKey: _today,
          sinceKey: length == 28 ? null : _key(0, length: length),
        );

    test('days in the thinner half: 1, 2, 3, 4, 7', () {
      expect(at([3], [15, 19, 23, 27]).confidence,
          FactConfidence.notEnoughData);
      expect(at([3, 9], [15, 19, 23, 27]).confidence, FactConfidence.low);
      expect(at([1, 5, 9], [15, 19, 23, 27]).confidence, FactConfidence.low);
      expect(at([1, 4, 8, 12], [15, 19, 23, 27]).confidence,
          FactConfidence.medium);
      expect(at([1, 4, 8, 12], [15, 19, 23]).confidence, FactConfidence.low);
      expect(at(_range(0, 5), _range(14, 27)).confidence,
          FactConfidence.medium); // 6 and 14
      expect(at(_range(0, 6), _range(14, 27)).confidence,
          FactConfidence.high); // 7 and 14
      expect(at(_range(0, 13), _range(21, 27)).confidence,
          FactConfidence.high); // 14 and 7
    });

    test('not enough data carries the counts and no numbers', () {
      final t = at([3], [15, 19, 23, 27]);
      expect((t.earlyDays, t.lateDays), (1, 4));
      expect((t.kgPerWeek, t.nowKg, t.centreGapDays), (null, null, null));
      expect(at([1, 4, 8, 12], []).confidence, FactConfidence.notEnoughData);
      expect(at([], [15, 19, 23, 27]).confidence, FactConfidence.notEnoughData);
    });

    test('window length: 13, 14, 15, 27, 28', () {
      WeightTrend daily(int length) =>
          at(_range(0, length ~/ 2 - 1), _range(length ~/ 2, length - 1),
              length: length);
      expect(daily(13).confidence, FactConfidence.notEnoughData);
      // L = 14 and 15: usable day counts, but the centres are 7 and 7.5 apart.
      expect(daily(14).confidence, FactConfidence.low);
      expect(daily(14).centreGapDays, 7.0);
      expect(daily(15).confidence, FactConfidence.low);
      // L = 20 is the first window whose centres are 10 days apart.
      expect(daily(19).confidence, FactConfidence.low);
      expect(daily(20).confidence, FactConfidence.medium);
      expect(daily(20).centreGapDays, 10.0);
      // A full 7 days in each half is `high` only in the full window.
      expect(daily(27).confidence, FactConfidence.medium);
      expect(daily(28).confidence, FactConfidence.high);
    });

    test('centre gap: 9.5 is low, 10 is medium', () {
      // Early days 4, 5, 6, 7 (median 5.5) against a late median of 15.5; then
      // early 5, 6, 7, 8 (median 6.5) against a late median of 16.
      expect(at([4, 5, 6, 7], [14, 15, 16, 27]).centreGapDays, 10.0);
      expect(at([4, 5, 6, 7], [14, 15, 16, 27]).confidence,
          FactConfidence.medium);
      expect(at([5, 6, 7, 8], [14, 15, 17, 27]).centreGapDays, 9.5);
      expect(at([5, 6, 7, 8], [14, 15, 17, 27]).confidence,
          FactConfidence.low);
    });

    test('the last weigh-in 7 days old is fine, 8 days old is low', () {
      // Day 20 is 7 days before day 27; day 19 is 8.
      expect(at([1, 4, 8, 12], [14, 16, 18, 20]).confidence,
          FactConfidence.medium);
      expect(at([1, 4, 8, 12], [14, 16, 18, 19]).confidence,
          FactConfidence.low);
    });
  });

  // AS2b2 (OI-299): what a rate is called. The trend is built by hand.
  group('weightMovementOf', () {
    WeightMovement of(double? rate,
            {double? now = 80, FactConfidence c = FactConfidence.medium}) =>
        weightMovementOf((
          confidence: c,
          kgPerWeek: rate,
          kgPerWeekError: 0.05,
          nowKg: now,
          earlyDays: 4,
          lateDays: 4,
          centreGapDays: 14,
          fromKey: '2026-11-22',
          toKey: _today,
        ));

    test('0.1 kg a week is still steady; a thousandth more is not', () {
      expect(of(0), WeightMovement.steady);
      expect(of(0.1), WeightMovement.steady);
      expect(of(-0.1), WeightMovement.steady);
      expect(of(0.101), WeightMovement.up);
      expect(of(-0.101), WeightMovement.down);
    });

    test('1.5% of the trend weight is still a pace; more is fast', () {
      // 1.5% of 80 kg is 1.2 kg; of 50 kg, 0.75 kg.
      expect(of(-1.2), WeightMovement.down);
      expect(of(-1.201), WeightMovement.fastDown);
      expect(of(1.2), WeightMovement.up);
      expect(of(1.201), WeightMovement.fastUp);
      expect(of(-1.2, now: 50), WeightMovement.fastDown);
    });

    test('a trend that is not usable has no movement', () {
      for (final c in [FactConfidence.notEnoughData, FactConfidence.low]) {
        expect(of(-0.5, c: c), WeightMovement.unknown);
      }
      expect(of(-0.5, c: FactConfidence.high), WeightMovement.down);
      expect(of(null), WeightMovement.unknown);
      expect(of(-0.5, now: null), WeightMovement.unknown);
    });
  });
}
