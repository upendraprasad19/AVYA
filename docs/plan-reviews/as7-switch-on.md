---
branch: as7-switch-on
date: 2026-12-24
plan: docs/plans/athlete-state-as7-switch-on.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/1867cda61-review.md
---

# Plan-review record: AS7 Landing 2 (the workout reminder at the usual training time, switched on)

The full review pass of a flip (CLAUDE.md §4.12.4): two independent seats, the second on the version after the first. What each found and what was taken over is in the plan, section "Review log".

**Round 1 (v1).** `needs-changes`: 0 P0, 0 P1, 7 P2. Main points: tests that would have gone red, how the SQL waits for its apply, and the hour of the deploy (an evening deploy would have reminded a late trainer twice in one day).
**Round 2 (v2).** `needs-changes`: 0 P0, 0 P1, 6 P2. The seat built v2's code and tests in a copy; two deliberately wrong switches stayed green, so the test with the real switch and nothing set was added. The way back was written to its end.
**Convergence.** No P0 or P1 in either round; every P2 is taken over in v3 or answered in the review log, and none changed the rule, a text or a table.

**Live state the reviews and the author read:** migration 220 and version 31 of `workout-window-closing` are live, switched off; no job for the early run exists; 22 profiles have a usual time, 12 would get an early reminder.

**Live steps, each with its own go of the founder:** the cron job first: done on 2026-12-25 at 08:35 IST (migration 224, jobid 50; the founder's "Ok" in chat of that morning). Then the deploy, which is not done at the time of this record.
