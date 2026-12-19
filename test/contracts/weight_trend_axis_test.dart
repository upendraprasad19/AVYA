// The weight graph's axis rules, pure. OI-645 (founder web observations 3 and
// 8, 2026-12-07): left labels must never print on top of each other. Founder
// 2026-12-14 (plan docs/plans/weight-graph-fit-axis.md): the left axis is
// fitted to the drawn values (it used to snap out to whole steps and drew 65
// to 85 for weigh-ins of 72.5 to 80.3); only step multiples inside it are
// labelled, because the graph turns the library's end labels off.
import 'dart:math';

// The chart library's own tick loop: the sweeps below run it, not a copy.
// ignore: implementation_imports
import 'package:fl_chart/src/chart/base/axis_chart/axis_chart_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';

typedef _Axis = ({double min, double max, double step});

/// The left labels the graph draws: the library's loop with both ends off,
/// exactly as `WeightTrendGraph` configures its left titles.
List<double> _labels(_Axis a) => AxisChartHelper()
    .iterateThroughAxis(
      min: a.min,
      max: a.max,
      baseLine: 0,
      interval: a.step,
      minIncluded: false,
      maxIncluded: false,
    )
    .toList();

bool _isMultiple(double v, double step) {
  final q = v / step;
  return (q - q.roundToDouble()).abs() < 1e-6;
}

/// [labels] equal [expected] within 1e-6, allowing one extra label within
/// 1e-6 of an end (the library compares the ends with an exact `==`).
void _expectLabels(_Axis a, List<double> expected) {
  final got = [
    for (final l in _labels(a))
      if ((l - a.min).abs() > 1e-6 && (l - a.max).abs() > 1e-6) l,
  ];
  expect(got.length, expected.length, reason: '$a -> ${_labels(a)}');
  for (var i = 0; i < got.length; i++) {
    expect(got[i], closeTo(expected[i], 1e-6), reason: '$a -> $got');
  }
}

void _expectAxis(_Axis a, double min, double max, double step) {
  expect(a.min, closeTo(min, 1e-9), reason: '$a');
  expect(a.max, closeTo(max, 1e-9), reason: '$a');
  expect(a.step, step, reason: '$a');
}

void main() {
  group('weightTrendYAxis', () {
    test('the founder case (2026-12-14): 72.5 to 80.3 fills the plot', () {
      final a = weightTrendYAxis(72.5, 80.3);
      _expectAxis(a, 71.876, 80.924, 2);
      _expectLabels(a, [72, 74, 76, 78, 80]);
      // The line spans 86% of the axis (it was 39% on 65..85).
      expect((80.3 - 72.5) / (a.max - a.min), greaterThan(0.85));
    });

    test('68.4 to 80.6: three labels a 5 kg step apart', () {
      final a = weightTrendYAxis(68.4, 80.6);
      _expectAxis(a, 67.424, 81.576, 5);
      _expectLabels(a, [70, 75, 80]);
    });

    test('79.6 to 81.2', () {
      final a = weightTrendYAxis(79.6, 81.2);
      _expectAxis(a, 79.3, 81.5, 0.5);
      _expectLabels(a, [79.5, 80, 80.5, 81]);
    });

    test('a flat series is drawn across the 2 kg minimum span', () {
      final a = weightTrendYAxis(75, 75);
      _expectAxis(a, 74, 76, 0.5);
      _expectLabels(a, [74.5, 75, 75.5]);
      expect(kWeightTrendYMinSpan, 2.0);
    });

    test('the minimum span is continuous around 2 kg', () {
      // Padded spans 1.9, 2.0 and 2.1 (pad 0.3 each side for these ranges).
      final a = weightTrendYAxis(80, 81.3);
      final b = weightTrendYAxis(80, 81.4);
      final c = weightTrendYAxis(80, 81.5);
      // 79.7..81.6 is 1.9 kg: widened about its middle 80.65.
      _expectAxis(a, 79.65, 81.65, 0.5);
      _expectAxis(b, 79.7, 81.7, 0.5);
      _expectAxis(c, 79.7, 81.8, 0.5);
    });

    test('float noise in the input does not change the axis', () {
      final a = weightTrendYAxis(79.6, 81.2);
      final b = weightTrendYAxis(79.6, 81.20000000000001);
      _expectAxis(b, a.min, a.max, a.step);
    });

    test('the viewer asks for three intervals', () {
      final a = weightTrendYAxis(70, 90, maxIntervals: 3);
      _expectAxis(a, 68.4, 91.6, 10);
      _expectLabels(a, [70, 80, 90]);
    });

    test('a range no step fits falls back to the largest step', () {
      final a = weightTrendYAxis(30, 430);
      _expectAxis(a, -2, 462, 50);
    });

    test('arguments in the wrong order are the same axis', () {
      final a = weightTrendYAxis(81.2, 79.6);
      final b = weightTrendYAxis(79.6, 81.2);
      _expectAxis(a, b.min, b.max, b.step);
    });

    test('sweep: data inside with headroom, at least 2 kg, the smallest step '
        'that fits, and the drawn labels are step multiples', () {
      final rnd = Random(20261214);
      for (var n = 0; n < 2000; n++) {
        final lo = 30 + rnd.nextDouble() * 170;
        final hi = lo + rnd.nextDouble() * (n.isEven ? 3 : 50);
        for (final maxIntervals in [3, 5, 6]) {
          final a = weightTrendYAxis(lo, hi, maxIntervals: maxIntervals);
          final why = 'lo $lo hi $hi max $maxIntervals -> $a';
          // Headroom: the data never touches an end.
          expect(a.min < lo, isTrue, reason: why);
          expect(a.max > hi, isTrue, reason: why);
          final span = a.max - a.min;
          expect(span >= kWeightTrendYMinSpan - 1e-9, isTrue, reason: why);
          expect(span / a.step <= maxIntervals + 1e-9, isTrue, reason: why);
          // No smaller step would have fitted.
          final i = kWeightTrendYSteps.indexOf(a.step);
          if (i > 0) {
            expect(span / kWeightTrendYSteps[i - 1] > maxIntervals, isTrue,
                reason: why);
          }
          final labels = _labels(a);
          expect(labels, isNotEmpty, reason: why);
          for (final l in labels) {
            expect(_isMultiple(l, a.step), isTrue, reason: '$why label $l');
            expect(l >= a.min - 1e-6 && l <= a.max + 1e-6, isTrue,
                reason: '$why label $l');
          }
          // Distinct label texts: no two labels print the same number.
          final texts = [for (final l in labels) weightTrendYLabel(l, a.step)];
          expect(texts.toSet().length, texts.length, reason: '$why $texts');
        }
      }
    });
  });

  group('the goal against the axis', () {
    test('weightTrendDataRange: the weigh-ins and the photo dots, never the '
        'goal', () {
      expect(weightTrendDataRange([80, 82, 81], [79.5]), (lo: 79.5, hi: 82.0));
      expect(weightTrendDataRange([80, 82], const []), (lo: 80.0, hi: 82.0));
      expect(weightTrendDataRange(const [], const []), isNull);
      expect(weightTrendDataRange([75], const []), (lo: 75.0, hi: 75.0));
    });

    test('placement: none, inside (both ends included), below, above', () {
      final a = weightTrendYAxis(72.5, 80.3);
      expect(weightTrendGoalPlacement(0, a), WeightTrendGoalPlacement.none);
      expect(weightTrendGoalPlacement(-1, a), WeightTrendGoalPlacement.none);
      expect(weightTrendGoalPlacement(double.nan, a),
          WeightTrendGoalPlacement.none);
      expect(weightTrendGoalPlacement(a.min, a),
          WeightTrendGoalPlacement.inside);
      expect(weightTrendGoalPlacement(a.max, a),
          WeightTrendGoalPlacement.inside);
      expect(weightTrendGoalPlacement(a.min - 0.01, a),
          WeightTrendGoalPlacement.below);
      expect(weightTrendGoalPlacement(a.max + 0.01, a),
          WeightTrendGoalPlacement.above);
      // The founder's goal: 70 kg under weigh-ins of 72.5 to 80.3.
      expect(weightTrendGoalPlacement(70, a), WeightTrendGoalPlacement.below);
    });

    test('the goal label points into the plot: above the line in the lower '
        'half, below it in the upper half', () {
      final a = weightTrendYAxis(70, 80); // 69.2..80.8, middle 75
      expect(weightTrendGoalLabelAbove(70, a), isTrue);
      expect(weightTrendGoalLabelAbove(75, a), isTrue);
      expect(weightTrendGoalLabelAbove(75.01, a), isFalse);
      expect(weightTrendGoalLabelAbove(80, a), isFalse);
    });

    test('the goal note and what a screen reader says', () {
      expect(weightTrendGoalNote(70, below: true), 'GOAL 70 KG ↓');
      expect(weightTrendGoalNote(75.5, below: false), 'GOAL 76 KG ↑');
      expect(weightTrendGoalNoteSpoken(70, below: true),
          'Goal 70 kilograms, below this range');
      expect(weightTrendGoalNoteSpoken(85, below: false),
          'Goal 85 kilograms, above this range');
    });

    test('the legend fits a 320 px screen only with the short photo entry '
        '(JetBrains Mono 9 px: 0.6 em advance + 1.5 letter spacing)', () {
      const char = 9 * 0.6 + 1.5; // 6.9 px
      double text(String s) => s.length * char;
      final weighIn = 7 + 5 + text('WEIGH-IN'); // dot, gap, text
      final photoFull = 12 + 5 + text('PHOTO · TAP TO VIEW'); // chip, gap
      final photoShort = 12 + 5 + text('PHOTO');
      final longestNote = text(weightTrendGoalNote(300, below: false));
      // Card inner width: the screen less 2 x 22 gutter, 2 x 14 padding and
      // a 1 px border each side.
      const w360 = 360 - 44 - 28 - 2.0;
      const w320 = 320 - 44 - 28 - 2.0;
      expect(w360, 286);
      expect(w320, 246);
      expect(weighIn + 12 + photoFull + 16 + longestNote, greaterThan(w360));
      expect(weighIn + 12 + photoShort + 16 + longestNote, lessThan(w320));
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
