---
bug_id: b2b6c1
date: 2026-12-03
batch: coach-parity-l4e-i-b2b
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-567, OI-538 Landing 4e-i-b2b), not reported by a user. `WorkoutWriteService.logExercise` stored
  the CALLER's spelling as the row's `exercise_name` (`workout_write_service.dart:267` before the fix) and the push
  keys the cloud row on that exact text (`sync_workout.dart` `_buildExlogPushBundle`, `exercise_id =
  log['exercise_name']`). A coach chat draft passes the model's text ("bench press", `conversational_log_handler.dart`
  `exercise.name`), a `log_set` with an id that does not resolve passes the id, Train passes the plan's library name
  ("Bench Press"). One exercise on one day could so be renamed by each re-log, and every rename pushed a NEW cloud
  `exercise_id` while the old spelling's row stayed live (migration 155 keeps one live summary per EXACT
  `exercise_id`): two cloud rows for one exercise and day (OI-567 item 2), the restore picks one of them, the
  server readers one of a case pair. The same happened across devices (two spellings, one per device) and when a
  restore raced a local log. Exact-name readers (progression `lastSession[name]`, `buildE1rmByDate`, the coach
  snapshot's PR summary, the type heals) missed a coach-draft session under the plan's spelling.
concept: >
  One exercise, one stored spelling. The row now stores the library's (or the user's own custom exercise's) spelling
  of the caller's name, decided by one pure rule, so every writer and every device store the same text for a known
  exercise and the push keys one cloud row. No cloud delete: plan rounds 1-5 showed that any device-side tombstone of
  an old spelling also reaches rows other devices pushed (the cloud key is a spelling shared by all devices and
  `completed_at` is a write time, not a pusher stamp).
sot_registry_entry: hive_field_name_exlog
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise — 'exercise_name': storedName", line: 277 }
  - { file: lib/core/services/workout_write_service.dart, method: "storedExerciseNameFor — the names fed to the rule", line: 373 }
  - { file: lib/core/utils/exercise_name_identity.dart, method: "canonicalExerciseSpelling — the pure rule", line: 23 }
  - { file: lib/core/services/sync_flags.dart, method: "exlogCanonicalNameEnabled — the kill switch", line: 462 }
readers:
  - { file: lib/core/services/sync/sync_workout.dart, method: "_buildExlogPushBundle — exercise_id = exercise_name", line: 348 }
  - { file: lib/shared/repositories/plan_engine/progression_resolver.dart, method: "resolve — lastSession[name], exact", line: 102 }
  - { file: lib/shared/repositories/plan_engine/e1rm_history.dart, method: "buildE1rmByDate — byExercise[name], exact", line: 33 }
  - { file: lib/core/services/pending_exlog_deletes.dart, method: "cancelFor — exact exercise_id", line: 101 }
hive_key_prefix: exlog_
hive_key_formula: >
  Unchanged: exlogKey(date, name) hashes name.toLowerCase().trim(); the canonical spelling is equal to the caller's
  under exerciseNameKey (the same normalisation), so the key, the lock key and the type are unchanged.
sync_methods: [_syncExerciseLogs / _buildExlogPushBundle (unchanged; reads the stored name)]
restore_methods: [_restoreExerciseLogs (unchanged; writes the cloud's exercise_name as is)]
cloud_table: workout_log_exercises
cloud_columns: [exercise_id, exercise_name]
contract_test_path: test/contracts/exlog_canonical_name_behavioral_test.dart
related_bugs: [4e1b1a, 4b8d2e, d7bae4, a4e7b1]
recurrence: >
  Not a recurrence of a fixed bug. It is the producer behind OI-567 item 2, which 4e1b1a (b1) made harmless for the
  cloud PR FLAG only (exlogTwinPrFlags ORs the flag over a reader key). d7bae4 / a4e7b1 (L1a-2) built the
  delete-time drain this unit deliberately does NOT reuse (plan v2 header: a rename tombstone reaches other
  devices' rows). Same family as the initiative's "two derivations of one value" class (4b8d2e).
ist_handling: >
  None new: the stored name has no date; the key keeps istDateStr(date).
cross_account_guard: >
  The custom names come from the user-scoped customBox (a closed or foreign box gives no names, one try per box);
  exerciseBox rows with source == 'community' (another account's spelling, the OI-568 copies) are not name sources.
provider_invalidations: >
  None new (logExercise's existing onInvalidate).
telemetry_op_types: >
  None new (an unreadable box is not an error: it gives no names, as _resolveLoggingType does).
forbidden_patterns_checked: >
  No cloud delete or tombstone added; no alias used as a name (an alias is a different key); no community row as a
  source; no trim of the returned spelling (the cloud key is exact); no user id or score in the repo (public).
proposed_fix: >
  (1) canonicalExerciseSpelling(callerName, knownNames): the one distinct spelling equal under exerciseNameKey, raw;
  none or two -> null. (2) storedExerciseNameFor: the switch, then the names of non-community exerciseBox rows and of
  customBox rows ExerciseRepository.isCustomExerciseRow accepts, one try per box, else the caller's name. (3)
  logExercise stores it as 'exercise_name' and passes it to _rescanPrFor and the tail cancelFor. (4) Kill switch
  configBox['disable_exlog_canonical_name'] (SyncFlags.exlogCanonicalNameEnabled, closed box = ON).
regression_test_planned: >
  test/core/canonical_exercise_spelling_test.dart; test/contracts/exlog_canonical_name_behavioral_test.dart.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "logExercise stores the canonical spelling; 25 new tests green (7 pure + 18 behavioral); flutter analyze clean; 14 mutants red (below)." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "exlog_* exercise_name is the canonical spelling for known exercises; the Hive key is unchanged (same exerciseNameKey)." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "No schema change. The natural key (user_id, workout_log_id, exercise_id, set_number) and migration 155's one-live-summary-per-exact-exercise_id trigger read as before." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Live 2026-12-03 (read-only): 289 live workout_log_exercises rows, 8 accounts, 0 groups of (user, workout_log_id, lower(btrim(exercise_id))) with two or more live rows, 0 exercise_id with outer spaces, 0 rows differing only by case from exercise_library.name." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function change; the server readers compare lower-cased or exact exercise_id and see one row." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The push's exercise_id is the stored name (sync_workout.dart _buildExlogPushBundle); a coach-draft log and a Train log of one known exercise now push one exercise_id (behavioral test: one row, never renamed)." }
impact_analysis: >
  Platform tier (sync_flags.dart; workout_write_service.dart and exercise_name_identity.dart are account). Every
  exercise log of a known exercise stores the library or custom spelling. Display: the row's name shows the library
  spelling; the coach's tool reply and draft receipt still show the caller's text (no reader compares them exactly).
  OFF (configBox disable_exlog_canonical_name = true) stores the caller's name byte for byte. Rollback: the switch,
  or revert the merge.
---

# One exercise, one stored spelling (OI-538 Landing 4e-i-b2b, OI-567)

## What was wrong
See the symptom. Writers: `logExercise` (caller's text). Readers: the push (`exercise_id` = that text, exact), the
exact-name history readers, the queue's `cancelFor`. The second cloud row was produced at the writer, so the fix is
at the writer.

## Why no cloud delete (plan v1 to v1.4, dropped)
Five review rounds of a device-side delete of the old spelling (a sticky stored name; then a rename that queues a
timed tombstone through `PendingExlogDeletes`) each found a new cross-device leak; round 5's two seats found the same
order independently: device B pushes the old spelling AFTER this device, with an OLDER `completed_at` (written
offline); this device's rename tombstones it and B never re-pushes it. The plan's v2 header records it; memory
`feedback_remove_mechanism_when_rounds_chase_its_symptoms` has the instance.

## The fix
1. `canonicalExerciseSpelling` (`exercise_name_identity.dart`, pure): the names that share the caller's
   `exerciseNameKey`; exactly one distinct spelling -> it, raw; none or two -> null.
2. `WorkoutWriteService.storedExerciseNameFor`: the kill switch, then the names of `exerciseBox` rows (not
   `source == 'community'`) and of `customBox` rows `ExerciseRepository.isCustomExerciseRow` accepts; one try per
   box, a half-read box contributes nothing; null -> the caller's name.
3. `logExercise` computes it once inside the lock and stores it; `_rescanPrFor` (already case-insensitive) and the
   tail `cancelFor` (exact) take it, so the queue key equals the stored, pushed name.

## Readers
- Exact-name readers improve for coach-draft and unresolved-id logs of known exercises: `progression_resolver.dart`
  `lastSession`, `e1rm_history.dart` `buildE1rmByDate`, `ai_snapshot_builder.dart` (PR summary maps),
  `_healMismatchedExerciseLogs`, `logging_type_repair_migrator.dart`. Progression is called only from
  `plan_generator.dart:245` with the generator's library names: no template name feeds it (grep at build time).
- Case-insensitive readers are unchanged (`exerciseNameKey` / `exlogKey`: `loggedNameForPlannedExercise`,
  `chat_logged_exercises`, the PR rule, `train_provider`, the server's `liveSummaryRows` / `pr_value`).
- The coach's tool reply (`tool_dispatcher.dart` `log_set`) and the draft receipt show the caller's text (display).
- Existing tests: the two that seed the library and assert a stored `exercise_name`
  (`exercise_logs_read_path_behavioral_test.dart` compares lower-cased, `sync_fanout_workout_domain_behavioral_test.dart`
  logs the library spelling) are unaffected; tests that seed no library keep the caller's name.

## Stated (residuals; CLAUDE.md 1: every account is a test account)
- Unknown names (an unresolved coach id, a library name the seed retired, a custom exercise not restored yet): today's
  behaviour; a case variant logged later the same day renames the row and the old spelling's cloud row stays live.
  No sticky step: a plan can hold a retired library name, so sticky would freeze a coach spelling against it.
- The one rename on upgrade: a row stored before this build in a non-canonical spelling (or restored so), re-logged
  the same IST day, is renamed once; the old spelling's cloud row stays live PERMANENTLY, a fresh-device restore then
  writes the first of the two it processes (local wins), and a `deleteLog` of the canonical row leaves the other.
  Live today: 0 such rows.
- Mixed builds: an older build logging a case variant the same day recreates two cloud rows for that day.
- A library or custom spelling change renames a same-day re-log once; a plan generated before a case-only library
  change keeps the old spelling and the exact-name readers miss that day until it regenerates.
- Ambiguous names (two spellings among the library and the customs) keep the caller's name. The bundled library has
  none: `python3 -c` over `assets/data/exercise_library.json` -> 872 names, 0 with outer spaces, 0 collisions under
  lowercase (2026-12-03).
- Community rows: every `exerciseBox` row with `source == 'community'` is excluded, stricter than
  `ExerciseRepository.isAccountOwnedExerciseRow` (community AND `user_id`); none without a `user_id` exists (the pull
  is removed, OI-568), and another account's spelling must never become this user's (B-pass A3).
- A foreign Hive session: `logExercise` reads `workoutBox` (same guard) first, so it fails there through its existing
  catch; inside the helper any throw from `customBox` means "no custom names" (the library still matches). The
  closed-box test stands in for the ownership shape (B-pass A4).
- A half-read box: each box's names go into a local list that joins the result only after the walk completes, so a
  throw mid-walk contributes nothing. Intended, NOT pinned: a real Hive box cannot be made to throw mid-iteration
  from a test (B-pass B2, the mutant that adds inside the loop survives).
- An untimed pre-L1a-2 queue entry under a non-canonical spelling is no longer cancelled by a canonical re-log; it
  tombstones only that old spelling's cloud key.
- OI-567 stays OPEN for the unknown-name and mixed-build residuals (board row b2b-ii, before b3); item 1 (legacy-key
  twins) is verified_clean for real users (no store build was ever pre-v8).

## Mutations (14, all red; test files: the pure test and the behavioral test)
Runner `b2b_mutate.py` (session scratch): each mutant applied with an exact count of 1 (else NOT APPLIED), a load or
compile error counted as no proof, the file restored from a copy and checked by sha256.
M1 put stores the caller's name: 7 red. M2 ambiguity guard removed (first wins): 2. M3 exact-case equality: 14.
M4 switch ignored: 1. M5 switch polarity at use: 11. M6 getter polarity: 10. M7 getter catch -> off: 1. M8 trimmed
return: 1. M9 community clause removed: 1. M10 custom predicate removed: 1. M11 predicate narrowed to `type`: 1.
M12 `cancelFor` gets the caller's name: 1. M13 a `customBox` failure aborts the canonical name: 1. M14 empty-caller
guard removed: SURVIVED on the first run (no blank known name in any fixture); a case was added (a blank caller
against a blank known name) and M14 went red (1).
Not mutated (unobservable by design): the canonical name in the lock key and in `_rescanPrFor` (both already
case-insensitive).

## B-pass (PR 411, three seats on `025660bc4`) and its fold
No P0, P1 or P2. Seat A (91 reader sites) and seat C (records) and seat B (7 mutants) gave 10 P3 findings; the
review file is `docs/reviews/l4e1b2-twin-merge-bpass.md`, the ledger `docs/audit/l4e1b2-twin-merge.closure.yaml`.
Folded: the resolver's doc block back above `_resolveLoggingType` (the helper moved to :373); the stored name asserted
after each log; two raw-fallback cases (M15 `?? exerciseName.trim()`: 2 red); 17 structured registry cites and 5
free-text cites re-cited against the current file (11 were wrong on `origin/main`; the shift carried them; parity
PASS); the test count. Seat B's own mutants: N1 getter `== null` red (1), N2 customs read `exercise_name` red (3), N3
ambiguity lower-cased red (2), N6 / N7 equivalent (both sides normalise), N4 = M15 (folded), N5 = the half-read box
(stated above). Bug class 2.183 added to `.claude/skills/debugging/bug-classes.md`.

