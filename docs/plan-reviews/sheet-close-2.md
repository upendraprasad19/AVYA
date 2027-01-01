---
branch: sheet-close-2
date: 2026-12-31
plan: docs/plans/sheet-close-2.md
blast_radius: account
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/5f8c588f2-review.md
---

# Plan-review record: a close button on the sheets you read or choose from (part 2)

**Ground truth.** Part 1 was live; a sweep of every `showModalBottomSheet` call. **Execution mode:** inline, one worktree. App only.
**Round 1:** not converged (the upgrade screen's way out is below the fold; six sheets overflow a small phone; several busy flags). **Round 2:** not converged (three sheets with their own list must not be scrolled as a whole). **Round 3:** not converged (a fixed height hid START WORKOUT on small phones). **Round 4:** converged.
