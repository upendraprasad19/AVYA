// The weight graph's axis and dot rules (OI-645, plan
// docs/plans/web-obs-shared-weight-graph.md, section 3.1). Pure: the shared
// widget (`weight_trend_graph.dart`) draws what these return.
import 'dart:math' as math;
import 'dart:ui' show Offset;

const _kMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// The steps a weight axis may use, in kg.
const List<double> kWeightTrendYSteps = [0.5, 1, 2, 5, 10, 20, 50];

/// The least span of the left axis, in kg: a nearly flat series is drawn
/// across 2 kg, so 0.2 kg of day-to-day noise does not fill the plot as if it
/// were a trend (founder 2026-12-14, plan `docs/plans/weight-graph-fit-axis.md`).
const double kWeightTrendYMinSpan = 2.0;

/// The left axis for weights between [lo] and [hi], fitted to them so the line
/// uses the plot's height (founder 2026-12-14: the axis used to snap out to
/// whole steps and drew 65 to 85 for weigh-ins of 72.5 to 80.3).
///
/// Headroom first (the larger of 0.3 kg and 8% of the range, on both sides),
/// then at least [kWeightTrendYMinSpan], widened equally on both sides. The
/// ends are NOT step multiples: the graph switches the chart library's end
/// labels off (`minIncluded` / `maxIncluded` false), so only step multiples
/// inside the axis are labelled and no two labels can be closer than one step
/// (OI-645: an end label printed 81 next to 80). The step is the smallest of
/// [kWeightTrendYSteps] whose span is at most [maxIntervals] steps; if none
/// is, the largest. Pixels play no part.
({double min, double max, double step}) weightTrendYAxis(double lo, double hi,
    {int maxIntervals = 5}) {
  if (hi < lo) {
    final t = lo;
    lo = hi;
    hi = t;
  }
  final pad = math.max(0.3, (hi - lo) * 0.08);
  var min = lo - pad;
  var max = hi + pad;
  if (max - min < kWeightTrendYMinSpan) {
    final mid = (min + max) / 2;
    min = mid - kWeightTrendYMinSpan / 2;
    max = mid + kWeightTrendYMinSpan / 2;
  }
  final span = max - min;
  var step = kWeightTrendYSteps.last;
  for (final s in kWeightTrendYSteps) {
    // The epsilon keeps float noise (4.000000000000001 steps) from skipping
    // a step that fits.
    if (span / s <= maxIntervals + 1e-9) {
      step = s;
      break;
    }
  }
  return (min: min, max: max, step: step);
}

/// The lowest and highest value the graph draws: every weigh-in and every
/// photo dot's y (a saved weight can lie off the line). Never the goal: on
/// Home and Reports the goal does not stretch the axis. Null with no value.
({double lo, double hi})? weightTrendDataRange(
    Iterable<double> weights, Iterable<double> markerYs) {
  double? lo;
  double? hi;
  for (final v in [...weights, ...markerYs]) {
    if (lo == null || v < lo) lo = v;
    if (hi == null || v > hi) hi = v;
  }
  return lo == null || hi == null ? null : (lo: lo, hi: hi);
}

/// Where the goal [target] lies against the left axis.
enum WeightTrendGoalPlacement { none, inside, below, above }

/// [WeightTrendGoalPlacement.none] for no goal (0 or less), inside when it
/// is on the axis (both ends included), else below or above it.
WeightTrendGoalPlacement weightTrendGoalPlacement(
    double target, ({double min, double max, double step}) axis) {
  if (!(target > 0)) return WeightTrendGoalPlacement.none;
  if (target < axis.min) return WeightTrendGoalPlacement.below;
  if (target > axis.max) return WeightTrendGoalPlacement.above;
  return WeightTrendGoalPlacement.inside;
}

/// The goal line's label sits above the line in the lower half of the axis
/// and below it in the upper half, so it always points into the plot (used
/// when the photo viewer's goal drawing does not choose the side itself).
bool weightTrendGoalLabelAbove(
        double target, ({double min, double max, double step}) axis) =>
    target <= (axis.min + axis.max) / 2;

/// The goal note in the card's legend row when the goal is off the axis:
/// `GOAL 70 KG ↓` (below) / `GOAL 85 KG ↑` (above), whole kg like the line's
/// `Goal: 70kg`.
String weightTrendGoalNote(double target, {required bool below}) =>
    'GOAL ${target.toStringAsFixed(0)} KG ${below ? '↓' : '↑'}';

/// What a screen reader says for [weightTrendGoalNote].
String weightTrendGoalNoteSpoken(double target, {required bool below}) =>
    'Goal ${target.toStringAsFixed(0)} kilograms, '
    '${below ? 'below' : 'above'} this range';

/// A left-axis label: whole kilograms for a step of 1 or more, one decimal
/// under it. The library hands step multiples with float noise
/// (71.99999999999999); the fixed-point text prints them whole (`72`).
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

// --- The goal drawing of the photo viewer's graph (OI-659): pure geometry in
// plot pixels (origin top-left, y grows downwards).

/// What the graph draws about the goal: which way it lies, and the kg still
/// to go at the latest weigh-in (null = no "to go" text).
class WeightTrendProgress {
  const WeightTrendProgress({required this.lose, required this.toGoKg});

  /// A Cut (the goal is below the start); false = a Build.
  final bool lose;
  final double? toGoKg;
}

/// The outline of the filled progress: the region between the start level
/// [startY] and the weight line [line], only on the goal's side of the start
/// level (below it on screen for a Cut, above it for a Build). A stretch of
/// the line on the other side (a regain past the start) is not filled: the
/// outline runs along the start level there, entering and leaving at the
/// exact crossing points.
List<Offset> weightTrendProgressFill(List<Offset> line, double startY,
    {required bool lose}) {
  if (line.length < 2) return const [];
  bool goalSide(double y) => lose ? y > startY : y < startY;
  final out = <Offset>[Offset(line.first.dx, startY)];
  for (var i = 0; i < line.length; i++) {
    final p = line[i];
    if (i > 0) {
      final q = line[i - 1];
      // The segment crosses the start level strictly inside itself.
      if ((q.dy - startY) * (p.dy - startY) < 0) {
        final t = (startY - q.dy) / (p.dy - q.dy);
        out.add(Offset(q.dx + (p.dx - q.dx) * t, startY));
      }
    }
    out.add(goalSide(p.dy) ? p : Offset(p.dx, startY));
  }
  out.add(Offset(line.last.dx, startY));
  return out;
}

/// The least distance between the latest point and the goal line at which the
/// "to go" bracket is drawn.
const double kWeightTrendToGoMinSpanPx = 24;

/// The bracket's clearance from the latest point.
const double kWeightTrendToGoClearPx = 7;

/// The "to go" bracket between the latest point's y and the goal's y: its two
/// ends ([from] is [kWeightTrendToGoClearPx] clear of the latest point,
/// towards the goal), or null when the two are under
/// [kWeightTrendToGoMinSpanPx] apart.
({double from, double to})? weightTrendToGoBracket(
    double latestY, double goalY) {
  final span = goalY - latestY;
  if (span.abs() < kWeightTrendToGoMinSpanPx) return null;
  return (
    from: latestY + (span > 0 ? kWeightTrendToGoClearPx : -kWeightTrendToGoClearPx),
    to: goalY,
  );
}

/// `2.7 KG TO GO`.
String weightTrendToGoText(double kg) => '${kg.toStringAsFixed(1)} KG TO GO';

/// `START 84.6`.
String weightTrendStartLabel(double kg) => 'START ${kg.toStringAsFixed(1)}';

/// The goal line's label: `Goal: 76kg` always on Home and Reports
/// ([withTenths] false: founder, leave as is); beside the start and the to-go
/// figure a fractional target keeps its tenth (`Goal: 75.5kg`).
String weightTrendGoalLabel(double target, {required bool withTenths}) {
  final tenths = (target * 10).round();
  final text = withTenths && tenths % 10 != 0
      ? (tenths / 10).toStringAsFixed(1)
      : target.toStringAsFixed(0);
  return 'Goal: ${text}kg';
}
