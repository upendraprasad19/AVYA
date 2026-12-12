---
branch: l4e1b3ii-stored-flag-readers
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e1b3ii-stored-flag-readers-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-i-b3-ii (a + b), the stored PR flag is neither read nor written (OI-538)

- **Scope of this merge:** every device reader of an exercise-log row's PR state stops falling back to the stored
  `is_pr` (the device PR provider's `isPrOf`, the workout receipt, the coach snapshot's row flag and PR summary, the
  push loop); the two switches whose OFF path read it (`disable_device_pr_rule`, `disable_exlog_push_pr_rule`) are
  removed with their OFF paths and helpers; the restore fingerprint reads the CLOUD row's flag; the read ban
  `exlog_is_pr_read_ban_test.dart`. Diagnose `b3a2f7`. Then b3-ii-b in the same PR (no standalone value, one CI
  and B-pass cycle): the writers of the stored flag (`logExercise`'s rescan, `editLog` / `deleteLog`'s
  `_rescanAllPrsFor`, the restore's copy of the cloud flag) and the last switch `disable_exlog_canonical_name` are
  removed; the ban covers writes; the R7/R11 pins are repointed to the rule. Diagnose `b3b2c9`.
- **Not in this merge:** 4e-ii, 4e-iii, 4f.
- **Founder decisions:** ruling (c) one rule for coach, pushes and app; the board run autonomously with pushes,
  merges and deploys authorised; pre-launch, every account is a test account (CLAUDE.md 1).
- **Blast radius:** platform (`sync_workout.dart`, `sync_flags.dart`); the rest feature or account. Pipeline: plan
  review, the 4.12.8 gate loop, CI via `land_pr --ci-only`, B-pass, merge via `land_pr`. No migration, no deploy, no
  new kill switch (three removed).
- **Kill-switch removal (4.12.4):** `disable_device_pr_rule` and `disable_exlog_push_pr_rule` (b3-ii-a) and
  `disable_exlog_canonical_name` (b3-ii-b) are removed with their OFF paths; none was ship-dark (none in
  `docs/ship_dark_pending_review.yaml`, checked). The plan rounds below are each removal's full review; the B-pass
  covers the whole PR.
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
- **b3-ii-b plan rounds (sections "4e-i-b3-ii-b normative spec, v1" to "4e-i-b3-ii-b v1.2"):** round 1 (seats 27,
  28) on v1: no P0/P1, both converged; folded no vacuous pins (27-F1), the canonical-name cases, the restore guard,
  the fingerprint both ways and the complete doc list as v1.1. Round 2 (seat 29) on v1.1: no P0/P1; folded the
  per-comparison strict-`>` pins, the restore case's harness, the drift gate run and the fixture audit as v1.2.
  Converged.
- **Ground truth:** b3-ii-a: every cite re-read against the tree at `b7fbadb1f`; whole-project analyze 0 warnings;
  the 64 test files naming a changed symbol or key run green (1,193 tests). b3-ii-b: cites re-read against
  `9cd0ccd46`; whole-project analyze 0 warnings; the 237 test files naming a changed symbol or key run green.
- **Mutation proof:** see diagnoses `b3a2f7` and `b3b2c9`.
