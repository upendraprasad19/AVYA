import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/weight_callout_copy.dart' show kGoalReachedSentence;
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

/// One weight sample: an IST date string (`YYYY-MM-DD`) + weight in kg.
class WeightTrendPoint {
  final String date;
  final double weight;
  const WeightTrendPoint({required this.date, required this.weight});
}

/// Sorts [entries] by parsed date ascending (dropping unparseable dates),
/// windows to [window] anchored at the LATEST sample, then CARRIES FORWARD the
/// last point strictly before the window so a post-gap weigh-in always connects
/// to prior history with a line — never a misleading lone dot. [window] null →
/// all points (sorted). This is the lone-dot fix (e1c6a9); kept top-level + pure
/// so it is unit-testable. Generic over any dated value: the PR trend sheet
/// (`features/home/widgets/pr_trend_sheet.dart`) windows its series with it too.
List<WeightTrendPoint> weightTrendWindow(
    List<WeightTrendPoint> entries, Duration? window) {
  final parts = weightTrendWindowParts(entries, window);
  final carried = parts.carried;
  return [if (carried != null) carried, ...parts.inWindow];
}

/// [weightTrendWindow] in its two parts: the points INSIDE the window, and the
/// one point carried in from before it (null for `All`, and when nothing is
/// earlier). The graph draws both; a reader that describes "the range" (the
/// Reports projection sentence, founder decision W9 of 2026-12-07) takes
/// `inWindow` only. One function, so the joined-in point and the range are
/// one decision (a second cutoff rule on UTC days could differ from this
/// local-midnight one by a boundary day on a device in a DST zone).
({WeightTrendPoint? carried, List<WeightTrendPoint> inWindow})
    weightTrendWindowParts(List<WeightTrendPoint> entries, Duration? window) {
  DateTime? dayOf(WeightTrendPoint p) {
    final parsed = DateTime.tryParse(p.date);
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }

  // STABLE sort: a same-day pair keeps its input order (the caller's "later
  // row" stays later). Dart's `List.sort` is not stable above ~32 elements, so
  // the input index is the tiebreak.
  final indexed = <({WeightTrendPoint p, DateTime d, int i})>[];
  for (final e in entries) {
    final d = dayOf(e);
    if (d != null) indexed.add((p: e, d: d, i: indexed.length));
  }
  indexed.sort((a, b) {
    final c = a.d.compareTo(b.d);
    return c != 0 ? c : a.i.compareTo(b.i);
  });
  final all = [for (final e in indexed) e.p];
  if (window == null || all.isEmpty) return (carried: null, inWindow: all);

  // Anchor the cutoff to the latest sample (not "now") so a user who hasn't
  // logged recently still sees their most recent stretch.
  final cutoff = dayOf(all.last)!.subtract(window);
  final inWindow = all.where((p) => !dayOf(p)!.isBefore(cutoff)).toList();
  // Carry-forward: prepend the last point strictly before the cutoff if one
  // exists, so a lone recent weigh-in still draws a connecting line.
  final beforeIdx = all.lastIndexWhere((p) => dayOf(p)!.isBefore(cutoff));
  return (
    carried: beforeIdx >= 0 ? all[beforeIdx] : null,
    inWindow: inWindow,
  );
}

/// The calendar day of an IST date key as a UTC day (null when unparseable).
/// Same acceptance as [weightTrendWindow]'s parser, so a point that survives
/// the window is never dropped here. UTC so that `difference().inDays` is
/// exact on a device in a DST zone (the `istWeekMondayOf` trap, OI-390): the
/// function never reads the device zone.
DateTime? weightTrendDay(String date) {
  final p = DateTime.tryParse(date);
  return p == null ? null : DateTime.utc(p.year, p.month, p.day);
}

/// One drawn point: a day's real weigh-in. Every range draws every weigh-in
/// day (founder decision W2, 2026-12-07, OI-645); there is no averaged point.
class WeightTrendDayPoint {
  /// The weigh-in's calendar day (UTC day).
  final DateTime day;

  /// The weight logged that day (the later row of a same-day pair).
  final double weight;

  const WeightTrendDayPoint({required this.day, required this.weight});
}

/// One point per day of [sorted] (the output of [weightTrendWindow]): a
/// same-day pair keeps the LATER row, the one the header shows as latest.
/// `day` is strictly increasing. Points whose date does not parse are skipped.
List<WeightTrendDayPoint> weightTrendDays(List<WeightTrendPoint> sorted) {
  final out = <WeightTrendDayPoint>[];
  for (final p in sorted) {
    final day = weightTrendDay(p.date);
    if (day == null) continue;
    final point = WeightTrendDayPoint(day: day, weight: p.weight);
    if (out.isNotEmpty && out.last.day == day) {
      out[out.length - 1] = point;
    } else {
      out.add(point);
    }
  }
  return out;
}

const _kWeightTrendMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// A calendar day as the graph words it: `12 Aug 2026`.
String weightTrendDateLabel(DateTime day) =>
    '${day.day} ${_kWeightTrendMonths[day.month - 1]} ${day.year}';

/// The two-line tooltip of a drawn point: its real weight and its date.
String weightTrendTooltipText(WeightTrendDayPoint p) =>
    '${p.weight.toStringAsFixed(1)} kg\n${weightTrendDateLabel(p.day)}';

/// The pixels the chart reserves for its left and bottom axis titles. The plot
/// area is the chart's size minus these, and the photo-ring tap rule uses the
/// SAME constants, so the two cannot drift apart.
const double kWeightTrendLeftReserved = 34;
const double kWeightTrendBottomReserved = 20;

/// The weight-trend card: range chips, a legend, the shared graph
/// ([WeightTrendGraph]: every real weigh-in of the range, a gold dot per
/// weigh-in and a green one where the day has a progress photo, a left axis
/// fitted to the weigh-ins, a dashed goal line when the goal lies on it (else
/// the legend row's goal note, [weightTrendGoalNote]), a
/// **date-proportional** x-axis so the gap between weigh-ins renders at its
/// true width).
///
/// Obs 4 (2026-06-02): the old Home sparkline drew a single dot when only one
/// point fell in the range (the founder logged after a 7+ day gap → lone dot,
/// reading as a stray entry). This chart **carries the last logged point
/// BEFORE the selected window into the series**, so a recent weigh-in after a
/// gap always connects to prior history with a line — never an isolated dot.
/// A genuine single-ever weigh-in still shows one point (nothing to connect to).
///
/// Self-contained card chrome (label + latest + chips + chart + optional goal
/// footer + optional "View full history →"). Home and Reports both mount it
/// (through `HomeWeightTrendCard`); Reports adds its own footer.
class WeightTrendChart extends StatefulWidget {
  /// Any order — the widget sorts by date ascending.
  final List<WeightTrendPoint> entries;

  /// Goal weight in kg; `<= 0` hides the goal line + footer.
  final double targetWeight;

  /// The profile's goal key (`lose_fat`, `build_muscle`, ...). Decides which
  /// side of the target counts as reached ([targetReached]); the default has
  /// no direction.
  final String goal;

  /// Chart-area height (px). Home uses a compact value.
  final double chartHeight;

  /// Optional tap on the "View full history →" footer (Home → Reports).
  final VoidCallback? onViewFullHistory;

  /// Opens the weight sheet from the empty chart's hint.
  final VoidCallback? onLogWeight;

  /// The user's progress photos: a drawn day that holds one gets a green dot
  /// (`weightTrendMarkers`). Empty (the default) draws gold dots only.
  final List<WeightTrendPhoto> photos;

  /// A quick tap near a green dot (`weightTrendMarkerHit`). Null: the dots
  /// draw, a tap opens nothing.
  final void Function(WeightTrendMarker marker)? onPhotoMarkerTap;

  /// A footer of the host's own under the graph, built from the weigh-in days
  /// INSIDE the chosen range (one per day, never the point joined in from
  /// before it; one or more). When given, the built-in "reached your goal
  /// weight" row is not drawn: the host's footer says it in its own words.
  /// Null (Home): the built-in row.
  final Widget Function(List<WeightTrendDayPoint> inRange)? footerBuilder;

  /// Whether the "reached your goal weight" footer row is drawn, decided by
  /// the caller (AS1b3, OI-711: the ONE goal forecast, so the row cannot
  /// contradict the forecast sentence). Null, the default: this chart's own
  /// rule decides (`targetReached` on the latest weigh-in). A [footerBuilder]
  /// still replaces the row either way.
  final bool? reachedOverride;

  const WeightTrendChart({
    super.key,
    required this.entries,
    this.targetWeight = 0,
    this.goal = '',
    this.chartHeight = 150,
    this.onViewFullHistory,
    this.onLogWeight,
    this.photos = const [],
    this.onPhotoMarkerTap,
    this.footerBuilder,
    this.reachedOverride,
  });

  @override
  State<WeightTrendChart> createState() => _WeightTrendChartState();
}

class _WeightTrendChartState extends State<WeightTrendChart> {
  String _range = '3M';
  static const _ranges = ['All', '1Y', '6M', '3M', '1M', '1W'];

  Duration? _rangeWindow() {
    switch (_range) {
      case '1W':
        return const Duration(days: 7);
      case '1M':
        return const Duration(days: 30);
      case '3M':
        return const Duration(days: 90);
      case '6M':
        return const Duration(days: 180);
      case '1Y':
        return const Duration(days: 365);
      default:
        return null; // 'All'
    }
  }

  // Sorting + windowing + carry-forward live in the top-level pure function
  // `weightTrendWindow` (above the class) so they're unit-testable — that is the
  // lone-dot fix (e1c6a9). build() converts its WeightTrendPoint output to the
  // (date, weight) tuples the chart math uses.

  @override
  Widget build(BuildContext context) {
    final allPts = weightTrendWindow(widget.entries, null); // all, sorted

    if (allPts.isEmpty) {
      return _card(
        child: InkWell(
          onTap: widget.onLogWeight,
          child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.monitor_weight_outlined,
                size: 16, color: AppColors.textDim),
            const SizedBox(width: 8),
            Flexible(
              child: Text('Log your weight to see trends here',
                  textAlign: TextAlign.center,
                  style:
                      AppTypography.bodySm.copyWith(color: AppColors.textDim)),
            ),
          ],
          ),
        ),
      );
    }

    // Every range draws every weigh-in day of its window (W2).
    final parts = weightTrendWindowParts(widget.entries, _rangeWindow());
    final carried = parts.carried;
    final days =
        weightTrendDays([if (carried != null) carried, ...parts.inWindow]);
    final footerBuilder = widget.footerBuilder;
    // Photo days (green dots). Empty for a user with no photos.
    final markers = weightTrendMarkers(days, widget.photos);
    final showGold =
        days.length >= 2 && weightTrendGoldDotRadius(days.length) > 0;
    final showGreen = days.length >= 2 && markers.isNotEmpty;
    // The lane row is reserved whenever the user has ANY photo, whatever the
    // chosen range holds, so switching chips never changes the card's height.
    final lane = widget.photos.isNotEmpty;
    final latest = allPts.last.weight;
    final target = widget.targetWeight;
    // The app's one rule of "reached" (OI-638).
    final reachedGoal = widget.reachedOverride ??
        targetReached(goal: widget.goal, latest: latest, target: target);
    // Where the goal lies against the graph's own axis: the SAME rule on the
    // same values the graph is handed, so the note and the line agree. Only
    // when a graph is drawn (two days or more).
    final dataRange = days.length >= 2
        ? weightTrendDataRange(
            [for (final d in days) d.weight], [for (final m in markers) m.y])
        : null;
    final goalPlacement = dataRange == null
        ? WeightTrendGoalPlacement.none
        : weightTrendGoalPlacement(
            target, weightTrendYAxis(dataRange.lo, dataRange.hi));
    final noteBelow = goalPlacement == WeightTrendGoalPlacement.below;
    final showNote = noteBelow || goalPlacement == WeightTrendGoalPlacement.above;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: label + latest value.
          Row(
            children: [
              const Icon(Icons.monitor_weight_outlined,
                  size: 12, color: AppColors.textDim),
              const SizedBox(width: 6),
              // Takes the spare width and shortens first: at a large system
              // font the row overflowed (65 px at 1.5x on a 360 px screen).
              Expanded(
                child: Text('WEIGHT TREND',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.mono
                        .copyWith(color: AppColors.textMute, letterSpacing: 2)),
              ),
              Text(latest.toStringAsFixed(1),
                  style: AppTypography.h3.copyWith(color: AppColors.textPrimary)),
              const SizedBox(width: 3),
              Text('KG',
                  style: AppTypography.monoXs
                      .copyWith(color: AppColors.textMute, letterSpacing: 2)),
            ],
          ),
          const SizedBox(height: 10),

          // Range chips.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _ranges.map((r) {
                final active = r == _range;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onTap: () => setState(() => _range = r),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: active ? AppColors.accent : AppColors.input,
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(
                            color: active ? AppColors.accent : AppColors.line2),
                      ),
                      child: Text(r,
                          style: AppTypography.monoXs.copyWith(
                            fontWeight: FontWeight.w700,
                            color: active ? AppColors.bgDeep : AppColors.textMute,
                          )),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          // The legend line is always reserved, so switching chips never
          // changes the card's height.
          // One row scaled down as a whole when it does not fit (a large
          // system font, a narrow card): it never overflows and stays 18 px.
          // No flex child may sit inside the FittedBox.
          SizedBox(
            height: 18,
            child: !(showGold || showGreen || showNote)
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showGold || showGreen)
                            Row(
                              key: const Key('weight_trend_legend'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showGold)
                                  _legendEntry(AppColors.accent, 'WEIGH-IN'),
                                if (showGold && showGreen)
                                  const SizedBox(width: 12),
                                // With the note the short form keeps the
                                // row inside a 320 px screen.
                                if (showGreen)
                                  _photoLegendEntry(short: showNote),
                              ],
                            ),
                          if ((showGold || showGreen) && showNote)
                            const SizedBox(width: 16),
                          if (showNote)
                            Semantics(
                              label: weightTrendGoalNoteSpoken(target,
                                  below: noteBelow),
                              excludeSemantics: true,
                              child: Text(
                                  weightTrendGoalNote(target, below: noteBelow),
                                  key: const Key('weight_trend_goal_note'),
                                  maxLines: 1,
                                  style: AppTypography.monoXs.copyWith(
                                      color: AppColors.ok, letterSpacing: 1.5)),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),

          SizedBox(
              height: widget.chartHeight + (lane ? kWeightTrendLaneHeight : 0),
              child: _buildChart(days, markers, target, lane)),

          if (footerBuilder != null)
            footerBuilder(weightTrendDays(parts.inWindow))
          else if (reachedGoal) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.check_circle, size: 14, color: AppColors.ok),
                const SizedBox(width: 6),
                // Flexible: at a large system font the line overflowed the
                // card (found 2026-12-14 by the fitted-axis tests).
                Flexible(
                  child: Text(kGoalReachedSentence,
                      textAlign: TextAlign.center,
                      style:
                          AppTypography.bodySm.copyWith(color: AppColors.ok)),
                ),
              ],
            ),
          ],

          if (widget.onViewFullHistory != null) ...[
            const SizedBox(height: 8),
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onViewFullHistory,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                  child: Text('View full history →',
                      style: AppTypography.monoXs.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w700,
                      )),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.cardM),
          border: Border.all(color: AppColors.line2),
        ),
        child: child,
      );

  Widget _legendEntry(Color color, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(label,
              style: AppTypography.monoXs
                  .copyWith(color: AppColors.textMute, letterSpacing: 1.5)),
        ],
      );

  /// The legend's photo entry: the lane's chip, small, and what a tap does
  /// ([short]: `PHOTO` alone, beside the goal note).
  Widget _photoLegendEntry({required bool short}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 9,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.cardHi,
              borderRadius: BorderRadius.circular(2),
              border: Border.all(color: AppColors.ok),
            ),
            child:
                const Icon(Icons.photo_camera, size: 6, color: AppColors.ok),
          ),
          const SizedBox(width: 5),
          // Not Flexible: it sits inside the legend row's FittedBox, which
          // scales the whole row instead of cutting this text.
          Text(
              widget.onPhotoMarkerTap != null && !short
                  ? kWeightTrendLegendPhotoTap
                  : kWeightTrendLegendPhoto,
              maxLines: 1,
              style: AppTypography.monoXs
                  .copyWith(color: AppColors.textMute, letterSpacing: 1.5)),
        ],
      );

  Widget _buildChart(List<WeightTrendDayPoint> shown,
      List<WeightTrendMarker> markers, double target, bool lane) {
    if (shown.length < 2) {
      // Genuine single weigh-in (no prior history to connect to). Show the one
      // point clearly rather than a misleading empty/flat line.
      final only = shown.isEmpty ? null : shown.first;
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (only != null)
              Text('${only.weight.toStringAsFixed(1)} kg',
                  style: AppTypography.h3.copyWith(color: AppColors.accent)),
            const SizedBox(height: 4),
            Text('Log again to see your trend line',
                style:
                    AppTypography.monoXs.copyWith(color: AppColors.textMute)),
          ],
        ),
      );
    }
    return WeightTrendGraph(
      days: shown,
      markers: markers,
      target: target,
      lane: lane,
      onPhotoMarkerTap: widget.onPhotoMarkerTap,
    );
  }
}
