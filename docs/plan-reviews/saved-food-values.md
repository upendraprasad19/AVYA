---
branch: saved-food-values
plan: docs/plans/saved-food-values.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/saved-food-values-bpass.md
---

# Plan Review - programme step 7: the AI food log and the Coach use the user's saved food values (OI-558 item 4)

- **Scope of this merge:** ONE server rule (`supabase/functions/_shared/saved_foods.ts`) used by the `ai-proxy` `food_text_analysis` branch (opt-in key `use_saved_foods`, strictly true) and the coach `logMealByText` tool; the client reads the resolved keys through `savedFoodExtrasOf`, stores real grams and the 6d-i unknown marker through the unchanged writer, and shows the caption and `?` for an unknown macro; the rule-25 registry rows, the SoT concept, diagnose `e7b3d2`, bug class 2.191, OI-622 and OI-623, the corrections of every "step 7 writes the unit" promise.
- **Not in this merge (founder-owned, ledgered `blocked_on_user`):** the `ai-proxy` deploy (it also carries the merged 6d-iii manual sentence; until then the live server ignores `use_saved_foods` and the app's reading of the extras is inert), the device check, OI-623 (should `suggestMeal` offer the user's own foods). No migration, no live write.
- **Founder decisions:** the programme of 2026-12-01 ("Go with your recommendations"); OI-173 (no cold-start weight) is unrelated; the 2026-11-30 rule 25 (coach and app use one rule).
- **Blast radius:** platform (`ai-proxy/index.ts` and `_shared/**` by path; the client files account or feature). Ship-dark does not fit (the coach resolves by default, no flag), so the full x2 review and `bpass: accepted` apply; the secret `DISABLE_SAVED_FOOD_LOOKUP` is the rollback (removal OI-622).
- **Execution mode (decided at batch start):** inline, one worktree (`saved-food-values`), fresh Sonnet reviewers, never Opus.
- **Plan rounds:** round 1 (2 fresh Sonnet seats, server and client): 3 P1 (the prompt left the fallback items with no numbers; the coach totals are stored by the client as overrides; a persisted unit had no reader), 12 P2, folded in v2 (the model keeps its own estimate, totals recomputed from the final items, no persisted unit). Round 2 on v2 (2 seats): no P0 or P1, 14 P2 and P3 (short refs `S1..S5`, strays stripped, the name-matching pipeline, caps, the `_std` rule, resolver ordering, a fail-open read, the registry shape, doc corrections), folded in v3. No P0 in either round.
- **Ground truth:** the live `user_custom_foods` columns, unique index and row counts read by SELECT (2 rows, none `_std`-only, none without serving grams, none ml, none over 64 characters); the `ai-proxy` branch, the coach parser and the tool loop read at `fa108fce5`; every reader of a stored item's grams or unit grepped across `lib/`, `test/` and `supabase/functions/` (value-semantics sweep, CLAUDE.md 4.1.5); the byte-identity with no candidates pinned by a golden captured from the pre-change parser.
- **Build-time evidence:** 5 new Dart test files plus 2 Deno files (30 and 9 tests) and the repointed pins; 45 mutants (11 client and 14 server at build, 10 widget and 10 server after the fold), each applied once with its match count asserted and the files restored byte-identical, all red; whole-project `flutter analyze --no-fatal-infos` has no error or warning; whole-tree Deno 2729 passed at build (the 2 uncaught `AddrInUse` errors in `future-prediction` and `re-engagement` are the VPS port quirk); CI green on `c0aa29dbd`.
- **B-pass:** two seats on `c0aa29dbd` after CI was green, no P0 or P1; thirteen findings, one false alarm (probed), every other finding folded in the fold commit (`docs/reviews/saved-food-values-bpass.md`). The headline fix: the resolver is the ONLY producer of the saved keys also when no food is listed.
- **Closure:** `docs/audit/2026-12-05_saved_food_values.closure.yaml` (34 entries).
