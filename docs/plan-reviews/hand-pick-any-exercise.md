---
branch: hand-pick-any-exercise
plan: docs/plans/2026-11-28-hand-pick-any-exercise.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/hand-pick-any-exercise-bpass.md
---

# Plan Review - hand-pick any exercise (founder rule, 2026-11-28)

- **Scope:** a user adding or swapping an exercise by hand can pick any exercise; equipment orders the four
  hand-pick lists and limits only what the app picks. Duplicate names stay refused.
- **Blast radius:** `platform` (`scripts/blast_radius_from_diff.dart` on the real diff).
- **Plan rounds:** 3 context-blind rounds on the plan. R1 not converged (2 P1: the injury preview would claim
  nothing was affected; one name listed twice). R2 not converged (1 P1: the swap sheet's category chip would hide
  own exercises). R3 converged, no P0/P1; its two P2s and smaller points were folded and those folds were not
  re-reviewed (told to the founder).
- **Ground truth:** each round checked the plan's writers and readers against the code (plan, "Writers and
  readers today"). No schema, Edge Function or cloud write in this change, so there was no live state to check.
- **Execution:** inline, tests first.
- **B-pass:** **accepted** (`docs/reviews/hand-pick-any-exercise-bpass.md`, one fresh context-blind Sonnet seat on
  `f67b603c`): no P0/P1, one P2, four P3; all five fixed in the branch.
- **Founder go:** build approved 2026-11-28 ("Proceed"). The merge needs a separate go.
