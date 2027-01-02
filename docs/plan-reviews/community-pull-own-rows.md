---
branch: community-pull-own-rows
plan: docs/plans/community-pull-own-rows.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/community-pull-own-rows-bpass.md
---

# Plan Review - OI-568: the community pull stops copying the user's own approved food and exercise into shared boxes (programme step 3b)

- **Scope of this merge:** `SyncService.syncCommunityItems` returns first thing unless the debug-build switch `configBox['disable_community_pull_removal']` is set (`SyncFlags.communityPullRemovedEnabled`, opt-out polarity, an unreadable box leaves the removal ON); the old body stays verbatim behind it (OI-570 removes it). `SeedService._removePulledCommunityCopies` (called right after step 3's `_removeOwnFoodCopies`, before the fast path) deletes once per device (`migrationBox['community_pulled_copies_removed_v1_done']`) the account-owned `foodBox` rows (`FoodRepository.isAccountOwnedRow`) and the `exerciseBox` rows with `source == 'community'` AND a `user_id` (`ExerciseRepository.isAccountOwnedExerciseRow`). Closes OI-568; files OI-569 (Stop hook for an open programme step) and OI-570.
- **Not in this merge:** delivery of OTHER users' approved items to the app (OI-96's product decision; the pull never did it under own-only RLS); removing the switch and the old body (OI-570); a per-reader filter on `exerciseBox` (25 direct readers, the writer is removed instead). Stated residuals: an old-build tab that pulls after the delete re-writes a row that stays; the switch re-opens the exercise leak. The merge does NOT claim "no cross-account copy remains".
- **Founder decisions:** the programme of 2026-12-01 ("Go with your recommendations": merge each step once the required checks and reviews pass, short report after; live DB changes and function deploys need their own approval: none here); 2026-12-03: steps 3 to 6 do not wait for the coach board; the founder asked for the stop-hook OI (OI-569).
- **Blast radius:** platform (`lib/core/services/sync/**`, `sync_flags.dart`; `docs/blast_radius.yaml:115`; requires `regression_test`, `behavioral_test_path`, `code_review_b_pass`, `feature_flag`, the last is a convention, `scripts/safe_push.sh:132`). Not ship-dark (the removal is ON by default), so the full x2 review applied.
- **Execution mode (decided at batch start):** inline, one worktree (`community-pull-own-rows`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1, a fresh reviewer, read-only, live SELECTs): NOT converged, 2 P1: the exercise delete keyed on `source == 'community'` alone contradicted step 3's pinned rule (a community row with no `user_id` is shared data) and would have broken four seed upgrade tests (`library_seed_v15/v16/v18/v24`); the omission of those tests from the plan. 5 P2 (the food half of the two-account test could not redden under the main mutant; the old-web-tab residual was understated; OI-568's done-when disagreed with the plan; CLAUDE.md 4.6.4 tension; omitted doc cites), 3 P3; the architecture was confirmed. Round 2 (v2, a second reviewer told to assume round 1 missed things): CONVERGED, no P0 or P1; 3 P2 (the food leg of the removal test could not redden two mutants because step 3's delete runs first with the same predicate; the repoint and the unreadable-configBox test; the registry concept and the equipment entry), 4 P3 (a false claim that `createCustomExercise` uses the helper, the count of seed tests, wording). Findings by round are in section 8 of the plan; every fold was verified against code by me.
- **Ground truth:** live `pg_policies` for `user_custom_foods` and `user_custom_exercises` (own-only SELECT, read three times by three reviewers and me), the row counts (2 foods and 19 exercises, 0 approved, 0 NULL `user_id`), the bundled assets read by script (exercise 872 rows, food 1444, no `user_id`, no `is_custom`, no `source: community`), every `exerciseBox` / `foodBox` writer grepped, every `exerciseBox` reader listed, the first version of the pull read from git (`.select()` with no projection), the six `seedIfNeeded` callers.
- **Build-time evidence:**
  - Tests: `community_pull_own_rows_behavioral_test.dart` (6, real `SyncService` against the paging stub), `community_pulled_copies_removal_behavioral_test.dart` (12, real Hive), the legacy paging file repointed (40 tests green), the four seed upgrade tests, step 3's tests, the engine-tier and public-API contracts. No red-first run (code before tests): the protection is the mutation proof.
  - Mutation proof: 25 mutants (17 at build time, 8 proposed by the B-pass seat B), each applied once with the match count checked, files checksummed before and verified byte-identical after (diagnose `ac8d4a`).
  - B-pass (two seats, no P0 or P1; 13 findings, all fixed, `docs/reviews/community-pull-own-rows-bpass.md`).
  - Whole-project `flutter analyze --no-fatal-infos` and CI (green on `45fa281e`, plan-generator sweeps ran): recorded at the merge.
