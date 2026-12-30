---
bug_id: c71d4e
date: 2026-12-31
batch: web-check-fixes
status: fixed
blast_radius: account
symptom: |
  The profile form opened from Home went to Profile on BACK and SAVE, and lay on the Daily tab until that tab was tapped twice.
concept: tab_reset
sot_registry_entry: tab_reset
writers:
  - { file: lib/features/home/widgets/profile_nudge_card.dart, method_or_widget: "ProfileNudgeCard (push)", line: 67 }
  - { file: lib/features/home/widgets/body_fat_prompt_slot.dart, method_or_widget: "BodyFatPromptSlot (push)", line: 34 }
readers:
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method_or_widget: "_leave", line: 1385 }
hive_key_prefix: none
hive_key_formula: "none (navigation only)"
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
  BACK and SAVE pop when something is under the form, else go to /profile.
regression_test_planned: |
  test/profile/edit_profile_save_closed_screen_test.dart
mutation_proof: |
  The `_leave` pop replaced by the old `go`: 2 tests red.
impact_analysis: |
  Every way into the form: Profile opens it with `go`, where pop also lands on Profile.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "targeted tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "read back from a real box in the tests" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# c71d4e

Reproduced in a browser build on 2026-12-30. The dead tap the founder saw on the live site was not reproduced; the card no longer opens a form for the workout length.
