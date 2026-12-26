---
branch: coach-one-rule-b2
date: 2026-12-17
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/a41a62b2b-review.md
---

# Plan-review record — coach one-rule Batch 2 (OI-602, OI-603, OI-605, OI-613, OI-614)

Plan: `docs/plans/coach-one-rule-batch2.md` (v3). Rule 25 (coach and app use one rule). Execution mode: inline, one
worktree, one PR (#546). Edge Functions change bytes (`ai-proxy`, `evaluate-rank-promotions`,
`assess-body-composition`, `weekly-report`), so L-tier: two review rounds and a B-pass before the merge. Not
catastrophic (`blast_radius_from_diff.dart` on the staged paths: platform). No schema change.

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go; ask only when stuck or when a decision
  is the founder's. None of the five items needed a founder decision.

## Review arc

- **Round 1** (context-blind Sonnet seat, read-only, every claim checked against the code): 6 findings, 4 P1. The
  material ones: three existing tests of the promotion job asserted the read this batch removes; the new adherence
  key had to be kept through the snapshot trim unconditionally, and a second, query-time adherence key already
  existed; the journey line's first value must print in the PR's own logging type, and an existing "not enough data
  for a trend" note would contradict it; the body-stats row had to be a pinned `_shared/` port. All folded into v2.
- **Round 2** (fresh context-blind seat on v2): 16 findings, 4 P1, none a repeat. A pair-count assertion the new
  manual key trips; a stated mutation that would not have reddened (a default restored in `index.ts`, invisible to
  the port's test); a SoT concept and the cron registry still describing the removed recount. The rest were
  mechanical (a variable name, a missing early-return, row formats). All folded into v3. Round 2 found no design
  error; its advice to split the batch three ways was weighed and not taken: both rounds' P1s were unlisted tests and
  docs, and the units were built and proven one at a time inside one PR.

## Ground truth

Every OI was re-read on `main` @ `7ba5ef4d3` before planning and every file:line of v3 against the branch while
building. One reviewer claim was wrong and caught at build time by the registry test: `prFlagsOf` has a single code
line in `lib/`, so the pinned row names `prFlagDetailsOf` (recorded in the plan as built).

## B-pass

B-pass ran 2026-12-17 on `a41a62b2b` after CI was green (fresh Sonnet seat, mutants in its own scratch clone): 8
findings (3 P1, 5 P2, 0 P0), 0 false alarms; review `docs/reviews/a41a62b2b-review.md`. The three P1s were surviving
mutants on rules the batch called pinned (the promotion job's select list, the PR row's keys in the tool, the
journey's unit and day rules). All 8 are terminal in commit `03ae46873`: 7 fixed with the seat's mutants re-run and
red, 1 settled (the ledger's tracked OI-692). Accepted by the coordinator under the founder's delegation.
