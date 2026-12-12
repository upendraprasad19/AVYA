---
branch: weight-photo-viewer-stats
scope: weight photo timeline, slice 2b-ii PR C (the stats line, cursor read-out and prediction in the photo viewer)
date: 2026-12-06
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/804ea9cbb-review.md
---

# Plan-review record: weight photo timeline, slice 2b-ii PR C (account)

Plan `docs/plans/weight-photo-viewer-graph.md` (section 5, amendments in section 10, as built in
section 13); programme board `docs/plans/weight-photo-timeline.md` (founder decisions D9, D11).
Tier M, execution inline. Not a bug fix (no diagnose doc). No migration, no Edge Function, no
server change.

## Scope

`lib/features/profile/services/photo_timeline_stats.dart` (the stats rule over real weigh-ins
through `weightChangeOver`), three copy functions in `lib/core/copy/progress_photo_copy.dart`
(the reason the tier is `account`: `lib/core/**`), the viewer's read-out / stats / prediction
lines, tests, docs. PR A (graph and cursor, `feature`) merged as PR 450; PR B (the Journey
function) as PR 451.

## Review arc (context-blind Sonnet reviewers, each verifying claims against the code)

- **Round 1: NOT converged** (2 P1): the stats were computed from the averaged graph points,
  contradicting the weight on screen and moving when the graph re-buckets; the cursor was a
  stored index. Version 2: real weigh-ins through the app's one change rule from the first real
  weigh-in; the cursor as a day; the unit cut into three PRs.
- **Round 2 (on the post-round-1 plan): converged, no P0 / P1.** For this PR, folded as binding
  amendments (section 10): the day described is the photo's own day unless a finger chose
  another point, with the read-out whenever it differs; the empty-list guard and one day-key
  helper; the order of the lines; added tests.

## Ground truth

`weightChangeOver`'s contract was read and every expectation hand-run by round 2; the built
code uses it for the whole change. 20 new tests; 21 mutations, each alone, sources compared
with a backup: 20 red, 1 equivalent (measuring from the second weigh-in: the first becomes the
rule's anchor).

## B-pass

`docs/reviews/804ea9cbb-review.md`: head `804ea9cbb`, CI green. 1 finding, P3, fixed (the two
profile reads are type-checked, never cast; mutated once, red). The review file states what the
reviewer did not run and what stands in for it.
