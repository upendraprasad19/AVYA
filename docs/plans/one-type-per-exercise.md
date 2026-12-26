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
| F8 | An own exercise cannot take a name of the library, so the two never disagree about a name | `createCustomExercise`, `custom_exercise_name_unique` |

## 3. The change

- `WorkoutWriteService.loggingTypeOf(name)`: the library's type, else the own exercise's. The one answer.
- The log (`_resolveLoggingType`) and the coach's doors (`knownLoggingTypeOf`) ask it first. The rest of their order stays, for a name nobody knows.
- A template's row on a day asks it first, then takes what the row says, then a weight. The guess from the name is gone. The row comes second because of F4: a template that came back from the cloud heals when it is put on a day.
- The coach's template stores the type of the exercise it was resolved to, and a planned time in `reps`: "45 sec" for a hold, "10 min" for a run. `time_secs` is no longer written.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Repairing only the look-up by name | The own exercise in the log, and the wrong type in the cloud's copy, stay |
| Keeping the guess as the last step | It is wrong more often than "a weight" for everything but holds, and only names nobody knows reach it |
| Asking again when a session opens | It walks 872 rows for each of up to 170 exercises when the plan is read. Days that stand already keep their type: every account is a test account, and the day is right again when the template is put on it anew |
| A new field for the seconds, on the phone and in the cloud | `reps` is what the library uses and every reader knows |

**What this does not do**

- A swap has its own order (`LoggingTypeResolver`): it gets the row the person picked, type included.
- A carry planned in metres and asked in km: OI-760.
- A log that stands already keeps its type until the exercise is logged again that day.

## 4. Tests

`test/contracts/exercise_type_one_answer_behavioral_test.dart`, over the real library: all 872 exercises through a template without types onto a day; the type of the exercise before the cloud's default; names nobody knows; a coach's template with each kind of exercise, stored and on the day, the plank's 45 seconds as Train reads them; the log of own exercises of three types; the coach's doors.

## 5. For whom, from when, and the way back

App only: the web app at the merge, a phone with the next build. Everyone who trains a template of the coach (PRO) or logs an own exercise (free too), from the first time.

**No switch (CLAUDE.md §4.6).** This is neither payment, sync, auth, the AI's prompt nor the plan generator: no such file changes. Way back: revert the merge. Rows written meanwhile stay valid, every value in them is one the old code wrote too.
