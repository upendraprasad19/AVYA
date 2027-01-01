---
branch: custom-food-unit
plan: docs/plans/custom-food-unit.md
blast_radius: platform
review_rounds: 4
mechanical_only: true
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-food-unit-bpass.md
---

# Plan Review - programme step 6b: a custom food or drink is measured in g or ml (OI-558 item 3)

- **Scope of this merge:** one live column `user_custom_foods.weight_unit` (migration 200, applied after the founder's go), the unit on the food (local key and cloud column, `'g'` or `'ml'`, absent reads as grams), a `G | ML` toggle in the custom food sheet, the writer stating the unit on every create and edit, the push projection (exactly `'g'` or `'ml'`), the restore round trip, the diet chart reading it through `isLiquidFood`, the off-step fallback text naming ml, ml foods not shareable (the sheet switch, `customFoodShareable`, the `promote-community-item` guard in code), kill switch `disable_custom_food_unit`; diagnose `7d3f9a`, bug class 2.189.
- **Not in this merge:** sharing an ml food (6e, OI-590), a logged ml entry reading "250 ml" and remembering unknown values (6d, OI-587, extended), the lock of an approved food (4c, OI-588), removal of the switch (OI-589), the live deploy of `promote-community-item`, "Estimate with AI" (6c), the AI food log and coach reading the unit (step 7).
- **Founder decisions:** the programme of 2026-12-01 (merge each step once the required checks and reviews pass; a live DB change and a function deploy each need their own go). Decision 2 (a food or drink is measured in g or ml). The explicit go to apply migration 200 was given 2026-12-04; the Edge Function deploy has not been asked or given.
- **Blast radius:** platform (`lib/core/services/sync/sync_community.dart`, `lib/core/services/sync_flags.dart`, a live column). Not ship-dark: the switch is opt-out and default ON, so the full x2 review applied.
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-unit`), fresh Sonnet reviewers.
- **Plan rounds:** four rounds, each on the post-previous-round plan. Rounds 1 and 2 found the substantive defects (the writer must always state the unit because a merge-duplicates upsert cannot clear an omitted column; decisions must run on the merged row; the sheet toggle needs its own row at 320 px; an ml food cannot be shared until review and promotion carry the unit; the apply must precede the client). Round 3 found text, count and sequence defects. Round 4 found no P0/P1 (text and sequence only).
- **Ground truth:** live schema read before and after the apply (no `weight_unit` before; text / nullable / no default / CHECK validated after; privileges; four own-row RLS policies; one trigger), `isLiquidFood` and `FoodRepository.getById`, PostgREST merge-duplicates semantics, `expectWritesMatchLiveSchema` and `backups/live_schema_columns.json`, the live auto-approve trigger. The migration was rehearsed in local docker (21 checks, six mutants red) and reviewed as a draft by a SQL-only seat (`docs/reviews/custom-food-unit-sql-bpass.md`, three findings folded before the go).
- **Build-time evidence:** three new Dart test files plus a Deno case; 17 client mutants (16 red, 1 equivalent, argued and re-attacked by the B-pass), 1 Deno mutant red; whole-project `flutter analyze --no-fatal-infos` clean; `land_pr --ci-only` reported `ci-green` on `798b4af1` with the sweeps run; B-pass `docs/reviews/custom-food-unit-bpass.md` (two seats, no P0 or P1, one P2 and nine P3, folded in the same batch).
