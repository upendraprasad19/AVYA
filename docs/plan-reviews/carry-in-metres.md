---
branch: carry-in-metres
date: 2026-12-26
plan: docs/plans/carry-in-metres.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/95a7923d6-review.md
---

# Plan-review record: a carry is asked for in metres

**Ground truth.** Read at 0580b254a before the change: the seven distance exercises of the library, every form with a distance box, every screen that shows a planned distance, the stored shape and its readers.

**Round 1** (context-blind, at 9d9603d3f; 0 P0, 0 P1, 4 P2, 8 P3; needs changes). No way found by which a box is filled in one unit and read in the other.
- F1, the edit sheet refuses above 300 km through `editLog` and said so in km beside a box in metres: true. Both of its sentences say metres for a carry; the plan's sentence corrected.
- F2, the coach was told "2 km" where the app says "2000 m": true, the snapshot asks the same function.
- F3, no breaks recorded: they are in the diagnosis now.
- F4, the metres sentence was pinned by no test: true, all of its sentences are pinned to `kMaxSetDistanceKm`.
- F5: the chat's draft card writes km for a run only (`loggingType == 'cardio'`), which keeps its km; the plan's word "everywhere" corrected. F6, F7, F8: the rule row, the registry and the plan's sentences corrected; the tier stays M in the plan (`l_fix` is the template of the diagnosis). F9: guarded, and "5 km/h" is left alone. F10: OI-762, on its own branch. F11: the coach's tool has its half sentence ("40 metres is 0.04") since PR 681, live since 14:24 IST. F12: tests added.

**Round 2** (context-blind, at 45767c5a6; 0 P0, 0 P1, 1 P2, 8 P3; needs small changes). No form reads one unit as the other.
- P2-1, the coach's half stood under a number the tree did not have: OI-765 is PR 681, merged and live since; the tool stores km as before.
- P3-1, the same exercise picked again as another type kept a km text under metres: true, the boxes are rebuilt. P3-2, the coach's template card and the unused day card showed km: they ask the same function. P3-3: a km anywhere in the text is converted, a speed is not. P3-4: the chat's draft card says "40 m". P3-5: the four sentences corrected. P3-6: taken, a bare number of a carry is "12 m". P3-7: guarded. P3-8: left, the stored value is written back as it was.
- Its seven breaks: a test for each.

**Code review** (at 95a7923d6; 0 P0, 0 P1, 1 P2, 5 P3): every finding answered, see `docs/reviews/95a7923d6-review.md`. Accepted by the author under the founder's delegation.
