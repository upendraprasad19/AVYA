# Photo lane on the weight graph (OI-648) and a taller graph on the photo screen (OI-659)

Status: plan v3, CONVERGED in round 2 (2026-12-07 20:05 IST). Sections 7 and 8 are binding amendments: 8 overrides 7, 7 overrides 3 and 4. Not built. Two landings, one worktree
(`weight-photo-lane`), two pull requests, one APK cycle.

Execution mode (root CLAUDE.md 4.12.7): **inline**. Tier: M (shared widgets under
`lib/shared/widgets/`, so not S). Expected blast radius `feature` (measured on the draft diff
before each review round that has one; if it reads `account`, a code review is owed).

Mock-ups the founder chose from (private artifacts):
- marker options: https://claude.ai/artifact/Fpm2edy9mMe5fzKPB9xzfX
- photo screen: https://claude.ai/artifact/YNsLn1kwVmW5p5zEHGqe79 (Version 2)

## 1. What exists today (read in code, 2026-12-07)

- ONE graph: `WeightTrendGraph` (`lib/shared/widgets/weight_trend_graph.dart:58`). Drawn by
  the card `WeightTrendChart` (`lib/shared/widgets/weight_trend_chart.dart:421`, mounted on
  Home through `HomeWeightTrendCard` and on Reports through `ReportWeightTrendCard`), and by
  the photo viewer through `PhotoTimelineGraphView`
  (`lib/features/profile/widgets/photo_timeline_graph_view.dart:43`, fixed
  `height = 120`, `maxYIntervals: 3`, cursor mode, no `target`, no `onPhotoMarkerTap`).
- A photo day is a green dot (`AppColors.ok`, radius `kWeightTrendPhotoDotRadius` 4.5,
  `weight_trend_axis.dart:99`), on the weigh-in's own point or as a dot of its own
  (`weightTrendMarkers`, `weight_trend_photo_markers.dart:70`).
- Tap (normal mode only): tap-up within 14 px of a green dot calls `onPhotoMarkerTap`
  (`weight_trend_graph.dart:157-169`, `weightTrendMarkerHit`,
  `weight_trend_photo_markers.dart:159`). Home's handler pushes `PhotoTimelineViewer` with
  `initialPhotoId: marker.photoIds.last, group: marker.photoIds`
  (`home_weight_trend_card.dart:116-124`).
- Legend line (18 px always reserved, key `weight_trend_legend`): `WEIGH-IN` and
  `WITH PHOTO` (`weight_trend_chart.dart:314-330`).
- Card plot heights: Home 150 (`home_weight_trend_card.dart:31`), Reports 200
  (`report_weight_trend_card.dart:22`).
- Photo viewer layout (`lib/features/profile/screens/photo_timeline_viewer.dart:269-411`): a
  `Column` of a 48 px top row, the photo (`Expanded`, `BoxFit.contain` inside an
  `InteractiveViewer`), the date row, up to three text lines (read-out, stats, prediction),
  and the graph, drawn only when the graph has 2+ points and the body is at least
  `graphMinBodyHeight` 520 px high.
- Stats rule: `photoTimelineStatsLine` (`lib/features/profile/services/photo_timeline_stats.dart:52`):
  "3.2 of 8.0 kg done" for a Cut or Build goal whose target agrees with the first weigh-in
  (`goalTargetAgree`), through the app's one rule `weightChangeOver`.

## 2. Founder decisions (2026-12-07, in chat)

| # | Decision |
|---|---|
| L1 | Photo days are marked by a PHOTO LANE: camera chips in a row above the plot, each over its day, with a faint line down to the weigh-in (option C of the mock-up). On all three surfaces, because they draw one graph. Green stays photo, gold stays weigh-in (W1, W3 unchanged). |
| L2 | Chips that would overlap merge into one chip with a count, placed on the later day. A tap opens the latest photo; back and next in the viewer reach the others. |
| L3 | The legend entry reads `PHOTO · TAP TO VIEW` (it sits where `WITH PHOTO` is today). |
| L4 | Home and Reports graph heights are fine and stay (the lane adds its own row). |
| L5 | Photo screen: half and half. The whole photo stays visible (no crop, no blur at its sides). A tap on the photo shows it full screen. |
| L6 | Photo screen graph draws the goal with the distance left ("kg to go") and the start with the progress filled in. No trend line, no per-kilo marks: the line stays the real weigh-ins (W2 untouched). |

Working answers the founder has not been asked (each is the smallest reading of a decision;
listed in the final report to the founder):
- The green dot itself stays as it is (radius 4.5) and its own 14 px tap stays; the chip is an
  added, larger target.
- The viewer keeps its three text lines exactly as today (the mock-up shortened them only to
  fit a drawing).
- "Full screen" is the same screen with everything but the photo and the top row hidden
  (a toggle), not a new route (section 4.3).

## 3. Landing 1: the photo lane (closes OI-648)

### 3.1 Pure rules (`lib/shared/widgets/weight_trend_photo_markers.dart`)

```dart
const double kWeightTrendLaneHeight = 22;      // the lane row
const double kWeightTrendLaneChipMinGapPx = 18; // chips nearer than this merge
const double kWeightTrendLaneChipWidth = 16;
const double kWeightTrendLaneChipHeight = 12;
const double kWeightTrendLaneHitWidth = 24;     // one chip's tap box, lane-high

/// One chip of the lane: the markers [from]..[to] (indexes into the markers
/// list, which is sorted by x), drawn at the x pixel of marker [to] (the latest).
class WeightTrendLaneChip { final int from; final int to; final double dx; int get count; }

List<WeightTrendLaneChip> weightTrendLaneChips(List<double> markerDx,
    {double minGap = kWeightTrendLaneChipMinGapPx});
WeightTrendMarker weightTrendLaneMarker(List<WeightTrendMarker> markers, WeightTrendLaneChip chip);
```

- `weightTrendLaneChips`: walks from the LATEST marker backwards. A chip starts at the current
  marker (its anchor) and takes every earlier marker whose pixel x is less than `minGap` left
  of the ANCHOR (`anchorDx - dx < minGap`); the first marker at `minGap` or more starts the
  next chip. Returned sorted by x. So the latest photo always anchors a chip, and two chips
  are never closer than `minGap`. Empty in, empty out.
- `weightTrendLaneMarker`: for a chip of one marker, that marker itself (identical). For a
  merged chip: a `WeightTrendMarker` with the anchor's `x`, `y`, `dayIndex` and the
  `photoIds` of markers `from..to` concatenated in order (oldest first), so `.last` is the
  latest photo and Home's existing handler gives the viewer the whole group for its
  "k of n" counter with no change to the handler.
- `chip.count` is the number of photos (ids), not of days.

### 3.2 The graph (`lib/shared/widgets/weight_trend_graph.dart`)

New constructor parameter `bool lane = false`.

- `lane == false`: the build is what it is today (no new widget in the tree).
- `lane == true`: `Column` of
  1. the lane row: `SizedBox(height: kWeightTrendLaneHeight)` holding a `Stack` of one
     positioned widget per chip (key `weight_trend_lane_chip_<i>`, `i` = chip index by x):
     a `GestureDetector` (`HitTestBehavior.opaque`, `onTap` only when `onPhotoMarkerTap` is
     non-null) sized `kWeightTrendLaneHitWidth` x the lane height, centred on
     `kWeightTrendLeftReserved + chip.dx`, drawing a 16 x 12 chip (`AppColors.cardHi` fill,
     1 px `AppColors.ok` border, radius 3) with a 9 px `Icons.photo_camera` in
     `AppColors.ok`, or the count in `AppTypography.monoXs` w700 `AppColors.ok` when
     `count > 1`. `Semantics(button: onPhotoMarkerTap != null, label: ...)`: one photo
     `Progress photo, 7 Dec 2026`; merged `3 progress photos, latest 7 Dec 2026` (the day is
     `days.first.day + marker.x days`, formatted as the tooltip's date is). Later chips are
     later children, so where two tap boxes overlap (6 px) the later chip wins.
  2. `Expanded` holding the chart exactly as today (same `LayoutBuilder`, so the plot size of
     the existing tap rule is still "the chart widget minus the two reserved sizes"), inside
     a `Stack` with ONE foreground `IgnorePointer(CustomPaint)` that draws, for every marker,
     a dashed line (`AppColors.ok` at 35%, 1 px, dash 2 / gap 2) from the top of the plot down
     to 6 px above the marker's point. Marker pixels come from `weightTrendPlotPixel` with
     the same arguments the tap rule already uses.
- Chip x pixels: `weightTrendPlotPixel(m.x, m.y, ...).dx` for each marker, then
  `weightTrendLaneChips`.
- The chips call `onPhotoMarkerTap(weightTrendLaneMarker(markers, chip))`. This works in
  cursor mode too: the lane is outside the `LineChart`, so the cursor's touch callback never
  sees a lane tap.
- Nothing else changes: the green dot, its radius, the 14 px dot tap, tooltips, axes.
- The source still holds exactly one `LineChart(` (the one-graph pin).

### 3.3 The card (`lib/shared/widgets/weight_trend_chart.dart`)

- `final lane = widget.photos.isNotEmpty;` (any photo at all, whatever the chosen range, so
  switching range chips never changes the card's height). The chart box becomes
  `SizedBox(height: widget.chartHeight + (lane ? kWeightTrendLaneHeight : 0))` and
  `WeightTrendGraph(lane: lane, ...)`. A user with no photo sees today's card, pixel for
  pixel. The single-point message path (`shown.length < 2`) keeps the same box height.
- Legend: the green entry becomes a small chip glyph (the lane chip at 12 x 9) followed by
  `PHOTO · TAP TO VIEW` when `onPhotoMarkerTap != null`, else `PHOTO`. Shown, as today, only
  when the range has a marker. The gold entry is unchanged.

### 3.4 The photo viewer (lane only; the height is landing 2)

- `PhotoTimelineGraphView` gains `onPhotoMarkerTap` and passes `lane: true`; its box is
  `height + kWeightTrendLaneHeight` (142) so the plot keeps its 120 px in this landing.
- The viewer passes `onPhotoMarkerTap: (m) => _step(m.photoIds.last)` (`_step` already ends a
  scrub and is what back / next call; it returns at once while closing).
- `graphMinBodyHeight` stays 520 in this landing (the photo loses 22 px at that size; landing
  2 owns the height rule).

### 3.5 Tests (landing 1)

Pure, new file `test/contracts/weight_trend_lane_test.dart`:
1. `weightTrendLaneChips` table: empty; one marker; two markers 18 px apart (two chips) and
   17.9 px apart (one chip, anchored on the later); a chain of five at 10 px (anchors are the
   latest and the first marker 18+ px left of each anchor, counts add up to five); the result
   is sorted by x and no two chips are closer than `minGap` (a 200-case seeded sweep).
2. `weightTrendLaneMarker`: a single-marker chip returns the identical marker; a merged chip
   has the anchor's x / y / dayIndex and the ids of all its markers oldest first.

Widget, in `test/widgets/weight_trend_chart_markers_test.dart` (new group `lane`):
3. No photos: no lane widget, the chart box is `chartHeight` high (today's height, by
   `tester.getSize`).
4. Photos but none in the chosen range: the box is `chartHeight + 22`, no chip, legend has no
   green entry; switching to a range with a photo keeps the card's height.
5. One chip per separated photo day, at the marker's x (the chip's centre x equals the green
   dot's x taken from the rendered chart geometry, within 0.5 px).
6. A real tap on a chip calls the callback with that day's marker; a tap on a merged chip
   (two photo days 1 day apart on a 90-day range) calls it with both days' ids, latest last,
   and the chip shows `2`.
7. With no callback: chips are drawn, a tap does nothing, the legend reads `PHOTO`.
8. Legend with a callback reads `PHOTO · TAP TO VIEW`; `WITH PHOTO` is gone.
9. The existing dot-tap group stays green unchanged (the tap positions are taken from the
   rendered chart's geometry, which now starts 22 px lower; the helper already reads
   `tester.getRect` of the chart).

Viewer, in `test/profile/photo_timeline_viewer_test.dart`:
10. A tap on the lane chip of an older photo shows that photo (date label) and ends a scrub;
    the cursor touch on the plot still works after it.

Mutations (rule 21; each must redden at least one test, counts recorded in the plan's build
record): `<` to `<=` in the merge rule; anchor on the EARLIER marker; merged ids reversed;
`lane` wired to `markers.isNotEmpty` instead of `photos.isNotEmpty` (test 4); chip `onTap`
passing `markers[chip.to]` instead of the merged marker (test 6); legend condition inverted;
viewer handler stepping to `photoIds.first`.

### 3.6 Documents (landing 1)

`lib/features/home/CLAUDE.md` (row `weight_logs`: the lane, the legend, the card height
rule), `lib/features/profile/CLAUDE.md` (Reports card sentence; viewer lane tap),
`docs/naming_conventions.md` (new term "photo lane"; "photo dot" entry updated),
`docs/architecture/functionality-flow.md` HOME-16, `docs/sot_registry.yaml`
(`weight_trend_home_chart` line ranges recomputed from anchors), the board
`docs/plans/web-observations-2026-12-07.md` (observation 11 row, decisions L1 to L4),
`docs/audit/open_issues.md` / `closed_issues.md` (OI-648 closed, `closes-oi: OI-648`).
Before any rename or line shift: `grep -rn` the old literals (`WITH PHOTO`,
`weight_trend_legend`, `chartHeight`) across `test/` and `docs/`.

## 4. Landing 2: the photo screen (closes OI-659)

### 4.1 Height rule (pure, `lib/features/profile/services/photo_timeline_view.dart`)

```dart
/// The height of the viewer's graph block (lane included) for a body [bodyHeight] high.
double photoTimelineGraphHeight(double bodyHeight) =>
    math.min(bodyHeight * 0.40, bodyHeight - 378).clamp(142.0, 340.0).floorToDouble();
```

378 = 48 (top row) + 130 (date row and three text lines at their tallest) + 200 (the least
height the photo keeps). At 520 it gives 142 (today's 120 px plot plus the lane), at 696
(a 720 dp phone under a 24 dp status bar) 278, at 800 320. `graphMinBodyHeight` stays 520.

`PhotoTimelineGraphView.height` becomes a constructor parameter; `maxYIntervals` =
`((height - kWeightTrendLaneHeight - kWeightTrendBottomReserved) / 44).floor().clamp(3, 6)`
(3 at today's size, 5 at 278).

### 4.2 Goal and start on the graph

Pure, `lib/features/profile/services/photo_timeline_stats.dart`:

```dart
/// What the viewer's graph draws about the goal, or null (no Cut / Build goal, a target
/// that does not agree with the first weigh-in, fewer than one weigh-in, a total under 0.1).
({double start, double target, bool lose, double? toGoKg})? photoTimelineProgress(
    {required String goal, required double target, required List<(String, double)> ins});
```

- The same gate as the "of total kg done" branch of `photoTimelineStatsLine` (goal
  `lose_fat` / `build_muscle`, `goalTargetAgree` at the first weigh-in, `total >= 0.1`),
  factored so both call one private helper and cannot drift.
- `toGoKg` = `roundChange(total - done)` at the LATEST weigh-in, `done` computed exactly as
  the stats line computes it (through `weightChangeOver`, capped at `total`, floored at 0);
  null when `targetReached(goal:, latest:, target:)` (the app's one rule, OI-638) or when it
  rounds to 0. So with the cursor on the latest day the two texts add up: "5.9 of 8.6 kg
  done" and "2.7 KG TO GO".

`WeightTrendGraph` gains `WeightTrendProgress? progress` (`start`, `lose`, `toGoKg`; the goal
itself is the existing `target` parameter). Home and Reports never pass it (L4).

- The viewer passes `target` when it is above 0 (as Home does), so the existing dashed goal
  line and its `Goal: 76kg` label appear on the photo screen; and `progress` when the rule
  returns one.
- With `progress`:
  - a start line: an extra `HorizontalLine` at `start` (`AppColors.textDim` at 55%, 1 px,
    dash 2 / gap 4, label `START 84.6`, top right, `AppTypography.monoXs`);
  - the fill: ONE background `CustomPaint` under the chart (same `Stack` as the lane's
    foreground painter) fills the region between the start level and the weight line, clipped
    to the goal's side of the start level (below it for a Cut, above it for a Build), in
    `AppColors.ok` at 13%; the gold area under the line (`belowBarData`) is not drawn in this
    mode;
  - "to go": when `toGoKg != null`, the same background painter draws a 1.2 px
    `AppColors.ok` bracket 7 px inside the plot's right edge from the latest point (7 px
    clear of it) to the goal line, and `2.7 KG TO GO` (`monoXs` 10 px w700 `AppColors.ok`)
    to its left at mid height. It is drawn under the line and dots.
- Without `progress` (Maintain, no target, a target on the wrong side): the plain graph, plus
  the goal line when a target exists.
- The y axis already widens for `target`; it also widens for `start` (it is the first drawn
  point, so already inside).

### 4.3 The photo and "full screen"

- The photo keeps `BoxFit.contain` (the whole photo; plain background at its sides).
- New state `_photoOnly`. A tap on the photo (a `GestureDetector` `onTap` around the
  `InteractiveViewer`, key `photo_viewer_image_tap`) sets it; while set, the date row, the
  text lines and the graph are not built, so the photo's `Expanded` takes the body; the top
  row (close, THEN VS NOW) stays. A second tap, or system back (`PopScope`), clears it; back
  closes the viewer only when it is clear. Zoom and pan work as today in both states.
  No new route, so nothing new can be stranded by a token change; `_closeOnce` is untouched.
- A hint so the tap is discoverable (Wardroom rule: a tappable thing shows it): a 14 px
  `Icons.fullscreen` / `Icons.fullscreen_exit` in `AppColors.textDim` at the photo's top
  right, inside the tap area.

### 4.4 Tests (landing 2)

1. `photoTimelineGraphHeight` table: 519 is never asked (graph hidden); 520 -> 142;
   600 -> 222; 696 -> 278; 800 -> 320; 2000 -> 340; monotone over 520..2000.
2. `photoTimelineProgress` table: Cut on track (start, toGo); Build mirrored; reached within
   0.5 kg (toGo null, still a start); Maintain / `Not set` / target 0 / a target on the wrong
   side (null); one weigh-in (start, toGo = total); a regain above the start (done floored at
   0, toGo = total). And the pairing: for 200 seeded histories with the cursor on the latest
   day, `done + toGo == total` in tenths whenever both texts exist.
3. Graph widget: with `progress` the extra start line exists with its label, `belowBarData`
   is off, the background painter is present; without it the chart data equals today's
   (`extraLinesData` and `belowBarData` compared field by field with a build made before the
   change is NOT possible in one tree, so: the no-progress build has no start line, shows
   `belowBarData`, and has no background painter).
4. Fill and bracket geometry (the painter's pure path function, extracted): for a Cut the fill
   path lies on or below the start level's y; for a Build on or above; the bracket spans from
   the latest point's y + 7 to the goal's y.
5. Viewer at 360 x 800: the graph box is 320 high; the photo is at least 200 high; at
   360 x 520 the box is 142; at 360 x 500 no graph (today's rule).
6. Viewer: a Cut profile draws the goal line, the start label and the to-go text; a Maintain
   profile draws the goal line only; no target draws neither.
7. Viewer: tap on the photo hides date / lines / graph and keeps close and THEN VS NOW; a
   second tap restores; system back restores first and closes on the second press; back and
   next are not reachable while photo-only (they are not built).

Mutations: `0.40` to `0.50`; the `- 378` term dropped; clip side swapped for a Cut; `toGoKg`
from the cursor day instead of the latest; the `targetReached` gate removed; `_photoOnly` not
cleared by back.

### 4.5 Documents (landing 2)

`lib/features/profile/CLAUDE.md` (viewer: height rule, progress, photo-only),
`docs/naming_conventions.md` (viewer entries), the board (decisions L5, L6), OI-659 closed.
`docs/architecture/coach-one-rule.md`: no row changes (no coach tool, text or server function
is touched; "kg to go" is `total - done` of the existing app rule, and no coach tool states
it; to be confirmed by grep for `to go` / `remaining` in `supabase/functions/_shared/tools`
during the build, and filed as an OI if one does).

## 5. What is deliberately not done

- No change to which days are drawn, to the dots, to the tooltip or to the 14 px dot tap.
- No trend line, no per-kilo marks (founder).
- Home and Reports get the lane only (founder L4); no start line, fill or to-go there.
- No photo thumbnails anywhere on a graph.

## 6. Review rounds

- Round 1 (2026-12-07, context-blind, lenses L1 / L8 / L16 / L44): NOT converged, 2 P1
  (the latest day's chip clipped at the lane's right edge; `_step` has no closing guard, the
  plan claimed it had), 8 P2, 5 P3. All are answered in section 7. Verified true by the
  reviewer: every section 1 value, the chart-inside-a-Column geometry (fl_chart 1.2.0 places
  the plot at the reserved sizes, transparent background, no clip), the merge rule's minimum
  gap, the merged marker with Home's handler and `photoTimelineCounter`, the height formula's
  arithmetic, `targetReached` / `roundChange` / `weightChangeOver` semantics, `PopScope` not
  blocking `_closeOnce`.
- Round 2 (2026-12-07, context-blind, on the plan as amended by section 7): CONVERGED, no P0
  or P1; 6 P2 and 5 P3, all answered in section 8. Verified true: amendment 9's values, the
  146 floor, amendment 4 keeps the 14 px tap rule's plot height right, amendment 2's hit
  testing, amendment 3 against `_step`'s three callers, amendments 8, 10 and 12, the viewer
  drawing the whole history (first drawn point = first weigh-in), a tap-only detector not
  stealing a scroll drag.

## 7. Binding amendments from round 1 (they override the text above)

1. **Lane sizes (F6).** `kWeightTrendLaneHeight` = 26, chip 16 x 12, one chip's tap box
   26 x 26 (`kWeightTrendLaneHitWidth` = 26), `kWeightTrendLaneChipMinGapPx` = 22 (tap boxes
   of neighbours overlap 4 px; the later chip wins). Below the 44 px guideline on purpose: the
   lane must stay a thin row on a 150 px plot, the green dot keeps its own tap, and every chip
   has a semantic label. Everywhere sections 3 and 4 say 22 for the lane read 26 (the
   viewer's least graph box is 146; the height rule's floor is 146).
2. **Right edge (F1).** The chip's centre is `(kWeightTrendLeftReserved + chip.dx)` clamped to
   `[kWeightTrendLaneChipWidth / 2, laneWidth - kWeightTrendLaneChipWidth / 2]`, so the chip
   is always fully drawn and fully tappable; its tap box may be cut by the lane's bounds. The
   dashed line still drops from the marker's own x. Pure function
   `weightTrendLaneChipCentre(dx, laneWidth)`. Tests: the latest-day chip (dot at the plot's
   right edge) lies fully inside the lane and a tap at its centre reports it.
3. **`_step` guard (F2).** `_step` gains `if (_closing || !mounted) return;` as its first
   line (after cancelling the timer), as `_onCursor` and `_commitScrub` have. Back / next
   shared the gap. Test: after a token change (viewer closing), a lane tap and a next tap in
   the same frame change nothing and throw nothing.
4. **One layout pass (F12).** The lane is built INSIDE the existing `LayoutBuilder`: the
   builder computes the plot size as `maxWidth - left reserved` x
   `maxHeight - (lane ? lane height : 0) - bottom reserved`, the axis values once, and
   returns the `Column` (lane row, then `Expanded(Stack(chart, painters))`). The existing
   14 px tap rule reads that same plot size. Both painters are `Positioned.fill`. The chips
   and the dashed lines do not animate with the chart's 150 ms range change (stated, not a
   defect: they are at their final place at once).
5. **Viewer lane only with a marker (F12).** `PhotoTimelineGraphView` passes
   `lane: graph.markers.isNotEmpty` and sizes its box accordingly.
6. **Card height can change once (F7).** `photos` comes from `photoTimelineProvider` and the
   card refreshes the index at mount and on resume, so the lane row can appear after the
   first frame (a cold start with an empty local index, the first photo ever added). That
   one-time 26 px growth is accepted (the alternative reserves an empty row for every user
   with no photo). Test: the provider going from empty to one photo grows the chart box by
   exactly 26 and a later range change keeps it.
7. **"To go" is about the latest weigh-in (F3).** The bracket hangs from the line's END, so
   it can only describe the latest weigh-in. The stats line keeps describing the shown day.
   The plan no longer says the two texts always add up: they do when the shown day is the
   latest weigh-in's day (pinned by the seeded test), and on an older photo the line reads
   what was done by then while the bracket reads what is left now. When `done <= 0` at the
   latest weigh-in (a regain past the start) the stats line is the "change since" form and
   the bracket reads the whole total; stated and tested.
8. **Goal label with a decimal (F4).** With `progress` the goal label is
   `Goal: 75.5kg` for a fractional target (one decimal only when the tenth is not 0), because
   it sits beside `START 84.6` and the to-go figure. Without `progress` (Home, Reports) the
   label stays `toStringAsFixed(0)` (founder: leave as is). Test both.
9. **Height rule constant (F5).** The rows around the photo are 48 (top row) + 76 (date row:
   12 + 48 + 16) + 60 (three text lines at one line each, gaps, 10 px pad) + 12 (the graph's
   own bottom padding) = 196. Rule:
   `min(bodyHeight * 0.40, bodyHeight - 396).clamp(146, 340).floorToDouble()`
   (396 = 196 + a 200 px photo). Values: 520 -> 146 (the photo keeps about 178, 14 less than
   today, the cost of the lane), 600 -> 204, 696 -> 278, 800 -> 320, 2000 -> 340. The photo
   keeps 200 or more from a 542 px body up when the text lines do not wrap. Test 5 measures
   with `tester.getSize`: at 360 x 800 the graph box is 320 and the photo at least 200; at
   360 x 520 the box is 146 and the photo at least 170; a profile whose stats and prediction
   lines wrap at 360 px still lays out with no overflow error.
10. **Bracket rule (F10).** Pure geometry function `weightTrendToGoGeometry(latestY, goalY)`
    returns the bracket's two ends (`latestY` moved 7 px toward the goal, and `goalY`) when
    the two are at least 24 px apart, else null. With a bracket the text `2.7 KG TO GO` sits
    directly left of it at mid height. With no bracket (the goal is under 24 px away) only
    the text is drawn, right-aligned 4 px inside the plot's right edge, on the side of the
    goal line away from the latest point. Tested at 23.9 and 24 px, for a Cut and a Build.
11. **Fill test (F10).** The fill path is produced by a pure function; the test samples
    points: between the line and the start level on the goal's side (inside), beyond the line
    (outside), on a regain segment past the start (outside), for a Cut and for a Build.
12. **Line order (F11).** `horizontalLines` order: the axis line first, the start line
    second, the goal line LAST (the existing test reads `.first` and `.last`).
13. **Accessibility and web (F6).** Each chip: `MouseRegion(cursor: click)` when tappable and
    `Semantics(button: true, onTap:, label:)`; with no callback, a label and no button. The
    photo: `Semantics(button: true, label: 'Show photo full screen' / 'Show photo details')`
    around the tap area. Tests read the semantics of a single chip, a merged chip, a chip
    with no callback, and the photo in both states.
14. **Existing assertions to rewrite in landing 1 (F8).**
    `test/widgets/weight_trend_chart_markers_test.dart` lines 105, 115 (`WITH PHOTO`
    `findsNothing`, which would pass for the wrong reason after the rename), 148 and 181:
    each is rewritten against the new legend text by a finder that matches both `PHOTO` and
    `PHOTO · TAP TO VIEW` (`find.textContaining('PHOTO')` scoped to the legend key).
    `test/profile/report_weight_trend_card_test.dart`: a new case seeds a photo and expects
    the graph box at 226; the existing 200 case (no photo) stays.
15. **More tests (F9, F13).** Viewer test 10 taps a MERGED chip of two photo days and expects
    the latest; Home: a merged marker handed to the card's handler pushes the viewer with
    `initialPhotoId` = the last id and `group` = all ids (through the real card, by tapping a
    merged chip); test 5 of 3.5 anchors the chip's centre to the rendered chart's own
    geometry (the last weigh-in's dot at the plot's right edge, the first at its left), never
    to `weightTrendPlotPixel`; the dashed lines' positions come from a pure function with its
    own table (one line per marker, also for markers merged into a chip); the lane in cursor
    mode (chips tappable, the cursor's touches still reported); a token change while
    photo-only closes the viewer exactly once; system back while photo-only restores, a
    second back closes; a quick double tap on the photo ends in the starting state.
16. **Section 1 line numbers (F14):** `photoTimelineStatsLine` is at
    `photo_timeline_stats.dart:49`; the class `PhotoTimelineGraphView` at
    `photo_timeline_graph_view.dart:18` (its `SizedBox` at 43); `WeightTrendChart` the class
    at `weight_trend_chart.dart:140-194`, its `WeightTrendGraph(` call at 421.
17. **Docs and gates (F15).** `lib/features/home/CLAUDE.md` row `weight_logs` holds the
    literals `WITH PHOTO` and the legend sentence: updated in landing 1's commit. No new lib
    file is created (painters and pure rules live in the two existing shared files and the
    viewer's existing files), so `progress_photos_not_exported_test.dart`'s allow-list is
    unchanged; if the build does need a new file that names a photo symbol, the allow-list
    gets it in the same commit.

## 8. Binding amendments from round 2 (they override sections 3, 4 and 7)

1. **Merge on the clamped centres (F1).** Each marker's lane centre is first clamped
   (`weightTrendLaneChipCentre`), then `weightTrendLaneChips` merges on those centres, so two
   drawn chips are never closer than the minimum gap, also at the right edge. The sweep test
   asserts the gap on the chips' final centres.
2. **Amendment 7.9 wording (F2).** At a 520 px body the photo keeps about 178 px, 26 less
   than today's 204 (the lane's full height). One layout test at text scale 1.5.
3. **No marker, no lane (F3).** `photoTimelineGraphHeight` returns the box WITH a lane; the
   view subtracts `kWeightTrendLaneHeight` when it draws none. `maxYIntervals` is computed
   from the plot's real height: `((box - lane - bottom reserved) / 44).floor().clamp(3, 6)`
   with `lane` 0 or 26.
4. **Label sides (F4).** With `progress`: for a Cut the START label is drawn BELOW its line
   (`bottomRight`) and the goal label above its line (`topLeft`, today's); for a Build the
   START label above (`topRight`) and the goal label below (`bottomLeft`). So no label is
   pushed into the lane. Without `progress` the goal label is as today. Test: no label
   overlaps the lane at 360 x 520.
5. **Photo-only works in every photo state (F5).** The tap area wraps whatever `_photo()`
   returns (image, loading tile, failed tile); the failed tile's RETRY keeps its own tap.
   Test: photo-only with a failed photo, a tap restores the screen.
6. **Test for amendment 7.7 (F6).** Viewer test: with the shown photo an older one, the stats
   line differs from the latest day's while the `KG TO GO` text is the same as on the latest
   photo. This is the test that catches "to go from the shown day".
7. **One painter, under the chart (F7).** The dashed lines are drawn by the background
   painter (the one landing 2 extends with the fill and the bracket), under the chart, so they
   never cross a tooltip or the line. A marker within 6 px of the plot's top gets no line
   (pure function `weightTrendLaneDropLine`, with that row in its table).
8. **Text scale (F8).** The chip's count uses `TextScaler.noScaling` (inside a
   `FittedBox`); the legend's photo entry is `Flexible` with one line and an ellipsis; the
   `KG TO GO` text is painter text and does not scale.
9. **One start (F9).** `WeightTrendProgress` carries `lose` and `toGoKg` only; the start line
   and the fill use `days.first.weight` (the viewer draws the whole history, so it is the
   first weigh-in). The to-go figure is `total - done` of rounded tenths and may differ by
   0.1 kg from the bracket's drawn span; accepted.
10. **Repaint (F10).** The painter repaints only when its inputs change (marker pixels, the
    line's pixels, start / goal y, to-go text), never for a cursor move. It uses the axis'
    `axisMaxX`, as the chart does.

## 9. Build record

### Landing 1 (the lane), built 2026-12-07

- As planned in 3 with amendments 7 and 8. Files: `weight_trend_photo_markers.dart` (pure
  rules and the two legend strings), `weight_trend_graph.dart` (`lane`, the chips, the
  `WeightTrendLanePainter` under the chart, one `LayoutBuilder`), `weight_trend_chart.dart`
  (the row reserved on `photos.isNotEmpty`, the legend entry, `weightTrendDateLabel`),
  `photo_timeline_graph_view.dart` (`lane`, `onPhotoMarkerTap`), `photo_timeline_viewer.dart`
  (`_step` guard, the chip handler, the test seam `debugStep`).
- Found while testing the large-font case: the card's header row (`WEIGHT TREND` ... `KG`)
  overflowed by 65 px at text scale 1.5 on a 360 px screen, with or without a photo (measured
  on the tree before this change). Fixed here: the label takes the spare width and shortens.
  The lane group's text-scale 2.0 test covers it.
- Blast radius of the five lib files: `feature` (measured).
- Mutations, each applied (count checked) and compiled; reds in the named test files:
  merge `<` to `<=` 1; anchor on the earlier marker 3; merged ids reversed 3; lane row on the
  range's markers 1; chip reports the anchor only 4; legend wording inverted 2; viewer steps
  to the first id 1; no right-edge clamp 5; `_step` guard removed 1; plot height ignoring the
  lane 2; dashed line reaching the dot 3; painter above the chart 1 (first attempt did not
  compile and was redone); chip tap dead in cursor mode 1; chip count by days 3. 14 of 14 red.
- Not done from the plan: no separate "lane in cursor mode" test file; the viewer's merged
  chip test covers chips tappable in cursor mode and the cursor still reporting afterwards.

### Landing 2 (the photo screen), built 2026-12-07

- As planned in 4 with amendments 7 and 8. Files: `photo_timeline_view.dart`
  (`photoTimelineGraphHeight`, the two tap-area labels), `photo_timeline_stats.dart`
  (`_goalSpan`, `_doneOf`, `photoTimelineProgress`; the stats line now goes through the same
  two helpers), `weight_trend_axis.dart` (`WeightTrendProgress`, `weightTrendProgressFill`,
  `weightTrendToGoBracket`, the three label functions), `weight_trend_graph.dart`
  (`progress`, the start line, the label sides, `WeightTrendUnderlayPainter`, which replaces
  landing 1's lane painter and also draws the fill, the bracket and the text),
  `photo_timeline_graph_view.dart` (`boxHeight`, `target`, `progress`, the grid steps),
  `photo_timeline_viewer.dart` (the box height, the progress, `_photoOnly`, `PopScope`).
- Differences from the plan: (1) one pull request carries both landings (two commits), not
  two, to spend one CI run; (2) with the goal under 24 px from the line's end the to-go text
  is drawn on the goal line's far side ONLY when it fits inside the plot, else not at all
  (the plan did not say what happens with no room); (3) the tap-area labels live in
  `photo_timeline_view.dart`, not in `ProgressPhotoCopy`, as the legend strings live with
  the graph.
- Coach check (rule 25): `grep` of `supabase/functions/_shared` for a "to go" or
  "remaining kg" figure found none stated by a coach tool, so no row of
  `docs/architecture/coach-one-rule.md` changes.
- Mutations, each applied (count checked) and compiled; reds: share 0.40 to 0.50 3; photo
  floor dropped 2; fill side swapped 3; to-go from the shown day 1; reached gate removed 1;
  back not leaving photo-only 1; no crossing point in the fill 2; gold area kept 1; goal label
  never a tenth 1; start label side 2; bracket clearance sign 3; photo-only keeping the date
  row 1; grid steps fixed 1; box not lowered without a lane 1; regain as negative done 1;
  stats gate at zero 1; tap never toggling off 2; no target passed 3; bracket span `<=` 1;
  far-side text ignoring room 1. 20 of 20 red.
- Not run on a device: both landings are proven by widget tests only. The founder's device
  check covers the photo's size on a small phone and the look of the lane and the bracket.

