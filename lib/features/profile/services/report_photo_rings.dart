// Weight photo timeline, slice 3c (docs/plans/weight-photo-report-rings.md):
// the gold photo rings on the Reports weight chart. Pure.
import 'package:fl_chart/fl_chart.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/utils/day_key.dart';

import '../providers/photo_timeline_provider.dart';
import 'photo_timeline_stats.dart';

/// Under the chart, only when at least one ring is drawn.
const String kReportPhotoRingCaption = 'Gold ring: a day with a progress photo';

/// Above this many points the chart hides its ordinary dots.
const int kReportWeightDotsMax = 30;

/// The indexes of [dates] (the chart's entries in drawn order; each a stored
/// weigh-in `date`) that get a photo ring: for every day that has at least
/// one photo, the LAST entry of that day (this chart draws every stored row,
/// so one day can be two points). A date that is null, shorter than ten
/// characters, or whose first ten characters are not a real day matches
/// nothing. A photo on a day with no weigh-in has no point here.
Set<int> reportPhotoRingIndexes(
    List<String?> dates, List<PhotoTimelineEntry> photos) {
  if (photos.isEmpty) return const <int>{};
  final photoDays = {for (final p in photos) photoTimelineDayKey(p.day)};
  final lastOfDay = <String, int>{};
  for (var i = 0; i < dates.length; i++) {
    final date = dates[i];
    if (date == null || date.length < 10) continue;
    final k = date.substring(0, 10);
    if (parseDayKey(k) == null) continue;
    if (photoDays.contains(k)) lastOfDay[k] = i;
  }
  return lastOfDay.values.toSet();
}

/// The chart's dots for [count] points: every point up to
/// [kReportWeightDotsMax], and above it only the points in [rings]. A ring
/// point is drawn as the Home graph's photo ring (hollow, gold), every other
/// as the chart's small gold dot.
FlDotData reportWeightDotData(int count, Set<int> rings) {
  final all = count <= kReportWeightDotsMax;
  return FlDotData(
    show: all || rings.isNotEmpty,
    checkToShowDot: (spot, bar) => all || rings.contains(spot.x.toInt()),
    getDotPainter: (spot, percent, bar, index) => rings.contains(index)
        ? FlDotCirclePainter(
            radius: 6,
            color: AppColors.bg,
            strokeWidth: 2.5,
            strokeColor: AppColors.accent,
          )
        : FlDotCirclePainter(
            radius: 3,
            color: AppColors.accent,
            strokeWidth: 1,
            strokeColor: AppColors.bg,
          ),
  );
}
