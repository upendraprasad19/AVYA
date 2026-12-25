---
branch: flip-coach-reads-log
date: 2026-12-25
plan: docs/plans/flip-coach-reads-log.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: pending
---

# Plan-review record: the coach reads the Captain's Log and the open suggestion (`enable_coach_athlete_state`)

**Round 1** (v1, one seat without context): `needs-changes`, 0 P0, 1 P1, 5 P2, 7 P3. The P1: a revert reaches no installed app, and the server's switch took only the text away and left the key; the server's half takes the key with its text now. **Round 2** (v2, another seat): `needs-changes`, 0 P0, 0 P1, 2 P2, 9 P3, no defect in `lib/`. Both P2 are about the exit test: it could not be run as written, and it did not ask the questions whose wrong answer is dangerous. Each question is a request of its own that the app's code builds, with what is right and wrong written beside it.
**Ground truth.** Read on `main` at 6bddf9dd7 with the switch-ons and the server's half before this one, and again on 2026-12-25 on d40375f4a, with those merged: C1 to C6 hold. The exit test has 47 questions: sixteen about forgetting (`docs/plans/coach-memory-loose-ends.md`), nine from the code review.
**Convergence.** After round 2 the additions were tests alone, and they run; eleven breaks, all caught. The code review brought two small changes in `lib/` (plan, section 11): no second send for another account, and no text of an error in the report; ten breaks more, all caught.

**The founder's answers.** The page "Captain's Log Switch-On" with its ten decisions: approved on 2026-12-25. On the same day at 15:56 IST, "Ok" to: "May I switch on the suggestion cards, and then the calorie cards, the coach reading the log and the Progress Review one after the other, in the web app without waiting for your look on the phone?"

**Still open before the merge** (section "Goes in only after" of the plan): the deploy of `ai-proxy` from the merged server's half, with the live version and the two texts it must hold, and the exit test on that version, with its requests and its answers. Both need the founder's go of their own. This line goes when they stand here.
