// Weight photo timeline, slice 2b-i PR b (docs/plans/weight-photo-markers.md,
// section 6): the photo viewer's small pure rules.
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart'
    show weightTrendDay;

import '../providers/photo_timeline_provider.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "7 Dec 2026" for a photo's day.
String photoTimelineDateLabel(DateTime day) =>
    '${day.day} ${_months[day.month - 1]} ${day.year}';

/// The weight the viewer shows beside a photo (founder D9): the weigh-in
/// logged on the photo's IST day (the last one of that day in [weighIns],
/// which are oldest first), else the weight saved with the photo, else null.
double? photoTimelineWeightFor(
    PhotoTimelineEntry photo, List<WeightEntryData> weighIns) {
  double? logged;
  for (final w in weighIns) {
    if (weightTrendDay(w.date) == photo.day) logged = w.weight;
  }
  return logged ?? photo.weightKg;
}

/// The "k of n" counter (founder D10): only while [selectedId] is one of the
/// tapped ring's photos ([group], oldest first) and the ring holds more than
/// one. k = 1 is the LATEST photo of the ring.
({int k, int n})? photoTimelineCounter(String selectedId, List<String> group) {
  if (group.length < 2) return null;
  final i = group.indexOf(selectedId);
  if (i < 0) return null;
  return (k: group.length - i, n: group.length);
}

/// The index of the photo to show: [selectedId] when it is still in [photos]
/// (oldest first), else the photo nearest in time to [lastTakenAt] (the photo
/// that was showing before it disappeared), else the latest. -1: no photos.
int photoTimelineIndexOf(
    List<PhotoTimelineEntry> photos, String selectedId, DateTime? lastTakenAt) {
  if (photos.isEmpty) return -1;
  final i = photos.indexWhere((p) => p.id == selectedId);
  if (i >= 0) return i;
  if (lastTakenAt == null) return photos.length - 1;
  var best = 0;
  var bestGap = photos.first.takenAt.difference(lastTakenAt).abs();
  for (var j = 1; j < photos.length; j++) {
    final gap = photos[j].takenAt.difference(lastTakenAt).abs();
    if (gap < bestGap) {
      best = j;
      bestGap = gap;
    }
  }
  return best;
}
