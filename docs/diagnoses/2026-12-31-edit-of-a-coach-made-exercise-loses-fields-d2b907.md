---
bug_id: d2b907
date: 2026-12-31
batch: plain-exercise-words
status: fixed
blast_radius: account
symptom: |
  Found while planning O19: an own exercise the coach made opens for editing with an empty category (or type) box, and a SAVE without a change drops its default reps or time.
concept: custom_exercises_mutations
sot_registry_entry: custom_exercises_mutations
writers:
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "createCustomExercise", line: 1341 }
readers:
  - { file: lib/features/train/widgets/create_custom_exercise_sheet.dart, method_or_widget: "_withStored", line: 213 }
  - { file: lib/features/train/widgets/create_custom_exercise_sheet.dart, method_or_widget: "_kept", line: 222 }
  - { file: lib/features/train/widgets/create_custom_exercise_sheet.dart, method_or_widget: "_saveOnce", line: 394 }
hive_key_prefix: custom_exercise_
hive_key_formula: "custom_exercise_<uuid>"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/features/train/custom_exercise_sheet_bounds_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a dropdown value outside its list", absent: true }
proposed_fix: |
  The stored value stands in the list as it is; a type without a box here keeps its defaults while the type is unchanged.
regression_test_planned: |
  custom_exercise_sheet_bounds_test.dart: three coach rows, a restored run, and the mirror (another type drops the old defaults).
mutation_proof: |
  Each door is put back once on GitHub (remote_mutants); the verdicts stand in docs/plans/plain-exercise-words.md section 6.
impact_analysis: |
  A row edited before this fix has lost its default already; the next edit can set it only for the types with a box.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "analyze and targeted tests green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "the stored row after a real SAVE, box read back" }
recurrence: "Same class as 9b4f2e (the sheet and the coach tool disagree on what a row may hold)."
related_bugs: []
---

# d2b907

The coach tool offers eight categories in small letters and six types; the sheet offers six in capitals and four.
