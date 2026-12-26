---
bug_id: e3b9d1
date: 2026-12-10
batch: custom-exercise-delete
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  After the community approved a custom exercise, any edit of it on the creating device pushed the stale local
  `approved_for_library: false` over the cloud's `true` (a demotion of a server-owned column), and the device never
  learned the approval, so the two readers of the local flag misbehaved: the delete lock (`customExerciseLocked`) let an
  approved exercise be deleted, and the chip's APPROVED state never showed.
concept: >
  Bug class 2.185 (a server-owned column and the device), the exercise twin of the custom food lock (a2d7c5): the create
  writer stores `approved_for_library: false`, nothing writes the cloud value back into a HELD row, and the push sends the
  stored flag whenever it is non-null. A second leg is the sheet's edit: its payload is a snapshot taken when it opened, so
  a save after an adoption would write a stale false over a flag the restore had just raised.
sot_registry_entry: custom_exercise_approved_flag
writers:
  - { file: lib/features/train/repositories/workout_repository.dart, method: "create writer stores approved_for_library false (the local default over a server-owned column)", line: 1383 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_projectCustomExercise sent the stored flag whenever non-null; now omits it while the approved-sync switch is live, the fingerprint projection (forFingerprint) keeps today's content", line: 532 }
  - { file: lib/core/services/workout_write_service.dart, method: "upsertCustomExercise stored-flag rule: an existing row keeps its stored approved_for_library whatever the caller's map says", line: 1751 }
  - { file: lib/core/services/workout_write_service.dart, method: "adoptCloudApprovedExercises: the restore's hand-over of the cloud flag, under the one writer lock, ONLY that field, both directions", line: 1986 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_restoreCustomExercises collects {id: cloud flag} from every row in hand before its name loop and calls the adoption under the request bound", line: 701 }
readers:
  - { file: lib/core/services/custom_exercise_rules.dart, method_or_widget: "customExerciseLocked(row): the one pure rule, the local flag == true", line: 24 }
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "_deleteCustomExerciseLocked refuses a row whose ANY key is locked (exercise_locked)", line: 1875 }
  - { file: lib/features/train/widgets/create_custom_exercise_sheet.dart, method_or_widget: "edit mode: no DELETE button and the approved line when customExerciseLocked(existing)", line: 633 }
hive_key_prefix: custom_exercise_
hive_key_formula: "unchanged ('custom_exercise_<ms>' from the writer, 'custom_exercise_<cloud id>' from the restore); the adoption writes the SAME key with only approved_for_library changed."
sync_methods: [syncCustomItemsNow, _syncCustomItemsPass, _projectCustomExercise]
restore_methods: [_restoreCustomExercises, restoreCustomItemsForSyncDomain, restoreFromCloudForUser (single-call, pre-fetched rows)]
cloud_table: user_custom_exercises
cloud_columns: "none added; approved_for_library is read (restore) and no longer sent (push). Live fact read by the coordinator 2026-12-10: the column is nullable with default false."
contract_test_path: test/contracts/custom_exercise_delete_behavioral_test.dart
related_bugs: [a2d7c5, d3b7e1]
recurrence: >
  Recurrence of 2.185. Prior instance: a2d7c5 (custom food lock, 2026-12-05), same shape on foods: a local default
  over a server-owned column, never learned back into a held row. The food fix is copied term for term (adoption under
  the writer lock, never sent, collected before the skips). New on the exercise side: the writer's stored-flag rule (the
  sheet edits from a snapshot) and the fingerprint kept at today's content so shipping re-pushes nothing (the measurement
  precedent measurementFingerprintContent vs measurementMergeSafeBody).
ist_handling: not_applicable. No date key is read or written; updated_at and created_at are untouched by the adoption.
cross_account_guard: >
  The adoption re-checks SyncService.ownerChangedSince and the Hive owner INSIDE the lock (the call can run late); a test
  runs it under another user id and asserts nothing is written.
provider_invalidations: >
  None added: the chip row listens to customBox, so an adoption refreshes its label; an open sheet holds a snapshot and is
  answered by the writer (exercise_locked on a delete, the stored-flag rule on a save).
telemetry_op_types: "workout_write_service_adopt_cloud_approved_exercise (non-fatal reason, never throws). No new sync failure op type and no new _reportSyncFailure, so the pinned telemetry pair count did not move."
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget; no new box or key; no second writer of a custom_exercise_ key (the adoption goes
  through the one writer lock); the adoption is never called from the drain or settle; the upsert stays inside the
  pushIfChanged closure (scripts/check_sync_hash_skip_atomicity.dart passes).
proposed_fix: >
  The push never sends approved_for_library while the switch is live; its fingerprint projection keeps today's content
  (the flag as stored). The restore hands the cloud flag to adoptCloudApprovedExercises (under the writer lock, keys
  re-read inside it, owner re-checked inside it, a queued or drained id skipped, ONLY the flag changes, both directions,
  no updated_at, no sync fire). upsertCustomExercise keeps the stored flag of an existing row. Switch
  disable_custom_exercise_approved_sync (SyncFlags.customExerciseApprovedSyncEnabled, three reads, pinned by
  custom_exercise_switch_reads_test.dart) restores today's body.
regression_test_planned: >
  test/sync/custom_exercise_approved_flag_test.dart (12 tests), test/contracts/custom_exercise_delete_behavioral_test.dart
  group "the stored-flag rule (2.3 b)" (6 tests), test/contracts/custom_exercise_switch_reads_test.dart (the sets are now
  exact: required equals allowed for both getters, no difference between the plan and the tree).
  MUTATION PROOF (SELF-ATTESTED), each applied once with the match count confirmed, run against the flag test, the
  behavioral test and the delete sync test, then restored from a saved copy (cmp identical): (1) the projection sends the
  flag again: flag test 3 red (edit, create, the adoption-push-once case), the other two files 0 red; (2) the fingerprint
  taken from the sent body: flag test 2 red (shipping re-pushes, the adoption-push-once case), the other two 0 red; (3) the
  stored-flag rule removed (false guard): behavioral test 4 red, the flag test 0 red; (4) the adoption call removed from the
  restore (an empty map passed): flag test 3 red, behavioral 0 red; (5) the adoption ignoring the queued and drained skip:
  flag test 1 red, behavioral 0 red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "push projection, fingerprint split, writer stored-flag rule, adoption, restore call; 5 mutants red as recorded above." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "real-Hive tests: the adoption changes only approved_for_library (every other byte equal) on every key of an id, writes nothing when equal, skips a queued or drained id and another owner; an edit keeps the stored flag, or no key when the stored row has none." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "coordinator live query 2026-12-10: user_custom_exercises.approved_for_library is nullable with default false. No column change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten by this fix; not queried by this worker." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration is added or applied by this fix." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function is changed or deployed." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job involved." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "coordinator live query 2026-12-10: user_custom_exercises has user_custom_exercises_delete_own, insert_own, select_own and update_own policies." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage bucket or object involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret or key involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "traced in tests: cloud row with approved_for_library true -> paged read -> _restoreCustomExercises collects the map -> adoptCloudApprovedExercises -> the held row shows true -> deleteCustomExercise answers exercise_locked; the next pass pushes that row once without the flag, the pass after it nothing." }
impact_analysis: >
  (1) SHIPPING RE-PUSHES NOTHING: the fingerprint projection still carries the flag as stored, so a row confirmed under the old
  body is skipped on the first pass (pinned); a mass re-push would put back an exercise another device had deleted. (2) An
  adoption changes one row's fingerprint, so that row is pushed once more, without the flag (the cloud row exists and keeps
  its flag); the pass after that sends nothing (pinned, no loop). (3) With the switch ENGAGED (a debug-only setting) the
  writer rule and the adoption do not run: a stale edit can lower a local true and the row becomes deletable on this device;
  the drain's approved filter keeps the cloud row and the next launch writes it back. Stated limit of the engaged state.
  (4) A cloud row the restore holds by NAME under another id is not reached by the id match (the restore skips such a row by
  name too). (5) A snapshot restore that fetched before an approval and applies after a newer one can briefly lower a freshly
  raised flag; the next restore heals it. (6) No migration, no Edge Function, no APK in this fix.
---

# The approved flag of a custom exercise is server-owned

## Writer / reader map

See the front matter. Before: the flag was written at create (false) and by a whole-row restore of a not-held id; the push
re-sent whatever the device held; the sheet's edit wrote the caller's map whole. After: the device learns the cloud value for a
held exercise through the one writer, the push never sends it, and an edit cannot change it.

## Why the fingerprint keeps the flag

`pushIfChanged` takes the fingerprint and the send as separate closures. Dropping the flag from the body alone would change
every row's hash once and re-push every custom exercise on the first pass after the upgrade, which could put back an exercise
another device had deleted. So the fingerprint closure hashes the projection with the flag as stored (today's content) and
only the upsert body omits it, as `measurementFingerprintContent` does for `measurementMergeSafeBody`.
