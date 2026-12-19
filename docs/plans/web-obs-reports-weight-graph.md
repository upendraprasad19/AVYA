# Unit A2: Reports draws the shared weight graph (OI-645, closes it), plan v2

Board: `docs/plans/web-observations-2026-12-07.md` (observations 5, 7, 9, 10; decisions W1 to
W3 and the two answers of 2026-12-07 recorded here as W7 and W8). Part A1 (PR 472, merged)
moved Home and the photo viewer onto `WeightTrendGraph`; its plan
`docs/plans/web-obs-shared-weight-graph.md` section 7 sketched this part.

Tier: **M** by the 4.12.6 list; run with a plan-review record and a code review because one
comment line in `lib/core/copy/progress_photo_copy.dart` (blast radius `account`) is reworded
here (it was held out of A1 for that reason). Execution: inline, worktree
`web-obs-reports-graph`, one pull request. Client only: no stored value, key, sync, migration or
Edge Function.

## 1. Founder decisions this part is built on

- **W7 (Q1, 2026-12-07): yes.** Reports shows the green dot of a photo taken on a day with no
  weigh-in, as Home does, and a tap on a green dot opens the photo (observation 7 was "rings
  not tappable" on Reports).
- **W8 (Q2, 2026-12-07): yes.** The Reports range chips count back from the LATEST weigh-in
  (Home's rule, `weightTrendWindow`), for the graph and for the projection sentence.
- **W9 (asked after review 1, 2026-12-07): the sentence uses ONLY the weigh-ins inside the
  chosen range.** The graph still joins the last weigh-in before the range to the line (so a
  recent weigh-in never stands alone), but that older point is not part of the sentence: with
  a Cut goal, chip `1W`, 82.0 kg eight months ago and 81.0 kg today, counting it would print
  "about 75 weeks", a rate measured over eight months. With fewer than two weigh-in days in
  the range there is no sentence.

## 2. Today (read in code, `main` at `d178a2241`)

**Writer (unchanged):** `HealthWriteService.logWeight` (`weight_<IST date>` rows).

**Reports' reader** (`lib/features/profile/screens/reports_screen.dart`):
- `_buildWeightTrend` (`:739`) reads `NutritionRepository.instance.getWeightEntries(limit:
  9999)` (`nutrition_repository.dart:110`: every health row with a `weight_kg` and a `date`,
  whatever their types), filters `d.isAfter(now - N days)` by the screen's own `_weightFilter`
  state (`:135`, default `3M`; cutoff from TODAY, `_weightFilterCutoff`), shows "Log your
  weight daily to see your trend" under two rows, else `ReportWeightChartWithRings` around
  `_buildLineChart` (`:849`: its own `LineChart`, one spot per ROW at equal spacing, curved,
  filled, date labels by `weightTrendTitlesData` `:68`, gold rings by `reportWeightDotData`),
  then `WeightProjectionLine(profile: profile, entries: filtered)` (`:831`).
- `widgets/report_weight_chart_rings.dart` watches `photoTimelineProvider`, asks
  `services/report_photo_rings.dart` for ring indexes, draws the "Gold ring" caption, refreshes
  the photo index once per mount.

**Home's reader:** `HomeWeightTrendCard` (`lib/features/home/widgets/home_weight_trend_card.dart`)
watches `weightHistoryProvider` (`weightEntriesOf`: a `weight_log` or a row with `weight_kg`,
a NUMBER above 0, a non-empty date; same-day order by `updated_at_ms`, `created_at`, key),
`photoTimelineProvider` and the profile goal, and builds the shared `WeightTrendChart`
(default range `3M`, chips counted back from the latest weigh-in with the last earlier point
carried in, one point per day) with `onPhotoMarkerTap` pushing `PhotoTimelineViewer`.

So the two screens differ in the rows they accept, the range anchor, the points per day, the
x axis, the dots, the chrome and the tap.

## 3. Change

### 3.1 The shared card gets a footer slot (`lib/shared/widgets/weight_trend_chart.dart`)

`final Widget Function(List<WeightTrendDayPoint> inRange)? footerBuilder;` (default null).
When given, the card calls it with the weigh-in days INSIDE the chosen range (W9): a new pure
top-level `weightTrendInRange(List<WeightTrendDayPoint> drawn, Duration? window)` beside
`weightTrendWindow`, which returns `drawn` for `All` and otherwise drops the points before
`drawn.last.day - window` (the same cutoff rule as `weightTrendWindow`: a point ON the cutoff
day is inside; so it drops exactly the carried-in point, when there is one). The result goes
where the built-in "You've reached your goal weight!" row sits; that built-in row is then NOT drawn (the Reports sentence has its own
"reached" wording, `projectionCalloutKind`, and two "reached" lines would stack). Null: today's
card, byte for byte. The builder is called whenever the series is not empty, also with
zero or one point in range.

### 3.2 The host takes the footer and a height (`home_weight_trend_card.dart`)

`HomeWeightTrendCard` gains `footerBuilder` (passed through) and `chartHeight` (default 150,
today's value). Nothing else changes: the same providers, the same photo refresh, the same
viewer push. It stays the ONE host of the weight card (the file name keeps "home": renaming it
moves three inventories for no behaviour; its doc comment says both screens mount it).

### 3.3 Reports (`lib/features/profile/`)

- New `widgets/report_weight_trend_card.dart`: `ReportWeightTrendCard({required profile})`, a
  `StatelessWidget` that returns
  `HomeWeightTrendCard(targetWeight: <profile target, as the screen computes it today>,
  chartHeight: 200, footerBuilder: (inRange) => WeightProjectionLine(profile: profile, entries:
  reportProjectionEntries(inRange)))`, and no `onViewFullHistory`. It names no photo provider and no auth token.
- New pure `services/report_projection_entries.dart`:
  `reportProjectionEntries(List<WeightTrendDayPoint>)` -> `[{'date': 'YYYY-MM-DD',
  'weight_kg': w}]`, oldest first (the shape `WeightProjectionLine` reads; the date is the
  point's UTC calendar day written as a date key).
- `reports_screen.dart`: `_buildWeightTrend()` becomes
  `ReportWeightTrendCard(profile: UserRepository.instance.getProfile() ?? {})`. Deleted from
  the screen: the chip row, `_weightFilter`, `_weightFilterCutoff`, `_buildLineChart`,
  `weightTrendTitlesData` and its two label helpers (`weightTrendKeepsWeightLabel` and the date
  one), the two ring imports; the `fl_chart` import goes if nothing else in the file uses it.
- Deleted files: `widgets/report_weight_chart_rings.dart`, `services/report_photo_rings.dart`.
- `lib/core/copy/progress_photo_copy.dart:66`: the comment's "gold ring" becomes "green dot".

### 3.4 What a user sees on Reports

- The same card as Home: the mono `WEIGHT TREND` header with the latest weight, the chips, the
  legend, every real weigh-in as a gold dot, photo days green (a photo-only day too, W7), the
  date-proportional axis, the round-step left labels, the goal line with its `Goal: 75kg`
  label, the real weight and date in the tooltip. Taller than Home (200 px plot).
- A tap on a green dot opens the photo viewer (W7).
- The chips count back from the latest weigh-in (W8): a user who last weighed in 40 days ago
  sees their last stretch on `1W` and its sentence, where today they see "Log your weight daily
  to see your trend".
- The projection sentence is computed from the weigh-in days inside the range (W9): one per
  day (a same-day pair counts as its later row; the old same-day order was an unstable sort by
  date string, the new one is `weightEntriesOf`'s), NOT the older point the graph joins in.
  Its words and rules (`projectionCalloutKind`, the half-week rule, Maintain's distance line,
  the "as of" suffix) are unchanged. A graph of two points of which one is the joined-in older
  weigh-in has no sentence.
- No second "reached" line: with the footer the card's own "You've reached your goal weight!"
  row is not drawn on Reports, also in the cases where the sentence draws nothing (a Cut or
  Build series shorter than half a week, one weigh-in in range). Reports shows nothing there
  today either.
- The sentence reads the profile the screen read in its build (as today); the graph's goal
  line and goal come from the host's own inputs. After a goal or target edit elsewhere the
  two agree again at the screen's next build (as today for the sentence).
- With no weigh-in: "Log your weight to see trends here"; with one drawn point: the weight and
  "Log again to see your trend line" (the shared card's states) and no sentence
  (`WeightProjectionLine` needs two entries).
- Rows the old reader accepted and the shared one refuses (a weight of 0 or below, a weight that
  is not a number, an empty date) are no longer drawn or counted.
- The card now follows a weigh-in logged elsewhere at once (it watches the provider; the screen
  read the repository in its build).

## 4. Tests

1. `test/contracts/report_projection_entries_test.dart` (pure): the map shape and order; a
   date key with zero padding; an empty list.
2. `test/widgets/weight_trend_chart_footer_test.dart`: `weightTrendInRange` pure cases (All;
   a carried-in point dropped; a point ON the cutoff day kept; no carried-in point: nothing
   dropped; an empty list). With a `footerBuilder` the card calls it with exactly the in-range
   days (for `3M`, and after a tap on `1W` where the graph draws the carried-in point and the
   builder does not get it; called with ONE point when only one is in range), shows its widget, and does NOT show the built-in reached row for a reached
   target; without it the built-in row shows (today's behaviour).
3. `test/profile/report_weight_trend_card_test.dart` (pumps `ReportWeightTrendCard` in a
   `ProviderScope` with `weightHistoryProvider` / `photoTimelineProvider` /
   `userProfileProvider` overridden, as `test/home/home_weight_trend_card_test.dart` does):
   - a Cut profile with a falling series: the sentence under the graph is the one
     `WeightProjectionLine` gives for the DRAWN points (computed in the test from the same
     pure functions), and it changes when the chip changes;
   - W8: the latest weigh-in 40 days before today, three weigh-ins in its last week, chip
     `1W`: the graph and a sentence (the old reader showed the empty state);
   - W9: the founder's example (82.0 eight months before, 81.0 latest, chip `1W`): the graph
     draws two points and NO sentence; on `All` the sentence is there;
   - W7: a photo on a day with no weigh-in draws a green dot (the second bar exists);
   - a tap on a green dot pushes `PhotoTimelineViewer`;
   - no weigh-in and one weigh-in: the shared states, no sentence;
   - the plot is 200 px high; no "View full history" link.
   The card reads `target_weight_kg` and `primary_goal` from the profile map it is GIVEN, so
   the test passes a map and needs no Hive profile.
4. `test/contracts/maintain_weight_callout_behavioral_test.dart`: its screen pin
   (`:738` the argument text `WeightProjectionLine(profile:profile,entries:filtered)` and
   `:741` exactly one call) is REPOINTED, both lines, to the new card file with the new
   argument text
   (`WeightProjectionLine(profile:profile,entries:reportProjectionEntries(inRange))`), and a pin
   that `reports_screen.dart` mounts `ReportWeightTrendCard(` once and holds no
   `WeightProjectionLine(`.
5. The one-graph pin of `test/widgets/weight_trend_graph_test.dart` widens: no file under
   `lib/features/profile/` or `lib/features/home/` builds a `LineChart(` whose file also names
   `weight` in its path, and `reports_screen.dart` names neither `_buildLineChart` nor
   `weightTrendTitlesData` (presence only).
6. Deleted with their subjects: `test/contracts/report_photo_rings_test.dart`,
   `test/profile/report_weight_chart_rings_test.dart`,
   `test/profile/weight_trend_axis_labels_test.dart`. Inventories updated:
   `test/contracts/progress_photos_not_exported_test.dart` (two files leave),
   `test/contracts/signed_out_provider_rebuild_behavioral_test.dart` (no count changes: the new
   files do not name the token).
7. `test/home/home_weight_trend_card_test.dart` gains one assertion: Home's plot is 150 px
   high (the host's default must not move).
8. `reportProjectionEntries`: a point whose day is `DateTime.utc(2026, 3, 29)` gives
   `2026-03-29` whatever the device zone (the key is built from the UTC day's own parts).

Mutations (rule 21), each applied and run against the named test, compile errors not counted:
the footer given the full series instead of the range (2, 3); the footer given the drawn
window WITH the carried-in point (2, 3); `weightTrendInRange` dropping the point on the cutoff
day (2); the host's default height changed to 200 (7); the Reports card passing
`onViewFullHistory` (3); the built-in reached row still drawn beside a
footer (2); the footer not drawn (2); the host not passing the footer (3); the host passing
`onPhotoMarkerTap: null` (3); `reportProjectionEntries` reversed (1); its weight key misnamed
(1, 3); the Reports card passing the profile's goal as the target (3); the plot height left at
150 (3); the screen still drawing its own chart (4, 5).

## 5. Documents

Slim diagnose doc is not owed (no defect: a product change on the founder's answers; the
commit is `feat`), but the registry row `weight_trend_home_chart` gains the Reports reader and the footer, the
SECOND registry reader row of `reports_screen.dart` `_buildWeightTrend` (under the projection
callout concept, "hands the raw profile map and the filtered weigh-ins ... exact arguments
pinned") is rewritten for the new card,
`lib/features/profile/CLAUDE.md` (the `reports_screen.dart` bullet's rings paragraph, the
axis-label pitfall row, and the `goal_target_weight_agreement` row's "hands over `profile:
profile, entries: filtered`" are rewritten for the shared card), `lib/features/home/CLAUDE.md` (layout line 7 and the `weight_logs` row: "Reports joins in PR
A2" becomes fact; the host is mounted by Reports too), `docs/architecture/functionality-flow.md` if it names the
Reports chart, `docs/naming_conventions.md` (the photo dot row: Reports joins),
`docs/plans/weight-photo-timeline.md` (slice 3c's rings on Reports replaced), the board
(W7, W8, W9, unit A done), OI-645 closed and archived, `docs/plan-reviews/web-obs-reports-graph.md`,
the registry line ranges of `reports_screen.dart` recomputed from a line map.

## 6. Out of scope, and one deletion

- The Weekly Report's sparkline card (`weeklyReportDataProvider`, forward-filled) is a different
  surface with its own rule; not a weight GRAPH of weigh-ins.
- `NutritionRepository.getWeightEntries` (`nutrition_repository.dart:110`) has no other caller
  in `lib/` (grep 2026-12-07): it is DELETED with its only reader, together with any test that
  exists only to exercise it (the build greps `test/` first and lists them in the commit).
- `scripts/check_god_screen_max_lines.dart` lists `reports_screen.dart`; the build checks
  whether it pins a count and lowers it if so. The context budget is checked after the three
  nested rule files change. The tier is classified from the diff's paths
  (`blast_radius_from_diff.dart`), not from this text.

## 7. Review rounds

- Round 1 (one context-blind seat, v1): converged, no P1; two text-level P2. (1) The joined-in
  older weigh-in would have set the sentence's rate over a gap of months on a short chip: asked
  of the founder, answered as W9 (the sentence uses only weigh-ins inside the range), which is
  a small design change (`weightTrendInRange`, the builder's argument) and gets round 2. (2)
  Pins and rows the plan missed: a second registry reader row, both lines of the maintain
  test's pin, three places in the profile rule file, two in the Home one. P3: the mutants that
  would have survived (host default height, `onViewFullHistory`, a local-zone date key, zero
  or one point) each have a test now; the profile capture is stated in 3.4.
- Round 2 (one context-blind seat, v2): **converged**, no P1, no design-changing P2; its
  corrections are section 8 and bind the build.

## 8. Binding amendments from round 2

1. **No second cutoff rule.** `weightTrendInRange` (3.1) is NOT built: a UTC-day rule can
   disagree with `weightTrendWindow`'s local-midnight cutoff by one boundary day on a device
   in a DST zone (a weigh-in exactly N days before the latest one, across a fall-back date),
   and the sentence would then count the very point the graph joined in. Instead the body of
   `weightTrendWindow` moves into `weightTrendWindowParts(entries, window)` returning
   `({WeightTrendPoint? carried, List<WeightTrendPoint> inWindow})`; `weightTrendWindow`
   returns `[if (carried != null) carried, ...inWindow]` (identical for every caller), and the
   card hands the footer `weightTrendDays(parts.inWindow)`. The graph's joined-in point and
   the sentence's range are then one decision. The pure cases of test 2 are cases of the
   parts: `All` (no carried point); a carried point; no earlier point; one point; and ONE
   fixture with the carried point exactly one day before the cutoff day and an in-window point
   ON the cutoff day (the off-by-one mutants in both directions).
2. The footer is called with ONE OR MORE in-range days (the latest weigh-in is always in
   range); "zero" in 3.1 is unreachable and is not tested.
3. Stated consequences of reusing Home's window, all following from W8 / W9: the cutoff day
   itself is inside the range (`1W` spans the latest weigh-in's day and the seven before it;
   Reports' old filter excluded the cutoff instant); a user whose only two rows are on ONE
   day has one point and no sentence (a Maintain user lost nothing they could act on: the
   distance line returns with the next day's weigh-in); the date in a Cut / Build sentence is
   still counted from today while the rate is from the latest stretch (as `All` always did);
   a stored date with a time part now gets a strict date key, so Maintain's "as of" suffix can
   appear where it could not be read before; a user with weigh-ins and no target sees the
   graph with no goal line and no sentence (as today, apart from the card).
4. Test 8's "whatever the device zone" cannot be shown on a machine pinned to IST: it becomes
   a source pin, presence only (the file builds the key from `day.year` / `month` / `day` and
   contains no `toLocal` and no `DateTime(` constructor), next to the behavioural case.

## 9. Changed while building

- Amendment 8.4's date key is not written by hand from `day.year` / `month` / `day`: the
  date-key gate (`scripts/check_local_date_key_drift.dart`) refuses a hand-rolled
  `YYYY-MM-DD`. The key is `istDateStr(p.day)`. `day` is a UTC midnight
  (`weightTrendDay`), and `istDateStr` adds 5:30 to the UTC instant without reading the
  device zone, so it names the same calendar day on every device. The source pin is
  now that exact call, with no `toLocal` and no `DateTime(` constructor in the file.
