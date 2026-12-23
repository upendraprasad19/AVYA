---
bug_id: 9e27c4
date: 2026-12-23
batch: as4b3-protein-meal (code review, finding 6)
status: fixed
blast_radius: account
related_bugs: [c2f7d1, 9c4e7a, c8e4f1]
recurrence: "Yes, the class of c2f7d1 (the PR list stale after a restore): a restore writes the box and tells providers only through its tick, and a provider that does not watch the tick keeps what it read before. Known-good fix applied: watch restoreCompletedTickProvider."
symptom: |
  Found by the code review of AS4b-3 (reading), then reproduced in a test; never reported from a phone. On a phone where the restore ends after the Nutrition tab was built, the hints "FROM YOUR DIET PLAN" of the saved plan stay away until the food type changes or the app starts again. New with AS4b-3 (switched off): the suggestion for the meal short of protein stays although the restored plan already has enough there.
concept: diet_plan_saved_loaded
sot_registry_entry: diet_plan_saved_loaded
writers:
  - { file: lib/core/services/sync/sync_restore_completeness.dart, method_or_widget: "_restoreSavedDietPlan writes userBox['saved_diet_plan'] through MigratedKey and invalidates nothing", line: 604 }
readers:
  - { file: lib/features/nutrition/providers/diet_plan_provider.dart, method_or_widget: "DietPlanNotifier.build (dietPlanProvider)", line: 126 }
hive_key_prefix: saved_diet_plan
hive_key_formula: "unchanged"
sync_methods: [syncSavedDietPlan]
restore_methods: [_restoreSavedDietPlan]
cloud_table: saved_diet_plans
cloud_columns: [plan_json]
contract_test_path: test/contracts/protein_meal_in_diet_plan_writer_to_reader_test.dart
ist_handling: []
provider_invalidations: [dietPlanProvider]
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: the token is asked first, '<anon>' reads no box."
forbidden_patterns_checked:
  - { pattern: "a second read of saved_diet_plan beside UserRepository.getSavedDietPlan", absent: true, scope: "lib/features" }
proposed_fix: |
  dietPlanProvider watches restoreCompletedTickProvider after its token guard, as the other providers that a restore feeds do. One line; the tick moves a few times a session at most, and the build is one box read.
regression_test_planned: |
  "a plan that a restore brings takes it away": the box is written as the restore writes it, only the tick moves, and both the hints' provider and the suggestion follow.
mutation_proof: |
  The watch removed: that test red (1 of 16 in its file). Applied by an exact-match replace that hit once.
impact_analysis: |
  Two readers of the provider: the Nutrition tab's meal card and the suggestion of AS4b-3. No stored value, sync or server path changes. The Diet Plan screen loads its plan itself and is not touched.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "diet_plan_provider.dart, one watch." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The key is written by the restore and read by UserRepository.getSavedDietPlan; unchanged." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No change." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "No change." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# The saved diet plan's hints did not follow a restore

`dietPlanProvider` read the saved plan once and followed the account, the food type, the strategy and the supplements, but not the restore, which writes the plan straight into the box. It now watches the restore tick.
