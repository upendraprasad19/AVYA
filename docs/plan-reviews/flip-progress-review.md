---
branch: flip-progress-review
date: 2026-12-25
plan: docs/plans/flip-progress-review.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/ea0ab7411-review.md
---

# Plan-review record: the switch-on of the Progress Review (`enable_progress_review`)

**Round 1** (v1 and its draft, one seat without context): `needs-changes`, 0 P0, 0 P1, 4 P2, 7 P3: what the screen shows without a connection, the way back, sleep and steps in a reduced review, a spoken line that the code did not have. **Round 2** (v2 and its draft, another seat): `needs-changes`, 0 P0, 0 P1, 4 P2, 10 P3: the start without a connection, when the work on the phone stops, a condition nobody could have met as written, and what the founder's page left out. Every point and its answer is in the plan's sections 8 and 9.
**Ground truth.** Every place that read the switch and every test that named it was read in the tree with the switch-ons before this one; what Home's line costs was measured with a year and with two years of logs; the published privacy policy was read on 2026-12-24.
**Convergence.** Both seats found the code sound. Round 2's points are answered in the text, by one spoken line, one sentence under Privacy & Permissions and four tests (sixteen breaks, sixteen red); none needs a new design. Nothing is open.
**The founder's word** on the page "Captain's Log Switch-On" (decisions 6 to 9: when a weight change is too fast, our own sentences, the one free review and what it opens, no reading without internet), in chat on 2026-12-25, about 01:20 IST: "Number 1, OK to the page on captain's log switch. Yeah, OK to the page." And that it goes into the web app without the look on the phone: asked "May I switch on the suggestion cards, and then the calorie cards, the coach reading the log and the Progress Review one after the other, in the web app without waiting for your look on the phone?", 15:56 IST: "Ok".
**The order.** The question named the coach before the review. The coach waits for four server deploys, each with a go of its own; the review waits for nothing, so it goes first. Neither uses the other.
**The server's half** is live since 2026-12-25, 16:33 IST, and its check with three accounts is done (`docs/plan-reviews/flip-progress-review-server.md`, "Live"). Its step 7 is this landing's: the web build of the app's half, on our own machine, signed in as the free account F, showed F's stored review, with the numbers in their places, and "This was your one free review. It stays here."

**Live:** nothing on the server by this merge; the server's half is there (`docs/plans/flip-progress-review-server.md`). The app's part is live in the web app with the merge.
**The code review** (one seat without context, `docs/reviews/ea0ab7411-review.md`): 0 P0, 0 P1, 1 P2, 6 P3, 14 breaks of its own, three not caught. The P2 is the order: three texts are true only with the calorie cards, so those are merged first. Every point and its answer is in the plan's section 10; seven breaks for the answers, all red.
