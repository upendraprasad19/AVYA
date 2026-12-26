---
branch: ml-food-share-part2
plan: docs/plans/food-database-weight-unit.md
blast_radius: platform
review_rounds: 4
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/ml-food-share-part2-bpass.md
---

# Plan Review - programme step 6e part 2: food_database.weight_unit and the one unit rule (OI-590)

- **Scope of this merge:** part 2a, migration 202 (`food_database.weight_unit text`, CHECK g or ml, the library's 145 ml rows marked behind a count guard; APPLIED LIVE 2026-12-06 08:26 IST after the founder's explicit go, version 20261206025647), its rehearsal harness and pins; part 2b, the code half: `_shared/serving_unit.ts` `servingUnitOf` and the app's `customFoodServingUnit` as the one rule per side, `suggestMeal` carrying `serving_unit` and one note in both handlers, `promoteFoods` copying the unit and no longer skipping ml, the coach-one-rule row, the registry and the docs.
- **Not in this merge (founder-owned, ledgered `blocked_on_user` B3b, B3c):** the deploys of `ai-proxy` (v133 to v134) and then `promote-community-item` (v24 to v25); each needs the founder's own go. Until they are deployed the live functions behave as before (promote v24 still skips ml).
- **Plan rounds:** part 2a: two rounds, each with two SQL seats and two consumer and process seats (section 5 of the plan); part 2b: two rounds of four fresh Sonnet seats on the plan (section 7), v3 converged. `review_rounds: 4` counts the rounds of both parts.
- **Ground truth:** live state read by SELECT (1431 rows, 145 ml, constraints, indexes, policies, referrers, no dependent objects), the asset's 145 ml ids derived independently (uuid v5) and compared both ways, the deployed function bodies read, every `weight_unit` reader grepped across `lib/`, `test/` and `supabase/functions/`; a false premise (CI red for code naming the column) found by a review seat and corrected in seven documents.
- **Build-time evidence:** the SQL rehearsal (34 cases, 10 mutants red, one run on the numbered file); Deno and Dart tests that loop one shared fixture; 28 TypeScript and Dart mutants, each applied once with the match count confirmed, each reddening at least one test; `flutter analyze` of the whole project clean; `deno check` of the whole functions tree clean; the CI leg green on the build commit (`land_pr.sh 442 --ci-only`).
- **B-pass:** the SQL B-pass on the draft (`docs/reviews/food-database-weight-unit-sql-bpass.md`, 11 findings) and four seats on the built diff (`docs/reviews/ml-food-share-part2-bpass.md`, 17 findings, no P0 or P1, 16 folded and 1 accepted).
- **Closure:** `docs/audit/2026-12-05_custom_food_ml_share.closure.yaml` (26 entries).
