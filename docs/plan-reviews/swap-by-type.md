---
branch: swap-by-type
date: 2026-12-26
plan: docs/plans/swap-by-type.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/31d2dd22a-review.md
---

# Plan-review record: a swap to another measure brings its own numbers

**Ground truth.** Read at 0fa7b5456 before the change: every caller of the two swaps, the picker, the create sheet, what the library and an own exercise carry as defaults, the reader of a day's row.

**Round 1** (context-blind, at 211213ff8; 0 P0, 0 P1, 3 P2, 8 P3; needs changes).
- P2-1, the sets belong to the plan as the reps do (an easy week with two sets got four): true, and the change is smaller for it. The slot keeps its sets; a run is one, and what follows a run takes its own.
- P2-2, the form writes 3 sets for an own run: true, a run is one whatever the row says.
- P2-3, the create door kept the slot's rest and weight: true, it goes through one function now (`createdInSlotOf`).
- P3-1, a rest of 0 became 60: true, 0 stands. P3-2, the slot's type: the stored row's own first, by choice; said in the plan and tested. P3-3, planned against done: true, corrected. P3-4, seven library rows with a text of another kind: OI-766. P3-5: a distance always brings its own, and a walk of 2 km is one set. P3-6: the plan's sentence on UNDO, the comment, the rule row and the registry corrected. P3-7: the gate refused the commit without the entry, so it fires. P3-8: minutes are written "20 min".

**Round 2** (context-blind, at d8c783b1b; 0 P0, 0 P1, 1 P2, 6 P3; needs small changes). Every answer of round 1 stands.
- P2-1, on a planned day the slot's rest stayed between a run, a hold and a carry (four carries with a rest of 0): true. Only a hold for a hold and a run for a run keep it now.
- P3-1 and P3-5, three readings of "a run": one now (`isRun`), by the text in km, however written. P3-2, there and back: said in the plan. P3-3, sets taken away in a swapped slot: said in the plan; the wrong answer there is a missing offer, never one too many. P3-4, "3 min rounds": the text stays on a planned day. P3-6: the sentences corrected, the breaks listed in the diagnosis.
- Its six breaks: a test for each.

**Code review** (at 31d2dd22a; 0 P0, 0 P1, 1 P2, 5 P3): every finding answered, see `docs/reviews/31d2dd22a-review.md`. It takes back one answer of round 1 (P3-5): a carry swapped for a carry keeps the plan. Accepted by the author under the founder's delegation.
