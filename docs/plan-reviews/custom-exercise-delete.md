---
branch: custom-exercise-delete
date: 2026-12-10
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-exercise-delete-bpass.md
---

# Plan-review record: delete a custom exercise (PR 497)

Plan: `docs/plans/custom-exercise-delete.md` (v4). Founder decisions 2026-12-10: delete yes,
an approved exercise cannot be deleted, no cascade; go to build ("Yes, build it").

## Rounds
- **Round 1** (context-blind, claims checked against code and the live schema): 1 P1 (an open edit
  sheet could write a stale `false` over an adopted flag: the stored-flag rule, plan 2.3 b), 8 P2
  (among them: dropping the flag from the push body would re-push every row once, so the
  fingerprint keeps the old content). All folded.
- **Round 2** (on the post-round-1 plan): converged, no P0 or P1; 4 P2 (unit order C3 after C2,
  the engaged-switch limit, two more stated limits). All folded.

## Execution
Subagent-driven, decided at the start: units C0 to C4 by Sonnet workers, the coordinator the single
writer of shared files. Coordinator mutations: four on the units (locked refusal, restore skip, flag
sent again, `mustExist` dropped), six on the B-pass fixes; all red, none a compile error.

## B-pass
`docs/reviews/custom-exercise-delete-bpass.md`: two fresh seats on the CI-green head `2d5e7bc89`,
8 findings (1 P1, 7 P2), all fixed on the branch.

## Not done
No phone or web check of the delete. The two opt-out switches stay until that check (OI-671, OI-672).
