// Weight photo timeline, slice 2b-i (docs/plans/weight-photo-markers.md): which
// points of the weight graph carry a gold photo ring, and which ring a tap
// lands on. Pure rules; the chart (`weight_trend_chart.dart`) draws them.
import 'dart:ui' show Offset, Size;

import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

/// A progress photo as the graph needs it.
class WeightTrendPhoto {
  final String id;

  /// UTC calendar day of the IST date the photo was taken on (the same day
  /// key as a weigh-in's, see `weightTrendDay`).
  final DateTime day;

  /// The capture instant: orders the photos of one day.
  final DateTime takenAt;

  /// The weight saved with the photo, if any.
  final double? weightKg;

  const WeightTrendPhoto({
    required this.id,
    required this.day,
    required this.takenAt,
    this.weightKg,
  });
}

/// One gold ring on the graph.
class WeightTrendMarker {
  /// Days since the first drawn bucket's `at`; never negative.
  final double x;
  final double y;

  /// The drawn point the ring sits on; null for a ring between or after the
  /// drawn points (a photo in a period with no weigh-in, D12).
  final int? bucketIndex;

  /// Oldest first (capture time, then id). `.last` is the photo a tap opens.
  final List<String> photoIds;

  const WeightTrendMarker({
    required this.x,
    required this.y,
    required this.bucketIndex,
    required this.photoIds,
  });
}

/// A tap opens a ring only within this many pixels of its centre.
const double kWeightTrendMarkerHitRadiusPx = 22;

/// The first day of the period [day] lies in at granularity [g]: the day
/// itself, its Monday, or the 1st of its month (UTC days).
DateTime weightTrendPeriodOf(DateTime day, WeightTrendGranularity g) {
  switch (g) {
    case WeightTrendGranularity.daily:
      return day;
    case WeightTrendGranularity.weekly:
      return day.subtract(Duration(days: day.weekday - 1));
    case WeightTrendGranularity.monthly:
      return DateTime.utc(day.year, day.month, 1);
  }
}

/// The rings for [buckets] drawn at the [effective] granularity (what
/// `weightTrendPlot` returned, never the requested one).
///
/// - A photo whose day lies in a drawn bucket's period (its day; its Monday to
///   Sunday week; its calendar month) joins that bucket's ring, at the
///   bucket's own spot.
/// - A photo in a period with no drawn bucket gets a free ring at the LATEST
///   photo day of that period: at the weight saved with the latest photo of
///   it that has one, else on the straight line between the drawn points
///   around it (the last point's weight after the last point).
/// - A free photo before the first drawn point is dropped.
///
/// Sorted by x, strictly increasing. Fewer than two buckets: no rings (the
/// chart shows its single-point message). The input order is not trusted: the
/// photos are sorted by (`takenAt`, `id`) here.
List<WeightTrendMarker> weightTrendMarkers(List<WeightTrendBucket> buckets,
    WeightTrendGranularity effective, List<WeightTrendPhoto> photos) {
  if (buckets.length < 2 || photos.isEmpty) return const [];
  final sorted = [...photos]..sort((a, b) {
      final c = a.takenAt.compareTo(b.takenAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final first = buckets.first.at;
  double xOf(DateTime day) => day.difference(first).inDays.toDouble();

  final bucketOfPeriod = <DateTime, int>{
    for (var i = 0; i < buckets.length; i++) buckets[i].periodStart: i,
  };
  final onBucket = <int, List<WeightTrendPhoto>>{};
  final free = <DateTime, List<WeightTrendPhoto>>{};
  for (final p in sorted) {
    final period = weightTrendPeriodOf(p.day, effective);
    final i = bucketOfPeriod[period];
    if (i != null) {
      (onBucket[i] ??= []).add(p);
    } else {
      (free[period] ??= []).add(p);
    }
  }

  double lineAt(double x) {
    if (x >= xOf(buckets.last.at)) return buckets.last.weight;
    for (var i = 1; i < buckets.length; i++) {
      final x1 = xOf(buckets[i].at);
      if (x <= x1) {
        final x0 = xOf(buckets[i - 1].at);
        final y0 = buckets[i - 1].weight;
        final y1 = buckets[i].weight;
        return y0 + (y1 - y0) * (x - x0) / (x1 - x0);
      }
    }
    return buckets.last.weight;
  }

  final out = <WeightTrendMarker>[];
  onBucket.forEach((i, group) {
    out.add(WeightTrendMarker(
      x: xOf(buckets[i].at),
      y: buckets[i].weight,
      bucketIndex: i,
      photoIds: [for (final p in group) p.id],
    ));
  });
  free.forEach((_, group) {
    var latestDay = group.first.day;
    for (final p in group) {
      if (p.day.isAfter(latestDay)) latestDay = p.day;
    }
    final x = xOf(latestDay);
    if (x < 0) return; // before the first drawn point: no ring on this chip
    double? saved;
    for (final p in group) {
      if (p.weightKg != null) saved = p.weightKg; // the latest that has one
    }
    out.add(WeightTrendMarker(
      x: x,
      y: saved ?? lineAt(x),
      bucketIndex: null,
      photoIds: [for (final p in group) p.id],
    ));
  });
  out.sort((a, b) => a.x.compareTo(b.x));
  return out;
}

/// Where the data point ([x], [y]) is drawn inside a plot of [plotSize]
/// pixels (origin top-left, y grows downwards), for the given axis ranges.
Offset weightTrendPlotPixel(
  double x,
  double y, {
  required double minX,
  required double maxX,
  required double minY,
  required double maxY,
  required Size plotSize,
}) {
  final dx = maxX == minX ? 0.0 : (x - minX) / (maxX - minX) * plotSize.width;
  final dy = maxY == minY
      ? 0.0
      : plotSize.height - (y - minY) / (maxY - minY) * plotSize.height;
  return Offset(dx, dy);
}

/// The index (into [markerPx]) of the ring a tap at [tap] opens, or null:
/// the nearest ring within [kWeightTrendMarkerHitRadiusPx] (in both
/// directions), unless a drawn point ([plainPointPx]) is STRICTLY nearer to
/// the tap than that ring (the tap was for that point's tooltip). The point a
/// ring sits on is at the ring's own pixel, so it never outbids its ring.
int? weightTrendMarkerHit(
    Offset tap, List<Offset> markerPx, List<Offset> plainPointPx) {
  int? best;
  var bestD = double.infinity;
  for (var i = 0; i < markerPx.length; i++) {
    final d = (markerPx[i] - tap).distance;
    if (d < bestD) {
      bestD = d;
      best = i;
    }
  }
  if (best == null || bestD > kWeightTrendMarkerHitRadiusPx) return null;
  for (final p in plainPointPx) {
    if ((p - tap).distance < bestD) return null;
  }
  return best;
}
