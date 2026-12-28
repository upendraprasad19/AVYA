---
bug_id: a7d31e
date: 2026-12-28
batch: my-foods
status: fixed
blast_radius: account
symptom: >-
  A tester accepted USE MY FOODS and saw hardly any change in the diet plan. The
  plan did hold more of their foods (23 to 52 percent), but nothing on the screen
  says which they are, and the mixed vegetables they log on two days of three
  counted as no food of the plan.
concept: usual_foods_in_diet_plan
sot_registry_entry: usual_foods_in_diet_plan
writers:
  - { file: lib/features/profile/widgets/proposal_cards.dart, method: "_openNewPlan (records the accept, opens a new plan)", line: 189 }
  - { file: lib/features/nutrition/services/usual_foods_for_plan.dart, method: "usualFoodsFor (the favourites of the log as catalog foods)", line: 62 }
readers:
  - { file: lib/features/nutrition/screens/diet_plan_screen.dart, method_or_widget: "_buildMealCard (drew every food alike)", line: 713 }
  - { file: lib/features/nutrition/widgets/usual_foods_line.dart, method_or_widget: "UsualFoodsLine (spoke of new plans only)", line: 22 }
  - { file: lib/features/nutrition/services/usual_foods.dart, method_or_widget: "usualCatalogFoods (mixed vegetables: other last word than mixed sabzi, so no match)", line: 37 }
hive_key_prefix: "none new"
hive_key_formula: "none"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/usual_foods_in_diet_plan_writer_to_reader_test.dart
ist_handling: []
provider_invalidations:
  - usualPlanFoodsProvider follows the decisions, the restore tick and the plan's request
telemetry_op_types:
  success: []
  failure: [usual_foods_for_plan]
cross_account_guard: true
forbidden_patterns_checked:
  - { pattern: "\\?\\? DateTime\\.now\\(\\)", absent: true }
  - { pattern: "Hive\\.box\\(", absent: true }
proposed_fix: >-
  A star at each food of the shown plan that the user often eats, and a line that
  counts them; mixed vegetables match in any spelling; the shake counts for who
  logs whey. The generator's code is unchanged.
regression_test_planned:
  - test/contracts/usual_foods_in_diet_plan_writer_to_reader_test.dart
  - test/nutrition/usual_foods_test.dart
related_bugs:
  - 3cfcc6  # the food families, added for the history screen
recurrence: |
  Not a recurrence. The miss of "mixed veg" was named in the code review of the
  card (docs/reviews/84201721f-review.md, P3-3) and left as it was.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "diet_plan_food_row.dart, usual_plan_foods_provider.dart (new), usual_foods_for_plan.dart, usual_foods_line.dart, usual_foods.dart _isMixedVegetables, proposal_copy.dart" }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "reads the food log and the decision log, writes nothing new; the tests run on real boxes" }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none" }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read only: the accept of 2026-12-28 13:07 IST is stored; 28 days of food names of that account" }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none" }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none" }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none" }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none" }
  - { tier: 9, name: storage_buckets, status: not_applicable, evidence: "none" }
  - { tier: 10, name: secrets_api_keys, status: not_applicable, evidence: "none" }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none" }
  - { tier: 12, name: client_server_contract, status: not_applicable, evidence: "nothing new is sent" }
impact_analysis: >-
  PRO users who accepted the card see stars and a count, and who logs mixed
  vegetables gets them into new plans. Nobody else sees a change.
---

# The Diet Plan does not show which foods are the user's own

Measurements, what changes and what was tried and left: `docs/plans/my-foods.md`.

## Mutation proof (CLAUDE.md 4.4 rule 21)
28 breaks in a copy of the tree, each applied and run: all red. The match of mixed vegetables (8), the shake (4), what the provider follows (3), the line (6), the row (4), the screen (2), the shake alone (1). A first run left two green: the shake of a vegan has a case now, and "no swap button at the shake". The second one showed an older test gone blind through this change: `diet_plan_supplements_screen_test.dart` looked for the button in the nearest `Row` of the name, which is now the row of the name and its star. It looks in the whole `DietPlanFoodRow` again; with the button always drawn, two of its tests are red. In the second version one break stayed green: a condition of the line that decided nothing. It is gone.
