# A swap to an exercise that is measured differently brings its own numbers (OI-762)

Branch `swap-by-type` · tier L (core service, session provider) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-swap-keeps-another-measures-numbers-e41d80.md`

## 1. What is wrong, for a person

A plank of 45 seconds, swapped for a push-up, becomes 45 push-ups. Ten push-ups, swapped for a plank, become a hold of ten seconds. Four sets of a bench press, swapped for a treadmill run, become four runs. The same happens when the coach swaps, when it swaps around an injury, and when the user swaps in a running workout.

## 2. Facts (read 2026-12-26, `main` at 0fa7b5456)

| # | Fact | Where |
|---|---|---|
| F1 | A swap on a planned day gives the new row the old row's sets and reps, whatever the types are. Its rest looks at the type when either side is counted in reps (OI-456); from a run to a carry the run's rest of 0 stayed | `swap_service.dart` `swapExerciseInDay` |
| F2 | A swap in a running workout keeps sets, reps, weight and rest of the slot; the type has followed the new exercise since September | `swap_sheets.dart` `_showSwapSheet` |
| F3 | A new exercise made from inside a swap takes the form's reps; a new hold's seconds stand in another field and were left out, so the slot's number stayed | `swap_sheets.dart` `_openCreateAndAutoSwap` |
| F4 | Every exercise of the library has its own sets and reps ("10-15", "30-60 sec", "20-40 min", "40 meters"); all eight runs, and the one walk of 2 km, have one set. The form for an own exercise writes 3 sets for a run too; its reps may be missing, or stand as seconds. Seven rows of the library have a text that does not fit their type (OI-766) | `assets/data/exercise_library.json`, `create_custom_exercise_sheet.dart` |
| F5 | A hold's text is read as a number of seconds by one rule, in two places a test holds equal | `SessionBudget.timedItemSeconds`, `parseTimedDurationSecs` |
| F7 | The number of sets is the plan's: every exercise starts at three, an easy week and a Red day have fewer | `SessionBudget.baseSets`, rule `session_set_budget` |
| F6 | A slot re-opened from a chat log hands its planned number of sets to the exercise that replaces it | `train_provider.dart` `swapExercise` |

## 3. The change

1. **`SwapService.sameMeasure`**: does the planned number mean the same for both? Yes when both are counted in reps, in the minutes of a run, in the seconds of a hold, in metres, or in km. A walk of 2 km is no carry of 40 m, and rounds of three minutes (a timed set over two minutes) are no plank.
2. **The same measure: nothing changes.** The slot keeps its sets and reps.
3. **Another measure: the reps come from the new exercise, the sets stay the plan's** (`SwapService.ownPrescription`). The rest comes with it (an exercise counted in reps keeps the rule of OI-456 on a planned day), and in a running workout the planned weight goes. **A run is one set** (`SwapService.isRun`: minutes, or kilometres), whatever the slot had; and what follows a run takes its own number of sets, else three. A timed exercise the library plans as one set without rest (300 seconds of Spot Jogging, a Dead Hang) is one set too, in both directions. A hold is a bare number of seconds, as the card reads it; only rounds in minutes ("3 min rounds") stay a text on a planned day, for the time estimate. An own exercise without reps gets plain ones: 8-12, 30 seconds, 20 minutes, 40 m. A rest of 0 stands.
4. **A new exercise made from inside a swap** goes through the same function (`createdInSlotOf`): the sets and reps of the form, which the user has just seen; the slot's for what the form left out, only for the same measure.
5. **A re-opened slot** hands its number of sets over, but not between a run and anything else. (To a one-set timed exercise it still does.)
6. **Planned against done** (the offer of a shorter workout): four sets of a press swapped for one run are not three left open.

**The slot's type** is the stored row's own (its numbers were written for it), and only without one the exercise's. In a session a row without a type is shown, and so judged, as a weight row.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Always take the new exercise's own numbers | The plan's sets and reps are the phase's (5 x 5 in a strength phase); a swap of the same kind must not undo it |
| Convert (45 seconds is about 15 push-ups) | No published rule says so, and the number would look measured |
| The new exercise's own sets too (the first version) | An easy week with two sets would get four; the plan's own numbers are the reason for point 2 |

**What this does not do.** Days swapped before stay as they are. Nothing remembers the slot's first numbers: bench 5 x 5, then plank, then bench again gives the bench its own reps (through a run its own sets too). A swapped slot with fewer sets than planned counts as done in full, so sets the user took away there do not speak for a shorter plan; the stored session has no type to tell a run by. A swap in a running workout stays in the session; the stored day keeps its plan. The UNDO after a new exercise (the only one a swap has) puts the old row back as it was. A swap the plan generator makes itself is not touched. The coach's card names the two exercises and no numbers, as before.

## 4. Who sees what

From day 1, free and PRO: whoever swaps in a running workout. PRO: whoever asks the coach to swap (its two swap tools are PRO). A swap between two exercises counted in reps, by far the most common, looks as it did.

## 5. Tests

`test/contracts/swap_brings_its_own_numbers_behavioral_test.dart`: from the swap to the stored day, with the real library; the same measure keeps the slot; a row without a type or without numbers; every library exercise's own numbers; own exercises; the running workout; the new exercise; the re-opened slot. `test/train/session_length_test.dart`: planned against done. Breaks: in the diagnose doc.
