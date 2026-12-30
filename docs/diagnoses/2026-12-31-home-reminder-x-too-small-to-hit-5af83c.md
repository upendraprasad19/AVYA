---
bug_id: 5af83c
date: 2026-12-31
batch: web-check-fixes
status: fixed
blast_radius: account
symptom: |
  The x of Home's profile reminder was 22 px wide; a near miss opened the profile form.
concept: not_applicable
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/home/widgets/profile_nudge_card.dart, method_or_widget: "dismiss", line: 46 }
readers:
  - { file: lib/features/home/widgets/profile_nudge_card.dart, method_or_widget: "build", line: 35 }
hive_key_prefix: profile_nudge_dismissed_at
hive_key_formula: "MigratedKey 'profile_nudge_dismissed_at'"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/home_session_length_behavioral_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged; the card's own write checks the Hive owner"
forbidden_patterns_checked:
  - { pattern: "a second copy of the rule", absent: true }
proposed_fix: |
  A 48 px button; the workout length is asked in the card itself with a clear Not now.
regression_test_planned: |
  test/contracts/home_session_length_behavioral_test.dart
mutation_proof: |
  The old bare icon (22 px) put back: 1 test red. The `constraints` line alone changes nothing: Material pads the button to 48 by itself.
impact_analysis: |
  Home's reminder only.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "targeted tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "read back from a real box in the tests" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# 5af83c

Reproduced with a mouse in a browser build on 2026-12-30.
