# Weight photo timeline, slice 2b-ii: the graph, the stats line and the prediction inside the photo viewer

Programme board: `docs/plans/weight-photo-timeline.md`, decisions **D9** (stats, prediction, graph
with tap and finger-slide) and **D11** (no loss / gain goal: change since the start).

Built on slice 2b-i (merged): `PhotoTimelineViewer`, `photoTimelineProvider`, the pure marker
rules (`weight_trend_photo_markers.dart`) and bucket rules (`weight_trend_chart.dart`).

**Version 2 (after review round 1, verdict not converged; its findings are section 9).** What
changed: the stats come from REAL weigh-ins through the app's one weight-change rule (never from
averaged graph points); the cursor is held as a day, not an index; the oracle's mutant list is
corrected; the Journey PR is `account` tier; the unit is cut into THREE PRs so the two items
with design risk (stats, prediction) are apart from the graph.

| PR | What | Paths | Tier (measured at commit) |
|---|---|---|---|
| **A** | The viewer's bottom graph with a cursor (tap and slide); the photo follows the cursor | `lib/features/profile/**` | expected `feature` |
| **B** | The Journey card's inline "Lost Xkg in N weeks" / "At this rate: ~N weeks to goal" rule as ONE pure function, proven unchanged; the card reads the shared weigh-in list | `lib/features/onboarding/target_weight_check.dart` (`account`, `docs/blast_radius.yaml:447`), `lib/features/profile/screens/profile/journey_timeline.dart` | `account`: B-pass + record |
| **C** | The stats line, the cursor read-out and the prediction line in the viewer | `lib/features/profile/**`, `lib/core/copy/progress_photo_copy.dart` (`account` by `lib/core/**`) | `account`: B-pass + record |

Order A, B, C; A and B are independent, C needs both. Execution: inline, one worktree per PR.
Not a bug fix: no diagnose doc. No server, no migration. This document is the plan for all
three; reviewers judge them as three units.

## 1. What the user sees

Under the photo, date and weight the viewer gains, when the graph has at least two points and
the screen is tall enough (section 4.4):

- **(A) A weight graph** over the whole history (the Home `All` rules: daily, weekly-average or
  monthly-average points by the span, at least 4 averaged points or else every weigh-in), with
  the gold photo rings. No range chips, no tooltip.
- **(A) A cursor** (a vertical line and a filled gold dot) on the graph point of the shown photo.
  Tap anywhere on the graph or slide a finger along it: the cursor jumps to the NEAREST graph
  point at every finger position, also between far-apart points. When the cursor rests on a
  point that has a photo, that point's latest photo is shown (the previous photo stays on screen
  until the new one has loaded). The cursor stays where the finger left it. Next / back (photo by
  photo) put the cursor back on the shown photo's point.
- **(C) A cursor read-out**, only while the cursor sits on a point that is NOT the shown photo's:
  `12 Nov 2026 · 86.4 kg` (the point's day and the real weigh-in the stats use), so the stats
  below are never read as the photo's.
- **(C) A stats line** for the cursor's day, from real weigh-ins:
  - a lose or gain goal whose target is on the goal's side of the first weigh-in, and progress
    above zero: `3.2 of 8.0 kg done`;
  - otherwise the change since the first weigh-in: `−1.4 kg since 12 Oct 2026`;
  - on or before the first weigh-in's day, or with no weigh-in on or before the cursor's day: no
    stats line.
- **(C) A prediction line**, the Profile Journey card's own `At this rate: ~6 weeks to goal`, when
  the shared function gives one. It describes today; it does not follow the cursor. (D9 names
  "the Journey card / Weekly Report rule": the Weekly Report callout prints a DATE under its own
  gates; the viewer reuses the Journey sentence only, one line, and never both.)
- A photo with no graph point (taken before the first drawn point) shows no cursor; fewer than
  two graph points: the viewer is exactly as slice 2b-i left it.

## 2. Ground truth (base: `main` at `588579ac6`)

- `lib/features/profile/screens/profile/journey_timeline.dart:19-62` (read again for this
  version): `extension _JourneyTimeline on _ProfileScreenState` in a `part of 'screen.dart'`
  (a `ConsumerState`, so `ref` is in reach). `targetWeight = targetWeightKg ?? 0`. It reads
  `healthBox` keys starting `weight_` raw (`weight_kg as num?`, `DateTime.tryParse(raw['date']
  as String? ?? '')`, LOCAL time), sorts by the parsed date, and with `length >= 2 &&
  targetWeight > 0`: `weeksDiff = last.difference(first).inDays / 7.0`; only when `weeksDiff >
  0.5`: `totalChange`, `weeklyRate = totalChange / weeksDiff`, `remaining = target - last`; only
  when `weeklyRate.abs() > 0.05 && !isNaN && !isInfinite`: `trajectoryText = '<Lost|Gained>
  <|totalChange| 1dp>kg in <weeksDiff 0dp> weeks'` (`Lost` when `totalChange < 0`);
  `movingRight = (goal.contains('lose') && rate < 0) || (goal.contains('build') && rate > 0) ||
  remaining.abs() < 0.5`; `etaText = 'At this rate: ~<(remaining / rate).abs().ceil()> weeks to
  goal'` only when `movingRight && remaining.abs() > 0.5 && rate != 0 && journeyEtaAllowed(goal:,
  lastValue: last, target:)`. The block reads nothing else (no `this`, no stats).
  `inDays` is an integer, so `weeksDiff` is a multiple of 1/7: `> 0.5` means 4 days or more.
- The card cannot be mounted in a test (private extension of the Profile screen state;
  `profile_screen_layout_test.dart:5-8`). Source pins on the file:
  `projection_gate_single_source_test.dart:31` requires the literal `journeyEtaAllowed(` in it;
  `journey_phase_dots_test.dart:29-33` and `hold_week_identity_behavioral_test.dart:358` pin
  lines this plan does not move. `docs/sot_registry.yaml` cites the file (two
  `reader_allow_files` entries for the `weight_` prefix read; one `semantic: journeyEtaAllowed
  gates the ETA line only`). `lib/features/profile/CLAUDE.md:53` and
  `lib/features/onboarding/CLAUDE.md:122` name `journeyEtaAllowed` and list the functions of
  `target_weight_check.dart`.
- `weightEntriesOf` (`lib/core/utils/weight_entries.dart`): a row that is a `weight_log` OR has a
  `weight_kg`, a NUMBER weight above 0 and a non-empty String date; oldest first by the date
  STRING, then `updated_at_ms`, `created_at`, key. `weightHistoryProvider`
  (`home_provider.dart:641-656`) is exactly `weightEntriesOf(healthBox.toMap())` behind the
  `'<anon>'` guard. Writers (`health_write_service.dart` `logWeight`, `sync_health.dart`
  `_restoreWeight`, the Health Connect path) all key `weight_<IST date>`.
- `lib/core/utils/weight_change.dart`: the app's ONE weight-change rule, parity-pinned with the
  server. `weighIns(raw)` (one per day key, last wins, sorted), `weightChangeOver(ins, from, to,
  keyLength: 10)` (no weigh-in before `from`: last inside minus first inside when at least two
  are inside, `fromKey` = the first; else null), `roundChange`, `weightChangeText` (`+1.2 kg`,
  `−0.4 kg` with U+2212, `0.0 kg`). `docs/architecture/coach-one-rule.md:50,107` pin it for the
  coach and the weekly report.
- `lib/features/onboarding/target_weight_check.dart`: `goalTargetAgree({goal, current, target})`
  (`lose_fat` needs target below current, `build_muscle` above, `general_fitness` within 3.0 kg,
  any other goal agrees; a missing or non-positive value does not), `journeyEtaAllowed`.
- The viewer (`photo_timeline_viewer.dart:83-101`): each build takes `photos`
  (`photoTimelineProvider`) and `weighIns` (`weightHistoryProvider`), resolves the shown photo
  with `photoTimelineIndexOf` (which can replace a vanished id) and ASSIGNS `_selectedId`; the
  weight shown is `photoTimelineWeightFor` (the weigh-in of the photo's day, else the weight
  saved with the photo). `_photo` shows a skeleton for every new storage path.
- Graph rules: `weightTrendGranularityFor('All', all)` flips daily / weekly / monthly at spans of
  31 and 183 days; a bucket's `at` is the LAST weigh-in day of its period
  (`weight_trend_chart.dart:151-154`) and its `weight` the period mean; `weightTrendMarkers`
  sorts by x, drops `x < 0`; a free ring exists only in a period with no bucket, so it can never
  be the first point and all x are distinct.
- fl_chart 1.2.0 (read by round 1 in `line_chart.dart`, `line_chart_painter.dart`,
  `render_base_chart.dart`): with `handleBuiltInTouches: false` the user callback still gets
  every event. A tap gives PanDown, TapDown, TapUp; a drag PanDown, PanStart, PanUpdate...,
  PanEnd; a still press LongPressStart then LongPressMoveUpdate. PanEnd, PanCancel and TapCancel
  carry no position and a null response; hover / enter / exit come only from a mouse.
  `touchChartCoordinate` is non-null with every response and is NOT clamped (a pan can leave the
  plot). A one-spot bar draws its dot. `ExtraLinesData.extraLinesOnTop` defaults to true and is
  drawn after EACH bar. `LineChart` is implicitly animated (150 ms).

## 3. PR A: the graph and the cursor

### 3.1 Graph points (pure, `lib/features/profile/services/photo_timeline_graph.dart`)

```dart
class PhotoTimelinePoint {
  final double x;              // days since the first drawn bucket
  final double y;              // the bucket's weight (a mean when averaged), or a free ring's y
  final DateTime day;          // the bucket's `at`, or the free ring's photo day (UTC date)
  final List<String> photoIds; // oldest first; empty for a point with no photo
}

class PhotoTimelineGraph {     // granularity, buckets, markers, points
}
PhotoTimelineGraph photoTimelineGraph(
    List<WeightEntryData> weighIns, List<PhotoTimelineEntry> photos)
```
- `weightTrendWindow(entries, null)` -> `weightTrendPlot(.., weightTrendGranularityFor('All',
  all))` -> `weightTrendMarkers(buckets, plot.granularity, photos)`. The `PhotoTimelineEntry` ->
  `WeightTrendPhoto` conversion is ONE helper, `weightTrendPhotosOf(entries)`, moved next to
  `PhotoTimelineEntry` and used by `HomeWeightTrendCard` too (it holds the inline copy today).
- `points` = every bucket (with its ring's `photoIds`) plus every free ring, sorted by x. Fewer
  than 2 buckets: empty `points`.
- `int photoTimelineCursorAt(double x, points)`: the index with the smallest `|x - point.x|`; a
  tie goes to the LATER point; empty: -1. (Nearest-of-all already handles an x outside the range;
  there is no separate clamp.)
- `int photoTimelinePointOfPhoto(String photoId, points)`: index of the point holding it, or -1.
- `int photoTimelinePointOfDay(DateTime day, points)`: the point whose `day` equals it, else the
  nearest by `|day difference|` (tie to the later); empty: -1.
- `y` is for DRAWING only. Nothing in PR C reads it.

### 3.2 The widget (`lib/features/profile/widgets/photo_timeline_graph_view.dart`)

`PhotoTimelineGraphView({required PhotoTimelineGraph graph, required int cursorIndex, required
ValueChanged<int> onCursor, required VoidCallback onRelease})`, stateless over `LineChart`:
- bar 0 the line (`isCurved: false`), bar 1 the rings (as Home: zero width, ring painter), axes
  as Home's `_lineChart` (minX 0; maxX widened by a ring after the last point; minY / maxY from
  the ys -/+ 1; no goal line), left / bottom titles with `kWeightTrendLeftReserved` /
  `BottomReserved`, height 120, `duration: Duration.zero` (the cursor must not lag the finger).
- cursor: `ExtraLinesData(extraLinesOnTop: false, verticalLines: [...])` at the cursor point's x
  (hairline, `AppColors.textMute`) and a third bar of ONE spot (`barWidth: 0`, a filled
  `AppColors.accent` dot, radius 5); neither when `cursorIndex < 0`.
- `LineTouchData(handleBuiltInTouches: false, touchCallback: ...)`:
  - `FlPanDownEvent`, `FlPanStartEvent`, `FlPanUpdateEvent`, `FlTapDownEvent`, `FlTapUpEvent`,
    `FlLongPressStart`, `FlLongPressMoveUpdate` with a non-null response:
    `onCursor(photoTimelineCursorAt(response.touchChartCoordinate.x, points))` when it differs
    from `cursorIndex`;
  - `FlTapUpEvent`, `FlPanEndEvent`, `FlPanCancelEvent`, `FlLongPressEnd`: `onRelease()`;
  - hover / enter / exit: nothing (the web app must not scrub on mouse-over).

### 3.3 The viewer

State gains `DateTime? _scrubDay` (the day of the point the finger chose; null = follow the
photo), `Timer? _settle`, and a cached graph. No index is stored.
- Graph cache: recomputed only when the `weighIns` or `photos` list object changes (both
  providers hand out a new list per change), never per pan update.
- Each build, after the shown photo is resolved: `cursor = _scrubDay != null ?
  photoTimelinePointOfDay(_scrubDay, points) : photoTimelinePointOfPhoto(photo.id, points)`.
  A weigh-in added, a granularity flip, a photo deleted or a refresh therefore cannot leave the
  cursor on another day than the one chosen, and without a scrub it cannot leave the shown photo.
- `onCursor(i)`: `_scrubDay = points[i].day`; (re)start `_settle` (120 ms): when it fires, or on
  `onRelease` (which cancels it and runs the same step at once), if the cursor's point has
  photos, `_selectedId = point.photoIds.last` and `_scrubDay = null` (the cursor is now the
  photo's own point, the same point). A point with no photo keeps the shown photo and the scrub
  day. A fast slide across many rings therefore starts a download only for the ring the finger
  rests on or lifts from.
- Next / back and `_closeOnce`: `_scrubDay = null`, `_settle` cancelled; `dispose` cancels it.
- If the shown photo vanishes while scrubbing, `photoTimelineIndexOf` picks its neighbour as
  today and `_scrubDay` stays (the finger's choice is a day, not a photo).
- `_photo`: while the bytes of a NEW path load, the last successfully shown bytes stay on screen
  (state `_lastBytes`, cleared on a failure, which shows slice 2b-i's failed state); the first
  load still shows the skeleton.
- Layout: the body stays a non-scrolling `Column`; the graph (and PR C's lines) are built only
  when the body is at least 520 logical px high (`LayoutBuilder`), so a landscape phone keeps
  slice 2b-i's layout instead of overflowing.

### 3.4 Tests and mutations (PR A)

1. `test/contracts/photo_timeline_graph_test.dart` (pure): points for daily / weekly / monthly
   graphs with a ring on a bucket, a free ring between two buckets and after the last, a photo
   before the first point (no point); strictly increasing x; under 2 buckets -> empty;
   `photoTimelineCursorAt` (exact, nearer each side, the midpoint tie, far before the first, far
   after the last, empty); `photoTimelinePointOfPhoto`; `photoTimelinePointOfDay` (exact, between
   two, tie, empty); `weightTrendPhotosOf` equals what Home built before (pinned by Home's
   existing card tests staying green).
2. `test/profile/photo_timeline_viewer_test.dart` (extended; finger positions computed as in
   `weight_trend_chart_markers_test.dart:192-240`, from `tester.getRect(find.byType(LineChart))`
   and the reserved sizes; a slide is `startGesture` + several `moveBy` + `up`):
   the graph appears with 2+ points and not with 1, and not on a 400 px high surface; the cursor
   starts on the opened photo's point; a slide across a 100-day gap moves the cursor at each
   step; resting 120 ms on a ringed point changes the photo, lifting on one changes it at once,
   crossing one without resting does not request its bytes (the fake source counts loads); a tap
   on a plain point moves the cursor and keeps the photo; a mouse hover does nothing (mouse
   `TestGesture`); next / back move the cursor to the photo's point; while a new photo loads the
   old image stays; **mid-scrub a weigh-in is added that flips daily to weekly: the cursor's day
   is unchanged**; **a photo is deleted while the cursor is on a plain point: cursor day
   unchanged, the neighbour photo shows**; a photo with no point shows no cursor; the slice 2b-i
   cases unchanged.

Mutations, each confirmed applied and red: nearest -> previous point; tie to the earlier point;
free rings left out of the points; hover accepted; release does not commit the photo; the settle
commits on a plain point (wrong photo or crash); settle removed (every crossed ring loads);
next / back keep the scrub day; cursor resolved by a remembered index instead of the day; old
image dropped while loading; the height threshold removed.

## 4. PR B: one Journey function

1. **The oracle first.** `test/contracts/journey_trajectory_test.dart` holds `_oldInline(entries,
   goal, target)`: the card's block from `weightEntries.length >= 2` on, copied VERBATIM,
   returning `(trajectoryText, etaText)`; the test's generator sorts the entries (as the card
   does) before calling it. A comment says it must never be edited to match the function.
2. **The function.** `journeyTrajectory({required String goal, required double target, required
   (DateTime, double) first, required (DateTime, double) last})` in `target_weight_check.dart`,
   returning `({String? trajectoryText, String? etaText})`: the same statements from `weeksDiff`
   on; `target <= 0` -> both null inside as well. The `length >= 2` check, `targetWeightKg ?? 0`
   and the card's `trajectoryText == null && targetWeight > 0` hint stay at the call site.
3. **The proof.** `journeyTrajectory` against `_oldInline` on
   (a) a table built from exactly representable numbers (weights on the .0 / .5 / .25 grid):
   lose moving right and the wrong way, build both ways, `general_fitness`, `'Not set'`, an empty
   goal, 3 days and 4 days apart, a flat series, a rate of EXACTLY 0.05 (80.0 -> 81.0 over 140
   days) and one just above, remaining exactly 0.5, 0.25 and 0.75, goal and target disagreeing,
   target 0, same-day ends;
   (b) a seeded sweep of 5,000 cases: goal from the stored values and odd strings; weights 30-200
   in 0.1 steps; 0 to 1,100 days apart; the target for half the cases `last + d` with `d` from
   {-0.75, -0.5, -0.25, 0, 0.25, 0.5, 0.75}, else uniform 30-200 or 0.
   Mutations of the FUNCTION, each alone, with the case that must redden named in the test:
   `weeksDiff > 0.5` -> `> 1.0` (sweep); `abs() > 0.05` -> `>= 0.05` (the table row; reported as
   table-only); `ceil` -> `round` (sweep); `contains('build')` -> `contains('gain')` (sweep); the
   `journeyEtaAllowed` call removed (sweep); `remaining.abs() > 0.5` removed (sweep, through the
   near-target share, and the table); `Lost` / `Gained` swapped (sweep). NOT mutated, with the
   reason in the plan and the test: `> 0.5` -> `>= 0.5` and `weeklyRate != 0` (equivalent:
   `inDays / 7.0` is never 0.5, and the rate is already above 0.05 in size).
4. **The card calls it** with the first and last of its existing raw list (commit 1). Pins: the
   card holds `journeyTrajectory(` and no `weeklyRate`; `projection_gate_single_source_test.dart`
   REPOINTED (the card must call `journeyTrajectory(`; the body of `journeyTrajectory` in
   `target_weight_check.dart` must call `journeyEtaAllowed(`).
5. **One weigh-in list (commit 2).** `journeyEndsOf(List<WeightEntryData> weighIns)` ->
   `({(DateTime, double) first, (DateTime, double) last})?` in `target_weight_check.dart`: the
   entries whose date parses with `DateTime.tryParse` (LOCAL, as the card parses today; not the
   UTC `weightTrendDay`), ordered by that parsed date (stable), first and last; null with fewer
   than two PARSEABLE entries. The card replaces its raw box loop by
   `journeyEndsOf(ref.watch(weightHistoryProvider))`: it gains the `'<anon>'` guard and a rebuild
   on a new weigh-in, and loses its direct Hive read (rule 4). Differences for the card, each a
   `journeyEndsOf` test case: a weight of 0 or less no longer becomes an end; a non-number weight
   or a non-String date no longer throws; a row carrying `weight_kg` under a key without the
   `weight_` prefix counts (as on Home and for the coach). For the rows the three writers produce
   (`weight_<IST date>`) the ends are the same (test: ISO day strings order as their dates).
6. Docs in the same PR: the two stale `reader_allow_files` entries and the `semantic:` text in
   `docs/sot_registry.yaml` (every cite of both files recomputed from anchors),
   `lib/features/profile/CLAUDE.md:53`, `lib/features/onboarding/CLAUDE.md:122` (function list).

## 5. PR C: the stats line, the read-out and the prediction

### 5.1 Stats (pure, `lib/features/profile/services/photo_timeline_stats.dart`)

```dart
({String dayKey, double weight})? photoTimelineWeighInAt(
    List<(String, double)> ins, DateTime day)   // the last weigh-in on or before `day`
String? photoTimelineStatsLine({required String goal, required double target,
    required List<(String, double)> ins, required DateTime day})
```
- `ins` = `weighIns([for e in weightHistory (e.date, e.weight)])`: one REAL weigh-in per day.
- `c = weightChangeOver(ins, ins.first.$1, <day as yyyy-MM-dd>, keyLength: 10)`: the app's one
  rule; null when fewer than two weigh-ins lie on or before the day (so: no line on the first
  weigh-in's day or earlier). `start = ins.first.$2`.
- **X of Y** when `goal` is `lose_fat` or `build_muscle` AND `goalTargetAgree(goal: goal,
  current: start, target: target)`: `total = roundChange(|start - target|)`, `done =
  roundChange(-c.change)` (lose) / `roundChange(c.change)` (gain), capped at `total`; used when
  `total >= 0.1 && done > 0`.
- **Otherwise** (any other goal, a goal and target that disagree, a missing target, or progress
  of zero or the wrong way): `'${weightChangeText(c.change)} since
  ${photoTimelineDateLabel(<first weigh-in day>)}'`.
- The start is the first real weigh-in and never moves when the graph's granularity changes;
  the number is the one `weightChangeOver` gives the coach for the same span (rule 25: the
  change is the pinned rule, reused; done-of-total is a display of the same change against the
  profile's target, stated by no coach text or server function; `coach-one-rule.md` gains no
  row because no tool or function directory changes).
- Strings through `ProgressPhotoCopy.viewerDoneOfTotal(done, total)`, `viewerChangeSince(change,
  date)`, `viewerCursorReadout(date, weight)`.

### 5.2 The viewer

- `statsDay` = the cursor point's `day` (PR A's resolved cursor); no cursor: no lines.
- Read-out (key `photo_viewer_cursor_readout`): shown only when the cursor's point does not hold
  the shown photo; `photoTimelineWeighInAt(ins, statsDay)` gives its weight (none: date only).
- Stats (key `photo_viewer_stats`): `photoTimelineStatsLine(goal:, target:, ins:, day:
  statsDay)` with `goal = profile['primary_goal'] ?? 'Not set'`, `target =
  profile['target_weight_kg'] ?? 0` from `userProfileProvider` (the defaults `userStatsProvider`
  uses, `profile_provider.dart:529`).
- Prediction (key `photo_viewer_prediction`): `journeyEndsOf(weightHistory)` ->
  `journeyTrajectory(...)`; only `etaText`, when not null. Never recomputed in the viewer.
- Known and accepted, stated for the founder: a photo taken on a day with no weigh-in shows the
  weight saved with it in the header, while its stats use the last weigh-in on or before that
  day; the two can differ when the saved weight was not a weigh-in.
- Copy: `lib/shared/widgets/wardroom/CLAUDE.md` read before writing the three literals;
  `AppTypography` / `AppColors` only.

### 5.3 Tests and mutations (PR C)

1. `test/contracts/photo_timeline_stats_test.dart` (pure; expectations from the floats with
   `roundChange`): lose 90 -> 82 at 86.8 (`3.2 of 8.0 kg done`); lose at 91 (`+1.0 kg since`,
   the wrong way); lose at exactly 90 on a later day (`0.0 kg since`); past the target (capped
   `8.0 of 8.0`); build 60 -> 65 at 62.04 (`2.0 of 5.0`); `lose_fat` with the target ABOVE the
   start and `build_muscle` with it BELOW (change line); `general_fitness`, `recomp`, an empty
   goal, target 0, start == target; the first weigh-in's day and an earlier day -> null; a day
   between two weigh-ins uses the earlier one; two rows on one day (the last wins); **a weekly
   fixture whose first week holds 90.0 and 89.0: the line still counts from 90.0**; the
   change-line format (U+2212, the date); `photoTimelineWeighInAt`.
2. Viewer tests: the three lines shown / hidden; the stats follow the cursor at each step of a
   slide; the read-out appears on a plain point and disappears on the photo's point; the
   prediction from an overridden profile and weigh-ins whose first two graph points differ from
   the history ends; a profile with no goal and no target.

Mutations, each confirmed applied and red: start = the first GRAPH point's y; `w` from the
point's y; lose / gain swapped; cap removed; `goalTargetAgree` gate removed; `done > 0` ->
`>= 0`; the first day gets a line; "on or before" -> "before"; the read-out shown on the photo's
own point; prediction from the graph's first and last points; missing target defaulted to
something other than 0.

## 6. Risks

| Risk | Cover |
|---|---|
| The Journey card's two lines change by the extraction | Frozen oracle + exact-number table + biased sweep; six mutants with a named reddening case; two equivalents declared. |
| The card's list change alters the ends | Pre-launch (testing accounts); differences enumerated, each a test; writer rows give the same ends. |
| Stats disagree with the weight on screen or move when the graph re-buckets | Real weigh-ins through `weightChangeOver`; the weekly-fixture test; the read-out line. |
| The cursor and the shown photo disagree after a rebuild | The cursor is derived (photo's point, or the scrubbed DAY); two rebuild-under-scrub tests. |
| The slide freezes between far-apart points | Cursor from `touchChartCoordinate.x`, nearest of all points; a stepped slide across a 100-day gap. |
| A fast slide downloads every crossed photo | 120 ms settle or release; the load-count test. |
| Mouse hover scrubs on the web | Event whitelist; mouse-hover test. |
| Overflow on a short screen | Height threshold; 400 px test. |

## 7. Docs

Per PR: `lib/features/profile/CLAUDE.md`, `docs/sot_registry.yaml` (`weight_logs` readers gain
the viewer in A/C and the Journey card through `weightHistoryProvider` in B),
`docs/naming_conventions.md`, `docs/architecture/functionality-flow.md`, the board and the
artifact. B also: `lib/features/onboarding/CLAUDE.md`.

## 8. Open points for round 2

1. Section 3.3: is there any state left where the cursor's day and the shown photo disagree, or
   where the settle timer fires after the route closed or the account changed?
2. Section 3.2: does `FlLongPressEnd` exist under that name in fl_chart 1.2.0, and does any
   listed "release" event fail to arrive (a pan that ends outside the widget)?
3. Section 5.1: is `weightChangeOver(ins, first, day, keyLength: 10)` used as its contract
   allows, and does it return the first-to-last change for every day after the first?
4. Section 4: is each named mutant reachable by its named case?
5. Anything that still contradicts D9 / D11 as worded on the board.

## 9. Round 1 findings and what was done

| # | Finding | Done |
|---|---|---|
| 1 (P1) | Stats from averaged points contradict the shown weight and move with the granularity | 5.1: real weigh-ins, `weightChangeOver`, first real weigh-in as the start |
| 2 (P1) | A stored cursor index goes stale | 3.3: `_scrubDay`, cursor derived each build; two tests |
| 3 (P2) | One mutant equivalent, two not reachable by the sweep | 4.3: list corrected, exact table rows, biased targets |
| 4 (P2) | PR B is `account` | Table at the top; B-pass + record |
| 5 (P2) | The card keeps a Hive read; differences understated; docs missed | 4.5, 4.6 |
| 6 (P2) | A second change-since-start rule | 5.1: the pinned rule reused |
| 7 (P2) | fl_chart: lines on top drawn three times, 150 ms animation, no clamp, downloads while scrubbing, short screens | 3.2, 3.3 |
| 8 (P2) | Tests that did not redden their mutants | 3.4, 5.3 |
| 9-10 (P3) | Memoize the graph; one photo conversion helper; onboarding CLAUDE.md | 3.1, 3.3, 4.6 |
| Size | PR 2 too big | Cut into A and C |

## 10. Round 2 (verdict: converged) and the amendments it leaves

Round 2 found no P0 / P1; seven P2 and five P3, all local. Each is binding on the build:

1. **Release commits only a scrub (3.3).** `onRelease` and the settle commit a photo only when
   `_scrubDay != null`. A tap on the shown photo's own point without a scrub changes nothing
   (back to an older photo of a ring, tap its point: the photo stays). Test + mutant "release
   commits without a scrub". The touch callback calls `onCursor` first, then `onRelease`;
   `onRelease` is idempotent (a tap sends PanDown, TapDown, TapUp, PanCancel; a long press sends
   PanCancel while the finger is still down, which commits early and is harmless).
2. **Closing (3.3).** `onCursor`, `onRelease` and the timer callback return at once when
   `_closing || !mounted`; the callback reads the cached graph and `_scrubDay` when it FIRES.
   `onCursor(i)` ignores `i < 0`. Test: the token flips mid-scrub, 120 ms pass, the photo is
   unchanged.
3. **Kept image (3.3).** The state keeps the last SHOWN photo as `(id, date label, bytes)`,
   assigned in the data branch, cleared in the failed branch and inside the existing token
   listener (no second `authUserIdTokenProvider` mention; the tripwire count stays 1). While a
   new path loads, the kept image is drawn under ITS OWN id and label; the `InteractiveViewer`
   is keyed by the drawn photo's id, so zoom never carries from one photo to the next. Tests:
   failure clears it; a token change clears it; zoom resets on a new photo. Mutants for each.
4. **Stats day (5.2).** `statsDay` = the shown photo's own `day` when `_scrubDay == null`, the
   cursor point's `day` while scrubbing. The read-out is shown whenever `statsDay != photo.day`.
   So the header and the stats always describe the same day unless the read-out names another.
   The read-out weight is the real weigh-in; the dot on an averaged graph sits at the mean.
5. **Guards (5.1).** Empty `ins` -> null (test). The day key is
   `day.toIso8601String().substring(0, 10)` of the UTC day, in one named helper. Section 1's
   sentence reads: no stats line when fewer than two weigh-ins lie on or before the day.
6. **Point of a day (3.1).** `PhotoTimelinePoint` carries `periodStart` and `periodEnd`
   (inclusive days; a daily point: its own day); `photoTimelinePointOfDay` prefers the point
   whose period contains the day, then the nearest.
7. **Order on screen:** photo; date and weight; read-out; stats; prediction; the graph last.
8. **`journeyEndsOf` (4.5):** ordering by parsed date with the list index as the tiebreak. The
   card becomes as fresh as `weightHistoryProvider` (it read Hive on every build before); stated
   in the PR's differences. The "not mutated" note also lists the `isNaN` / `isInfinite` guards
   and `totalChange < 0` vs `<= 0` (equivalent).
9. **Tests added to 3.4 / 5.3:** resting 120 ms on a plain point keeps the photo; scrub, then
   next: the cursor returns to the photo's point; a viewer test of the stats on a weekly point
   (not the point's y); a missing target with weigh-ins that would give a prediction under a
   non-zero default; the slice 2b-i viewer fixtures re-checked now that some draw a graph.
10. **Readings to confirm with the founder (board; not blocking):** the photo changes when the
    finger RESTS on or lifts from a photo point (120 ms), not on every point crossed in a fast
    slide; a lose / gain user with zero or wrong-way progress, or a target on the wrong side,
    sees the change line; "X of Y" counts from the first real weigh-in.

## 11. PR A as built

- Files: `services/photo_timeline_graph.dart`, `widgets/photo_timeline_graph_view.dart` (new);
  `screens/photo_timeline_viewer.dart`; `weightTrendPhotosOf` in
  `providers/photo_timeline_provider.dart` (Home card now calls it); `weightTrendPeriodOf` made
  public in `weight_trend_photo_markers.dart`.
- The event whitelist is the pure `photoTimelineTouchKind` (unit-tested for hover / enter / exit
  and each release event), besides the real mouse-hover widget test.
- Tests: `test/contracts/photo_timeline_graph_test.dart` (7), the group "the graph and the
  cursor" in `test/profile/photo_timeline_viewer_test.dart` (16; the file is 33).
- Mutations (each applied alone, the sources compared with a backup afterwards), 25: 23 red.
  Pure: nearest -> previous; cursor tie to the earlier; free rings left out; period containment
  removed; day tie to the earlier; month end wrong. Widget: hover accepted; release ignored.
  Viewer: commit on a plain point; settle removed; back / next keep the scrub day; a remembered
  index; the old image dropped; the height threshold removed; release commits without a scrub;
  the commit's closing guard removed; kept image not cleared on a failure / on a token change;
  one shared zoom key; the graph cache ignoring the weigh-ins / the photos (this one survived
  first: the deleted-photo test now also counts the rings). Survive ALONE, by design: "close
  does not cancel the timer" and "the cursor's closing guard removed"; each is covered by the
  commit's own closing guard (red), and all three removed together are red.
- Test-fixture note: in a daily graph every photo day is a point (a free ring), so the 100-day
  slide uses one photo.

## 12. PR B as built (PR 451, merged `801ee2cb9`)

- `journeyTrajectory` and `journeyEndsOf` in `lib/features/onboarding/target_weight_check.dart`;
  the card calls them on `ref.watch(weightHistoryProvider)`. The function and the list change
  landed as ONE commit (the plan had two).
- `test/contracts/journey_trajectory_test.dart`: the frozen oracle, a 22-row exact-number table,
  the seeded 5,000-case sweep (more than 2,500 trajectories, 278 ETAs), `journeyEndsOf` cases, a
  source pin of the card. 12 mutations red; 3 equivalent and green as declared (`weeksDiff >=
  0.5`, `weeklyRate != 0`, the third `movingRight` arm `<= 0.5`, which can never yield an ETA
  because the ETA also needs more than 0.5 kg remaining).
- B-pass `docs/reviews/68558375d-review.md`: 2 P3 (the gap scan now reads the moved body; the
  card's freshness equals the Home graph's, a recorded decision). Record
  `docs/plan-reviews/journey-trajectory.md`.

## 13. PR C as built

- `lib/features/profile/services/photo_timeline_stats.dart` (`photoTimelineWeighIns`,
  `photoTimelineWeighInAt`, `photoTimelineStatsLine`, `photoTimelineDayKey` through the shared
  `istDateStr`: the date-key gate refuses a hand-built key); three copy functions in
  `ProgressPhotoCopy`; the viewer's lines in the order read-out, stats, prediction, above the
  graph, drawn only when the graph is.
- `weightChangeOver(ins, first key, day key)` is the whole change rule; measuring from the
  SECOND weigh-in gives the same number (the first becomes the rule's anchor), so that mutant is
  equivalent and reported as such.
- Tests: `test/contracts/photo_timeline_stats_test.dart` (11), the group "the stats line and the
  read-out" in the viewer test (9; the file is 42). The viewer tests override
  `userProfileProvider`.
- Mutations, each alone, sources compared with a backup: 21, 20 red, 1 equivalent. Stats rule:
  lose / gain swapped; cap removed; `goalTargetAgree` gate removed; `done > 0` -> `>= 0`; "on or
  before" -> "before"; start = the second weigh-in; the empty guard removed. Viewer: the stats
  day always the cursor point's / always the photo's; the read-out on the photo's own point; the
  read-out weight from the drawn point; a missing target defaulting to 70; a missing goal
  defaulting to Cut (survived first: the no-goal test now also sets a target); the lines without
  the graph; a stale weigh-in cache. Prediction: from the graph's end points; the "Lost" line
  instead of the ETA; without the graph; following the cursor day; hidden.
- B-pass `docs/reviews/804ea9cbb-review.md`: 1 P3, fixed (the viewer type-checks `primary_goal` /
  `target_weight_kg` instead of casting; a wrongly typed stored value reads as none). Record
  `docs/plan-reviews/weight-photo-viewer-stats.md`.
