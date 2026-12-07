import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

/// One weight sample: an IST date string (`YYYY-MM-DD`) + weight in kg.
class WeightTrendPoint {
  final String date;
  final double weight;
  const WeightTrendPoint({required this.date, required this.weight});
}

/// Sorts [entries] by parsed date ascending (dropping unparseable dates),
/// windows to [window] anchored at the LATEST sample, then CARRIES FORWARD the
/// last point strictly before the window so a post-gap weigh-in always connects
/// to prior history with a line — never a misleading lone dot. [window] null →
/// all points (sorted). This is the lone-dot fix (e1c6a9); kept top-level + pure
/// so it is unit-testable. Generic over any dated value: the PR trend sheet
/// (`features/home/widgets/pr_trend_sheet.dart`) windows its series with it too.
List<WeightTrendPoint> weightTrendWindow(
    List<WeightTrendPoint> entries, Duration? window) {
  DateTime? dayOf(WeightTrendPoint p) {
    final parsed = DateTime.tryParse(p.date);
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }

  // STABLE sort: a same-day pair keeps its input order (the caller's "later
  // row" stays later). Dart's `List.sort` is not stable above ~32 elements, so
  // the input index is the tiebreak.
  final indexed = <({WeightTrendPoint p, DateTime d, int i})>[];
  for (final e in entries) {
    final d = dayOf(e);
    if (d != null) indexed.add((p: e, d: d, i: indexed.length));
  }
  indexed.sort((a, b) {
    final c = a.d.compareTo(b.d);
    return c != 0 ? c : a.i.compareTo(b.i);
  });
  final all = [for (final e in indexed) e.p];
  if (window == null || all.isEmpty) return all;

  // Anchor the cutoff to the latest sample (not "now") so a user who hasn't
  // logged recently still sees their most recent stretch.
  final cutoff = dayOf(all.last)!.subtract(window);
  final inWindow = all.where((p) => !dayOf(p)!.isBefore(cutoff)).toList();
  // Carry-forward: prepend the last point strictly before the cutoff if one
  // exists, so a lone recent weigh-in still draws a connecting line.
  final beforeIdx = all.lastIndexWhere((p) => dayOf(p)!.isBefore(cutoff));
  if (beforeIdx >= 0) return [all[beforeIdx], ...inWindow];
  return inWindow;
}

/// What a range chip draws (weight photo timeline D7,
/// `docs/plans/weight-graph-density.md`): every weigh-in day, or one AVERAGE
/// point per IST week (Monday to Sunday) / per calendar month. Display only:
/// no stored value and no other reader changes.
enum WeightTrendGranularity { daily, weekly, monthly }

/// An averaged mode is drawn only when it yields at least this many points;
/// with fewer the chart draws every weigh-in day instead (a new user on the
/// default 3M chip keeps the points they have, not two averages).
const int kWeightTrendMinAveragedBuckets = 4;

/// The calendar day of an IST date key as a UTC day (null when unparseable).
/// Same acceptance as [weightTrendWindow]'s parser, so a point that survives
/// the window is never dropped here. UTC so that week arithmetic and
/// `difference().inDays` are exact on a device in a DST zone (the
/// `istWeekMondayOf` trap, OI-390): the function never reads the device zone.
DateTime? weightTrendDay(String date) {
  final p = DateTime.tryParse(date);
  return p == null ? null : DateTime.utc(p.year, p.month, p.day);
}

/// The granularity the [range] chip asks for. `All` goes by the span between
/// the first and last weigh-in of [sortedAll] (the whole series, sorted).
WeightTrendGranularity weightTrendGranularityFor(
    String range, List<WeightTrendPoint> sortedAll) {
  switch (range) {
    case '1W':
    case '1M':
      return WeightTrendGranularity.daily;
    case '3M':
    case '6M':
      return WeightTrendGranularity.weekly;
    case '1Y':
      return WeightTrendGranularity.monthly;
  }
  if (sortedAll.length < 2) return WeightTrendGranularity.daily;
  final first = weightTrendDay(sortedAll.first.date);
  final last = weightTrendDay(sortedAll.last.date);
  if (first == null || last == null) return WeightTrendGranularity.daily;
  final span = last.difference(first).inDays;
  if (span <= 31) return WeightTrendGranularity.daily;
  if (span <= 183) return WeightTrendGranularity.weekly;
  return WeightTrendGranularity.monthly;
}

/// One drawn point: the average of the weigh-in DAYS of one period.
class WeightTrendBucket {
  /// The Monday (weekly), the 1st (monthly) or the day itself (daily). UTC day.
  final DateTime periodStart;

  /// X position: the LAST weigh-in day of the period (UTC day), so the
  /// right-most point sits on the latest weigh-in day.
  final DateTime at;

  /// The mean over the period's weigh-in days, unrounded.
  final double weight;

  /// How many weigh-in days the mean covers.
  final int count;

  const WeightTrendBucket({
    required this.periodStart,
    required this.at,
    required this.weight,
    required this.count,
  });
}

/// Buckets [sorted] (the output of [weightTrendWindow]) by [g]. First one
/// value per day (a same-day pair keeps the LATER row, the one the header
/// shows as latest), then one bucket per period that has a weigh-in. `at` is
/// strictly increasing. Points whose date does not parse are skipped.
List<WeightTrendBucket> weightTrendBuckets(
    List<WeightTrendPoint> sorted, WeightTrendGranularity g) {
  final days = <({DateTime day, double w})>[];
  for (final p in sorted) {
    final day = weightTrendDay(p.date);
    if (day == null) continue;
    if (days.isNotEmpty && days.last.day == day) {
      days[days.length - 1] = (day: day, w: p.weight);
    } else {
      days.add((day: day, w: p.weight));
    }
  }

  DateTime periodOf(DateTime d) {
    switch (g) {
      case WeightTrendGranularity.daily:
        return d;
      case WeightTrendGranularity.weekly:
        // Exact on UTC days (no DST step).
        return d.subtract(Duration(days: d.weekday - 1));
      case WeightTrendGranularity.monthly:
        return DateTime.utc(d.year, d.month, 1);
    }
  }

  final out = <WeightTrendBucket>[];
  var i = 0;
  while (i < days.length) {
    final period = periodOf(days[i].day);
    var sum = 0.0;
    var n = 0;
    var last = days[i].day;
    while (i < days.length && periodOf(days[i].day) == period) {
      sum += days[i].w;
      n++;
      last = days[i].day;
      i++;
    }
    out.add(WeightTrendBucket(
        periodStart: period, at: last, weight: sum / n, count: n));
  }
  return out;
}

/// The ONE decision a build draws from: the [requested] granularity's buckets,
/// or, when an averaged mode yields fewer than
/// [kWeightTrendMinAveragedBuckets], every weigh-in day. The caption, the
/// tooltip and the points all read the returned granularity.
({WeightTrendGranularity granularity, List<WeightTrendBucket> buckets})
    weightTrendPlot(
        List<WeightTrendPoint> windowed, WeightTrendGranularity requested) {
  if (requested != WeightTrendGranularity.daily) {
    final averaged = weightTrendBuckets(windowed, requested);
    if (averaged.length >= kWeightTrendMinAveragedBuckets) {
      return (granularity: requested, buckets: averaged);
    }
  }
  return (
    granularity: WeightTrendGranularity.daily,
    buckets: weightTrendBuckets(windowed, WeightTrendGranularity.daily),
  );
}

const _kWeightTrendMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// The caption under the range chips; null in every-weigh-in mode.
String? weightTrendCaption(WeightTrendGranularity g) {
  switch (g) {
    case WeightTrendGranularity.daily:
      return null;
    case WeightTrendGranularity.weekly:
      return 'WEEKLY AVERAGE';
    case WeightTrendGranularity.monthly:
      return 'MONTHLY AVERAGE';
  }
}

/// The two-line tooltip of a drawn point.
String weightTrendTooltipText(WeightTrendBucket b, WeightTrendGranularity g) {
  final kg = '${b.weight.toStringAsFixed(1)} kg';
  switch (g) {
    case WeightTrendGranularity.daily:
      return '$kg\n${b.at.day} ${_kWeightTrendMonths[b.at.month - 1]}';
    case WeightTrendGranularity.weekly:
      return 'avg $kg\nWeek of ${b.periodStart.day} '
          '${_kWeightTrendMonths[b.periodStart.month - 1]}';
    case WeightTrendGranularity.monthly:
      return 'avg $kg\n${_kWeightTrendMonths[b.periodStart.month - 1]} '
          '${b.periodStart.year}';
  }
}

/// The pixels the chart reserves for its left and bottom axis titles. The plot
/// area is the chart's size minus these, and the photo-ring tap rule uses the
/// SAME constants, so the two cannot drift apart.
const double kWeightTrendLeftReserved = 34;
const double kWeightTrendBottomReserved = 20;

/// Rich weight-trend line chart (fl_chart) with range chips, a dashed goal
/// line, and a **date-proportional** x-axis so the gap between weigh-ins
/// renders at its true width.
///
/// Obs 4 (2026-06-02): the old Home sparkline drew a single dot when only one
/// point fell in the range (the founder logged after a 7+ day gap → lone dot,
/// reading as a stray entry). This chart **carries the last logged point
/// BEFORE the selected window into the series**, so a recent weigh-in after a
/// gap always connects to prior history with a line — never an isolated dot.
/// A genuine single-ever weigh-in still shows one point (nothing to connect to).
///
/// Self-contained card chrome (label + latest + chips + chart + optional goal
/// footer + optional "View full history →"). Shared by Home; the Reports screen
/// keeps its own framing.
class WeightTrendChart extends StatefulWidget {
  /// Any order — the widget sorts by date ascending.
  final List<WeightTrendPoint> entries;

  /// Goal weight in kg; `<= 0` hides the goal line + footer.
  final double targetWeight;

  /// The profile's goal key (`lose_fat`, `build_muscle`, ...). Decides which
  /// side of the target counts as reached ([targetReached]); the default has
  /// no direction.
  final String goal;

  /// Chart-area height (px). Home uses a compact value.
  final double chartHeight;

  /// Optional tap on the "View full history →" footer (Home → Reports).
  final VoidCallback? onViewFullHistory;

  /// The user's progress photos (weight photo timeline, slice 2b-i): a drawn
  /// point whose period holds one gets a gold ring (`weightTrendMarkers`).
  /// Empty (the default) draws the chart exactly as without photos.
  final List<WeightTrendPhoto> photos;

  /// A tap ON a ring (`weightTrendMarkerHit`). Null: rings draw, taps do
  /// nothing more than today.
  final void Function(WeightTrendMarker marker)? onPhotoMarkerTap;

  const WeightTrendChart({
    super.key,
    required this.entries,
    this.targetWeight = 0,
    this.goal = '',
    this.chartHeight = 150,
    this.onViewFullHistory,
    this.photos = const [],
    this.onPhotoMarkerTap,
  });

  @override
  State<WeightTrendChart> createState() => _WeightTrendChartState();
}

class _WeightTrendChartState extends State<WeightTrendChart> {
  String _range = '3M';
  static const _ranges = ['All', '1Y', '6M', '3M', '1M', '1W'];

  static const _months = _kWeightTrendMonths;

  Duration? _rangeWindow() {
    switch (_range) {
      case '1W':
        return const Duration(days: 7);
      case '1M':
        return const Duration(days: 30);
      case '3M':
        return const Duration(days: 90);
      case '6M':
        return const Duration(days: 180);
      case '1Y':
        return const Duration(days: 365);
      default:
        return null; // 'All'
    }
  }

  // Sorting + windowing + carry-forward live in the top-level pure function
  // `weightTrendWindow` (above the class) so they're unit-testable — that is the
  // lone-dot fix (e1c6a9). build() converts its WeightTrendPoint output to the
  // (date, weight) tuples the chart math uses.

  @override
  Widget build(BuildContext context) {
    final allPts = weightTrendWindow(widget.entries, null); // all, sorted

    if (allPts.isEmpty) {
      return _card(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.monitor_weight_outlined,
                size: 16, color: AppColors.textDim),
            const SizedBox(width: 8),
            Text('Log your weight to see trends here',
                style: AppTypography.bodySm.copyWith(color: AppColors.textDim)),
          ],
        ),
      );
    }

    // One decision per build (D7): which points, and at what granularity.
    final plot = weightTrendPlot(
        weightTrendWindow(widget.entries, _rangeWindow()),
        weightTrendGranularityFor(_range, allPts));
    final caption = weightTrendCaption(plot.granularity);
    final latest = allPts.last.weight;
    final target = widget.targetWeight;
    // The app's one rule of "reached" (OI-638).
    final reachedGoal =
        targetReached(goal: widget.goal, latest: latest, target: target);

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: label + latest value.
          Row(
            children: [
              const Icon(Icons.monitor_weight_outlined,
                  size: 12, color: AppColors.textDim),
              const SizedBox(width: 6),
              Text('WEIGHT TREND',
                  style: AppTypography.mono
                      .copyWith(color: AppColors.textMute, letterSpacing: 2)),
              const Spacer(),
              Text(latest.toStringAsFixed(1),
                  style: AppTypography.h3.copyWith(color: AppColors.textPrimary)),
              const SizedBox(width: 3),
              Text('KG',
                  style: AppTypography.monoXs
                      .copyWith(color: AppColors.textMute, letterSpacing: 2)),
            ],
          ),
          const SizedBox(height: 10),

          // Range chips.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _ranges.map((r) {
                final active = r == _range;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onTap: () => setState(() => _range = r),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: active ? AppColors.accent : AppColors.input,
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(
                            color: active ? AppColors.accent : AppColors.line2),
                      ),
                      child: Text(r,
                          style: AppTypography.monoXs.copyWith(
                            fontWeight: FontWeight.w700,
                            color: active ? AppColors.bgDeep : AppColors.textMute,
                          )),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          // The caption line is always reserved, so switching chips never
          // changes the card's height.
          SizedBox(
            height: 18,
            child: caption == null
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Text(caption,
                        key: const Key('weight_trend_caption'),
                        style: AppTypography.monoXs.copyWith(
                            color: AppColors.textMute, letterSpacing: 1.5)),
                  ),
          ),

          SizedBox(
              height: widget.chartHeight,
              child: _buildChart(plot.buckets, plot.granularity, target)),

          if (reachedGoal) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.check_circle, size: 14, color: AppColors.ok),
                const SizedBox(width: 6),
                Text("You've reached your goal weight!",
                    style: AppTypography.bodySm.copyWith(color: AppColors.ok)),
              ],
            ),
          ],

          if (widget.onViewFullHistory != null) ...[
            const SizedBox(height: 8),
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onViewFullHistory,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                  child: Text('View full history →',
                      style: AppTypography.monoXs.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w700,
                      )),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.cardM),
          border: Border.all(color: AppColors.line2),
        ),
        child: child,
      );

  Widget _buildChart(List<WeightTrendBucket> shown,
      WeightTrendGranularity granularity, double target) {
    if (shown.length < 2) {
      // Genuine single weigh-in (no prior history to connect to). Show the one
      // point clearly rather than a misleading empty/flat line.
      final only = shown.isEmpty ? null : shown.first;
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (only != null)
              Text('${only.weight.toStringAsFixed(1)} kg',
                  style: AppTypography.h3.copyWith(color: AppColors.accent)),
            const SizedBox(height: 4),
            Text('Log again to see your trend line',
                style:
                    AppTypography.monoXs.copyWith(color: AppColors.textMute)),
          ],
        ),
      );
    }

    // Date-proportional x: days since the first SHOWN point.
    final first = shown.first.at;
    final spots = <FlSpot>[];
    for (final p in shown) {
      spots.add(FlSpot(p.at.difference(first).inDays.toDouble(), p.weight));
    }

    // Photo rings (slice 2b-i). Empty for a user with no photos: everything
    // below is then the chart as it was.
    final markers = weightTrendMarkers(shown, granularity, widget.photos);

    final weights = [
      for (final p in shown) p.weight,
      for (final m in markers) m.y, // a saved weight can lie off the line
    ];
    double minY = weights.reduce((a, b) => a < b ? a : b) - 1;
    double maxY = weights.reduce((a, b) => a > b ? a : b) + 1;
    if (target > 0) {
      minY = minY < target ? minY : target - 1;
      maxY = maxY > target ? maxY : target + 1;
    }
    var maxX = spots.last.x;
    if (markers.isNotEmpty && markers.last.x > maxX) maxX = markers.last.x;
    final axisMaxX = maxX <= 0 ? 1.0 : maxX;

    if (markers.isEmpty) {
      return _lineChart(shown, granularity, target, spots, markers,
          minY: minY, maxY: maxY, maxX: maxX, axisMaxX: axisMaxX);
    }
    return LayoutBuilder(builder: (context, constraints) {
      final plot = Size(
        constraints.maxWidth - kWeightTrendLeftReserved,
        constraints.maxHeight - kWeightTrendBottomReserved,
      );
      return _lineChart(shown, granularity, target, spots, markers,
          minY: minY,
          maxY: maxY,
          maxX: maxX,
          axisMaxX: axisMaxX,
          plotSize: plot);
    });
  }

  Widget _lineChart(
    List<WeightTrendBucket> shown,
    WeightTrendGranularity granularity,
    double target,
    List<FlSpot> spots,
    List<WeightTrendMarker> markers, {
    required double minY,
    required double maxY,
    required double maxX,
    required double axisMaxX,
    Size? plotSize,
  }) {
    final first = shown.first.at;
    final onMarkerTap = widget.onPhotoMarkerTap;

    void onTouch(FlTouchEvent event, LineTouchResponse? response) {
      // Tap-up only: press and hold keeps showing the tooltip as before.
      if (event is! FlTapUpEvent || plotSize == null || onMarkerTap == null) {
        return;
      }
      Offset px(double x, double y) => weightTrendPlotPixel(x, y,
          minX: 0, maxX: axisMaxX, minY: minY, maxY: maxY, plotSize: plotSize);
      // Every drawn point competes. A ring ON a point is at that point's own
      // pixel, so the point is never strictly nearer than its ring.
      final hit = weightTrendMarkerHit(
        event.localPosition,
        [for (final m in markers) px(m.x, m.y)],
        [for (final s in spots) px(s.x, s.y)],
      );
      if (hit != null) onMarkerTap(markers[hit]);
    }

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: axisMaxX,
        minY: minY,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: ((maxY - minY) / 4).clamp(0.5, 50.0),
          getDrawingHorizontalLine: (v) =>
              FlLine(color: AppColors.line2.withValues(alpha: 0.5), strokeWidth: 0.5),
        ),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: kWeightTrendLeftReserved,
              getTitlesWidget: (v, meta) => Text(v.toStringAsFixed(0),
                  style: AppTypography.monoXs.copyWith(color: AppColors.textDim)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: kWeightTrendBottomReserved,
              interval: (maxX / 4).clamp(1, 100000).toDouble(),
              getTitlesWidget: (v, meta) {
                final d = first.add(Duration(days: v.round()));
                return Text('${d.day} ${_months[d.month - 1]}',
                    style: AppTypography.monoXs
                        .copyWith(fontSize: 8, color: AppColors.textDim));
              },
            ),
          ),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          touchCallback:
              markers.isNotEmpty && onMarkerTap != null ? onTouch : null,
          // The ring bar (zero width) never draws a touch indicator.
          getTouchedSpotIndicator: (bar, indexes) => bar.barWidth == 0
              ? [for (final _ in indexes) null]
              : defaultTouchedIndicators(bar, indexes),
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (touched) => touched.map((s) {
              // One entry per touched spot; none for a ring (bar 1).
              if (s.barIndex != 0) return null;
              // The point's period comes from its INDEX into the buckets
              // (`spotIndex` = `bar.spots.indexOf(spot)`), never from `s.x`.
              final i = s.spotIndex;
              final text = i >= 0 && i < shown.length
                  ? weightTrendTooltipText(shown[i], granularity)
                  : '${s.y.toStringAsFixed(1)} kg';
              return LineTooltipItem(
                text,
                AppTypography.bodySm.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white),
              );
            }).toList(),
          ),
        ),
        extraLinesData: target > 0
            ? ExtraLinesData(horizontalLines: [
                HorizontalLine(
                  y: target,
                  color: AppColors.ok.withValues(alpha: 0.5),
                  strokeWidth: 1,
                  dashArray: [4, 4],
                  label: HorizontalLineLabel(
                    show: true,
                    labelResolver: (_) => 'Goal: ${target.toStringAsFixed(0)}kg',
                    style: AppTypography.monoXs.copyWith(color: AppColors.ok),
                  ),
                ),
              ])
            : ExtraLinesData(),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.2,
            color: AppColors.accent,
            barWidth: 2.5,
            dotData: FlDotData(
              show: spots.length <= 30,
              getDotPainter: (s, pct, bar, i) => FlDotCirclePainter(
                radius: 3,
                color: AppColors.accent,
                strokeWidth: 1,
                strokeColor: AppColors.bg,
              ),
            ),
            belowBarData: BarAreaData(
              show: true,
              color: AppColors.accent.withValues(alpha: 0.06),
            ),
          ),
          // Photo rings: a second bar that draws only its dots, so bar 0's
          // spot indexes (the tooltip's key) and the 30-dot rule are untouched.
          if (markers.isNotEmpty)
            LineChartBarData(
              spots: [for (final m in markers) FlSpot(m.x, m.y)],
              color: Colors.transparent,
              barWidth: 0,
              dotData: FlDotData(
                show: true,
                getDotPainter: (s, pct, bar, i) => FlDotCirclePainter(
                  radius: 6,
                  color: AppColors.bg,
                  strokeWidth: 2.5,
                  strokeColor: AppColors.accent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
