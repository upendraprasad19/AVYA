---
branch: l4e1b2-device-readers
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 5
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e1b2-device-readers-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-i-b2a-i, the device UI reads the app's PR rule (OI-538)

- **Scope of this merge:** every device UI reader of a row's PR state reads the app's ONE PR rule
  (`prFlagDetailsOf`, the same walk the exercise-log push uses since b1) through `devicePrFlagsProvider`: the workout
  receipt (Home's View Card, the calendar day sheet, the completion sheet), the Train rows' trophy and the exercise
  preview sheet. A key the provider has not seen, or one written after it built (`isPrOf`, `builtAtMs`), reads its
  stored flag. The writers that could leave a seen key stale invalidate the PR list (the edit sheet through a
  container captured before its first await, `_persistCompletion` in a `finally`, a failed coach `log_set`, a chat
  draft that stops after a save). Kill switch `disable_device_pr_rule`.
- **Not in this merge:** the coach snapshot, `exercise_history`, `exercisePrRepsAtValue` and the S7 morning alert
  (b2a-ii); the OI-567 twin merge (b2b); the badge, the FINISH banner, deleting the device rescans and both kill
  switches (b3).
- **Founder decisions:** ruling (c) one rule for coach, pushes and app, a difference is a defect; the coach-parity
  board run autonomously with pushes, merges and deploys authorised; pre-launch, every account is a test account.
- **Blast radius:** platform (`lib/core/services/sync/sync_flags.dart`, the rule file `exercise_pr_flags.dart`).
  Pipeline: plan review, the 4.12.8 gate loop (whole-project analyze, pre-commit gates, CI via `land_pr --ci-only`),
  B-pass, merge via `land_pr`.
- **Execution mode (decided at batch start):** inline, one worktree (`l4e1b2-device-readers`), fresh Sonnet reviewers
  per round.
- **Plan rounds (sections "4e-i-b2a" to "4e-i-b2a-i v5.1" of the plan):** rounds 1 to 3 reviewed b2a whole (the UI
  readers plus the coach and the S7 morning alert) and did not converge, so b2a was split into b2a-i (UI readers) and
  b2a-ii (coach + S7), every finding routed to the part that owns it. Round 4 (seats 7 and 8) on b2a-i: one shared P1
  (the edit sheet's `ref` throws after unmount; fixed by capturing the container before the first await). Round 5
  (seats 9 and 10): no P0 and no P1; their P2/P3 points folded as v5.1 (identity equality, the coach early returns,
  the receipt text, the twin choice). Converged.
- **Ground truth:** every writer and reader cite re-read against the tree (the four `updated_at_ms` stamps in
  `workout_write_service.dart`, both `_loggedExerciseRows` callers, the receipt's three hosts); every UI read of
  `['is_pr']` enumerated and pinned by a source test; the cost measured on the VPS (2,000 rows: 72 ms warm to
  341 ms cold, absolute budget 2,000 ms).
- **Build-time evidence:**
  - Tests: the provider's behavioral file (19 cases incl. the 2,000-row cost case), the widget readers (TrainScreen,
    preview, DayDetailSheet; rule ON and OFF), the freshness writers (completion `finally`, edit sheet dismissed mid
    save), the coach refresh (failed `log_set`, draft owner change), the caller wiring pins, the details unit tests,
    and the one-rule oracle extended to details.
  - Mutation proof: 19 build mutants, all red; B-pass seat B's 49 of its own (23 red, 26 green): the fold pinned 21
    of the 26 plus N46 and T1 (all red on re-run), 5 argued equivalent in the diagnose doc; the fold's `stopEarly` pin
    mutated red.
  - Whole-project `flutter analyze --no-fatal-infos`: 0 warnings, 0 errors. CI on PR #407 green on `feab81c06`
    (full suite, sweeps ran) before the B-pass.
  - B-pass (three fresh seats, no P0/P1): `docs/reviews/l4e1b2-device-readers-bpass.md`; closure
    `docs/audit/l4e1b2-device-readers.closure.yaml`.
