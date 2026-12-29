---
paths:
  - "providers/week_recap_provider.dart"
  - "providers/weekly_report_data_provider.dart"
  - "screens/profile/export_data.dart"
  - "screens/reports_screen.dart"
  - "screens/week_recap_screen.dart"
  - "services/share_user_data_export.dart"
  - "services/user_data_export.dart"
  - "services/week_recap.dart"
  - "services/weekly_report_refresh_policy.dart"
  - "widgets/nutrition_on_target_card.dart"
  - "widgets/one_forecast_line.dart"
  - "widgets/readiness_trend_card.dart"
  - "widgets/report_weight_trend_card.dart"
  - "widgets/weekly_aim_pips.dart"
  - "widgets/weekly_report_card.dart"
---

# Reports, weight graphs and the weekly report

## What lives here

- `reports_screen.dart` — "Coach's Weekly Dispatch" (PRO; 1 free lifetime report) — sparklines + protein/calorie/workout trend. Issue #78 (`d7b2e5`): NO video row (`video-status` is a 410 stub; the video stack stays dormant) and NO manual regenerate (a back button instead). The open-time refresh is PRO-only (`gateAndVerify`, `onFree` is a no-op, so a free user's one report is spent only by the explicit Generate tap) and at most once per IST day (`shouldSilentRefreshWeeklyReport`, `services/weekly_report_refresh_policy.dart`) because every refresh is one thinking-on Gemini call and the server has no PRO per-day cap. One `weekly-report` call at a time ACROSS screen instances via `WeeklyReportCallGate` (an observable, so a screen opened mid-call wakes and re-reads the cache; 120s call timeout; a spent free report is recognised by the 403 body code `NOT_PRO`, `isLifetimeFreeReportSpent`). Copy lives in `WardroomCopy.reportCard*`. **The weight card (OI-645 part A2, plan `docs/plans/web-obs-reports-weight-graph.md`):** `_buildWeightTrend` returns `ReportWeightTrendCard(profile:)` (`widgets/report_weight_trend_card.dart`), which is the SAME card as Home: it mounts the one host `HomeWeightTrendCard` (`lib/features/home/CLAUDE.md`, row `weight_logs`: the same weigh-ins through `weightHistoryProvider`, the range counted back from the LATEST weigh-in, every real weigh-in a gold dot, photo days green incl. a photo on a day with no weigh-in, a tap on a green dot opens the photo viewer; the photo lane of OI-648 above the plot, 26 px, only for a user with a photo) with a 200 px plot and the ONE goal sentence as its footer (`OneForecastLine` through `WeightTrendChart.footerBuilder`), the same for every range; with a footer the card's own "reached your goal weight" row is not drawn. The screen has no chart, no chips and no `fl_chart` import of its own; `report_weight_chart_rings.dart`, `report_photo_rings.dart` and `NutritionRepository.getWeightEntries` are deleted. Tests `test/profile/report_weight_trend_card_test.dart`, `test/widgets/weight_trend_chart_footer_test.dart`. **Export rule (founder D16):** no exported or shared file contains a progress photo; `test/contracts/progress_photos_not_exported_test.dart` lists every lib file that names a progress-photo symbol and fails on a new one (presence only; it cannot see a photo id stored inside a health row or the profile, which the JSON export dumps whole). A future export or share that could include photos leaves them out unless the user turns them on.

- `week_recap_screen.dart` (first month 5): the free user's Sunday recap and its one aim; `hasWeekRecapProvider` = signed in, not PRO, not switched off (`disable_week_recap`). On a Sunday it tells this week, else the one that ended last Sunday; the aim is asked on Sunday and Monday only. Nothing on it is red. The numbers use the app's own rules (`stripDayOf`, `hitOf`, `exercisePrRowsOf`): never count here in another way. Tests `test/profile/week_recap_test.dart`.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `user_weekly_aims` (first month 5) | `lib/core/services/weekly_aim_store.dart` `WeeklyAimStore.take` | `weekRecapProvider`, `homeAimProvider` (Home's card, `lib/features/home/widgets/weekly_aim_card.dart`) |
| `weight_logs` | `health_write_service.dart` (via Profile → Edit Weight or chat) | `weeklyReportDataProvider` (forward-fill), home `WeightTrendChart`. ⚠ **Bug b1bfea (2026-09-28):** `weeklyReportDataProvider` had ZERO invalidation anywhere before this date — fixed for the day-rollover leg only (`DayRolloverObserver._doRolloverWithRef`); since OI-267 (`ed1410`) the provider listens to the three boxes it reads (`rebuildAfterWrites`, `lib/shared/providers/after_box_writes.dart`): any write, by whomever, and it is worked out anew while somebody looks. The big numbers of CALORIES and PROTEIN are the averages of `weekOnTargetProvider` (complete days only, as in the weekly AI report), never a sum or mean of this series. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Weekly Report sparkline dips to 0 between weigh-ins | By design only for calories/protein/workouts (zero-fill = genuinely no activity). Weight series is **forward-filled** from last known — if you see it dropping to zero on un-weighed days, `weeklyReportDataProvider` has regressed. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Reports and Home weight graphs differ (points, range, dots, labels) | They cannot: Reports mounts Home's host (`ReportWeightTrendCard` -> `HomeWeightTrendCard` -> `WeightTrendGraph`). Never give Reports a chart, a chip row or a weigh-in reader of its own again (it had all three until OI-645: rows by a looser reader, a range counted from today, labels that overlapped, diagnose `e5b9d1`). The axis-label rule is `weightTrendYAxis` (`lib/shared/widgets/weight_trend_axis.dart`). | diagnose `12df59`, `test/widgets/weight_trend_graph_test.dart` (the one-graph pins) |

## Tests pinning the rules here

- `test/contracts/weekly_report_video_and_refresh_issue78_test.dart` (issue #78 / `d7b2e5`: BEHAVIORAL once-per-IST-day policy incl. the IST-midnight boundary and the real no-Z stamp, the `WeeklyReportCallGate` (second call skipped, throw/timeout clear, listeners told), and the NOT_PRO helper; source pins, presence only, for the removed video/regenerate, the gated `_refreshOnOpen`, the gate wiring and the copy)
- `test/profile/weekly_report_row_opens_test.dart` (the row: closed at first, the tiles and the way to the full report, the average of the full days with their number, the free first report)
- `test/profile/weekly_report_row_on_profile_test.dart` (the same row on the real screen: the free report is remembered, the next tap asks for PRO)
- `test/contracts/weekly_report_data_behavioral_test.dart` (every write to the three boxes reaches an open row)
