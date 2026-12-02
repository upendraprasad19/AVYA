---
branch: l4b2b-rank-server
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 8
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4b2b-rank-server-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4b-ii-b, the coach's rank answers use the app's rule, server side (OI-538)

- **Scope of this merge:** piece 4b-ii-b of the Landing 4 plan ("### 4b-ii-b normative spec, round 18"). Diagnose
  `4b2b9e`.
  - `_shared/rank_gates.ts` `unmetGates`: the twin of `RankService._unmetGates`, with one fixture both sides read.
  - `_shared/streak_fresh_read.ts`: the cron's freshness read, moved out; `freshStreaks` is now its wrapper.
  - `getPromotionStatus`: returns the ladder with each rung's gates and the user's values; the next rung's gates
    all read `met: null`; no rank time and no cadence block; soft deadlines.
  - The manual's rank text is generated from `LADDER` / `GATES` / `formatPromotionCeremony` (parity pairs).
  - The congrats push makes no next-rank promise.
  - The 4d-iii deploy live record, in diagnose 4d3a1f.
- **Not in this merge:** 4e, 4f.
- **Founder decisions:**
  - The standing instruction: run the board autonomously; pushes, merges and deploys are authorised.
  - Ruling (c): one rule for coach, pushes and app.
  - Decision 2: weeks from onboarding.
  - Ruling (e): MCPO gap in whole IST days, null passes.
  - getExerciseHistory is free.
- **Blast radius:** platform. This is Edge Functions plus `_shared`, with no schema change and no SECURITY DEFINER.
  The gates are the gate loop, PR CI, the B-pass, this record and the closure ledger.
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:**
  - Rounds 1-2 covered the whole Landing 4 plan.
  - Rounds 7-8 covered 4b-ii and split it into 4b-ii-a and 4b-ii-b (CLAUDE.md 4.12.1).
  - Rounds 13-18 covered 4b-ii-b.
    - Round 16 seat S Finding 7 made one design change: the tool no longer computes the next rank's time.
    - Round 17 consolidated the earlier rounds into one spec.
    - Rounds 17 and 18 each found no P0 or P1. The spec is converged with round 18's folds applied in place.
  - The review_rounds count is 8: rounds 7-8 plus rounds 13-18.
- **Ground truth:** every round read the code on `main` (Dart `RankService`, `rank_rules.dart`, `rank_engine.ts`, the
  cron, the tool). Live state: a dry run of `evaluate-rank-promotions` before the deploy is the baseline
  (17:10Z: evaluated 50, would promote 0).
- **B-pass:** two fresh Sonnet seats on `94da1126` (CI green). Neither found a P0 or P1.
  - Seat A: 2 P2 and 2 P3.
  - Seat B: 1 P2 and 2 P3.
  - Every behaviour finding is fixed with a test and a red mutant, except one. A2's mutant survives as an
    equivalent: the rejection cannot happen with today's loaders, and the diagnose and the review say so.
  - A fresh seat C reviews the fix round. Its result is in the review file.
