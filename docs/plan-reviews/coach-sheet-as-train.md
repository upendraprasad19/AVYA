---
branch: coach-sheet-as-train
date: 2026-12-26
plan: docs/plans/coach-sheet-as-train.md
blast_radius: account
review_rounds: 0
ground_truth_verified: true
verdict: pending
---

# Plan-review record: the coach's sheet asks for what Train's card asks

**Ground truth.** Read at c8f5f34fc before the change: `SetInputRow._buildInputs` and `validateSetInputs` for all six types, the sheet, the dispatcher's `_executeLogSet`, the writer's `_resolveLoggingType` and the fields it clears per type, `PlannedExercise.toMap`, the types of the library's 872 rows, and the four tests that open the sheet.
