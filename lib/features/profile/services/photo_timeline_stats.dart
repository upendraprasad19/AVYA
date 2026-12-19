// Weight photo timeline, slice 2b-ii PR C (docs/plans/weight-photo-viewer-graph.md,
// sections 5 and 10): the stats line under a photo in the viewer. Pure.
//
// Every number comes from REAL weigh-ins through the app's one weight-change
// rule (`weightChangeOver`, lib/core/utils/weight_change.dart), never from the
// graph's drawn (possibly averaged) points, so it agrees with what the coach
// says for the same span and does not move when the graph re-buckets.
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart'
    show weightTrendDay;

import 'photo_timeline_view.dart';

/// The day key (`2026-12-07`) of a UTC calendar day, as weigh-ins are keyed.
/// [day] is already a calendar day (`weightTrendDay`): UTC midnight of that
/// day is the same date in IST (05:30), so the shared IST formatter gives its
/// key; no clock is read.
String photoTimelineDayKey(DateTime day) =>
    istDateStr(DateTime.utc(day.year, day.month, day.day));

/// The viewer's weigh-ins: the shared list, one per day (the last row of a
/// day), sorted. What [photoTimelineStatsLine] and [photoTimelineWeighInAt]
/// take.
List<(String, double)> photoTimelineWeighIns(List<WeightEntryData> history) =>
    weighIns([for (final e in history) (e.date, e.weight)]);

/// The last weigh-in on or before [day], or null.
({String dayKey, double weight})? photoTimelineWeighInAt(
    List<(String, double)> ins, DateTime day) {
  final key = photoTimelineDayKey(day);
  ({String dayKey, double weight})? out;
  for (final e in ins) {
    if (e.$1.compareTo(key) <= 0) out = (dayKey: e.$1, weight: e.$2);
  }
  return out;
}

/// The stats line for [day] (founder D9 / D11), or null when fewer than two
/// weigh-ins lie on or before it (so: nothing on the first weigh-in's day).
///
/// - A Cut or Build goal whose [target] is on the goal's side of the FIRST
///   weigh-in, with progress above zero: "3.2 of 8.0 kg done" (capped at the
///   total).
/// - Otherwise the change since the first weigh-in: "−1.4 kg since 12 Oct 2026".
String? photoTimelineStatsLine({
  required String goal,
  required double target,
  required List<(String, double)> ins,
  required DateTime day,
}) {
  if (ins.isEmpty) return null;
  final c = weightChangeOver(ins, ins.first.$1, photoTimelineDayKey(day),
      keyLength: 10);
  if (c == null) return null;
  final span = _goalSpan(goal: goal, target: target, ins: ins);
  if (span != null) {
    final done = _doneOf(span, c.change);
    if (done > 0) {
      return ProgressPhotoCopy.viewerDoneOfTotal(done, span.total);
    }
  }
  final startDay = weightTrendDay(c.fromKey);
  return ProgressPhotoCopy.viewerChangeSince(
    weightChangeText(c.change),
    startDay == null ? c.fromKey : photoTimelineDateLabel(startDay),
  );
}

/// The goal as a distance from the FIRST weigh-in: a Cut or Build goal whose
/// [target] is on the goal's side of that weigh-in and at least 0.1 kg from
/// it; else null. The one gate of "X of Y kg done" and of the graph's goal
/// drawing, so the two cannot drift.
({double total, bool lose})? _goalSpan({
  required String goal,
  required double target,
  required List<(String, double)> ins,
}) {
  if (ins.isEmpty) return null;
  final lose = goal == 'lose_fat';
  final gain = goal == 'build_muscle';
  if (!lose && !gain) return null;
  final start = ins.first.$2;
  if (!goalTargetAgree(goal: goal, current: start, target: target)) return null;
  final total = roundChange((start - target).abs());
  if (total < 0.1) return null;
  return (total: total, lose: lose);
}

/// How much of [span] a weight [change] since the first weigh-in covers, in
/// the goal's direction, never above the total.
double _doneOf(({double total, bool lose}) span, double change) {
  final done = roundChange(span.lose ? -change : change);
  return done > span.total ? span.total : done;
}

/// What the viewer's graph draws about the goal (OI-659), or null when the
/// goal has no agreed distance ([_goalSpan]): which way the goal lies, and
/// the kg still to go at the LATEST weigh-in (the bracket hangs from the
/// line's end, so it can only describe the latest).
///
/// [toGoKg] is the total minus the done part, the same numbers the stats line
/// prints on the latest weigh-in's day, so there they add up. It is null when
/// the app's one rule says the target is reached ([targetReached], OI-638) or
/// nothing is left. A regain past the start counts as nothing done.
({bool lose, double? toGoKg})? photoTimelineProgress({
  required String goal,
  required double target,
  required List<(String, double)> ins,
}) {
  final span = _goalSpan(goal: goal, target: target, ins: ins);
  if (span == null) return null;
  final latest = ins.last;
  if (targetReached(goal: goal, latest: latest.$2, target: target)) {
    return (lose: span.lose, toGoKg: null);
  }
  final c = weightChangeOver(ins, ins.first.$1, latest.$1, keyLength: 10);
  var done = c == null ? 0.0 : _doneOf(span, c.change);
  if (done < 0) done = 0;
  final toGo = roundChange(span.total - done);
  return (lose: span.lose, toGoKg: toGo > 0 ? toGo : null);
}
