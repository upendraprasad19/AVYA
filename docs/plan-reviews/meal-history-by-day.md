---
branch: meal-history-by-day
date: 2026-12-24
plan: docs/plans/meal-history-by-day.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/dc7c2aa9f-review.md
---

# Plan-review record: meals by day, and log a past meal again

- **Founder:** picture approved on 2026-12-24, the plan with its two differences from it (the amount as a small line and only when known, the UNDO bar at the bottom) the same day ("yes, build both, meals by day first").
- **Round 1:** one context-blind seat on version 1: 0 P0, 4 P1, 11 P2. Taken: the unknown markers are copied and not worked out again, a slot is offered whole or not at all, three contract tests and the registry rows named in the tasks, two servings of the same meal keep two rows.
- **Round 2:** another seat on version 2: 0 P0, 3 P1, 7 P2, "converged after these corrections". Taken: the weekly chart follows LOG AGAIN, one unreadable food makes the slot not copyable, seams and tests for a throw after the write, the IST day and the race with a log.
- **Execution mode:** inline, one worktree, tests first; every deviation from the plan is listed in the pull request.
- **Ground truth:** live data, read only, 2026-12-24: 511 of 534 stored foods are exactly 100 g, 14 of 70 slots with entry data hold more than one entry, 4 of 172 stored totals differ from their foods, 1 of 172 slots has no foods.
- **Code review:** one fresh seat on dc7c2aa9f, CI green: 0 P0, 0 P1; five P2 and six P3, all closed (one as OI-740).
- **Not in this merge:** remembering the amount of a food (docs/plans/food-amount-text.md), any change of a past day. No migration, no Edge Function.
