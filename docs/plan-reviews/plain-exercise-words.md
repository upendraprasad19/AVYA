---
branch: plain-exercise-words
date: 2026-12-31
plan: docs/plans/plain-exercise-words.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/679617952-review.md
---

# Plan-review record: plain words for an exercise's category, type and level (O19)

**Ground truth.** The lists as they are live (seen in the browser check of the training fixes), and every door that draws a stored word, by file and line. **Execution mode:** inline, one worktree. No server, no schema.
**Round 1:** one P1, one P2, P3s, folded. **Round 2 (a fresh seat):** its P1 takes the first one out again (the line does not exist for this tool, verified at the caller), two P2 taken in.
**Code review:** one seat, two P3, both fixed (`bpass_review`). **Breaks:** 18 on GitHub, all caught, and one more by hand after the review.
**Main** was merged in before CI (tap-lands, PR 763).
