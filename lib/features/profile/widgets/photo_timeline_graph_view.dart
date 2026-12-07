import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';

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
    final at = cursorIndex >= 0 && cursorIndex < points.length
        ? points[cursorIndex]
        : null;
    return SizedBox(
      height: height,
      child: WeightTrendGraph(
        chartKey: const Key('photo_viewer_graph'),
        days: graph.days,
        markers: graph.markers,
        maxYIntervals: 3,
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
