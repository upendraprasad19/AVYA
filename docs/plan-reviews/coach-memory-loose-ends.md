---
branch: coach-memory-loose-ends
date: 2026-12-25
plan: docs/plans/coach-memory-loose-ends.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/54403696af77-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-25-hermes-coach-memory-loose-ends.md
---

# Plan-review record: the chat memory, three loose ends (OI-746, OI-747, OI-748)

**Round 1** (v1, one seat without context): `needs-changes`, 0 P0, 3 P1, 7 P2, 5 P3. v1 asked for a refused chat again by halves: a refused message that cannot be embedded would have been asked for every night for ever. It also put the sentence about forgetting into the byte-pinned manual and promised that a fact leaves the summary. **Round 2** (v2, another seat, with the draft): `needs-changes`, 0 P0, 1 P1, 4 P2, 6 P3. The P1: the flag v2 used is the last attempt's alone, so a busy first model beside a second one that refuses would have given up a full batch. Both rounds are written up in the plan's last two sections.
**Ground truth.** Read on the tree of pull request 663 and on `main` at e89a00346, which holds it: the files this change touches are the same in both. The live facts (no exhaustion alert of this job, 2 accounts with 50 messages or more, the nights' rows) were read from the project on 2026-12-25; Google's documentation on the same day.
**Convergence.** v3 takes every point of round 2 into the code or the text. The mechanism is the one round 2 read; what is new is the stricter flag, which can only delete less, the wording of one paragraph, and the loop as a function of its own. 49 breaks on the server, all caught; 7 in the app, one of them without an effect. The code review and the Hermes pass (three seats, each with a skeptic) read the staged tree after the full local suite had passed on it: 0 P0, 0 P1; their answers are in the plan's last section, with 17 breaks more, all caught.
**No founder decision is in it.** The three points come from the Hermes pass of 663. A real way to delete single things stays a product decision and stays in OI-746. Each deploy is its own go.
