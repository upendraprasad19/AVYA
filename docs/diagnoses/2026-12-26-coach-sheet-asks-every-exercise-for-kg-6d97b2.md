---
bug_id: 6d97b2
date: 2026-12-26
batch: coach-sheet-as-train
tier: l_fix
status: fixed
blast_radius: account
symptom: >
  The coach's Log workout sheet asks every planned exercise for reps and kg. A run or a carry cannot be given its minutes or its distance (OI-697), and a day with one bodyweight exercise keeps LOG WORKOUT grey, without a word, until somebody types a 0 for the weight of a push-up. Found by reading while the sheet's boxes were built; nobody has reported it.
concept: Coach and app ask one thing (rule 25), OI-697. The number boxes of a planned exercise, in Train's card and in the coach's sheet.
sot_registry_entry: train_number_field_bounds
writers:
  - { file: lib/features/ai_coach/widgets/log_workout_sheet.dart, method: "_ExerciseCapture.payload: the log_set intent of a row", line: 184 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_executeLogSet: the intent into WorkoutWriteService.logExercise, with the type hint for a name the library does not know", line: 380 }
readers:
  - { file: lib/features/ai_coach/widgets/log_workout_sheet.dart, method_or_widget: "_ExerciseCapture.boxes / isComplete: which boxes a row has and whether it can be confirmed", line: 102 }
  - { file: lib/features/train/widgets/set_input_row.dart, method_or_widget: "SetInputRow._buildInputs: the boxes Train shows for each type (unchanged; the test compares with it)", line: 167 }
hive_key_prefix: exlog_
hive_key_formula: "exlog_<date>_<hash of the name> (WorkoutWriteService.exlogKey), unchanged"
sync_methods: [syncWorkoutData]
restore_methods: []
cloud_table: workout_log_exercises
cloud_columns: [duration_seconds, distance_km, reps, weight_kg, logging_type]
contract_test_path: test/ai_coach/log_workout_sheet_boxes_test.dart
related_bugs: [b5a693, d4f604, 7b3d9e, e8f4a3]
recurrence: >
  The same class as b5a693 (the coach's doors dropped a time and a distance): that fix gave log_set its two keys and the sheet a box for seconds, and filed the rest as OI-697. Known-good shape used again: the boxes follow the type Train goes by, through the payload keys of b5a693. The grey button is older (e8f4a3 made every one of the three boxes a must) and was in no issue.
ist_handling: "unchanged: today's schedule row and the payload's date come from istDateStr(nowWall())."
cross_account_guard: "unchanged: the sheet reads the session's own workoutBox, the store goes through ToolDispatcher and WorkoutWriteService."
provider_invalidations: "unchanged (the dispatcher's own after a log)."
telemetry_op_types: none.
forbidden_patterns_checked: >
  No box is opened anew, no direct Hive write, no second copy of a bound: minutes go through cardioMinutesToSeconds, every value through logSetBoundsError and logSetTypeFieldError, the text of a time and a distance through cardio_format.dart; the sheet's summary is the card's own line. The model's tool schema has no loggingTypeHint key and the dispatcher takes the one word 'cardio' and only beside a duration without a distance.
proposed_fix: >
  A row has a type (the library's, else the plan row's, else weight and reps) and the boxes of that type; what Train lets be blank may be blank; the payload carries durationSeconds and distanceKm as b5a693 defined them, and for a run of an own exercise the word cardio, which the store would otherwise take for a timed hold. The confirm card (logSetCardSummary) words the three things the sheet can send now: no "0.0kg" for a push-up, metres for a short carry (it read "0.0 km"), a time to the second.
regression_test_planned: >
  test/ai_coach/log_workout_sheet_boxes_test.dart: eight behavioural tests from the opened sheet to the stored row; test/ai_coach/log_set_card_summary_test.dart for the card's line. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "log_workout_sheet.dart, tool_dispatcher.dart, tool_confirm_card.dart, cardio_format.dart; dart analyze without an error or a warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test runs the intent through ToolDispatcher and WorkoutWriteService and reads the exlog_ row back: type, seconds, km, reps, weight." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column changes; the columns are filled by the push of b5a693 and OI-389." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no stored row is changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server code." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the stored row has the shape Train's own log has for the type (its source is ai_coach, as for every coach log), so the push and the restore see nothing new." }
impact_analysis: >
  Everybody who logs through the coach's sheet: 239 of the library's 872 exercises have no weight, 15 are a run or a distance. After the fix such a day is one tap when the plan's numbers fit.
---

# The coach's sheet asked every exercise for a weight

See the front matter and `docs/plans/coach-sheet-as-train.md`.

**Breaks, each applied alone in a copy, checked to have applied, and put back: 44, all caught** by the five test files that open the sheet, read the card's line or run the intent: the type taken from the plan or the library left out; each type with a box too many, too few, or with the boxes of another; a box that may be blank and must not, and the other way round; a 0, a blank box, no number of sets; the bounds without the time, the distance, or with reps of 0; the minutes' own sentence missing or given to a hold; minutes read as whole numbers; each key of the payload left out or sent for the wrong row; plan text in a time box; every part of the line on the card; the dispatcher deaf to the word, or taking it for a hold. Three stayed green on the first run, a typed 0 km, a blank SETS box and exactly one minute: each has its assertion now. After the answers to the first plan review 20 more ran on GitHub: 19 caught; the twentieth, a box between two others drawn 24 wide, stayed green, and the width has its assertion now (that break was run again). The second plan review named eight more it expected to stay green: five have an assertion now (a distance to the metre above 1 km, a rest of one second, the digits of SETS, Done on the last row only, a double tap). Three stay without one: the boxes given back when the sheet closes, the type when no box of the phone can be read, and the second look at the bounds behind a button that is grey by then.
