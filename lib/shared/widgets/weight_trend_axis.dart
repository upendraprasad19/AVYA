// The weight graph's axis and dot rules (OI-645, plan
// docs/plans/web-obs-shared-weight-graph.md, section 3.1). Pure: the shared
// widget (`weight_trend_graph.dart`) draws what these return.
import 'dart:math' as math;

const _kMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// The steps a weight axis may use, in kg.
const List<double> kWeightTrendYSteps = [0.5, 1, 2, 5, 10, 20, 50];

/// The left axis for weights between [lo] and [hi]: `min` and `max` are both
/// multiples of `step`, so the chart library's end labels ARE tick labels and
/// no two labels can be closer than one step (the library prints a label at
/// the axis minimum and maximum on top of the step labels; with ends that were
/// not on a step it printed 81 next to 80).
///
/// Headroom first (the larger of 0.3 kg and 8% of the range, on both sides),
/// so the extreme point and the goal line never sit on the plot edge. Then the
/// smallest step of [kWeightTrendYSteps] that needs at most [maxIntervals]
/// intervals; if none does, the largest.
({double min, double max, double step}) weightTrendYAxis(double lo, double hi,
    {int maxIntervals = 5}) {
  if (hi < lo) {
    final t = lo;
    lo = hi;
    hi = t;
  }
  final pad = math.max(0.3, (hi - lo) * 0.08);
  lo -= pad;
  hi += pad;
  // The epsilons keep a value that is a step multiple up to float noise
  // (80.00000000000001) from adding a whole interval.
  int floorOf(double step) => (lo / step + 1e-9).floor();
  int ceilOf(double step) => (hi / step - 1e-9).ceil();
  var step = kWeightTrendYSteps.last;
  for (final s in kWeightTrendYSteps) {
    if (ceilOf(s) - floorOf(s) <= maxIntervals) {
      step = s;
      break;
    }
  }
  return (min: floorOf(step) * step, max: ceilOf(step) * step, step: step);
}

/// A left-axis label: whole kilograms for a step of 1 or more, one decimal
/// under it.
String weightTrendYLabel(double v, double step) =>
    v.toStringAsFixed(step >= 1 ? 0 : 1);

/// Above this span (days) a bottom label names the month, not the day.
const int kWeightTrendDayLabelMaxSpan = 180;

/// A bottom-axis label for [d] on a graph that spans [spanDays]: `12 Aug` up
/// to [kWeightTrendDayLabelMaxSpan] days, `Aug 2026` above.
String weightTrendXLabel(DateTime d, int spanDays) =>
    spanDays <= kWeightTrendDayLabelMaxSpan
        ? '${d.day} ${_kMonths[d.month - 1]}'
        : '${_kMonths[d.month - 1]} ${d.year}';

/// The longest text [weightTrendXLabel] can return for [spanDays], in
/// characters.
int weightTrendXLabelChars(int spanDays) =>
    spanDays <= kWeightTrendDayLabelMaxSpan ? 6 : 8;

/// The width of one character of a bottom label: 9 px JetBrains Mono at its
/// fixed 0.6 em advance, letter spacing 0. The font's own metric, not measured
/// on a device.
const double kWeightTrendXCharWidth = 5.4;

/// How many INTERVALS the bottom axis gets on a plot [plotWidth] pixels wide
/// when a label is [labelChars] characters: as many labels as fit with [gap]
/// pixels between them, between 2 and 5 labels. One less than the label count.
int weightTrendXIntervals(double plotWidth, int labelChars,
    {double charWidth = kWeightTrendXCharWidth, double gap = 14}) {
  final labelWidth = labelChars * charWidth;
  final labels = ((plotWidth + gap) / (labelWidth + gap)).floor().clamp(2, 5);
  return labels - 1;
}

/// The bottom axis interval (days) for a graph [maxX] days wide drawn with
/// [intervals] intervals: never under one day (two labels would name one day).
///
/// A hair under the exact value, used with the last label NOT forced by the
/// library (`maxIncluded: false`): the library compares its last tick to the
/// maximum with `==`, and an exact fraction could print the last label twice.
double weightTrendXInterval(double maxX, int intervals) =>
    (maxX <= intervals ? 1.0 : maxX / intervals) * (1 - 1e-9);

/// The radius of a plain weigh-in's gold dot when [drawnDays] points are
/// drawn: 0 = not drawn (the line is).
double weightTrendGoldDotRadius(int drawnDays) =>
    drawnDays <= 60 ? 3 : (drawnDays <= 120 ? 2 : 0);

/// The radius of the green dot of a weigh-in with a progress photo; always
/// drawn.
const double kWeightTrendPhotoDotRadius = 4.5;
