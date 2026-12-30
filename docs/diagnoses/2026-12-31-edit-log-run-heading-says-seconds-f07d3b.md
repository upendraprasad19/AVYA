---
bug_id: f07d3b
date: 2026-12-31
batch: web-check-fixes
status: fixed
blast_radius: account
symptom: |
  EDIT LOG on a run: the box shows 20 (minutes) under the heading "DURATION (S)".
concept: workout_log_edit_surface
sot_registry_entry: workout_log_edit_surface
writers:
  - { file: lib/features/train/widgets/edit_workout_log_sheet.dart, method_or_widget: "EditLogSetRow.fromSetDetail (prefills minutes)", line: 938 }
readers:
  - { file: lib/features/train/widgets/edit_workout_log_sheet.dart, method_or_widget: "_fieldsForLoggingType", line: 472 }
hive_key_prefix: exlog_
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/delete_logged_exercise_behavioral_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a second copy of the rule", absent: true }
proposed_fix: |
  The heading reads MINUTES, as SECONDS does for a hold.
regression_test_planned: |
  test/contracts/delete_logged_exercise_behavioral_test.dart
mutation_proof: |
  The old heading put back: 1 test red.
impact_analysis: |
  Words only; what is saved was right.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "targeted tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "read back from a real box in the tests" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Left over from OI-389 (e7240a), which made the box minutes and kept the heading."
related_bugs: [e7240a]
---

# f07d3b

Found in the browser check of this batch.
