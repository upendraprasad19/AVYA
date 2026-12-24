---
branch: flip-captains-log
date: 2026-12-24
plan: docs/plans/flip-captains-log.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/2da7e9250-review.md
---

# Plan-review record: the switch-on of the Captain's Log (`enable_captains_log`, OI-299)

**Round 1** (v2, one seat without context): `needs-changes`, 0 P0, 1 P1, 4 P2, 9 P3: the open question of the mark beside "Going down", how often Home computes the log, the page before a new phone has its rows, a test a wrong place would pass, the way back. **Round 2** (v3, another seat): `needs-changes`, 0 P0, 0 P1, 3 P2, 7 P3: the cards under the waiting line still counted from zero, the real guard had no test, the founder had not been shown the mark and the new sentence. Every point and its answer is in the plan's section 7.
**Ground truth.** Every place that reads the switch and every test that names it was read on `main` at 6bddf9dd7 with the two switch-ons before this one.
**Convergence.** Round 2's points are answered in the draft and by tests (25 breaks, 25 red); none is open. After the two rounds the change was carried onto main with pull requests 642 to 653; nothing in it was decided anew.
**The founder's word** on the page "Captain's Log Switch-On" (part 1, every sentence of the log; decision 1, the words; decision 3, who gets no mark beside "Going down"; decision 5, what a free user gets: the whole log; decision 6, when a weight change is too fast), in chat on 2026-12-25, about 01:20 IST: "Number 1, OK to the page on captain's log switch. Yeah, OK to the page."
**Order.** This branch stands on `flip-one-forecast`, which stands on `flip-goal-change-stamp`; they merge in that order.

**Live:** nothing on the server. A merge puts it live in the web app.
