// Which points of the weight graph are photo days (green dots), and which dot a
// tap lands on (weight photo timeline slice 2b-i; the day rule and the tap rule
// are OI-645, docs/plans/web-obs-shared-weight-graph.md). Pure rules; the
// shared graph (`weight_trend_graph.dart`) draws them.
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

/// One photo dot on the graph: a day that has at least one progress photo.
class WeightTrendMarker {
  /// Days since the first drawn day; never negative.
  final double x;
  final double y;

  /// The drawn weigh-in the dot IS (that point is drawn green); null for a
  /// photo on a day with no weigh-in, which gets a dot of its own (D12).
  final int? dayIndex;

  /// Oldest first (capture time, then id). `.last` is the photo a tap opens.
  final List<String> photoIds;

  const WeightTrendMarker({
    required this.x,
    required this.y,
    required this.dayIndex,
    required this.photoIds,
  });
}

/// A quick tap opens a photo dot only within this many pixels of its centre.
/// 14, not the 22 of the old ring rule: with one point per day and a photo a
/// week, 22 px reached every point of a year-long graph.
const double kWeightTrendMarkerHitRadiusPx = 14;

/// The photo dots for the drawn [days] (the output of `weightTrendDays`).
///
/// - A photo taken on a drawn day joins that day's marker, at the day's own
///   point ([WeightTrendMarker.dayIndex] set).
/// - The photos of a day with NO drawn weigh-in form one free marker at that
///   day: at the weight saved with the latest photo of the day that has one,
///   else on the straight line between the drawn points around it (the last
///   point's weight after the last point).
/// - A free photo before the first drawn point is dropped.
///
/// Sorted by x, strictly increasing. Fewer than two days: no markers (the
/// card shows its single-point message). The input order is not trusted: the
/// photos are sorted by (`takenAt`, `id`) here.
List<WeightTrendMarker> weightTrendMarkers(
    List<WeightTrendDayPoint> days, List<WeightTrendPhoto> photos) {
  if (days.length < 2 || photos.isEmpty) return const [];
  final sorted = [...photos]..sort((a, b) {
      final c = a.takenAt.compareTo(b.takenAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final first = days.first.day;
  double xOf(DateTime day) => day.difference(first).inDays.toDouble();

  final indexOfDay = <DateTime, int>{
    for (var i = 0; i < days.length; i++) days[i].day: i,
  };
  final onDay = <int, List<WeightTrendPhoto>>{};
  final free = <DateTime, List<WeightTrendPhoto>>{};
  for (final p in sorted) {
    final i = indexOfDay[p.day];
    if (i != null) {
      (onDay[i] ??= []).add(p);
    } else {
      (free[p.day] ??= []).add(p);
    }
  }

  double lineAt(double x) {
    if (x >= xOf(days.last.day)) return days.last.weight;
    for (var i = 1; i < days.length; i++) {
      final x1 = xOf(days[i].day);
      if (x <= x1) {
        final x0 = xOf(days[i - 1].day);
        final y0 = days[i - 1].weight;
        final y1 = days[i].weight;
        return y0 + (y1 - y0) * (x - x0) / (x1 - x0);
      }
    }
    return days.last.weight;
  }

  final out = <WeightTrendMarker>[];
  onDay.forEach((i, group) {
    out.add(WeightTrendMarker(
      x: xOf(days[i].day),
      y: days[i].weight,
      dayIndex: i,
      photoIds: [for (final p in group) p.id],
    ));
  });
  free.forEach((day, group) {
    final x = xOf(day);
    if (x < 0) return; // before the first drawn point: no dot on this chip
    double? saved;
    for (final p in group) {
      if (p.weightKg != null) saved = p.weightKg; // the latest that has one
    }
    out.add(WeightTrendMarker(
      x: x,
      y: saved ?? lineAt(x),
      dayIndex: null,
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

/// The index (into [markerPx]) of the photo dot a quick tap at [tap] opens,
/// or null: the nearest dot within [kWeightTrendMarkerHitRadiusPx]; a tie goes
/// to the LATER dot. Plain weigh-in points do not compete: with one point per
/// day a neighbour is almost always nearer than the dot the finger aimed at
/// (their tooltips are read by pressing and holding or sliding, which never
/// ends in a tap).
int? weightTrendMarkerHit(Offset tap, List<Offset> markerPx) {
  int? best;
  var bestD = double.infinity;
  for (var i = 0; i < markerPx.length; i++) {
    final d = (markerPx[i] - tap).distance;
    if (d <= bestD) {
      bestD = d;
      best = i;
    }
  }
  if (best == null || bestD > kWeightTrendMarkerHitRadiusPx) return null;
  return best;
}

// --- The photo lane (OI-648, docs/plans/weight-photo-lane.md): a row of
// camera chips above the plot, one per photo day, merged when they would
// overlap. Pure rules; the shared graph draws them.

/// The height of the lane row above the plot.
const double kWeightTrendLaneHeight = 26;

/// Two chips whose centres are nearer than this draw as ONE chip.
const double kWeightTrendLaneChipMinGapPx = 22;

/// The drawn chip.
const double kWeightTrendLaneChipWidth = 16;
const double kWeightTrendLaneChipHeight = 12;

/// The width of one chip's tap box (it is as high as the lane).
const double kWeightTrendLaneHitWidth = 26;

/// A dashed line drops from the lane to this many pixels above a photo dot.
const double kWeightTrendLaneDropGapPx = 6;

/// One chip of the lane: the markers [from]..[to] (indexes into the markers
/// list, which is sorted by x) drawn as one chip centred at [centre], the
/// lane centre of marker [to], the LATEST of them.
class WeightTrendLaneChip {
  final int from;
  final int to;
  final double centre;

  const WeightTrendLaneChip({
    required this.from,
    required this.to,
    required this.centre,
  });
}

/// Where a chip for a marker drawn at lane-x [x] is centred in a lane
/// [laneWidth] wide: at [x], pulled in so the whole chip is inside the lane
/// (the latest weigh-in sits on the plot's right edge, and a lane clips and
/// hit-tests at its own bounds).
double weightTrendLaneChipCentre(double x, double laneWidth) {
  const half = kWeightTrendLaneChipWidth / 2;
  if (laneWidth <= kWeightTrendLaneChipWidth) return laneWidth / 2;
  if (x < half) return half;
  if (x > laneWidth - half) return laneWidth - half;
  return x;
}

/// The chips for markers whose lane centres are [centres] (sorted, as the
/// markers are). Walks from the LATEST marker backwards: a chip is anchored
/// on the current marker and takes every earlier marker whose centre is less
/// than [minGap] left of the ANCHOR. So the latest photo always anchors a
/// chip and two chips are never nearer than [minGap]. Sorted by centre.
List<WeightTrendLaneChip> weightTrendLaneChips(List<double> centres,
    {double minGap = kWeightTrendLaneChipMinGapPx}) {
  final out = <WeightTrendLaneChip>[];
  var i = centres.length - 1;
  while (i >= 0) {
    final anchor = centres[i];
    var from = i;
    while (from > 0 && anchor - centres[from - 1] < minGap) {
      from--;
    }
    out.add(WeightTrendLaneChip(from: from, to: i, centre: anchor));
    i = from - 1;
  }
  return out.reversed.toList();
}

/// The marker a tap on [chip] reports: the chip's own marker when it holds
/// one, else a marker at the LATEST day's place holding every photo id of the
/// chip's days, oldest first (so `.last` is the latest photo and the ids are
/// the viewer's "k of n" group).
WeightTrendMarker weightTrendLaneMarker(
    List<WeightTrendMarker> markers, WeightTrendLaneChip chip) {
  final anchor = markers[chip.to];
  if (chip.from == chip.to) return anchor;
  return WeightTrendMarker(
    x: anchor.x,
    y: anchor.y,
    dayIndex: anchor.dayIndex,
    photoIds: [
      for (var i = chip.from; i <= chip.to; i++) ...markers[i].photoIds,
    ],
  );
}

/// The dashed line under the lane for a marker drawn at plot pixel [markerPx]:
/// from the plot's top straight down to [kWeightTrendLaneDropGapPx] above the
/// dot; null when the dot is that near the top.
({Offset from, Offset to})? weightTrendLaneDropLine(Offset markerPx) {
  final end = markerPx.dy - kWeightTrendLaneDropGapPx;
  if (end <= 0) return null;
  return (from: Offset(markerPx.dx, 0), to: Offset(markerPx.dx, end));
}

/// What a screen reader says for a chip of [count] photos whose latest day is
/// [date] (`7 Dec 2026`).
String weightTrendLaneChipLabel(int count, String date) => count == 1
    ? 'Progress photo, $date'
    : '$count progress photos, latest $date';

/// The legend's photo entry: with a tap handler, and without.
const String kWeightTrendLegendPhotoTap = 'PHOTO · TAP TO VIEW';
const String kWeightTrendLegendPhoto = 'PHOTO';
