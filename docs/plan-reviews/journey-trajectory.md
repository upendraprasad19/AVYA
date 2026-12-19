---
branch: journey-trajectory
scope: weight photo timeline, slice 2b-ii PR B (the Journey card's trend rule as one shared function)
date: 2026-12-06
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/68558375d-review.md
---

# Plan-review record: weight photo timeline, slice 2b-ii PR B (account)

Plan `docs/plans/weight-photo-viewer-graph.md` (section 4, amendments in section 10 point 8);
programme board `docs/plans/weight-photo-timeline.md` (founder decision D9: the prediction is the
trend-based Journey rule, reused, never a second copy). Tier M, execution inline. Not a bug fix
(no diagnose doc). No migration, no Edge Function, no server change.

## Scope

`journeyTrajectory` and `journeyEndsOf` in `lib/features/onboarding/target_weight_check.dart`
(the reason the tier is `account`: `docs/blast_radius.yaml`, `lib/features/onboarding/**`); the
Profile Journey card calling them on `weightHistoryProvider` instead of its inline block and raw
box loop; the differential proof `test/contracts/journey_trajectory_test.dart`; the repointed pin
in `projection_gate_single_source_test.dart`; registry and nested docs.

## Review arc (context-blind Sonnet reviewers, each verifying claims against the code)

- **Round 1: NOT converged** (2 P1, both in the viewer half of the plan: stats from averaged
  graph points, a stored cursor index). For this PR: one planned mutant was equivalent and two
  were not reachable by the sweep (P2); the tier was `account`, not `feature` (P2); the card
  kept a widget-level Hive read (P2). All folded into plan version 2; the unit was cut into
  three PRs (A merged as PR 450).
- **Round 2 (on the post-round-1 plan): converged, no P0 / P1.** Every named mutant checked by
  arithmetic against its named case; the two declared equivalents confirmed; for this PR one P3
  (a stable order for `journeyEndsOf`, and the card's freshness stated as a difference).

## Ground truth

The inline block was read at `588579ac6` and copied verbatim into the test as the frozen oracle.
Proof on the built code: an exact-number table (22 rows with literal expectations) and a seeded
5,000-case sweep (more than 2,500 trajectories, 278 ETAs), all equal. Mutations, each alone, the
source compared with a backup afterwards: 12 red (weeksDiff threshold, the 0.05 rate boundary
(table only, as predicted), ceil, the build arm, the lose arm's sign, the `journeyEtaAllowed`
call, the remaining gate, Lost / Gained, the target guard, and three of `journeyEndsOf`); 3
equivalent and green as declared (`weeksDiff >= 0.5`, `weeklyRate != 0`, the third arm `<= 0.5`).
As built, the function and the list change are ONE commit (the plan had two).

## B-pass

`docs/reviews/68558375d-review.md`: head `68558375d`, CI green with the sweeps. 2 findings, both
P3: one fixed (the gap scan now reads the moved body; mutated once, red), one a recorded decision
re-checked against the code (the card is as fresh as the Home graph).
