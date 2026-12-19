---
branch: oi-623-coach-saved-foods
plan: docs/plans/coach-suggest-own-foods.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi-623-coach-saved-foods-bpass.md
---

# Plan Review - the Coach's suggestMeal offers the user's own saved foods (OI-623)

- **Scope of this merge:** `supabase/functions/_shared/saved_foods.ts` (`loadSavedFoodRows`, `ownFoodCandidatesOf`, `ownFoodServingValues`) and the default handler of `supabase/functions/_shared/tools/nutrition/suggestMeal.ts`, behind the secret `DISABLE_SUGGESTMEAL_OWN_FOODS` (removal OI-639). No migration, no client change.
- **Not in this merge (founder-owned):** the `ai-proxy` deploy (the bundle that holds `suggestMeal`; live is v135) needs the founder's own go; then the device check.
- **Founder decision:** OI-623 yes, with the step 7 rule (2026-12-06); the 2026-11-30 rule 25.
- **Blast radius:** platform (`_shared/**`). Execution mode: inline, one worktree, fresh Sonnet reviewers, never Opus.
- **Plan rounds:** round 1 (2 fresh seats: server mechanism; rule 25, registry, tests and process): 6 P1 (a bare `animalRowAllowed` is false for a plain name; the name rule fails open; the early empty-library return swallows own foods; a null-unsafe comparator and note; the registry grammar needs a Port the surface imports; the unknown-protein rule at target 0), all folded in v2. Round 2 (2 fresh seats on v2: design correctness; gates, registry grammar and merge path): no P0 or P1, four P2 and several P3 (fixture rows the app and server read differently, the shared `SuggestionItem` type, a promoted food offered twice, strict import clauses), all folded in v3.
- **Ground truth:** `user_custom_foods` has no veg flag (live schema snapshot); the comparator checked on 3000 random sets (strict weak order, library-only order unchanged); the name rules run over realistic names for the five food types; the registry grammar walked check by check; `fakeSb` read for what it records.
- **Build-time evidence:** 42 mutants over the new tests, each applied once with its match count asserted and the file restored (all red); the Dart reading of the serving fixture caught a wrong hand-written value; CI green on the PR head.
- **B-pass:** two seats on `7c2c51d12` after CI was green; one P1 (a corrupted registry block, repaired), every P2 folded, accepted P3s stated in the diagnose doc (`docs/reviews/oi-623-coach-saved-foods-bpass.md`).
