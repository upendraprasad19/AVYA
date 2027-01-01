---
branch: delete-account-refusal-heard
date: 2026-12-26
plan: docs/plans/delete-account-refusal-heard.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/e9b5bd0630d4-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-26-hermes-delete-account-refusal-heard.md
---

# Plan-review record: a refused account deletion is heard of

**Ground truth.** The function, its Google Play part, the alerts table and the app's screen read at 97b7b1752; the refusals themselves seen live on 2026-12-25.

## Round 1 (2026-12-26, context-blind seat on the staged tree 07479e3f, base bb2fcefbb): needs changes, 0 P0, 3 P1, 7 P2, 6 P3

| Point | Answer |
|---|---|
| F1: a function that is cut off by its time limit writes no alert | True. The watch writes one after 140 seconds and says that the account may be gone or not. A kill for memory or computing time stays unheard on the server; the plan says so |
| F2: the alert's reader sees no user, and "subscription cancelled, files erased" can be false | True. The summary names the request, the action says where the user's id is, and `context_json` holds what was done before: the subscription's state, Google Play, the files. No claim is left |
| F3: the closure that builds the report is not tested | True. It is gone; `watchDeletion` is started with the client and two ids, and its test reads the row it writes |
| F4: an error of the last step after the deletion went through | Fixed: the sign-in service is asked (`userIsGone`), and the function goes on as after a success. Seen on this machine with a dropped answer |
| F5: a hanging report holds the user's answer | Fixed: three seconds for each of its two requests |
| F6: no flood control, and "five an hour" is not exact | Fixed: one open alert for a user in 24 hours. The sentence is gone |
| F7: the report of a fault after the deletion is hardly ever delivered | True, and left so: Crashlytics has it on a phone. The plan says what it is; opening `log-client-error` to callers without a user for this is not worth it |
| F8: the steps after the deletion share one `try`; a box that could not be cleared is not noticed | True, and it could keep a deleted user on the screen. Each step runs on its own; `clearAllData`'s answer is read |
| F9: a 401 after a deletion that went through reads "session expired" (OI-431) | Fixed, and OI-431 closed: the app asks the sign-in service who it is. Tried on GoTrue v2.195.0 |
| F10: "reaches the founder" is not verified | Right. The plan says what is known: the admin page, and a Telegram job whose last two runs answered 200 |
| F11: the sentences | "Stopped partway" says that something was done. The address can be read on the Profile page too; no button |
| F12: a dead case, `razorpay_cancel_failed` | Taken out |
| F13: a status of 0 hides the name; the step "exception" says nothing | Fixed: the name, and the step the deletion stopped at |
| F14: one reason for several cases in the error reports | Accepted: the report holds the answer itself |
| F15: documents | OI-752 and OI-753 stand on the branch of pull request 673, which lands first. The rest is corrected; the alert has a registry row |
| F16: the user's id stays in `alerts` | Accepted, as for the Google Play part; the plan says that nothing cleans those rows up today |
| Its five breaks that nobody noticed | Each is caught now |

## Round 2 (2026-12-26, context-blind seat on the staged tree, base c8f5f34fc): needs changes, 0 P0, 0 P1, 5 P2, 7 P3; no third round

| Point | Answer |
|---|---|
| P2-1: in a browser the error's code can only be read when the sign-in service lets the version header be read | Looked at live, one read without a user: `access-control-expose-headers` names `X-Supabase-Api-Version`. Nothing to change |
| P2-2: any 404 counts as "gone" | True. Only `user_not_found` does |
| P2-3: the alert does not lead to its own details | True. The action holds the query, where the refusing table is named, how to delete, and what to do afterwards |
| P2-4: a repeat is dropped without a word | True. It is written as `warn` |
| P2-5: the Google Play alert says "Account deleted" before it is | True, reworded |
| P3: the id and the paths in the alert | Numbers instead of paths; the id: OI-763 |
| P3: the report of the device goes out before the identity is released | True. The identities go first |
| P3: nine seconds, not six; a later report does not wait for the late one | It waits; the seconds stand in the plan (nine, eighteen after the 140) |
| P3: a `not_finished` stays open after the end | It is settled |
| P3: any 500 reads "stopped partway" | True. Only `auth_delete_failed` does |
| P3: the retry switch; the names; OI-431's text | Written down |
| Its six breaks that nobody noticed | The source, the 140 seconds, the double report, the action's text and the 404 have an assertion; the three seconds are shown by the tests that give their own |

## Code review and two deep reviews (same tree): 0 P0, 0 P1, 3 P2, 18 P3

They found the same places: a rejection without a value read as success (`errorOf`), the late alert that swallowed the outcome, the paths in the alert, the sentence for every 500. New: a failed cancellation or files that stay after a deletion that went through are heard of now (`left_behind`). Each point stands with its answer in the review file and the report of the deep pass.

## Last review of the answers (2026-12-26): 0 P0, 0 P1, 0 P2, 8 P3

| Finding | Answer |
|---|---|
| 1 A later report waits for the late alert: held by no test | Held now, with the order of the writes |
| 2 "Nine seconds" is wrong after the 140 | Corrected in the plan and the rule file |
| 3 The row that says "runs" stays open after a refusal | Settled once the outcome is told; left open when it could not be told |
| 4 The release of the identities can hold up the clearing of the phone | True, and the one that mattered. Five seconds a step |
| 5 "Still there" after an error that was no answer | True. Only after an answer of the service itself, by its status |
| 6 Two steps 9 in payment.md; "sent only once"; the count of P3 | Corrected |
| 7 Two requests at once | Written down in the plan |
| 8 The crash reports hold the id too | Added to OI-763 |

The same seat then read the answers: seven held, of 2 one sentence was left; 3 P3, all of them wording (the reports after a step that did not end, a 4xx of a gateway, the "ten before"). Corrected.
