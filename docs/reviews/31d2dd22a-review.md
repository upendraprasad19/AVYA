---
reviewed_at: 2026-12-26T15:53:29+05:30
staged_against: 31d2dd22a13c8eed6635d7e17803db3d569d0228
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, function_exception_swallow, secrets_in_tree, unawaited_no_error_sink]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal
---

# Code Review — 31d2dd22a (swap-by-type, OI-762), base 120894d16

Verdict in one line: no P0, no P1; one P2 and five P3. Nothing found that loses logged sets or writes a wrong number for a swap between a rep exercise and a hold, a run or a carry. The holes are in the pairs the rule calls "the same".

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/core/services/swap_service.dart:145-146 (`sameMeasure`, `a != 'distance' &&`); consumers swap_service.dart:874-879, train_provider.dart:479-482, 512
- **claim:** "Never the same for a distance" is right for a carry against a treadmill, but it also fires for a carry against a carry (and a walk against a walk). A swap of one carry for another loses the plan's reps, the slot's rest and, in a session, the planned weight, which is harm (b). Even re-picking the same exercise resets it.
- **verification:** probe on a stored day (real library): `Farmers Carry distance 4 x '40 meters' r120 -> Yoke Walk` writes `4 x 20 meters r180`; `Farmers Carry 5 x '30 meters' r150 -> Farmers Carry` writes `5 x 40 meters r120`. In a session `inSlotOf` of a `Farmers Carry` 4 x 40 meters 24kg 120s into `Yoke Walk` gives `4 x 20 meters 0kg 180s`. The test pins it as intended: swap_brings_its_own_numbers_behavioral_test.dart `a carry is no walk` last expect (`['distance', 3, '20 meters']`), and `what counts the same` has `('distance','distance', false)`. The plan's reason (40 m of a carry are not 40 m on a treadmill) does not cover carry to carry.
- **suggested-fix:** make distance the same measure only when neither side is a run by `isRun` (both in metres): `sameMeasure` then needs the two texts, or the callers ask `isRun(slotType, slotReps) == isRun(newType, ownReps)` for two distances. Change the two test lines with it.
- **status:** fixed: metres and km are two measures, a carry for a carry (and a walk for a walk) keeps the plan's number, rest and weight.

## Finding 2 — P3 — writer_reader_drift
- **file:line:** lib/core/services/swap_service.dart:146-149 (`_measure`: all of `timed` is one measure), consumers :879, :903-:912
- **claim:** `timed` covers two units: seconds (a hold) and minutes ("3 min rounds", Jump Rope). A hold for a hold keeps the slot's reps whatever the unit. So the plan's "3 min rounds" on a Jump Rope slot swapped for a Plank stays "3 min rounds" (Train reads 180 s), and the plan's 45 seconds of a Plank swapped for Jump Rope stays 45 seconds. `sameMeasure`'s own comment says "both in seconds, or both in minutes", which the code does not do for timed.
- **verification:** probe: `Jump Rope timed 3 x '3 min rounds' r60 -> Plank` writes `timed 3 x 3 min rounds r60`; session `inSlotOf` of Jump Rope (3 x 180 60s) into Plank gives `3 x 180 60s`. One library row has minutes in a timed row (grep of assets/data/exercise_library.json: only Jump Rope), so reach is small; own exercises with `default_reps` in minutes are the other way in.
- **suggested-fix:** in `swapExerciseInDay` and `inSlotOf`, when both are timed also compare `SessionBudget.longEffortWorkSeconds(loggingType: 'timed', reps: text) != null` of the slot's reps and the new default; different answers bring the new exercise's own reps. Or say in the plan that a hold's unit is not compared.
- **status:** fixed: a timed set over two minutes is another measure than a hold, as a text and as Train's seconds.

## Finding 3 — P3 — writer_reader_drift
- **file:line:** lib/core/services/swap_service.dart:184-188 (`sets:` of `ownPrescription`), `isRun` :152-153
- **claim:** Only cardio and distance-in-km count as one set. Seventeen library `timed` rows are one set with a rest of 0 (Spot Jogging, Jumping Jacks, Slow Walking: 300 s; High Knees, Arm Circles, Dead Hang, Deep Breathing: 30-60 s; Ankle Circles). A swap onto one takes the plan's sets: four sets of 300 s of Spot Jogging with no rest (twenty minutes of jogging), harm (a). The user or the coach picks them from the same list as a Plank.
- **verification:** probe: `Barbell Bench Press weight_reps 4 x 5 r150 -> Spot Jogging` writes `timed 4 x 300 r0`; `-> Dead Hang` `timed 4 x 30 r0`; session `inSlotOf` bench (4 x 5) into Spot Jogging gives `4 x 300 0s`. Count: python over the library, `logging_type == 'timed'`: ('30s',1,0) x7, ('60s',1,0) x6, ('300s',1,0) x3, ('10 each direction each foot',1,0) x1.
- **suggested-fix:** treat a `timed` row whose own `default_sets` is 1 and rest 0 as one set too (the library says so), or cap the plan's sets for it; add a library sweep test for "sets x seconds of a swapped-in row is at most the library's own, times the plan's sets, or the one-set rows stay one".
- **status:** fixed: a timed exercise the library plans as one set without rest is one set, and its one set is no plan for what follows.

## Finding 4 — P3 — writer_reader_drift (documents)
- **file:line:** docs/sot_registry.yaml:24493 (concept `session_set_budget`, writer row `swapExerciseInDay (the replacement map)`); docs/plans/swap-by-type.md section 3 point 5
- **claim:** (a) The registry row still says "a timed row keeps the inherited rest". After this change a timed, cardio or distance row keeps the slot's rest only for a hold after a hold and a run after a run; any other brings its own (swap_service.dart:892-895). The paragraph above it (line ~24473) was updated, this row was not. (b) The plan says a re-opened slot hands its sets over "but not to a run nor from one"; the code (train_provider.dart:2411-2417) hands them run to run (equal `isRun` on both sides), which the test also shows is intended for a walk to a walk by the equality, not by a case.
- **verification:** `sed -n 24493p docs/sot_registry.yaml`; read train_provider.dart:2410-2418.
- **suggested-fix:** rewrite the registry clause ("a timed, cardio or distance row keeps the slot's rest only for a hold after a hold or a run after a run"); say "not between a run and anything else" in the plan and the rule row.
- **status:** fixed: the registry row, the plan and the rule row.

## Finding 5 — P3 — guard_without_its_mirror (tests)
- **file:line:** test/contracts/swap_brings_its_own_numbers_behavioral_test.dart (running workout group), test/features/train/swap_sheet_own_numbers_test.dart
- **claim:** Four breaks of the new code stay green in every test file that names it (applied one at a time in my own tree, put back):
  1. train_provider.dart `SwapService.isRun(resolvedLoggingType, resolved.reps)` -> `SwapService.isRun(resolvedLoggingType, outgoing.reps)` (swapExercise): behavioral test 15 passed, widget test 2 passed. The re-opened test lists Push Up, Plank, Running only; a press re-opened with 4 planned sets swapped onto a 2 km walk would get 4 sets in the broken code and 1 in the real one.
  2. train_provider.dart `ownPrescription(row, loggingType ?? 'weight_reps',` -> `loggingType ?? 'cardio',`: green (the `untyped` expect looks at reps and type only, not sets: the broken code gives 1 set to a row without a type).
  3. swap_service.dart `'sets': keepsNumbers ? original['sets'] ?? own.sets : own.sets,` -> `'sets': own.sets,`: green (the same measure always has `own.sets` equal to the slot's, except a cardio slot with more than one set, which no test has; the two disagree there: real code keeps 3 runs, the break writes 1).
  4. swap_service.dart `v is num && v.isFinite && v >= min` -> `v is num && v >= min`: green (no test hands an infinite default; JSON cannot hold one, so the guard has no real way in).
  (For contrast `rows is int && rows < due` -> `rows != due` in session_length.dart is caught, by an older warm-up test, not by the new one; a break of `slotReps` -> null in swapExerciseInDay is caught.)
- **verification:** `python3 mut.py M9/M4/M1/M3` in the review folder, each one run on test/contracts/swap_brings_its_own_numbers_behavioral_test.dart (and the widget test for the two train_provider ones).
- **suggested-fix:** add to the re-opened test the row `('Walking on Incline Treadmill (Distance)', '1')`; assert `.sets` in the `untyped` case; add a cardio-to-cardio case with sets 3 to `swap(...)`; drop break 4 (state it as unreachable).
- **status:** fixed: tests for the first three; the fourth guard has no way in from stored data and stays (`toInt()` of an infinite number throws).

## Finding 6 — P3 — blast_radius_mismatch
- **file:line:** scripts/check_hive_map_field_drift.dart:436
- **claim:** `default_duration_secs` and `default_rest_secs` were added to `_alwaysOk`, which switches the drift gate off for those two keys in every file, not only for `ownPrescription(row, ...)` (whose parameter name `row` is what the prefix heuristic mistakes for a schedule row). A later real writer of `default_rest_secs` into a `schedule_` map would pass unseen. I did not run the gate (not in my allowed commands), so whether it fired before the allowlist is unverified.
- **verification:** `git diff 120894d16 31d2dd22a -- scripts/check_hive_map_field_drift.dart`; the comment above `_alwaysOk` says these names are exercise-definition fields, which is true of both.
- **suggested-fix:** rename the parameter (`libraryRow`) and see whether the gate still fires; if it does, drop the two names from the allowlist.
- **status:** no change: the allowance is needed. With the parameter renamed and the two names taken out, the gate still fires for `swap_service.dart` and `train_provider.dart`: it judges by file, not by the map's name. Both are fields of an exercise definition only, as the three already allowed.

## Founder triage notes
<filled in by founder during triage>

## Seat notes
- K1 (lib diff line by line): done. Findings 1, 2, 3. Also read: the precedence of `isRun` (`||` over `&&`) is as meant; `own` is computed even when the slot is kept, harmless (no throw over the odd rows of K2); `slotType` uses the stored row's type first, an empty string reads as reps (no writer stores one that I found).
- K2 (`ownPrescription` over the library and odd rows): probe over 872 rows x 5 slot kinds, and over 11 odd values (number as text, null, 0, negative, NaN, Infinity, list, map, empty, double) in each field. Library: every rep-based row gives its own text, every cardio row says "min", every hold is a bare number of seconds, runs are one set; seconds are never read as reps. Odd values: no throw. Pass-through without a check: a rep-based or cardio `default_reps` of 0, -5, NaN, a list or a map becomes the text as is; an int `default_reps` on a timed row gives 30 s (`timedItemSeconds` reads strings only). No writer I found stores these (sheet, coach tool and community sync all stringify, and 3c-2d bounds the form), so not filed. Library rows with a text that does not fit their type are OI-766 (checked: its seven rows are true, 872 rows).
- K3 (`inSlotOf` and the session): done by reading and by probe. A re-opened slot hands its planned sets over except between a run and a non-run; the swap still wipes the slot's checked sets, warm-ups and typed values as before (not new); supersets stay through `swapExercise`; the rest string for a hold after a hold is the slot's; the finish counts by `sessionSetsOf` (finding 5 has the break of its twin). No logged set lost or counted twice by this diff. UNDO after a new exercise calls `swapExercise(slot, original)` as before.
- K4 (`swapExerciseInDay`): callers: tool_dispatcher.dart:367 (coach swap, after ConcurrentEditException checks), :870 (injury swaps, per date), both through `WorkoutScheduleService`; a completed, moved or dropped day throws before any change; the row written has the same keys, `sets` int, `reps` string, `rest_seconds` int; the coach cards show names only; the server tools carry no numbers. No coach text states other numbers than the write.
- K5 (the record): Round 1 answers (sets are the plan's, a run is one, the create door, rest 0, slot's type, planned against done, minutes written "20 min") are in the code and right. Round 2 answers (the rest of a planned day, one `isRun`, "3 min rounds" as text, sets taken away) are in the code; the first of them is what opened finding 2's neighbour (a hold keeps its rest and its reps by type only). Finding 1 is the one place where "never a distance" went wider than its reason.
- K6 (tests): findings 5. Four breaks stay green, listed there with exact texts.
- K7 (documents): findings 4 and 6. Other lines checked and true: plan F4 (eight cardio rows with one set, the one 2 km walk), OI-766 (seven rows, 872 rows), the two PRO swap tools (`swapExercise`, `modifyWorkoutForInjury`), diagnosis writer lines (903 cited as 904: off by one, method named), the shifted registry ranges (all of 66 and 69 and 51 lines add up), OI-762 moved from open to closed.

Not done
- Did not run `scripts/check_hive_map_field_drift.dart` (not in the allowed commands), so finding 6's premise is unverified.
- Did not run the other test files that name swap_service.dart (CI is green; I used 11 of the 25 runs on the behavioral test, the widget test, session_length_test and two probes).
- Did not read the Android UI for how a rest of `0s` is shown in a session (affects finding 3 only).
- Did not check the server side beyond grep: no Edge Function carries swap numbers.
- Did not test the picker with a row whose `logging_type` is missing (a custom row of an old build); every library row has one.

## Tuning entry
- **2026-12-26** - blast-radius account - 6 findings; 0 false_alarm; tuning: none (a lens note for guard_without_its_mirror: when a rule says "never X", test the pair where its stated reason does not hold, here carry to carry).
