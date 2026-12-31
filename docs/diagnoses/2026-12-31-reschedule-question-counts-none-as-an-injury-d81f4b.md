---
bug_id: d81f4b
date: 2026-12-31
batch: training-check-fixes
status: fixed
blast_radius: feature
symptom: |
  Founder, web, 2026-12-31: after picking Knee, the question before the rebuild said "Injuries: 1 → 1 listed".
concept: coach_extraction_locked_fields
sot_registry_entry: coach_extraction_locked_fields
writers:
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method_or_widget: "_save", line: 2435 }
readers:
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method_or_widget: "listChangeLine", line: 2680 }
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method_or_widget: "computePlanChanged", line: 2718 }
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method_or_widget: "computeCoachExtractionFieldsToLock", line: 2699 }
hive_key_prefix: profile
hive_key_formula: "profile"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/profile/edit_profile_plan_changed_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a length of a picked list in a sentence", absent: true }
proposed_fix: |
  Names instead of counts, one comparison by set for the lines, the question and the coach lock, and a dialog that scrolls.
regression_test_planned: |
  edit_profile_plan_changed_test.dart, edit_profile_coach_extraction_lock_test.dart, edit_profile_target_impact_test.dart (the real screen, also at 320 x 568 with text scale 2.0).
mutation_proof: |
  Each guard is broken once on GitHub (remote_mutants); the verdicts stand in docs/plans/training-check-fixes.md section 7.
impact_analysis: |
  An order alone no longer asks to rebuild the plan and no longer locks the injuries against the coach. The stored profile is unchanged.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "analyze and targeted tests green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "the same lists are stored as before" }
recurrence: "Not a recurrence."
related_bugs: []
---

# d81f4b

The list for "no injuries" is `[none]`, so its length is 1. Two sisters (equipment left out, equipment owned) counted as well.
