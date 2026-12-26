import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart'
    show kWeightTrendBottomReserved;
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

import '../services/photo_timeline_graph.dart';

/// Whether a chart touch moves the cursor, and whether it ends a touch
/// (weight photo timeline, slice 2b-ii PR A). The rule lives with the shared
/// graph ([weightTrendTouchKind]); this name is the viewer's.
({bool moves, bool releases}) photoTimelineTouchKind(FlTouchEvent event) =>
    weightTrendTouchKind(event);

/// The weight graph at the bottom of the photo viewer: the shared graph
/// ([WeightTrendGraph], OI-645) in cursor mode. A tap or a finger sliding
/// along it reports the NEAREST point at every position ([onCursor]); lifting
/// the finger reports [onRelease]. It holds no state: the viewer owns the
/// cursor.
class PhotoTimelineGraphView extends StatelessWidget {
  const PhotoTimelineGraphView({
    super.key,
    required this.graph,
    required this.cursorIndex,
    required this.onCursor,
    required this.onRelease,
    this.onPhotoMarkerTap,
    this.boxHeight = 146,
    this.target = 0,
    this.progress,
  });

  /// Must have at least two points.
  final PhotoTimelineGraph graph;

  /// Index into `graph.points`; below 0 draws no cursor.
  final int cursorIndex;
  final ValueChanged<int> onCursor;
  final VoidCallback onRelease;

  /// A tap on a chip of the photo lane (OI-648).
  final void Function(WeightTrendMarker marker)? onPhotoMarkerTap;

  /// The height of the graph WITH its photo lane (the viewer's
  /// `photoTimelineGraphHeight`); with no photo dot there is no lane and the
  /// box is that much lower.
  final double boxHeight;

  /// Goal weight in kg; `<= 0` draws no goal line.
  final double target;

  /// The start line, the filled progress and the kg to go (OI-659), or null.
  final WeightTrendProgress? progress;

  @override
  Widget build(BuildContext context) {
    final points = graph.points;
    final at = cursorIndex >= 0 && cursorIndex < points.length
        ? points[cursorIndex]
        : null;
    final lane = graph.markers.isNotEmpty;
    final height = boxHeight - (lane ? 0 : kWeightTrendLaneHeight);
    // One grid step per 44 px of plot, between 3 and 6.
    final plotHeight = height -
        (lane ? kWeightTrendLaneHeight : 0) -
        kWeightTrendBottomReserved;
    return SizedBox(
      height: height,
      child: WeightTrendGraph(
        chartKey: const Key('photo_viewer_graph'),
        days: graph.days,
        markers: graph.markers,
        target: target,
        // The viewer shows the way to the goal: it stays on the axis.
        goalInRange: true,
        progress: progress,
        maxYIntervals: (plotHeight / 44).floor().clamp(3, 6),
        lane: lane,
        onPhotoMarkerTap: onPhotoMarkerTap,
        cursor: WeightTrendCursor(
          x: at?.x,
          y: at?.y,
          onMove: (dataX) {
            final i = photoTimelineCursorAt(dataX, points);
            if (i >= 0 && i != cursorIndex) onCursor(i);
          },
          onRelease: onRelease,
        ),
      ),
    );
  }
}
