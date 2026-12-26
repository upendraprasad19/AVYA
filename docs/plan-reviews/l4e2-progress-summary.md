---
branch: l4e2-progress-summary
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e2-progress-summary-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-ii-a1, training volume has one rule (OI-538)

- **Scope of this merge:** ONE volume rule (`lib/core/utils/exercise_volume.dart` `volumeOfSetMaps` /
  `exlogRowVolume`; `_shared/set_rows.ts` `volumeOfSets` / `volumeOfLog`) held equal by one fixture; the five
  device writer folds of `volume_kg`, the receipt's with-sets sum and both lifetime totals (the Service Record now
  equals the Rank Ladder) through it; the coach's `getProgressSummary` (restore port over the window, the window days'
  set rows, a bucket second step, `volume_estimated` / `volume_unavailable`) and `getExerciseHistory` (per-session
  `volumeOfLog`, null when unreadable) through it; two parity text pairs. Diagnose `4e2a5c`.
- **Not in this merge:** 4e-ii-a2 (weight change on every surface), 4e-ii-b (adherence), 4e-iii, 4f.
- **Founder decisions:** ruling (c) one rule for coach, pushes and app; the board run autonomously with pushes,
  merges and deploys authorised; pre-launch, every account is a test account (CLAUDE.md 1).
- **Blast radius:** platform (`ai-proxy` tools through `_shared/`, the sync engine's restore fold, the new
  `exercise_volume.dart`, which the engine reaches). Pipeline: plan review, the 4.12.8 gate loop, CI via
  `land_pr --ci-only`, B-pass, merge via `land_pr`, then the `ai-proxy` deploy (standing go). No migration, no new kill
  switch (the text switch `DISABLE_COACH_PARITY_TEXT_RULES` covers the descriptions; OFF golden unchanged).
- **Execution mode (decided at batch start):** inline, one worktree (`l4e2-progress-summary`), fresh Sonnet reviewers
  per round.
- **Plan rounds (sections "4e-ii split and 4e-ii-a normative spec, v1" to "4e-ii-a1 v2.2"):** round 1 (seats 33, 34)
  on the 4e-ii-a v1 spec: not converged, 6 P1 across both seats (the two tools picked rows differently; the select
  lacked the restore's columns; the set read's budget and failure path; the weight-change surfaces beyond the tool);
  4e-ii-a was split again on the findings' own line (a1 volume, a2 weight change on every surface, b adherence) and
  a1 rewritten as v2. Round 2 (seats 35, 36) on v2: 4 P1, all precision (one per-row rule on the device and every
  fold on it, the Service Record / Rank Ladder split, a per-log server rule, the failure cases made testable), design
  held; folded as v2.1. Round 3 (seat 37, mechanism only) on v2.1: no P0, no P1; five P2/P3 folded as v2.2. Converged.
- **Ground truth:** every cite re-read against the tree at `f0f4c3c8b`; `flutter analyze` 0 warnings; the 100 Dart
  test files naming a changed symbol run green after the two gate-loop fixes (diagnose); the whole `_shared` Deno tree
  green.
- **Mutation proof:** 17 mutants, all red; see diagnose `4e2a5c`.
