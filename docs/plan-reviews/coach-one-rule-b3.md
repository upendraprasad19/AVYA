---
branch: coach-one-rule-b3
date: 2026-12-17
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/297678e87-review.md
---

# Plan-review record — coach one-rule Batch 3, PR 1 (OI-591, OI-593, OI-601, OI-615, OI-692)

Plan: `docs/plans/coach-one-rule-batch3.md`, Units A, B, C, D and G. Rule 25 (coach and app use one rule). Execution
mode: inline, one worktree per PR; this PR is #548. Edge Functions change bytes (`ai-proxy`, `ai-media-proxy`,
`proactive-coach-promotion`, `evaluate-rank-promotions`), so L-tier: two review rounds and a B-pass before the merge.
Not catastrophic (`blast_radius_from_diff.dart` on the branch's paths: platform). No schema change.

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go; ask only when stuck or when a decision
  is the founder's.
- Two choices were asked in chat on 2026-12-17 and built as recommended, changeable later: OI-593 states the app's
  split (meal scans free 3 / PRO 10 a day, cart checks free 1 / PRO 10 a day); OI-604's limits belong to a later PR.

## Review arc

- **Round 1** (context-blind Sonnet seat, read-only, every claim checked against the code): 15 findings, 10 material.
  Three text units sat on the wrong switch layer and would have changed the frozen goldens: the meal-log tool text
  moved to the tool-text parity pairs, the scan wording to the existing `voice` manual pair, and the water line to an
  opt-in of the two prompt builders. The age unit kept each screen's own fallback. All folded into plan v2.
- **Round 2** (fresh context-blind seat on v2): not converged as ONE unit, because the design of two other units was
  still open (OI-604 logging limits, OI-664 stale reply lines). Per §4.12.1 the batch was split and the smallest
  converged piece shipped: for the five units of THIS PR round 2 raised no P0 or P1 that changes design; its
  remaining points were mechanical and are in plan v3. OI-604 and OI-664 went through their own section reviews
  (four rounds and two rounds) and ship as their own PRs with their own records.

## Ground truth

Every OI was re-read on `main` before planning (three read-only seats, each item still true) and every file:line of
the plan against the branch while building. The bug-history lookup found no earlier bug these repeat (the rule-25
class).

## B-pass

B-pass ran 2026-12-17 on `297678e87` after CI was green (fresh Sonnet seat, mutants in its own scratch clone): 5
findings (0 P0, 0 P1, 1 P2, 4 P3), 0 false alarms; review `docs/reviews/297678e87-review.md`. The seat confirmed by
running both trees that every served text is byte-identical to `main` with the parity switch off. All 5 are terminal
in commit `0d30c2ade`: 3 fixed with tests (the seat's six surviving mutants re-run, each red), 2 verified clean with
the reason on the finding. Accepted by the coordinator under the founder's delegation.
