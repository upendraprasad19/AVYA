# An exercise has one type everywhere (OI-759, OI-266)

Branch `one-type-per-exercise` · tier L (write services) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-exercise-type-guessed-from-its-name-b41e9d.md`

## 1. What is wrong, for a person

The type of an exercise decides what Train asks for: weight and reps, seconds, or minutes and km.

- The coach builds a template with a Cable Crunch and puts it on a day. Train asks for minutes and km. The type was guessed from the name, and "crunch" holds "run". A push-up is asked for a weight, a dead bug too.
- The coach plans a plank of 45 seconds. Train shows 10, or whatever stands in the reps: the seconds went into a field nobody reads.
- An own exercise of the type "added weight" is logged as a plain weight exercise. The log looks at the numbers, not at what its owner chose.

## 2. Facts (read 2026-12-26, `main` at c8f5f34fc)

| # | Fact | Where |
|---|---|---|
| F1 | A template's row asks the library with `exerciseBox.get(name)`. The box is keyed by id, so the answer is always nothing; then own exercises, then a guess from the name | `template_service.dart` 375 to 418 |
| F2 | The guess is wrong for 399 of the 872 exercises of the library | run over `exercise_library.json` |
| F3 | The coach's template rows carry no type; only a row with seconds gets `timed`. The app's own builder writes the type | `workout_repository.dart` `plannedTemplateRows` |
| F4 | The cloud's copy of a template says `weight_reps` where the type is missing, and so does the restore. So a type in a row can be wrong and look right | `sync_workout.dart` 2000, 2269, 2889 |
| F5 | The seconds are written as `time_secs`. Nothing reads that field, the day's row drops it, and the cloud has not taken it since migration 067 | `workout_repository.dart` 1567 |
| F6 | The library plans a time in the words of `reps` ("30-60 sec", "20-40 min"). `parseTimedDurationSecs` reads them, and they reach the cloud | `train_provider.dart` 493 |
| F7 | A log asks the library, then the caller's word (cardio and distance only), then the shape of the numbers. It never asks the own exercise | `workout_write_service.dart` 474 |
| F8 | A new own exercise cannot take a name of the library | `createCustomExercise`, `custom_exercise_name_unique` |

## 3. The change

- `WorkoutWriteService.loggingTypeOf(name)`: the library's type, else the own exercise's. The one answer.
- The coach's Log workout sheet (new on `main` with OI-697) asks it too, before the plan's row. Its word "cardio" for a run is sent only for a name nobody knows any more: an own exercise deleted since the day was planned.
- The log (`_resolveLoggingType`) and the coach's doors (`knownLoggingTypeOf`) ask it first. The rest of their order stays, for a name nobody knows.
- One exception, for an own exercise in a session: there the log takes the type of the row whose boxes were filled. The owner may have changed the type since the day was planned, and the own type would clear what was just typed. The library's type still stands above it.
- A set that stands from earlier that day keeps its numbers when an own exercise's type has changed since. Only the library's word re-shapes a stored set.
- The sync's repair of an own exercise without a type (`_backfillCustomEntityIds`, rows of old builds) guessed from the name as well. It now takes the type the create sheet starts on.
- A template's row on a day asks it first, then takes what the row says, then a weight. The guess from the name is gone. The row comes second because of F4: a template that came back from the cloud heals when it is put on a day.
- The coach's template stores the type of the exercise it was resolved to, and a planned time in `reps` as a bare number, to which Train adds its unit: 45 for a hold of 45 seconds, 10 for a run of ten minutes, 2 for one of 90 seconds. `time_secs` is no longer written. The confirm card asks the same function (`plannedTypeAndReps`), so it shows "3 × 45s" for a plank and not the reps the model sent beside the seconds. Seconds on any other type say nothing about its set; the reps stand, on the card too. The card asks by the row the save will take (`templateExerciseTypeOf`), once, and only for an exercise sent with seconds.
- Three readers took the bare number for something else: the minutes of a written day (`SessionBudget`, 40 seconds a set for a run of ten minutes; the allocator's own numbers stay), the builder's card ("10 reps" for a run) and the coach's list of the week (a number without a unit). All three say minutes and seconds now (`plannedRepsText`).
- Found by the code review: Train's preview of another day of the week said "3 sets · 10 reps" for a run and "40 meters reps" for a carry. Beside it three screens (the workout card, the preview of a locked week, Home's day sheet) put their own unit behind the library's text: "20-40 min min". All four use `plannedRepsText`.
- A run of 10 minutes in 3 sets counts three times in the day's minutes, because Train asks for three sets of it. So does an own cardio exercise put into the builder without a time of its own: the builder writes "10", and Train says "10 min".

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Repairing only the look-up by name | The own exercise in the log, and the wrong type in the cloud's copy, stay |
| Keeping the guess as the last step | It is wrong more often than "a weight" for everything but holds, and only names nobody knows reach it |
| Asking again when a session opens | It walks 872 rows for each of up to 170 exercises when the plan is read. Days that stand already keep their type: every account is a test account, and the day is right again when the template is put on it anew |
| The words "45 sec" and "10 min" in `reps`, as the library has them | Three readers put their own unit behind the text: "10 min min", "45 secS" |
| A new field for the seconds, on the phone and in the cloud | `reps` is what the library uses and what every reader reads |

**What this does not do**

- A swap has its own order (`LoggingTypeResolver`): it gets the row the person picked, type included. It keeps the reps of the exercise before, whatever the two are logged by: OI-762.
- Records compare the numbers of all rows of a name. Two types under one name are two units: OI-761. It was so before; an own exercise's new rows can now differ from its older ones once.
- The coach's chat now holds an own exercise to its type, as it does a library one: "30 min" for one its owner left on weight and reps is answered with "logged by reps. Give the reps." Its owner can change the type.
- An own exercise that has a library exercise's name (made before names were checked, or its name came into the library later): the library wins, in a template's row too.
- A carry planned in metres and asked in km: OI-760.
- A log that stands already keeps its type until the exercise is logged again that day. If its owner changed the type in between, the row takes the new type and the earlier sets keep their numbers in the store; the receipt and the records read the row by the new type, so those sets show without them.
- The type of an own exercise in a stored template, and so in the builder, is the old one until the template is put on a day.
- Two repairs that run once at sign-in (`LoggingTypeRepairMigrator`, `_healMismatchedExerciseLogs`) still judge old rows by the shape of their numbers.

## 4. Tests

`test/contracts/exercise_type_one_answer_behavioral_test.dart`, over the real library: all 872 exercises through a template without types onto a day; the type of the exercise before the cloud's default; names nobody knows; a coach's template with each kind of exercise, stored and on the day, the plank's 45 seconds as Train reads them; the log of own exercises of three types; a session's row whose type differs from the own one; an earlier set of the day after a change of type; the coach's doors. `test/ai_coach/log_workout_sheet_boxes_test.dart`: the sheet for an own exercise whose type changed after the day was planned, and for one that was deleted. `test/ai_coach/coach_swap_card_target_name_test.dart`: the lines of the confirm card.

## 5. For whom, from when, and the way back

App only: the web app at the merge, a phone with the next build. Everyone who trains a template of the coach (PRO) or logs an own exercise (free too), from the first time.

**No switch (CLAUDE.md §4.6).** No payment, auth or prompt file changes, and no plan: the one line in the plan engine's folder (`session_budget.dart`) is the estimate of a written day, and what the generator asks there is unchanged. In the sync only the default for a missing type does; what is sent keeps its fields and their meaning. Way back: revert the merge. Rows written meanwhile stay valid: every type is one of the six, and `reps` is a text as before (a bare number for a time).
