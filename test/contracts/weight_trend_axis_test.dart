// OI-645, founder web observations 3 and 8 (2026-12-07): the weight graph's
// left labels printed on top of each other (81 / 80, 70 / 68) because the
// axis ends were not on a step. The axis rules, pure.
import 'dart:math';

// The chart library's own tick loop: the sweep below runs it, not a copy.
// ignore: implementation_imports
import 'package:fl_chart/src/chart/base/axis_chart/axis_chart_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';

bool _isMultiple(double v, double step) {
  final q = v / step;
  return (q - q.roundToDouble()).abs() < 1e-9;
}

int _intervals(({double min, double max, double step}) a) =>
    ((a.max - a.min) / a.step).round();

void main() {
  group('weightTrendYAxis', () {
    test('the founder case 68.4 to 80.6 with a 70 kg goal inside', () {
      final a = weightTrendYAxis(68.4, 80.6);
      expect(a, (min: 65.0, max: 85.0, step: 5.0));
    });

    test('the founder case 79.6 to 81.2', () {
      final a = weightTrendYAxis(79.6, 81.2);
      expect(a, (min: 79.0, max: 81.5, step: 0.5));
    });

    test('a flat series is never a zero-height plot', () {
      final a = weightTrendYAxis(75, 75);
      expect(a, (min: 74.5, max: 75.5, step: 0.5));
    });

    test('float noise does not add an interval', () {
      expect(weightTrendYAxis(79.6, 81.2),
          weightTrendYAxis(79.6, 81.20000000000001));
    });

    test('the viewer asks for three intervals', () {
      final a = weightTrendYAxis(70, 90, maxIntervals: 3);
      expect(a, (min: 60.0, max: 100.0, step: 20.0));
    });

    test('a range no step fits falls back to the largest step', () {
      final a = weightTrendYAxis(30, 430);
      expect(a.step, 50);
      expect(a.min <= 30 && a.max >= 430, isTrue);
    });

    test('arguments in the wrong order are the same axis', () {
      expect(weightTrendYAxis(81.2, 79.6), weightTrendYAxis(79.6, 81.2));
    });

    test('sweep: ends on step multiples, headroom, the smallest step that fits',
        () {
      final rnd = Random(20261207);
      for (var n = 0; n < 2000; n++) {
        final lo = 30 + rnd.nextDouble() * 170;
        final hi = lo + rnd.nextDouble() * (n.isEven ? 3 : 50);
        for (final maxIntervals in [3, 5]) {
          final a = weightTrendYAxis(lo, hi, maxIntervals: maxIntervals);
          final why = 'lo $lo hi $hi max $maxIntervals -> $a';
          expect(_isMultiple(a.min, a.step), isTrue, reason: why);
          expect(_isMultiple(a.max, a.step), isTrue, reason: why);
          // Headroom: the data never touches an end.
          expect(a.min < lo, isTrue, reason: why);
          expect(a.max > hi, isTrue, reason: why);
          final count = _intervals(a);
          expect(count >= 2 && count <= maxIntervals, isTrue, reason: why);
          // No smaller step would have fitted.
          final i = kWeightTrendYSteps.indexOf(a.step);
          if (i > 0) {
            final s = kWeightTrendYSteps[i - 1];
            final pad = max(0.3, (hi - lo) * 0.08);
            final smaller = ((hi + pad) / s - 1e-9).ceil() -
                ((lo - pad) / s + 1e-9).floor();
            expect(smaller > maxIntervals, isTrue, reason: why);
          }
        }
      }
    });
  });

  test('weightTrendYLabel: whole kilograms from a 1 kg step, a decimal under',
      () {
    expect(weightTrendYLabel(80, 1), '80');
    expect(weightTrendYLabel(80, 5), '80');
    expect(weightTrendYLabel(79.5, 0.5), '79.5');
    expect(weightTrendYLabel(80, 0.5), '80.0');
  });

  group('bottom labels', () {
    test('the day up to 180 days, the month above', () {
      final d = DateTime.utc(2026, 8, 12);
      expect(weightTrendXLabel(d, 180), '12 Aug');
      expect(weightTrendXLabel(d, 181), 'Aug 2026');
      expect(weightTrendXLabelChars(180), 6);
      expect(weightTrendXLabelChars(181), 8);
    });

    test('as many labels as the width holds, between 2 and 5', () {
      // plot width, characters -> intervals (labels - 1).
      expect(weightTrendXIntervals(150, 6), 2);
      expect(weightTrendXIntervals(150, 8), 1);
      expect(weightTrendXIntervals(250, 6), 4);
      expect(weightTrendXIntervals(250, 8), 3);
      expect(weightTrendXIntervals(400, 6), 4);
      expect(weightTrendXIntervals(400, 8), 4);
      expect(weightTrendXIntervals(40, 8), 1, reason: 'never under 2 labels');
    });

    test('the labels and their gaps fit the width whenever 3 or more are drawn',
        () {
      for (var w = 100.0; w <= 600; w += 7) {
        for (final chars in [6, 8]) {
          final labels = weightTrendXIntervals(w, chars) + 1;
          if (labels < 3) continue;
          final used =
              labels * chars * kWeightTrendXCharWidth + (labels - 1) * 14;
          expect(used <= w, isTrue, reason: 'w $w chars $chars');
        }
      }
    });

    test('the interval is never under a day (a hair under, by design)', () {
      expect(weightTrendXInterval(3, 4), closeTo(1, 1e-6));
      expect(weightTrendXInterval(4, 4), closeTo(1, 1e-6));
      expect(weightTrendXInterval(90, 4), closeTo(22.5, 1e-6));
      expect(weightTrendXInterval(90, 4) < 22.5, isTrue);
    });

    test('sweep through the chart library\'s own tick loop: the labels are '
        'distinct days, the first is day 0 and none is past the last day', () {
      for (var maxX = 1; maxX <= 1500; maxX++) {
        for (var n = 1; n <= 4; n++) {
          final interval = weightTrendXInterval(maxX.toDouble(), n);
          final ticks = AxisChartHelper()
              .iterateThroughAxis(
                min: 0,
                max: maxX.toDouble(),
                baseLine: 0,
                interval: interval,
                // ignore: avoid_redundant_argument_values
                minIncluded: true,
                maxIncluded: false,
              )
              .toList();
          final days = [for (final t in ticks) t.round()];
          final why = 'maxX $maxX n $n ticks $ticks';
          expect(days.toSet().length, days.length, reason: why);
          expect(days.first, 0, reason: why);
          expect(days.last, maxX, reason: why);
          expect(days.length, maxX <= n ? maxX + 1 : n + 1, reason: why);
        }
      }
    });
  });

  test('gold dots: 3 up to 60 days, 2 up to 120, not drawn above', () {
    expect(weightTrendGoldDotRadius(2), 3);
    expect(weightTrendGoldDotRadius(60), 3);
    expect(weightTrendGoldDotRadius(61), 2);
    expect(weightTrendGoldDotRadius(120), 2);
    expect(weightTrendGoldDotRadius(121), 0);
    expect(kWeightTrendPhotoDotRadius, 4.5);
  });
}
