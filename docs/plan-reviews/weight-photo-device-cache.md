---
branch: weight-photo-device-cache
scope: weight photo timeline, slice 1b PR 2 (the on-device cache of progress photos behind the viewer)
date: 2026-12-06
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/f9a9881c0-review.md
---

# Plan-review record: weight photo timeline, slice 1b PR 2 (account)

Plan `docs/plans/weight-photo-device-cache.md` (sections 9 and 10 binding, build record in
section 11); board `docs/plans/weight-photo-timeline.md` (founder decision D3). Execution
inline. Not a bug fix. No migration, no Edge Function, no server change. No kill switch: a
compile-time constant is the one-line revert (accepted because the app is in no store).

## Review arc (context-blind Sonnet reviewers, each verifying claims against the code)

- **Round 1: NOT converged** (3 P1): an existing test's casts would break; the sweep's root and
  the cache's root could drift apart; fire-and-forget store calls could fail a delete or leak
  an error.
- **Round 2 (on the post-round-1 plan): converged**, no P0 / P1 (5 P2 folded as section 10).

## Ground truth

Both rounds walked the cross-account interleavings on the real sign-out order. 53 new tests;
58 mutations by the author (55 red, 3 explained), 3 more for the B-pass fixes (all red).

## B-pass

`docs/reviews/f9a9881c0-review.md`: head `f9a9881c0`, CI green. 5 findings, all P3: three fixed
(a write that outlives its limit, a photo found already gone, an unpinned skip), two accepted
and stated.
