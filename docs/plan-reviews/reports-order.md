---
branch: reports-order
date: 2026-12-28
plan: docs/plans/reports-order.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/2e3df5716-review.md
---

# Plan-review record: Reports, the Weekly Report's row, the Progress Review inside the log

**Ground truth.** The founder's screenshots and words of 2026-12-28 from the web app. `profile_content.dart`, `weekly_report_card.dart`, `app_router.dart` at 1a438fb38. The averages: `nutrition_history_provider.dart` (`weekOnTarget`), `nutrition_history.dart` (`averageOf`, `isComplete`), `supabase/functions/weekly-report/nutrition_block.ts` (`completeDayAverages`).

**Execution mode:** inline, one worktree.

## Round 1 (2e3df5716, all checks of GitHub green): needs-changes, 2 P2, 4 P3; the code review of the same head: 1 P2, 4 P3

The version they read asked the provider anew from the row (at opening, on the way back) and took its own mean over the days with food logged, today included.

| Finding | Answer |
|---|---|
| P2: the open tiles stay old after a sheet over Profile, a restore, the app's return | Another design: the provider listens to the three boxes it reads (plan, section 2). The row's own asking is gone. |
| P2, and P3 of the code review: a mean with today's breakfast in it misleads; a day without protein; the number of days is not said | The app has a rule for this, and the weekly AI report behind the button uses it: complete days, never today. The tiles show that average now, with the number of days below them. |
| P2 of the code review: the free first report and the PRO sheet are wired on the screen, no test sees it | A test on the real screen; both breaks red. |
| P3: the review's link to the log goes up, the plan is silent | Named in the plan; pressed in the test. |
| P3: the old address is dead | Said in the plan. No link, notification or coach text names it and no version is in a store; the router's error page has a way home. |
| P3 of the code review: the mean's method with lists of other lengths | The method is gone. |
| P3: stale sentences on OI-267, a line number, the list of breaks | Corrected in all places both reviewers named. |
| P3: a log left open on another tab counts as read when something rebuilds it | As before this change: Riverpod does not rebuild a hidden tab. |

## Round 2 (e72814869, all checks of GitHub green, sweeps included): needs-changes, 2 P2, 4 P3; the code review's second look at the same head: 1 P2, 2 P3

| Finding | Answer |
|---|---|
| P2 of the code review: the averages follow other providers, not the food log; a meal from a sync moves the curve alone | `weekOnTargetProvider` listens to the food log, by the same function (`rebuildAfterWrites`). |
| P2: one build for each row of a restore while the row is open | Writes within a quarter of a second count as one; tested with forty rows one after the other. |
| P2: the two numbers are drawn small beside "KCAL PER DAY" | The label says it: AVG CALORIES, AVG PROTEIN; the units are KCAL and G again. Labels stay on one line at double text size (they broke inside a word, WORKOUTS before this change too). Looked at in the app's fonts at 360 px and at 320 px with double text. |
| P3: six breaks stay green | Tests for five (the averages move while open, what a screen reader hears, the chip before week 1, a build without purchases, the averages untouched while closed). The guard for a signed-out phone has its own test (`signed_out_provider_rebuild_behavioral_test`), which this seat did not run. The line under the open row is looks only. |
| P3: a box closed and reopened for the same user is not followed | A restore, which does that, has both providers listen anew; tested with a real close and reopen. |
| P3: a wrong writer, "no subscription", what the review's row says | Corrected. |
| P3: the old address | It leads to the new one, as the router does for other retired paths; tested for both pages. |

**After round 2** the code reviewer read the answers at 2726c0e48 (all checks of GitHub green, sweeps included): converged, 2 P3. A test for the timer's cancel is added; the box repaired without a restore stays as it is, with the reason in the review file. Accepted by the author under the founder's delegation of 2026-12-16.
