import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

import '../services/photo_timeline_graph.dart';

const _kMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Whether a chart touch moves the cursor, and whether it ends a touch
/// (weight photo timeline, slice 2b-ii PR A). A mouse moving over the chart
/// (hover / enter / exit) does neither.
({bool moves, bool releases}) photoTimelineTouchKind(FlTouchEvent event) {
  final moves = event is FlPanDownEvent ||
      event is FlPanStartEvent ||
      event is FlPanUpdateEvent ||
      event is FlTapDownEvent ||
      event is FlTapUpEvent ||
      event is FlLongPressStart ||
      event is FlLongPressMoveUpdate;
  final releases = event is FlTapUpEvent ||
      event is FlPanEndEvent ||
      event is FlPanCancelEvent ||
      event is FlLongPressEnd;
  return (moves: moves, releases: releases);
}

/// The weight graph at the bottom of the photo viewer: the line, the gold
/// photo rings and a cursor. A tap or a finger sliding along it reports the
/// NEAREST point at every position ([onCursor]); lifting the finger reports
/// [onRelease]. It holds no state: the viewer owns the cursor.
class PhotoTimelineGraphView extends StatelessWidget {
  const PhotoTimelineGraphView({
    super.key,
    required this.graph,
    required this.cursorIndex,
    required this.onCursor,
    required this.onRelease,
  });

  /// Must have at least two points.
  final PhotoTimelineGraph graph;

  /// Index into `graph.points`; below 0 draws no cursor.
  final int cursorIndex;
  final ValueChanged<int> onCursor;
  final VoidCallback onRelease;

  static const double height = 120;

  @override
  Widget build(BuildContext context) {
    final points = graph.points;
    final buckets = graph.buckets;
    final first = buckets.first.at;
    final spots = [
      for (final b in buckets)
        FlSpot(b.at.difference(first).inDays.toDouble(), b.weight),
    ];
    final ys = [for (final p in points) p.y];
    final minY = ys.reduce((a, b) => a < b ? a : b) - 1;
    final maxY = ys.reduce((a, b) => a > b ? a : b) + 1;
    final maxX = points.last.x <= 0 ? 1.0 : points.last.x;
    final cursor = cursorIndex >= 0 && cursorIndex < points.length
        ? points[cursorIndex]
        : null;

    void onTouch(FlTouchEvent event, LineTouchResponse? response) {
      final kind = photoTimelineTouchKind(event);
      // The cursor first, then the release: a tap-up is both.
      if (kind.moves && response != null) {
        final i =
            photoTimelineCursorAt(response.touchChartCoordinate.dx, points);
        if (i >= 0 && i != cursorIndex) onCursor(i);
      }
      if (kind.releases) onRelease();
    }

    return SizedBox(
      height: height,
      child: LineChart(
        key: const Key('photo_viewer_graph'),
        // The cursor must sit under the finger, not ease towards it.
        duration: Duration.zero,
        LineChartData(
          minX: 0,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          gridData: const FlGridData(show: false),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: kWeightTrendLeftReserved,
                interval: ((maxY - minY) / 2).clamp(0.5, 100.0),
                getTitlesWidget: (v, meta) => Text(v.toStringAsFixed(0),
                    style: AppTypography.monoXs
                        .copyWith(color: AppColors.textDim)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: kWeightTrendBottomReserved,
                interval: (maxX / 4).clamp(1, 100000).toDouble(),
                getTitlesWidget: (v, meta) {
                  final d = first.add(Duration(days: v.round()));
                  return Text('${d.day} ${_kMonths[d.month - 1]}',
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
            handleBuiltInTouches: false,
            touchCallback: onTouch,
          ),
          // Under the bars, so the hairline never crosses a dot.
          extraLinesData: ExtraLinesData(
            extraLinesOnTop: false,
            verticalLines: [
              if (cursor != null)
                VerticalLine(
                    x: cursor.x, color: AppColors.textMute, strokeWidth: 1),
            ],
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: false,
              color: AppColors.accent,
              barWidth: 2,
              dotData: FlDotData(
                show: spots.length <= 30,
                getDotPainter: (s, pct, bar, i) => FlDotCirclePainter(
                  radius: 2.5,
                  color: AppColors.accent,
                  strokeWidth: 1,
                  strokeColor: AppColors.bg,
                ),
              ),
            ),
            // The photo rings, as on Home: a bar that draws only its dots.
            if (graph.markers.isNotEmpty)
              LineChartBarData(
                spots: [for (final m in graph.markers) FlSpot(m.x, m.y)],
                color: Colors.transparent,
                barWidth: 0,
                dotData: FlDotData(
                  show: true,
                  getDotPainter: (s, pct, bar, i) => FlDotCirclePainter(
                    radius: 5,
                    color: AppColors.bg,
                    strokeWidth: 2,
                    strokeColor: AppColors.accent,
                  ),
                ),
              ),
            // The cursor: one filled gold dot.
            if (cursor != null)
              LineChartBarData(
                spots: [FlSpot(cursor.x, cursor.y)],
                color: Colors.transparent,
                barWidth: 0,
                dotData: FlDotData(
                  show: true,
                  getDotPainter: (s, pct, bar, i) => FlDotCirclePainter(
                    radius: 5,
                    color: AppColors.accent,
                    strokeWidth: 0,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
