---
bug_id: b81c2a
date: 2026-12-30
batch: web-check-screens
status: fixed
blast_radius: account
symptom: |
  The daily burn card said the planned burn came from height, weight, age and activity; with body fat on file BMR is Katch-McArdle and uses neither height nor age.
concept: daily_burn
sot_registry_entry: daily_burn
writers:
  - { file: lib/core/utils/target_inputs.dart, method_or_widget: "plannedBurnOf", line: 249 }
readers:
  - { file: lib/core/copy/captains_log_copy.dart, method_or_widget: "burnPlanned", line: 206 }
hive_key_prefix: none
hive_key_formula: "none (display only)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/web_check_screens_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "display of the signed-in user's own rows"
forbidden_patterns_checked:
  - { pattern: "a second copy of the rule", absent: true }
proposed_fix: |
  List no inputs; name the calorie target beside the estimate, with a reason only where it is true.
regression_test_planned: |
  test/contracts/web_check_screens_test.dart (the burn group) and test/features/profile/captains_log_test.dart (the words).
mutation_proof: |
  The old sentences no longer match either test.
impact_analysis: |
  The coming daily burn card only; coach and Progress Review never read soFar.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "nothing stored changes" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# b81c2a - The burn line named inputs it did not use

The founder read the line with 17 % body fat on file.
