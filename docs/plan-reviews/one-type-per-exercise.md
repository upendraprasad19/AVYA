---
branch: one-type-per-exercise
date: 2026-12-26
plan: docs/plans/one-type-per-exercise.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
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
