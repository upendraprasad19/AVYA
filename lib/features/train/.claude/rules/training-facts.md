---
paths:
  - "providers/train_provider.dart"
  - "repositories/workout_repository.dart"
  - "services/chosen_training_days.dart"
  - "services/muscle_week_sets.dart"
  - "services/put_last_exercises.dart"
  - "services/session_changes.dart"
  - "services/session_length.dart"
  - "services/session_length_reader.dart"
  - "services/swapped_away.dart"
  - "services/swapped_away_reader.dart"
  - "services/training_days_mover.dart"
  - "services/training_days_proposal.dart"
  - "services/training_hour.dart"
  - "services/training_pattern.dart"
  - "services/usual_start.dart"
  - "services/usual_start_reader.dart"
  - "services/volume_step.dart"
  - "services/volume_step_accepts.dart"
  - "services/volume_step_reader.dart"
---

# Training hour, usual weekdays, chosen training days, session changes

## Single-source-of-truth contracts

**The training hour (AS1c1, OI-704, `c4d704`).** The hour a workout was completed at is read in IST by ONE rule, `istHourOfCompletion` / `recentCompletionHours` (`services/training_hour.dart`, pure: it imports the IST helpers only); `WorkoutRepository.getRecentWorkoutCompletionHours` is one call of it. The same file holds the usual training hour (`usualTrainingHour`) and the streak warning's rule. A new reader of a session's hour calls the rule, never `toLocal().hour`. Registry and limits: `docs/architecture/athlete-state.md`.

**The usual training weekdays (AS1c pattern, OI-719).** ONE pure rule, `trainingPattern` over `sessionDaysOf(rows)` (`services/training_pattern.dart`; it imports the day-key helpers and `FactConfidence` only): a session is a `workout_log` row's `date`, never its `completed_at`. Its readers are the Captain's Log (AS2b1, `captainsLogProvider`) and the training-days card (AS5b-2); a reader calls the rule and shows the weekdays only when the confidence is usable AND the list is not empty. No session length is learned: `duration_seconds` on a workout log has two meanings (OI-721).

**The chosen training days (AS5b-2).** The first plan, Edit Profile's reschedule, the automatic next phase, graduation, the coach's rebuild and a hold week ask `chosenTrainingDays(daysPerWeek)` (`services/chosen_training_days.dart`), never `preferred_training_days` itself: 0-based days, or null = lay it out as before. The choice comes from the training-days card: `TrainingDaysMover.move` (`services/training_days_mover.dart`) moves the coming weeks' rows one exchange at a time (SoT `training_days_move`), and only the answer `moved` is recorded. Not asked: onboarding and the sign-in bootstrapper (no choice can be read yet), the dev simulator. SoT `chosen_training_days`.

**Session changes (AS1c, OI-717).** What the user changed in an Active Workout session is stored as facts in `workoutBox['session_changes_<istdate>']` (shape and reads `services/session_changes.dart`, writer `WorkoutWriteService.recordSessionChanges`). `startWorkout` sets the session fields once (`sessionId`, `sessionStartedAt`, `plannedSnapshot` before the Red drop, `readinessDrop`) and each exercise's `plannedSlot`; every new `ActiveWorkoutData` field is carried by `copyWith` (the 1x/sec timer). `swapExercise` gives the incoming exercise the outgoing slot after both of its branches; `addExercise` clears it; every other `ExerciseData(` constructor leaves it null (scan `session_changes_walks_and_scans_test.dart`). The save collects each final entry inside the existing loop from the same read as the save, and records after a successful `markCompleted` and BEFORE `afterCompletion`, in its own try (event `session_changes_write_failed`). The loop still reads the live `state`: an account switch resets it and stops the loop. No screen reads the store; four suggestions read it: when the workouts begin (R1, dark: `recentStarts` in `services/usual_start_reader.dart`), workouts planned too long (AS5b-3: `phaseSessions` in `services/session_length_reader.dart`; `doneOfPlanned` in `session_changes.dart` is the one count of done sets, shared with the next), sets of a muscle not done (AS5c-2: `muscleDoneShort` in `services/volume_step_reader.dart`, accepts read by `acceptedVolumeSteps`, SoT `volume_step_accepts`) and the swap card (AS5c-1): `liftsSwappedAway` (`services/swapped_away_reader.dart`) finds the lifts swapped out on 3 days in 84 and more than twice as often as done, an accept is read by `putLastExercises` (`services/put_last_exercises.dart`, SoT `put_last_exercises`). Cloud copy (OI-718): `lib/core/services/CLAUDE.md` row `session_changes_store`.

**Sets a week per muscle (OI-793).** `services/muscle_week_sets.dart` `muscleWeekSetsOf`, pure: what was logged beside what the plan rows had, over the 7-day blocks of the last 28 days that have a plan with its exercises on this phone (three needed). Both sides over the same blocks, so a week off moves neither. Reader: the Progress Review's muscle section. Never held against `SessionBudget.weeklyBand`: a lighter phase is under it on purpose. Tests `test/profile/progress_review_sections_test.dart`.
