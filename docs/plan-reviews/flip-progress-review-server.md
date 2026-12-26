---
branch: flip-progress-review-server
date: 2026-12-24
plan: docs/plans/flip-progress-review-server.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/bea46d923-review.md
---

# Plan-review record: the Progress Review's server half (`PROGRESS_REVIEW_BUILT`)

**Round 1** (v1, one seat without context): `needs-changes`, 0 P0, 0 P1, 6 P2, 9 P3. The check with real accounts would have passed without asking the server's own safety check, the test rows could not have been deleted as written, what the screen says while the function is off was wrong, and a broken read of the subscription printed the user's id. **Round 2** (v2, another seat): `needs-changes`, 0 P0, 0 P1, 3 P2, 10 P3: the fix of that log line covered the rarer of two ways (now both, diagnose `86fca1`); the check could still not be run, and three of its steps would have passed with a function that is wrong. The check uses accounts made for it now, and each step says what is right. 26 breaks of the seat's own; the four green ones have a test each.
**Ground truth.** Read on `main` at 6bddf9dd7 with the switch-ons before this one. Live on 2026-12-24: `progress-review` v1 (`verify_jwt` true), the table `progress_reviews` with no row.
**Convergence.** The second round changed one log line, one count and the text of the check; the function's answers are byte for byte the recorded ones. 18 breaks, all caught. The column `goal_changed_at` is live since 2026-12-25 (migration 223, pull request 643). Open is the deploy with its check.
**The founder's word** on the page "Captain's Log Switch-On" (decisions 6 to 9: when a weight change is too fast, our own sentences, the one free review, no reading without internet), in chat on 2026-12-25, about 01:20 IST: "And you were saying still waiting on me. Number 1, OK to the page on captain's log switch. Yeah, OK to the page."
**Moved ahead.** The plan was written on a `main` with the card switch-ons before it. On 2026-12-25 the change was carried onto `main` without them (0fb8002a4); no file of `lib/` is in it, and the only place that needed a hand was one line about the order in the ledger. The code review reads the carried text.
**The code review** (one seat without context, `docs/reviews/bea46d923-review.md`): 0 P0, 0 P1, 0 P2, 6 P3, 12 breaks of its own, all caught. A comment block of the ledger that the carry-over had lost is back; four texts are corrected; the off switch stays strict.
**The check was rehearsed** on 2026-12-25 against a throwaway database with the project's own sign-in and REST servers, on our own machine: the first time this function answered real logins. Steps 1 to 5 and the clean-up gave the answers of the plan's table.

## Live: the deploy and the check, 2026-12-25
**The founder's go**, in chat, 16:21 IST: "May I deploy the Progress Review's server function (progress-review) to the live AVYA project and check it there with three test accounts? Yes".
**The deploy.** From `main` at bda1ded71 (14 files), at 16:33:54 IST, `verify_jwt` true, as version 3; archive `backups/edge_function_payloads/progress-review/v3_bda1ded.json`. Setting or removing a secret raises the version number of every function by one without new code, so it answered as version 4 after step 1. Before it, read only: the secret was not there, the column `goal_changed_at` was, the service role could read and add in `progress_reviews`, no review and no account of an earlier check was left.

| Step | What came |
|---|---|
| 1. the way back | with `DISABLE_PROGRESS_REVIEW` = `true`: `disabled`. After its removal the first call, 4 seconds later, answered `state` |
| 2. whose call | no login: 401 of the platform; the public key as login: 401 of the function with a `request_id`; F's login with P's id: 409 |
| 3. F, free | `free_lifetime`, not done; `confirm_free` and no row; stored, one row; the same review again, one row |
| 4. P, PRO | the period `pro_2026-12`; stored, one row; P cannot read F's review and cannot write one by hand |
| 5. who may not see goal, weight and food | F at 16 years, F underweight, F losing fast, N without a profile: `status` reduced and without a review, `free_review` reduced and not stored, the lift there, no word of goal, weight, logging, protein or food. F healthy again: the stored review comes back |
| 6. what is written down | our 19 lines hold a short id of the request, the outcome, counts, and `clear`, `flagged` or `unknown`: no user id, no value, no name of a lift, no finding. The platform's own record of a request holds the account's id, the caller's address and city, and the sizes, not what was sent or answered |
| 7. the app | the web build of the app's half signed in as F: the review with its numbers in their places, and "This was your one free review. It stays here." |
| 8. F deletes its account | `delete-account` answered success; the login no longer works; no row of F in any table with a `user_id`, in `auth` or in the storage |

**The texts, read by a person.** The full review (F and P, the same facts): "At your current pace you will reach your goal around 25 Mar 2027." "Bench Press improved, from 60 kg × 8 to 65 kg × 8." "On 28 of 28 days you logged more than a single meal." "On average, your days of food are short of protein. Of your main meals, breakfast brings the least." "Your weight is going down by about 0.3 kg a week." Next four weeks: "Add a protein food to your breakfast." "Keep building Bench Press in small steps." Below it the line about the doctor. The reduced one (the four cases of step 5): the sentence about the lift, "Keep building Bench Press in small steps.", and the doctor's line.
**The clean-up.** F deleted itself in step 8. Deleting P and N in the database tool needs a click that never reached the founder's screen (two tries ran out), so both deleted themselves the same way as F, at 17:51 IST, with the founder's yes in chat: "as comfortable. i'm near my machine so i can accept that too". After it: 0 rows of the three in 52 places (every table with a `user_id`, `users`, the sign-in tables, the storage), no review in `progress_reviews`, no account of the check. Three lines stay in `account_deletion_log`, on purpose.
