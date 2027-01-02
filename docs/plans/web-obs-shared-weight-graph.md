# Unit A: one shared weight graph (OI-645), plan v2

Board: `docs/plans/web-observations-2026-12-07.md` (observations 3 and 5 to 10; founder
decisions W1, W2, W3). Tier: **M**. Execution: inline. Display only: no stored value, no Hive
key, no sync, no server change.

**Split after review round 1 (not converged, 3 P1): two pull requests.**

- **PR A1 (this plan's sections 3 to 6):** the pure rules without averaging, the shared graph
  widget, the Home card and the photo viewer on it. Worktree `web-obs-weight-graph`.
  Observations 3, 6, 8, 10 are fixed for Home and the viewer; Reports keeps its own chart
  untouched until A2.
- **PR A2 (section 7, built after A1 lands):** Reports onto the shared card. Two readings
  there are product questions and are asked of the founder (section 7.2); A2's own plan
  rounds run when the answers are in. A1 does not depend on them.

## 1. What exists today (verified in code and by review 1)

| Surface | File | Points | Photo days | Touch |
|---|---|---|---|---|
| Home card | `lib/shared/widgets/weight_trend_chart.dart` (`WeightTrendChart`, fed by `lib/features/home/widgets/home_weight_trend_card.dart`) | `weightTrendPlot`: every weigh-in day on 1W / 1M, one AVERAGE per IST week on 3M / 6M, per month on 1Y, by span on All (D7) | a second zero-width bar of hollow gold rings (`weightTrendMarkers`) | library tooltip (`avg 78.0 kg` on averaged ranges); a tap-up near a ring opens the viewer (`weightTrendMarkerHit`) |
| Photo viewer | `lib/features/profile/widgets/photo_timeline_graph_view.dart` over `services/photo_timeline_graph.dart` | the Home `All` range | gold rings | own cursor: a `VerticalLine` plus a one-spot bar; `handleBuiltInTouches: false` |
| Reports card | `reports_screen.dart` `_buildLineChart` in `widgets/report_weight_chart_rings.dart` | every stored row, index-spaced | ring painter (`services/report_photo_rings.dart`) | library tooltip and default touched indicator (4 px line, dot radius 7.2, or 10 when dots are hidden) |

Left labels: fl_chart 1.2.0 `SideTitles.minIncluded` / `maxIncluded` default true, and
`iterateThroughAxis` (`axis_chart_helper.dart:23-60`) yields `min` when the first tick is not
`== min` and `max` when the last is not `== max`. Home and the viewer set min / max to "data
minus 1 / plus 1", so an end label lands a few pixels from a tick label (81 / 80, 70 / 68).

## 2. Decisions and readings

Founder: W2 every range draws every real weigh-in day, no averaged point; W1 / W3 a gold dot
(`AppColors.accent`) for a weigh-in, a green dot (`AppColors.ok`) for a weigh-in whose day has
a progress photo, no rings; Home tap on a green dot opens the photo; one graph.

Readings in PR A1 (each is today's behaviour kept, or forced by W2; listed for the device check):

- A photo on a day with NO weigh-in keeps its point on Home and in the viewer (D12, as today):
  now a green dot at the weight saved with the photo, else on the line.
- Above 120 drawn days the gold dots are not drawn (the line is); green dots always are. Today
  dots stop at 30 points.
- The line is drawn straight between weigh-ins on Home (it was slightly curved; the viewer's is
  already straight): a curve through real points shows weights nobody logged.
- A quick tap within 22 px of a green dot opens the photo; the tooltip of a nearby day is read
  by pressing and holding or sliding (section 3.3).
- The viewer's graph has no goal line (as today).

## 3. Design of PR A1

### 3.1 Pure rules

`lib/shared/widgets/weight_trend_chart.dart`. Removed: `WeightTrendGranularity`,
`kWeightTrendMinAveragedBuckets`, `weightTrendGranularityFor`, `weightTrendBuckets`,
`weightTrendPlot`, `weightTrendCaption`, `WeightTrendBucket`, the averaged branches of
`weightTrendTooltipText`. Kept unchanged: `WeightTrendPoint`, `weightTrendWindow` (the PR
trend sheet uses it), `weightTrendDay`, the two reserved-size constants (34 and 20, so every
test that hard-codes them still measures the same plot). New:

- `class WeightTrendDayPoint { final DateTime day; final double weight; }` and
  `List<WeightTrendDayPoint> weightTrendDays(List<WeightTrendPoint> sorted)`: one point per
  day, a same-day pair keeps the LATER row, unparseable dates skipped, strictly increasing
  (the old daily branch of `weightTrendBuckets`).
- `String weightTrendTooltipText(WeightTrendDayPoint p)`: `78.4 kg` newline `12 Aug 2026`.

`lib/shared/widgets/weight_trend_photo_markers.dart`: `weightTrendPeriodOf` removed;
`weightTrendMarkers(days, photos)` is the same rule with the period fixed to the day (a photo
on a drawn day joins that day's marker, `dayIndex` set; photos of a day with no drawn point
form one free marker at that day: the saved weight of the latest photo that has one, else on
the line, the last weight after the last point; before the first drawn point: dropped).
`WeightTrendMarker.bucketIndex` is renamed `dayIndex`. `weightTrendPlotPixel` unchanged.

**The tap rule changes (review 1, P1).** Today `weightTrendMarkerHit` gives the tap to a plain
point that is strictly nearer than the nearest ring. With one point per day a 3M range is
about 2.8 px per day, so a neighbour day is almost always nearer and the photo would never
open. New rule, same name, one parameter less:
`int? weightTrendMarkerHit(Offset tap, List<Offset> markerPx)`: the nearest marker within
`kWeightTrendMarkerHitRadiusPx` (22), a tie the LATER (higher index); else null. Plain points
no longer compete. The tooltip of any day is still reachable: only a tap-UP opens a photo, and
a press-and-hold or a slide shows tooltips as before.

New file `lib/shared/widgets/weight_trend_axis.dart`:

- `({double min, double max, double step}) weightTrendYAxis(double lo, double hi, {int maxIntervals = 5})`:
  1. Headroom: `pad = max(0.3, (hi - lo) * 0.08)`; `lo -= pad; hi += pad` (the extreme point,
     the goal line and their labels never sit on the plot edge).
  2. The smallest step of `[0.5, 1, 2, 5, 10, 20, 50]` for which
     `ceil(hi / step - 1e-9) - floor(lo / step + 1e-9) <= maxIntervals`; if none fits, 50.
  3. `min = floor(lo / step + 1e-9) * step`, `max = ceil(hi / step - 1e-9) * step`; when the
     result has fewer than 2 intervals, `max = min + 2 * step` (a flat series is never a
     half-kilogram-high plot).
  Both ends are multiples of the step, so the library's end labels ARE tick labels
  (review 1 confirmed `getBestInitialIntervalValue` returns `min` and the last tick equals
  `max` exactly for these steps). `lo` / `hi` = the extremes of the drawn weights, the marker
  heights and, when shown, the target. The viewer asks for `maxIntervals: 3`.
- `String weightTrendYLabel(double v, double step)`: no decimal for a step of 1 or more, one
  decimal under it.
- Bottom labels by WIDTH, not by a fixed count (review 1, P2: five labels of `Aug 2026` do not
  fit a 250 px plot):
  - `String weightTrendXLabel(DateTime d, int spanDays)`: `12 Aug` up to 180 days, `Aug 2026`
    above.
  - `int weightTrendXIntervals(double plotWidth, int labelChars, {double charWidth = 5.4, double gap = 10})`:
    `labels = floor((plotWidth + gap) / (labelChars * charWidth + gap))` clamped to 2..5,
    returns `labels - 1`. `charWidth` 5.4 = 9 px JetBrains Mono at its 0.6 em advance with
    letter spacing 0 (the font's fixed advance; NOT measured on a device: named in the device
    check).
  - `double weightTrendXInterval(double maxX, int intervals)`: `maxX / intervals`, but `1`
    when `maxX <= intervals` (never two labels on one day).
- `double weightTrendGoldDotRadius(int drawnDays)`: 3 up to 60, 2 up to 120, 0 above.
  `const double kWeightTrendPhotoDotRadius = 4.5`.

### 3.2 The shared widget `WeightTrendGraph` (`lib/shared/widgets/weight_trend_graph.dart`)

(Named `Graph`, not `Plot`: the removed function was `weightTrendPlot`.) A `StatelessWidget`
that draws the plot area only, inside a `LayoutBuilder` (it needs the width for the labels and
the tap rule):

```dart
WeightTrendGraph({
  Key? chartKey,                                // put on the LineChart itself
  required List<WeightTrendDayPoint> days,      // at least 2
  required List<WeightTrendMarker> markers,
  double target = 0,                            // <= 0: no goal line
  int maxYIntervals = 5,
  void Function(WeightTrendMarker)? onPhotoMarkerTap,   // Home
  WeightTrendCursor? cursor,                    // viewer mode when non-null
})
class WeightTrendCursor {
  final double? x, y;                           // drawn cursor; null = none
  final void Function(double dataX) onMove;
  final VoidCallback onRelease;
}
```

Bars, always in this order: bar 0 the line; then, only when a free marker exists, the
free-marker bar; then, only in cursor mode with a cursor, the one-spot cursor bar.

- Bar 0: gold, straight (`isCurved: false`), width 2.5, the faint area fill. Its dot painter
  (which receives the index) draws green at `kWeightTrendPhotoDotRadius` when a marker has that
  `dayIndex`, else gold at `weightTrendGoldDotRadius(days.length)`. `checkToShowDot` has no
  index (`bool Function(FlSpot, LineChartBarData)`), so it tests the spot's x against the set
  of marked x values: all dots while the gold radius is above 0, only marked ones otherwise.
- Free-marker bar: `barWidth: 0`, transparent, green dots at the same radius.
- Axes: `weightTrendYAxis` gives min / max / interval and the horizontal grid; left labels
  10 px mono `textDim` with `letterSpacing: 0`; bottom labels 9 px mono `textDim`,
  `letterSpacing: 0`, each through `SideTitleWidget(meta: meta, fitInside:
  SideTitleFitInsideData.fromTitleMeta(meta), child: ...)` so the first and last stay inside;
  interval from `weightTrendXIntervals` and `weightTrendXInterval`. Axis lines without
  `FlBorderData` (a border would add to the plot padding and break "plot = size minus
  reserved"): a `HorizontalLine` at `min` and a `VerticalLine` at x 0, 1 px `AppColors.border`,
  in `extraLinesData` with `extraLinesOnTop: false`.
- Goal line: as today (dashed `AppColors.ok` at 50%, label `Goal: 75kg`).
- Normal mode (no `cursor`): built-in touches; tooltip `weightTrendTooltipText(days[i])` for
  bar 0 by `spotIndex`, null for any other bar; `LineTouchTooltipData` with
  `fitInsideVertically: true` and `fitInsideHorizontally: true`. `getTouchedSpotIndicator`
  returns, for bar 0, per index a 1 px `textMute` line and a dot of radius 5 in the touched
  dot's own colour with a 2 px `bg` stroke; for a bar with `barWidth == 0`, one `null` per
  index (the list length always equals the indexes'). The indicator line runs from the bottom
  axis to the spot (the library's shape).
  A tap-up calls `onPhotoMarkerTap(markers[i])` for `i = weightTrendMarkerHit(...)`, pixels
  through `weightTrendPlotPixel` with the plot size = the `LayoutBuilder` size minus the two
  reserved constants.
- Cursor mode: `handleBuiltInTouches: false`, `duration: Duration.zero`; every move event
  (`weightTrendTouchKind`, the viewer's `photoTimelineTouchKind` moved here unchanged; the old
  name stays as a forwarding function in the viewer file so its tests and the photo-symbol
  allow-list are untouched) reports `response.touchChartCoordinate.dx` to `cursor.onMove`, a
  release calls `cursor.onRelease`. The cursor is drawn exactly as the viewer draws it today:
  a full-height `VerticalLine` at `cursor.x` (1 px `textMute`, under the bars) and the cursor
  bar (one spot, `barWidth: 0`, a filled dot of radius 5, gold). No `showingIndicators`.

### 3.3 Home card (`WeightTrendChart`)

Keeps its chrome, header, chips, single-point and empty messages, the "reached" footer
(`targetReached(` stays in this file: a pin reads it) and "View full history". Changes:
`days = weightTrendDays(weightTrendWindow(entries, window))`,
`markers = weightTrendMarkers(days, photos)`, then `WeightTrendGraph`. The reserved 18 px
caption line becomes the LEGEND (key `weight_trend_legend`): a gold dot and `WEIGH-IN`; a
green dot and `WITH PHOTO` only when at least one marker is drawn. No new constructor
parameter in A1. `home_weight_trend_card.dart`: comments only.

### 3.4 Photo viewer

- `services/photo_timeline_graph.dart`: `photoTimelineGraph` = `weightTrendDays` of the whole
  series plus `weightTrendMarkers`; `PhotoTimelineGraph { days, markers, points }`;
  `PhotoTimelinePoint { x, y, day, photoIds }`. `photoTimelinePointOfDay`: the point of exactly
  that day, else the nearest by day, a tie the later. `photoTimelineCursorAt` and
  `photoTimelinePointOfPhoto` unchanged.
- `widgets/photo_timeline_graph_view.dart`: `SizedBox(height: 120)` around
  `WeightTrendGraph(chartKey: Key('photo_viewer_graph'), days, markers, maxYIntervals: 3,
  cursor: ...)`; `onMove` maps data-x through `photoTimelineCursorAt` and calls `onCursor`
  only when the index changes (today's rule).
- `screens/photo_timeline_viewer.dart`: no logic change (review 1 confirmed it reads only
  `points[i].day`, `photoIds`, `photoTimelinePointOfDay` / `OfPhoto`).

## 4. Files and pins (PR A1)

Product: `weight_trend_chart.dart`, `weight_trend_photo_markers.dart`, new
`weight_trend_axis.dart`, new `weight_trend_graph.dart` (all `lib/shared/widgets/`);
`lib/features/profile/services/photo_timeline_graph.dart`,
`lib/features/profile/widgets/photo_timeline_graph_view.dart`. Reports files: untouched.

Before the first edit: `grep -rn` in `lib/`, `test/`, `integration_test/`, `scripts/`, `docs/`
and every nested CLAUDE.md for each removed or renamed symbol, widget key and literal
(`WEEKLY AVERAGE`, `weight_trend_caption`, `bucketIndex`, `periodStart`, `isCurved`). Known
dependents (review 1 read them):

- `test/contracts/weight_trend_buckets_test.dart` (replaced), `weight_trend_photo_markers_test.dart`
  and `photo_timeline_graph_test.dart` (rewritten for the day rule),
  `test/widgets/weight_trend_chart_density_test.dart` (replaced),
  `test/widgets/weight_trend_chart_markers_test.dart` (rings become green dots; its literals 34
  and 20 are repointed to the constants).
- `test/profile/photo_timeline_viewer_test.dart`: a REWRITE of its graph cases, not a repoint.
  What stays valid by design: the key on the `LineChart`, the cursor in
  `extraLinesData.verticalLines` (now LAST in that list, after the axis line: the helper reads
  `.last`), the name `photoTimelineTouchKind`. What changes: the bar-count assertions (bar 0,
  optional free-marker bar, optional cursor bar), and the three cases that "turn the graph
  weekly", which become "a weigh-in added while scrubbing keeps the remembered day".
- `test/home/home_weight_trend_card_test.dart`, `test/contracts/target_reached_one_rule_test.dart`,
  `weight_trend_chart_gap_connect_test.dart`, `projection_gate_single_source_test.dart` (pins
  `targetReached(` in the chart file: kept), `progress_photos_not_exported_test.dart` (no new
  file names a photo symbol in A1; verified again after the build),
  `signed_out_provider_rebuild_behavioral_test.dart` (per-file token-provider counts: no file's
  count changes in A1).

Pins are repointed to the new code, never loosened.

## 5. Tests (PR A1)

Fail without the change: 1, 2, 3 (tap rule), 5, 6, 8. Characterisation kept green: 4, 7, 9.

1. `test/contracts/weight_trend_days_test.dart`: one point per day, later row wins, order,
   unparseable skipped; a table over all six chips on a 400-day daily series:
   the drawn days equal the distinct weigh-in days of the window plus the carried one (no
   averaging at any range).
2. `test/contracts/weight_trend_axis_test.dart`: the founder's two cases (68.4 to 80.6 with
   target 70; 79.6 to 81.2): ends on step multiples, at most `maxIntervals` intervals; a
   2,000-case seeded sweep (`lo <= hi` in 30..250, both `maxIntervals` 3 and 5): `min < lo`,
   `max > hi`, both ends multiples of the step, 2 to `maxIntervals` intervals unless the
   fallback step applies, the step the smallest that fits; a flat series; `80.00000000000001`;
   a 400 kg range (fallback 50); the label decimals; the x label formats at 180 / 181 days; the
   interval count at plot widths 150, 250, 400 for 6 and 8 characters (250 px and 8 characters
   gives at most 4 labels, and `labels * (chars * 5.4) + (labels - 1) * 10 <= width` in every
   row); `weightTrendXInterval` never under 1; the dot radius at 60 / 61 / 120 / 121.
3. `weight_trend_photo_markers_test.dart`: the day rule (same-day join with `dayIndex`, free
   marker, saved weight against the line, before-first dropped, order); the NEW tap rule: on a
   90-day and a 365-day daily series laid out on a 250 px plot, a tap 4 px from a green dot
   returns that marker (this case returns null under the old rule); 23 px away returns null;
   between two markers the nearer, a tie the later.
4. `photo_timeline_graph_test.dart`: points per day, free-marker points, `PointOfDay` exact,
   nearest and tie.
5. `test/widgets/weight_trend_graph_test.dart` (reads the built `LineChartData`): bar 0 is
   straight; the painter at a photo day is `AppColors.ok` at 4.5 and elsewhere
   `AppColors.accent`; no painter has a `bg` or transparent fill with an accent stroke (no
   ring); with 130 days `checkToShowDot` is false for a plain spot and true for a marked one;
   min / max / interval equal `weightTrendYAxis`; the tooltip of a spot is its real weight and
   date with no `avg`; `getTouchedSpotIndicator` returns radius 5 for bar 0 and nulls (same
   length) for a zero-width bar; a tap-up 4 px from a green dot on a 90-day series calls
   `onPhotoMarkerTap` with that marker; cursor mode: built-in touches off, `onMove` and
   `onRelease` called, the vertical line and the cursor bar present only with a cursor.
6. Rendered left-axis labels (the overlap the founder saw; the test font Ahem makes every
   glyph one em wide, which is harsher than the real font): pump the Home card at 360 x 640
   with the founder's two series, after a second `pump()` collect every left-axis `Text` rect:
   no two intersect and no text repeats. This fails on today's code. The bottom labels are NOT
   asserted by rendering (under Ahem a 9 px label is 1.67 times its real width, so a correct
   layout overlaps in the test): they are covered by the pure width rule in test 2.
7. `test/home/home_weight_trend_card_test.dart`: a tap on a green dot opens the viewer with
   that day's photos (kept); the legend shows `WITH PHOTO` only with a marker (new).
8. One-graph pin for A1 (presence only): `LineChart(` appears in `lib/shared/widgets/` only in
   `weight_trend_graph.dart`, and `photo_timeline_graph_view.dart` has none. (Reports joins the
   pin in A2.)
9. `photo_timeline_viewer_test.dart` as rewritten in section 4.

Mutations (rule 21; each applied once with a match count of 1, run, counted, restored): green /
gold swapped; `isCurved: true`; the axis without headroom; the axis `min` not snapped to the
step; the later-row rule flipped; the free marker dropped; the tap rule's radius doubled; the
tap rule's tie to the earlier; the gold-dot threshold removed; `checkToShowDot` always true;
the legend's `WITH PHOTO` unconditional; the cursor's `onRelease` not called; the tooltip from
the wrong index; the x interval count fixed at 4. Any that stays green gets a test or is
declared presence-only with the reason.

## 6. Documents (PR A1)

`lib/features/home/CLAUDE.md` (the `weight_logs` row: density text replaced by the daily rule,
the dots, the tap rule), `lib/features/profile/CLAUDE.md` (the viewer graph paragraph),
`docs/sot_registry.yaml` (`weight_trend_home_chart`: readers gain the viewer; test paths),
`docs/naming_conventions.md` (`WeightTrendGraph`, `WeightTrendDayPoint`, `dayIndex`),
`docs/plans/weight-photo-timeline.md` (D7 reversed, D8 changed, with the date),
`docs/plans/weight-graph-density.md` (header: superseded 2026-12-07), the board. Observation 3
(overlapping labels) is a defect: a slim diagnose doc cites tests 2 and 6. OI-645 stays open
until A2 lands; its entry gets a progress line.

## 7. PR A2: Reports (planned in its own rounds after A1 lands)

### 7.1 Shape

`ReportWeightTrendCard` (a `ConsumerStatefulWidget` in
`lib/features/profile/widgets/report_weight_trend_card.dart`, replacing
`report_weight_chart_rings.dart`) builds the shared `WeightTrendChart` with no
`onPhotoMarkerTap`; `WeightTrendChart` gains `initialRange`, `onRangeChanged` and `footer`;
`reports_screen.dart` loses `_buildLineChart`, its chip row, `weightTrendTitlesData` and the
two label helpers; `services/report_photo_rings.dart` is deleted; the target is passed in from
the screen (it already reads it); the new card does not name the auth token provider; the
one-graph pin gains `lib/features/profile/**`. Reports takes the Home card's chrome (mono
`WEIGHT TREND` header with the latest weight) in place of its `Weight Trend` title.

### 7.2 Questions for the founder (asked 2026-12-07; A2 is planned on the answers)

- Q1. Reports and a photo on a day with no weigh-in: Home and the viewer show it as a green
  dot (decision D12); Reports today shows nothing for it. With one graph, should Reports show
  it too? Recommended: yes (the same graph, the same points).
- Q2. Which weigh-ins the Reports range chips cover. Home counts the range back from the
  LATEST weigh-in and joins the last earlier point; Reports today counts back from TODAY, and
  its projection sentence uses those same rows. Recommended: Reports' graph AND its sentence
  both use Home's rule, so the sentence always describes the points drawn (a user who last
  weighed 40 days ago then sees their last stretch and its sentence, where today they see
  "Log your weight daily").

Also for A2's plan (review 1): the chart and the sentence must read ONE source (today the
chart would read `weightHistoryProvider` and the sentence `NutritionRepository.getWeightEntries`,
which accept different rows).

## 8. Review rounds

- Round 1 (one context-blind seat, 2026-12-07, v1): not converged, 3 P1. (1) The tap rule
  gives the tap to any nearer plain point, which with daily points is almost always: redesigned
  in 3.1 with a dense-series test. (2) The cursor mechanism was unspecified and the named one
  would not draw: v2 keeps the viewer's existing mechanism (3.2). (3) The rendered bottom-label
  overlap test cannot pass under the test font: replaced by a pure width rule (3.1, tests 2 and
  6). P2 folded: axis headroom and a minimum span, the tooltip kept inside, `checkToShowDot`
  by x, no chart border, label letter spacing 0 and the label count from the plot width, the
  widget renamed, the reserved constants unchanged, the dependents named. The unit was judged
  too large: split into A1 and A2, with the two product readings asked instead of assumed.
- Round 2 (one fresh seat on v2, PR A1 only): converged, no P0 / P1. The Y axis worked by hand
  for eight inputs (ends always exact step multiples); every mechanism of 3.2 confirmed
  buildable in fl_chart 1.2.0 (tap-up reaches the callback with built-in touches; positions
  are relative to the plot, so no left offset; a long press or a slide never delivers a
  tap-up). Its P2 / P3 are the binding amendments of section 9.

## 9. Binding amendments from round 2 (they override the text above)

1. **Bottom interval.** `weightTrendXInterval` returns `(maxX <= n ? 1 : maxX / n) * (1 - 1e-9)`
   and the bottom `SideTitles` set `minIncluded: true, maxIncluded: false`: the library's
   own loop compares the last tick to `max` with `==`, so an exact fraction could print the
   last label twice. Test 2 gains a sweep (maxX 1..1500, n 1..4) that runs fl_chart's own
   `AxisChartHelper().iterateThroughAxis` and asserts `n + 1` ticks (or `maxX + 1` when
   `maxX <= n`) whose rounded days are distinct and whose last rounds to `maxX`.
2. **Width rule gap** 14 (not 10): `fitInside` pushes the two end labels inward by half a
   label.
3. **Tap radius** `kWeightTrendMarkerHitRadiusPx` = 14 (was 22): with weekly photos on a 1Y
   range every point of the plot was within 22 px of a dot, so a quick tap could only ever open
   a photo. Test 3 uses 4 px (hit) and 15 px (miss).
4. **The minimum-two-intervals rule is removed** from `weightTrendYAxis`: with the 0.3 kg
   headroom it can never fire (dead code a mutation would not catch).
5. **Legend.** The gold `WEIGH-IN` entry is drawn only while gold dots are drawn
   (`weightTrendGoldDotRadius(days.length) > 0`); the green entry only with a marker; with
   neither the line stays empty (its 18 px are always reserved). Test 7 covers the three states.
6. **Tests.** Test 5 also asserts: `bottomTitles.sideTitles.interval` equals the pure
   functions' output at two plot widths and both label formats; the axis lines are in
   `extraLinesData` with `extraLinesOnTop: false`; the tap-up position is taken from the
   rendered chart's own geometry (the last weigh-in at the plot's right edge), never computed
   with `weightTrendPlotPixel`. Tests 4 and 9 are REWRITES (their files name removed symbols),
   not characterisation. Test 6 asserts vertical separation of the left labels only.
7. **Documents.** Also `docs/architecture/functionality-flow.md` (HOME-16: the averaged points,
   the caption and the gold ring) and the term "photo ring" in `docs/naming_conventions.md`;
   the `weight_trend_home_chart` line ranges in the registry recomputed from anchors.
8. **Between A1 and A2** Reports still draws gold rings and its "Gold ring" caption. Reports is
   not edited in A1 (it would add pins that A2 replaces). A1 and A2 are one feature: no APK is
   built between them, and the board says so. The goal line is drawn under the bars from A1 on
   (it shares `extraLinesOnTop: false` with the axis lines). In the viewer the gold cursor dot
   covers a green dot it stands on (as the cursor covers a ring today).
