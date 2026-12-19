# Weight photo timeline, slices 2b + 1b: photo markers, the photo viewer, and the on-device photo store

Programme board: `docs/plans/weight-photo-timeline.md`, decisions **D3, D8, D9, D10, D11, D12**.
This is ONE plan for two landings, designed together so the viewer's photo read path and the
on-device store share one seam, and built as two PRs (root CLAUDE.md 4.12.1: ship the smallest
converged piece):

| Landing | What | Paths | Tier / blast radius |
|---|---|---|---|
| **A** (slice 2b) | Gold markers on the Home weight graph, the photo viewer, photo bytes in MEMORY only (needs a connection) | `lib/features/profile/**`, `lib/features/home/**`, `lib/shared/widgets/**` | M, `feature` |
| **B** (slice 1b) | The on-device photo file store behind the same seam (fast, offline), files deleted on every path that ends a session | + `lib/features/auth/providers/auth_provider.dart`, `lib/main.dart`, `delete_account_screen.dart` | L (auth), `account`: plan-review record, B-pass |

Landing A is specified in full here and is what the reviewers are asked to converge. Landing B's
design is section 8: its hazards are named so that A's seam is right, and B gets its own two
review rounds on its section before it is built (it is the part that failed two rounds in
slice 1).

Execution mode: **inline**, one worktree per landing (`weight-photo-markers`, then
`weight-photo-store`). Not a bug fix: no diagnose doc.

## 1. What the user sees (Landing A)

**Home, WEIGHT TREND card**
- Every drawn point whose period holds a photo gets a gold ring (dark centre, Campaign Gold
  stroke, larger than the plain dot). A photo taken on a day, week or month with no drawn point
  gets its own gold ring at the photo's date, at the weight saved with the photo (D12); when no
  weight was saved with it, on the line at that date.
- Tapping ON a gold ring (within a finger's width of it, in both directions) opens the viewer on
  that ring's LATEST photo (D8, D10). A tap anywhere else behaves as today (the tooltip). No
  finger-slide behaviour on Home.
- No photos: the card is exactly as slice 2a left it.

**The viewer (full screen, opened from a gold ring)**
- Top: the photo (pinch to zoom), its date (`7 Dec 2026`) and the weight logged that IST day
  (D9); when there was no weigh-in that day, the weight saved with the photo; with neither, no
  weight line.
- A counter `1 of N` while the shown photo belongs to a group of more than one (1 = the latest):
  the group is the photos of the ring that was tapped on Home, and after the user moves outside
  it, the photos of the viewer graph's ring that holds the shown photo. Next / back step through
  ALL photos in date order (so "week by week" for a weekly check-in), crossing groups; close
  returns to Home.
- Stats line for the selected graph point (D9, D11):
  - a lose or gain goal whose target is on the right side of the start: `3.2 of 8.0 kg done`;
  - otherwise (no such goal, no target, or no progress yet) the change since the start:
    `-1.4 kg since 12 Oct 2026`.
- Prediction line (D9): the Profile Journey card's `At this rate: ~6 weeks to goal`, from the
  SAME function (4.4), when that function returns one. It describes today, so it does not change
  as the finger moves. The Journey card's other line ("Lost 3.2kg in 8 weeks") is NOT shown in
  the viewer.
- Bottom: the weight graph over the whole history with gold rings. Tap or slide a finger along
  it: the cursor follows the finger to the nearest graph point at every position (also between
  far-apart points), the stats line follows the cursor, and the photo changes when the cursor
  reaches a point that has a photo (D9). The cursor is drawn by the viewer itself (a vertical
  line and a filled ring) and stays after the finger lifts.
- States: photo loading (skeleton), failed or offline (`Could not load this photo` + RETRY; the
  date, weight, stats and graph still work since they are local). If the account changes or the
  user signs out while the viewer is open, it closes itself.

## 2. Ground truth (base: `main` after PR 447)

- `lib/shared/widgets/weight_trend_chart.dart`: pure `weightTrendWindow`,
  `weightTrendGranularityFor`, `WeightTrendBucket {periodStart, at, weight, count}`,
  `weightTrendBuckets`, `weightTrendPlot` (averaged only with >= 4 buckets), `weightTrendDay`
  (UTC calendar day), caption / tooltip text. Spot index == bucket index. Dots are hidden above
  30 spots (`show: spots.length <= 30`). The only touch config is the tooltip; no
  `touchCallback` exists anywhere in `lib/`.
- fl_chart 1.2.0 (read in the package source): `LineTouchData(touchCallback: (FlTouchEvent,
  LineTouchResponse?))`, `LineTouchResponse.lineBarSpots` (`TouchLineBarSpot` with `barIndex`,
  `spotIndex`, `distance`), events `FlTapUpEvent`, `FlPanUpdateEvent`, `FlPanDownEvent`,
  `FlLongPressMoveUpdate` etc.; the default distance is on the x axis, threshold 10 px.
- Home: `home_screen.dart` `_buildWeightSparkline` passes `weightHistoryProvider` entries and
  `target_weight_kg`; a full-screen precedent is `Navigator.push(MaterialPageRoute(
  fullscreenDialog: true))` (promotion celebration).
- Photos: `ProgressPhotoIndex` (`lib/features/profile/services/progress_photo_index.dart`),
  userBox key `progress_photo_index`, rows `{id, storage_path, body_area, taken_at (UTC wire),
  weight_kg_at_time (nullable), created_at}`, newest first, at most 400, `revision` notifier.
  `ProgressPhotoRepository.refreshIndex()` is called when the weight sheet opens and after a
  check-in flow; nothing calls it at Home build. Bucket `progress-photos` is private; a file is
  `'$userId/<taken-at>_<area>.<jpg|png|webp>'`, picked at max 2048 px, quality 85. Nothing in
  `lib/` downloads a storage object today (`.download(` has no hit); the gallery uses
  `Image.network` on 1-hour signed URLs. No full-screen photo viewer exists for progress photos.
- Prediction: the Journey card computes its line inline in
  `lib/features/profile/screens/profile/journey_timeline.dart:34-62` (first and last of ALL
  weigh-ins read raw from `healthBox`, `weeksDiff > 0.5`, `|weeklyRate| > 0.05`, its own
  `movingRight`, `journeyEtaAllowed`). A second, different inline copy is the Reports callout
  (`weight_projection_callout.dart:183-193`, via `projectionCalloutKind`). The founder pointed at
  the Profile screen's line for the viewer (2026-12-06), so the Journey rule is the one reused.
- No stored start weight and no "X of Y kg done" exists. `lib/core/utils/weight_change.dart`
  (`weightChangeOver`, `weightChangeText`, `weightChangeLine`) is the app's weight-change wording
  and is pinned to the coach's `getProgressSummary` (rule 25).
- Weigh-ins: `weightHistoryProvider` (`weightEntriesOf`, oldest first, token-gated). Profile:
  `primary_goal`, `target_weight_kg`.

## 3. Design, Landing A: the pure rules

New file `lib/shared/widgets/weight_trend_photo_markers.dart` (pure, top-level; the chart file
stays the home of the bucket rules).

```dart
/// A photo as the graph needs it.
class WeightTrendPhoto {
  final String id;
  final DateTime day;      // UTC calendar day of the IST date of taken_at
  final double? weightKg;  // the weight saved with the photo (may be null)
}

/// One gold ring.
class WeightTrendMarker {
  final double x;            // days since the first drawn bucket's `at` (can be < 0 on All)
  final double y;
  final int? bucketIndex;    // the drawn point it sits on; null for a ring between points
  final List<String> photoIds; // oldest first; `.last` is the one a tap opens
}

List<WeightTrendMarker> weightTrendMarkers(
    List<WeightTrendBucket> buckets, WeightTrendGranularity effective,
    List<WeightTrendPhoto> photos, {required bool extendBeforeFirst})
```

- `effective` is `weightTrendPlot(...).granularity` (what is DRAWN), never the requested one.
- **A photo's day:** `parseStorageInstant(taken_at)` (the repository's parser: a value with no
  offset is UTC), then `istDateStr`, then `weightTrendDay`: the same day key the weigh-ins use.
- **Period of a bucket:** daily = its day; weekly = `periodStart .. periodStart + 6 days`;
  monthly = the calendar month of `periodStart`. A photo whose day falls in a drawn bucket's
  period joins THAT bucket's marker (x, y = the bucket's own spot, so a Monday photo in a week
  whose last weigh-in was Wednesday sits at Wednesday's x).
- **A photo in no drawn bucket's period** gets a free marker (`bucketIndex == null`) at x = its
  day. Free photos of one period share one marker at the LATEST photo day of that period (daily:
  the day itself). y (D12) = the weight saved with the marker's latest photo that has one; when
  none of them has a saved weight: the straight-line interpolation between the drawn points
  around x, the last point's weight after the last point, the first point's weight before the
  first. Before the first drawn point a free marker is dropped unless `extendBeforeFirst`
  (the `All` chip and the viewer graph).
  - The line is drawn curved (`curveSmoothness 0.2`), so an interpolated ring can sit a hair off
    the path; accepted and stated (a ring with a saved weight is at that weight by D12 anyway).
- Output sorted by x, strictly increasing (a bucket's `at` lies inside its own period and a free
  marker belongs to a period with no bucket). Fewer than 2 buckets: no markers.
- **Axes:** `minX = min(0, first marker x)`, `maxX = max(last bucket x, last marker x)` with the
  existing `<= 0 -> 1` fallback applied after; the bottom label interval uses `maxX - minX`;
  `minY` / `maxY` include every marker's y (a saved weight can lie outside the line's range).

**Drawing.** `WeightTrendChart` gains `photos` (default empty) and `onPhotoMarkerTap`
(`void Function(WeightTrendMarker)?`). Markers are a SECOND `LineChartBarData` (`show: true`,
transparent colour, `barWidth: 0`, its own `dotData` always shown: radius 6, fill `AppColors.bg`,
stroke `AppColors.accent` 2.5), built ONLY when the marker list is non-empty, so they do not
depend on the 30-spot rule and do not change bar 0's spot indexes. `getTooltipItems` returns one
entry per touched spot with `null` for `barIndex != 0`, and `getTouchedSpotIndicator` is
overridden to return no indicator for bar 1 (the `pr_trend_sheet.dart` precedent for both).

**Tap (Home).** `touchCallback` (with `handleBuiltInTouches: true` the library calls it first for
every event, then manages its tooltips): on `FlTapUpEvent` only, convert the tap's
`touchChartCoordinate` and each marker to pixels with the plot size (a `LayoutBuilder` around the
chart; plot width = width - 34 reserved left, plot height = height - 20 reserved bottom) and call
`onPhotoMarkerTap` for the nearest marker within `kWeightTrendMarkerHitRadiusPx` = 22 px in 2D;
no marker within it: nothing (the tooltip behaves as today). The rule is the pure
`weightTrendMarkerHit(touch, markers, {xPerPx, yPerPx})`. It does NOT read `lineBarSpots` (that
list is x-distance only, 10 px, and would fire for a tap far above or below a ring).
With no markers the `LineChartData` is the slice 2a one: one bar, no callback, same axes.

## 4. Design, Landing A: the viewer

### 4.1 Data
`lib/features/profile/providers/photo_timeline_provider.dart`:
`photoTimelineProvider` -> `List<PhotoTimelineEntry {id, storagePath, day, istDate, weightKg?}>`,
oldest first, from `ProgressPhotoIndex.read()`. Same guard chain as `photoCheckInProvider`: watch
`authUserIdTokenProvider`, return empty on `'<anon>'`, watch the restore tick, listen to
`ProgressPhotoIndex.revision` and `ref.invalidateSelf()`. Rows with an unreadable `taken_at` or
an empty `storage_path` are skipped.

**Index refresh without a loop.** A refresh ALWAYS bumps `revision`, so a refresh started from a
provider build that listens to `revision` would loop. The trigger is therefore not in any
`build`: `ProgressPhotoRepository.refreshIndexOncePerOwner()` keeps ONE static owner id for which
a refresh has completed and written (or is in flight); a call for that owner is a no-op. It marks
the owner done only when the refresh resolved the Hive owner and `recordRefreshed` returned true
(`_refreshIndexFor` returns that bool); a refresh that was skipped (owner not open yet, or the
revision rule) leaves it unmarked so the next call retries. A different owner replaces the mark
(A -> B -> A refreshes again). Home calls it from `_HomeScreenState.initState` (home_screen.dart:78) and from a new
`ref.listen(authUserIdTokenProvider, ...)` in that state's `build` (Home has no token listener
today; a listener callback is not a build, so it cannot loop), unawaited, best effort,
Hive-first: nothing waits on it.

### 4.2 Photo bytes: the seam Landing B plugs into
- `ProgressPhotoRepository.downloadObject(String path)` -> `Future<Uint8List?>`:
  `storage.from('progress-photos').download(path)` (storage_client 2.8.0, same on web) with its
  own `progressPhotoDownloadTimeout` = 30 s (the 10 s row-read timeout is too short for a 2048 px
  photo on mobile data), every failure -> null, debug-only log without the path, test seam
  `debugDownloadOverride`. All Supabase calls stay in the repository (rule 4).
- `lib/features/profile/services/progress_photo_bytes.dart`:
  ```dart
  abstract class ProgressPhotoBytesSource {
    Future<Uint8List?> load(String ownerAtStart, String storagePath);
  }
  ```
  `MemoryProgressPhotoBytes` (Landing A): an LRU of at most 8 photos and an in-flight map, both
  INSTANCE state; a miss calls `downloadObject`.
- **Owner rule:** `load` returns null unless `storagePath` starts with `'$ownerAtStart/'` AND
  `HiveUserSession.currentOwnerFullId == ownerAtStart` both before the download and when the
  bytes arrive (nothing is cached otherwise).
- `progressPhotoBytesSourceProvider` (a plain `Provider`) watches `authUserIdTokenProvider`,
  creates a fresh instance per token and clears the old one in `ref.onDispose`.
  `progressPhotoBytesProvider` (`FutureProvider.autoDispose.family<Uint8List?, String>` on the
  storage path) watches the token and the source provider. A path of another account can never
  resolve (prefix rule). Nothing is written to disk in Landing A; no `dart:io`.

### 4.3 Stats line (pure, `lib/features/profile/services/photo_timeline_stats.dart`)
`photoTimelineStatsLine({goal, target, startWeight, startDay, pointWeight})`:
- `startWeight` / `startDay` = the first weigh-in of `weightHistoryProvider`; none -> null.
- **X of Y** only when `goal` is `lose_fat` or `build_muscle` AND
  `goalTargetAgree(goal: goal, current: startWeight, target: target)` (the ONE direction rule,
  `target_weight_check.dart`, here judged at the START: is the target on the goal's side of where
  the user began). `total = roundChange(|startWeight - target|)`,
  `done = roundChange(startWeight - pointWeight)` (lose) or the reverse (gain), capped at
  `total`. Shown when `total >= 0.1` and `done > 0`: `'${done.toStringAsFixed(1)} of
  ${total.toStringAsFixed(1)} kg done'`.
- **Otherwise** `'${weightChangeText(pointWeight - startWeight)} since <d MMM yyyy of startDay>'`:
  the app's change wording and rounding (`weightChangeText`, `roundChange`, U+2212 minus), with
  the viewer's date format. This is a NEW subtraction (a drawn point minus the first weigh-in),
  not `weightChangeOver`; `weightChangeLine` is not used or changed (the coach snapshot and the
  pattern detector print it with an ISO date).
- Rule 25: `docs/architecture/coach-one-rule.md` has no row that states a done-of-total or an
  ETA; no coach text changes, no row is added.
- Goal and target come from `userProfileProvider` (not a new `UserRepository.getProfile()` read
  in a widget).

### 4.4 Prediction: one function, the Journey card repointed
Order of work, so the claim "unchanged" is proven and not assumed:
1. **Characterize first:** `test/profile/journey_trajectory_characterization_test.dart`, a widget
   test of the real Journey card over real Hive weigh-ins (lose moving right / wrong way, build,
   maintain, under half a week, flat, target reached, goal and target disagreeing), asserting the
   two lines it prints today. It is written and green BEFORE the code moves.
2. **Extract** the inline computation unchanged into the pure
   `journeyTrajectory({goal, target, first, last})` (`first` / `last` are `(DateTime, double)`)
   in `target_weight_check.dart`, returning `({String? trajectoryText, String? etaText})`. The
   characterization test stays green untouched. Pins: `projection_gate_single_source_test.dart`
   requires the literal `journeyEtaAllowed(` inside `journey_timeline.dart`; it is REPOINTED to
   `journeyTrajectory(` there plus a pin that `journeyTrajectory` calls `journeyEtaAllowed`.
   Registry line ranges citing `journey_timeline.dart` are recomputed from anchors.
3. **One weigh-in list (a deliberate change, its own test):** the Journey card's raw `healthBox`
   loop is replaced by `weightEntriesOf(healthBox.toMap())`, the list the viewer and Home read.
   Differences this makes, each a case in the test: a row with a weight of 0 or less is ignored
   (today it can become the first or last value), and a same-day pair has a defined later row.
   The characterization cases (clean data) stay green.
The viewer calls `journeyTrajectory` with the first and last of `weightHistoryProvider` and shows
only `etaText`. The Reports callout is not touched and not reused. The `inDays` step on parsed
local midnights is inherited unchanged.

### 4.5 The screen
`lib/features/profile/screens/photo_timeline_viewer.dart`
(`PhotoTimelineViewer({required String initialPhotoId, required List<String> initialGroup})`),
pushed by Home with `Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true))` from
`onPhotoMarkerTap`: `initialPhotoId = marker.photoIds.last`, `initialGroup = marker.photoIds`.
- State (local): `selectedPhotoId`, `group`, `cursor`. The viewer graph:
  `weightTrendWindow(entries, null)`, `weightTrendPlot(.., weightTrendGranularityFor('All', all))`,
  `weightTrendMarkers(.., extendBeforeFirst: true)`.
- **Cursor:** `handleBuiltInTouches: false`; `touchCallback` on every event that carries a
  response reads `touchChartCoordinate.x` (present even when no spot is within the library's
  10 px threshold) and the pure `photoTimelineCursorAt(x, buckets, markers)` returns the nearest
  bucket or free marker by x. The stats line uses the cursor's weight (bucket weight, or the
  free marker's y). If the cursor is a marker or a bucket with one, `selectedPhotoId` becomes its
  LATEST photo. The cursor is drawn with `extraLinesData.verticalLines` and a filled gold ring.
- **Group / counter:** when `selectedPhotoId` changes: if it is in `group`, keep `group`; else
  `group` = the photo ids of the viewer marker that holds it. Counter `k of N` (k = 1 for the
  latest) when `group.length > 1`. So a Home weekly ring with 3 photos opens "1 of 3" even when
  the viewer graph is monthly.
- Next / back: the photo list in date order; selecting a photo moves the cursor to its marker.
- A `selectedPhotoId` that is no longer in the list (deleted, refresh) falls to the nearest
  photo by date; an empty list pops the viewer. `ref.listen(authUserIdTokenProvider)` pops it on
  any change (the `move_meal_sheet.dart` precedent).
- Wardroom: dark theme, DM Sans through `AppTypography`, gold accent, copy literals in
  `lib/core/copy/progress_photo_copy.dart`; semantics labels on next / back / close; the photo in
  `InteractiveViewer` + `Image.memory`. Everything but the bytes is local and never waits.

## 5. Risks (Landing A)

| Risk | Cover |
|---|---|
| A photo of another account shown after an account switch | Owner rule (prefix + still-current, before and after the download), a fresh bytes source per token, `photoTimelineProvider` empty on `'<anon>'`, the viewer pops on a token change; a test for each. |
| A tap near a ring's x but far above it opens the viewer | 2D pixel hit rule (22 px), not `lineBarSpots`; pure test + one real `tester.tapAt` on a ring and one above it. |
| The slide freezes between far-apart points | Cursor from `touchChartCoordinate.x`; pure test + a real drag across a gap. |
| The index refresh loops through `revision` | Trigger outside every `build`, one static owner mark; test counts the row reads across revision bumps. |
| "1 of N" disagrees with the ring tapped on Home | The Home ring's ids are the first group; test with a weekly Home ring and a monthly viewer graph. |
| Markers change the slice 2a chart for users with no photos | No second bar, no callback, same axes when the marker list is empty; test compares bars, axes and `lineTouchData.touchCallback == null`. |
| Bar 1 breaks the tooltip index rule or draws an indicator | null tooltip item and no indicator for bar 1; test through `getTooltipItems` / `getTouchedSpotIndicator`. |
| Marker membership off by one at a week / month edge or by the device zone | Pure table on UTC days incl. an offset-less `taken_at` and 18:45 UTC (00:15 IST next day). |
| A ring outside the axes | minX / maxX / minY / maxY include markers; test. |
| A slow photo download | 30 s download timeout, skeleton + retry, LRU of 8; Landing B stores them. |
| The Journey card changes by the extraction | Characterization test written first and never edited; the list change is separate with its own cases. |

## 6. Tests (Landing A)

1. `test/contracts/weight_trend_photo_markers_test.dart` (pure): membership per granularity
   (Sunday photo vs the Monday bucket; a Monday photo in a bucket whose `at` is Wednesday -> x of
   Wednesday; 31 Jan vs Feb); several photos in one bucket -> one marker, ids oldest first; a
   free marker: saved weight as y, the LATEST saved weight of a shared period, interpolated y
   (hand-computed) with no saved weight, after the last point, before the first with and without
   `extendBeforeFirst`; strictly increasing x; 0 / 1 buckets -> none; the effective granularity
   is used; the IST day of 18:45 UTC and of an offset-less value; `weightTrendMarkerHit`: on the
   ring, 21 / 23 px away, far above at the same x, nearest of two.
2. `test/widgets/weight_trend_chart_markers_test.dart` (real widget): no photos -> one bar, the
   slice 2a spots and axes, no callback; photos that yield no marker -> the same; photos -> a
   second bar with the marker spots, its dots shown above 30 points; axes widened by a marker
   after the last point, before the first on `All`, and by a saved weight above the line;
   `getTooltipItems` null for bar 1 and unchanged for bar 0; no indicator for bar 1; a REAL
   `tester.tapAt` on a ring calls `onPhotoMarkerTap` with that marker; a real tap above it and on
   a plain point does not.
3. `test/contracts/photo_timeline_provider_behavioral_test.dart` (real Hive): rows -> entries
   oldest first with the IST day, bad rows skipped, rebuild on `revision`, empty on `'<anon>'`;
   `refreshIndexOncePerOwner`: one row read across three calls and a revision bump, a skipped
   refresh retried, a second owner refreshed, A -> B -> A; + the provider's case and count in
   `signed_out_provider_rebuild_behavioral_test.dart` (the viewer and the bytes providers get
   their `_kTokenWatchSites` entries; the family provider is exercised by test 6).
4. `test/contracts/photo_timeline_stats_test.dart` (pure): lose and gain X of Y, the cap, the
   rounding at x.x5, no progress yet -> change line, `general_fitness`, no target, target on the
   wrong side of the start, the change-line format (sign, date), no weigh-ins.
5. `test/profile/journey_trajectory_characterization_test.dart` (4.4 step 1),
   `test/contracts/journey_trajectory_test.dart` (the pure function and the list-change cases),
   the repointed pin.
6. `test/contracts/progress_photo_bytes_owner_test.dart`: wrong prefix refused with no download;
   owner changed while loading -> null and nothing cached; one download for two concurrent
   loads; the LRU bound (a 9th photo evicts the least recent); a new token -> a new source and
   the old cache cleared; `downloadObject` failure / timeout -> null.
7. `test/profile/photo_timeline_viewer_test.dart` (widget, bytes source overridden): opens on the
   given photo with its date; the weight line order (that day's weigh-in, then the saved weight,
   then none); `1 of 3` from a Home group while the viewer graph is monthly, and the group
   switching after stepping outside it; next / back / close; `photoTimelineCursorAt` (pure) and
   a real drag across a 100-day gap moving the stats; the photo changing on reaching a ring;
   loading, failure + retry; pops on a token change; a deleted selected photo.
8. `test/home/home_photo_marker_opens_viewer_test.dart`: a marker tap pushes the viewer with
   `photoIds.last` and the marker's ids.

Mutations (rule 21), each confirmed applied and red: period end `+6` -> `+7`; membership by `at`
instead of the period; requested instead of effective granularity; saved weight ignored for a
free ring; interpolation -> the previous point's weight; axes not widened; the hit rule x-only;
the hit radius doubled; the no-marker guard removed; tooltip null-for-bar-1 removed; `.last` ->
`.first` at the Home push; the refresh-once mark removed; the mark set before the refresh
completes; the owner prefix check removed; each still-current check removed; the LRU bound
removed; the stats cap removed; lose / gain swapped; `goalTargetAgree` gate removed; the cursor
nearest rule -> the previous point; the group rule dropped (always the viewer marker); the
token pop removed; `'<anon>'` guard removed.

## 7. Docs (Landing A)

`lib/features/home/CLAUDE.md` (layout row 7, `weight_logs` row), `lib/features/profile/CLAUDE.md`
(viewer, provider, bytes seam, stats, Journey function), `docs/sot_registry.yaml` (readers of
`progress_photo_index`: `photoTimelineProvider`; line ranges recomputed from anchors),
`docs/naming_conventions.md` (glossary: "photo marker", "photo timeline viewer"),
`docs/architecture/functionality-flow.md` (Home row), the programme board and the artifact.

## 8. Landing B design (slice 1b): the on-device store

Reviewed here only for whether Landing A's seam is right; B gets its own two rounds.

- `FileProgressPhotoBytes implements ProgressPhotoBytesSource` (native only; web keeps the
  network source): directory `<application support>/progress_photos/<userId>/`, one file per
  photo named by a hash of `storage_path` + its extension, written to a temp name then renamed;
  `load` = memory -> file -> network (then write). Read only from the CURRENT owner's directory.
- **Own files, own deletion:** no `flutter_cache_manager` (its `emptyCache()` leaves the files).
  `wipe(ownerOrAll)` deletes the directory recursively and a test lists the directory after.
- **Every path that ends a session** (the research found `releaseDeviceSessionIdentity()` is
  identity-only and is NOT on every wipe path): a gated step in `AuthNotifier._teardown` (joined
  to `_stepMayRun`, so a teardown that outlived its ceiling cannot delete a NEW sign-in's files;
  it deletes only the directory of the owner captured when the teardown began), the
  delete-account path, the interrupted-logout completion and the ownership-exception handler in
  `main.dart`, the cross-account clear in `_ensureLocalUser`.
- **Backstop that does not depend on listing those paths:** when a session opens for user U,
  every sibling directory that is not U's is deleted; at start-up with no signed-in user the
  whole `progress_photos/` directory is deleted.
- Deleting a photo (`delete`, and a refresh that no longer lists it) removes its file.
- Full-size files (the founder was told on 2026-12-06 that the store holds the full photo, not a
  thumbnail), under a size cap with oldest-first eviction; the cap is set from measured file
  sizes in B's own plan. Kill switch per root CLAUDE.md 4.6 (the auth path),
  default OFF until verified, the network source reachable when OFF.
- Pins to repoint: `signout_unbinds_sdk_identity_test.dart`,
  `signout_late_teardown_gate_behavioral_test.dart`.

## 9. Open points for round 2

1. Section 3: the 2D hit rule needs the plot's pixel size. Are the reserved sizes (34 left, 20
   bottom) the whole difference between the widget and the plot area in fl_chart 1.2.0, and is
   `touchChartCoordinate` in data coordinates for a `FlTapUpEvent`?
2. Section 4.5: with `handleBuiltInTouches: false`, which events reach `touchCallback` during a
   horizontal drag inside a vertically scrolling page, and is `touchChartCoordinate` non-null
   for them?
3. Section 4.1: any path where `refreshIndexOncePerOwner` never marks and so refreshes on every
   Home `initState` (cost), or marks wrongly?
4. Section 4.4 step 3: every reader that depended on the Journey card's raw read.
5. Anything in sections 1-7 that still contradicts D8-D12 as worded on the board.

## 10. Round 1 (2026-12-06, verdict: NOT converged, 4 P1) and what changed

- P1 Home tap by `lineBarSpots` is x-only and fires far from the ring: a 2D pixel hit rule on
  `touchChartCoordinate` (section 3).
- P1 the viewer slide froze between far-apart points and had no lasting selection mark: cursor
  from `touchChartCoordinate.x`, own cursor drawing, built-in touches off (4.5).
- P1 `refreshIndex()` from a provider build loops through `revision`: a once-per-owner trigger
  outside every build, marked only after a completed write (4.1).
- P1 the counter's period differed from the tapped Home ring: the Home ring's ids are the first
  group (4.5).
- P2 D12 / D9 were deviated from: now as worded. The ring is at the weight saved with the photo
  (on the line only when none was saved); the viewer's weight is the weigh-in logged that day,
  then the saved weight.
- P2 `weightChangeLine` prints an ISO date and is not a (start, point) rule: `weightChangeText`
  + the viewer's date; stated as a new subtraction (4.3). The viewer does not show
  `trajectoryText`.
- P2 the goal direction test was a second copy: `goalTargetAgree` judged at the start (4.3).
- P2 "byte-identical" was unsupported (no behavioural Journey test exists): characterization
  first, then extraction, then the list change as its own tested step (4.4).
- P2 no rule for an account switch while the viewer is open: it pops (4.5).
- P2 Supabase call outside the repository with a 10 s timeout: `downloadObject` in the
  repository, 30 s (4.2).
- P2 test gaps: tests 2, 3, 7, 8 and the mutation list (section 6).
- P3: `parseStorageInstant`; bar 1 only with markers; a ring distinct from the gold dots;
  no indicator for bar 1; Landing B must settle full-size files against a size cap (section 8).

## 11. Round 2 (2026-12-06, verdict: NOT converged, 2 P1) and the split

Two rounds in a row found new material defects, so the unit was split (root CLAUDE.md 4.12.1):
- **2b-i** (rings on Home + a viewer with photo, date, weight, counter, next / back / close):
  `docs/plans/weight-photo-markers.md`, which is now the plan of record for sections 1, 3, 4.1,
  4.2 here. Where the two files differ, that file wins.
- **2b-ii** (this file's 4.3, 4.4, 4.5 graph / cursor, stats, prediction) and **1b** (section 8)
  are planned again, with their own rounds, after 2b-i lands. Round 2 inputs they must take:
  - P1 the Journey card cannot be mounted in a test (private extension in a `part` of the Profile
    screen): prove the extraction with a differential oracle (the current inline block copied
    verbatim into the test, compared with `journeyTrajectory` over a table and a seeded sweep),
    then swap the list to `weightEntriesOf` as its own step. The raw read and `weightEntriesOf`
    also differ on the key prefix, unparseable dates, sort key and a non-number weight; a
    same-day pair cannot occur among `weight_<date>` keys.
  - P2 cursor events: whitelist pan / tap / long-press events, ignore hover (web) and null
    responses; a drag that drifts vertically is taken by a scrolling parent.
  - P2 a negative x axis needs `baselineX: minX` and an interval over `maxX - minX`.
  - P2 the stats line at the first point: an averaged first point differs from the raw first
    weigh-in; define the start (first bucket, or no line for the bucket holding the start day).
  - P2 float rounding expectations; copy literals in `progress_photo_copy.dart`.
  - The refresh mark's home (2b-i: in the wiped `userBox`) is what the device store's wipe paths
    rely on.

