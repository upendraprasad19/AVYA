# A swap to an exercise that is measured differently brings its own numbers (OI-762)

Branch `swap-by-type` · tier L (core service, session provider) · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-swap-keeps-another-measures-numbers-e41d80.md`

## 1. What is wrong, for a person

A plank of 45 seconds, swapped for a push-up, becomes 45 push-ups. Ten push-ups, swapped for a plank, become a hold of ten seconds. Four sets of a bench press, swapped for a treadmill run, become four runs. The same happens when the coach swaps, when it swaps around an injury, and when the user swaps in a running workout.

## 2. Facts (read 2026-12-26, `main` at 0fa7b5456)

| # | Fact | Where |
|---|---|---|
| F1 | A swap on a planned day gives the new row the old row's sets and reps, whatever the types are. Its rest already looks at the type (OI-456) | `swap_service.dart` `swapExerciseInDay` |
| F2 | A swap in a running workout keeps sets, reps, weight and rest of the slot; the type has followed the new exercise since September | `swap_sheets.dart` `_showSwapSheet` |
| F3 | A new exercise made from inside a swap takes the form's reps; a new hold's seconds stand in another field and were left out, so the slot's number stayed | `swap_sheets.dart` `_openCreateAndAutoSwap` |
| F4 | Every exercise of the library has its own sets and reps ("10-15", "30-60 sec", "20-40 min", "40 meters"); all eight runs have one set. An own exercise may have none, or seconds | `assets/data/exercise_library.json`, `create_custom_exercise_sheet.dart` |
| F5 | A hold's text is read as a number of seconds by one rule | `SessionBudget.timedItemSeconds` |
| F6 | A slot re-opened from a chat log hands its planned number of sets to the exercise that replaces it | `train_provider.dart` `swapExercise` |

## 3. The change

1. **`SwapService.sameMeasure(a, b)`**: are both counted in reps, or both in seconds, minutes, metres? A press and a push-up are; a plank and a push-up are not.
2. **The same measure: nothing changes.** The slot keeps its sets and reps, which are the plan's and not the exercise's.
3. **Another measure: sets and reps both come from the new exercise** (`SwapService.ownPrescription`), because they are one prescription. In a running workout its rest comes with it, and the planned weight goes. A hold is a bare number of seconds, as the card reads it. An own exercise without numbers gets plain ones: 3 x 8-12, 3 x 30 seconds, 20 minutes once, 3 x 40 m.
4. **A new exercise made from inside a swap** takes the seconds the user has just typed.
5. **A re-opened slot** hands its number of sets over only for the same measure.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Always take the new exercise's own numbers | The plan's sets and reps are the phase's (5 x 5 in a strength phase); a swap of the same kind must not undo it |
| Convert (45 seconds is about 15 push-ups) | No published rule says so, and the number would look measured |
| Keep the slot's sets | Four treadmill runs |

**What this does not do.** Days swapped before stay as they are. The UNDO of a swap gives back exactly what stood there. A swap the plan generator makes itself is not touched.

## 4. Who sees what

From day 1, free and PRO: whoever swaps in a running workout. Whoever asks the coach to swap. A swap between two exercises counted in reps, by far the most common, looks as it did.

## 5. Tests

`test/contracts/swap_brings_its_own_numbers_behavioral_test.dart`: from the swap to the stored day, with the real library; the same measure keeps the slot; a row without a type or without numbers; every library exercise's own numbers; own exercises; the running workout; the re-opened slot. Breaks: in the diagnose doc.
