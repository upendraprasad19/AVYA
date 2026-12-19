---
branch: coach-one-rule-b5e
date: 2026-12-18
plan: docs/plans/coach-one-rule-batch5.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/e0d3db5ea-review.md
---

# Plan-review record: coach one-rule Batch 5 PR 3c (OI-699 step 2)

Plan: `docs/plans/coach-one-rule-batch5.md` (section PR 3c, plan v3 plus the round 3 notes). Rule 25. Execution mode: inline, one worktree, PR #564. The `ai-proxy` bundle changes (`suggestMeal.ts`), so L-tier; platform. No schema change, no migration, no app code change.

## Founder direction (chat)

- 2026-11-30: the coach and the app use one rule; a difference is a defect.
- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews are written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go.
- 2026-12-18: the go for the live correction of the five vegan tags (migration 212, PR 562), the precondition of this step.
- This step itself (the coach's vegan name check leaves the library path) was not separately approved: it is the tracked done-when (2) of OI-699, reported to the founder in plain words, and one secret restores the old check.

## Plan review rounds (context-blind seats, each on the text the round before produced)

- **Round 1 (v1): NOT-CONVERGED.** 1 P1 (four tests go red, not two) and 7 P2 / P3. The one-line change was verified as the only library call site.
- **Round 2 (v2): NOT-CONVERGED.** 1 P1 (the golden assertion could not be written: the tool returns five picks and a count, no pool) and 5 P2 / P3.
- **Round 3 (v3): CONVERGED.** The seat wrote and ran the test edits in a clone and seven mutants, all red; P3 notes only, taken.

## Ground truth

Read-only live reads 2026-12-18 after migration 212: 626 vegan-tagged rows, none rejected by the name check (0 absolute-word hits; 24 rescuable-word names, each with a plant word before it). No answer moves on the day of the change.

## Build and proof

Six mutants by the author, all red; CI green on `e0d3db5ea` (sweeps out of scope for the diff).

## B-pass

`docs/reviews/e0d3db5ea-review.md`, an independent seat after green CI, 17 mutants: no P0 or P1; 1 P2 (the removal was pinned on the plain Balanced request only: seven mutants keeping the check for one strategy or one argument survived) and 3 P3, all fixed in the fix commit; the seven are red now. Accepted by the coordinator under the 2026-12-16 direction.

## Not closed here

OI-699 stays OPEN for step 3 (remove the switch after one release with no rollback). Deploy after merge: `ai-proxy` only.

## Deployed

2026-12-18 10:58 IST: `ai-proxy` v150 from the merge commit `efd1cf12a`, read back equal, booted. Rollback source: main at `8bb1457c2` (v149).
