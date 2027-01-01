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

/// What the photo's 200 px and the rows around photo and graph take of a body,
/// the lines of the goal sentence not counted: the nav row, the date row, the
/// stats line, the cursor read-out and the paddings are 184 px.
const double _photoAndRows = 384;

/// The height of the viewer's graph box, its photo lane included, for a body
/// [bodyHeight] high (OI-659, founder: half and half): 40% of the body, but
/// never so much that the photo keeps under 200 px, and never under the 120 px
/// plot plus the lane. That floor comes first: at the normal text size the photo
/// is under 200 px on a body below 530 px plus [sentenceHeight]; with larger
/// text the other rows grow and take more of it, as they always did.
/// [sentenceHeight]: the goal sentence as it is laid out on this phone, 0 with
/// none.
double photoTimelineGraphHeight(double bodyHeight,
    {required double sentenceHeight}) {
  final byShare = bodyHeight * 0.40;
  final byPhoto = bodyHeight - _photoAndRows - sentenceHeight;
  final h = byShare < byPhoto ? byShare : byPhoto;
  return h.clamp(146.0, 340.0).floorToDouble();
}

/// Whether the graph and the lines above it are drawn on a body [bodyHeight]
/// high. A landscape phone keeps the plain viewer instead of squeezing the
/// photo: 520 px, which counts one line (13 px) of the goal sentence; every
/// further line, also of a larger text size, asks for as much more.
bool photoTimelineShowsGraph(double bodyHeight,
        {required double sentenceHeight}) =>
    bodyHeight >= 520 && bodyHeight >= 507 + sentenceHeight;

/// What a screen reader says for the photo's tap area: the photo alone, or
/// back to the photo with its details and graph.
const String kPhotoViewerShowFullScreen = 'Show photo full screen';
const String kPhotoViewerShowDetails = 'Show photo details';
