---
branch: one-type-per-exercise
date: 2026-12-26
plan: docs/plans/one-type-per-exercise.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/0b2e318d7-review.md
---

# Plan-review record: an exercise has one type everywhere

**Ground truth.** Read at c8f5f34fc before the change: the three places that decide a type and their callers, every reader of `logging_type` in `lib/`, the coach's template from the tool's schema to the stored row, the push and both restores of a template, the readers of a planned time. The guess was run over the bundled library.

## Round 1 (2026-12-26, context-blind seat on 0ee604c16): needs changes, 0 P0, 2 P1, 5 P2, 5 P3

| Point | Answer |
|---|---|
| P1-1: the own type clears what was typed when the session's row has another one | True. A session logs an own exercise by the type of the row that was filled; the library's type stays above it. Tested both ways |
| P1-2: the coach's Log workout sheet reads the library's type alone | True. That sheet is rewritten on `coach-sheet-as-train`, which landed first; main is taken in here and the sheet asks `loggingTypeOf`, with two tests |
| P2-1: an earlier set of the day is re-shaped by a changed type | True. It keeps its numbers; only the library's word re-shapes. Tested both ways |
| P2-2: records compare unlike units | True, and older than this change. The rule is the server's too: OI-761 |
| P2-3: the sync still guesses an own exercise's type from its name | True. It takes the create sheet's default now |
| P2-4: "10 min min", "45 secS", "90 sec min" | True. Bare numbers, as the seat proposed: seconds of a hold, minutes of a run, rounded up |
| P2-5: the coach's chat refuses a time for an own exercise left on weight and reps | True, and wanted: the same answer as for a library exercise. Named in the plan |
| P3-1: seconds on another type are dropped, and the card shows reps for a plank | The card asks the same function as the row now. The plan says that the reps stand elsewhere |
| P3-2: the stored type is the resolved row's, not `loggingTypeOf` | True. It asks `loggingTypeOf` with the row's name first |
| P3-3: three sentences of the plan | Corrected |
| P3-4: a swap keeps the reps | True, older than this: OI-762. The rule row names the swap's own order |
| P3-5: documents | The breaks are listed in the diagnosis; OI-759 and OI-760 are filed on `coach-sheet-as-train`; the rule row, OI-266 and the bug class are corrected |

## Round 2 (2026-12-26, context-blind seat on 2109e3ea7): needs changes, 0 P0, 0 P1, 1 P2, 7 P3; no third round needed

| Point | Answer |
|---|---|
| F1 (P2): a coach's run of 10 minutes is priced at 40 seconds a set in the day's minutes | True. A bare number of a cardio row is minutes there now. A first form changed the plan generator too (one of its tests said so); only the estimate of a written day has it |
| F2: the builder's card prints "10 reps" for a run, the coach's snapshot no unit; the week list | True for the first two, corrected (`plannedRepsText`). `expandable_day_card.dart` is drawn nowhere |
| F3: the confirm card asks by the typed name, the save by the resolved row | True. The card asks as the save does |
| F4: the look-up runs in a build and in loops | The card asks once, and only for an exercise with seconds. The save of a template: the test that puts all 872 exercises on one day walks the library 872 times and takes 0.4 seconds here, so a template's 15 on 28 days take about a fifth of a second |
| F5: a changed type leaves one row with two shapes | Written down in the plan; nothing is lost in the store |
| F6: five comments and a rule line | Corrected |
| F7: two more places judge a type | Written down; both run once, before a restore |
| F8: a stored template keeps an old own type | Written down |

## Code review (B-pass, 2026-12-26, on 0b2e318d7): 0 P0, 0 P1, 1 P2, 4 P3

`docs/reviews/0b2e318d7-review.md`. A fourth reader of the bare number (Train's preview of another day) corrected, and three screens that said "min min"; a stored row without a type is cleaned as before; five gaps in the tests closed; four sentences corrected. The day's minutes for an own cardio exercise without a time: kept and written down.
