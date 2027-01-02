import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

/// Whether a chart touch moves a cursor, and whether it ends a touch. A mouse
/// moving over the chart (hover / enter / exit) does neither.
({bool moves, bool releases}) weightTrendTouchKind(FlTouchEvent event) {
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

/// Cursor mode of [WeightTrendGraph] (the photo viewer): the graph shows no
/// tooltip; it reports where the finger is and draws the cursor it is given.
class WeightTrendCursor {
  const WeightTrendCursor({
    required this.x,
    required this.y,
    required this.onMove,
    required this.onRelease,
  });

  /// Where the cursor is drawn (data coordinates); either null = no cursor.
  final double? x;
  final double? y;

  /// The finger is at data-x [dataX] (days since the first drawn day).
  final void Function(double dataX) onMove;

  /// The finger lifted.
  final VoidCallback onRelease;
}

/// THE weight graph (OI-645): Home's card, the photo viewer and (from PR A2)
/// Reports draw it. Plot area only, no card.
///
/// - Every drawn day is a real weigh-in; the line runs straight between them.
/// - A gold dot per weigh-in, a green dot where the day has a progress photo
///   (also for a photo on a day with no weigh-in, as a dot of its own).
/// - The left axis is fitted to the drawn values ([weightTrendYAxis]); only
///   step multiples inside it are labelled (the library's end labels are
///   off), so labels never crowd; as many date labels as the width holds
///   ([weightTrendXIntervals]).
/// - The goal stretches the axis only with [goalInRange] (the photo viewer);
///   on Home and Reports a goal off the axis draws no line (the card says
///   where it is, [weightTrendGoalNote]).
/// - Normal mode: the library tooltip (the real weight and date); a quick tap
///   near a green dot calls [onPhotoMarkerTap].
/// - Cursor mode ([cursor] non-null): no tooltip; moves and releases reported.
class WeightTrendGraph extends StatelessWidget {
  const WeightTrendGraph({
    super.key,
    this.chartKey,
    required this.days,
    required this.markers,
    this.target = 0,
    this.maxYIntervals = 5,
    this.lane = false,
    this.progress,
    this.onPhotoMarkerTap,
    this.cursor,
    this.goalInRange = false,
  });

  /// The goal [target] stretches the left axis and its line is always drawn
  /// (the photo viewer, with or without [progress]). False (Home, Reports):
  /// the axis is the drawn values' only and the goal line is drawn only when
  /// the goal lies on it ([weightTrendGoalPlacement]).
  final bool goalInRange;

  /// Put on the `LineChart` itself.
  final Key? chartKey;

  /// At least two, strictly increasing by day.
  final List<WeightTrendDayPoint> days;
  final List<WeightTrendMarker> markers;

  /// Goal weight in kg; `<= 0` draws no goal line.
  final double target;
  final int maxYIntervals;

  /// Draws the photo lane (OI-648): a [kWeightTrendLaneHeight] row of camera
  /// chips above the plot, one per photo day (merged when they would
  /// overlap), each with a dashed line down to its day. A tap on a chip calls
  /// [onPhotoMarkerTap], in cursor mode too. The row is kept when there is no
  /// chip to draw, so the caller decides the height.
  final bool lane;

  /// The goal drawing of the photo viewer (OI-659): a start line at the first
  /// drawn weigh-in, the progress filled in between it and the weight line on
  /// the goal's side, and the kg still to go between the latest point and the
  /// goal line ([target]). Null (Home, Reports): none of it.
  final WeightTrendProgress? progress;
  final void Function(WeightTrendMarker marker)? onPhotoMarkerTap;
  final WeightTrendCursor? cursor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        // ONE layout pass: the plot size here is the tap rule's, the lane's
        // and the dashed lines' (the lane row sits above the chart).
        builder: (context, constraints) => _chart(
          Size(
            constraints.maxWidth - kWeightTrendLeftReserved,
            constraints.maxHeight -
                (lane ? kWeightTrendLaneHeight : 0) -
                kWeightTrendBottomReserved,
          ),
          constraints.maxWidth,
        ),
      );

  Widget _chart(Size plotSize, double fullWidth) {
    final first = days.first.day;
    final spots = [
      for (final d in days)
        FlSpot(d.day.difference(first).inDays.toDouble(), d.weight),
    ];
    final free = [
      for (final m in markers)
        if (m.dayIndex == null) m,
    ];
    final photoDayIndexes = {
      for (final m in markers)
        if (m.dayIndex != null) m.dayIndex!,
    };
    final photoXs = {for (final i in photoDayIndexes) spots[i].x};

    // A saved weight can lie off the line, so the photo dots count too.
    final range = weightTrendDataRange(
        [for (final s in spots) s.y], [for (final m in markers) m.y])!;
    var lo = range.lo;
    var hi = range.hi;
    if (goalInRange && target > 0) {
      if (target < lo) lo = target;
      if (target > hi) hi = target;
    }
    final axis = weightTrendYAxis(lo, hi, maxIntervals: maxYIntervals);
    final drawGoal = goalInRange
        ? target > 0
        : weightTrendGoalPlacement(target, axis) ==
            WeightTrendGoalPlacement.inside;

    var maxX = spots.last.x;
    if (markers.isNotEmpty && markers.last.x > maxX) maxX = markers.last.x;
    final axisMaxX = maxX <= 0 ? 1.0 : maxX;
    final spanDays = axisMaxX.round();
    final xIntervals =
        weightTrendXIntervals(plotSize.width, weightTrendXLabelChars(spanDays));

    final goldRadius = weightTrendGoldDotRadius(days.length);
    final cursorMode = cursor != null;
    final cx = cursor?.x;
    final cy = cursor?.y;
    final hasCursor = cx != null && cy != null;
    final onMarkerTap = onPhotoMarkerTap;
    final goalDrawing = progress;

    // Where each photo dot is drawn inside the plot: the tap rule's input,
    // the lane chips' x and the dashed lines'.
    final markerPx = [
      for (final m in markers)
        weightTrendPlotPixel(m.x, m.y,
            minX: 0,
            maxX: axisMaxX,
            minY: axis.min,
            maxY: axis.max,
            plotSize: plotSize),
    ];

    FlDotPainter photoDot() => FlDotCirclePainter(
          radius: kWeightTrendPhotoDotRadius,
          color: AppColors.ok,
          strokeWidth: 1,
          strokeColor: AppColors.bg,
        );

    void onTouch(FlTouchEvent event, LineTouchResponse? response) {
      final c = cursor;
      if (c != null) {
        final kind = weightTrendTouchKind(event);
        // The move first, then the release: a tap-up is both.
        if (kind.moves && response != null) {
          c.onMove(response.touchChartCoordinate.dx);
        }
        if (kind.releases) c.onRelease();
        return;
      }
      // Tap-up only: a press-and-hold or a slide shows tooltips and never
      // ends in a tap-up.
      if (event is! FlTapUpEvent || onMarkerTap == null || markers.isEmpty) {
        return;
      }
      final hit = weightTrendMarkerHit(event.localPosition, markerPx);
      if (hit != null) onMarkerTap(markers[hit]);
    }

    final chart = LineChart(
      key: chartKey,
      // In cursor mode the cursor must sit under the finger, not ease to it.
      duration: cursorMode ? Duration.zero : const Duration(milliseconds: 150),
      LineChartData(
        minX: 0,
        maxX: axisMaxX,
        minY: axis.min,
        maxY: axis.max,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: axis.step,
          getDrawingHorizontalLine: (v) => FlLine(
              color: AppColors.line2.withValues(alpha: 0.5), strokeWidth: 0.5),
        ),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: kWeightTrendLeftReserved,
              interval: axis.step,
              // The ends are not step multiples: only multiples inside the
              // axis are labelled, as the grid lines are.
              minIncluded: false,
              maxIncluded: false,
              getTitlesWidget: (v, meta) => Text(
                  weightTrendYLabel(v, axis.step),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: AppTypography.monoXs.copyWith(
                      fontSize: 10,
                      letterSpacing: 0,
                      color: AppColors.textDim)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: kWeightTrendBottomReserved,
              interval: weightTrendXInterval(axisMaxX, xIntervals),
              minIncluded: true,
              maxIncluded: false,
              getTitlesWidget: (v, meta) => SideTitleWidget(
                meta: meta,
                fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                child: Text(
                    weightTrendXLabel(
                        first.add(Duration(days: v.round())), spanDays),
                    style: AppTypography.monoXs.copyWith(
                        fontSize: 9,
                        letterSpacing: 0,
                        color: AppColors.textDim)),
              ),
            ),
          ),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        // No chart border: it would add to the plot's padding, and the tap
        // rule's plot size is "the widget minus the two reserved sizes". The
        // two axis lines are extra lines instead.
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          handleBuiltInTouches: !cursorMode,
          // None when there is nothing to report: no cursor, and no photo
          // dot that a tap could open.
          touchCallback:
              cursorMode || (onMarkerTap != null && markers.isNotEmpty)
                  ? onTouch
                  : null,
          // A plain weigh-in: a hairline and its own dot, enlarged. A
          // zero-width bar (photo-only dots, the cursor) never has one.
          getTouchedSpotIndicator: (bar, indexes) => [
            for (final i in indexes)
              bar.barWidth == 0
                  ? null
                  : TouchedSpotIndicatorData(
                      const FlLine(color: AppColors.textMute, strokeWidth: 1),
                      FlDotData(
                        getDotPainter: (s, pct, b, _) => FlDotCirclePainter(
                          radius: 5,
                          color: photoDayIndexes.contains(i)
                              ? AppColors.ok
                              : AppColors.accent,
                          strokeWidth: 2,
                          strokeColor: AppColors.bg,
                        ),
                      ),
                    ),
          ],
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (touched) => touched.map((s) {
              // One entry per touched spot; none for a photo-only dot.
              if (s.barIndex != 0) return null;
              // The day comes from the spot's INDEX into the drawn days
              // (`spotIndex` = `bar.spots.indexOf(spot)`), never from `s.x`.
              final i = s.spotIndex;
              final text = i >= 0 && i < days.length
                  ? weightTrendTooltipText(days[i])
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
        // Under the bars, so no line crosses a dot. Order: the two axis
        // lines, the goal line; the cursor hairline is the LAST vertical line.
        extraLinesData: ExtraLinesData(
          extraLinesOnTop: false,
          horizontalLines: [
            HorizontalLine(
                y: axis.min, color: AppColors.border, strokeWidth: 1),
            // The start: its label on the side away from the lane (below the
            // line for a Cut, whose start is the top of the graph).
            if (goalDrawing != null)
              HorizontalLine(
                y: spots.first.y,
                color: AppColors.textDim.withValues(alpha: 0.55),
                strokeWidth: 1,
                dashArray: [2, 4],
                label: HorizontalLineLabel(
                  show: true,
                  alignment: goalDrawing.lose
                      ? Alignment.bottomRight
                      : Alignment.topRight,
                  labelResolver: (_) => weightTrendStartLabel(spots.first.y),
                  style: AppTypography.monoXs.copyWith(color: AppColors.textDim),
                ),
              ),
            // The goal line stays the LAST horizontal line.
            if (drawGoal)
              HorizontalLine(
                y: target,
                color: AppColors.ok.withValues(alpha: 0.5),
                strokeWidth: 1,
                dashArray: [4, 4],
                label: HorizontalLineLabel(
                  show: true,
                  // The viewer's goal drawing picks its side; otherwise the
                  // label points into the plot.
                  alignment: goalDrawing != null
                      ? (goalDrawing.lose
                          ? Alignment.topLeft
                          : Alignment.bottomLeft)
                      : (weightTrendGoalLabelAbove(target, axis)
                          ? Alignment.topLeft
                          : Alignment.bottomLeft),
                  labelResolver: (_) => weightTrendGoalLabel(target,
                      withTenths: goalDrawing != null),
                  style: AppTypography.monoXs.copyWith(color: AppColors.ok),
                ),
              ),
          ],
          verticalLines: [
            VerticalLine(x: 0, color: AppColors.border, strokeWidth: 1),
            if (cursorMode && hasCursor)
              VerticalLine(x: cx, color: AppColors.textMute, strokeWidth: 1),
          ],
        ),
        lineBarsData: [
          // Bar 0: the line and one dot per weigh-in.
          LineChartBarData(
            spots: spots,
            isCurved: false,
            color: AppColors.accent,
            barWidth: 2.5,
            dotData: FlDotData(
              show: goldRadius > 0 || photoXs.isNotEmpty,
              // No index here: a photo day is known by its x.
              checkToShowDot: (spot, bar) =>
                  goldRadius > 0 || photoXs.contains(spot.x),
              getDotPainter: (s, pct, bar, i) => photoDayIndexes.contains(i)
                  ? photoDot()
                  : FlDotCirclePainter(
                      radius: goldRadius,
                      color: AppColors.accent,
                      strokeWidth: 1,
                      strokeColor: AppColors.bg,
                    ),
            ),
            // With the goal drawing the filled progress takes its place.
            belowBarData: BarAreaData(
              show: goalDrawing == null,
              color: AppColors.accent.withValues(alpha: 0.06),
            ),
          ),
          // Photos on days with no weigh-in: a bar that draws only its dots,
          // so bar 0's spot indexes (the tooltip's key) are untouched.
          if (free.isNotEmpty)
            LineChartBarData(
              spots: [for (final m in free) FlSpot(m.x, m.y)],
              color: Colors.transparent,
              barWidth: 0,
              dotData: FlDotData(
                show: true,
                getDotPainter: (s, pct, bar, i) => photoDot(),
              ),
            ),
          // The cursor: one filled gold dot.
          if (cursorMode && hasCursor)
            LineChartBarData(
              spots: [FlSpot(cx, cy)],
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
    );
    if (!lane && goalDrawing == null) return chart;

    Offset px(double x, double y) => weightTrendPlotPixel(x, y,
        minX: 0,
        maxX: axisMaxX,
        minY: axis.min,
        maxY: axis.max,
        plotSize: plotSize);
    final startY = px(0, spots.first.y).dy;
    final latestY = px(spots.last.x, spots.last.y).dy;
    final goalY = px(0, target).dy;
    final toGo = goalDrawing?.toGoKg;
    // Under the chart (its background is transparent), so nothing drawn here
    // crosses the weight line, a dot or a tooltip.
    final plot = Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: WeightTrendUnderlayPainter(
              plotSize: plotSize,
              lines: [
                if (lane)
                  for (final m in markerPx) ?weightTrendLaneDropLine(m),
              ],
              fill: goalDrawing == null
                  ? const []
                  : weightTrendProgressFill(
                      [for (final s in spots) px(s.x, s.y)], startY,
                      lose: goalDrawing.lose),
              toGoText: toGo == null || target <= 0
                  ? null
                  : weightTrendToGoText(toGo),
              toGoBracket: toGo == null || target <= 0
                  ? null
                  : weightTrendToGoBracket(latestY, goalY),
              goalY: goalY,
              latestY: latestY,
            ),
          ),
        ),
        chart,
      ],
    );
    if (!lane) return plot;

    final chips = weightTrendLaneChips([
      for (final m in markerPx)
        weightTrendLaneChipCentre(kWeightTrendLeftReserved + m.dx, fullWidth),
    ]);
    return Column(
      children: [
        SizedBox(
          height: kWeightTrendLaneHeight,
          child: Stack(
            children: [
              // Later chips are later children: where two tap boxes overlap
              // the later day's chip takes the tap.
              for (var i = 0; i < chips.length; i++)
                Positioned(
                  left: chips[i].centre - kWeightTrendLaneHitWidth / 2,
                  top: 0,
                  width: kWeightTrendLaneHitWidth,
                  height: kWeightTrendLaneHeight,
                  child: _laneChip(i, weightTrendLaneMarker(markers, chips[i])),
                ),
            ],
          ),
        ),
        Expanded(child: plot),
      ],
    );
  }

  Widget _laneChip(int index, WeightTrendMarker marker) {
    final onMarkerTap = onPhotoMarkerTap;
    final onTap = onMarkerTap == null ? null : () => onMarkerTap(marker);
    final count = marker.photoIds.length;
    final day = days.first.day.add(Duration(days: marker.x.round()));
    return Semantics(
      key: Key('weight_trend_lane_chip_$index'),
      button: onTap != null,
      label: weightTrendLaneChipLabel(count, weightTrendDateLabel(day)),
      onTap: onTap,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Container(
              width: kWeightTrendLaneChipWidth,
              height: kWeightTrendLaneChipHeight,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.cardHi,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: AppColors.ok),
              ),
              child: count > 1
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('$count',
                          textScaler: TextScaler.noScaling,
                          style: AppTypography.monoXs.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0,
                              height: 1,
                              color: AppColors.ok)),
                    )
                  : const Icon(Icons.photo_camera,
                      size: 9, color: AppColors.ok),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the graph paints UNDER its chart: one dashed line per photo day of
/// the lane (from the lane down to just above the day's dot), and the goal
/// drawing of the photo viewer (the filled progress, the "to go" bracket and
/// its text). Coordinates are plot pixels; the plot starts
/// [kWeightTrendLeftReserved] from the left. It knows nothing of the cursor,
/// so a cursor move never repaints it.
class WeightTrendUnderlayPainter extends CustomPainter {
  const WeightTrendUnderlayPainter({
    required this.plotSize,
    required this.lines,
    this.fill = const [],
    this.toGoText,
    this.toGoBracket,
    this.goalY = 0,
    this.latestY = 0,
  });

  final Size plotSize;
  final List<({Offset from, Offset to})> lines;

  /// The outline of the filled progress; empty = none.
  final List<Offset> fill;

  /// `2.7 KG TO GO`, or null.
  final String? toGoText;

  /// The bracket's two ends (y), or null: the goal is too near to bracket.
  final ({double from, double to})? toGoBracket;
  final double goalY;
  final double latestY;

  /// The bracket stands this far inside the plot's right edge.
  static const double bracketInset = 7;

  /// Where the "to go" text is drawn (its top-left, plot pixels) for a text
  /// [textSize] big, or null when it has no room. With a bracket: directly
  /// left of it, at mid height. Without one (the goal is near): right-aligned
  /// 4 px inside the plot's edge, on the side of the goal line AWAY from the
  /// latest point, and only when that side has the room.
  Offset? toGoTextOrigin(Size textSize) {
    final bracket = toGoBracket;
    if (bracket != null) {
      return Offset(
          plotSize.width - bracketInset - 7 - textSize.width,
          (bracket.from + bracket.to) / 2 - textSize.height / 2);
    }
    final below = goalY >= latestY;
    final top = below ? goalY + 4 : goalY - 4 - textSize.height;
    if (top < 0 || top + textSize.height > plotSize.height) return null;
    return Offset(plotSize.width - 4 - textSize.width, top);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(kWeightTrendLeftReserved, 0);
    if (fill.length >= 3) {
      canvas.drawPath(
        Path()..addPolygon(fill, true),
        Paint()..color = AppColors.ok.withValues(alpha: 0.13),
      );
    }
    final dashed = Paint()
      ..color = AppColors.ok.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (final line in lines) {
      // Dash 2, gap 2.
      for (var y = line.from.dy; y < line.to.dy; y += 4) {
        final end = y + 2 < line.to.dy ? y + 2 : line.to.dy;
        canvas.drawLine(
            Offset(line.from.dx, y), Offset(line.from.dx, end), dashed);
      }
    }
    final text = toGoText;
    if (text == null) return;
    final solid = Paint()
      ..color = AppColors.ok
      ..strokeWidth = 1.2;
    final bracket = toGoBracket;
    if (bracket != null) {
      final x = plotSize.width - bracketInset;
      canvas.drawLine(Offset(x, bracket.from), Offset(x, bracket.to), solid);
      canvas.drawLine(
          Offset(x - 3, bracket.from), Offset(x + 3, bracket.from), solid);
      canvas.drawLine(
          Offset(x - 3, bracket.to), Offset(x + 3, bracket.to), solid);
    }
    final painter = TextPainter(
      text: TextSpan(
          text: text,
          style: AppTypography.monoXs.copyWith(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: AppColors.ok)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final origin = toGoTextOrigin(painter.size);
    if (origin != null) painter.paint(canvas, origin);
  }

  @override
  bool shouldRepaint(WeightTrendUnderlayPainter old) {
    if (old.plotSize != plotSize ||
        old.toGoText != toGoText ||
        old.toGoBracket != toGoBracket ||
        old.goalY != goalY ||
        old.latestY != latestY ||
        old.lines.length != lines.length ||
        old.fill.length != fill.length) {
      return true;
    }
    for (var i = 0; i < lines.length; i++) {
      if (old.lines[i] != lines[i]) return true;
    }
    for (var i = 0; i < fill.length; i++) {
      if (old.fill[i] != fill[i]) return true;
    }
    return false;
  }
}
