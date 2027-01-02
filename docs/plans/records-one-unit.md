# A record is kept in one unit (OI-761)

Branch `records-one-unit` · tier L (Edge Function code) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-record-compares-unlike-units-f27c60.md`

## 1. What is wrong, for a person

Somebody made an own exercise "My Row" counted in reps and did 30. They change it to kilos and lift 20 kg. The app compares 20 with 30 as plain numbers: the record stays "30 reps", and no lift under 30 kg is ever a record. The other way round, 30 reps "beat" a lift of 20 kg and the coach congratulates.

The same happens by turns to a name the app does not know (told to the coach in free words, or an own exercise deleted since): its rows are typed by their numbers (`_resolveLoggingType`), so dips with a belt are kilos and dips without one are reps.

## 2. Facts (read 2026-12-26, `main` at 0fa7b5456)

| # | Fact | Where |
|---|---|---|
| F1 | One rule gives a row its value (kilos, reps, seconds, km) and its unit. The PR list and the PR marks then compare the numbers alone | `exercise_pr_series.dart` `exercisePrValueOfRow`; `workout_repository.dart` `loadAllExercisePRs`; `exercise_pr_flags.dart` |
| F2 | Cardio alone has a rule for two units: once a cardio exercise has km, its rows without km have no value | `cardioExercisesWithKm` (OI-389) |
| F3 | The chart draws only rows in the record's unit | `buildExercisePrSeries` |
| F4 | The server has the same rule as a port, pinned by one fixture that both sides read | `_shared/pr_value.ts`, `pr_value_fixture.json` |
| F5 | The mark `is_pr` in the cloud is worked out by the phone for all rows at each push, so it follows the rule by itself | `sync_workout.dart` `_syncExerciseLogs` |
| F6 | An exercise's type is one for all its rows since today (`one-type-per-exercise`); older rows keep what they were stored with, and an owner can change the type of an own exercise | OI-266 |

## 3. The change

1. **A mark compares within a unit.** A row is a record when it beats the earlier rows in ITS unit (`prFlagsOf`). A mark never depends on what is logged later in another unit: a later change of the type takes no receipt, no count and no `is_pr` back. (Cardio keeps its own rule: the first km turn all its rows to km, OI-389.)
2. **The PR list and the chart show one unit per exercise: that of its latest dated row with a value** (`exercisePrUnitOf`, `exercisePrRowsOf`). Two units on that day, or only rows without a day: the first by name, so the order of the rows never decides.
3. The server's port: each log keeps its own value and unit; the best of a list is in its latest unit (`bestOf` through `prUnitOf`).
4. The coach's history tool counts a rise in weight only between sessions with a load, and both tools tell the coach when the sessions are in different units (`mixedUnitsNote`).

**Weighed and not taken**

| Instead | Why not |
|---|---|
| A record in each unit | The list has one line per exercise, and the chart one unit. The older unit is one the owner has left |
| Marks in the latest unit only (this plan before review 1) | A record of March would vanish from its receipt and the PR count in June, and come back in July; every turn would send the exercise's rows to the cloud again |
| A steadier unit for the list (the last two rows agree; most weight) | A second rule to explain. The list says what the exercise was last counted in; nothing is lost, the marks and the coach's history hold both |
| The exercise's type in the library instead of the latest row's | The server does not have own exercises' types beside the logs, and a deleted own exercise has none |
| The unit most rows have | After a change the new unit would count only after as many workouts as before |

**What this does not do.** No stored row changes. For dips by turns the PR card shows kilos after a day with the belt and reps after a day without. A row the coach logs for a day to come turns the list to its unit at once, until a later day is logged. A change made on a day that has rows in both units shows by the unit's name that day (kilos before reps), and for certain from the next workout. The first row in a new unit is a record as the first row of an exercise is (receipt, `is_pr`, a possible message from `pr-detection`); the finish line stays quiet, as nothing was beaten.

**A PR count is one per name and day**, in the app (`countPrDays`: the coach's snapshot, the badges) as on the server (`countPrRows`). A day has two rows of one exercise only where an old key stands beside the present one.

**The server** uses the new rule in the coach's `getPRTimeline` and `getExerciseHistory`, so `ai-proxy` needs a deploy with the founder's go; until then only an exercise with two units reads differently there. `pr-detection` and `i-see-you-callout` read each log's own value, which is as before. OI-761 stays open until then.

## 4. Who sees what

From day 1, free and PRO, on the PR card, the receipt, the finish line and the PR count: only people with an exercise that has rows in two units. Nobody else sees a difference. The PR count can change once: records that the other unit's bigger number had hidden now count, and 30 reps that "beat" 20 kg no longer do.

## 5. Tests

`test/train/exercise_pr_flags_earlier_best_test.dart` (a changed type, two units by turns; the unit's rule), `test/train/finish_pr_lines_test.dart`, `test/contracts/pr_flag_one_rule_behavioral_test.dart` (300 generated histories with mixed units, each unit against its own rows), `test/contracts/exercise_pr_series_writer_to_reader_test.dart` (list and chart through a change of the latest row's unit), fixture cases G, L and M for both sides (`server_pr_value_parity_test.dart`, `pr_value_test.ts`), and both coach tools over two units (`getExerciseHistory_test.ts`, `getPRTimeline_test.ts`). Breaks: in the diagnose doc.
