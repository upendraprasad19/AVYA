---
bug_id: f3b8a2
date: 2026-12-28
batch: second-device
status: fixed
blast_radius: platform
symptom: >-
  Three sets logged on one device, one set of the same exercise logged the same
  day on another device that does not hold them: the cloud keeps one set. Found
  by reading the code after OI-782 (OI-393, update of 2026-12-28), not reported.
concept: new_log_adds_to_the_clouds
sot_registry_entry: new_log_adds_to_the_clouds
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise (makes a log of one set, whatever the cloud holds)", line: 148 }
  - { file: lib/core/services/workout_write_service.dart, method: "moveExerciseLogs (puts a log on a day the device may not know)", line: 1398 }
readers:
  - { file: lib/core/services/sync/sync_workout.dart, method_or_widget: "_syncExerciseLogs (pushes the log; the server trigger of migration 155 deletes the sets above set_number)", line: 656 }
hive_key_prefix: "exlog_ (workoutBox), field cloud_unread; disable_exlog_add_to_cloud (configBox)"
hive_key_formula: "exlog_<istdate>_<hash>, unchanged"
sync_methods:
  - _syncExerciseLogs
  - _addCloudSetsToNewLogs
restore_methods: []
cloud_table: workout_log_exercises
cloud_columns: [set_number, reps, weight_kg, completed_at, deleted_at]
contract_test_path: test/contracts/new_log_adds_to_the_clouds_writer_to_reader_test.dart
ist_handling: []
provider_invalidations: [workoutSurfaceProviders]
telemetry_op_types:
  success: [exlog_cloud_sets_added]
  failure: [upsert_exercise_log]
cross_account_guard: true  # ownerChangedSince at the entry, after the reads and after the writes; nothing is awaited between that check and the puts
forbidden_patterns_checked:
  - { pattern: "\\?\\? DateTime\\.now\\(\\)", absent: true }
  - { pattern: "Hive\\.box\\(", absent: true }
proposed_fix: >-
  A log this device made carries cloud_unread. Before its first push the cloud's
  day is read and its sets are added. Until that worked it is not pushed. Deleting
  or moving away a marked log queues no delete in the cloud. An edit made from an
  older list of sets is refused (editLog setsWhenRead).
regression_test_planned:
  - test/contracts/new_log_adds_to_the_clouds_writer_to_reader_test.dart
  - test/features/train/edit_sheet_sets_came_in_test.dart
related_bugs:
  - c7d18e  # the restore's half of the same loss; named this one as what stays
  - 4b5c38  # migration 155: the trigger that deletes the sets above the count
recurrence: |
  Same family as c7d18e: a log that is not the whole log is pushed as the whole
  one. There the restore made it, here the user.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "workout_write_service.dart, sync_workout.dart, exlog_restore_rules.dart, sync_flags.dart" }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "the mark and the joined log on real boxes in the new test" }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "read: trigger workout_log_exercises_single_live (migration 155). Unchanged." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none" }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none" }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none" }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none" }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none" }
  - { tier: 9, name: storage_buckets, status: not_applicable, evidence: "none" }
  - { tier: 10, name: secrets_api_keys, status: not_applicable, evidence: "none" }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none" }
  - { tier: 12, name: client_server_contract, status: verified, evidence: "real writer and push against the stub server: every summary sent says 4; switched off it says 1" }
impact_analysis: >-
  Every first push of a log: up to two reads more, and the log waits when they
  fail. A device that already holds the log: nothing changes.
---

# A second device shrinks a workout

Rule, what stays and what was rejected: `docs/plans/second-device.md`.

## Mutation proof (CLAUDE.md 4.4 rule 21)
42 breaks in a copy of the tree, each applied and run against the 23 tests of this file or the 3 of `edit_sheet_sets_came_in_test.dart`: all red. First runs left some green: the missing cases are tested now, and two guards that did nothing (a follow-up pass, a lock) are gone.

Switched off, the same tests show the loss: `set_number` 1 is sent where the cloud holds two sets.
