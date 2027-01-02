---
branch: as4a4-burn-cards
date: 2026-12-24
plan: docs/plans/athlete-state-as4a4-burn-cards.md
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/8c62c608c-review.md
---

# Plan-review record: AS4a-4, the calorie card and the way back to the formula, dark

**Round 1 (two seats, on v1).** `needs-changes`: seat A 0 P0, 1 P1, 6 P2, 8 P3; seat B 0 P0, 2 P1, 10 P2, 12 P3. An accept of the card back would have been recorded and never written; nothing spoke of pregnancy; "your weight is not moving as you planned" was not what the rule asks. v2: the accept is a switch over the code, one line about pregnancy and a doctor on every card that lowers the target, the words name the two numbers the rule compares, and every card from the weight alone left the unit.
**Round 2 (a fresh seat, on v2 and the draft code).** `needs-changes`: 0 P0, 0 P1, 8 P2, 8 P3. v3: the number on the card is the one the step was worked out on; a stored value of a wrong type is a missing one; UNDO THE LAST CHANGE is gone, because USE THE FORMULA gives everything back in one tap and N5 steps back by itself.
**Mutants.** 40, one at a time in a copy; every one reddened a test but one, which does not compile (the argument is required). Two had stayed green at first (what the Nutrition tab holds after an accept, and after a way back): the tests now read it first.

**Code review** (one seat for AS4a-4 and AS4a-5, `docs/reviews/8c62c608c-review.md`): 0 P0, 0 P1, 2 P2, 10 P3; 10 fixed, 2 accepted with the reason. The ask to log now rests by the 28 days after every change of the target, and a stored height of a wrong type no longer takes the way back away.
**The branch lands four parts, all dark except OI-737.** AS4a-4 (this record), AS4a-5 (`as4a5-ask-to-log.md`, the same review), OI-737 (`oi737-notification-rows.md`, `docs/reviews/40bcddb48-review.md`) and R1 (`r1-usual-start.md`, `docs/reviews/493a7a748-review.md`). Each has its own plan reviews; the three code reviews ran on the branch head with GitHub's checks green. 22 mutants of the fixes, one at a time in a copy: every one reddened a test.
