---
bug_id: 6d2f94
date: 2026-12-26
batch: template-rest
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  A template's bench press rests 60 seconds where the library says 90, a swap made on a template day is gone after a restart, and editing a template after a restart takes it off the calendar (OI-771).
concept: The restore writes only what the app sends to the cloud.
sot_registry_entry: workout_templates
writers:
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreWorkoutTemplates", line: 2181 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreScheduledWorkouts", line: 2695 }
  - { file: lib/features/train/screens/template_builder_screen.dart, method: "_saveTemplate", line: 385 }
readers:
  - { file: lib/features/train/screens/template_builder_screen.dart, method_or_widget: "initState (assigned_days)", line: 69 }
  - { file: lib/core/services/template_service.dart, method_or_widget: "_normalizeExercises (60 where the rest is missing)", line: 434 }
hive_key_prefix: "workoutBox tmpl_, schedule_"
hive_key_formula: "unchanged; schedule rows get template_mark"
sync_methods: [syncWorkoutData]
restore_methods: [_restoreWorkoutTemplates, _restoreScheduledWorkouts]
cloud_table: template_exercises
cloud_columns: [exercise_name, order_index, prescribed_sets, prescribed_reps, logging_type]
contract_test_path: test/sync/template_day_survives_a_restart_test.dart
related_bugs: [9d4e1b, 9e2c1a]
recurrence: >
  The class of 9d4e1b (a field that lives on the phone is dropped by the next template restore); there the field was removed, here it is needed. 9e2c1a brought the mapping of a template day into the restore.
ist_handling: "none new; plannedDatesOf and datesForSave walk the same local dates as before."
cross_account_guard: "unchanged: the account is looked at between the steps of a reload (restoreAbortedFor), not inside one; neither restore has a check of its own."
provider_invalidations: "unchanged."
telemetry_op_types: none
forbidden_patterns_checked: >
  No second copy of the exercise lookup: ExerciseRepository.firstExactNameWhere. No guess of a rest time: an exercise nobody knows has none, as before.
proposed_fix: >
  The phone's row is the base, the cloud's fields go over it; a mark on the day says whether the template changed elsewhere; the Builder plans single dates again.
regression_test_planned: >
  test/sync/template_day_survives_a_restart_test.dart, test/train/template_builder_single_dates_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sync_workout.dart, template_exercise_rows.dart, template_service.dart, template_builder_screen.dart, sync_flags.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the real restore over real boxes, twice in a row." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "live information_schema: template_exercises still has rest_seconds although migration 067 drops it (OI-732); the app has not sent it since then, and no column exists for a superset." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the push of a template sends the same four fields (templateExerciseToCloud); the week rows with a template day carry the mark and the filled fields, and a template whose fields were filled goes too, once each at the first start; a day taken off is sent as a rest day." }
impact_analysis: >
  Whoever trains with a template of their own rests as long as the exercise asks, and what they changed on a day stays. A day that lost its rest in a restore gets the library's at the next start; one that was planned from such a template holds a written 60 and keeps it until it is planned again.
---

# A template forgets its rest at a start

See the front matter and `docs/plans/template-rest.md`.

## Breaks

Twenty breaks; without a break the two test files are green (16 tests). Three stayed green at first (the sets in the mark, the unsent change, the switch); the test asks for them now.

| Broken | Tests red |
|---|---|
| the phone's row is not looked at | 2 |
| no rest from the library | 4 |
| no own exercises | 1 |
| sets of the phone win | 2 |
| the mark leaves the sets out | 1 |
| the template forgets its days | 1 |
| no count of exercises | 1 |
| any day keeps its list | 1 |
| a change of another phone never lands | 1 |
| a day without a mark is overwritten | 1 |
| a done day is overwritten | 1 |
| an unsent change is overwritten | 1 |
| an unsent change gets the mark | 1 |
| a kept day is not completed | 1 |
| single dates are wiped | 2 |
| a day taken away stays | 1 |
| no empty list of days | 2 |
| the switch does nothing | 1 |
| the days of the week are not planned | 1 |
| the days take their mark late, not at the reload's fetch | 2 (one in `unsent_pushes_writer_to_reader_test.dart`) |

The last one was found by the wider run: the reload reads the cloud once and writes the days much later, so a change sent in between looked older than the cloud's copy. The days now get the mark the templates get.

After the first plan review, twelve more (26 green tests in the two files without a break):

| Broken | Tests red |
|---|---|
| type and equipment are not filled | 1 |
| the mark leaves the reps out | 1 |
| an empty day keeps its empty list | 1 |
| days after the end of the plan | 1 |
| each exercise is searched every time | 1 |
| an empty cloud template empties the phone | 1 |
| an empty cloud template gives a mark | 1 |
| a planned day has no mark | 1 |
| a day taken off is deleted | 2 |
| dates beyond four weeks are dropped | 1 |
| the push forgets the exercise's defaults | 1 |
| names are compared as written | 1 |

A thirteenth reddened nothing: the day's own question for an empty cloud template said what the mapping under it does already. It is taken out.

After the second plan review, seven more (30 green tests in the two files without a break):

| Broken | Tests red |
|---|---|
| the rest day counts Monday as 1 | 1 |
| a moved day is planned again | 1 |
| the last of two rows of one name wins | 1 |
| the library before the own exercise | 1 |
| the community before the library | 1 |
| an exercise without a name is looked for | 1 |
| a single date answers for the picked days | 1 |

After the code review, thirteen more (38 green tests in the two files without a break), each one test red: a dropped day is planned again; a moved day of the week is planned again; a day picked anew stays off; a save takes the day off first; the rest day of a held week has no stamps; a deleted template goes at once, in the restore of the templates and in that of the days; it is not taken off at all; the mark leaves the type out; the mark has the name as written; a day by the cloud's id is another day; one field is enough; the push names the old exercise. The two on "at once" stayed green at first: the test had switched the push off, and with it the count of unsent writes.
