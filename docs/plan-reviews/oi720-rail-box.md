---
branch: oi720-rail-box
date: 2026-12-24
plan: docs/plans/oi720-rail-box.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/d76ca545f-review.md
---

# Plan-review record: OI-720 (a rounded box with a rail in a second colour, drawn once)

Two context-blind seats, each on the plan and its draft code; neither ran a test.

**Round 1.** `needs-changes`: 0 P0, 0 P1, 2 P2, 3 P3, all folded. The scan read a side's colour only when it was written first; the callers' colours were asserted for one place of four; a stale export count; a second clip inside the first; the notification's rail follows its corner, now said.
**Round 2 (a fresh seat, on the plan and draft after round 1).** `needs-changes`: 0 P0, 0 P1, 2 P2, 3 P3, all folded. The order of painting and the clip were not tested (the painted pixels are read now); a normal notification's see-through line was drawn twice on the left (it passes no rail colour now); the scan did not read `Border.symmetric` and `BorderDirectional`, and cut a URL as a comment; the plan did not say that content is clipped to the corners.

Every finding of round 2 is a small fix with a test that was mutated; none questions the design, so no third round. The code review of the built landing reads the result again.

**Code review** (`docs/reviews/d76ca545f-review.md`): 0 P0, 0 P1, 1 P2, 6 P3. The P2 is a false alarm (it names a constructor Flutter does not have); five small ones fixed, one accepted and written into the plan.
