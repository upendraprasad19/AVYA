# A record is kept in one unit (OI-761)

Branch `records-one-unit` · tier L (Edge Function code) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-record-compares-unlike-units-f27c60.md`

## 1. What is wrong, for a person

Somebody made an own exercise "My Row" counted in reps and did 30. They change it to kilos and lift 20 kg. The app compares 20 with 30 as plain numbers: the record stays "30 reps", and no lift under 30 kg is ever a record. The other way round, 30 reps "beat" a lift of 20 kg and the coach congratulates.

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

1. **An exercise's record is kept in the unit of its latest dated row that has a value** (`exercisePrUnitOf`). Two units on that day, or only rows without a day: the first by name, so the order of the rows never decides.
2. **A row in another unit has no value**, as a cardio row without km has none (F2). It is no record, not the "was" of one, and not on the chart.
3. The PR list and the chart walk one list of rows (`exercisePrRowsOf`); the PR marks use the same function for the unit.
4. The server's port does the same (`prUnitOf` in `valueLogs`).

**Weighed and not taken**

| Instead | Why not |
|---|---|
| A record in each unit | The list has one line per exercise, and the chart one unit. The older unit is one the owner has left |
| Keep the marks of the old unit's rows | The PR count would then count records that the PR list does not know |
| The exercise's type in the library instead of the latest row's | The server does not have own exercises' types beside the logs, and a deleted own exercise has none |
| The unit most rows have | After a change the new unit would count only after as many workouts as before |

**What this does not do.** No stored row changes. Whoever changes a type back gets the old records back.

**The server** uses the rule in the coach's `getPRTimeline` and `getExerciseHistory` (`ai-proxy`), in `pr-detection` and in `i-see-you-callout`. Each needs a deploy with the founder's go; until then only an exercise with two units reads differently there. OI-761 stays open until then.

## 4. Who sees what

From day 1, free and PRO, on the PR card, the receipt, the finish line and the PR count: only people with an exercise that has rows in two units. Nobody else sees a difference.

## 5. Tests

`test/train/exercise_pr_flags_earlier_best_test.dart` (a changed type; the unit's rule), `test/contracts/pr_flag_one_rule_behavioral_test.dart` (300 generated histories with mixed units, the unit worked out a second way), `test/contracts/exercise_pr_series_writer_to_reader_test.dart` (list and chart), fixture cases G, L and M for both sides (`server_pr_value_parity_test.dart`, `pr_value_test.ts`). Breaks: in the diagnose doc.
