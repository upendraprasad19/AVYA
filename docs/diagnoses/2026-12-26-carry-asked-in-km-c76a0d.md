---
bug_id: c76a0d
date: 2026-12-26
batch: carry-in-metres
tier: l_fix
status: fixed
blast_radius: account
symptom: >
  A carry is planned in metres ("Farmers Carry, 40 meters") and its box asks for KM. The 40 a person reads and types is stored as 40 km, and nothing refuses it (OI-760). Found by the first plan review of coach-sheet-as-train; nobody has reported it.
concept: The unit of a set's distance box, the same in Train's card, the edit sheet and the coach's sheet.
sot_registry_entry: train_number_field_bounds
writers:
  - { file: lib/features/train/screens/active_workout/exercise_card.dart, method: "_valuesOf: the box's text into SetInputValues.distanceKm", line: 859 }
  - { file: lib/features/train/widgets/edit_workout_log_sheet.dart, method: "editSheetUpdatesFor: a changed box into distance_km", line: 1114 }
  - { file: lib/features/ai_coach/widgets/log_workout_sheet.dart, method: "_ExerciseCapture.payload: distanceKm of the log_set intent", line: 203 }
readers:
  - { file: lib/features/train/services/log_exercise_logic.dart, method_or_widget: "asksMetres / distanceBoxKm / validateSetInputs: the one unit rule and the checks over it", line: 202 }
  - { file: lib/features/train/widgets/set_input_row.dart, method_or_widget: "SetInputRow._buildInputs: the label and the digits of the box", line: 167 }
  - { file: lib/features/train/widgets/edit_workout_log_sheet.dart, method_or_widget: "EditLogSetRow.fromSetDetail: the stored km into the box", line: 806 }
hive_key_prefix: exlog_
hive_key_formula: "exlog_<date>_<hash of the name> (WorkoutWriteService.exlogKey), unchanged"
sync_methods: [syncWorkoutData]
restore_methods: []
cloud_table: workout_log_exercises
cloud_columns: [distance_km]
contract_test_path: test/contracts/edit_log_number_boxes_behavioral_test.dart
related_bugs: [6d97b2, 7e3d5b, 5c9e1a]
recurrence: >
  The same class as the cardio minutes (OI-389 D2, 7e3d5b): a box whose unit is not the stored one, read by several forms. Known-good shape used again: one parser that every form calls, the stored value kept for an untouched box (5c9e1a).
ist_handling: "none: no date is read or written."
cross_account_guard: "unchanged: no new read or write; the values go through the same services."
provider_invalidations: "unchanged."
telemetry_op_types: none.
forbidden_patterns_checked: >
  No second copy of the unit or of a bound: reading, filling and the bound's sentence follow asksMetres, the forms' labels and digits have the same case ('distance'); the bound stays logSetBoundsError; its number stands in three more sentences (metres), pinned to the constant by a test. No stored shape changes. plan_generator.dart is untouched.
proposed_fix: >
  A distance exercise is asked in whole metres in all three forms and stored as km as before; a plan written in km is said in metres on the screens.
regression_test_planned: >
  test/features/train/log_exercise/log_exercise_card_test.dart, test/features/train/log_exercise/log_exercise_logic_test.dart, test/features/train/edit_sheet_cardio_test.dart, test/contracts/edit_log_number_boxes_behavioral_test.dart, test/ai_coach/log_workout_sheet_boxes_test.dart. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the three forms, log_exercise_logic.dart, the screens that show a planned distance; flutter analyze without a warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the edit sheet and the coach's sheet are run to the stored exlog_ row: 1500 typed is 1.5 km, 40 typed is 0.04 km." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column changes; distance_km stays km." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no stored row is changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server code." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the stored value is km as before, so the push, the restore and the server's records read what they always read." }
impact_analysis: >
  Everybody with one of the library's seven distance exercises or an own one of that type. Rows stored before stay as they are.
---

# A carry was asked for in kilometres

See the front matter and `docs/plans/carry-in-metres.md`.

**Breaks on GitHub, each applied alone: 30.** 28 reddened a test at once: the rule off or on for a run; no division; rounding down; a 0 shown; each label, each number of digits, each conversion and each refill of the three forms; the planned text on each screen; the coach's sentence. Two stayed green and have their assertion now, run again and red: the older card's bound read in km (its test typed 40), and the digits of the edit sheet's box for an old row. The first plan review named four more; three had no test: the number in the metres sentences, a decimal typed into the coach's box, five digits per set in the edit sheet.

**After the second plan review.** The same exercise picked again as another type rebuilds the card's boxes: a "2" typed as km was read as 2 metres. The coach's template card and the chat's draft card say a distance as Train does. A km anywhere in the text is converted, a speed is not; a bare number of a carry is "12 m". Its seven breaks that no test noticed have a test each; they and nine for the new parts run on GitHub, each alone.

After the code review: 8 more on GitHub (the edit sheet divides a run too; a number cut in two; a speed; "per side"; "2 to 3"; the bare number on the template card), each caught.
