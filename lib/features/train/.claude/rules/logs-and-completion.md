---
paths:
  - "providers/train_provider.dart"
  - "providers/workout_surface_invalidation.dart"
  - "repositories/workout_repository.dart"
  - "screens/train/exercise_preview_sheet.dart"
  - "screens/train/expanded_exercises.dart"
  - "screens/train/planned_expansion.dart"
  - "screens/train/screen.dart"
  - "screens/train/week_rows.dart"
  - "services/chat_logged_exercises.dart"
  - "services/coach_day_completion.dart"
  - "services/exercise_pr_flags.dart"
  - "services/exercise_pr_series.dart"
  - "services/logged_exercise_count.dart"
  - "services/workout_completion_bookkeeping.dart"
  - "utils/exercise_log_detail.dart"
  - "widgets/edit_workout_log_sheet.dart"
  - "widgets/workout_receipt_card.dart"
---

# Exercise log rows, the read path and workout completion

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `exercise_logs_read_path` | `WorkoutWriteService.logExercise` | `workout_read_service.exerciseLogsForIstDate` (canonical READ). NOT every reader delegates here: `WorkoutRepository.getExerciseLogsForDate` (Train expanded row, edit sheet, receipt) is a duplicate reader, OI-377. A coach log refreshes Train through `invalidateWorkoutSurfaces` (`providers/workout_surface_invalidation.dart`, OI-370). Hive key: `WorkoutWriteService.exlogKey(date, exerciseName)` = `exlog_${istDateStr(date)}_${first 8 hex of UUID-v5(exerciseName)}` (H-16 — NOT the dead `hashCode` scheme). |
| `workout_completion_status` | `WorkoutWriteService.markCompleted` (the canonical completion writer — there is no `completeWorkout` method on `WorkoutWriteService`; `ActiveWorkoutNotifier.completeWorkout` in `train_provider` routes here). Also **auto-derived** from a coach `logSet` on a scheduled day via `tool_dispatcher._maybeCompleteScheduledDay → markCompleted` (replaces the removed `markWorkoutComplete` tool — ADR-0012). | `screens/train/screen.dart` completed-day expanded view + home Today's Workout Card. |
| `coach_day_completion_rule` (1b, OI-490, `24e630`) | `services/coach_day_completion.dart`: the pure `decideCoachDay` (RAW row via `rawScheduleRow`, never the display read) shared by every coach door, and the ONE tap path `CoachDayCompletion.completeOnTap` (doors `coachTap` / `trainTap`, `completed_via` `'tap'` / `'train_tap'`, today only). | `week_rows.dart` (IN PROGRESS chip on today's partial row; a counted rest-type row is DONE; a not-done rest row with logs shows LOGGED), `planned_expansion.dart` (LOGGED SO FAR + COMPLETE WORKOUT, gate `canCompleteOnTap`, hidden while today's Active Workout session is in progress), `exercise_preview_sheet.dart` (a not-done day's logs). Tests `coach_day_completion_behavioral_test.dart`, `train_logged_so_far_behavioral_test.dart`. |
| `workout_completion_bookkeeping` (OI-379, `0ebfcb`) | `services/workout_completion_bookkeeping.dart` `afterCompletion`: the ONE after-completion step (lifetime count once per day, healed up to completed days; daily + weekly streak; streak row; badges; rank), called by all four completion doors only after a successful `markCompleted` (`WriteResult.newlyCompleted`), with the owner captured as the door's first statement and re-checked after every await. It also resolves the day's `completion_prompt_<date>` (doors do not). Before the restore settles only the streak steps wait. A new door calls it and never writes these fields itself. | `total_workouts_done` readers (Profile, rank, badges via `completedWorkoutDayCount`). Behavioral: `workout_completion_bookkeeping_behavioral_test.dart`, `coach_completion_counts_behavioral_test.dart`. |
| `hive_field_name_exlog` | **TWO writers, DIFFERENT field subsets (d4e7c2).** `WorkoutWriteService.logExercise`: `exercise_name`, `set_number`, `reps_completed`, `weight_kg`, `volume_kg`, `logging_type`, `workout_log_id`, `sets[]` (each set may carry `distance_km`, OI-389), top-level `distance_km` (cardio/distance, only when the per-set sum > 0), sticky Hive-LOCAL `exercise_id` and `coach_logged` (1c; never pushed); `exercise_name` is the CANONICAL spelling (`storedExerciseNameFor`: the one library or own custom-exercise name equal under `exerciseNameKey`, raw; none or ambiguous = the caller's; no switch since 4e-i-b3-ii-b; OI-567, `b2b6c1`); no `is_pr` (4e-i-b3-ii-b) — **no top-level `duration_seconds`** (that is on `wlog_*`). The **restore** writer (`sync/sync_workout.dart`) emits `set_number` + **top-level `duration_seconds`**, never `sets_completed`, and `sets[]` ONLY when the `workout_log_sets` join is non-empty. | ⚠ **Never hand-roll the aggregate read — delegate to `WorkoutReadService.aggregateSetCount` / `aggregateDurationSeconds` / `hasAggregateSetCount`** (seven readers each got it wrong for restored rows; treat seven as a floor). Behavioral `exlog_aggregate_read_behavioral_test.dart`; gate `no_top_level_duration_seconds_reads_test.dart`. Best single set → `bestPerSetDuration`; total → `aggregateDurationSeconds`; km → `aggregateDistanceKm` (gate `no_top_level_distance_km_reads_test.dart`; SoT `cardio_duration_distance`). History: `docs/architecture/train-detail.md`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Rogue `exlog_*` key formula on restore | APK Test #16.1 — 3 restore-path writers used wrong hash formula; `ExlogKeyMigrator v8` rewrites them on next mount. Gate 17 source-grep test pins the canonical formula. | `feedback_writer_reader_field_drift_recurring.md` + `exlog_key_canonical_test.dart` |
