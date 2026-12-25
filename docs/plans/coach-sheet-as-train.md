# The coach's Log workout sheet asks an exercise for what Train's card asks (OI-697)

Branch `coach-sheet-as-train` · tier M (coach UI, one line of the dispatcher) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-coach-sheet-asks-every-exercise-for-kg-6d97b2.md`

## 1. What is wrong, for a person

The coach's Log workout sheet lists today's planned exercises and asks each one for sets, reps and kg. Train's card asks an exercise for what fits it. So in the sheet

- a treadmill run or a farmer's carry has no place for its minutes or its distance; whatever is typed is stored as reps and kg;
- a push-up, a crunch or any other exercise without a weight keeps LOG WORKOUT grey until somebody types a 0 for its weight, and the sheet does not say why. One such exercise in the day is enough: the button needs every row.

The second one was found while the first was built. 239 of the library's exercises are of that kind.

## 2. Facts (read 2026-12-26, `main` at c8f5f34fc)

| # | Fact | Where |
|---|---|---|
| F1 | Train's card shows, per type: KG and REPS; REPS; KG and REPS (kg may be blank); SEC; MIN and KM (km may be blank); KM and KG (kg may be blank) | `set_input_row.dart` `_buildInputs`, `log_exercise_logic.dart` `validateSetInputs` |
| F2 | The sheet knows the library's type of a row since OI-693, and uses it for `timed` only | `log_workout_sheet.dart` `_ExerciseCapture` |
| F3 | A planned row carries its type, own exercises included | `plan_engine/models.dart` `PlannedExercise.toMap` |
| F4 | The coach's store path takes a duration and a distance since OI-693; both are bounded by the app's one rule | `tool_dispatcher.dart` `_executeLogSet`, `logSetBoundsError` |
| F5 | For a name the library does not know, minutes without a distance are stored as a timed hold, unless the caller says `cardio` | `workout_write_service.dart` `_resolveLoggingType` |
| F6 | The library's 872 rows by type: 516 weight and reps, 239 reps only, 102 seconds, 8 minutes, 7 distance; none is a weighted bodyweight exercise, an own one can be | `assets/data/exercise_library.json` |

## 3. The change

1. **`_ExerciseCapture` has a type and the boxes of that type** (`_Box`: label and field width; the widths are Train's). The type is the library's, else the plan row's, else a weight row: the order Train's card has by reading the plan row the library filled. A blank box counts as 0 where Train lets it be blank, else the row is incomplete.
2. **Minutes go through Train's parser** (`cardioMinutesToSeconds`) and are judged by the same bounds as before (`logSetBoundsError`); a run that is too long is told in Train's own sentence about minutes.
3. **The payload** of a rep row is key for key what it was. A time or a distance goes in `durationSeconds` / `distanceKm`, the keys OI-693 gave `log_set`. A run of an own exercise adds `loggingTypeHint: 'cardio'`, and the dispatcher passes that word on when there is a duration and no distance (F5). The model has no such key: it is not in the tool's schema.
4. **The confirm card says it as it is** (`logSetCardSummary`). What the sheet can send now, the card worded badly: a push-up as "0.0kg × 10", a 40 m carry as "0.0 km", twelve and a half minutes as "750 s". Now: "10 reps", "40 m", "12 min 30 s" (to the second, not rounded: the card says what is about to be saved). A weight with its reps keeps its line.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Putting Train's `SetInputRow` into the sheet | It is one row per set with a set tile, a tick and Train's focus chain; the sheet has one row per exercise with the number of sets |
| Asking for a run's sets as Train's card does, one line per round | The sheet logs equal sets by design; rounds that differ are logged in Train or told to the coach |
| Refusing a typed 0 kg on a weight row, as Train does | The coach's store path takes it, from the sheet and from the chat; refusing it in one of the two would make them differ |

**What this does not do**

- The edit sheet of the coach's draft card still edits weight and reps only (as the rule file says).
- No row that is already stored is changed.
- An own exercise with an added weight on the body is stored as weight and reps, from Train and from the sheet alike: the store does not ask the own exercise's row for its type (OI-266).

## 4. Tests

`test/ai_coach/log_workout_sheet_boxes_test.dart`: the boxes of each of the six types against the boxes Train's own row shows (pumped, not copied); a bodyweight day is ready when the sheet opens; a weight row still needs its weight; a run with a blank, a zero, a too long and a decimal time, a too long, a broken and a good distance; a carry with and without its weight; an own run and an own hold through the dispatcher into the stored row; a 320 dp phone with double-size text. The earlier tests of the sheet stay as they are: `log_workout_sheet_completed_day_test.dart`, `compass_redesign_test.dart`, `coach_log_time_distance_doors_test.dart`. `log_set_card_summary_test.dart` has the card's new words.

## 5. For whom, from when

Everybody who logs through the coach, free or PRO, from the first day with a bodyweight exercise or a run in the plan. App code only: live in the web app at the merge, on a phone with the next build.

## 6. Way back

Revert the merge. Stored rows are ordinary rows either way.
