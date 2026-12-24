---
branch: as6d2-goal-stamp-sync
date: 2026-12-24
plan: docs/plans/athlete-state-as6d2-goal-stamp-sync.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: pending
---

# Plan-review record: AS6d-2 (the day the goal last changed reaches the server and a new phone)

Two independent seats, one per version; what each found and what was taken over is in the plan.

**Round 1 (v1).** `needs-changes`: 0 P0, 3 P1, 6 P2, 5 P3. The P1: a stamp that does not parse would make the server refuse the whole profile, at every push; a phone whose clock is a year ahead would switch the server's trend off and make two phones overwrite each other; the merges were not behind the flag.
**Round 2 (v2, with the draft).** `needs-changes`: 0 P0, 1 P1, 1 P2, the rest P3. The rule, the merges, the push, the server's reader and the tests were found sound. The P1 was the order of the steps: the server's read cannot be committed before the column is in `backups/live_schema_columns.json`, hence two commits with the apply between them. The P2, a mutant of the sign-in flag that no test noticed, has its test.
**Convergence.** v3 changes the order and one test; no rule changed after the second seat had read it.

**Live:** the migration 223 (one empty column) waits for the founder's own go. The deploy of `progress-review` and the flip of `enable_goal_change_stamp` are separate, each with its own go.
