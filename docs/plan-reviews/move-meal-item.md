---
branch: move-meal-item
plan: docs/plans/move-meal-item.md
blast_radius: account
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/move-meal-item-bpass.md
---

# Plan Review - programme step 5b: a Move action on a logged meal, and moving one food out of a combined entry (OI-558 item 6)

- **Scope of this merge:** `NutritionWriteService.moveMealItem`, the pure `splitMealRows` and `destinationKeyFor` (the key rule `moveMealLog` now shares), a synchronous in-flight claim in `moveMealLog` and around the split's write; the MOVE chip on `TodaysMealsCard`, the long-press item, `widgets/move_meal_sheet.dart`, `MoveMealFlags` (kill switch `disable_move_meal_item`); SoT concept `nutrition_item_move`; diagnoses `5b2d71` (the latent `DateTime.parse` key defect) and `7c1f4a`.
- **Not in this merge:** a re-combine or undo of a split (OI-585, `blocked_on_user`, product call; the v2 undo was removed after round 2), removal of the switch (OI-584), the slot sync's alphabetical cross-slot push order (a stated limitation, `platform` tier).
- **Founder decisions:** the programme of 2026-12-01 ("Go with your recommendations": merge each step once the required checks and reviews pass, short report after; live DB changes and function deploys need their own approval; none here). OI-558 item 6 asked for an obvious move action including moving one food out of a combined entry.
- **Blast radius:** account (`lib/core/services/nutrition_write_service.dart`, `docs/blast_radius.yaml:441`). Not ship-dark (default ON), so the full x2 review applied.
- **Execution mode (decided at batch start):** inline, one worktree (`move-meal-item`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1): 1 P0 (the headline "day total unchanged" was false for AI-override and Edit-Macros rows: stored totals are not the item sums; folded as an allocation rule), 3 P1 (positional `itemIndex` under staleness; registry ranges; tests that could not redden), 7 P2, 4 P3. Round 2 (v2): 2 P1 (T6's mutant could not redden; the undo added in v2 overwrote a later edit), 7 P2, 7 P3; the undo was REMOVED (its four findings shared one cause). Round 3 (v3): 1 P1, found in MY round-2 fold (starting `moveMealLog`'s put and delete together loses the food when the put fails; replaced by a synchronous in-flight claim; debugging class 2.187). Round 4 (v4): converged, one stale-text defect (a rejected design left in the plan) removed.
- **Ground truth:** Hive 2.2.3 `putAll` / `syncWrite` / `cancelTransaction` read in the pub cache (rounds 1, 3, 4); the slot engine push order and `nslotPlaceKey`; `NutritionReadService.totalMacrosForDate`; every writer of stored totals (`logMeal` override, `editLog`); the registry parity, Gate 7/9/42/50 scripts; the card's gesture arrangement.
- **Build-time evidence:** 75 tests in four new files; 26 writer/sync mutants and 30 sheet/card/wiring mutants (survivors found and closed: M1, M7, M19, M22, M25, M26, and the overlapping close guards); B-pass `docs/reviews/move-meal-item-bpass.md` (two seats, no P0/P1, 15 findings, all folded in the same batch); CI first run caught one ledger test (`signed_out_provider_rebuild_behavioral_test`: a new `authUserIdTokenProvider` watcher), fixed.
