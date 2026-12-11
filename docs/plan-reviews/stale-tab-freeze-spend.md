---
branch: stale-tab-freeze-spend
plan: docs/plans/streak-freeze-spend-integrity.md
blast_radius: platform
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/a56f8ff6b-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-11-hermes-streak-freeze-server-settle.md
---

# Plan review - streak freeze: the server decides (OI-674, closes OI-448)

- **Plan:** `docs/plans/streak-freeze-spend-integrity.md` (v7 plus section 10 build notes and the code-review notes).
- **Diagnose:** `docs/diagnoses/2026-12-11-stale-tab-freeze-spend-7e4b1d.md`. **PR:** 501.
- **Founder decisions (2026-12-11):** wider scope including OI-448; "Server decides"; go to commit and open the PR. The live migration apply
  and the merge wait for their own go.

## Rounds

Six plan-review rounds, each by context-blind reviewers against the code and the live schema (read-only). The history is section 9 of the plan.
Rounds 1 and 2 reviewed two device-side designs (a freshness check before the spend; a merge that could refund); both were shown unable to
close the defect, because a device decides from its own rows and the restore merges that would refresh them are additive. The founder then
chose the server design. Rounds 3 to 6 reviewed that design to convergence (the 72-hour lapse rule, the first-PRO grant living only in the
function, candidates from the read-only walk, `local_newer`, the row lock, the old RPC's early return).

## Ground truth

Verified against the code at each round and against the live project read-only: the column types of `user_progress`, `subscriptions`,
`workout_schedule_completions`, `user_schedule_weeks`, `user_workout_plan`; the live body of `update_streak_progress` (migration 115); the
founder's row and telemetry for 2026-12-10. The function is proven in a local docker Postgres (`test/sql/streak_settle_local.sh`), never on prod.

## B-pass (code)

Four context-blind seats on the committed diff at `a56f8ff6b` after CI green, then one fresh seat on the fix round `06dfd730a`:
`docs/reviews/a56f8ff6b-review.md` (28 findings, no P0 or P1; two function defects and three device P2 fixed, each with a test proven by its
own mutant). One place where the review changed the plan: a device whose restore has not settled says so and names no missed day (the plan had
said the marker did not matter); the plan states why, and why the first fix (a guard) was replaced.

## Kill switches (CLAUDE.md 4.6)

Server `streak_settle_config.enabled`; device `configBox['disable_server_freeze_settle']`; `pausedForSimulation`. The old on-device path is
kept verbatim behind them and stays pinned by its own 20 test files. Its removal is for an OI.

## The apply

Migration `207_streak_settle` was applied live on 2026-12-11 21:54 IST on the founder's go ("Yes, apply and merge"), before this branch merges. It changed no row.

## Deep review (Hermes), 2026-12-11

Run after the live apply of migration 207, because the merge gate grades the branch catastrophic by content. Eight lens seats and two delta
seats, report `docs/audit/2026-12-11-hermes-streak-freeze-server-settle.md` (26 findings, no P0; the one P1, a default phase pushed by an
answer that arrives before the restore, is fixed). The server gap it found (a direct client write to the freeze columns) is closed by a guard
trigger that is drafted and proven locally (`test/sql/streak_freeze_guard_draft.sql`); its live apply waits for the founder's own go.
