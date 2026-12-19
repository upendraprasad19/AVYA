# Weight photo timeline, slice 3, PR 3c: photo rings on the Reports weight chart, and the export rule

Programme board `docs/plans/weight-photo-timeline.md`, founder decision **D16**: "Reports: photo
markers wherever a report shows the weight graph. Photos OFF by default in exported or shared
files." Slice 3 is three PRs: 3a then vs now (PR 456), 3b the goal-reached card, **3c this
plan**.

Tier: feature (`lib/features/profile/**` only: one new pure file and `reports_screen.dart`;
tests; docs). Planned and reviewed twice all the same (the board promised it). Execution
inline, one worktree (`weight-photo-report-rings`). Not a bug fix. No migration, no server
change, no new stored key, nothing written.

## 1. What the user gets

- On Profile > Reports, the weight chart draws a GOLD RING (the Home graph's photo marker look:
  a hollow ring in the accent colour) on every weigh-in whose day has a progress photo, in
  every range (1M / 3M / 6M / 1Y / All), also when the chart has more than 30 points and
  ordinary dots are hidden.
- A small caption under the chart when at least one ring is drawn: `Gold ring: a day with a
  progress photo`.
- Nothing is tappable here (the rings on Home open the viewer; this chart keeps its tooltip).
- Exports and shared files: no file the app exports or shares today contains a weight graph or
  a progress photo. This PR pins that with a test, and writes the rule down: a future export or
  share that could include photos must leave them out unless the user turns them on.

Readings for the founder (not blocking): (1) a photo taken on a day with NO weigh-in has no
point on this chart (it plots weigh-ins by position), so it shows no ring here; Home shows it
(D12). (2) The rings are not tappable in Reports. (3) "Photos off by default in exports" has
nothing to switch off today; it becomes a toggle when a shareable card or report file exists
(D18).

## 2. Ground truth (base `main` after PR 456; verify every line)

- `lib/features/profile/screens/reports_screen.dart`: `_buildWeightTrend()` reads
  `NutritionRepository.instance.getWeightEntries(limit: 9999)` (maps with `date` String and
  `weight_kg`, sorted by `date`), filters by `_weightFilterCutoff`, and calls
  `_buildLineChart(filtered, targetWeight)`: an fl_chart `LineChart` whose x is the entry's
  INDEX (`FlSpot(i, w)`), `dotData: FlDotData(show: entries.length <= 30, getDotPainter: ...
  FlDotCirclePainter(radius: 3, color: AppColors.accent, strokeWidth: 1, strokeColor:
  AppColors.bg))`. The screen is a `ConsumerStatefulWidget` that already uses `ref.watch`.
  The file is allow-listed in `scripts/check_god_screen_max_lines.dart` (1336 lines).
- Photos: `photoTimelineProvider` (`PhotoTimelineEntry.day` = UTC calendar day of the IST
  date); its day key `photoTimelineDayKey(day)` (`lib/features/profile/services/
  photo_timeline_stats.dart`, `yyyy-MM-dd`).
- A weigh-in's `date` is an IST day key or a longer timestamp whose first ten characters are
  the day (`weighIns` in `lib/core/utils/weight_change.dart` uses `substring(0, 10)` after a
  length check).
- Home's ring look: `lib/shared/widgets/weight_trend_photo_markers.dart` and the Home chart
  (a hollow ring, accent stroke). Verify the exact radius / stroke there and reuse the numbers.
- Exports / shares: `lib/shared/utils/card_share_service.dart` (prediction card, workout
  receipt), the JSON data export, the diet plan PDF, text shares. None renders the weight
  graph or reads progress photos (verify by grep for `photoTimelineProvider`,
  `ProgressPhoto`, `progress_photo`, `progress-photos` outside `lib/features/profile/**`,
  `lib/features/home/**` and `lib/core/services/progress_photo_files/**`).
- Pins on `reports_screen.dart`: `purchase_literal_inventory_test.dart` (count 1),
  `weekly_report_video_and_refresh_issue78_test.dart`, `maintain_weight_callout_behavioral_
  test.dart`, `reports_this_week_count_test.dart`, `weekly_report_canonical_target_test.dart`,
  `test/profile/weight_trend_axis_labels_test.dart`.

## 3. Design

### 3.1 Pure rule: `lib/features/profile/services/report_photo_rings.dart`

```dart
/// The indexes of [dates] (the chart's entries, in order; each a stored `date`) whose day has
/// at least one photo. A date shorter than ten characters matches nothing.
Set<int> reportPhotoRingIndexes(List<String?> dates, List<PhotoTimelineEntry> photos);
```

Photo day keys through `photoTimelineDayKey`; an entry's key is `date.substring(0, 10)`.

### 3.2 The chart

`_buildWeightTrend` adds `final photos = ref.watch(photoTimelineProvider);` and passes
`reportPhotoRingIndexes([for (final e in filtered) e['date'] as String?], photos)` to
`_buildLineChart` (a new named parameter `photoRings`, default `const {}`).

`dotData`:
- `show: entries.length <= 30 || photoRings.isNotEmpty`;
- `checkToShowDot: (spot, bar) => entries.length <= 30 || photoRings.contains(spot.x.toInt())`;
- `getDotPainter`: for an index in `photoRings` a ring (`FlDotCirclePainter(radius: 5,
  color: AppColors.bg, strokeWidth: 2, strokeColor: AppColors.accent)`, numbers aligned with
  Home's ring), else the existing dot unchanged.

The dot painter is extracted as a top-level `@visibleForTesting` function
`reportWeightDotPainter(int index, Set<int> rings)` and the show rule as
`reportWeightDotShown(int index, int count, Set<int> rings)` in the pure file, so both are
unit-tested without pumping the screen.

Caption under the chart (key `reports_photo_ring_caption`) when `photoRings.isNotEmpty`:
`ProgressPhotoCopy.reportRingCaption` ... NOT added to `lib/core/copy` (that would make the PR
account tier for one sentence): the string lives as a `const` in the pure file
(`kReportPhotoRingCaption`).

### 3.3 The export rule

- `test/contracts/progress_photos_not_exported_test.dart` (source scan, presence only, stated
  as such): no file under `lib/` outside an allow-list of the photo feature's own files
  mentions `photoTimelineProvider`, `ProgressPhotoRepository`, `progressPhotoBytesProvider`,
  `ProgressPhotoFileStore` or the bucket literal `progress-photos`; and the export / share
  files (named explicitly) mention none of them. The allow-list is derived by listing today's
  mentioning files and reviewing each (written into the test with a one-line reason each).
  The failure message says: "a new reader of progress photos: if it exports or shares, photos
  must be off unless the user turns them on (founder D16)".
- The rule is written in `lib/features/profile/CLAUDE.md` and on the board.

## 4. Risks

| Risk | Cover |
|---|---|
| Rings on the wrong points after a filter change | Indexes are computed from the SAME filtered list that is drawn, in the same build. Test with a filtered list. |
| Another account's rings | `photoTimelineProvider` is empty on the anonymous token and rebuilt on a token change; the screen watches it. |
| More than 30 points: every dot appears | `checkToShowDot` shows only ring indexes then. Unit rows at 30 / 31 points. |
| A pinned literal count in `reports_screen.dart` moves | No purchase word added; the pins of section 2 are run. |
| The source-scan test blocks legitimate future work | Its message names the rule and the allow-list is one line per file. |

## 5. Tests

1. `test/contracts/report_photo_rings_test.dart` (pure): indexes for matching days, a
   timestamp-form date, two photos on one day (one index), a photo on a day with no weigh-in
   (none), a short or null date, no photos; `reportWeightDotShown` at 30 and 31 points with and
   without a ring; `reportWeightDotPainter` returns the ring (radius 5, bg fill, accent stroke
   2) for a ring index and the old dot (radius 3, accent fill, bg stroke 1) otherwise.
2. `test/profile/reports_photo_rings_wiring_test.dart` (source pins on the comment-stripped
   screen, presence only): `_buildWeightTrend` watches `photoTimelineProvider`, passes the
   indexes of the FILTERED list, the chart uses the two pure functions, the caption is behind
   `photoRings.isNotEmpty`.
3. `test/contracts/progress_photos_not_exported_test.dart` (3.3).
4. The pins of section 2, run unchanged.

Mutations: a ring for every index; the day key from the full string instead of the first ten
characters; `<= 30` to `< 30`; ring indexes ignored above 30; the painter's ring and dot
swapped; the indexes computed from the unfiltered list (wiring pin).

## 6. Docs

`lib/features/profile/CLAUDE.md` (Reports row: the rings and the export rule), the board
(3.4 + the readings), the artifact.

## 7. Open points for the reviewer

1. Is section 2 right, in particular the form of a stored weigh-in `date` (can it be a
   non-IST timestamp whose first ten characters are NOT the IST day?) and Home's ring numbers?
2. Does fl_chart (the version in `pubspec.lock`) have `checkToShowDot` with that signature,
   and does `getDotPainter`'s `index` equal the spot's position in `spots`?
3. Can the Reports screen be pumped in a widget test cheaply (is there an existing harness),
   so that the wiring is proven by behaviour instead of source pins?
4. Is the allow-list approach of 3.3 sound, and which files mention those symbols today?
5. Does any other screen "show the weight graph in a report" (D16 says wherever): the Profile
   tab's weekly card sparkline, the weekly report dispatch, a PDF?

## 8. Review round 1 (verdict: NOT converged; 1 P1, 3 P2, 4 P3) and the binding changes

Round 1 confirmed the fl_chart facts (1.2.0: `checkToShowDot(FlSpot, LineChartBarData)`;
`getDotPainter`'s `index` is the position in `spots`), the `feature` tier and that every
weigh-in writer stores an IST `yyyy-MM-dd` in `date`. Binding; this section wins over
sections 1 to 6.

1. **(P1) The export test names files, never directories.** The JSON export
   (`lib/features/profile/screens/profile/export_data.dart`) lives INSIDE the profile tree, so
   a directory allow-list would be blind exactly where it matters. The test
   (`progress_photos_not_exported_test.dart`):
   - scans every `*.dart` under `lib/`, comments stripped;
   - symbols: `photoTimelineProvider`, `photoTimelineEntriesOf`, `photoCheckInProvider`,
     `weightTrendPhotosOf`, `progressPhotoBytesProvider`, `ProgressPhoto` (as a prefix:
     `ProgressPhotoRepository`, `ProgressPhotoIndex`, `ProgressPhotoFileStore`, ...),
     `progress_photo_index`, `progress_photos`, `progress-photos`;
   - an allow-list of FILES (each with a one-line reason), built from today's tree and equal
     to it: a file that mentions a symbol and is not listed fails, and a listed file that no
     longer mentions any fails (the list cannot rot);
   - a second, explicit list of exporters and sharers that must mention NONE:
     `export_data.dart`, `lib/shared/utils/card_share_service.dart`,
     `lib/shared/widgets/shareable_card.dart`, the video share button, the diet plan screen
     and PDF builder, `ai_snapshot_builder.dart` (paths verified at build; a missing file
     fails the test rather than being skipped).
   - Mutation: a line `ProgressPhotoIndex.read();` added to `export_data.dart` reddens it; a
     comment that names the symbol does not.
2. **(P2) Home's ring numbers:** `radius: 6, strokeWidth: 2.5`, fill `AppColors.bg`, stroke
   `AppColors.accent` (`lib/shared/widgets/weight_trend_chart.dart`). The 5 / 2 of section 3
   is withdrawn.
3. **(P2) One ring per day, on the day's LAST point.** Reports draws
   `NutritionRepository.getWeightEntries` (every health-box row with a weight and a date,
   sorted by date), not Home's `weightEntriesOf`; two rows of one day are two points here.
   `reportPhotoRingIndexes` returns, per day with a photo, the LAST index of that day. Stated
   as a reading: this chart's points can differ from Home's (pre-existing). Row: two entries
   on one day with a photo -> only the second index.
4. **(P2) The photo list is refreshed from Reports too.** `photoTimelineProvider` never starts
   a refresh and only the Home weight card calls `refreshIndexIfStale`; a user who opens
   Reports first on a new phone would see no rings. The Reports screen calls it once per
   mount, exactly as the Home card does: best effort, never awaited, never from a provider
   build, skipped on the anonymous token (`unawaited(ProgressPhotoRepository.instance
   .refreshIndexIfStale())` from a post-frame callback in `initState`, behind the token read).
   Wiring pin (presence) and the repository seam's call count in a small widget test if the
   screen can be mounted; else the pin alone, stated.
5. **(P3) Day keys are parsed.** An entry's key is its first ten characters only when
   `parseDayKey` accepts them; a malformed or short date matches nothing. The "timestamp
   form" row is replaced by a malformed row (no writer stores a timestamp in `date`).
6. **(P3) Ranges:** 1W / 1M / 3M / 6M / 1Y / All.
7. **(P3) Rebuild cost and the file's pins.** `_buildLineChart` stays in the screen, byte for
   byte except its `dotData` block and one new parameter (the pins on
   `titlesData: weightTrendTitlesData(entries),` and `WeightProjectionLine(profile: profile,
   entries: filtered)` stay untouched). Only the chart's call site is wrapped in a `Consumer`
   that watches `photoTimelineProvider`, so an index change rebuilds the chart, not the
   1336-line screen. The caption is drawn inside the same `Consumer`.
8. **(P3) The other weight graphs, named.** Home and the viewer have rings already. The
   Profile tab's weekly-report card sparkline (a 7-point series with no per-day axis) gets
   none: stated as reading 4 for the founder. No PDF or share card draws a weight graph.
9. The nested `lib/features/profile/CLAUDE.md` tier is measured with the classifier on the
   real path before the commit (the root-file glob must not match it).

## 9. Review round 2 (verdict: NOT converged; 2 P1, 3 P2, 2 P3) and the binding changes

Round 2 built the allow-list by grep (the test is buildable and green on today's tree when
the list is computed with one fixed matcher), confirmed that the ring lands on the right drawn
point for the real sort and filter, and that a `Consumer` at the call site breaks no pin.
Binding; this section wins over section 8 and sections 1 to 6.

1. **(P1) No token read and no `ref.listen` in the Reports screen.** The screen has no
   `authUserIdTokenProvider` mention today (its `_kTokenWatchSites` map must stay as it is),
   and `weekly_report_video_and_refresh_issue78_test.dart` forbids `ref.listen` in its
   `initState` window. `ProgressPhotoRepository.refreshIndexIfStale` already returns at once
   with no signed-in user or open session, is single flight per owner, silent and bounded.
   So the refresh is ONE call with no `ref`: from a post-frame callback guarded by `mounted`,
   inside a try (`refreshedAt()` reads the user box), never awaited. It lives in the NEW
   widget of item 2, not in `reports_screen.dart`'s `initState`. Opened before the Hive
   session is open, the call is skipped and not retried for that mount: stated.
2. **(P1) The wiring is proven by behaviour.** New widget
   `lib/features/profile/widgets/report_weight_chart_rings.dart`:
   `ReportWeightChartWithRings({required List<Map<String, dynamic>> entries, required Widget
   Function(Set<int> rings) chart, Future<void> Function()? refresh})`
   (`ConsumerStatefulWidget`). It watches `photoTimelineProvider`, computes
   `reportPhotoRingIndexes` from ITS `entries` (the already-filtered list the screen hands it),
   returns `Column[SizedBox(height: 180, child: chart(rings)), caption when rings is not
   empty]`, and makes the one refresh call of item 1 in `initState` (`refresh` defaults to the
   repository's; a test injects a counter). The screen's call site becomes
   `ReportWeightChartWithRings(entries: filtered, chart: (rings) => _buildLineChart(filtered,
   targetWeight, photoRings: rings))` in place of the `SizedBox(height: 180, ...)`; no
   `Consumer` in the screen and no provider watch in the screen (8.7's `Consumer` is replaced
   by this widget; the screen file then mentions no photo symbol at all, so it needs no
   allow-list entry). Widget test `test/profile/report_weight_chart_rings_test.dart`
   (`ProviderScope` with `photoTimelineProvider` overridden): the rings handed to `chart` for
   a filtered list; the list changes -> new rings; the caption only with a ring; exactly one
   refresh call per mount, none after dispose, a throwing refresh is swallowed; no photos ->
   empty set and no caption. One source pin stays: the screen passes `filtered` to both
   arguments (presence).
3. **(P2) The export test's matcher, fixed:** the regex
   `(?<![A-Za-z0-9_])(ProgressPhoto[A-Za-z0-9_]*|photoTimeline[A-Za-z0-9_]*|photoCheckIn[A-Za-z0-9_]*|weightTrendPhotosOf|progressPhoto[A-Za-z0-9_]*)`
   plus the quoted literals `progress_photo_index`, `progress_photos`, `progress-photos`
   (single or double quotes), over comment-stripped `*.dart`. `ProgressPhotoCopy` and
   `ProgressPhotosScreen` match on purpose (their files are allow-listed with the reason
   "copy" / "the screen"); `featureProgressPhotos` does not match (it starts with `feature`).
   The allow-list is generated with exactly this matcher and reviewed file by file.
4. **(P2) What the scan cannot see, stated in the test's header and the docs:** the JSON
   export dumps `healthBox` values and the profile map wholesale; a future writer that stores
   a photo id or path inside a health row or the profile would be exported without naming any
   symbol. The index lives in `userBox['progress_photo_index']`, which the export does not
   read (pinned: `export_data.dart` contains no `userBox.values` / `userBox.toMap` whole-box
   read; verified at build, and if it has one the test asserts the key is filtered out).
5. **(P2) Mutations added:** the refresh call removed (the call-count case reddens); the
   widget computing rings from an unrelated list; the caption drawn with no ring. A 40-entry
   row in the pure test (Dart's sort is not stable above 32 elements; the last index of a day
   must still be right). The painter test asserts 6 / 2.5 / `AppColors.bg` /
   `AppColors.accent` exactly.
6. **(P3)** A refresh failure shows nothing (as on Home).

Product files, final: `services/report_photo_rings.dart` (pure rule, painter, shown rule, the
caption constant), `widgets/report_weight_chart_rings.dart`, `screens/reports_screen.dart`
(the call site, `_buildLineChart`'s new parameter and `dotData`).

## 10. Review round 3 (verdict: NOT converged; 1 P1, 3 P2, 2 P3) and the binding changes

Round 3 confirmed the call-site swap is buildable as written (`filtered` in scope, one 180 px
box), that no existing pin or gate goes red, and ran the export matcher over `lib/` (30 files
before comment stripping). Binding; this section wins over all earlier ones.

1. **(P1) The dots are ONE pure value.** `reportWeightDotData(int count, Set<int> rings)` in
   the pure file returns the chart's whole `FlDotData` (`show: count <= 30 ||
   rings.isNotEmpty`, `checkToShowDot`, `getDotPainter`); `reportWeightDotShown` and
   `reportWeightDotPainter` stay as its private parts or are folded in. `_buildLineChart`'s
   `dotData:` becomes exactly `dotData: reportWeightDotData(entries.length, photoRings),`.
   Unit tests call the returned object's own `show`, `checkToShowDot(spot, bar)` and
   `getDotPainter(spot, 0, bar, index)`: 30 points and no ring (all shown, old dot); 31 and
   no ring (`show` false); 31 and one ring (`show` true, only that index shown, the ring
   painter there with 6 / 2.5 / bg / accent); 5 points with a ring (all shown, ring on one).
   Two presence pins on the comment-stripped screen: that exact `dotData:` line, and the call
   site's `photoRings: rings`. Mutations: `show` left as `count <= 30`; the call site passing
   `const {}` (pin); the `dotData` line reverted (pin).
2. **(P2) A row that separates "first ten characters".** `'2026-12-01T10:00:00'` with a photo
   on 1 Dec 2026 RINGS (the first ten characters parse); `'2026-12-0'` and `'not-a-date!!'`
   do not. The mutation "the key from the full string" reddens the first row.
3. **(P2) The refresh call, exact.** `refresh` is a nullable constructor argument resolved in
   `initState` (`widget.refresh ?? ProgressPhotoRepository.instance.refreshIndexIfStale`);
   the call is `try { unawaited(refresh().catchError((Object _) {})); } catch (_) {}`
   (a synchronous throw from the user-box read AND an asynchronous failure are both
   swallowed). No token guard. Tests: a refresh that throws synchronously, one that fails
   asynchronously; neither surfaces.
4. **(P2) The export test strips comments with the repo's helper** (`test/helpers/
   read_screen_source.dart`; its string-aware stripper, never a naive cut at `//`), and the
   allow-list is generated from that stripped scan. The two new product files are on it
   (`report_photo_rings.dart`: `photoTimelineDayKey`; the widget: `photoTimelineProvider`,
   `ProgressPhotoRepository`); `reports_screen.dart` is not (it mentions none).
5. **(P2) The export file's pin, exact:** `export_data.dart` contains no
   `userBox.values`, `userBox.toMap` or `userBox.keys` (its only user-box read today is
   `userBox.get('profile')`). 9.4's "else filtered out" branch is dropped.
6. **(P3)** The widget's `Column` has `crossAxisAlignment: CrossAxisAlignment.start` and
   `mainAxisSize: MainAxisSize.min`.

## 11. Review round 4 (verdict: CONVERGED; no P0 / P1, 2 P2, 2 P3) and the binding changes

Round 4 verified `reportWeightDotData` against fl_chart 1.2.0 (public `show`,
`checkToShowDot`, `getDotPainter`; the painter's index is the spot's position and equals
`spot.x.toInt()` here; touched-spot dots use a separate object) and the widget against the
repository's `refreshIndexIfStale` signature. Binding additions:

1. **(P2) The entry's day key, exact:** `date == null || date.length < 10` -> skip;
   `k = date.substring(0, 10)`; `parseDayKey(k) == null` -> skip (`package:icanbefitter/core/
   utils/day_key.dart`: strict, ten characters, a real date); the key is `k`. A photo's key is
   `photoTimelineDayKey(p.day)`.
2. **(P2) The refresh runs directly in `initState`**, inside the try of 10.3 (no post-frame
   hop; 9.1's wording is withdrawn). Tests: the count is 1 right after the first
   `pumpWidget`, and still 1 after the widget is removed and pumped.
3. **(P3) Pins are whitespace-tolerant regexes** on the comment-stripped screen:
   `dotData:\s*reportWeightDotData\(\s*entries\.length,\s*photoRings\s*,?\s*\)` and
   `photoRings:\s*rings`; plus a negative pin: no `FlDotData(` literal left in
   `_buildLineChart`.
4. **(P3) `photoRings` is a REQUIRED named parameter** of `_buildLineChart`.

## 12. Built (2026-12-06) and the mutation run

Built as sections 3 to 11 say. Notes:

- The comment stripper is `stripDartComments` (`test/helpers/dart_source_scan.dart`, string
  aware) for the export test; the screen's presence pins strip with a line cut (the pinned
  lines hold no `//` inside a string).
- The exporter paths, verified: `lib/shared/widgets/video_share_button.dart` and
  `lib/features/ai_coach/services/ai_snapshot_builder.dart` (not the paths guessed in 8.1).
- The reader list has 29 files, generated with the fixed matcher on the tree AFTER the sync
  with `main` (it includes slice 3a's files).

Tests: `test/contracts/report_photo_rings_test.dart` (11), `test/profile/
report_weight_chart_rings_test.dart` (9), `test/contracts/progress_photos_not_exported_test.dart`
(5). The existing pins on `reports_screen.dart` pass unchanged (346 tests across the seven
files of section 2 and the token-site map).

Mutations (17, each alone, exact-count replace, restored and compared): 16 red. Red: a ring
for every index; the key from the full string; the first entry of a day; `< 30`; rings ignored
above 30; `show` left as the count rule; the painter swapped; the refresh removed; no
`catchError`; the caption without a ring; rings from another list; the call site passing no
rings; the unfiltered list; the dot literal reverted; a photo symbol added to
`export_data.dart` (and the same line as a comment stays green, as it must).

Survivor, explained: the `parseDayKey` check dropped. A key that is not a real day can never
equal a photo's day key (those come from `photoTimelineDayKey`), so the check changes no
answer; it is kept so a malformed stored date is rejected by rule rather than by coincidence.
