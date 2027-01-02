---
bug_id: e41d80
date: 2026-12-26
batch: swap-by-type
tier: l_fix
status: fixed
blast_radius: account
symptom: >
  A plank of 45 seconds swapped for a push-up becomes 45 push-ups, ten push-ups a hold of 10 seconds, four sets of a press four runs (OI-762). Found by the first plan review of one-type-per-exercise; nobody has reported it.
concept: A swapped-in exercise's sets and reps, on a planned day and in a running workout.
sot_registry_entry: session_set_budget
writers:
  - { file: lib/core/services/swap_service.dart, method: "SwapService.swapExerciseInDay: the replacement row", line: 918 }
  - { file: lib/features/train/providers/train_provider.dart, method: "SwapExerciseData.inSlotOf: the picked exercise in the session's slot", line: 478 }
readers:
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "_parseExerciseMaps: a day's row into the session's ExerciseData", line: 611 }
hive_key_prefix: schedule_
hive_key_formula: "schedule_<date>, unchanged"
sync_methods: [syncWorkoutData]
restore_methods: []
cloud_table: workout_schedule
cloud_columns: [exercises]
contract_test_path: test/contracts/swap_brings_its_own_numbers_behavioral_test.dart
related_bugs: [b41e9d]
recurrence: >
  Third part of one class: a swap copied the slot's fields without asking whether they fit. First the type (September 2026, test swap_exercise_logging_type_behavioral_test.dart), then the rest (OI-456, swap_exercise_rest_follows_incoming_archetype_test.dart), now sets and reps. Known-good shape used again: ask the incoming exercise's own type.
ist_handling: "none: the date is the caller's, as before."
cross_account_guard: "unchanged: the same boxes and the same write service."
provider_invalidations: "unchanged."
telemetry_op_types: none.
forbidden_patterns_checked: >
  plan_generator.dart is untouched. A hold's text is read by SessionBudget.timedItemSeconds, no second parser. The widget reads no box: the picker's row comes with the pick.
proposed_fix: >
  When the two exercises are counted in different things, the reps and the rest come from the new exercise; otherwise the slot keeps them. The sets stay the plan's, but a run is one.
regression_test_planned: >
  test/contracts/swap_brings_its_own_numbers_behavioral_test.dart. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "swap_service.dart, train_provider.dart, swap_sheets.dart, exercise_swap_sheet.dart; flutter analyze without a warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test swaps on a stored schedule_ row with the real library and reads it back." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no stored row is changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server code: the coach's swap is carried out on the phone." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the row has the same keys and kinds of value as before." }
impact_analysis: >
  Swaps between two kinds of exercise only. Days swapped before stay as they are.
---

# A swap kept another measure's numbers

See the front matter and `docs/plans/swap-by-type.md`.

**Breaks on GitHub, each applied alone**; every one reddened at least one test.

- Before the reviews: 25. After the first review (d8c783b1b): 26 on the sets of the plan, the run, the rest of 0, the slot's type, the new exercise's door and planned against done.
- After the second: 16 on what counts as a run (without km, without cardio, upper case, no space), the rest of a planned day (always the slot's, never the slot's), the superset, rounds in minutes, the slot's reps left out at each door, a row without a type (caught after its example was sharpened), the re-opened walk.
- After the code review: 14 on the measures (km and metres, rounds and holds, the limit of two minutes), one-set exercises in both directions, the sets of three runs, a row without a type, a re-opened press for a walk.
