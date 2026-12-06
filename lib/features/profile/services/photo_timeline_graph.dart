// Weight photo timeline, slice 2b-ii PR A (docs/plans/weight-photo-viewer-graph.md,
// section 3.1): the points of the graph inside the photo viewer and where its
// cursor lands. Pure rules over the Home graph's own bucket and ring rules.
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

import '../providers/photo_timeline_provider.dart';

/// One place the viewer's cursor can sit: a drawn weight point, or a photo
/// ring in a period with no weigh-in.
class PhotoTimelinePoint {
  const PhotoTimelinePoint({
    required this.x,
    required this.y,
    required this.day,
    required this.periodStart,
    required this.periodEnd,
    required this.photoIds,
  });

  /// Days since the first drawn point.
  final double x;

  /// Where the point is DRAWN: the bucket's weight (a mean when the graph is
  /// averaged) or a free ring's height. For drawing only; no text reads it.
  final double y;

  /// The bucket's last weigh-in day, or the free ring's latest photo day.
  final DateTime day;

  /// The period the point stands for, both days inclusive (a daily point:
  /// its own day twice).
  final DateTime periodStart;
  final DateTime periodEnd;

  /// Oldest first; empty for a point with no photo. `.last` is the photo the
  /// cursor shows.
  final List<String> photoIds;
}

class PhotoTimelineGraph {
  const PhotoTimelineGraph({
    required this.granularity,
    required this.buckets,
    required this.markers,
    required this.points,
  });

  final WeightTrendGranularity granularity;
  final List<WeightTrendBucket> buckets;
  final List<WeightTrendMarker> markers;

  /// Sorted by x, strictly increasing. Empty when there is no graph to draw
  /// (fewer than two drawn weight points).
  final List<PhotoTimelinePoint> points;
}

DateTime _periodEnd(DateTime start, WeightTrendGranularity g) {
  switch (g) {
    case WeightTrendGranularity.daily:
      return start;
    case WeightTrendGranularity.weekly:
      return start.add(const Duration(days: 6));
    case WeightTrendGranularity.monthly:
      return DateTime.utc(start.year, start.month + 1, 0);
  }
}

/// The viewer's graph: the Home graph's `All` range (every weigh-in, or
/// weekly / monthly averages by the span) with the photo rings.
PhotoTimelineGraph photoTimelineGraph(
    List<WeightEntryData> weighIns, List<PhotoTimelineEntry> photos) {
  final sorted = weightTrendWindow([
    for (final e in weighIns) WeightTrendPoint(date: e.date, weight: e.weight),
  ], null);
  final plot =
      weightTrendPlot(sorted, weightTrendGranularityFor('All', sorted));
  final g = plot.granularity;
  final buckets = plot.buckets;
  if (buckets.length < 2) {
    return PhotoTimelineGraph(
        granularity: g, buckets: buckets, markers: const [], points: const []);
  }
  final markers = weightTrendMarkers(buckets, g, weightTrendPhotosOf(photos));
  final first = buckets.first.at;
  final ringOfBucket = <int, WeightTrendMarker>{
    for (final m in markers)
      if (m.bucketIndex != null) m.bucketIndex!: m,
  };
  final points = <PhotoTimelinePoint>[
    for (var i = 0; i < buckets.length; i++)
      PhotoTimelinePoint(
        x: buckets[i].at.difference(first).inDays.toDouble(),
        y: buckets[i].weight,
        day: buckets[i].at,
        periodStart: buckets[i].periodStart,
        periodEnd: _periodEnd(buckets[i].periodStart, g),
        photoIds: ringOfBucket[i]?.photoIds ?? const [],
      ),
  ];
  for (final m in markers) {
    if (m.bucketIndex != null) continue;
    final day = first.add(Duration(days: m.x.round()));
    final start = weightTrendPeriodOf(day, g);
    points.add(PhotoTimelinePoint(
      x: m.x,
      y: m.y,
      day: day,
      periodStart: start,
      periodEnd: _periodEnd(start, g),
      photoIds: m.photoIds,
    ));
  }
  points.sort((a, b) => a.x.compareTo(b.x));
  return PhotoTimelineGraph(
      granularity: g, buckets: buckets, markers: markers, points: points);
}

/// The point a finger at data-x [x] chooses: the nearest one; exactly between
/// two, the LATER. An x left or right of every point gives the first / last.
/// -1 for no points.
int photoTimelineCursorAt(double x, List<PhotoTimelinePoint> points) {
  var best = -1;
  var bestD = double.infinity;
  for (var i = 0; i < points.length; i++) {
    final d = (points[i].x - x).abs();
    if (d <= bestD) {
      bestD = d;
      best = i;
    }
  }
  return best;
}

/// The point that holds [photoId], or -1 (a photo before the first drawn
/// point has none).
int photoTimelinePointOfPhoto(String photoId, List<PhotoTimelinePoint> points) {
  for (var i = 0; i < points.length; i++) {
    if (points[i].photoIds.contains(photoId)) return i;
  }
  return -1;
}

/// The point for a remembered [day]: the one whose period contains it, else
/// the nearest by its own day (a tie: the later). -1 for no points. A day is
/// what the viewer remembers of a scrub, so the cursor stays on it when the
/// points change under it (a weigh-in added, daily turning weekly).
int photoTimelinePointOfDay(DateTime day, List<PhotoTimelinePoint> points) {
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    if (!day.isBefore(p.periodStart) && !day.isAfter(p.periodEnd)) return i;
  }
  var best = -1;
  var bestD = 1 << 62;
  for (var i = 0; i < points.length; i++) {
    final d = points[i].day.difference(day).inDays.abs();
    if (d <= bestD) {
      bestD = d;
      best = i;
    }
  }
  return best;
}
