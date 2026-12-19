// Weight photo timeline, slice 3a (docs/plans/weight-photo-then-vs-now.md):
// the then-vs-now screen's pure rules.
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';

import '../providers/photo_timeline_provider.dart';

/// The two photos the screen compares; [then] is always the older.
typedef ThenVsNowPair = ({PhotoTimelineEntry then, PhotoTimelineEntry now});

/// The pair to show from [photos] (oldest first, as `photoTimelineProvider`
/// gives them); null with fewer than two photos.
///
/// - both ids still exist and differ: those two;
/// - one is gone (or was never chosen): the surviving pick is KEPT; a missing
///   THEN becomes the oldest photo that is not it, a missing NOW the newest
///   photo that is not it;
/// - both gone, or the same id twice: the oldest and the newest.
///
/// The answer is sorted AFTER it is resolved (by the list's own order, so two
/// photos of one day keep a stable order): [then] is never the newer one.
ThenVsNowPair? thenVsNowPair(
  List<PhotoTimelineEntry> photos, {
  String? thenId,
  String? nowId,
}) {
  if (photos.length < 2) return null;
  var t = thenId == null ? -1 : photos.indexWhere((p) => p.id == thenId);
  var n = nowId == null ? -1 : photos.indexWhere((p) => p.id == nowId);
  if (t >= 0 && t == n) {
    t = -1;
    n = -1;
  }
  if (t < 0 && n < 0) {
    t = 0;
    n = photos.length - 1;
  } else if (t < 0) {
    t = n == 0 ? 1 : 0;
  } else if (n < 0) {
    n = t == photos.length - 1 ? photos.length - 2 : photos.length - 1;
  }
  return t < n
      ? (then: photos[t], now: photos[n])
      : (then: photos[n], now: photos[t]);
}

/// The pair after the user chose photo [id] for one slot ([forThen]: the THEN
/// label, else the NOW label). It starts from the RESOLVED pair of the stored
/// ids, never from a stored id that may be stale: the other slot's photo is
/// the one on screen. Choosing the other slot's own photo changes nothing.
ThenVsNowPair? thenVsNowPick(
  List<PhotoTimelineEntry> photos, {
  String? thenId,
  String? nowId,
  required bool forThen,
  required String id,
}) {
  final shown = thenVsNowPair(photos, thenId: thenId, nowId: nowId);
  if (shown == null) return null;
  final other = forThen ? shown.now.id : shown.then.id;
  if (id == other) return shown;
  return forThen
      ? thenVsNowPair(photos, thenId: id, nowId: other)
      : thenVsNowPair(photos, thenId: other, nowId: id);
}

/// The divider's position (0..1 of the frame's width) for a touch at [dx].
double thenVsNowSplit(double dx, double width) {
  if (!(width > 0) || !dx.isFinite) return 0.5;
  return (dx / width).clamp(0.0, 1.0);
}

/// How far the round handle keeps from the frame's edges (the divider LINE
/// still reaches them): an edge is where Android's back gesture starts.
const double thenVsNowHandleInset = 30;

/// The x of the handle's centre for a divider at [split] of [width].
double thenVsNowHandleX(double split, double width) {
  if (!(width >= 2 * thenVsNowHandleInset)) return width.isFinite ? width / 2 : 0;
  return (split * width)
      .clamp(thenVsNowHandleInset, width - thenVsNowHandleInset);
}

/// Whole days from [then]'s day to [now]'s day (their IST calendar days,
/// never the elapsed time between the two instants); never negative.
int thenVsNowDays(PhotoTimelineEntry then, PhotoTimelineEntry now) {
  final d = now.day.difference(then.day).inDays;
  return d < 0 ? 0 : d;
}

/// "−3.2 kg in 54 days", "−3.2 kg, same day", or with a weight missing
/// "54 days apart" / "Same day". The change is the app's one rule
/// ([roundChange] through [weightChangeText]) on the raw weights.
String thenVsNowDifference({
  required double? thenKg,
  required double? nowKg,
  required int days,
}) {
  if (thenKg == null || nowKg == null) {
    return days == 0
        ? ProgressPhotoCopy.thenVsNowSameDay
        : ProgressPhotoCopy.thenVsNowDaysApart(days);
  }
  final change = weightChangeText(nowKg - thenKg);
  return days == 0
      ? ProgressPhotoCopy.thenVsNowChangeSameDay(change)
      : ProgressPhotoCopy.thenVsNowChangeInDays(change, days);
}
