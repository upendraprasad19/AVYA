---
branch: l4b2-rank-coach
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 12
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4b2-rank-coach-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4b-ii-a, the coach is told the next rank the app shows (OI-538)

- **Scope of this merge:** piece 4b-ii-a of the Landing 4 plan ("## 4b", the "4b-ii-a normative spec" written in round
  10 and amended by rounds 11 and 12). Diagnose `4b2a7c`.
  - `rank_rules.dart`: `nextRankEta` (the chip's rule; `getNextRank` calls it), `nextRankBindingConstraint`,
    `inputsNotReadyReasonOf`.
  - `RankService`: `_unmetGates` (the rule's walk; `_qualifies` is its firstOnly form), `nextRankView`,
    `totalWorkoutsDone`.
  - The snapshot's `next_rank` / `eta_next_promotion` from one view; `eta_next_promotion` kept by the trimmer;
    Landing 3a's kept-set size rule at build time.
  - Three shared fixtures; the hand mirror test replaced.
- **Not in this merge:** 4b-ii-b (the server: `getPromotionStatus`, the manual, the TS ports), 4d-iii, 4e, 4f.
- **Founder decisions:** the standing instruction (run the board autonomously; pushes, merges and deploys are
  authorised), ruling (c) (one rule for coach, pushes and app), decision 2 (weeks from onboarding), ruling (e).
- **Blast radius:** platform (`blast_radius_from_diff` over the branch's paths). App only; no Edge Function behaviour
  change, no deploy. Gates: the gate loop, PR CI, B-pass, this record, the closure ledger.
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** rounds 1-2 over the whole Landing 4 plan; rounds 7-8 over 4b-ii (split into 4b-ii-a and 4b-ii-b,
  CLAUDE.md 4.12.1); rounds 9-12 over 4b-ii-a (round 10 rewrote it as one normative spec; rounds 11 and 12 the two
  converging rounds; round 12 found no P0 / P1).
- **Ground truth:** every cite re-derived from the code at build; the fixtures' expected values computed by hand and
  recomputed by the B-pass; the chip's numbers checked against the view by a property grid in the app's own code.
- **Deviations from the plan text, decided at build:** the kept-set measurement (each fact once, `days_capped` only
  when true, one `inputs_not_ready` key) and the size rule at build time, both in the diagnose.
- **Build-time evidence:** 75 affected test files (927 tests) green under `TZ=Asia/Kolkata`; `flutter analyze` 0
  warnings / errors; Deno `rank_rules_test.ts` 6 tests; 35 harness mutants plus the trimmer entry and 6 fix-round
  mutants red except one equivalent (stated); review CI green on `43f4ab81` (sweeps ran).
- **B-pass:** accepted (two seats; `docs/reviews/l4b2-rank-coach-bpass.md`). Closure: 12 findings, all terminal
  (`docs/audit/l4b2-rank-coach.closure.yaml`).
