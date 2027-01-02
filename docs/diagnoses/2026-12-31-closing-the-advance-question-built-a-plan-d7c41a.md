---
bug_id: d7c41a
date: 2026-12-31
batch: sheet-close
status: fixed
blast_radius: account
symptom: |
  Closing "How do you want to run this one?" without a tap built the next phase with fresh exercises.
concept: advance_choice_dismiss
sot_registry_entry: none
writers:
  - { file: lib/features/train/screens/graduation_screen.dart, method_or_widget: "_onPro", line: 383 }
readers:
  - { file: lib/features/train/widgets/advance_choice_sheet.dart, method_or_widget: "showAdvanceChoiceSheet", line: 31 }
hive_key_prefix: none
hive_key_formula: "none (a choice held in memory)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/advance_choice_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "?? AdvanceChoice.advance", absent: true }
proposed_fix: |
  A null choice returns before anything is generated.
regression_test_planned: |
  test/contracts/advance_choice_test.dart
mutation_proof: |
  The old fallback restored: 1 test red.
impact_analysis: |
  Only the low-completion question. The button can be tapped again.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "advance_choice_test and analyze" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no request changed" }
recurrence: "Not a recurrence; it was the written design until the founder changed it."
related_bugs: []
---

# d7c41a

Found by the sheet audit of 2026-12-31; the founder decided that closing does nothing.
