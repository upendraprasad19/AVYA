---
branch: as4a3-burn-correction-input
date: 2026-12-23
plan: docs/plans/athlete-state-as4a3-burn-correction-input.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/5eeae03c1-review.md
---

# Plan-review record: AS4a-3, a calorie change the user accepted is stored, used and synced

**Round 1 (two seats, on v1).** `needs-changes`: seat A 0 P0, 4 P1, 5 P2, 3 P3; seat B 0 P0, 0 P1, 5 P2, 5 P3. Both broke the rule that reset the number at a write (a restore is such a write, the server changes the job answer alone, a preview runs before the write). v2: the answers it was learned on are stored beside it and the derivation decides.
**Round 2 (a fresh seat, on v2).** `needs-changes`: 0 P0, 1 P1, 4 P2, 7 P3. v3: the cap holds against today's formula, not only on the day of the accept; a missing body fat no longer drops the correction; both merges keep the phone's own numbers in place of a recompute that would move them; a revert writes the earlier pair.
Confirming pass by the same seat on v3: `converged` after seven mechanical fixes, folded in v4.

**The branch lands three parts.** AS4a-1 (`docs/plan-reviews/as4a-burn-correction.md`, code review `docs/reviews/25ad15fe3-review.md`; its pull request 620 was green and is inside this one), AS4a-2 (`docs/plan-reviews/as4a2-whats-coming.md`, `docs/reviews/794881d0f-review.md`) and AS4a-3 (this record). Each has its own plan reviews and its own accepted code review.
**Migration 222** is live since 2026-12-24 02:58 IST, with the founder's go of 2026-12-23: the reviewed draft, byte for byte.
