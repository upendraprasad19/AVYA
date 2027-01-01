# Weight photo timeline, slice 2a: weekly and monthly average points on the Home weight graph

> **SUPERSEDED 2026-12-07** (founder decision W2, `docs/plans/web-observations-2026-12-07.md`, OI-645): the
> averaged points, the caption and the `avg` tooltip are removed; every range draws every real
> weigh-in. This file is the record of what slice 2a built.

Programme board: `docs/plans/weight-photo-timeline.md`, decision **D7**: "Home weight graph
density: short ranges show every weigh-in, up to 6 months weekly AVERAGE points, around 1 year
monthly AVERAGE points." Branch / worktree `weight-photo-viewer` (this slice's commits only).

- Why its own slice: it is the part of slice 2 that needs neither photos nor the on-device photo
  store (slice 1b). The markers and the viewer (slice 2b) are planned with 1b and build on the
  points this slice produces.
- Tier: **M** (`lib/shared/widgets/**` is outside the S filter). Blast radius measured on the
  touched path: `feature`. Plan review x2, gate loop + CI; no B-pass and no plan-review record is
  required at `feature` tier.
- Execution mode: **inline**. Not a bug fix: no diagnose doc. No stored value, no writer: nothing
  for the SoT registry. No server, no migration.

## 1. What the user sees

On the Home WEIGHT TREND card, per range chip:

| Chip | Points drawn |
|---|---|
| 1W, 1M | every weigh-in (as today) |
| 3M, 6M | one point per IST week (Monday to Sunday): the average of that week's weigh-ins |
| 1Y | one point per calendar month: the average of that month's weigh-ins |
| All | by the span between the first and last weigh-in: up to 31 days every weigh-in, up to 183 days weekly, longer monthly |

- A small caption under the chips says which it is: `WEEKLY AVERAGE` / `MONTHLY AVERAGE` (nothing
  for every-weigh-in). So a last dot that differs from the header's latest weigh-in is explained.
- The header number stays the LATEST WEIGH-IN, and "You've reached your goal weight!" stays
  judged on it. Unchanged.
- Touching a point: every-weigh-in mode is as today (`78.4 kg` / `7 Dec`). An averaged point
  shows `avg 78.4 kg` and its period: `Week of 30 Nov` (the Monday) or `Dec 2026`.
- A week or month with one weigh-in is that weigh-in's value. A period with none has no point
  (the line connects its neighbours, as a gap between weigh-ins does today).

## 2. Ground truth (base 3f3cace6f)

- `lib/shared/widgets/weight_trend_chart.dart` (381 lines): `WeightTrendPoint {date, weight}`
  (line 8), the pure `weightTrendWindow(entries, window)` (line 22: sort, window anchored at the
  latest sample, carry the last pre-window point in), `_ranges = ['All','1Y','6M','3M','1M','1W']`
  with `_range = '3M'` as the start (line 85-86), `_rangeWindow()` (line 93), `build` computes
  `shown` from `weightTrendWindow` (line 134-137) and `_buildChart(shown, target)` (line 246)
  plots x = days since the first shown point, shows dots when `spots.length <= 30`, and builds the
  tooltip from `s.y` and `first + s.x days` (line 327-337).
- Users: `home_screen.dart` `_buildWeightSparkline` (line 1005) is the only `WeightTrendChart`.
  `pr_trend_sheet.dart` uses only `weightTrendWindow`. The Reports screen has its own chart.
- Test: `test/contracts/weight_trend_chart_gap_connect_test.dart` (the window function).
- Dates are IST date keys (`YYYY-MM-DD`) written by `HealthWriteService.logWeight`, one row per
  day at most in the list the chart gets (`weightEntriesOf` orders a same-day pair; the chart
  treats each as a point). The chart parses them with `DateTime.parse` as plain calendar dates.
- A different rule that must NOT be confused with this one: the 7-day MEAN that decides the
  nutrition-target refresh (`recentWeighInKgs`, `weigh_in_target_refresh.dart`) is a trailing
  window ending today. This slice's weekly point is a CALENDAR week for display only. Nothing the
  coach states reads either through this chart (rule 25: no coach number is added or changed).

## 3. Design

All new logic is pure and top-level in `weight_trend_chart.dart`, next to `weightTrendWindow`.

```dart
enum WeightTrendGranularity { daily, weekly, monthly }

/// The granularity a range chip draws (D7).
WeightTrendGranularity weightTrendGranularityFor(String range, List<WeightTrendPoint> sortedAll)

/// One drawn point: the average of [count] weigh-ins of one period.
class WeightTrendBucket {
  final DateTime periodStart; // the Monday, or the 1st of the month; the day itself for daily
  final DateTime at;          // x position: the LAST weigh-in day of the period
  final double weight;        // the mean of the period's weigh-ins
  final int count;
}

List<WeightTrendBucket> weightTrendBuckets(List<WeightTrendPoint> sorted, WeightTrendGranularity g)
```

- `weightTrendGranularityFor`: `'1W'`, `'1M'` -> daily; `'3M'`, `'6M'` -> weekly; `'1Y'` ->
  monthly; anything else (`'All'`) -> by `last - first` in days of the WHOLE sorted series:
  `<= 31` daily, `<= 183` weekly, else monthly; fewer than two points -> daily.
- **Calendar days are UTC days.** Every date in the new code is `DateTime.utc(y, m, d)` built
  from the `YYYY-MM-DD` key (`weightTrendDay`, null when unparseable), never `DateTime.parse`
  (local midnight): a `Duration` step or `difference().inDays` on local midnights is off by one
  around a DST change on the device (the `istWeekMondayOf` trap, OI-390). `periodStart`, `at`
  and the chart's x (`at.difference(first).inDays`, now exact) all use it.
- `weightTrendBuckets`: input is the output of `weightTrendWindow` (sorted, unparseable dates
  already dropped, the carry-forward anchor included). Group consecutive points by period key:
  weekly = the Monday of the point's UTC day (`day.subtract(Duration(days: day.weekday - 1))`,
  exact in UTC); monthly = `(year, month)`; daily = the day itself. `weight` = the arithmetic
  mean, unrounded (the chart prints one decimal), EXCEPT in daily mode, where a same-day pair
  keeps the LATER row (the one the header shows as latest), so daily is "every weigh-in day".
  `at` = the last point's day in the group: the right-most point then sits on the latest weigh-in day, so the x-axis still ends
  where it ends today, and the carry-forward anchor (alone in its own period, or averaged with
  its period's later in-window weigh-ins) still gives the line something to connect to.
- **One decision per build:** the pure
  `weightTrendPlot(windowed, requested) -> ({WeightTrendGranularity granularity,
  List<WeightTrendBucket> buckets})` buckets with the requested granularity and, when that gives
  fewer than 2 buckets in an averaged mode, returns the DAILY buckets with `granularity: daily`
  (a user with 4 weigh-ins inside one week on 3M sees those 4 points, not a lone average). The
  caption, the tooltip and the points all read that ONE returned granularity, so they cannot
  disagree. It is a pure function of (entries, chip): no state, no flicker.
- `_WeightTrendChartState.build` calls `weightTrendPlot(weightTrendWindow(entries,
  _rangeWindow()), weightTrendGranularityFor(_range, allPts))`; `_buildChart` takes the buckets
  (x from `at`, y from `weight`) and the granularity. The single-point fallback ("Log again to
  see your trend line") is judged on the bucket count.
- **Invariant:** x is strictly increasing in every mode (periods are disjoint and in order, `at`
  is each period's last day, and daily holds one bucket per day).
- `weightTrendWindow` gains a STABLE tiebreak (a same-day pair keeps its input order; Dart's
  `List.sort` is not stable above 32 elements), so "the later row of a same-day pair" is defined
  for the header's latest value and for daily mode. Its results for distinct days are unchanged.
- Caption: one `Text` under the chips row, `monoXs`, `textMute`, only for weekly / monthly.
- Tooltip: built from the touched spot's INDEX into the bucket list (`s.spotIndex`, which is
  `bar.spots.indexOf(spot)` in fl_chart 1.2.0), not from `s.x`, so the period label comes from
  `periodStart`. An index of -1 or past the end falls back to the value-only line.
- Copy: `WEEKLY AVERAGE`, `MONTHLY AVERAGE`, `avg`, `Week of` are literals in the widget, beside
  its existing literals (`WEIGHT TREND`, `Log again to see your trend line`).

## 4. What does not change

`weightTrendWindow`'s results for distinct days (and so the PR trend sheet), the header value, the goal line and the
goal-reached line, the range chips and the starting range, the Reports chart, every stored value.

## 5. Risks

| Risk | Cover |
|---|---|
| The last dot (an average) differs from the header (the latest weigh-in) and reads as a bug | The caption; the tooltip says `avg`. |
| A week boundary bug (Sunday grouped with the next Monday) | Pure function table: Sunday and the following Monday land in different buckets; a year-end week (Mon 28 Dec 2026 to Sun 3 Jan 2027) is ONE bucket; month ends. |
| Averaging hides the newest weigh-in on 3M (the default range) | Stated behaviour (D7); the header still shows it and 1M / 1W show every weigh-in. |
| A sparse user (few weigh-ins) loses the line | Fewer than 2 buckets -> daily for that render. Test. |
| The carry-forward anchor merged into the first in-window week changes the lone-dot fix | Test: one in-window weigh-in after a long gap on 3M still yields 2 points and a line. |
| Tooltip index out of range | `spotIndex` is bounds-checked; a miss falls back to the value-only line. |

## 6. Tests (as built)

1. `test/contracts/weight_trend_buckets_test.dart` (pure, hand-written expectations):
   granularity per chip; `All` at spans 31 / 32 / 183 / 184 days and with 0 / 1 points; weekly:
   Sunday vs the Monday after, the mean of 3 values with `at` = the last day and `count`, the
   year-end week, a week with one point, the mean over DAYS (a same-day pair counts once, as its
   later row), a week holding a clock-change date (a pure date table: zone independence is by
   construction, the function never reads the zone, and a UTC-to-local mutation is invisible
   under the pinned IST zone, so it is self-attested); monthly: 31 Jan vs 1 Feb, Dec vs Jan;
   daily: one bucket per day, the later row of a pair; empty in, empty out; an unparseable date
   skipped and a date the window accepts kept; `at` strictly increasing in every mode;
   `weightTrendPlot`: 4 buckets drawn, 3 buckets -> daily, monthly the same, daily stays daily,
   the anchor + one weigh-in stay 2 points, an anchor sharing the first week is averaged in;
   caption and tooltip text per granularity.
2. `test/widgets/weight_trend_chart_density_test.dart` (the real widget, spots read from
   `tester.widget<LineChart>(...).data`): 3M with 8 weeks shows `WEEKLY AVERAGE`, 8 spots with the
   means as y and each week's last day as x, and the header on the latest weigh-in; 1M no caption,
   one spot per day; 1Y `MONTHLY AVERAGE`; 14 days on 3M -> 14 spots and no caption; one weigh-in
   after a long gap -> 2 spots; a same-day pair alone -> the single-point message; the tooltip
   through `getTooltipItems` for a weekly spot, a spot with index -1 (value only) and a daily
   spot; the card height is the same on an averaged and an every-weigh-in chip.
3. `test/contracts/weight_trend_chart_gap_connect_test.dart`: + the stable tiebreak, on 56 rows
   in reverse date order (a fixture of 32 rows or fewer passes without the tiebreak: `List.sort`
   is an insertion sort up to there).

Mutations run (rule 21), each applied (`count == 1`), compiled and reddening at least one test:
week starts Sunday (8 red); mean -> last value (8); `at` -> first day (3); `All` thresholds
`<= 32`, `< 31`, `<= 184`, `< 183` (1 each); fallback removed (5); minimum 5 instead of 4 (2);
3M -> daily (3); caption from the requested granularity (2); tooltip from the requested
granularity (1); stable tiebreak removed (1); same-day collapse removed (3); same-day keeps the
earlier row (3); tooltip index lower bound removed (1); caption line not reserved (1); monthly
key ignores the month (4).

## 7. Docs

`lib/features/home/CLAUDE.md` (layout row 7 and the `weight_logs` reader row: the averaged
points and that they are display only), the programme board rows.

## 8. Open points for the reviewers: answered

1. `at` = the last weigh-in day: confirmed, strictly increasing (test).
2. No existing test or golden reads the chart's point list or tooltip (both rounds).
3. `LineBarSpot.spotIndex` is `bar.spots.indexOf(spot)` (fl_chart 1.2.0), an index into
   `spots`, unaffected by `isCurved`.

## 9. Round 1 (2026-12-06, verdict: converged, no P0 / P1) and what the plan took from it

- P2 week key on local-midnight `Duration` arithmetic: all new date math is on UTC calendar days
  (section 3); x is computed from them too. Test: a week holding a spring-forward day groups by
  its calendar dates whatever the device zone (the function never reads the zone).
- P2 caption vs the sparse fallback: one `weightTrendPlot` decision per build (section 3). Test:
  the fallback case shows no caption.
- P3 same-day pair: daily keeps the later row; stable tiebreak in `weightTrendWindow`. Test.
- P3 stated on purpose: with weekly points the left edge of "3M" can start after the 90-day
  cutoff (the first bucket sits on its last weigh-in day), and a first bucket can average the
  carry-forward anchor with in-window days of the same week; "reached your goal" is judged on the
  raw latest weigh-in while the last dot is an average; 3M with under a month of data still
  draws weekly points (D7 as worded) unless that leaves fewer than 2.
- Tests added to section 6: strictly increasing `at`; the anchor alone and the anchor sharing a
  bucket; the tooltip text for a weekly and a monthly bucket through `getTooltipItems`
  (`tester.widget<LineChart>(...).data`, as `pr_trend_widgets_test.dart` does); a -1 index.
- Confirmed by the reviewer: no existing test pumps `WeightTrendChart` or pins its text; no coach
  or Edge Function code states a weekly or monthly weight average (rule 25 not touched).

## 10. Round 2 (2026-12-06, verdict: converged, no P0 / P1) and what the build took from it

Sections 1 and 3 above are the round-1 design; where this section differs, this section and the
code are what shipped.

- P2 the "fewer than 2 buckets" fallback drew 2 or 3 averages where today's chart draws every
  weigh-in (a new user with 14 days on 3M): an averaged mode is drawn only with at least
  `kWeightTrendMinAveragedBuckets` = 4 points, else every weigh-in day. D7 "where there is
  enough data".
- P2 the mean was over rows: buckets first keep one value per day (the later row), then average
  over days; `count` is days.
- P2 round-1 tests lived only in section 9: section 6 now lists every test and mutation as built.
- P2 the tiebreak fixture: 56 rows, mutated (1 red).
- P2 the zone test: reworded as a calendar-date table; UTC-to-local is self-attested.
- P2 two parsers: `weightTrendDay` uses the SAME lenient parser as `weightTrendWindow`
  (`DateTime.tryParse`, then the UTC day of its parts), so no point survives the window and is
  dropped by the bucketer; a null day is skipped. `utcDateOfIstDateStr` / `istWeekMondayOf` are
  not reused for that reason (they are stricter); the Monday arithmetic is the same UTC step.
- P3 the window cutoff is unchanged and local (a DST device can move the boundary day by one, as
  before this slice).
- P3 layout: the caption line is always reserved (the 14 px gap under the chips is now a fixed
  18 px line), so switching chips does not move Home. Test.
- P3 docs: `lib/features/home/CLAUDE.md` layout row 7 and the `weight_logs` row.

