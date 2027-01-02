---
bug_id: 9a52d7
date: 2026-12-30
batch: web-check-screens
status: fixed
blast_radius: account
symptom: |
  AMEND LOG and DISMISS could not be read: Home showed through them.
concept: workout_receipt_rendering
sot_registry_entry: workout_receipt_rendering
writers:
  - { file: lib/features/train/widgets/workout_receipt_sheet.dart, method_or_widget: "show", line: 20 }
readers:
  - { file: lib/features/train/widgets/workout_receipt_sheet.dart, method_or_widget: "build", line: 38 }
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
  A solid panel behind the three actions; DISMISS full width and 48 px.
regression_test_planned: |
  test/contracts/web_check_screens_test.dart (solid panel).
mutation_proof: |
  Without the panel the finder is empty.
impact_analysis: |
  The sheet opened from Home, the day sheet and the finish screen.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "nothing stored changes" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# 9a52d7 - The workout card's actions had no background

The modal's background is transparent and only the card was painted.
