---
paths:
  - "services/log_exercise_logic.dart"
  - "widgets/edit_workout_log_sheet.dart"
  - "widgets/workout_receipt_card.dart"
  - "widgets/workout_receipt_sheet.dart"
---

# Workout receipt, its sheet and the edit log sheet

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `workout_receipt_rendering` | `WorkoutWriteService.logExercise` (stamps `workout_log_id` on every `exlog_*` row — Test #12 / Task A-3) | `workout_receipt_card.dart` `WorkoutReceiptData.fromExerciseLogs` (dedupes by name, sums sets, max weight, scopes by `workout_log_id`; resolves the PHASE label via `WorkoutScheduleReadService.phaseForDate(date)` — Obs 1 6f1a2c, was a hardcoded `phase = 1`). |
| `workout_log_edit_surface` | `edit_workout_log_sheet.dart` `save` — rewrites Hive row in place through `WorkoutWriteService.editLog`, recomputes `volume_kg` (no PR flag is stored; PRs are the app's PR rule over the rows, OI-538 4e-i-b3-ii-b), invalidates full provider batch (through a container captured before its first await, so a sheet dismissed mid-save still refreshes; OI-538 4e-i-b2a-i), fires `syncWorkoutData()` + `pushSnapshot()` | 4 entry points: receipt sheet Edit button, Home View Card, calendar day detail, Train expanded view. The bin on a row deletes that logged exercise (`WorkoutWriteService.deleteLog`, no undo, web check O7); the day's done mark is not touched; no delete while SAVE runs and no SAVE while one runs. The coach has no delete tool: it sends the user here. |
| `edit_log_number_boxes` (number-field 3c-2c, `5c9e1a`) | `edit_workout_log_sheet.dart`: every number box is `WardNumberInput` (per set KG/load 4.2, REPS 2.0, s 5.0, min 3.2, km 3.2, or whole metres 6.0 for a `distance` exercise, OI-760; aggregate Sets 2.0, Total Reps 4.0), Next along a row, Done on its last box; weight and km prefill with `editLogDecimalPrefill` (2 decimals, never "0" for a positive value). Each box keeps its opening text and stored value (`EditLogSetRow.initial` / `stored`, `EditLogExerciseRow.aggregateInitial` / `aggregateStored`). | `editSheetUpdatesFor`: an UNCHANGED box writes its stored value (a 22.679 kg shown as 22.68 survives); a CHANGED box is `parseNumberInput` (blank = 0). Refusals, first wins: `minutes_format`, `number_unreadable`, `reps_above_max` (`repsAboveCeiling`, the live rule's upper half, shared with `validateSetInputs`), `weight_above_max` (a CHANGED weight box above 500 kg, per set or on an aggregate row, `weightAboveCeiling`, OI-604), `sets_above_max` (a CHANGED aggregate Sets box above 20); copy in `set_log_copy.dart` (reps sentence passed in). An untouched legacy value never blocks a save. Tests `test/contracts/edit_log_number_boxes_behavioral_test.dart`, `test/features/train/edit_sheet_number_boxes_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Receipt shows wrong exercises after a multi-session day | `WorkoutReceiptData.fromExerciseLogs` filters by `workout_log_id` when present. Legacy rows (no `workout_log_id`) always pass through. APK Test #16.1 / Agent A added `workoutBox 'date == dateKey'` fallback for rogue-restore writers. | `workout_receipt_rendering` SoT |
| Edit log saves but volume / PR doesn't update | `EditWorkoutLogSheet.save` MUST: (1) rewrite the Hive map in place (`WorkoutWriteService.editLog`), (2) recompute `volume_kg` from the sets through `volumeOfSetMaps` (`lib/core/utils/exercise_volume.dart`, the ONE volume rule, SoT `exercise_volume_rule`, OI-538 4e-ii-a1), (3) invalidate the full provider batch, including the PR list the PR rule reads (no `is_pr` is stored since OI-538 4e-i-b3-ii-b), (4) fire `syncWorkoutData()` + `pushSnapshot()`. Skipping any step = stale UI. | `workout_log_edit_surface` SoT |
