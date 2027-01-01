---
branch: training-check-fixes
date: 2026-12-31
plan: docs/plans/training-check-fixes.md
blast_radius: feature
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/84700e6bb-review.md
---

# Plan-review record: the three findings of the training checks (O16, O17, O18)

**Ground truth.** The sheets, the question and the LAST line as they are live, seen by the founder in the web app. **Execution mode:** inline, one worktree. No server, no schema.
**Round 1:** one P1, eight P2, four P3, folded. **Round 2 (a fresh seat):** one P1 (the question does not scroll) and three P3, folded with a test each.
**Code review:** one seat, two P3, both refused with a reason (`bpass_review`). **Breaks:** 25 on GitHub, 24 caught; the one that survived (the question does not scroll) got a sharper test, seen red on the break and green on the fix.
