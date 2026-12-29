---
branch: tab-bar-home
plan: docs/plans/tab-bar-home.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/813e14822-review.md
---

# Plan review: a bottom-bar tap shows the tab's first screen

Two context-blind reviews before the build.

- Round 1: do not build. Closing every route runs its dismissed code (a
  workout starts, a phase advances), and the list of unfinished screens could
  not be complete. The design became opt-in.
- Round 2: not converged. Popping a tab that is not shown leaves a dead button
  (reproduced on go_router 17.2.3); a current-tab rule made some re-taps worse
  than before. Both changed; the same reviewer then checked v3 and found it
  converged, with one guard (only the latest tap closes anything), built and
  tested.
