---
branch: retire-predictions-app
date: 2026-12-28
plan: docs/plans/retire-predictions-app.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/87c0c82b5-review.md
---

# Plan-review record: the old Predictions leave the app (AS6f, the app's half; OI-430)

**Round 1** (v1 and its draft, one seat without context): `needs-changes`, 0 P0, 0 P1, 3 P2, 8 P3: a reply in a code fence lost its only tests, nothing held the promise that no request is sent, rules texts still named the deleted code. **Round 2** (v2 and its draft, another seat): `converged`, 0 P0, 0 P1, 0 P2, 9 P3: a constant could walk round the search of the sources, the main paywall was not asked, and some documents were left. Every point and its answer is in the plan's sections 8 and 9.
**Ground truth.** The three places that asked for a prediction, the five stored keys and every user of the deleted code were read in the tree with the switch-ons before this one; the reversed draft gave that tree back byte for byte.
**Convergence.** The second round found nothing that changes what the app does. Eleven breaks, eleven red. Open is only the founder's look at the Captain's Log and the Progress Review in the web app, which is quoted here before the merge.
**Carried** onto the main of 2026-12-28 (plan, section 10): no change of what the app does.

**Live:** nothing on the server; older app versions keep their row until they are updated (OI-210). The app's part is live in the web app with the merge.
**Code review** (87c0c82b5, all checks of GitHub green): converged, 7 P3: three sentences, the date of the closed entry, three things no test held. All answered; four more breaks, each red.
