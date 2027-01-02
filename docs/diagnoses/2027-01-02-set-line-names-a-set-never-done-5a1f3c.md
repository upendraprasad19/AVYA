---
bug_id: 5a1f3c
batch: set-line-shows-each-set
tier: s_fix
date: 2027-01-02
status: fixed
blast_radius: feature
symptom: The Train week list read "3 sets · 7 reps · 15.0 kg" for sets of 5 x 15, 5 x 15, 7 x 12.5, while EDIT LOG showed the three sets.
writers:
  - { file: lib/core/services/workout_write_service.dart, method: logExercise, line: 177 }
readers:
  - { file: lib/features/train/utils/exercise_log_detail.dart, method: exerciseLogDetail, line: 12 }
existing_code_checked: WorkoutReadService.perSetList and aggregateSetCount are reused; WardSetChips draws chips, while this row and its tests take one string.
proposed_fix: When every set is held and they differ, print each set (reps by weight) under the set count. Equal, missing, timed, cardio and distance rows keep the old line.
concept: not_applicable
sot_registry_entry: not_applicable
hive_key_prefix: not_applicable
hive_key_formula: not_applicable
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/exercise_log_detail_differing_sets_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: words on a screen."
forbidden_patterns_checked: []
regression_test_planned: |
  test/contracts/exercise_log_detail_differing_sets_test.dart
mutation_proof: |
  With the new line switched off, 2 of the 4 tests are red.
impact_analysis: |
  One pure function: the Train week list and the preview sheet's fallback.
related_bugs: [daffac]
recurrence: No. daffac replaced summed reps with the per-set maximum; this is what two independent maxima read like.
touched_layers_checked:
  - { tier: client_code, status: fixed_in_this_batch, evidence: exercise_log_detail.dart and its contract test }
  - { tier: postgres_data, status: verified, evidence: the stored sets matched EDIT LOG; nothing there changes }
---
# Body

Reps came from the best-reps set and weight from the heaviest set. Nothing stored was wrong.
