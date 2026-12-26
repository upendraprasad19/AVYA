---
branch: flip-one-forecast
date: 2026-12-25
plan: docs/plans/flip-one-forecast.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/5b92e2b42-review.md
---

# Plan-review record: the switch-on of the one goal sentence (`enable_one_forecast`, OI-711)

**Round 1** (v1, one seat without context): `needs-changes`, 0 P0, 4 P1, 6 P2, 3 P3: the list of tests was incomplete, two proofs would have been lost with a deleted test, and the photo's height rested on a wrong promise. **Round 2** (v2, another seat, which built the plan's nine steps in its own copy): `needs-changes`, 0 P0, 1 P1, 4 P2, 5 P3: one more red test, and the sentence was measured without the style it is drawn in. Every point and its answer is in the plan's sections 7 and 8.
**Ground truth.** Every place that prints the sentence and every test that names the switch was read on `main` at 251d65805 with the switch-on before this one.
**Convergence.** Round 2's points are answered in the draft and by tests; none is open. After the two rounds the change was carried onto main with pull requests 642 to 653; nothing in it was decided anew.
**The founder's word** on the page "Captain's Log Switch-On" (decision 1, the words; decision 2, one sentence about the goal date: it stands on My Targets, the Journey card keeps what has been lost or gained, and on Reports it is the same sentence for every range), in chat on 2026-12-25, about 01:20 IST: "Number 1, OK to the page on captain's log switch. Yeah, OK to the page."
**Order.** This branch stands on `flip-goal-change-stamp`, which merges first.

**Live:** nothing on the server. A merge puts it live in the web app.
