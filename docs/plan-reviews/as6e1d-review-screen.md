---
branch: as6e1d-review-screen
date: 2026-12-24
plan: docs/plans/athlete-state-as6e3-review-opens.md
blast_radius: account
review_rounds: 1
tier: ship_dark_build
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/d43624915-review.md
---

# Plan-review record: AS6e-1d, AS6e-3a and AS6e-3b (the screen of the Progress Review, what the free one opens, and Home's word that one can be written)

Three parts of one dark feature, none of use without the others, so one pull request (CLAUDE.md §4.3). `review_rounds` names the lowest of the three: AS6e-1d and AS6e-3a had two rounds, AS6e-3b had one, which is what a build behind an off switch asks for (§4.12.4).

**AS6e-1d** (`docs/plans/athlete-state-as6e1b-review-app.md`, section 5): read twice with the rest of that plan by two independent seats (its review log; record `docs/plan-reviews/as6e1-review-app.md`). Built as section 5 has it. What the code reviews of AS6e-1c changed since is in it: a review never reads the facts of another account, a food line needs one whole week of the log's ask.
**AS6e-3a** (`docs/plans/athlete-state-as6e3-review-opens.md`): round 1 (v1, one seat): `needs-changes`, 0 P0, 3 P1, 9 P2, 5 P3. Round 2 (v2, another seat, with the draft): `needs-changes`, 0 P0, 2 P1, 7 P2, 9 P3. Every finding and what became of it is in the plan's section 9.
**AS6e-3b** (`docs/plans/athlete-state-as6e3b-review-news.md`): its first version was read in both rounds of 3a and got a plan of its own; one round on that (one seat, with the draft and its own copy): `needs-changes`, 0 P0, 0 P1, 4 P2, 6 P3, all answered in the plan's section 6 (off = byte-identical Home and no read, `test/contracts/progress_review_news_behavioral_test.dart`).
**Convergence.** The one P1 of round 2 that lies in 3a is answered by taking a change away, not by adding one; the other of 3a's round 2 is why the closed suggestion (3c) is not built from this plan. Everything stays behind `enable_progress_review`, and what is shown of the suggestions behind `enable_proposals` too.

**Live:** nothing. The founder's words on the 14 days and on every sentence are asked before the flip.
