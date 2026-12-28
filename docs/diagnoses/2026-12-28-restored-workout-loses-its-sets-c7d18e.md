---
bug_id: c7d18e
date: 2026-12-28
batch: lost-sets
status: fixed
blast_radius: platform
symptom: >-
  The Captain's Log card LIFT PROGRESS said "Lat Pulldown: down, from 70 kg x 20
  to 50 kg x 18" to a tester who had never done such sets: 20 and 18 are the reps
  of all sets of the day together. In the cloud 264 of the account's exercises,
  logged as 2 to 8 sets each, are one set.
concept: restored_log_keeps_its_sets
sot_registry_entry: exercise_logs_read_path
writers:
  - { file: lib/core/services/exlog_key_migrator.dart, method: "ExlogKeyMigrator.runIfNeeded (made one set out of weight_kg + reps_completed of a row without sets, set_number 1, updated_at_ms now)", line: 125 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreExerciseLogs (writes the summary without sets when none came; local wins ever after)", line: 1082 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_buildExlogPushBundle (set_number = sets.length, else the row's own)", line: 331 }
readers:
  - { file: lib/shared/repositories/plan_engine/lift_progress_reader.dart, method_or_widget: "BestSet.fromSets (leaves out a row without sets; the made-up set passes)", line: 34 }
  - { file: lib/core/services/sync/sync_workout.dart, method_or_widget: "_syncExerciseLogs (pushes the row; the server trigger of migration 155 then deletes the sets above set_number)", line: 568 }
hive_key_prefix: "exlog_ (workoutBox); disable_exlog_keep_sets (configBox)"
hive_key_formula: "exlog_<istdate>_<hash>, unchanged"
sync_methods:
  - _syncExerciseLogs
restore_methods:
  - _restoreExerciseLogs
cloud_table: workout_log_exercises
cloud_columns: [set_number, reps, weight_kg, completed_at, deleted_at]
contract_test_path: test/contracts/restored_log_keeps_its_sets_writer_to_reader_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: [exlog_restored_without_sets]
cross_account_guard: true
forbidden_patterns_checked:
  - { pattern: "\\?\\? DateTime\\.now\\(\\)", absent: true }
  - { pattern: "Hive\\.box\\(", absent: true }
proposed_fix: >-
  A restored row that says it has several sets and holds none is totals, not a
  set (isRestoredWithoutItsSets). The migrator only moves it to its key. The next
  restore that brings all its sets writes them in (cloudHasItsSets), also over
  the one set an older build made out of the same totals. Switch
  disable_exlog_keep_sets.
regression_test_planned:
  - test/contracts/restored_log_keeps_its_sets_writer_to_reader_test.dart
related_bugs:
  - b9e4d7  # same migrator, same summary-only shape: named there as a residual that only costs a second upload (OI-424, shape 2)
  - d4e7c2  # readers of a restored row without sets
  - f3d2a7  # restored rows pushed straight back
  - a4e7b1  # which summary and which sets the restore takes
recurrence: |
  Recurrence of the family "a rewrite after the restore is pushed as the user's
  own change" (f3d2a7, b9e4d7). b9e4d7 saw this very shape and booked it as
  traffic: "the migrator synthesizes a set and the row differs ... the push also
  sends set_number = 1 regardless of the cloud value" (OI-424). What was missed:
  since migration 155 the server deletes the sets above the pushed count, so the
  extra upload is a loss. Not seen before as a loss of data.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "exlog_restore_rules.dart (two pure rules), exlog_key_migrator.dart, sync_workout.dart _restoreExerciseLogs, sync_flags.dart" }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "restore, migrator and push on real boxes in the new test; the row is untouched until its sets come" }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "read: trigger workout_log_exercises_single_live (migration 155) tombstones live siblings of another set_number and deletes sets above it. Unchanged." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read only: 264 live rows of one account with one identical completed_at 2026-12-12 19:16:16 IST and set_number 1; 71 live summaries with several sets, 0 without set rows. Nothing repaired: that needs its own go." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration" }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function" }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none" }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none" }
  - { tier: 9, name: storage_buckets, status: not_applicable, evidence: "none" }
  - { tier: 10, name: secrets_api_keys, status: not_applicable, evidence: "none" }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none" }
  - { tier: 12, name: client_server_contract, status: verified, evidence: "real restore, migrator and push against the stub server: a row without its sets is pushed with set_number 3 and no set rows; switched off it is pushed with 1" }
impact_analysis: >-
  Every device that restores for the first time (new phone, reinstall, new
  browser) while the read of the sets fails or comes back empty. A row that has
  its sets, a summary of one set, a locally logged row: nothing changes.
---

# A restored workout loses its sets

Plan, measurements and what is not known: `docs/plans/lost-sets.md`.

## Mutation proof (CLAUDE.md 4.4 rule 21)
29 breaks in a copy of the tree, each applied and run against `restored_log_keeps_its_sets_writer_to_reader_test.dart` (12 tests): all red. In `exlog_restore_rules.dart` each condition of both rules dropped or turned (16), in the migrator the switch, the "any" of the group, the two conditions of the move, the put and the delete (7), in the restore the switch, the exception dropped and made general (3), the kill switch turned round (1), and both bounds on the number of sets (2). A first run of 30 left 6 green: two conditions were repetitions and are gone (the made-up set's own reps and weight), four got a case (a log of one set, a set count that differs, an older row first in its group).

Switched off, the same tests show the loss: `set_number` 1 is sent for a lift of 3 sets.
