---
branch: delete-cancels-subscription
date: 2027-01-02
plan: docs/plans/delete-cancels-subscription.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
existing_code_checked: true
verdict: pending
---

# Plan-review record: deleting an account stops its subscription

**Ground truth.** The function, its Google Play part, the mirror, the hourly job, the app's screen and the live tables read on 2027-01-02 at 7ca8f8a6f; the official pages of RevenueCat, Google, Apple and Razorpay read the same day.

## Round 1 (context-blind seat on d1bb9ef30, CI green): needs changes, 0 P0, 0 P1, 2 P2, 9 P3

| Point | Answer |
|---|---|
| 1, P2: with the mirror switch off a failing job run ended "success", and a fault in a job did not count as a try, so nobody would ever be told | True. Both fixed, both tested |
| 2: "the customer is deleted" when our table has no row (F1) is false | Not so. That return needs the secret to be unset; it is set live, and then the old code ended in `cancelled:0` and deleted the customer. F1 stays |
| 3: a refused cancel of a refunded entry counted as over, unseen by the second look | True. The special case is gone |
| 4: a job could cancel the plan of an account whose deletion was refused after all | True. The job looks for the account first |
| 5: no limit over all requests | True. 60 seconds for the stores in the deletion, 20 in the hourly job, 3 for each trip to our database |
| 6: wording | The record of payments says "If you ever paid"; the Google Play line says that we ask first when it cannot be stopped. The sentence of an older app cannot be changed |
| 7: our own read fails twice, and somebody without a plan reads that it was not stopped | The text now says that we could not confirm that none is running, which is true in both cases |
| 8: the old path is not kept | Decided in the plan: it is the defect. An alert "kept" is settled when the account goes later |
| 9, P2: which form of the transaction id RevenueCat takes after a renewal | Unknown, and the docs do not say. Both forms are tried; the live proof waits for a renewal first and the log says which was taken |
| 10: whether and how soon `unsubscribe_detected_at` stands | Part of the live proof |
| 11: renewals of Google Play are not recorded one by one, and no amount is kept | True. The order id finds them at Google. Whether that is enough is a question for the founder's accountant |

After it: 61 deliberate breaks of the server code in a copy, 54 noticed; seven tests were added, then all 61 were.

## Round 2 (another context-blind seat, on 13540859c, CI green): needs changes, 0 P0, 0 P1, 3 P2, 6 P3

| Point | Answer |
|---|---|
| 1, P2: a job asked for again keeps its old `created_at`, so the hourly run could drop it while the deletion is under way | True. It is written anew each time |
| 2, P2: RevenueCat knows no Play purchase, our own row says one renews: nobody was told, and the old code had cancelled by our row | True, and brought in by this change. The plan is cancelled by our row's id; a refusal keeps the account, and the job carries the id |
| 3, P2: taken each time and never shown: a job without an end, then a false alarm | True. Done after a day of cancels that were taken; a refused one never is |
| 4: the time added up | The plan holds the worst case now. Our own read, the push step and the customer have a limit. The seat's 20 s for a cancel begun at the last moment is 6: a try checks the time too |
| 5: a try that ran out of time should not count | Not taken: a job that is always slow would then never be heard of |
| 6: "try again" uses up "delete anyway" | True. Five tries of its own |
| 7: an account that is kept after one of two renewals was stopped | True, and said in the plan; the user is not told of that part |
| 8: the second form hides the first refusal | True. Both codes stand |
| 9: a slow write can still land, so "cancel it by hand now" may be false | The alert says to look for the row first |

After it: 78 deliberate breaks of the server code, all noticed; the migration rehearsed again with its seven.
