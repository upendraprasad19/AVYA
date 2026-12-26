---
branch: records-one-unit
date: 2026-12-26
plan: docs/plans/records-one-unit.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/ee7709c2f-review.md
---

# Plan-review record: a record is kept in one unit

**Ground truth.** Read at 0fa7b5456 before the change: every caller of the value rule in the app and on the server, the shared fixture, the push of `is_pr`, the finish line, the chart.

**Round 1** (context-blind, at 41833d38f; 0 P0, 0 P1, 3 P2, 6 P3; needs changes). It found no mismatch between list, chart, marks and port.
- P2-1, the marks rewrote history: taken. A mark compares within its unit and does not change with the listed unit.
- P2-2, names typed by their numbers turn by turn: true and now in the plan with a test. The marks no longer turn; the PR card shows the kind last done, said in the plan with the reason. A row dated ahead holds the listed unit until its day: said.
- P2-3, the coach's tools: each session keeps its own value and unit; the rise and the best weight are taken between sessions with a load; a note names the units. Both tools have a test over two units.
- P3-1, breaks on the app's side: see the diagnosis. P3-2: lines and sentences corrected. P3-3: both dead checks are gone. P3-4: the test follows the latest row's change. P3-5: said in the plan. P3-6: the walk is one loop again, with its pauses.

**Round 2** (context-blind, at 55591fcc5; 0 P0, 0 P1, 1 P2, 9 P3; needs small changes). The six histories it walked came out as intended.
- P2-1, two marks of one name and day counted as two in the app and one on the server: one count now (`countPrDays`), with a case in the shared fixture.
- P3-1, the note beside the app's PR: it speaks of the listed sessions, tested with a lighter last session. P3-2, only `ai-proxy` needs a deploy: true, corrected everywhere. P3-3: the coach's day history no longer picks a day's best across units; the recent PRs carry their unit, said in the code. P3-4 to P3-7: the sentences corrected. P3-8, the tie in the shared fixture: not possible, the restore keeps one row per name and day; both sides keep their own test. P3-9: both conditions have a test. P3-10: the runs on GitHub are named.

**Code review** (at ee7709c2f; 0 P0, 0 P1, 0 P2, 5 P3): every finding answered, see `docs/reviews/ee7709c2f-review.md`. Its probes: 600 random histories in the app and 800 between app and server without a difference. Accepted by the author under the founder's delegation.
