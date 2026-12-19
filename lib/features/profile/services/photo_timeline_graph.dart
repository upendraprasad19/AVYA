// Weight photo timeline, slice 2b-ii PR A (docs/plans/weight-photo-viewer-graph.md,
// section 3.1): the points of the graph inside the photo viewer and where its
// cursor lands. Pure rules over the shared graph's own day and photo-dot rules
// (one point per weigh-in day since OI-645).
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

import '../providers/photo_timeline_provider.dart';

/// One place the viewer's cursor can sit: a drawn weigh-in, or a photo dot on
/// a day with no weigh-in.
class PhotoTimelinePoint {
  const PhotoTimelinePoint({
    required this.x,
    required this.y,
    required this.day,
    required this.photoIds,
  });

  /// Days since the first drawn point.
  final double x;

  /// Where the point is drawn: the day's weigh-in, or a photo-only dot's
  /// height. For drawing only; no text reads it.
  final double y;

  /// The weigh-in's day, or the photo-only dot's day.
  final DateTime day;

  /// Oldest first; empty for a point with no photo. `.last` is the photo the
  /// cursor shows.
  final List<String> photoIds;
}

class PhotoTimelineGraph {
  const PhotoTimelineGraph({
    required this.days,
    required this.markers,
    required this.points,
  });

  final List<WeightTrendDayPoint> days;
  final List<WeightTrendMarker> markers;

  /// Sorted by x, strictly increasing. Empty when there is no graph to draw
  /// (fewer than two drawn weigh-in days).
  final List<PhotoTimelinePoint> points;
}

/// The viewer's graph: every weigh-in day of the whole series with the photo
/// dots (the shared graph's own day and marker rules, OI-645).
PhotoTimelineGraph photoTimelineGraph(
    List<WeightEntryData> weighIns, List<PhotoTimelineEntry> photos) {
  final days = weightTrendDays(weightTrendWindow([
    for (final e in weighIns) WeightTrendPoint(date: e.date, weight: e.weight),
  ], null));
  if (days.length < 2) {
    return PhotoTimelineGraph(
        days: days, markers: const [], points: const []);
  }
  final markers = weightTrendMarkers(days, weightTrendPhotosOf(photos));
  final first = days.first.day;
  final markerOfDay = <int, WeightTrendMarker>{
    for (final m in markers)
      if (m.dayIndex != null) m.dayIndex!: m,
  };
  final points = <PhotoTimelinePoint>[
    for (var i = 0; i < days.length; i++)
      PhotoTimelinePoint(
        x: days[i].day.difference(first).inDays.toDouble(),
        y: days[i].weight,
        day: days[i].day,
        photoIds: markerOfDay[i]?.photoIds ?? const [],
      ),
  ];
  for (final m in markers) {
    if (m.dayIndex != null) continue;
    points.add(PhotoTimelinePoint(
      x: m.x,
      y: m.y,
      day: first.add(Duration(days: m.x.round())),
      photoIds: m.photoIds,
    ));
  }
  points.sort((a, b) => a.x.compareTo(b.x));
  return PhotoTimelineGraph(days: days, markers: markers, points: points);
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

/// The point for a remembered [day]: the point of exactly that day, else the
/// nearest by day (a tie: the later). -1 for no points. A day is what the
/// viewer remembers of a scrub, so the cursor stays on it when the points
/// change under it (a weigh-in added).
int photoTimelinePointOfDay(DateTime day, List<PhotoTimelinePoint> points) {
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
