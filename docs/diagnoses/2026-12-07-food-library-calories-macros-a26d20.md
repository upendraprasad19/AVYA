---
bug_id: a26d20
date: 2026-12-07
batch: oi-626-food-calories
tier: l_fix
status: fixed
blast_radius: account
symptom: >
  OI-626. Four shared-library food rows carry one wrong column each, so the row contradicts its own macros: F1211 Parle G biscuit has 3.4 kcal per 100 g
  (its macros imply 454), F1346 Haldiram khatta mitha has 0.1 g carbs (57.4), F1388 Cadbury CHOCOBAKES has 0.1 g fat (21.9), F1219 Balaji wheels has 75 g
  protein (7.5; the row's macros sum to 159 g per 100 g). The coach `suggestMeal` ranks by `protein_std * 100 / calories_std`, which put F1211 first in every
  vegetarian answer at every calorie budget; the app logs about 3 kcal for 100 g of biscuits. Writer: the import `openfoodfacts_india_v2`, then
  `assets/data/food_database.json`, `lib/core/services/seed_service.dart` `_seedFoods` (putAll into the Hive foodBox) and the cloud `food_database` rows
  (migration 041 and chunks). Readers: the app (Hive copy, diet plan search and free picks), `supabase/functions/_shared/tools/nutrition/suggestMeal.ts`.
concept: >
  Writer/reader drift in the wide sense (bug class 2.1 family): the import wrote a unit slip into a column (kJ beside kcal, a fraction beside grams) and no gate
  compared a row with itself. The new protection is the self-consistency scan: calories inside 0.5 to 1.6 times the Atwater estimate of the row's own macros
  and protein + carbs + fat at most 105 g per 100 g. The macro-sum rule exists because F1219's calories (484) sat inside the band only because its protein was
  ten times too large (found by the plan review, round 1).
sot_registry_entry: food_library_nutrient_values
writers:
  - { file: assets/data/food_database.json, method: "the four corrected rows (8 values)", line: 1 }
  - { file: lib/core/services/seed_service.dart, method: "_foodLibraryVersion 9 -> 10; _seedFoods putAll keyed by id overwrites the installed rows", line: 261 }
  - { file: supabase/migrations/205_food_database_calories_macros_repair.sql, method: "the cloud half: four guarded UPDATEs in one DO block (applied 2026-12-07 on the founder's go, cloud version 20261207065606)", line: 1 }
readers:
  - { file: lib/shared/repositories/food_repository.dart, method_or_widget: "the app reads the Hive copy of the asset rows", line: 1 }
  - { file: supabase/functions/_shared/tools/nutrition/suggestMeal.ts, method_or_widget: "ranks the cloud rows by protein_std * 100 / calories_std", line: 1 }
hive_key_prefix: ""
hive_key_formula: "foodBox keyed by the asset id (F1211 and so on); unchanged."
sync_methods: []
restore_methods: []
cloud_table: food_database
cloud_columns: "calories_per_100g, calories_std, carbs_per_100g, carbs_std, fat_per_100g, fat_std, protein_per_100g, protein_std (values only; no column added)"
contract_test_path: test/contracts/food_library_calories_macros_test.dart
related_bugs: [e6b1f4]
recurrence: >
  Not a recurrence of a fixed bug. Same family as the OI-517 / OI-590 library edits (a data row corrected through asset + seed bump + cloud UPDATE, migration 202
  is the precedent for the guarded cloud UPDATE). The class "a library row that contradicts itself" had no gate before this batch.
ist_handling: not_applicable - no date key is read or written.
cross_account_guard: not_applicable - the asset and food_database are global, read-only for users (one public-read policy).
provider_invalidations: not_applicable - the seed rewrites the global foodBox at boot; no user-scoped provider holds these values.
telemetry_op_types: none
forbidden_patterns_checked: >
  No row removed (a removal would need a prune step the food box does not have: `putAll` never deletes); `plan_generator.dart` untouched; no new key, column,
  box or Edge Function; the migration never sets `updated_at` (the live table has none); no live action taken in this batch (the cloud UPDATE needs the founder's
  own go).
proposed_fix: >
  Plan `docs/plans/food-library-calories-macros-repair.md` v3 (two review rounds, four fresh seats). Each of the four rows is CORRECTED in the asset (only the named
  columns), `_foodLibraryVersion` 9 -> 10, a contract test with a pure scanner, the cloud UPDATE drafted as `test/sql/food_database_calories_macros_repair_draft.sql` (applied as migration 205 on 2026-12-07, the draft then copied byte for byte to `supabase/migrations/205_food_database_calories_macros_repair.sql` and deleted)
  and rehearsed in docker. Two PRs: A (this one: asset, seed, tests, draft, rehearsal, docs; OI-626 stays OPEN, blocked on the founder's go for the live UPDATE),
  then B after the apply (numbered migration via `mint_migration.sh`, ledger entry, `closes-oi: OI-626`, its own plan-review record and B-pass).
regression_test_planned: >
  `test/contracts/food_library_calories_macros_test.dart` (scanner boundary fixtures that do not use its constants, the four pre-fix rows flagged by rule, the asset
  clean with an empty allowlist, the four corrected rows, the draft SQL parsed: four statements, SET equals the asset, WHERE equals the fixture, uuid v5, lock_timeout
  first, count guard); `test/contracts/food_library_v4_upgrade_behavioral_test.dart` (repointed to v10 and a new case: a v9 box holding the four OLD rows ends at v10 with
  the corrected rows and an untouched control row); `test/sql/food_database_calories_macros_repair_local.sh` (docker, live column set). MUTATION PROOF (self-attested,
  scratch copy of the tree, never the shared worktree): see Evidence.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "seed_service.dart version bump; asset corrected; flutter analyze --no-fatal-infos clean (gate loop)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the v9-box-with-old-rows case reads the real foodBox after seedIfNeeded: four corrected rows, control row F0001 untouched, version 10." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "live food_database read by SELECT 2026-12-07: 20 columns, numeric value columns, no updated_at, no non-internal trigger, one policy, two FKs (an UPDATE that leaves id alone fires neither)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 1431 rows; the four rows hold the old values; band scan finds exactly 3 and macro-sum scan exactly 1; 0 nutrition_log_items and an empty food_corrections reference them." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function changed; suggestMeal reads the cloud rows, so the coach is corrected only after the live UPDATE." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "docker rehearsal: anon reads the corrected row; an authenticated UPDATE touches 0 rows." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the app reads the corrected rows from the next APK (seed bump); the coach after the live UPDATE; stated to the founder." }
impact_analysis: >
  Until the live UPDATE (founder's go) the coach keeps ranking the wrong F1211 first for vegetarian suggestions; the app is corrected by the next APK. No user data is touched:
  0 live rows carry these foods and logged meals keep the values they were logged with. Stated limits: F1219 fibre (manufacturer 4.9 g, asset 0), the 8-row serving-text class and the
  76-row "1 serving" class are OI-641; near-band rows are OI-642; the exact-name rows F0272 and F0435 were read and judged benign.
---

# Library food rows whose own numbers contradict each other (OI-626)

> **Status 2026-12-07:** fixed and live. PR A (asset, seed v10, scanner) merged as PR 467; migration 205 applied on the founder's go; PR B moved the reviewed draft to `supabase/migrations/205_food_database_calories_macros_repair.sql`. Wording below about a draft and a pending go is the diagnosis as written before the apply.

## Writer / reader map

See the front matter. Before: nothing compared a row with itself. After: the contract scan runs over the whole asset on every test run.

## Evidence for each corrected value

F1211: OFF record 8901719134852 holds energy 454 kJ beside kcal 3.4 (a unit slip); the same macros on record 8901719123870 say 454 kcal; Atwater of the row 453.8.
F1346: the same OFF record 8904004401073 holds carbs 0.05738 (57.38 g in the wrong unit); retailers list 53 to 58 g; Atwater with 57.4 is 530.5 against 530 kcal.
F1388: OFF 7622202218620 and 7622202216916 (466 kcal, protein 3.8, carbs 64.2, fat 21.9); Atwater 469.9. F1219: OFF 8906010501242 and the manufacturer's page: protein 7.5, carbs
62.6, fat 21.5, 484 kcal; the macros sum 159.1 g with 75 and 91.6 g with 7.5.

## What the review changed

Round 1 found the fourth row (F1219, a sibling the calorie band cannot see), the omitted upgrade test pin, and that the migration cannot be committed before its apply. Round 2 found
that the scanner could not catch its own mutants on the four real rows (a loosened band survives them), so the test uses boundary fixtures and a rule label, and that the second PR
(numbered migration + ledger) is `platform` tier and carries its own record and B-pass.

## Evidence

- Targeted tests green: `food_library_calories_macros_test.dart` and `food_library_v4_upgrade_behavioral_test.dart` (24 tests); docker rehearsal green (30 PASS, 0 FAIL after the B-pass added four `_std` drift cases) on the live column set, image `public.ecr.aws/supabase/postgres:17.6.1.084`.
- Mutation proof (self-attested; a `git archive` copy of the tree, each mutant applied once with its match count asserted to be 1 and the file restored). Dart, run on the two test files: asset F1346 carbs back to 0.1 (5 red), asset F1219 protein back to 75 (5 red), band high 1.6 to 1.7 (2 red), band low 0.5 to 0.4 (2), estimate floor 30 to 100 (2), sum limit 105 to 150 (2), fibre added to the sum (2), one SET value changed in the draft SQL only (1), one WHERE old value changed (1), `_foodLibraryVersion` back to 9 (9), the scanner never flagging `band_low` (3): all 11 red. The first run of the asset mutant matched six places, so it was re-anchored on a string that occurs once; a mutant of F1388's fat was not run (its anchor occurs on another row too) and the F1346 and F1219 asset mutants cover the same test. Docker, six mutants of the draft run through the rehearsal script: guard removed (7 FAIL), a wrong value 445 for 454 (1), an extra column set (1), one UPDATE dropped (6), `lock_timeout` moved after the DO block (4), the old-value guard dropped from one WHERE (1): all red. The rehearsal fixture's row text is scale-normalised (`fd_norm`) because a restored `75` and an original `75.0` are the same numeric but print differently in jsonb; that was a fixture artefact found on the first run, not a draft defect.
- B-pass fold (`docs/reviews/oi-626-food-calories-bpass.md`): the scanner gained the `std_mismatch` rule (tolerance 1.0 + 2%; the asset's worst gap is 0.4), exact-edge and null fixtures, and the SQL pin now checks each guard per statement, the allowed statement kinds and `/* */` comments, with SET values compared to literal corrected constants. 11 further mutants of these pins, each applied once on a `git archive` copy, all red: F1000 `calories_std` set to 1, one guard's RAISE replaced by NULL, `IF n < 0`, an appended DELETE, `lock_timeout` '0', the F1388 UPDATE block-commented, `>` for `>=` on the floor and on the sum, the null fallback 1000, `kStdAbs` 5.0, `kStdRel` 0.2. A draft with the four `_std` guards removed now fails the rehearsal (6 FAIL).

- Live apply (2026-12-07, founder's go): project `dedsavbjuwgarrhphgnl` confirmed, the four rows read as old values first, `apply_migration` of the reviewed file verbatim returned success (cloud version 20261207065606), read back: the four rows hold 454/454, 57.4/11.5, 21.9/21.9, 7.5/7.5; the live band and macro-sum scan flags 0 of 1431 rows. The coach reads the corrected rows from now on (`suggestMeal` selects `calories_std` and `protein_std` per request, no cache).
