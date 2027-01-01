---
branch: badge-count-and-freeze-back
date: 2026-12-28
plan: docs/plans/badge-count-and-freeze-back.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/1e5e85fdd-review.md
---

# Plan-review record: the badge's count, and the freeze that came back

**Ground truth.** Read at efba8e7d5: every reader of `total_workouts_done` and of `completedWorkoutDayCount`, the push's text, the settle function's answer (migration 209), its adoption, the notice's one reader and one clearer, the two sheets.

## Round 1 and the code review (both on 1e5e85fdd, all checks of GitHub green): 3 P2, the rest P3

| # (P = plan review, C = code review) | Finding | Answer |
|---|---|---|
| P1 | P2: the cold start's clean-up can wipe a "back" that the restore's own settle has just written | The clean-up looks only at the "used" flag again. What came back while the app was closed or starting is told at the next Home, once; only beside an old unseen "used" notice it is cleared with it. |
| C1 | P2: no test holds that the spent one is told first | `streak_freeze_notice_copy_test.dart`. |
| C2 | P2: nothing pins the cold start's clear of the new count | There is none any more (P1). |
| P2, P3, C5 | P3: "a loss the user was told of" and "any refund is told" are not what the code does | Reworded everywhere: what no waiting notice takes up, and what raises the stock. |
| P4, C5 | P3: a lost answer loses the sentence | Named in the plan. The number is right; a repair is possible (comparing the ledgers) and not done for a sentence. |
| P5 | P3: a gap reset after the refund leaves 0 in stock | No sentence without a freeze, and the count is dropped then (C-B3). |
| P6 | P3: "day 1 and week 1: nothing new" | From the first missed day that a freeze covered. |
| P7, C6 | P3: stale words and lines | Corrected. |
| C3, C4 | P3: a stored value that is no number | Both readers take it for none; each has a test. |

## Round 2 (a fresh seat, on e43f3c5be, all checks of GitHub green): converged, 6 P3

All six are sentences, corrected in the plan, the record, the two entries and one comment: what the rank reads, why a freeze comes back, which refunds are told, the repair that is possible, a total that counts a day done twice, and the one case in which the waiting sentence is cleared.
