---
branch: foodsearch-own-foods
plan: docs/plans/foodsearch-own-foods.md
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/foodsearch-own-foods-bpass.md
---

# Plan Review - OI-557 + OI-212: the food search reads the signed-in user's own foods, and no other account's (programme step 3)

- **Scope of this merge:** `FoodRepository` ignores every account-owned `foodBox` row (`is_custom == true` or a `user_id`) and `search` lists the signed-in user's own foods (`customBox`, through the guarded box, newest `created_at` per id, total and lossless) before the bundled library, as copies tagged `is_custom` (the Search tab's "Yours" tag); `getById` falls back to the own food; `addCustomFood` stops writing the device-wide `foodBox`; `SeedService._removeOwnFoodCopies` deletes the copies already on a device once (`migrationBox['food_box_own_copies_removed_v1_done']`). Closes OI-557 and OI-212.
- **Not in this merge:** the community pull (`sync_community.dart`), BOTH legs (food into `foodBox`, exercises into `exerciseBox`): OI-568, programme step "3b", before step 4. It was in plan v2 and was split out because that one edit made the batch `platform` tier (a kill switch, a new sync-engine import that fails `blast_radius_sync_engine_platform_test`, a repointed paging test, the exercise readers): CLAUDE.md 4.12.1. The merge does NOT claim "no cross-account copy remains": the exercise leg is visible to another account until OI-568.
- **Founder decisions:** the programme of 2026-12-01 ("Go with your recommendations": merge each step once the required checks and reviews pass, short report after; decision 6: OI-212 is part of the programme, unified search); 2026-12-03: steps 3 to 6 do not wait for the coach board (the founder asked why they did).
- **Blast radius:** account on every file the batch edits (measured with `scripts/blast_radius_from_diff.dart` on the full list, docs and tests included; `account` needs `regression_test`, `behavioral_test_path`, `code_review_b_pass`, no feature flag, `docs/blast_radius.yaml:20-25`). Pipeline: plan review x3, the 4.12.8 gate loop (whole-project analyze, pre-commit gates, CI via `land_pr --ci-only`), B-pass, merge via `land_pr`.
- **Execution mode (decided at batch start):** inline, one worktree (`foodsearch-own-foods`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1): NOT converged, 2 P1: the community pull is a second writer (RLS own-only, verified live by me against `pg_policies`, I had written the opposite), and `customBox` is `rawBox`, which throws where `search` and `getById` never did. Round 2 (v2, a different reviewer): NOT converged, 2 new P1, both from the one edit of `sync_community.dart` (platform tier needs a kill switch; a new sync-engine import fails the engine contract test): the signal 4.12.1 names, so v3 splits the pull out. Round 3 (v3, a third reviewer, asked to attack the split): no design defect; one P1 in the board text (OI-568's "Done when" named only exercises: fixed), P2 an orphaned import after the `clearCache` removal (verified), a static single-flight that was untestable and a hazard across tests (dropped), test (c) fixtures, a missing shared-id test, the plan-review record in the file list, a false clause in the loss paragraph. Findings by round are in section 8 of the plan. No round 4: nothing in round 3 changed the design and every fold was verified against code by me.
- **Ground truth:** live `pg_policies` for `user_custom_foods` and `user_custom_exercises` (own-only SELECT) and the row counts (2 foods, 0 approved), the bundled asset read by script (1444 rows, 22 keys, 0 `is_custom`, 0 `user_id`, seven sources), `guarded_box.dart` and `hive_service.dart` read in full, every `foodBox` / `FoodRepository` / `getById` caller grepped, the eight test fakes counted, the six `seedIfNeeded` callers and the tests that call it listed.
- **Build-time evidence:**
  - Tests: `food_search_own_foods_writer_to_reader_test.dart` (17, real Hive, two-account switch, four box-state classes, the real `addCustomFood`), `food_box_own_copies_removal_behavioral_test.dart` (6, incl. the fast path of the real `seedIfNeeded`), `food_search_own_food_mark_test.dart` (the Search tab). No red-first run (code before tests): the protection is the mutation proof.
  - Mutation proof: 34 mutants (25 at build time, 9 after the B-pass), 34 red, 0 survivors, every failure a real assertion, files restored and diffed (diagnose `a59977`); one equivalent TODAY (own-vs-shared id de-dup), stated.
  - B-pass (two seats, no P0 or P1; 18 P2/P3 findings all fixed, `docs/reviews/foodsearch-own-foods-bpass.md`).
  - Whole-project `flutter analyze --no-fatal-infos` and CI: recorded at the merge.
