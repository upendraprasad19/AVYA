---
bug_id: 9c4e7a
date: 2026-12-22
batch: athlete-state AS5a-0 (the LAST line refresh, split out of AS5a by plan-review round 1)
status: fixed
blast_radius: feature
related_bugs: [e2a418, c4055a, a2d9f4]
recurrence: "Recurrence of the class 'a provider a writer forgets to refresh' (OI-370, diagnose e2a418: a coach chat log left Train stale; that fix added lastPerformanceProvider to the coach paths' helper invalidateWorkoutSurfaces but not to the in-app copies of the batch, OI-376). Applied the known-good fix: the writers invalidate it, and the provider watches the auth token (c4055a, a2d9f4) and the restore tick, as the Home chips do. No earlier diagnose doc names lastPerformanceProvider's own missing watches."
symptom: |
  Found by the AS5a fact map (reading), never reported from a phone. The Train LAST line, its OVERLOAD hint and the set prefill read lastPerformanceProvider, a plain Provider.family that watched nothing and was invalidated only by the coach paths. So, by the code: (1) after a workout finished in the app, a day card's LAST and the next session's prefill kept the session before it until a restart; (2) a save in the edit-workout-log sheet did not move LAST; (3) after an account change in the same app run, LAST could show the previous account's weights (the cached family entry survives the token change); (4) signed out, a rebuild read a closed box; (5) after a restore, LAST kept the pre-restore row. Each case is a red test on the old code.
concept: workout_surface_invalidation
sot_registry_entry: workout_surface_invalidation
writers:
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "ActiveWorkoutNotifier._persistCompletion: its finally invalidated allExercisePRsProvider only; the rows are written by _persistCompletionWrites through WorkoutWriteService.logExercise", line: 2611 }
  - { file: lib/features/train/widgets/edit_workout_log_sheet.dart, method_or_widget: "_EditWorkoutLogSheetState save batch (hand-written copy, OI-376): five invalidations, no lastPerformanceProvider", line: 159 }
  - { file: lib/features/train/providers/workout_surface_invalidation.dart, method_or_widget: "invalidateWorkoutSurfaces (the coach paths): already invalidates it, unchanged", line: 23 }
readers:
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "lastPerformanceProvider (watched nothing)", line: 146 }
  - { file: lib/features/train/screens/active_workout/exercise_last_try_lines.dart, method_or_widget: "ExerciseLastTryLines (LAST / TRY)", line: 54 }
  - { file: lib/features/train/screens/active_workout/overload_indicator.dart, method_or_widget: "OverloadIndicator", line: 24 }
  - { file: lib/features/train/screens/active_workout/exercise_card.dart, method_or_widget: "_initControllers prefill (ref.read at mount)", line: 279 }
  - { file: lib/features/train/widgets/expandable_day_card.dart, method_or_widget: "expanded day card LAST", line: 219 }
hive_key_prefix: "exlog_"
hive_key_formula: "exlog_ + date + id (WorkoutWriteService.exlogKey); read through WorkoutReadService.logsForExercise(exactNameOnly: true)"
sync_methods: []
restore_methods: [restoreFromCloud, restoreLightweightAlways]
cloud_table: exercise_logs
cloud_columns: []
contract_test_path: test/contracts/last_performance_refresh_behavioral_test.dart
ist_handling: []
provider_invalidations:
  - { provider: lastPerformanceProvider, invalidated_by: "_persistCompletion finally (own try); edit sheet batch; invalidateWorkoutSurfaces (unchanged)" }
telemetry_op_types:
  success: []
  failure: [persist_completion_last_invalidate, persist_completion_last_snapshot]
cross_account_guard: "lastPerformanceProvider watches authUserIdTokenProvider: an account change rebuilds every cached lift, and '<anon>' returns the empty LastPerformanceData before any box read."
forbidden_patterns_checked:
  - { pattern: "a workout writer that invalidates allExercisePRsProvider but not lastPerformanceProvider", absent: true, scope: "lib/features/train/providers/train_provider.dart, lib/features/train/widgets/edit_workout_log_sheet.dart" }
proposed_fix: |
  Four lines, no switch (a bug fix). (1) lastPerformanceProvider watches authUserIdTokenProvider and returns the empty data on '<anon>' without reading the box. (2) It watches restoreCompletedTickProvider. (3) _persistCompletion's finally invalidates it in its own try next to allExercisePRsProvider, so a failed mark after the rows were written still refreshes it, and a disposed notifier's throw is reported (persist_completion_last_invalidate) and never replaces the original exception. (4) The edit sheet adds it to its batch. (5, code review) REVIEW WORKOUT keeps comparing with the session before: `_persistCompletion` keeps each exercise's pre-save LAST once in `ActiveWorkoutData.lastBeforeSave`, and the active-workout readers (LAST/TRY lines, the arrow, the prefill) read `sessionLastPerformanceProvider`, which returns that copy when present. Not routed through invalidateWorkoutSurfaces: unifying the copies is OI-376's own work (a dated line added there). LAST means the latest SAVED session, today's included once saved: in the app no exercise row is written before FINISH. The one place a saved session shows its own cards again is REVIEW WORKOUT (reopenWorkout, isSaved true), which compares with the session before (5).
regression_test_planned: |
  test/contracts/last_performance_refresh_behavioral_test.dart (real Hive): T1 a workout finished in the app moves LAST 55 to 60; T1b a mark that fails after the rows were written (debugBeforeMarkGate completed with an error) still moves LAST to 62.5; T3 another account sees its own 40, not 55; T4 signed out, empty and nothing throws; T5 a newer row plus bumpRestoreCompleted moves LAST to 65. test/features/train/edit_sheet_last_performance_refresh_test.dart: T2 SAVE CHANGES 60 to 70 moves LAST. test/contracts/signed_out_provider_rebuild_behavioral_test.dart: a new case lastPerformanceProvider('Deadlift') through the three sign-out windows, and train_provider.dart's token-watch count 6 to 7. T6 (code review) REVIEW WORKOUT after completeWorkout + reopenWorkout: lastPerformanceProvider 60, sessionLastPerformanceProvider 55, also after a tick bump; T7 a failed save keeps 55, and the retry too; T8 no active-workout file reads the plain provider (3 session reads). All six first tests were red on the old code for the expected reason (Actual 55.0 / 60.0; hasData true).
mutation_proof: |
  Rule 21: five mutants, each confirmed applied by grep -c, files restored from a scratch copy and compared byte-identical after. M1 token watch to ref.read: T3 and T4 red. M2 the '<anon>' return removed: T4 red. M3 the tick watch removed: T5 red. M4 the finally invalidation removed: T1 and T1b red. M5 the edit-sheet invalidation removed: T2 red. Code-review part, four more: N1 no snapshot: T6, T7 red; N2 the once-guard removed: T7 red; N3 the session provider ignores the copy: T6, T7 red; N4 the arrow back on the plain provider: T8 red. Second review pass (the copy fills only names it lacks; tests T6b cold cache, T7b a lift added after a failed save, T9 the next session starts empty), four more: P1 the old once-guard: T7b red; P2 every name overwritten: T7, T7b red; P3 startWorkout carries the copy: T9 red; P4 the copy taken after the writes: T6b, T7, T7b red.
impact_analysis: |
  Every reader of the provider now rebuilds after an in-app finish, an edit-sheet save, an account change and a tick bump: one box scan per lift on screen, rare. The tick's other bumpers (day rollover, streak settle, phase advance) can fire during a workout: LAST, TRY and the arrow move only if a row changed, and the prefill does not move (read at mount). The prefill of a card already drawn does not move (ref.read at mount), as before. Limit, filed as OI-728: the launch restore on a device with NO local workout history (_restoreIfNeeded calls restoreFromCloud, which writes exercise rows) bumps no tick, so a lift whose LAST was read before it finished stays empty until a refresh; restoreLightweightAlways writes no exercise rows, and the restoring screen's restore bumps the tick. Closing it needs sync_service.dart, a file of the other session's programme.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "train_provider.dart (provider watches + finally invalidation), edit_workout_log_sheet.dart (batch line); 11 new tests green, 338 tests of the provider's existing readers green." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "Real-Hive contract tests write exlog rows through WorkoutWriteService and read them back through the provider; no row shape changes." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "Not involved." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "Read: the restore paths write exlog rows and bump no tick except through the restoring screen's heal, which bumps it through DayRolloverObserver.reckonAndNotifyAfterRestore; the one exception is a launch restoreFromCloud on a device with no workout history (OI-728); no push or restore change here." }
---

# The LAST line never refreshed after an in-app workout

`lastPerformanceProvider` watched nothing and only the coach paths invalidated it. A workout finished in the app, an edit-sheet save, an account change, a sign-out and a restore all left it on the old value until a restart.

Now the two in-app writers invalidate it (the finish in its `finally`, so a failed mark after the rows still refreshes it), and the provider follows the auth token and the restore tick. The launch restore on a device with no workout history does not bump that tick yet: OI-728. REVIEW WORKOUT keeps comparing with the session before (the code review).
