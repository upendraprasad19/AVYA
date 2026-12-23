---
branch: as7-server-reminder
date: 2026-12-23
plan: docs/plans/athlete-state-as7-server-reminder.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/b7d99c944-review.md
---

# Plan-review record: AS7 Landing 1 (the workout reminder at the usual training time, built switched off)

Three independent seats, one per version; the full tables are in the plan, section 13.

**Round 1 (v1).** `needs-changes`: 0 P0, 2 P1 (a promise that was false for people who train before 21:00; a release after an answer that may have been a delivered push).
**Round 2 (v2, the SQL built and run with two sessions).** `needs-changes`: 0 P0, 0 P1, 3 P2 (how tests reach the calls, a test for the cron migration, the order of going live).
**Founder decisions (2026-12-23), v4.** Everyone with a usual time is reminded; none at or before the wake-up time; the words.
**Round 3 (v4, the rule over 4.15 million rows).** `needs-changes`: 0 P0, 1 P1 (a missing test of the founder's promise), 3 P2; all taken over in v5 without a change to the rule, the table or the signatures. Converged for Landing 1.

**Code review** (a fourth seat, `b7d99c944`): 0 P0, 0 P1, 2 P2, 4 P3; terminal in the commit that adds the review.

**Live, by the founder's go of 2026-12-23 ("Yes to all"):** the table with its four functions, and the deploy of `workout-window-closing`. No cron job and no switch-on: Landing 2 has its own two reviews and its own go.
