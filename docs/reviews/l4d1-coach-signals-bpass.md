---
reviewed_at: 2026-12-02T13:06:53+05:30
branch: l4d1-coach-signals
review_type: b-pass
staged_against: c36576a7
blast_radius: catastrophic
reviewer: claude-sonnet-via-agent (two fresh context-blind seats on e656314d..c36576a7, the CI-green head of PR #390)
lens_set: [writer_reader_drift, test_passes_for_wrong_reason, guard_without_its_mirror, fail_direction, record]
findings_count: 10
verdict: accepted
verdict_note: two seats; no P0 / P1; five P2 (a NULL-blind missing-user check, an IST day proven only by the container clock, unexercised predicates, a render test that let a re-added line through, an unpinned alert threshold) and five P3; all folded in 42acfde0 with every fold mutant red, except A F7 (refined in 45783f27 after hermes HA F6) and B F2 (superseded in 7bdb6e5b, plateau-alert reads nothing)
---

# B-pass review - coach/app one rule, Landing 4d-i (the old plateau score goes; coach signals on IST days)

Scope: PR #390 at `c36576a7` (CI green; `e656314d` = the main commit it branches from). Plan
`docs/plans/2026-12-01-coach-parity-l4.md` (4d); record `docs/plan-reviews/l4d1-coach-signals.md`; diagnose `65d0a1`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `c36576a7`; each brief carried the discipline
preamble, the recorded decisions, the author's mutants and an exhaustive command list). Reports were read as they
arrived (not committed; every finding is in the table below and in the diagnose's "B-pass folds").
- **Seat A (the SQL: draft migration 197, its rehearsal, its pin):** SQL mutants on copies through the docker
  rehearsal; the UTC-day, sleep-window and missing-user mutants survived the original cases.
- **Seat B (the readers, the prompt, the records):** the render test and plateau-alert's read.

## Findings

| # | Sev | Finding | Outcome |
|---|---|---|---|
| A1 | P2 | `r.x <> 0` is NULL for a NULL score and for no row: the missing-user check could not fail | FIXED: `IS DISTINCT FROM` and `NOT FOUND` in C7 and the self-check; P5 / P6 KILLED |
| A2 | P2 | outside 00:00-05:30 IST a UTC `v_today` passed every case | FIXED: a clocked copy at 02:00 and 12:00 IST; W6 KILLED at 02:00 |
| A3 | P2 | the divisor, paid predicate, silence cap, message window and trial gates had no case | FIXED: matrix M9-M15; W9, S1-S6 KILLED |
| A4 | P3 | the 7-day window pin matched the workout and the sleep line | FIXED: per-table pins, count 2 |
| A5 | P3 | `statement_timeout` unpinned | FIXED: pinned |
| A6 | P3 | the self-check accepted an extra proconfig entry or grantee | FIXED: exact comparisons with the live values; G3 / G4 KILLED |
| A7 | P3 | a future weigh-in gave negative days (CHECK 0..1 on the upsert) | FIXED: first clamped to today, then (hermes HA F6) left out; W10 / W11 KILLED |
| B1 | P2 | the render test let a re-added line through | FIXED: sweep, split-key source pin, comment stripping |
| B2 | P2 | plateau-alert's `PLATEAU_THRESHOLD` and `.gte` read unpinned until 4d-iii | FIXED, then superseded: plateau-alert reads nothing (hermes HD F2) |
| B3 | P3 | the `notification_prefs` registry note's import lines stale | FIXED: re-derived |

## Mutants after the folds

Every fold mutant is in the diagnose (`65d0a1`: "B-pass folds", "Hermes folds", "Hermes delta folds"), all red; the
SQL rehearsal ends with 41 mutants KILLED.

## Tuning entry
- **2026-12-02** - blast-radius catastrophic - 10 findings; 0 false_alarm; tuning: a check written as `x <> 0` is
  NULL for a NULL `x` and for no row, so a self-check can never fail on the very regressions it exists for; brief the
  SQL seat to ask "what does this predicate give for NULL and for zero rows?". Second: a date window proven only by
  the container's clock is proven for that hour only; give every IST-day change a clocked case inside 00:00-05:30 IST.
