---
bug_id: a97e24
date: 2026-12-31
batch: web-check-fixes
status: fixed
blast_radius: account
symptom: |
  After APPLY a coach card said only "Logged" (or "Workout shortened") and not what the action had to say, in a real browser each time the chat list had rebuilt the card.
concept: not_applicable
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/ai_coach/providers/pending_tool_intents_provider.dart, method_or_widget: "PendingToolIntentsNotifier.confirm (executedLine)", line: 108 }
readers:
  - { file: lib/features/ai_coach/widgets/tool_confirm_card.dart, method_or_widget: "_buildExecutedState", line: 215 }
hive_key_prefix: not_applicable
hive_key_formula: "provider state only"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/coach_everyday_names_behavioral_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a second copy of the rule", absent: true }
proposed_fix: |
  The line is set on the action in the same state write as "executed"; the card kept it in its own State, which the chat list drops.
regression_test_planned: |
  test/contracts/coach_everyday_names_behavioral_test.dart
mutation_proof: |
  The line not set on the action: 1 test red.
impact_analysis: |
  Every action card. As before, a restart of the app shows the plain line.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "targeted tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "read back from a real box in the tests" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# a97e24

Found in the browser check of this batch.
