---
bug_id: d40f6e
date: 2026-12-30
batch: web-check-screens
status: fixed
blast_radius: account
symptom: |
  On a new account the Workout tab, Home's day sheet, the recap's spoken label and the coach's yesterday named the days before joining Rest.
concept: joined_later_day
sot_registry_entry: scheduled_workouts_mutations
writers:
  - { file: lib/core/services/workout_schedule_read_service.dart, method_or_widget: "_joinedLaterRow", line: 2501 }
readers:
  - { file: lib/features/train/screens/train/week_rows.dart, method_or_widget: "_buildCompactRow", line: 229 }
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
  One rule, DaySwapCopy.isJoinedLater (reason pre_onboarding and not completed), read by every surface that names a day.
regression_test_planned: |
  test/contracts/web_check_screens_test.dart (title, day data, Home sheet).
mutation_proof: |
  Removing the check from titleOf or the day data turns its test red.
impact_analysis: |
  Naming only; no streak or completion rule changes.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "nothing stored changes" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Same class as a second reader that did not learn a new row reason."
related_bugs: []
---

# d40f6e - A day before joining read as a rest day

The row carried reason pre_onboarding; only Home's calendar strip read it.
