---
branch: meal-sync-lost-answer
date: 2026-12-25
plan: docs/plans/meal-sync-lost-answer.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/05d11ff9f-review.md
---

# Plan-review record: a lost answer in the meal sync, and names the database refuses

**Round 1** (v1 with the finished draft at 7ed470870, all of GitHub's checks green; one seat without context): `needs-changes`, 0 P0, 0 P1, 2 P2, 5 P3 and four orders of events no test walked. It ran a bench of its own with late requests: 250 and 1,800 random schedules end equal, `main` fails it. One P2 is kept as it was, with a test for each of the two orders that pull in opposite directions; the other is a limit the plan did not name. Every point and its answer is in the plan's section 8.
**Round 2** (v2 with the draft at f6c64db7e, all checks green; another seat without context): `needs-changes`, 0 P0, 0 P1, 1 P2, 6 P3. The P2 was a real loss the note brought: it knew its own write by the content alone, so a delete here took away another phone's edit when that edit had the same content. The note holds the time as well now; the seat had tried that remedy, it is one text for both sides, and a two-phone test and a table for the function show it. The other six are sentences, line numbers, a missing test and OI-751. Every point and its answer is in the plan's section 9. Nothing else in the design moved, so no third round.
**Breaks.** 36 on GitHub (30 caught; five of the six others have a test now, the sixth was a clause that changed nothing), then eight again on the code after round 1 and ten after round 2, all caught.
**Ground truth.** The engine, the merge, the section, the skip index, migration 181 and the fake server were read at d40375f4a; the reviewer checked F1 to F5 against the code and the SQL again. The founder's word is not needed: app only, no live step.
**Code review** (05d11ff9f, all checks green; a third seat without context): no P0, P1 or P2, six P3. It counted all 320 cases of the merge with a note against `main`: 29 differ, each keeps a delete deleted or keeps what the user typed. Fourteen breaks of its own, all caught. Answers in `docs/reviews/05d11ff9f-review.md`.
