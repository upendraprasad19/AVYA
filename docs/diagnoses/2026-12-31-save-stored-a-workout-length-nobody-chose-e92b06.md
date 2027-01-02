---
bug_id: e92b06
date: 2026-12-31
batch: web-check-fixes
status: fixed
blast_radius: account
symptom: |
  SAVE on an untouched profile form stored 60 minutes as the workout length and made Home's reminder vanish.
concept: session_duration_minutes
sot_registry_entry: session_duration_minutes
writers:
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method_or_widget: "_save", line: 2320 }
readers:
  - { file: lib/features/profile/providers/profile_completeness_provider.dart, method_or_widget: "profileCompletenessProvider", line: 36 }
hive_key_prefix: profile
hive_key_formula: "userBox['profile']['session_duration_minutes']"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/profile/edit_profile_save_closed_screen_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged; the card's own write checks the Hive owner"
forbidden_patterns_checked:
  - { pattern: "a second copy of the rule", absent: true }
proposed_fix: |
  The form writes the length only when one was stored or tapped, and shows no chip as chosen until then. Setup asks for it before the first plan; Home asks in its own card.
regression_test_planned: |
  test/profile/edit_profile_save_closed_screen_test.dart
mutation_proof: |
  The condition put back: 1 test red. The setup's write taken out: 2 tests red (test/sync/new_plan_push_test.dart).
impact_analysis: |
  The generator still uses 60 for a missing length (SessionBudget.resolveMinutes), so no plan changes.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "targeted tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "read back from a real box in the tests" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# e92b06

Rows already stored as 60 stay: nothing tells them from a chosen 60.
