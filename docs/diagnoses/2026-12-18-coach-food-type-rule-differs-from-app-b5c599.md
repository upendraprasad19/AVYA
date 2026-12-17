---
bug_id: b5c599
date: 2026-12-18
batch: coach-one-rule-b5c
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach's meal suggestions and the app decided "does this food suit this food type" and "is this food low enough in carbs" with two hand-written rules that nothing held equal. Measured over the 1,444 library rows: a vegan was offered five foods by the app (Vada Pav, Pav Bhaji, Cold Coffee, Honey Chilli Potato, Honey, all tagged vegan) that the coach hid; the word lists for egg and fish dishes each knew names the other did not ("Basa Fillet, Grilled" was fish for the coach only, "Mushroom Bhurji" an egg dish for the app only); and the coach capped a Low carb user's foods at 25 g of carbs each while the app has no per-food cap for Low carb.
concept: OI-599. CLAUDE.md rule 25, the coach and the app use one rule. The app's rule is the food search's (searchPassesFoodType) and the curated generator's Keto cap (kKetoItemCarbCap under planStrategyFor); the coach's suggestMeal now runs both through one port and one fixture.
sot_registry_entry: coach_food_type_filter
writers:
  - { file: lib/features/nutrition/services/diet_plan_food_search.dart, method: "searchPassesFoodType (the whole food-type rule of the search) and searchNameFamily (the ONE egg / fish name rule, pattern constants kSearchEggPattern / kSearchFishPattern / kSearchMeatPattern / kSearchNameRewrites)", line: 144 }
  - { file: lib/features/nutrition/services/diet_plan_generator.dart, method: "passesDiet (tags, the two exact-name lists, the family exceptions)", line: 1347 }
  - { file: lib/features/nutrition/services/curated_diet_plan_generator.dart, method: "kKetoItemCarbCap (6 g, only on a planned Keto day)", line: 147 }
  - { file: assets/data/food_database.json, method: "five rows is_vegan false (F0055, F0056, F0068, F0262, F0723); seed v12", line: 1432 }
readers:
  - { file: supabase/functions/_shared/diet_filter.ts, method_or_widget: "passesFoodType / searchFamilyOf / itemCarbCapFor: the server port, the same pattern strings", line: 120 }
  - { file: supabase/functions/_shared/tools/nutrition/suggestMeal.ts, method_or_widget: "defaultHandler: every library row through passesFoodType, the cap through itemCarbCapFor, LOW_CARB_PLAN_NOTE", line: 419 }
  - { file: lib/features/nutrition/services/diet_plan_food_search.dart, method_or_widget: "searchDietPlanFoods: the Diet chart's Search any food", line: 276 }
hive_key_prefix: none
hive_key_formula: "none (the food box rows are keyed by the asset id; putAll at food_library_version 12 overwrites the five rows)"
sync_methods: [none]
restore_methods: [none]
cloud_table: food_database
cloud_columns: [name, is_veg, is_vegan, carbs_std, category]
contract_test_path: test/contracts/server_diet_filter_parity_test.dart
related_bugs: [c9bc6a, 6f5aaa, 83ac8a, b5b650]
recurrence: >
  Not a recurrence of a shipped defect; it is the last open row of the rule-25 inventory for suggestMeal (OI-538 Landing 4f, filed 2026-12-04). docs/diagnoses/ searched 2026-12-18 for passesDiet, searchFamilyOf, animalRowAllowed, is_vegan and carbs cap: c9bc6a (the server food-type vocabulary, Unit 2b) built the coach's own name rules, 6f5aaa the app's vocabulary, 83ac8a the curated generator and its Keto cap. The class is the one rule 25 names: a second hand-written copy of an app rule on the server. The fix is the class's known-good one: a _shared port, one fixture both sides' tests read.
ist_handling: not_applicable (no date logic).
cross_account_guard: unchanged (the library is shared data; the profile read and the saved-food read keep their user filters).
provider_invalidations: none (the search is a pure function; the seed bump re-seeds the food box at the next launch).
telemetry_op_types: none.
forbidden_patterns_checked: >
  Patching one word list toward the other was tried in plan v2 and dropped: two review rounds each found names that fell through from the opposite side ("Egg Hotdog" would have reached an eggetarian, "Tuna Egg Salad" would have left a pescatarian). The rule is written ONCE (the union) and the fixture holds the pattern strings themselves, so a word cannot be changed on one side only. plan_generator.dart is not touched (rule 14); passesDiet's body is unchanged (two @visibleForTesting getters expose its name lists to the fixture writer). An unapplied migration file is not committed under supabase/migrations (the migrations CLAUDE.md forbids it): the data change is a draft under test/sql. The tool description, the isVeg text and the food-type note are untouched (parity goldens pin them). A golden of 76 requests was recorded BEFORE the first code edit.
proposed_fix: >
  App: diet_plan_food_search.dart gains searchPassesFoodType (the search's whole predicate, moved verbatim) and searchNameFamily (lower-case, three global rewrites: Bombay duck is a fish, another bird's egg is an egg, the meat of a sea animal is that animal; then a meat word = no family, a fish word = fish, also beside an egg word, an egg word = egg). Server: _shared/diet_filter.ts ports both and itemCarbCapFor (6 g only when the planned strategy is Keto: Keto and not vegan). suggestMeal selects is_veg and is_vegan and runs every library row of every food type through passesFoodType; Low carb and a vegan on Keto get no per-food cap, protein powders are offered again and one note (LOW_CARB_PLAN_NOTE) replaces the old filter line. Kept as the coach's own: a capsule is never suggested to an eggetarian or a pescatarian; the name lists for the user's saved foods (no tags); the vegan name check, until the cloud's five tags are corrected (OI-699). The asset's five tags are corrected and the seed bumps to v12. The cloud's five tags are a guarded draft (test/sql/coach_vegan_tags_draft.sql), not applied. Kill switch DISABLE_SUGGESTMEAL_APP_DIET_FILTER (exactly "true"): the old filter and caps, answers byte-identical to the golden.
regression_test_planned: >
  test/contracts/server_diet_filter_parity_test.dart (writes and compares the fixture; 81 literal hand-row verdicts; the asset counts 638 / 1248 / 1283 / 1340; the cap table), supabase/functions/_shared/diet_filter_test.ts (every fixture row through the port, the exported strings and lists equal the fixture's, the library rows equal the asset's), supabase/functions/_shared/tools/__tests__/suggestMeal_app_diet_filter_test.ts (the handler: where the port runs, the capsule, the vegan name check, a failed read, Low carb and saved foods, Keto, the tag columns, the golden under the switch), the re-pointed blocks of suggestMeal_test.ts and suggestMeal_own_foods_test.ts, test/contracts/food_library_v4_upgrade_behavioral_test.dart (a v11 box ends at v12 with the five rows not vegan), test/contracts/coach_vegan_tags_draft_pin_test.dart and the docker rehearsal test/sql/coach_vegan_tags_local.sh (10 cases). MEASURED GATE: the fixture's verdict for each of the 1,444 library rows was compared with the verdicts recorded from main before the change: 0 rows differ (then the five tags were corrected: vegan 643 to 638). MUTATION PROOF (self-attested; mut_b5c.py: each mutant applied once with exactly one match, the named test run, the file restored): 76 mutants, every one applied (match count 1), none a compile error. 74 red: 30 of the port against diet_filter_test.ts (the missing-tag rule, each tag, each exact-name list, each rewrite not applied, a non-global rewrite, the order reversed, a word removed from each pattern, basa not whole-word, the tests on the original name, no lower-casing, a global test regex, eggetarian given fish, five cap-table mutants); 22 of the app against the parity test, the search test and the seed test (the mirror of each port mutant, the $1 substitution, the search not calling the rule: 8 search tests red, so behavioural and not only registry-gated, the cap number, vegan keto planned as keto, the seed left at 11, and the fixture comparison neutered: its own liveness test red); 14 of the handler (the port skipped on the veg rows of the two-query path, on the single-query path, on the animal rows; the vegan name check and the capsule rule removed; the capsule rule applied to a non-vegetarian; the switch inverted; the note for every strategy, missing for a vegan on Keto, shown on a failed or free read; the old cap function; the tag columns not selected, which would hide every row in production and is red only through the select-columns test; the tag columns selected under the switch; the port on the switch path); 8 of the draft (an id changed, the guard dropped, the count check loosened, a second column set, the rollback naming another id: pin test and docker rehearsal). 2 NOT red, both read and explained: "the Low carb note under the switch too" is an equivalent mutant (under the switch a Low carb or vegan-Keto caller always has the 25 g cap, so the note's branch cannot be reached); "the note pushed from a microtask" was a badly built mutant (the microtask runs before any other note is pushed, so the order is unchanged); the note's place is pinned by the assertion that it is the first note. Not mutated on both sides at once: "meat" removed from both patterns and the fixture regenerated would still be red through the literal hand rows of the Dart test (Egg and Meat Pie), which do not read the fixture.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "searchPassesFoodType / searchNameFamily in diet_plan_food_search.dart; flutter analyze of the whole project and test/nutrition, test/features/nutrition, test/contracts green." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "food_library_version 11 to 12; food_library_v4_upgrade_behavioral_test.dart: a v11 box holding the five rows tagged vegan ends at v12 with them not vegan, through the real SeedService." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "no schema change; food_database already has is_veg and is_vegan (the query filters on them today)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only SELECTs on the live project 2026-12-18: food_database holds 1,431 rows, none with a missing is_veg or is_vegan tag, 196 with is_veg false (the asset's count, the same names), and the five rows exist under the derived ids with is_vegan true. They stay so until the founder's go for the live data change (OI-699, blocked_on_user); the draft is rehearsed locally (10 cases) and pinned. Until then suggestMeal's vegan name check hides the five, as before this change, so the old cloud tags change no answer." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration applied and no migration file committed; the draft lives under test/sql and takes its number at apply time." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy is the one bundle that holds suggestMeal.ts; deployed from the merge commit after the merge, the live version read first as the rollback source." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron-dispatched function reaches the changed code." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes; food_database is read with the same client as before." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: verified, evidence: "one new optional secret, absent in production (absent = the new behaviour): DISABLE_SUGGESTMEAL_APP_DIET_FILTER; a test pins the exact string true." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service; the Gemini request is unchanged (the tool's schema and description are untouched)." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the fixture is written from the app's code and read by the port's test: 1,444 library rows and 107 hand rows give the same verdict on both sides for all four food types, and the 15 cells of the strategy x food type cap table agree." }
impact_analysis: >
  COACH: a vegetarian, vegan, eggetarian or pescatarian is offered a library food exactly when the app's food search would show it (plus the coach's own capsule and vegan-name rules, which only hide). Gains: bhurji egg dishes and names that hold a fish word as part of a word ("Fishcake") for a pescatarian. Losses: an egg dish named with a meat word the old list did not know ("Egg Shawarma Wrap", "Egg Hamburger") is no longer offered to an eggetarian or pescatarian, and "Egg Fishcake" no longer to an eggetarian. A Low carb user, and a vegan on Keto, can now be offered a higher-carb food or a protein powder; the note tells the model to prefer the lower-carb picks and say the carbs. A Low carb user's saved food with unknown carbs is offered (there is no cap to check). APP (Search any food): an egg-and-fish name is now shown to a pescatarian (not an eggetarian); a name with one of the added fish words (basa, eel, clam, unagi, octopus, calamari, karimeen, katla, bhetki, ilish, chingri, kolambi, rawas, bombil, seafood, sushi, sashimi, bangda, bass) is shown to a pescatarian; a name with an egg or fish word AND an added meat word is no longer shown to either. No library row changes: these reach only an approved community row. A vegan no longer sees the five corrected foods in generated plans' fallbacks or the search. STATED LIMITS: a word list is a list (an unknown meat name beside an egg word still reads as an egg dish; one line on each side adds a word); known substring false positives of the app's old fish list stay ("Selfish Bar"); the two-query path reads the 250 most protein-rich is_veg false rows and filters after the limit, as before (196 such rows exist); the catalog family the app also uses is not ported (no library row needs it; the fixture reddens when one does); the model's isVeg narrowing and "a failed profile read shows vegan options" are the coach's own.
---

# The coach's meal suggestions judged a food's type and carbs by their own rule

See the front matter. Plan: `docs/plans/coach-one-rule-batch5.md` (PR 3, converged at plan review 5).

## What was measured

| food type | app passed | coach passed | rows that differed |
|---|---|---|---|
| vegan | 643 | 638 | 5 (Vada Pav, Pav Bhaji, Cold Coffee, Honey Chilli Potato, Honey: tagged vegan, hidden by the coach's word list) |
| veg | 1248 | 1248 | 0 |
| eggetarian | 1283 | 1283 | 0 |
| pescatarian | 1340 | 1339 | 1 (Fish Oil Capsule: the search lists it, a suggestion never offers a capsule) |

After the change the app's vegan count is 638 (the five tags corrected) and the port gives the app's verdict on every row.

## Founder choices (2026-12-17, built as recommended, changeable)

- 1a: the five foods are corrected in the food data, not excused in the coach's rule.
- 1b: Low carb follows the app (no per-food cap), not the coach's old 25 g.

The live correction of the cloud's five tags waits for the founder's go: OI-699.
