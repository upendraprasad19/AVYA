---
branch: l4e1b3ii-stored-flag-readers
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: pending
bpass_review: docs/reviews/l4e1b3ii-stored-flag-readers-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-i-b3-ii-a, no reader reads the stored PR flag (OI-538)

- **Scope of this merge:** every device reader of an exercise-log row's PR state stops falling back to the stored
  `is_pr` (the device PR provider's `isPrOf`, the workout receipt, the coach snapshot's row flag and PR summary, the
  push loop); the two switches whose OFF path read it (`disable_device_pr_rule`, `disable_exlog_push_pr_rule`) are
  removed with their OFF paths and helpers; the restore fingerprint reads the CLOUD row's flag; the read ban
  `exlog_is_pr_read_ban_test.dart`. Diagnose `b3a2f7`.
- **Not in this merge:** b3-ii-b (the rescans and every Hive `is_pr` write, the third switch
  `disable_exlog_canonical_name`, the R7/R11 writer pins); 4e-ii, 4e-iii, 4f.
- **Founder decisions:** ruling (c) one rule for coach, pushes and app; the board run autonomously with pushes,
  merges and deploys authorised; pre-launch, every account is a test account (CLAUDE.md 1).
- **Blast radius:** platform (`sync_workout.dart`, `sync_flags.dart`); the rest feature or account. Pipeline: plan
  review, the 4.12.8 gate loop, CI via `land_pr --ci-only`, B-pass, merge via `land_pr`. No migration, no deploy, no
  new kill switch (two removed).
- **Execution mode (decided at batch start):** inline, one worktree (`l4e1b3ii-stored-flag-readers`), fresh Sonnet
  reviewers per round.
- **Plan rounds (sections "4e-i-b3-ii split and 4e-i-b3-ii-a normative spec, v1" to "4e-i-b3-ii-a v1.3"):** b3-ii was
  split before round 1 (readers first, then the writers). Round 1 (seats 22, 23): 2 P0 and 4 P1, all missing sites or
  tests in the plan's lists (the null-aware sites the switch removal makes dead, the ban's exact lines, two
  source-grep / equality tests), design confirmed; folded as v1.1. Round 2 (seats 24, 25) on v1.1: one behavioural P1
  (the skip-for-restore path must still reach the index commit, 24-F2), unused imports (P0, analyzer), more test
  sites; folded as v1.2, which makes the build run every test naming a changed symbol. Round 3 (seat 26, mechanism
  only) on v1.2: no P0, no P1; one P2 taken (the restore fingerprint read the Hive row, a trap for b3-ii-b) and one P3;
  folded as v1.3. Converged.
- **Ground truth:** every cite re-read against the tree at `b7fbadb1f`; whole-project analyze 0 warnings; the 64 test
  files naming a changed symbol or key run green (1,193 tests).
- **Mutation proof:** see diagnose `b3a2f7`.
