---
branch: as5a1b-learned-try
date: 2026-12-22
plan: docs/plans/athlete-state-as5a1b-learned-try.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/45e2ae31b-review.md
---

# Plan-review record: AS5a-1b, the learned TRY line, dark

It states what the seats reported.

**Round 1 (two seats, on the AS5a plan v1).** Both `needs-changes` (A: 1 P1, 7 P2, 5 P3; B: 2 P1, 8 P2, 7 P3). The P1s: the plan's rep range did not exist on the Train screen; the TRY reps came from another set than its weight; a beginner added weight after a failed session. The last went to the founder, whose answer is in the plan.

**Round 2 (two fresh seats, on v2).** Both `needs-changes`, 0 P0 and 0 P1 (A: 6 P2, 7 P3; B: 2 P2, 12 P3). Split into AS5a-1a (merged, PR 598) and this landing. The author's own check of the variant weeks moved the gap limit from 7 to 21 days.

**Round 3 (a fresh seat, on v3).** `needs-changes`, 0 P0 and 0 P1, 6 P2, 11 P3, nothing unsafe. Folded in v4; the hold no longer rises to the plan's reps.

**Confirming pass (the round-3 seat, on v4).** Converged; 4 P3, folded in the build.

**Tier.** L: plan-engine code. The visible change is behind `enable_learned_next_load`, default OFF. Nothing server-side, nothing deployed.

**B-pass (one fresh seat, on `45e2ae31b`, CI green).** 0 P0 to P2, 7 P3, all closed in the next commit.
