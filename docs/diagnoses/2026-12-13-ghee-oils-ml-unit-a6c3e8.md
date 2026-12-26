---
bug_id: a6c3e8
date: 2026-12-13
batch: ghee-oils-ml (founder observation on build +51, 2026-12-13)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [7d3f9a, e6b1f4]
recurrence: "Not a recurrence of a defect. Same data class as OI-517 (the audited liquid set) and OI-590 (the cloud column): the audit in docs/plans/diet-grams-toggle.md section 5 covered drinks, soups and rasam only, so ghee and the liquid oils kept grams. This batch extends the same set."
symptom: |
  Diet chart, Grams view: Coconut Milk (Canned) reads 60 ml but Ghee reads 10 g. Ghee F0402 and F1345 and the liquid cooking oils F0717-F0722, F0945-F0947, F1172-F1175, F1354 carry no weight_unit "ml" in assets/data/food_database.json.
concept: food_weight_unit
sot_registry_entry: food_weight_unit
writers:
  - { file: assets/data/food_database.json, method_or_widget: "weight_unit ml added on 16 rows (rows F0402, F1345, F0717-F0722, F0945-F0947, F1172-F1175, F1354; append only; standard_serving_g untouched)", line: 8 }
  - { file: lib/core/services/seed_service.dart, method_or_widget: "_foodLibraryVersion 10 to 11 so an installed foodBox gains the field", line: 273 }
  - { file: supabase/migrations/210_food_database_weight_unit_fats_oils.sql, method_or_widget: "UPDATE food_database SET weight_unit ml on the 16 ids behind a count guard (applied live 2026-12-13 on the founder go)", line: 20 }
readers:
  - { file: lib/features/nutrition/providers/diet_serving_view_provider.dart, method_or_widget: "isLiquidFood reads the row through customFoodServingUnit", line: 47 }
  - { file: supabase/functions/_shared/serving_unit.ts, method_or_widget: "servingUnitOf (coach suggestMeal reads the cloud column)", line: 14 }
hive_key_prefix: food_
hive_key_formula: "unchanged (asset id, e.g. F0402)."
sync_methods: []
restore_methods: []
cloud_table: food_database
cloud_columns: [weight_unit]
contract_test_path: test/contracts/food_library_v4_upgrade_behavioral_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: shared library rows, display unit only."
forbidden_patterns_checked:
  - { pattern: "standard_serving_g changed", absent: true, scope: "assets/data/food_database.json (test pins four fat rows)" }
proposed_fix: |
  Add weight_unit ml to the 16 rows, bump the seed to v11, write migration 210 for the cloud column (applied only on the founder's explicit go). Butter, lard, margarine, nut butters, creams, sauces, honey stay as they were; the adjacent liquids are listed to the founder as a separate decision. Gram values (ghee 0.91 g/ml, oils 0.92) are flagged, not changed.
regression_test_planned: |
  test/contracts/food_library_v4_upgrade_behavioral_test.dart (a v10 box gains ml on the 16 rows through the real SeedService.seedIfNeeded, version 11), test/contracts/food_weight_unit_asset_test.dart (161 ml rows, oil omission detector, solid fats unflagged, grams unchanged), test/sql/food_database_weight_unit_fats_oils_local.sh (docker rehearsal of the draft: guard abort, 16 rows ml, 161 total, every other row and every gram/kcal value identical, idempotent), test/contracts/food_database_weight_unit_migration_pin_test.dart (migration 210 text, 16 ids, asset ids marked).
mutation_proof: |
  Rule 21: (1) _foodLibraryVersion left at 10 (grep count 1 confirmed): 9 tests red including the new v10 test. (2) weight_unit removed from F0402 in the asset: 4 tests red. Both restored (grep and git diff checked). SQL draft: guard changed to 15 reddens the docker rehearsal (6 lines), an extra `standard_serving_g = 15` in the UPDATE reddens "grams or calories changed".
impact_analysis: |
  Label only: calories, macros, plan items and the golden catalog read standard_serving_g and _std values, which are unchanged. A free-picked off-step amount of these rows now writes "N ml" in both views, as it already does for the 145 liquids. Until migration 210 is applied the coach states grams for these 16 rows while the app states ml (OI-685).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "seed_service.dart v11; targeted nutrition and contract tests green (125 and 40)." }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "v10 box gains weight_unit through the real seed (behavioural test)." }
  - { tier: 3, name: "Postgres schema", status: verified, evidence: "food_database.weight_unit exists since migration 202; no schema change." }
  - { tier: 4, name: "Postgres data", status: verified, evidence: "read-only SELECT 2026-12-13: all 16 ids exist, all weight_unit NULL." }
  - { tier: 5, name: "Migrations applied", status: verified, evidence: "210 APPLIED live 2026-12-13 on the founder's explicit go (HTTP 201); post-apply read: 161 rows weight_unit ml, 16 of them the migration ids; backups/applied_migrations.json carries the 210 entry; the draft was copied byte for byte (cmp) and deleted." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No function changed; suggestMeal reads the column through servingUnitOf." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "Rule 25: servingUnitOf and customFoodServingUnit are the same rule (weight_unit == ml); the suggestMeal row in coach-one-rule.md is pinned by serving_unit_fixture.json." }
---

# Ghee and cooking oils read ml in the Grams view

Founder decision 2026-12-13, observed on build +51. See docs/plans/ghee-oils-ml.md for the 16 rows, the rows left in grams and the review rounds.
