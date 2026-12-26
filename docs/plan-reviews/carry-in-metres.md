---
branch: carry-in-metres
date: 2026-12-26
plan: docs/plans/carry-in-metres.md
blast_radius: account
review_rounds: 1
ground_truth_verified: true
verdict: pending
---

# Plan-review record: a carry is asked for in metres

**Ground truth.** Read at 0580b254a before the change: the seven distance exercises of the library, every form with a distance box, every screen that shows a planned distance, the stored shape and its readers.

**Round 1** (context-blind, at 9d9603d3f; 0 P0, 0 P1, 4 P2, 8 P3; needs changes). No way found by which a box is filled in one unit and read in the other.
- F1, the edit sheet refuses above 300 km through `editLog` and said so in km beside a box in metres: true. Both of its sentences say metres for a carry; the plan's sentence corrected.
- F2, the coach was told "2 km" where the app says "2000 m": true, the snapshot asks the same function.
- F3, no breaks recorded: they are in the diagnosis now.
- F4, the metres sentence was pinned by no test: true, all four sentences are pinned to `kMaxSetDistanceKm`.
- F5: the chat's draft card writes km for a run only (`loggingType == 'cardio'`), which keeps its km; the plan's word "everywhere" corrected. F6, F7, F8: the rule row, the registry and the plan's sentences corrected; the tier stays M in the plan (`l_fix` is the template of the diagnosis). F9: guarded, and "5 km/h" is left alone. F10: OI-762, on its own branch. F11: the coach's tool gets its half sentence with the next change of the server's code (OI-765's branch). F12: tests added.
