---
branch: l4e1b-app-pr-flag
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 10
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e1b-app-pr-flag-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-i-b1, the exercise-log push sends the app's PR rule (OI-538)

- **Scope of this merge:** the cloud `workout_log_exercises.is_pr` the exercise-log push sends is the app's ONE PR rule (`prFlagsOf`, the rule behind `loadAllExercisePRs`), computed at push time from one snapshot of the box and ORed over the server reader's twin key (`exlogTwinPrFlags`); convergence without a lock (`ExlogPushTracker`: restore skip, seq stop between rows, contest by attempt, one exercise-log-only follow-up that force-pushes the contested keys); the restore fingerprints the cloud's flag; round 10's pauses and yields for UI cost; kill switch `disable_exlog_push_pr_rule`; the two rule files classed as sync engine in `docs/blast_radius.yaml`; OI-567 minted.
- **Not in this merge:** the device readers (receipt, Train rows, preview, coach snapshot and `exercise_history`: b2, which also owns OI-567), the badge, the FINISH banner, the morning alert and deleting the device rescans together with this kill switch (b3), getExerciseHistory free (4e-iii).
- **Founder decisions:** ruling (c) one rule for coach, pushes and app, a difference is a defect; the coach-parity board run autonomously with pushes, merges and deploys authorised; pre-launch, every account is a test account.
- **Blast radius:** platform (`lib/core/services/sync/**`, and the two rule files by their new exact-path rules). Pipeline: plan review rounds 1 to 10, the 4.12.8 gate loop (whole-project analyze, pre-commit gates, CI via `land_pr --ci-only`), B-pass, merge via `land_pr`.
- **Execution mode (decided at batch start):** inline, one worktree (`l4e1b-app-pr-flag`), fresh Sonnet reviewers per round.
- **Plan rounds (sections "4e-i-b split after round 2" to "4e-i-b1 round 10 cost fold" of the plan):** rounds 1 and 2 reviewed 4e-i-b whole and did not converge (round 2: seat P 5 P1, seat R 4 P1), so the piece was split into b1 / b2 / b3 with every round-2 finding routed to the part that owns it. Rounds 3 to 8 reviewed b1: the rule settled in round 3 (300-history oracle against the app's PR list); rounds 4 to 8 worked through a sync running during a restore: every locking design (lock, slot, epoch, stale timeout) had a gap and was rejected, and the design moved to no lock with one follow-up. Round 9 converged (seat K could build no history or interleaving with a wrong pushed flag or a lost push; seat L's test and consistency points folded). Round 10 came back at build when the measured cost broke the plan's 50 ms bar: seats M and N found no P0/P1, their folds (pauses, yields, owner re-checks) are in the plan.
- **Ground truth:** every writer and reader cite re-read against the tree, every server reader of `is_pr` under `supabase/functions` named, the twin key compared with `_shared/live_exercise_rows.ts`, the cost measured on the VPS as the longest 1 ms timer gap over the whole pass (2,000 rows, common and one-name shapes).
- **Build-time evidence:**
  - Tests: the push behavioral file (47 cases on the stub server, with one-shot holds and an apply log), the rule's unit and yielding cases, the 300-history one-rule oracle, the tracker and twin unit tests; four existing tests repointed, not loosened (the natural-key guard test moved from character windows to the bundle builder's body).
  - Mutation proof: 35 build mutants (34 red, M9b argued equivalent), round-10 mutants all red, B-pass seat B's 56 of its own (10 green ones pinned by new rows in the fold, the rest red or argued equivalent), 19 fold mutants all red.
  - Whole-project `flutter analyze --no-fatal-infos`: 0 warnings, 0 errors. CI on PR #404 green on `9ab2b5d1` (full suite, sweeps ran) before the B-pass; the fold commit re-ran all 36 test files that reach the push or the restore (438 tests) and the gate loop.
  - B-pass (three fresh seats, no P0/P1): `docs/reviews/l4e1b-app-pr-flag-bpass.md`, 19 findings, all folded or answered; closure `docs/audit/l4e1b-app-pr-flag.closure.yaml`.
