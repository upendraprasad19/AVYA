---
bug_id: 5be0c3
date: 2026-12-30
batch: web-check-screens
status: fixed
blast_radius: account
symptom: |
  Set chips of a set with no weight carried a leading times sign.
concept: set_chips
sot_registry_entry: workout_receipt_rendering
writers:
  - { file: lib/shared/widgets/wardroom/ward_set_chips.dart, method_or_widget: "label", line: 87 }
readers:
  - { file: lib/features/train/widgets/workout_receipt_card.dart, method_or_widget: "build", line: 847 }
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
  A set without weight reads '15 reps' in all three logging types.
regression_test_planned: |
  test/contracts/web_check_screens_test.dart and test/widgets/ward_set_chips_test.dart.
mutation_proof: |
  The old string fails both.
impact_analysis: |
  Receipt card and its shared image, the chat card and the preview sheet.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "nothing stored changes" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# 5be0c3 - A set without weight read '× 15 reps'

The formatter printed the multiplier with nothing to multiply.
