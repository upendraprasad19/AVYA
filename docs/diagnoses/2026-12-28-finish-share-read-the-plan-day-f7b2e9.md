---
bug_id: f7b2e9
date: 2026-12-28
batch: first-month-1b
status: fixed
blast_radius: platform
symptom: |
  Doing a missed workout today and tapping SHARE YOUR SESSION on the finish screen built the card from the plan day's logs, not from today's, where the session was saved.
concept: workout_receipt_rendering
sot_registry_entry: workout_receipt_rendering
writers:
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "_persistCompletionWrites saves under _sessionDate (the start day)", line: 3125 }
readers:
  - { file: lib/features/train/screens/active_workout/completion_sheet.dart, method_or_widget: "_showWorkoutReceipt", line: 255 }
hive_key_prefix: exlog_ (read only)
hive_key_formula: "unchanged: WorkoutWriteService.exlogKey(date, name)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/first_month_finish_screen_behavioral_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: a pure read of the session owner's box."
forbidden_patterns_checked:
  - { pattern: "the receipt on the finish screen dated by workoutDay.date when a save-time date exists", absent: true }
proposed_fix: |
  Read the receipt by ActiveWorkoutData.finishSummary.sessionDate, the day completeWorkout saved under; the plan day only when there is no summary.
regression_test_planned: |
  test/contracts/first_month_finish_screen_behavioral_test.dart, "a missed day done today shares today, not the plan day".
mutation_proof: |
  Dropping finishSummary?.sessionDate from the expression: that test fails (2026-12-28). In the same file and the banner test, two more breaks of the save-time counting (count a refused write; count a carry's reps) each fail one test.
impact_analysis: |
  Only the card opened from the finish screen. Home's View Card and the calendar day sheet pass their own date.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "test green; break red." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Nothing stored differently." }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "No contract touched." }
recurrence: "Not a recurrence: grepped docs/diagnoses/INDEX.md for receipt and session date; 6f1a2c (receipt phase label) and the midnight-finish fix are about other readers."
related_bugs: [6f1a2c]
---

# f7b2e9 - the finish screen's share card read the plan day

The session is saved under the day it was started. The share call passed the plan day. It now passes the saved day.
