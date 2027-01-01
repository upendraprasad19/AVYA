---
bug_id: e1b74d
date: 2026-12-30
batch: web-check-screens
status: fixed
blast_radius: account
symptom: |
  The plan screen showed three phases over '12-week protocol' with no FREE or PRO mark, and nothing after week 12.
concept: onboarding_plan_phases
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/onboarding/screens/plan_screen.dart, method_or_widget: "_phaseBlocks", line: 208 }
readers:
  - { file: lib/shared/widgets/wardroom/ward_phase_block.dart, method_or_widget: "build", line: 40 }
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
  Mark each row, add the row for week 13 on, say what is free; phases have no end. The title has its own line.
regression_test_planned: |
  test/contracts/web_check_screens_test.dart (the plan screen) and test/wardroom/ward_phase_block_test.dart.
mutation_proof: |
  Removing the tags turns the plan screen test red.
impact_analysis: |
  Onboarding only; no gate or price changes.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "nothing stored changes" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# e1b74d - The plan screen did not say what is PRO

Only Phase I is free.
