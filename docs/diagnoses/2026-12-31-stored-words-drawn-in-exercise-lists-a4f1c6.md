---
bug_id: a4f1c6
date: 2026-12-31
batch: plain-exercise-words
status: fixed
blast_radius: account
symptom: |
  Seen in the browser check of 2026-12-31: exercise lists show code words ("push · bodyweight_reps · beginner", "FULL_BODY").
concept: custom_exercises_mutations
sot_registry_entry: custom_exercises_mutations
writers:
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "createCustomExercise", line: 1341 }
readers:
  - { file: lib/features/train/widgets/exercise_swap_sheet.dart, method_or_widget: "_buildDetail", line: 433 }
  - { file: lib/features/train/screens/active_workout/exercise_picker_sheet.dart, method_or_widget: "_row", line: 241 }
  - { file: lib/features/train/screens/template_builder_screen.dart, method_or_widget: "picker row", line: 778 }
  - { file: lib/features/train/widgets/exercise_card.dart, method_or_widget: "chips", line: 56 }
  - { file: lib/features/profile/screens/submissions_screen.dart, method_or_widget: "subtitle", line: 479 }
  - { file: lib/features/ai_coach/widgets/tool_confirm_card.dart, method_or_widget: "summary", line: 347 }
hive_key_prefix: custom_exercise_
hive_key_formula: "custom_exercise_<uuid>"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/core/exercise_words_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a stored word drawn by hand (scan)", absent: true }
proposed_fix: |
  One file of words, used by every door that drew a stored value.
regression_test_planned: |
  exercise_words_test.dart (words, whole library, scan), and the real widget of each door.
mutation_proof: |
  Each door is put back once on GitHub (remote_mutants); the verdicts stand in docs/plans/plain-exercise-words.md section 6.
impact_analysis: |
  What is stored, filtered and compared is unchanged.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "analyze and targeted tests green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "nothing stored changes" }
recurrence: "Not a recurrence."
related_bugs: []
---

# a4f1c6

Six doors drew the stored value, two of them with the underscore replaced; the own-exercise sheet had the only plain words.
