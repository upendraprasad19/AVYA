---
bug_id: dd4ebc
date: 2026-12-07
batch: oi-623-coach-saved-foods
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  OI-623, founder decision 2026-12-06: the coach's `suggestMeal` tool suggested meals from the shared `food_database` only, so a PRO user who
  saved "Amul Shake" never had it suggested, while the app's own food search lists own foods first and step 7 already logs them with their saved
  values. Writer: `supabase/functions/_shared/tools/nutrition/suggestMeal.ts` `handler` built its picks from three literal-limit `food_database`
  queries. Reader: the model (the tool result goes to `runToolLoop`); no `lib/` code reads `top_picks` (grep 2026-12-07).
concept: >
  Rule 25 (coach and app use one rule): the coach states the values the app shows (`customFoodStdFields`, whole numbers per serving) and the
  unknown rule of step 7 (a blank macro is unknown, never 0), through ONE shared module (`_shared/saved_foods.ts`) and two fixtures that a Deno
  test and a Dart test both read. A feature, not a defect fix: no bug class is added.
sot_registry_entry: saved_food_resolution
writers:
  - { file: supabase/functions/_shared/saved_foods.ts, method: "loadSavedFoodRows (the one bounded read, null = failed), ownFoodCandidatesOf (per-row user_id re-check), ownFoodServingValues (the app's rule)", line: 299 }
  - { file: supabase/functions/_shared/tools/nutrition/suggestMeal.ts, method: "ownNameAllowed, ownPicksFor, defaultHandler (the merge before the empty-library return, isHit, the null-last comparator, the notes)", line: 258 }
readers:
  - { file: supabase/functions/_shared/tools/registry.ts, method_or_widget: "suggestMeal is a tier pro tool; the answer is the model's function response (no client reader)", line: 1 }
hive_key_prefix: none
hive_key_formula: "none (server only)"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: user_custom_foods (read only, service role, explicit columns, .eq user_id, newest 200)
cloud_columns: "none added; read: the step 7 SAVED_FOOD_COLUMNS"
contract_test_path: supabase/functions/_shared/tools/__tests__/suggestMeal_own_foods_test.ts
related_bugs: [e7b3d2, c3f7d1]
recurrence: >
  Not a recurrence. Sibling of step 7 (`e7b3d2`: the AI food log and `logMealByText` resolve saved foods through the same module) and of OI-599
  (the library's food-type filter is name and flag based; an own food has no flag, so the name rule is a stated limit of the same class).
ist_handling: not_applicable - no date key is read or written.
cross_account_guard: "the read is .eq(user_id) over the service-role client AND ownFoodCandidatesOf re-checks user_id on every row; a stub that ignores .eq and returns another user's row is a test."
provider_invalidations: "None: server only."
telemetry_op_types: "None added: a failed read is named in a note to the model, and logs nothing."
forbidden_patterns_checked: >
  No key client-side; no migration; no live write; no new table or column; the read is bounded (literal limit 200, 1500 ms deadline, fail-open) and
  starts before the profile read so it overlaps; the model never sees a uuid (id is the empty string) and a name passes `sanitizeIdentifier`;
  the tool description and schema are untouched (the parity golden pins them); the pre-2b `legacyHandler` and `SuggestionItem` are untouched;
  a library-only answer is byte-identical with the switch on or an empty saved list (tests compare the two answers).
proposed_fix: >
  Plan `docs/plans/coach-suggest-own-foods.md` v3 (two review rounds, four fresh seats: round 1 found 6 P1, round 2 none). The default handler
  starts `loadSavedFoodRows` first and awaits it in a `finally`; builds the own picks BEFORE the empty-library return; merges them first (the
  app lists own foods first) into one list sorted by the library comparator made null-safe (`isHit`, unknown density last); drops a library row
  whose name equals an own food's. Filters of an own food mirror the library's: rounded serving calories `<= remainingKcal * 1.1`, `excludeIngredients`,
  the food type by NAME (`ownNameAllowed`), the carbs cap (an unknown carbs value is left out and counted), no cuisine tag (an Indian-only request
  offers none, one note). Notes: a failed read, the cuisine and carbs notes, and `OWN_PICK_NOTE` from the FINAL top five. Switch
  `DISABLE_SUGGESTMEAL_OWN_FOODS` (removal OI-639).
regression_test_planned: >
  Deno: `suggestMeal_own_foods_test.ts` (32, with a golden recorded from the code BEFORE this change, `testdata/suggest_meal_pre_oi623.json`), `saved_foods_test.ts` (+6: the read, the per-row user check incl. a missing user_id, rejected rows, the unknown rule over the
  step 7 fixture), `own_food_serving_test.ts` (3: the serving fixture). Dart: `test/contracts/own_food_serving_parity_test.dart` (20 over both
  fixtures through `customFoodStdFields` and `customFoodValueKnown`), `coach_one_rule_registry_test.dart` (the three new rows). The Dart reading of
  the serving fixture found one wrong hand-written expectation (60 * 100.01 is 6001, not 6000) before the commit.
  MUTATION PROOF (self-attested; the runner lived in the session scratchpad, not committed): 23 mutants, each applied once (match count asserted 1) and
  the file restored after every run; ALL 23 red: user_id re-check dropped (2 red), `.eq` dropped (3), unknown protein counted as a hit (2), unknown
  density ranked as 0 (1), unknown carbs pass the cap (1), `ownNameAllowed` skipped (2), bare `animalRowAllowed` (1), `unknown` key dropped (1),
  `own: true` dropped (2), `Math.floor` (1), the other operation order (1), ceiling `>=` (1), ceiling 1.0 (1), `excludeIngredients` skipped (1), the
  switch inverted (15), the failed-read note dropped (2), own offered under an Indian-only request (1), the own note from the candidates (1), the uuid
  in `id` (2), the early return before the merge (1), no dedupe of a promoted food (1), the cuisine note with no saved food (1), a failed read
  treated as an empty one (2). Three first-run survivors were fixed with sharper tests (the unknown-protein hit rule, the null-last density, the
  ceiling at a value where `kcal * 1.1` is an exact integer: 120 gives 132). One mutant, `(p.protein_g ?? 0) >= minProtein`, is EQUIVALENT in observable
  output (a null density already sorts last and the "no options" note needs a target above 0, where null and 0 are both below it), so it is not a test gap.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no lib/ file changes; the Dart parity test only READS custom_food_rules.dart." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "NOT deployed by this batch: the ai-proxy bundle (which holds suggestMeal) needs the founder's own go; live ai-proxy is v135." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the tool answer is read by the model only (no lib/ reader of top_picks); the fixtures pin the numbers the app shows." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "the read is the service role with .eq(user_id) plus the per-row re-check; no policy changes." }
impact_analysis: >
  Stated limits, all in plan section 6. (1) A PRO user's suggestions can include their own foods; a food with a high protein density takes a top-five slot
  wherever it fits. (2) Only the newest 200 saved foods are read; a name under 3 or over 64 characters, or without calories, is never offered. (3) No
  cuisine tag: an Indian-only request offers none (one note). (4) The food type of an own food is judged from its NAME only: it can miss an animal food
  with no animal word ("Amul Protein Shake" passes for a vegan) and hold back a vegetarian dish with a meat or egg word ("Meatless Burger", "Hara Bhara
  Kabab"); the same class as OI-599, and the note tells the model. (5) A legacy std-only row with a decimal shows 7.4 in the app and 7 from the coach (the
  stated divergence rows of the fixtures). (6) Nothing is live until the founder's go on the ai-proxy deploy; the device check is to ask the coach for a
  meal idea as a PRO user with a saved food and see it offered, marked as theirs; then OI-639 removes the switch.
---

# The Coach's suggestMeal offers the user's own saved foods (OI-623)

## Writer / reader map

See the front matter. Before: three `food_database` queries were the only source of a pick. After: the same list also holds the user's own saved foods, from the
shared step 7 read, with the app's own serving values and the step 7 unknown rule.

## Why this shape

Round 1 of the plan review found six P1s in the first draft, all of them places where a natural port would have been wrong: `animalRowAllowed` alone is false for a
plain name (every own food would have vanished for an eggetarian), `null >= 0` is true in JavaScript (an unknown protein would have counted as a hit, and the test
run is `--no-check`), the early "no foods matched" return would have hidden own foods when the library had none, and the registry grammar needed a Port symbol the
surface itself imports. Round 2 found no P0 or P1; its P2s (the fixture rows the app and the server read differently, the shared `SuggestionItem` type that the
pre-2b handler uses, a promoted food offered twice) were folded in plan v3.

## Review fold (B-pass on `7c2c51d12`, `docs/reviews/oi-623-coach-saved-foods-bpass.md`)

Two fresh seats, no P0. Seat 1 (server code): the library-only answer is byte for byte the one before the change (grid of 4 diets x 4 targets x cuisine x switch, bad=0), step 7's
`loadSavedFoodCandidates` unchanged, no timer or rejection leak; one P2 and six P3. Seat 2 (tests, fixtures, registry, docs): one P1, four P2, three P3. Folded in the fold commit:

- **P1 (seat 2): `docs/sot_registry.yaml` was corrupted** by my own insertion: the new `suggestMeal.ts` reader went in between the `saved_food_item.dart` reader's `file:` line and its own fields (duplicate keys, the
  client reader deleted in effect). No gate saw it. Repaired and compared against the commit. Lesson: a registry edit is verified by READING the block, not by the gates.
- **P2 (seat 1): a hidden filler defeated the name rule** (`sanitizeIdentifier` keeps U+3164, U+115F, U+1160, U+FFA0 and the variation selectors, so "Chi<filler>cken" passed for a veg user). `ownNameAllowed` reads the name without them.
- **P2 (seat 2): 17 survivors** of its own mutants: own-first on a tie, the shown name, the unknown-carbs count, the note's words (the test imported the constant, so a changed text passed), the density value, the
  empty description, a missing serving, an ml own food, `total_candidates_searched`, the unknown order, a missing `user_id` (the fake's `.eq` hid it before the re-check, so the test is now on `ownFoodCandidatesOf`
  itself), a 0.4 kcal serving, the inclusive cap, exclude as `startsWith`, a failed read beside an empty library, a plain lower-case dedupe, and the library-only golden. All now red (19 further mutants, 42 in all, plus the 2
  for the fold itself: filler and key dedupe).
- **P2 (seat 2): "byte-identical" was proven only new against new.** A golden recorded by running the handler from `7c2c51d12^` over 6 cases (ties, hit equality, keto, ml, Indian-only, exclude) is replayed against the new one
  with an empty saved list and with the switch ON.
- **P3:** near-duplicate saved names ("Dal", "dal ") offered once by match key; the notes say "the user's", never "your"; the fixture note names the right test file; the third registry row says "values the app cannot write";
  the CLAUDE.md row says an OFFERED own food drops its library twin; a source pin that `suggestMeal.ts` has no saved-food table read of its own; "Egg Plant Curry" in the name table.
- **Accepted, with the reason (not deferred work):** (1) a saved name reaches the model unfenced: it is the user's own words, capped at 64 characters, sanitised, in a JSON field, and the note says it is data. (2) The carbs cap and
  the calorie ceiling compare the ROUNDED serving value (the number the app shows and the coach says); a 6.4 g food passes a 6 g cap as 6. (3) An own food with a blank protein and no protein target ranks below every library row
  and rarely reaches the top five: it is the "never a hit" rule, stated in the plan. (4) `finally { await ownRead }` can delay a thrown error by up to the 1.5 s deadline; no timer leaks.
- **Process:** my brief to seat 2 told it to restore its mutants with `git checkout --` IN the shared worktree, which wiped my uncommitted fixes to `suggestMeal.ts` (bug class 2.129). They were re-applied from the report.
  Reviewers mutate a `git archive` copy in their own scratch directory, never the worktree.
