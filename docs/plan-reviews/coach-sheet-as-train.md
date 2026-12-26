---
branch: coach-sheet-as-train
date: 2026-12-26
plan: docs/plans/coach-sheet-as-train.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/fc70b411d-review.md
---

# Plan-review record: the coach's sheet asks for what Train's card asks

**Ground truth.** Read at c8f5f34fc before the change: `SetInputRow._buildInputs` and `validateSetInputs` for all six types, the sheet, the dispatcher's `_executeLogSet`, the writer's `_resolveLoggingType` and the fields it clears per type, `PlannedExercise.toMap`, the types of the library's 872 rows, and the four tests that open the sheet.

## Round 1 (2026-12-26, context-blind seat on 11055bbe9): needs changes, 0 P0, 0 P1, 3 P2, 8 P3

| Point | Answer |
|---|---|
| P2-1: the order of the types is not Train's, and no test pins it | True. Plan, rule file and comment say why the library comes first; a test has a library type against another plan type, and three rows of a type nobody knows. What the seat saw behind it is a fault of its own, and a big one: a coach's template gets the type of its exercises guessed from their names, wrong for 399 of the library's 872. Filed as OI-759, the next piece of work |
| P2-2: "the widths are Train's", "the test compares the two" say too much | The digits are compared now, box by box, and the types are read from Train's code. REPS keeps its third digit and the boxes their order; the documents say so |
| P2-3: the dispatcher's one word is only half pinned | A test with five payloads: another word, no word, the word without a duration |
| P3-1: an own run can turn today's stored row into a run | Accepted: a log from Train does the same. Said in the plan |
| P3-2: a 0 for a time or a distance is still grey without a word | Accepted, said in the plan. A blank box is seen |
| P3-3: the card's new words reach the model's logs too, and a distance was rounded | Said in the plan; the distance is written as it is stored (`formatExactDistance`) |
| P3-4: metres in the plan, KM in the box | As in Train: OI-760 |
| P3-5: five sentences in the documents | Corrected. The issue is closed by this branch's own commit, as every fix does it; it reaches main with the merge |
| P3-6: layout and screen reader | The test measures the boxes at 320 dp (60 or more) and Next or Done in every type. A screen reader hears the exercise's name before its boxes, as before |
| P3-7: a guard without effect | Gone |
| P3-8: the summary is a second renderer | Gone: it is the card's line |
| Its breaks | B1, B3, B3b, B5, B6, B7 have a test each, B4's code is gone, B2 is caught by the row of an unknown type |

The seat ran no test (the machine was held by another run).

## Round 2 (2026-12-26, context-blind seat on e2a75ea72): converged, 0 P0, 0 P1, 0 P2, 8 P3; no third round

| Point | Answer |
|---|---|
| F1, F2: the diagnosis names a cloud table that does not exist, and two lines are off | Corrected |
| F3: an own exercise planned as a time, with a row of reps on the same day, has no box for what the rule asks | Named in the plan; it goes away with OI-266, which is in work on `one-type-per-exercise` |
| F4: a lone dot in a box that may be blank is blank in Train, incomplete here | Blank here too, with a test |
| F5: "nothing is rounded" holds for the sheet, not for every log of the model | Reworded |
| F6: the sheet is a second door to a carry of 40 km | Said in the plan. OI-760 is next |
| F7: with double-size text a long number does not fit its box | Said in the plan: it scrolls |
| F8: a line number in a sentence of the registry | Taken out |
| Its breaks | Five have an assertion now, three are left without one, with the reason, in the diagnosis |
