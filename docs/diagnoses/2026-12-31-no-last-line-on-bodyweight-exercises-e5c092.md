---
bug_id: e5c092
date: 2026-12-31
batch: training-check-fixes
status: fixed
blast_radius: feature
symptom: |
  Founder, web, 2026-12-31: Hanging Leg Raise and Push Up to Side Plank show no LAST line in the workout, though they were logged before.
concept: workout_surface_invalidation
sot_registry_entry: workout_surface_invalidation
writers:
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "logExercise", line: 151 }
readers:
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "_getLastPerformance", line: 143 }
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "_bestWithoutLoad", line: 179 }
  - { file: lib/features/train/screens/active_workout/exercise_last_try_lines.dart, method_or_widget: "lastLineText", line: 21 }
hive_key_prefix: exlog_
hive_key_formula: "exlog_<date>_<name hash>"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/last_performance_refresh_behavioral_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a LAST line from a row total", absent: true }
proposed_fix: |
  Without a load LAST names the best set of the same last session: its most reps, or the longest hold.
regression_test_planned: |
  last_line_text_test.dart (words, widget), last_performance_refresh_behavioral_test.dart group O18 (real box, both spellings).
mutation_proof: |
  Each guard is broken once on GitHub (remote_mutants); the verdicts stand in docs/plans/training-check-fixes.md section 7.
impact_analysis: |
  TRY, the prefill and the PR rule read the same fields as before. A run, a carry and an assisted lift keep no such line.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "analyze and targeted tests green" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "rows of the app writer and of a restore, over a real box" }
recurrence: "Not a recurrence."
related_bugs: [9c4e7a]
---

# e5c092

The line was drawn only when the heaviest set had kilos.
