---
branch: weight-photo-goal-reached
scope: weight photo timeline, slice 3b (the one-time target-reached card on Home, first and latest photo)
date: 2026-12-07
blast_radius: account
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/16bfcb127-review.md
---

# Plan-review record: weight photo timeline, slice 3b (account)

Plan `docs/plans/weight-photo-goal-reached.md` (sections 8 to 11 binding, build record in
section 12); board `docs/plans/weight-photo-timeline.md` (founder decision D14). Execution
inline. Not a bug fix. No migration, no Edge Function, no server change; one new user-box key
(`goal_reached_seen`, not synced, not restored).

## Review arc (context-blind Sonnet reviewers, each verifying claims against the code)

- **Rounds 1 to 3: NOT converged**: the start anchor, the window measured from the crossing
  day, the in-session dismiss flag leaking across accounts, and an unreadable mark showing
  the card. Each round's changes were folded; the design converged after two mechanisms were
  removed (the `MigratedKey` fallback and the 0.1 kg rule).
- **Round 4 (on the post-round-3 plan): converged**, no P0 / P1.

## Ground truth

Every round verified the plan's ground-truth section against the code (the weigh-in and
profile writers, the Hive owner and token providers, the day-rollover invalidation list).
56 new tests at the reviewed head, 57 after the B-pass fix; 28 mutations by the author (27
red, 1 explained in section 12), 1 more for the B-pass fix (red); the B-pass reviewer ran 4
of its own (review file).
