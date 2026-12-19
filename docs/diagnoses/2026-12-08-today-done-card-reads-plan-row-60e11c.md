---
bug_id: 60e11c
date: 2026-12-08
batch: oi287-swap-allowance-read (founder web observations 2026-12-08, obs 3, 4, 5)
status: fixed
blast_radius: platform
symptom: >-
  The founder finished today's Legs workout (45 minutes, 3 exercises logged of 6 planned). The Home Today card read "0 MIN · 6 EX", the Train DONE row read 6 EX,
  and on the narrow web layout the VIEW CARD button was cut to "VIE…". Live: workout_logs.duration_seconds = 2727, three live workout_log_exercises rows.
concept: done_day_numbers
sot_registry_entry: done_day_numbers (new)
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "markCompleted (duration on wlog_<date> only; the schedule row gets status, completed_at_ms, completed_via)", line: 618 }
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise (exlog_* rows + exercise_log_index_<date>)", line: 150 }
readers:
  - { file: lib/features/home/screens/home_screen.dart, method_or_widget: "_buildTodayRow completed branch (read schedule['duration_seconds'] and the plan row's exercises.length)", line: 889 }
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "WorkoutDayData.exerciseCount (the plan row's count)", line: 309 }
  - { file: lib/features/home/widgets/today_workout_card.dart, method_or_widget: "_HeroCta done state (VIEW CARD button with ellipsis)", line: 347 }
hive_key_prefix: wlog_
hive_key_formula: "workoutBox['wlog_<IST date>']['duration_seconds']; workoutBox['exercise_log_index_<IST date>'] -> exlog_* rows"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/today_card_done_numbers_behavioral_test.dart
ist_handling:
  - { file: lib/features/train/services/logged_exercise_count.dart, line: 24, fn: "loggedExerciseCountForYmd (pastWeekDateTime: UTC noon names the same IST day in every zone)" }
  - { file: lib/features/home/screens/home_screen.dart, line: 892, fn: "_buildTodayRow (the row's IST date, else istTodayStr())" }
provider_invalidations: "None added: Home reads in _buildTodayRow, which watches todayWorkoutProvider; Train in currentPlanProvider. Both are already invalidated by completion, the edit sheet (edit_workout_log_sheet.dart:157-160), invalidateWorkoutSurfaces and restore; a delete is tested end to end."
telemetry_op_types:
  success: []
  failure: [logged_count_failed]
cross_account_guard: "n/a: reads of the open session's workoutBox only."
forbidden_patterns_checked:
  - { pattern: "schedule?['duration_seconds']", absent: true, scope: "lib/features/home/screens/home_screen.dart" }
  - { pattern: "DateTime.parse", absent: true, scope: "lib/features/train/services/logged_exercise_count.dart" }
proposed_fix: >-
  Writer/reader drift (class 2.1): since A-13 moved completion to WorkoutWriteService.markCompleted, the duration lives on wlog_<date> only; the legacy writer that put
  duration_seconds on the schedule row (WorkoutScheduleWriteService.markCompleted) has no caller, so the card's minutes were 0 for every live completion. Founder
  decisions (chat 2026-12-08): show what was done; DONE itself opens the card with a short VIEW CARD line under it. One rule (lib/core/utils/done_day_numbers.dart):
  minutes from the workout log (none recorded = no minutes), count = the workout card's own list (WorkoutReceiptData.fromExerciseLogs, so Home, Train and the
  sheet agree), the plan count only when nothing was logged. Train: WorkoutDayData.exerciseCountFallback generalised to loggedExerciseCount, read only for a
  date that holds logs (one key scan per build) and a completed row. The meta row is a Wrap.
regression_test_planned:
  - test/contracts/today_card_done_numbers_behavioral_test.dart (real writers: 45 MIN / 3 EX, tap completion, delete, duplicate name, dangling index, two neighbouring days, a malformed row; Home branch source pins)
  - test/widgets/today_workout_card_view_card_button_test.dart (DONE taps open the card, the line never cut at 400/340/300 px, one semantics button, the four meta-row shapes, a planned day unchanged)
  - test/contracts/train_past_week_in_place_behavioral_test.dart (current phase: done row counts logs, follows a delete, no-logs done row, unreadable logs; past list counts)
  - test/contracts/past_week_days_pure_test.dart (pastDayView keeps the count for a completed row; pastDayWantsLoggedCount)
  - test/core/done_day_numbers_test.dart
  MUTATION PROOF (self-attested; runner in the session scratchpad, match count asserted, file restored): 13 mutants, all reddened after two test additions: the getter ignoring
  done, the catch narrowed, DateTime.parse (under TZ=Asia/Tokyo 5 tests; under IST it first SURVIVED, now a source pin), duration read off the schedule row, pastDayView dropping
  the done count, the count read for every row, the logDates guard dropped (first SURVIVED, now a no-logs done row case), minutes always printed, the chip not tappable, the
  semantics action dropped, the line always drawn, the meta row back to a Row.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "files above; flutter analyze --no-fatal-infos clean of warnings and errors." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the contract test writes through markCompleted/logExercise/deleteLog and reads the real rows: no duration_seconds on the schedule row." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2026-12-08: workout_logs LEGS duration_seconds 2727; workout_log_exercises 3 live rows (Barbell Back Squat, Leg Extension, Hanging Leg Raise)." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "display only; no cloud read or write changed." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No function for this part." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
related_bugs:
  - e2a917  # the VIEW CARD pill wrapping (2026-09-14): its ellipsis fix is what read "VIE..." on web; the button is gone now
  - 280c4d  # markCompleted as the one completion writer (the move that left the schedule-row duration reader stranded)
recurrence: >
  Recurrence of the writer/reader drift class (2.1): the reader kept a key the old writer wrote after the A-13 move to WorkoutWriteService.markCompleted. Not a
  regression of a fixed bug: the card's minutes were never read from the new writer's row.
impact_analysis: >-
  A done day's card shows the workout log's minutes and the logged count everywhere (Home, Train current and past lists). A one-tap completion shows the plan
  count and no minutes. A done day whose logs the receipt cannot read shows the plan count and logs logged_count_failed once. Reaches users with the next web deploy / APK.
---

# Home done card read the plan row (60e11c)

## Root cause
`home_screen.dart` read `schedule['duration_seconds']`, which no live completion door writes (the canonical `markCompleted` writes the duration on `wlog_<date>`),
and the plan row's exercise list for the count. Train's DONE row counted the plan too. The VIEW CARD button shared a row with the DONE chip in a half-width card.

## Fix
`doneDayNumbers` (one rule), `loggedExerciseCountForYmd` (the receipt's own list), the card's DONE chip as the button. See `lib/features/home/CLAUDE.md`
"Today's Workout Card — Completed State" and `lib/features/train/CLAUDE.md` `past_week_in_place`.
