---
bug_id: f27c60
date: 2026-12-26
batch: records-one-unit
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  An exercise with rows in two units (an own one whose type was changed, or a name the app does not know, whose rows are typed by their numbers) compares kilos with reps: after 30 reps no lift under 30 kg is a record, and 30 reps beat 20 kg (OI-761). Found by the first plan review of one-type-per-exercise; nobody has reported it.
concept: Which rows of an exercise count for its record.
sot_registry_entry: exercise_personal_records
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise: a row with its logging_type and sets", line: 147 }
readers:
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "loadAllExercisePRs", line: 1035 }
  - { file: lib/features/train/services/exercise_pr_flags.dart, method_or_widget: "_PrFlagsRun.flagGroupSteps", line: 254 }
  - { file: supabase/functions/_shared/pr_value.ts, method_or_widget: "valueLogs, bestOf", line: 308 }
hive_key_prefix: exlog_
hive_key_formula: "unchanged"
sync_methods: [_syncExerciseLogs]
restore_methods: [restoreExerciseLogsForSyncDomain]
cloud_table: workout_log_exercises
cloud_columns: [logging_type, is_pr]
contract_test_path: test/contracts/pr_flag_one_rule_behavioral_test.dart
related_bugs: [7e3d5b, 4e1a7c]
recurrence: >
  The class of OI-389 (cardio in km and in seconds, 7e3d5b): two units compared as numbers. Known-good shape used again for the list and the chart: one unit per exercise. The marks compare within a unit.
ist_handling: "none: the day of a row is read as before (exercisePrDayOfRow)."
cross_account_guard: "unchanged: the same boxes."
provider_invalidations: "unchanged."
telemetry_op_types: none.
forbidden_patterns_checked: >
  No second copy of the rule: list and chart walk exercisePrRowsOf; the marks keep one ladder per unit and never ask for the listed unit; the server's port is pinned by one fixture. plan_generator.dart is untouched.
proposed_fix: >
  A mark compares with the rows in its own unit; the PR list, the chart and the server's best are in the unit of the exercise's latest dated row with a value; the coach's tools count a rise only between sessions with a load and say when units differ.
regression_test_planned: >
  test/train/exercise_pr_flags_earlier_best_test.dart, test/train/finish_pr_lines_test.dart, test/contracts/pr_flag_one_rule_behavioral_test.dart, test/contracts/exercise_pr_series_writer_to_reader_test.dart, test/contracts/server_pr_value_parity_test.dart, supabase/functions/_shared/pr_value_test.ts, getExerciseHistory_test.ts, getPRTimeline_test.ts. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "exercise_pr_series.dart, exercise_pr_flags.dart, workout_repository.dart; flutter analyze without a warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the tests restore or write rows into a real box and read list, chart and marks; no stored row changes." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "is_pr of an exercise with two units changes with the phone's next push." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: deferred, evidence: "the server's half is written and tested; ai-proxy gets it with its next deploy, with the founder's go; pr-detection and i-see-you-callout read each log's own value, which is unchanged. OI-761 stays open until then." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no schedule changes." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture of raw cloud rows, read by the app's restore and code and by the port." }
impact_analysis: >
  Exercises with rows in two units only. The list and the chart show their latest unit; the marks of both units stand.
---

# A record compared unlike units

See the front matter and `docs/plans/records-one-unit.md`.
## Breaks

Server, in a copy (`pr_value_test.ts` and the tests of both coach tools): 15. Six on the listed unit (the earliest day, the last row walked, the tie by name off, turned round or on every day, the day not kept), the best over all units, the note always, never, or over all history instead of the range, the note left out of either tool, the load of every session, a load of any type, the rise from the first session. All 15 reddened.

App, on GitHub, each alone (runs 51930734338 and 51932172034 list them): 17 (the rule of the listed unit, the list and the chart, one ladder for all units, only the first unit, a malformed row, the finish line without its unit). Each reddened at least one of the six test files.

After the second plan review: 3 on the server (the best weight over every session, the note over all history, the note naming the first unit) and 7 in the app (the count per unit, per name, of rows without a mark, of marks that raised nothing; the day of the coach's history across units), each caught.

After the code review: 5 in the app (the coach's recent record and day history by the order of the rows or by the last unit, the badge count per mark), each caught.
