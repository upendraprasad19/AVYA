---
branch: new-user-walk
date: 2026-12-27
plan: docs/plans/new-user-walk.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/b614490d9-review.md
---

# Plan-review record: what a new user meets on every screen

**Ground truth.** Read at eaafe3596: the sign-in screen and its listener, both `info` answers of the auth provider, onboarding's cloud catch-up and its second attempt, the reload behind Home's Retry and who asks `ownLogsBackForCurrentUser`, every `InputBorder.none` in `lib/`, the export, the theme. Seen in a local web build with a new account.

## Round 1 (2026-12-27, a context-blind seat on 86962f8c0): needs-changes, 2 P2, 8 P3

| Finding | Answer |
|---|---|
| 1 (P2): the reload after onboarding skips the guards of Home's Retry, so it could run beside an open workout | Right. It goes through `RestoreHealth` now (`firstReload`): one request first, not beside a workout or another reload, tried again when the app comes back, off with the retry's switches. The function of its own is gone. |
| 2 (P2): "the plan is uploaded first" is not so | Right. Said as it is: the reload sends what is owed before it reads. The case of an old plan in the cloud is named in the plan. |
| 3 (P3): the wiring test stays green without the flag | The flag is gone: the reload stands right behind each landing, and the test holds the three lines together. |
| 4 (P3): the export on a phone has no test | It has one, over a real folder. A browser that cannot share a file takes it as a data link, and those may be 512 MB long in Chrome and Firefox, more in Safari (MDN, read 2026-12-27); an account's logs are a few MB. The export of the test account worked. |
| 5 (P3): "3 eggs" with the grams of two stays green | The test reads the number in the words. |
| 6 (P3): looks without a test | The hint and the long press have one; the rest is named as looked at only in the closed entry. |
| 7 (P3): the register lacks the new reader | Added, in both entries. |
| 8 (P3): a wrong path and count in the diagnosis | Corrected. |
| 9 (P3): a profile change in the seconds of the reload can be put back | As at every start; named in the plan. |
| 10 (P3): two fields of the coach's workout card write their border another way | No second frame; their look is the app's own field. Left. |

## Round 2 (2026-12-27, another context-blind seat on 0e7f757d2): converged, 6 P3

| Finding | Answer |
|---|---|
| 1 (P3): of a weigh-in only the row is safe, not the profile's weight | Right; said in the plan. |
| 2 (P3): five breaks stay green | The seven days as an upper bound, their use in the sheet and the file's name have a test. The telemetry line and the second condition of the listener change nothing a user sees. |
| 3 (P3): a reload that could not run waits for the app to come back | Meant so, as for Home's Retry. |
| 4 (P3): the health sheet at 320 wide with doubled text is too high, before this change too | It scrolls now. |
| 5 (P3): the retry after ten seconds writes the first account's answers into the next one's row | An old fault, repaired here: it stops when the account is another one. |
| 6 (P3): two calls, not three | The record of round 1 says "each landing"; there are two. |
