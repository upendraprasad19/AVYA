# Reports: the Captain's Log first, the Weekly Report as a row that opens, the Progress Review inside the log

The founder's words, 2026-12-28, looking at the web app: shrink the Weekly Report, so that a tap opens the four tiles of today and VIEW FULL REPORT below them the full report; move the Captain's Log to the top of Reports; show the average of the last 7 days instead of today's calories and protein ("yes"); "can we make progress review a subpart of Captains log?". Risk class account (`app_router.dart`, `progress_review_copy.dart`). OI-267 is closed with it (`ed1410`). Inline, one worktree.

## 1. What changes
| | Before | After |
|---|---|---|
| Reports | Weekly Report card; then Predictions, Progress Comparison, Photos, Progress Review, Captain's Log | one card: **Captain's Log**, **Weekly Report**, Predictions, Progress Comparison, Photos |
| Weekly Report | a card of its own, always open | a row with a down arrow; a tap opens the tiles and the button, another closes them; closed when the app starts |
| The tiles | read once, then unchanged until the next day or start | follow every log, whoever writes it (screen, sheet, coach, sync, restore) |
| Calories, Protein | today's sum, 0 before the first meal | the average of the full days of the last seven, as AVG CALORIES / AVG PROTEIN, and a line below the tiles: "Calories and protein: average of 5 full days. Today counts once it is over."; a dash and what is missing without a full day; the curves stay the seven days |
| Progress Review | a row of Reports, `/profile/progress-review` | a row of the Captain's Log under the suggestion cards, `/profile/captains-log/progress-review` (and `/all`); back leads to the log |

Unchanged: weight and workouts of the tiles, who sees the full report (first one free, then PRO, with the PRO chip on the row), "Available after Week 1" (nothing to open then), the empty line for a week without logs; what a review says, whom it is free for, its limits, the server, and Home's notice, which opens the review itself. The old address leads to the new one, for a tab or bookmark of the web app, as the router does for other retired paths. Predictions leaves with its own pull request (721).

## 2. How
- `WeeklyReportCard` (`widgets/weekly_report_card.dart`) keeps its name and its parameters. It draws a `ProfileRow` and, when open, the tiles and the button. The provider is watched only while the row is open.
- `rebuildAfterWrites` (`lib/shared/providers/after_box_writes.dart`) has a provider worked out anew after any write to the boxes it reads. Writes within a quarter of a second count as one, so a restore that writes its rows one after the other does not have the week worked out for each; while nobody looks, nothing is worked out. `WeeklyReportDataNotifier` uses it for its three boxes, `weekOnTargetProvider` for the food log (a sync writes a meal without telling the providers it watches). After a restore, which may have closed and reopened a box, both listen anew. No call site and no widget has to know (the open entry counted more than fifteen sites).
- The averages are the app's own: `weekOnTarget` (the Reports screen's "Nutrition on target") hands on `avgCalories` and `avgProtein` over its complete days, by the History screen's `averageOf`. The weekly AI report behind the button averages the same days (`completeDayAverages`), so the row and the report cannot say two things. A complete day is one with at least a quarter of its calorie target, or 300 kcal without a target; today is never one.
- `profile_content.dart` puts the rows into one `_buildCard`.
- The review's two routes are children of the log's. Opened from Home, the log is therefore built under the review: `_tellHome`, which marks the log's entries as read, waits until the log is the route on top (`ModalRoute.isCurrentOf`). The review's own link "open Captain's Log" goes up to that log instead of putting a second one on top; back from there is Profile.

## 3. Tests
New: `test/profile/weekly_report_row_opens_test.dart` (closed at first and nothing read, neither series nor averages; the tiles and the way to the report; the averages with their days, one day, none; before the first week; free first report and PRO; the averages move while it is open; one button for a screen reader; no word of upgrading in a build without purchases), `test/profile/weekly_report_row_on_profile_test.dart` (the real screen: the free report is remembered, the next tap opens the PRO sheet), and in `test/contracts/weekly_report_data_behavioral_test.dart` a write to each box as a sync makes it, for curve and average, forty rows one after the other, a delete, nothing worked out while nobody looks, and nothing after the provider went. Changed: `nutrition_on_target_card_test` (the averages over the judged days), the order of the section on the real screen (`reports_section_consolidated_test`, `captains_log_profile_row_test`, `profile_screen_layout_test`), the way log, review, back (`captains_log_profile_row_test`, `progress_review_screen_test`), Home's notice (`progress_review_news_behavioral_test`), a covered log does not count as read (`captains_log_screen_test`), the day rollover moves the window without any log (`day_rollover_provider_invalidation_behavioral_test`), the large-text test opens the row first. Thirty-nine breaks on a copy, each red.

## 4. What a user sees
Day 1: the log on top with what is coming, the review's row in it (its page says what is still missing), the Weekly Report row "Available after Week 1". From week 1 the row opens. Free and PRO see the same rows; the limits are those of before.

## 5. The way back
A revert; nothing is stored, no server part.
