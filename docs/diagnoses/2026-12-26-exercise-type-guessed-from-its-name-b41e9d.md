---
bug_id: b41e9d
date: 2026-12-26
batch: one-type-per-exercise
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Found by a review, not reported. In a template the coach made, Train asks a Cable Crunch for minutes and km and a push-up for a weight; a plank planned for 45 seconds shows the number from its reps. An own exercise of the type weighted_bodyweight is logged as weight_reps.
concept: What type an exercise is (OI-759, OI-266), for a template's row, a log and the coach's doors.
sot_registry_entry: workout_templates
writers:
  - { file: lib/features/train/repositories/workout_repository.dart, method: "createTemplate through plannedTemplateRows: rows without logging_type, seconds as time_secs", line: 1532 }
  - { file: lib/core/services/template_service.dart, method: "_normalizeExercises / _resolveLoggingType: exerciseBox.get(name) in a box keyed by id, then a guess from the name", line: 375 }
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise / _resolveLoggingType: the library, then the shape of the numbers", line: 474 }
readers:
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "_parseExerciseMaps and parseTimedDurationSecs: what Train asks for and shows", line: 543 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method_or_widget: "_executeLogSet through knownLoggingTypeOf", line: 458 }
hive_key_prefix: schedule_
hive_key_formula: "schedule_<IST date>, exercises[].logging_type and reps; tmpl_<uuid>; exlog_<IST date>_<name>: all unchanged"
sync_methods: [_syncWorkoutTemplates, _syncExerciseLogs]
restore_methods: [_restoreWorkoutTemplates]
cloud_table: template_exercises
cloud_columns: [exercise_name, logging_type, prescribed_reps]
contract_test_path: test/contracts/exercise_type_one_answer_behavioral_test.dart
related_bugs: [e7240a, e8f95e, 9b1e7a]
recurrence: >
  The type of an exercise decided in several places is an old source of faults: 9b1e7a (a swap kept the type of the exercise before), e8f95e (a leaked duration turned reps into a hold; its review named OI-266), e7240a (cardio's minutes cleared). Each mended its own place. This gives the question one function.
ist_handling: "unchanged: the day's keys come from istDateStr."
cross_account_guard: "unchanged: the own exercises are read from the open user's box; no session means none."
provider_invalidations: none.
telemetry_op_types: unchanged.
forbidden_patterns_checked: >
  No guess of a type from a name is left in lib/ (template_service.dart and sync_community.dart had one each); a type is still judged by the shape of the numbers for a name nobody knows and in two repairs that run once at sign-in. No writer of time_secs is left in lib/. No key, no box and no cloud column changes. plan_generator.dart is untouched.
proposed_fix: >
  WorkoutWriteService.loggingTypeOf (the library by name, else the own exercise) asked first by the log, the coach's doors and a template's row; the coach's template stores the type and plans a time as the bare number in reps. In a session an own exercise is logged by the type of the row that was filled, and an earlier set of the day keeps its numbers when the type has changed since.
regression_test_planned: >
  test/contracts/exercise_type_one_answer_behavioral_test.dart over the real library. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "workout_write_service.dart, template_service.dart, workout_repository.dart; dart analyze without an error or a warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test reads the stored template, the day's row and the log from Hive." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "rows of test accounts stay; a template heals when it is put on a day." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server code changes." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table is read or written in a new way." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "read: the coach's tool sends names, reps and seconds; the push sends logging_type and prescribed_reps, the two fields the restore reads back." }
impact_analysis: >
  Whoever trains a template of the coach: 399 of 872 exercises were asked for the wrong thing. Own exercises: the log now has the owner's type; numbers the type does not hold are cleared as for a library exercise.
---

# The type of an exercise was guessed from its name

See the front matter and `docs/plans/one-type-per-exercise.md`.


**Breaks (GitHub, each alone on the pushed branch):** 31, of which 30 were caught at once by the two test files: the own type never asked, asked first, by another spelling, of any row, with an empty type; the session's type ignored, taken when empty, taken from the coach, set over the library's; the earlier set of the day re-shaped, never re-shaped, kept against the library's word; the coach's row without a type or a time; the hold nobody knows; seconds and minutes left out or cut; the card's time, its unit, its type; the template's row first, never, empty, the old guess put back. One was not: a hold planned WITHOUT seconds became "0". A hold and a run without seconds are in the test now, and that break is caught too. Then five for the coach's Log workout sheet, and 12 for what the second review changed (a bare number of minutes on a written day and not for the generator, the unit, the builder's card, the coach's week, the confirm card's one question and its answer after a new intent): ten caught at once; the last two (an answer kept from the card before, one name for two exercises) left the test green, which now has a run after a hold and two exercises of one name, and reddens for both. Last, 13 for what the code review found (the four screens' text, minutes rounded up at 70 seconds, the default type, `time_secs` written again, an own exercise known by its key alone, a stored row without a type): all caught.
