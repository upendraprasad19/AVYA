---
branch: l4e1b3-badge-banner
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e1b3-badge-banner-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-i-b3-i, the FINISH banner and the badge read the one PR rule (OI-538)

- **Scope of this merge:** the FINISH banner ("NEW PERSONAL RECORDS!") and the badge PR count read the app's one PR
  rule (`prFlagDetailsOf`): `PrFlag.earlierBest` / `beaten` / `nameKey` / `day` from the one walk (details run only;
  the push's `prFlagsOf` output unchanged), a yielding details variant for the banner, `countBeatenPrs` over keyed
  rows, and the pure `finishPrLines` (per name key and day, P4: never a record the day already had). Diagnose
  `b3e1a7`.
- **Not in this merge:** b3-ii (delete the rescans and every Hive `is_pr` write, the three switches, the last
  fallback readers, the read ban, the R7/R11 writer pins); 4e-ii, 4e-iii, 4f. S7 (morning-alert) was done in b2a-ii.
- **Founder decisions:** ruling (c) one rule for coach, pushes and app; the board run autonomously with pushes,
  merges and deploys authorised; pre-launch, every account is a test account (CLAUDE.md 1); the badge counts beaten
  records, not first logs (2026-11-10).
- **Blast radius:** platform (`lib/features/train/services/exercise_pr_flags.dart`, `blast_radius.yaml` first match
  above the feature glob); `badge_service.dart` is account; `train_provider.dart` and `finish_pr_lines.dart` feature.
  Pipeline: plan review, the 4.12.8 gate loop, CI via `land_pr --ci-only`, B-pass, merge via `land_pr`. No migration,
  no deploy, no kill switch (two display readers, no write).
- **Execution mode (decided at batch start):** inline, one worktree (`l4e1b3-badge-banner`), fresh Sonnet reviewers per
  round.
- **Plan rounds (sections "4e-i-b3 split and 4e-i-b3-i normative spec, v1" to "4e-i-b3-i v1.3"):** b3 was split
  before round 1 (b3-i readers, b3-ii the stored flag). Round 1 (seats 17, 18): no P0; 3 P1 (the mirror case's stated
  output contradicted P4; no owner guard before the after-scan; P4 keyed by the saved key, not (name, day)) and 10 P2,
  folded as v1.1. Round 2 (seats 19, 20) on v1.1: no P0; 1 P1 found by both (the mixed-type rule keyed on
  `statedUnit`, null for kg and reps) and 9 P2 (the walk's sinks, the cardio flip, the cost rule, the old-test
  mapping), folded as v1.2. Round 3 (seat 21) on v1.2: no P0, no P1; 3 P2 (an unreachable twin test, a non-printable
  value, three under-specified points) folded as v1.3. Converged.
- **Ground truth:** every cite re-read against the tree at `ea0e20431`; the old banner tests run by hand through the
  new rule (round 3); the cost measured on this VPS (new badge walk 22-30 ms vs old 49-152 ms on 3,000 rows, both 156;
  the banner's walk over 16 ms, so its scans yield, per the v1.2 rule).
- **Mutation proof:** 16 mutants, all red (diagnose `b3e1a7`); after the B-pass fold the whole table (re-pointed) plus 6 fold mutants was re-run on the final code.
- **B-pass:** three seats on `e40cf1505`, 16 findings (one P1: the snapshot read was swallowed by the banner's try; confirmed by the existing flip test), all folded or answered (`docs/reviews/l4e1b3-badge-banner-bpass.md`, `docs/audit/l4e1b3-badge-banner.closure.yaml`).
