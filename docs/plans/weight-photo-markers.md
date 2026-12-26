# Weight photo timeline, slice 2b-i: gold photo rings on the Home graph and the photo viewer

Programme board: `docs/plans/weight-photo-timeline.md`, decisions **D8, D10, D12** and the photo /
date / weight part of **D9**.

**Why this is a smaller unit.** `docs/plans/weight-photo-viewer.md` (rings + full viewer + Journey
refactor + device store) went through two review rounds, both NOT converged (4 P1, then 2 P1).
Root CLAUDE.md 4.12.1: split and ship the smallest converged piece. The cut, as round 2
recommended:

| Unit | What | Plan |
|---|---|---|
| **2b-i (this plan)** | Rings on the Home graph, tap opens a viewer that shows the photo, its date and weight, a counter, next / back / close; photo bytes from the network, held in memory | this file |
| 2b-ii | The viewer's bottom graph with tap and finger-slide, the stats line, the prediction line (the Journey rule extracted into one function) | `weight-photo-viewer.md` sections 4.3-4.5, its own rounds |
| 1b | The on-device photo store behind the bytes seam | `weight-photo-viewer.md` section 8, its own rounds |

Every finding of the two rounds that touches this unit is folded in below (section 8 lists them).
Tier **M**, blast radius `feature` (`lib/features/profile/**`, `lib/features/home/**`,
`lib/shared/widgets/**`, `lib/core/copy/**` measured at build). Execution mode: **inline**,
worktree `weight-photo-markers`. Not a bug fix: no diagnose doc.

## 1. What the user sees

**Home, WEIGHT TREND card**
- Every drawn point whose period holds a photo gets a gold ring (dark centre, Campaign Gold
  stroke, larger than the plain dot).
- A photo taken in a day, week or month that has no drawn point gets its own ring at the photo's
  date, at the weight saved with the photo (D12); when no weight was saved with it, on the
  straight line between the neighbouring points.
- Tapping ON a ring (within 22 px of its centre, and nearer to it than to any plain point)
  opens the viewer on that ring's LATEST photo. A tap anywhere else behaves as today (the tooltip). No finger-slide behaviour on Home (D8).
- No photos: the card is exactly as slice 2a left it.

**The viewer (full screen)**
- The photo (pinch to zoom), its date (`7 Dec 2026`), and the weight logged that IST day (D9);
  with no weigh-in that day, the weight saved with the photo; with neither, no weight line.
- `1 of N` (1 = the latest) while the shown photo is one of the tapped ring's photos and that
  ring holds more than one (D10). Next (newer) / back (older) step through ALL the user's photos
  in date order, so the rest of a weekly or monthly ring is reached photo by photo; beyond the
  ring's photos the counter is not shown. Close returns to Home.
- States: loading (skeleton), failed or offline (`Could not load this photo` + RETRY; date and
  weight still show, they are local). The viewer closes itself when the account changes or the
  user signs out, and when the last photo disappears.

## 2. Ground truth (base `c19e82537`)

- `lib/shared/widgets/weight_trend_chart.dart`: pure `weightTrendWindow`, `weightTrendPlot`
  (returns the EFFECTIVE granularity and the buckets), `WeightTrendBucket {periodStart, at,
  weight, count}`, `weightTrendDay` (UTC calendar day). `_buildChart`: x = days since the first
  drawn bucket's `at`, `minX: 0`, `maxX = spots.last.x` (`<= 0 -> 1`), minY / maxY from the
  weights -/+ 1 widened to the goal, left titles `reservedSize: 34`, bottom `reservedSize: 20`
  with `interval: maxX / 4`, right / top titles off, border off, dots shown when
  `spots.length <= 30`, tooltip by `s.spotIndex`. No `touchCallback` anywhere in `lib/`.
- fl_chart 1.2.0 (package source, both rounds): the chart leaf sits inside a margin equal to the
  reserved title sizes only, so the plot area is (width - 34) x (height - 20) and
  `FlTapUpEvent.localPosition` is in plot-area pixels from the plot's top-left; with
  `handleBuiltInTouches: true` the library calls a provided `touchCallback` first for every
  event, then manages its tooltips; every bar with `show: true` is hit-tested whatever its width
  or colour; `getTooltipItems` must return one entry per touched spot and may return `null`
  entries; `pr_trend_sheet.dart:402-424` is the two-bar precedent (`getTouchedSpotIndicator`
  override, `null` tooltip items).
- Photos: `ProgressPhotoIndex` (`lib/features/profile/services/progress_photo_index.dart`),
  userBox key `progress_photo_index`, rows `{id, storage_path, body_area, taken_at,
  weight_kg_at_time (nullable), created_at}`, newest first, at most 400; `revision` bumps on
  EVERY successful write, also a refresh that changed nothing; `userBox` is wiped at sign-out.
  `ProgressPhotoRepository.refreshIndex()` (single flight per owner, 10 s bound, silent) runs
  when the weight sheet opens and after a check-in; nothing runs it for Home.
  `parseStorageInstant` (repository :170) reads an instant with or without an offset as UTC.
- Storage: bucket `progress-photos`, private, path `'$userId/...'`; `storage_client` 2.8.0
  `download(path)` returns `Future<Uint8List>` (same on web) under the same own-folder policy the
  gallery's signed URLs use. Nothing in `lib/` downloads an object today.
- Home: `_HomeScreenState` (`home_screen.dart:72`, `initState` :78) has no token listener;
  `_buildWeightSparkline` (:1005) passes `weightHistoryProvider` entries and the target. A
  full-screen precedent is `Navigator.push(MaterialPageRoute(fullscreenDialog: true))` (:239).
- `authUserIdTokenProvider` is a `Provider<String>`, non-anon only when the live uid equals the
  open Hive owner. `signed_out_provider_rebuild_behavioral_test.dart` `_kTokenWatchSites` is an
  exact per-file count of its mentions (imports and `//` lines excluded).

## 3. The marker rule (pure)

New file `lib/shared/widgets/weight_trend_photo_markers.dart`.

```dart
class WeightTrendPhoto {
  final String id;
  final DateTime day;      // UTC calendar day of the IST date of taken_at
  final DateTime takenAt;  // the capture instant: orders photos of one day
  final double? weightKg;  // saved with the photo
}

class WeightTrendMarker {
  final double x;              // days since the first drawn bucket's `at`, always >= 0
  final double y;
  final int? bucketIndex;      // the drawn point it sits on; null = a ring between / after points
  final List<String> photoIds; // oldest first (takenAt, then id); `.last` is what a tap opens
}

List<WeightTrendMarker> weightTrendMarkers(List<WeightTrendBucket> buckets,
    WeightTrendGranularity effective, List<WeightTrendPhoto> photos)
```

- `effective` is `weightTrendPlot(...).granularity`, what is drawn, never the requested one.
- The function sorts its input by (`takenAt`, `id`) itself; it does not trust the caller's order.
- Fewer than 2 buckets: no markers (the chart shows the single-point message).
- **Period of a bucket:** daily = its day; weekly = `periodStart .. periodStart + 6 days`;
  monthly = the calendar month of `periodStart`. A photo whose day is in a drawn bucket's period
  joins that bucket's marker: x and y are the bucket's own spot.
- **Free marker** (a photo in no drawn bucket's period): the photo's own period by the same
  granularity (its day; its Monday week; its month). Free photos of one period share one marker
  at x = the LATEST photo day of that period. y = the saved weight of the latest photo in it that
  HAS one (so an older photo's weight is used when the latest has none); when none has one, the
  straight-line interpolation between the drawn points on either side of x, or the last drawn
  point's weight when x is after it.
- **Dropped:** a free photo whose x would be before the first drawn point (x < 0), on every chip.
  It is still reachable in the viewer with back. (No negative x axis in this unit.)
- Output sorted by x, strictly increasing: a bucket's `at` lies inside its own period and a free
  marker belongs to a period with no bucket.
- D12, stated: a ring with a saved weight is drawn AT that weight, so it can sit a little off the
  line (the line is the weigh-ins; on a weekly chip it is their average). The founder is told in
  one sentence; it is the literal "using the weight saved with the photo".

**A photo's day** (in the provider, section 5): `parseStorageInstant(taken_at)`, `istDateStr`,
`weightTrendDay`.

## 4. The chart

`WeightTrendChart` gains `photos` (`List<WeightTrendPhoto>`, default empty) and
`onPhotoMarkerTap` (`void Function(WeightTrendMarker)?`).

- Constants `kWeightTrendLeftReserved = 34.0`, `kWeightTrendBottomReserved = 20.0` replace the two
  literals in `titlesData` and are the ones the hit rule uses, so they cannot drift apart.
- With an EMPTY marker list the `LineChartData` is the slice 2a one: one bar, the same axes, no
  `touchCallback`, no `getTouchedSpotIndicator` override.
- With markers: `maxX = max(last bucket x, last marker x)` (then the existing `<= 0 -> 1`);
  minY / maxY also include every marker's y (before the goal widening). `minX` stays 0.
- Bar 1: `LineChartBarData(spots: marker spots, show: true, color: transparent, barWidth: 0,
  dotData: always shown, FlDotCirclePainter(radius: 6, color: AppColors.bg, strokeWidth: 2.5,
  strokeColor: AppColors.accent))`. Bar 0 and its spot indexes are untouched.
- `getTooltipItems`: one entry per touched spot, `null` for `barIndex != 0`, the existing text
  for bar 0. `getTouchedSpotIndicator`: the library default for bar 0, no line and no dot for
  bar 1.
- **Tap.** `touchCallback`: only `FlTapUpEvent` with a non-null `localPosition`. The chart is
  wrapped in a `LayoutBuilder`; plot size = (width - 34, height - 20). Pure
  `int? weightTrendMarkerHit(Offset tap, List<Offset> markerPx, List<Offset> plainPointPx)`
  returns the index of the nearest marker within `kWeightTrendMarkerHitRadiusPx` = 22 (2D) unless
  a ring-less drawn point is nearer to the tap (10.6), else null; `markerPx` comes from the
  pure `weightTrendMarkerPixel(marker, {minX, maxX, minY, maxY, plotSize})` =
  `((x-minX)/(maxX-minX)*w, h - (y-minY)/(maxY-minY)*h)`. A hit calls `onPhotoMarkerTap`. It does
  not read `lineBarSpots` (x-distance only).
- On mobile the tooltip raised by the tap-down is cleared by the tap-up, so nothing is left when
  the viewer opens; on web it can still show on return. Accepted.

Home (the `HomeWeightTrendCard` of 10.5; the push is PR b): `photos` from `photoTimelineProvider`
(section 5), `onPhotoMarkerTap: (m) => Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true,
builder: (_) => PhotoTimelineViewer(initialPhotoId: m.photoIds.last, group: m.photoIds)))`.

## 5. Data

### 5.1 `photoTimelineProvider`
`lib/features/profile/providers/photo_timeline_provider.dart` ->
`List<PhotoTimelineEntry {id, storagePath, day, takenAt, weightKg}>`, oldest first (takenAt, then
id), from
`ProgressPhotoIndex.read()`. Guard chain copied from `photoCheckInProvider`: watch
`authUserIdTokenProvider`, empty on `'<anon>'`, watch the restore tick, listen to
`ProgressPhotoIndex.revision` -> `ref.invalidateSelf()`. A row with an unreadable `taken_at`, an
empty `id` or an empty `storage_path` is skipped. The provider does NOT start a refresh.

### 5.2 Keeping the index fresh for Home, without a loop
A refresh always bumps `revision`, so it must never start from a `build` that listens to
`revision`, and a static "done" mark would outlive the sign-out that wipes the index (same user
signs in again: no rings). The mark therefore lives WITH the index:
- `ProgressPhotoIndex.recordRefreshed` also writes `userBox['progress_photo_index_refreshed_ms']`
  (epoch ms) in the SAME `putAll` as the index (10.2); `ProgressPhotoIndex.refreshedAt()`
  reads it (total: a non-int reads as null). The sign-out wipe of `userBox` removes it.
- `ProgressPhotoRepository.refreshIndexIfStale({Duration maxAge = 6 h, DateTime? now})`: when
  `refreshedAt()` is null, in the future, or `now - mark >= maxAge`, it calls the existing
  `refreshIndex()` (single flight per owner); otherwise nothing. A refresh that fails, times out
  or is skipped by the revision rule writes no mark, so the next call tries again.
- Callers: the `HomeWeightTrendCard` (10.3, 10.5): first mount, a token change to a non-anon
  value, app resume. Unawaited; nothing waits on it (Hive-first).
- Stated: within 6 hours a photo added or deleted on ANOTHER device is not seen by Home (a ring
  for a deleted photo opens the viewer's failed state); the weight sheet's own refresh and this
  device's own captures / deletes still update the index at once.

### 5.3 Photo bytes: the seam the device store plugs into later
- `ProgressPhotoRepository.downloadObject(String path)` -> `Future<Uint8List?>`:
  `_s.client.storage.from(_bucket).download(path)` under `progressPhotoDownloadTimeout` = 30 s,
  every failure -> null, a debug-only log that does not print the path, test seam
  `debugDownloadOverride`. All Supabase calls stay in the repository (rule 4).
- `lib/features/profile/services/progress_photo_bytes.dart`:
  `abstract class ProgressPhotoBytesSource { Future<Uint8List?> load(String ownerAtStart, String
  storagePath); }` and `MemoryProgressPhotoBytes`: an LRU of at most 8 photos and an in-flight
  map, both instance state; a miss calls `downloadObject`.
- **Owner rule:** `load` returns null, with no download, unless `storagePath` starts with
  `'$ownerAtStart/'` and `HiveUserSession.currentOwnerFullId == ownerAtStart`; the same equality
  is checked again when the bytes arrive (else null and nothing cached).
- `progressPhotoBytesSourceProvider` (`Provider`) watches the token, builds a fresh instance per
  token and clears it in `ref.onDispose`. `progressPhotoBytesProvider`
  (`FutureProvider.autoDispose.family<Uint8List?, String>` on the storage path) watches the token
  (null on `'<anon>'`; the token IS the owner id) and the source provider.
- No `dart:io`, nothing written to disk in this unit.

## 6. The viewer

`lib/features/profile/screens/photo_timeline_viewer.dart`,
`PhotoTimelineViewer({required String initialPhotoId, required List<String> group})`, a
`ConsumerStatefulWidget`.
- Watches `photoTimelineProvider` (the list) and `weightHistoryProvider` (the day's weigh-in).
  Local state: `selectedPhotoId`.
- **Weight line** (pure `photoTimelineWeightFor(entry, weighIns)`): the weigh-in whose date is
  the photo's IST date (the last one of that day in the list's order), else `entry.weightKg`,
  else null. One decimal + ` kg`.
- **Counter** (pure `photoTimelineCounter(selectedId, group)`): null when `group.length < 2` or
  the id is not in `group`; else `(k, n)` with k = 1 for `group.last`.
- Next = the next NEWER photo in the list, back = the next OLDER; each is disabled at its end.
- A `selectedPhotoId` no longer in the list moves to the nearest photo by day; an empty list
  pops the viewer (post-frame). `ref.listen(authUserIdTokenProvider)` pops it on any change (the
  `move_meal_sheet.dart` precedent).
- The photo: `progressPhotoBytesProvider(storagePath)` -> `InteractiveViewer` + `Image.memory`;
  loading skeleton; null or error -> the failed state with RETRY (`ref.invalidate` of that
  family member).
- Copy in `lib/core/copy/progress_photo_copy.dart` (`viewerLoadFailed`, `viewerRetry`,
  `viewerCounter(k, n)`, semantics labels `viewerNext` / `viewerBack` / `viewerClose`), written
  after reading `lib/shared/widgets/wardroom/CLAUDE.md` (plain, neutral lines; nothing sells the
  paid tier). Dark theme, DM Sans through `AppTypography`, `AppColors.accent`.

## 7. Risks, tests, docs

| Risk | Cover |
|---|---|
| A photo of another account shown after an account switch | Owner rule (prefix, equality before and after), a fresh source per token, provider empty on `'<anon>'`, the viewer pops on a token change. |
| A tap near a ring's x but far above it opens the viewer | 2D pixel rule; pure cases + a real tap on a ring and one above it. |
| The index refresh loops, or never runs again after sign-out and sign-in of the same user | Trigger outside every build; the mark is in the wiped box; tests. |
| Rings change the slice 2a chart for users with no photos | Empty marker list = the slice 2a `LineChartData`; test. |
| Bar 1 breaks the tooltip index rule or draws an indicator | Tests through `getTooltipItems` / `getTouchedSpotIndicator`. |
| Period membership off by one, or moved by the device zone | Pure table on UTC days, incl. 18:45 UTC (next IST day) and an offset-less value. |
| A ring outside the axes | maxX / minY / maxY include markers; test with and without a goal line. |

**Tests**
1. `test/contracts/weight_trend_photo_markers_test.dart` (pure): daily / weekly / monthly
   membership (Sunday photo vs the Monday bucket; a Monday photo in a week whose last weigh-in
   was Wednesday -> Wednesday's x; 31 Jan vs Feb); a photo in the carry-forward anchor's period
   joins the anchor; several photos in one bucket -> one marker, ids oldest first; a free marker
   between two buckets and after the last, per granularity; saved weight as y; only the OLDER of
   two free photos has a weight -> that weight; no saved weight -> hand-computed interpolation /
   the last weight; a free photo before the first drawn point dropped; requested weekly but
   effective daily (under 4 buckets) uses daily periods; strictly increasing x; 0 / 1 buckets ->
   none; `weightTrendMarkerPixel` at the four plot corners; `weightTrendMarkerHit`: on the ring,
   21 / 23 px away, far above at the same x, nearest of two, no markers.
2. `test/widgets/weight_trend_chart_markers_test.dart` (real widget): no photos, and photos that
   yield no marker -> one bar, the slice 2a spots and axes, `touchCallback == null`; photos -> a
   second bar with the marker spots, dots shown with more than 30 points; maxX widened by a ring
   after the last point; minY / maxY widened by a saved weight above the line, with and without a
   goal; tooltip null for bar 1, unchanged for bar 0; no indicator for bar 1; the callback given
   a `FlTapUpEvent` at a ring's pixel calls `onPhotoMarkerTap` with that marker, one 40 px above
   it does not, a `FlTapDownEvent` on the ring does not; ONE real `tester.tapAt` on a ring whose
   position is found WITHOUT the hit rule's own maths (a ring at maxX on the top edge value sits
   at the plot's right edge: the widget's right edge) and one real tap on empty plot area. The
   real-tap technique is new to this repo: it is built first and proven by a mutant.
3. `test/contracts/photo_timeline_provider_behavioral_test.dart` (real Hive): rows -> entries
   oldest first with the IST day; bad rows skipped; rebuild on `revision`; empty on `'<anon>'`.
   `refreshIndexIfStale`: no mark -> one row read; a fresh mark -> none, also across a revision
   bump and three calls; a mark older than 6 h -> one; a failed read leaves no mark and the next
   call reads again; the mark is written by `recordRefreshed` only; **A signs out (box wiped), A
   signs in: read again**; a non-int mark reads as null.
   `signed_out_provider_rebuild_behavioral_test.dart`: `_cases()` + `photoTimelineProvider`;
   `_kTokenWatchSites`: PR a adds `home_weight_trend_card.dart: 1` and
   `photo_timeline_provider.dart: 1` (imports written without `show`); PR b adds
   `progress_photo_bytes.dart: 2` and `photo_timeline_viewer.dart: 1`. `home_screen.dart` is
   unchanged.
4. `test/contracts/progress_photo_bytes_owner_test.dart`: wrong prefix -> null, no download;
   owner already different when `load` is called -> null, no download; owner changed while
   loading -> null, nothing cached; two concurrent loads -> one download; a 9th photo evicts the
   least recently used; a new token -> a new source, the old one cleared; `downloadObject`:
   override throws / times out -> null.
5. `test/profile/photo_timeline_viewer_test.dart` (widget, source overridden, real Hive for the
   two providers): opens on `initialPhotoId` with its date; weight line: the day's weigh-in beats
   the saved weight, the saved weight alone, neither; `1 of 3` on the latest of a group of 3,
   `2 of 3` after back, no counter outside the group and for a group of 1; next / back order and
   their disabled ends; close; loading, failed, RETRY loads; pops on a token change; the selected
   photo deleted -> the nearest; the last photo deleted -> pops.
6. `test/home/home_weight_trend_card_test.dart`: the mounted `HomeWeightTrendCard` (PR a: rings
   from the provider, the three refresh callers; PR b: a marker with 2 ids -> the viewer opens on
   `photoIds.last` with that group). Behavioural, no source pin.
7. Existing, run unchanged: `weight_trend_buckets_test`, `weight_trend_chart_density_test`,
   `weight_trend_chart_gap_connect_test`, the slice 1 index / check-in tests.

**Mutations (rule 21), each confirmed applied and red:** period end `+6` -> `+7`; membership by
`at` instead of the period; requested instead of effective granularity; saved weight ignored for
a free ring; latest-with-a-weight -> latest; interpolation -> the previous point's weight; the
x < 0 drop removed; maxX not widened; minY / maxY not widened; hit rule x-only; hit radius 22 ->
44; `FlTapUpEvent` guard -> any event; the empty-marker guard removed; tooltip null-for-bar-1
removed; `.last` -> `.first` at the Home push; the stale check removed (always refresh); the mark
written outside `recordRefreshed` (before the read); `maxAge` comparison reversed; bad-row skip
removed; `'<anon>'` guard removed; owner prefix check removed; the before-download equality
removed; the after-download equality removed; LRU bound removed; counter reversed; counter shown
outside the group; next / back swapped; weight-line order swapped; token pop removed.

**Docs:** `lib/features/home/CLAUDE.md` (layout row 7, `weight_logs` row, the Home refresh
trigger), `lib/features/profile/CLAUDE.md` (provider, stale refresh + mark key, bytes seam and
owner rule, viewer), `docs/sot_registry.yaml` (`progress_photo_index`: the mark key, the new
reader, line ranges recomputed from anchors), `docs/naming_conventions.md` (glossary: "photo
ring", "photo timeline viewer"; key `progress_photo_index_refreshed_ms`),
`docs/architecture/functionality-flow.md` (Home row), the programme board and the artifact.

## 8. Where the two earlier rounds' findings went

Round 1 (on `weight-photo-viewer.md`): tap rule x-only -> section 4 (2D pixels); refresh loop ->
5.2; counter vs the tapped ring -> section 6 (the tapped ring's ids are the group); D12 / D9
wording -> sections 1, 3, 6; repository-only Supabase + 30 s -> 5.3; account switch while open ->
section 6; `parseStorageInstant`, bar 1 only with markers, ring distinct from the dots, no
indicator for bar 1 -> sections 3-5. Viewer slide, stats line, Journey extraction -> unit 2b-ii.
Round 2: the static refresh mark outliving a sign-out -> 5.2 (mark in the wiped box, 6 h);
`minX < 0` label overlap -> removed with the negative axis (section 3, "Dropped"); simpler pixel
hit rule, shared reserved-size constants, non-circular real-tap test -> section 4, test 2; exact
token-site counts -> test 3; mutation gaps -> the list above; copy home + Wardroom read ->
section 6; stale index stated -> 5.2. Hover whitelist, first-point stats, Journey differential
oracle -> unit 2b-ii.

## 10. Round 1 on this plan (2026-12-06, verdict: converged, no P0 / P1): binding amendments

Where a line here differs from sections 1-7, THIS section is the plan.

**10.1 Two PRs, one APK cycle (round 1's size advice).**
- **PR a (rings):** section 3, section 4, 5.1, 5.2, the Home card (10.5) with
  `onPhotoMarkerTap` not yet wired (rings draw, a tap on one does nothing yet), tests 1, 2, 3 and
  their mutations.
- **PR b (viewer):** 5.3, section 6, the Home push, tests 4, 5, 6 and their mutations.
Nothing in b is read by a.

**10.2 The mark is written atomically with the index (5.2).** `ProgressPhotoIndex._write` takes
an optional `extra` map and does ONE `box.putAll({key: next, ...extra})` on ONE box reference
taken after the owner / `allowed` checks; `revision.value++` stays right after it.
`recordRefreshed` passes `{'progress_photo_index_refreshed_ms': nowWall().millisecondsSinceEpoch}`
(`nowWall`, `ist_date.dart`, the test-clock seam; `refreshIndexIfStale` uses the same clock).
No second `put`: a reader never sees the index without its mark, and the mark cannot land in
another account's box. A refresh skipped by the owner or revision rule returns before the put,
so it writes no mark. Stale = no mark, a mark in the future, or `now - mark >= 6 h`. The weight
sheet's refresh writes the mark too (it goes through `recordRefreshed`), which postpones Home's.

**10.3 Refresh callers.** The Home card (10.5) calls `refreshIndexIfStale()` on its first build
for a signed-in token (from `initState` via a post-frame callback), on a token change to a
non-anon value (`ref.listen`), and on `AppLifecycleState.resumed` (it is a
`WidgetsBindingObserver`), so a launch with no network is retried when the app comes back. A
fresh mark makes each call one local read.

**10.4 Order of photos.** `PhotoTimelineEntry` gains `takenAt` (the parsed instant). The list
and every `photoIds` are ordered by (`takenAt`, then `id`): "the latest" of a day with several
photos is the last one taken, never an id order. `weightKg` is kept only when it is a finite
number above 0 (the `weightEntriesOf` rule), else null (a stray value must not stretch the axis).

**10.5 `HomeWeightTrendCard`.** New `lib/features/home/widgets/home_weight_trend_card.dart`, a
`ConsumerStatefulWidget` that owns: the `weightHistoryProvider` and `photoTimelineProvider`
watches, the target from the profile (as `_buildWeightSparkline` reads it today, passed in), the
`WeightTrendChart`, the refresh callers of 10.3 and (PR b) the viewer push.
`_buildWeightSparkline` returns it. It is mountable in a widget test with provider overrides and
the repository seams, so the push (`photoIds.last`, the group) and "a caller removed" are
behavioural tests, not source pins. `_kTokenWatchSites`: `home_weight_trend_card.dart: 1`
(single-line import), `home_screen.dart` unchanged, `photo_timeline_provider.dart: 1`,
`progress_photo_bytes.dart: 2`, `photo_timeline_viewer.dart: 1`; `_cases()` gains
`photoTimelineProvider`; the bytes providers read no box and are noted as such there.

**10.6 The tap rule keeps the tooltip reachable.** A tap opens the viewer only when the nearest
ring is within 22 px (2D) AND no ring-less drawn point is nearer to the tap than that ring. So a
tap on a plain point next to a ring still gives its tooltip. `weightTrendMarkerHit(tap, markerPx,
plainPointPx)`. A ring ON a drawn point takes that point's tap (press and hold still shows the
tooltip: the rule acts on tap-up only). Rings at the plot's left / right edge are tappable on
their inner half only (the chart does not receive touches outside its box); tested.

**10.7 Viewer close.** One `_closeOnce()` (a `_closing` flag, `mounted`, the route `isCurrent`),
copied from `move_meal_sheet.dart`'s `_close`, called by BOTH the token listener and the
empty-list check; a token change and an empty list in the same frame pop once. The route is
pushed on Home's branch navigator (the promotion-celebration precedent), so the router's sign-out
redirect also removes it with the shell. `photoTimelineWeightFor` matches a weigh-in by
`weightTrendDay(entry.date) == photo.day`. `Image.memory(cacheWidth: 2048)`. The memory source
keeps up to 8 photos until the token changes; a failed load removes its in-flight entry so RETRY
downloads again.

**10.8 Stated readings (also on the board).** D12: the ring is AT the saved weight, on the
straight line only when none was saved; the line is curved, so an interpolated ring can sit a
hair off it. D10: next / back walk all photos one by one; the counter shows only inside the
tapped ring's photos. A photo older than the first drawn point gets no ring on any chip and is
reached with back.

**10.9 Tests and mutations added.**
- Test 1: two same-day photos whose ids sort opposite to their times; a saved weight of 0 /
  NaN -> treated as none; the hit rule with a plain point nearer than the ring, and an edge ring.
- Test 2: the real-tap anchor is a ring at `maxX` with y at the vertical middle of the axis
  (a fixture symmetric around it), tapped at (plot right - 1, plot mid height): no hit-rule maths;
  a touched list holding both bars with bar 1 first keeps bar 0's tooltip text.
- Test 3: the mark and the index land in one write (a reader between never sees one without the
  other: assert both keys after `recordRefreshed`, neither after a skipped refresh); owner
  switched while a refresh is queued -> the new owner's box has no mark; a mark in the future;
  exactly 6 h old; the test clock drives both sides; the card's three callers each cause a read
  when stale and none when fresh; a failed launch refresh is retried on resume.
- Test 4: a failed load is retried by RETRY; the source's cache is cleared on dispose.
- Test 5: token change + empty list in one pump pops once; an 18:45 UTC photo shows the next IST
  day's date and that day's weigh-in.
- Mutations added: the mark written by a separate `put`; sort by id only; the weight guard
  removed; the future-mark rule removed; `>=` -> `>` at 6 h; each refresh caller removed; the
  plain-point-nearer rule removed; no-indicator-for-bar-1 removed; `_closing` guard removed;
  in-flight entry kept on failure; `onDispose` clear removed.
- Done-criteria: the founder's device check includes "a photo opens" (the `download` call needs
  the bucket's own-folder read policy, which no test can prove).
- Docs added to section 7's list: `weight_trend_home_chart` in `docs/sot_registry.yaml`,
  `backups/context_artifact_sizes.json` if a tracked doc drifts.

## 11. Round 2 on this plan (2026-12-06, verdict: converged, no P0 / P1)

Stale lines in sections 1-7 were rewritten to agree with section 10 (the mark's `putAll`, the
card as the caller, `>=` at 6 h, the tap rule's plain-point condition, the order key, the
token-site counts per PR, test 6). Section 9's open points were answered by the two rounds and
are removed. Also taken:
- **The single `putAll` is pinned by source, presence only.** No deterministic seam reaches the
  moment between two awaited puts on real Hive, so a behavioural kill of "the mark by a separate
  `put`" is not claimed: `progress_photo_repository_index_wiring_test.dart` gets a pin that
  `_write` holds exactly one `putAll(` and no `.put(`. The owner-switch test stays, labelled as
  the owner-check mutant's test only.
- **The marker rule owns its order:** `WeightTrendPhoto.takenAt`, sorted inside
  `weightTrendMarkers`; the opposite-order case runs through the real provider output too.
- **The real-tap anchor also pins the bottom reserved size:** from the anchor ring, a tap 15 px
  above must open and one 30 px above must not (a `+20` error in the plot height moves the ring
  10 px and flips the first). Mutant added: plot height taken without the bottom reserved size.
- **Per-PR tripwire counts** (10.1 / test 3) so PR a's CI is not red on PR b's files.
- **PR a must not reach an APK alone** (its rings do nothing on tap): PR b follows in the same
  cycle, before any build.
- **The viewer is on Home's branch navigator:** the bottom bar stays visible and another tab can
  be opened over it; "full screen" in section 1 means the whole tab area. The `_closing` mutant's
  test counts `didPop` with a `NavigatorObserver`.
- **A ring among dense plain points** is tappable within about half the spacing to its
  neighbours, not the full 22 px; two rings 10 px apart split the space between them. Stated.
- **A photo's date is its upload moment** (`taken_at` is written at capture / upload for both
  doors; a gallery pick of an old photo carries the upload day). Stated.
- D12 / D10 readings: as 10.8, put to the founder on 2026-12-06 with the saved-weight default;
  switching the ring to "always on the line" later is one branch in `weightTrendMarkers` (the y
  of a free marker) and removes the minY / maxY widening.

## 12. PR a as built (2026-12-06)

- Files: `lib/shared/widgets/weight_trend_photo_markers.dart` (new), `weight_trend_chart.dart`,
  `progress_photo_index.dart`, `progress_photo_repository.dart`,
  `providers/photo_timeline_provider.dart` (new), `home/widgets/home_weight_trend_card.dart`
  (new), `home_screen.dart`.
- Differences from the text above, found while building:
  - The card's token listener is `ref.listenManual(..., fireImmediately: true)` in `initState`
    (Riverpod 3's `WidgetRef.listen` has no `fireImmediately`); it covers the mount call and
    every token change with ONE mention of the token provider. Resume is the observer.
  - The tap rule passes EVERY drawn point as a competitor: the point a ring sits on is at the
    ring's own pixel, so it is never strictly nearer. A filter that excluded ringed points was
    written first and removed, because no test could tell it apart (a mutation of it survived).
  - `getTouchedSpotIndicator` is always the chart's own function (the library default for the
    line, nothing for a zero-width bar); with no rings it behaves as the default.
  - The Home card test counts refresh CALLS with a rows read that always fails: a successful
    refresh inside a widget test would await real disk I/O in the fake-async zone. What a
    refresh writes is in `photo_timeline_provider_behavioral_test.dart`.
- Tests: `weight_trend_photo_markers_test` (22), `weight_trend_chart_markers_test` (11, four of
  them real `tester.tapAt`), `photo_timeline_provider_behavioral_test` (17),
  `home_weight_trend_card_test` (7), a case and two counts in
  `signed_out_provider_rebuild_behavioral_test`, the `putAll` pin in
  `progress_photo_repository_index_wiring_test`.
- Mutations: 42, each applied (`count == 1`), compiled and reddening at least one test. Two were
  redone: "any event" for the tap guard did not compile (replaced by tap-down instead of tap-up),
  and "a ringed point counted as plain" survived, which exposed the redundant filter above
  (replaced by "strictly nearer made non-strict", red). "The mark by a separate write" reddens
  only the source pin, as section 11 says.

## 13. PR b as built (2026-12-06)

- Files: `services/progress_photo_bytes.dart`, `services/photo_timeline_view.dart`,
  `screens/photo_timeline_viewer.dart` (all new), `progress_photo_repository.dart`
  (`downloadObject`), `progress_photo_copy.dart` (`viewer*`), `home_weight_trend_card.dart` (the
  push).
- Differences from the text above: the viewer's list, weigh-ins and bytes source are OVERRIDDEN
  in its widget test (the list provider over real Hive is PR a's test); a shown photo that
  disappears moves to the nearest by CAPTURE TIME (`photoTimelineIndexOf`), not by day; the
  viewer's token listener is `ref.listenManual` in `initState` (fires on a change only).
- Tests: `progress_photo_bytes_owner_test` (15), `photo_timeline_viewer_test` (14), one more case
  in `home_weight_trend_card_test` (8), two more counts in the sign-out tripwire.
- Mutations: 31, each applied, compiled and reddening at least one test. One survived at first:
  "the provider's dispose no longer clears the source". Its test asserted that the old source
  refuses a call, which it does anyway with no Hive session open (the owner rule): green for the
  wrong reason. The test now reads the cleared flag itself, and the mutant is red.
- Owed outside the tests: the founder's device check that a photo opens (the `download` call
  needs the bucket's own-folder read policy, which no test here can prove).

## 14. B-pass on PR b (2026-12-06, `docs/reviews/c4ec62fa4-review.md`, verdict accepted)

Blast radius `account` (the repository file and `lib/core/copy/**`), so PR b took a B-pass and a
plan-review record (`docs/plan-reviews/weight-photo-viewer-b.md`). No P0 / P1. Fixed on the
branch before the merge:
- P2 the close request was dropped when another route was on top of the viewer, and never asked
  again (a stuck viewer after an account change): `_closeOnce` pops when current and removes the
  route from under the top one otherwise. This replaces 10.7's "the route `isCurrent`" guard.
- P3 the one-frame double-close test pinned neither guard: `didRemove` is counted, each guard
  mutated alone.
- P3 the counter counted a ring photo deleted while the viewer was open; RETRY could not succeed
  for bytes that did not decode (they were cached): the group is intersected with the live list,
  the source gains `evict`.
- P3 the owner rule was a lexical prefix: `progressPhotoPathIsOwners` (exactly one path segment
  after a non-empty owner).
Tests after the fixes: `progress_photo_bytes_owner_test` 17, `photo_timeline_viewer_test` 17,
`home_weight_trend_card_test` 8. Nine mutations of the fixes, each red.

