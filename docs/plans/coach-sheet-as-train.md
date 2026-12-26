# The coach's Log workout sheet asks an exercise for what Train's card asks (OI-697)

Branch `coach-sheet-as-train` · tier L (coach UI, one line of the dispatcher) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-coach-sheet-asks-every-exercise-for-kg-6d97b2.md`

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
| F3 | A row of the generated plan, a swapped one and one of a template from the app's builder carry the exercise's type, own exercises included. A template the coach made carries none; when it is put on a day the type is guessed from the exercise's name (OI-759) | `plan_engine/models.dart` `PlannedExercise.toMap` |
| F4 | The coach's store path takes a duration and a distance since OI-693; both are bounded by the app's one rule | `tool_dispatcher.dart` `_executeLogSet`, `logSetBoundsError` |
| F5 | For a name the library does not know, minutes without a distance are stored as a timed hold, unless the caller says `cardio` | `workout_write_service.dart` `_resolveLoggingType` |
| F6 | The library's 872 rows by type: 516 weight and reps, 239 reps only, 102 seconds, 8 minutes, 7 distance; none is a weighted bodyweight exercise, an own one can be | `assets/data/exercise_library.json` |

## 3. The change

1. **`_ExerciseCapture` has a type and the boxes of that type** (`_Box`: label and digits; the digits are Train's, but for REPS, which has always taken a third one here). The type is the library's, else the plan row's, else a weight row. The library first, because the log is stored by the library's type; Train's card reads the plan's row alone, so the two differ on a day from a coach's template (F3), where the sheet asks the right thing. The boxes keep the sheet's own order, REPS before KG. A blank box counts as 0 where Train lets it be blank, else the row is incomplete.
2. **Minutes go through Train's parser** (`cardioMinutesToSeconds`) and are judged by the same bounds as before (`logSetBoundsError`); a run that is too long is told in Train's own sentence about minutes.
3. **The payload** of a rep row is key for key what it was. A time or a distance goes in `durationSeconds` / `distanceKm`, the keys OI-693 gave `log_set`. A run of an own exercise adds `loggingTypeHint: 'cardio'`, and the dispatcher passes that word on when there is a duration and no distance (F5). The model has no such key: it is not in the tool's schema.
4. **The confirm card says it as it is** (`logSetCardSummary`). What the sheet can send now, the card worded badly: a push-up as "0.0kg × 10", a 40 m carry as "0.0 km", twelve and a half minutes as "750 s". Now: "10 reps", "40 m", "12 min 30 s", "12.34 km" (nothing the sheet can send is rounded: the card says what is about to be saved). A weight with its reps keeps its line, "60kg" for the sheet's "60.0kg". The card is the same for a log the model asks for, so its push-ups read "10 reps" too. The sheet's own summary of a log (the chat line afterwards, the coach's list of recent actions) is now the card's line.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Putting Train's `SetInputRow` into the sheet | It is one row per set with a set tile, a tick and Train's focus chain; the sheet has one row per exercise with the number of sets |
| Asking for a run's sets as Train's card does, one line per round | The sheet logs equal sets by design; rounds that differ are logged in Train or told to the coach |
| Refusing a typed 0 kg on a weight row, as Train does | The coach's store path takes it, from the sheet and from the chat; refusing it in one of the two would make them differ |

**What this does not do**

- The edit sheet of the coach's draft card still edits weight and reps only (as the rule file says).
- No row that is already stored is changed. An own run logged by the sheet on a day that already holds a row of its name makes that row a run, as a log from Train does.
- A grey button is explained only when a number is out of range. A blank box is seen. A typed 0 for a time or a distance is explained in Train's words (added after the code review).
- A carry is planned in metres and asked in kilometres, here as in Train (OI-760). The card says "40 m" or "40 km" before it is saved. Until now the sheet had no box for a distance, so it is a second place where 40 can be typed for 40 m; OI-760 is the next piece of work.
- An own exercise planned as a time whose row of the same day holds reps (told to the coach before its type was known) cannot be logged here: the sheet asks for the time, the rule for reps. It goes away with OI-266 (`docs/plans/one-type-per-exercise.md`), where both ask the own exercise.
- With double-size text a long number is wider than its box and scrolls in it.
- An own exercise with an added weight on the body is stored as weight and reps, from Train and from the sheet alike: the store does not ask the own exercise's row for its type (OI-266).

## 4. Tests

`test/ai_coach/log_workout_sheet_boxes_test.dart`: the boxes of each type Train's row knows (read from its code) against the ones it shows (pumped, not copied), with their digits and Next or Done; the library's type before the plan's, and a type nobody knows; a bodyweight day is ready when the sheet opens; a weight row still needs its weight; a run with a blank, a zero, a too long and a decimal time, a too long, a broken and a good distance; a carry with and without its weight; an own run and an own hold through the dispatcher into the stored row; a 320 dp phone with double-size text. The earlier tests of the sheet stay: `log_workout_sheet_completed_day_test.dart`; `compass_redesign_test.dart` with the new summary; `coach_log_time_distance_doors_test.dart`, which now also proves that the dispatcher takes the one word "cardio", and only beside a duration. `log_set_card_summary_test.dart` has the card's new words.

## 5. For whom, from when

Everybody who logs through the coach, free or PRO, from the first day with a bodyweight exercise or a run in the plan. App code only: live in the web app at the merge, on a phone with the next build.

## 6. Way back

Revert the merge. Stored rows are ordinary rows either way.
