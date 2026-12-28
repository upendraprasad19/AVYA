# Reports: the Captain's Log first, the Weekly Report as a row that opens, the Progress Review inside the log

The founder's words, 2026-12-28, looking at the web app: shrink the Weekly Report, so that a tap opens the four tiles of today and VIEW FULL REPORT below them the full report; move the Captain's Log to the top of Reports; show the average of the last 7 days instead of today's calories and protein ("yes"); "can we make progress review a subpart of Captains log?". Risk class account (`app_router.dart`, `progress_review_copy.dart`). OI-267 is closed with it (`ed1410`). Inline, one worktree.

## 1. What changes
| | Before | After |
|---|---|---|
| Reports | Weekly Report card; then Predictions, Progress Comparison, Photos, Progress Review, Captain's Log | one card: **Captain's Log**, **Weekly Report**, Predictions, Progress Comparison, Photos |
| Weekly Report | a card of its own, always open | a row with a down arrow; a tap opens the tiles and the button, another closes them; closed when the app starts |
| The tiles' numbers | read once, then unchanged until the next day or start | read anew at each opening, and when the screen comes back with the row open |
| Calories, Protein | today's sum, 0 before the first meal | the mean of the days of the window with food logged, unit KCAL PER DAY / G PER DAY; the lines below stay the seven days |
| Progress Review | a row of Reports, `/profile/progress-review` | a row of the Captain's Log under the suggestion cards, `/profile/captains-log/progress-review` (and `/all`); back leads to the log |

Unchanged: weight and workouts of the tiles, who sees the full report (first one free, then PRO, with the PRO chip on the row), "Available after Week 1" (nothing to open then), the empty line for a week without logs; what a review says, whom it is free for, its limits, the server, and Home's notice, which opens the review itself. No old address is kept: nothing outside the app links to it, and no version is in a store. Predictions leaves with its own pull request (721).

## 2. How
- `WeeklyReportCard` (`widgets/weekly_report_card.dart`) keeps its name and its parameters. It draws a `ProfileRow` and, when open, the tiles and the button. The provider is watched only while the row is open.
- Fresh numbers come from the reader's side: `_toggle` invalidates the provider when the row opens, `didChangeDependencies` when `TickerMode` says that the screen is back (the tabs of `StatefulShellRoute.indexedStack` and covered routes switch it). The open entry counted more than fifteen call sites that would otherwise have to know of the tiles.
- `WeeklyReportSeries.perLoggedDay`: a day counts when calories or protein were logged. Today counts with what is logged so far.
- `profile_content.dart` puts the rows into one `_buildCard`.
- The review's two routes are children of the log's. Opened from Home, the log is therefore built under the review: `_tellHome`, which marks the log's entries as read, waits until the log is the route on top (`ModalRoute.isCurrentOf`).

## 3. Tests
New: `test/profile/weekly_report_row_opens_test.dart` (closed at first and nothing read; the tiles and the way to the report; opened again, and back from another tab, with what was logged in between; before the first week; the free first report and PRO; the mean per logged day). Changed: the order of the section on the real screen (`reports_section_consolidated_test`, `captains_log_profile_row_test`, `profile_screen_layout_test`), the way log, review, back (`captains_log_profile_row_test`, `progress_review_screen_test`), Home's notice (`progress_review_news_behavioral_test`), a covered log does not count as read (`captains_log_screen_test`), the large-text test opens the row first. Twenty-one breaks on a copy, each red.

## 4. What a user sees
Day 1: the log on top with what is coming, the review's row in it with what it still needs, the Weekly Report row "Available after Week 1". From week 1 the row opens. Free and PRO see the same rows; the limits are those of before.

## 5. The way back
A revert; nothing is stored, no server part.
