---
branch: custom-food-manage
plan: docs/plans/custom-food-manage.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-food-manage-bpass.md
---

# Plan Review - programme step 4a: view and edit a custom food (OI-558 item 1)

- **Scope of this merge:** `NutritionWriteService.upsertCustomFood` is the one writer of a custom food (create and edit, one lock), with the pure rules in `custom_food_rules.dart`; `CustomFoodNotifier.addCustomFood` delegates to it and `editCustomFood` is new; the chip in "Your foods" opens a prefilled sheet. The push projection sends `approved` only when true, the restore skips a held id and stamps `type: 'food'`, both behind the opt-out switch `disable_custom_food_edit_sync` (debug builds only; removal OI-578); the coach snapshot reader skips `custom_food_` keys. Bug class 2.183.
- **Not in this merge:** delete (step 4b, OI-577, design carried in `docs/plans/custom-food-delete.md`, its own plan review); the tombstone / cross-device delete product call (founder-owned); removing the switch (OI-578).
- **Founder decisions:** the programme of 2026-12-01 ("Go with your recommendations": merge each step once the required checks and reviews pass, short report after; live DB changes and function deploys need their own approval: none here); 2026-12-03: steps 3 to 6 do not wait for the coach board.
- **Blast radius:** platform (`lib/core/services/sync/**`, `sync_flags.dart`, `nutrition_write_service.dart`; `docs/blast_radius.yaml`). Not ship-dark (the edit is the feature), so the full x2 review applied, plus a round-3 convergence check because step 4 was split.
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-manage`), fresh Sonnet reviewers.
- **Plan rounds:** the original step-4 plan (delete included) did not converge across rounds and was split (CLAUDE.md 4.12.1) into 4a (this) and 4b. Round 1, 2 and 3 on the 4a plan: the third found no P0 or P1 and the plan converged; findings by round and their folds are in section 6 of the plan, each fold verified against code by me.
- **Ground truth:** live `pg_indexes` / `pg_policies` / trigger read for `user_custom_foods` (unique index on `(user_id, lower(name))`, update policy without a column restriction, `trg_auto_approve_community` owns `approved`), 2 rows with 0 whose id differs from the client's v5 formula; the writer and every reader of the `custom_food_` keys grepped; the repository's collapse rule read; Hive key iteration order confirmed.
- **Build-time evidence:**
  - Tests: `custom_food_edit_behavioral_test.dart` (real Hive, real writer and repository), `custom_food_edit_sync_test.dart` (paging stub), `custom_food_edit_sheet_test.dart`, `coach_snapshot_custom_food_not_exercise_test.dart`; five source-grep tests repointed, never loosened.
  - Mutation proof: 30 mutants, first run 28 red and 2 survivors (a lock test with no window; a restore test that could not see an overwrite), both fixed and re-run red; lib files byte-identical after (diagnose `d3b7e1`).
  - B-pass (two fresh seats, 18 findings, no P0 or P1, all folded or recorded: OI-579 for the one residual; `docs/reviews/custom-food-manage-bpass.md`); 19 more mutants N1-N19, 50 mutant runs in all, every one red.
  - Whole-project `flutter analyze --no-fatal-infos` and CI: recorded at the merge.
