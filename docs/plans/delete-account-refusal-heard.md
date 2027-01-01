# A refused account deletion is heard of (OI-753)

Branch `delete-account-refusal-heard` · tier L (Edge Function `delete-account`, catastrophic; one screen of the app) · execution mode: inline · diagnose `c753b1`

## 1. What is wrong, for a person

Somebody asks us to delete their account. The server cancels their subscription, takes them off the push list and erases their files. Then the database refuses the last step. They read "Couldn't delete account. Try again or contact support.", without an address, for four seconds, and the next try ends the same way. And we do not hear of it: no alert, no error report, no row in `account_deletion_log`. That is how OI-752 (nobody with a meal could be deleted) stood for a month.

## 2. Facts (read 2026-12-26, `main` at 97b7b1752, again at bb2fcefbb)

| # | Fact | Where |
|---|---|---|
| F1 | Order: subscriptions cancelled, push, files erased, account deleted, RevenueCat customer, log row | `supabase/functions/delete-account/index.ts` |
| F2 | A refusal is a `console.error` and the answer 500 `auth_delete_failed`; any other fault is a `console.error` and 500 `internal_error` | same |
| F3 | A critical row in `alerts` stands on the admin page and starts `alert-critical-notify`, which sends its source, summary and suggested action on by Telegram (its last two runs, 23 and 24 December, answered 200; whether a message arrived cannot be seen from here). The Google Play part of the same function writes such a row when it fails | `revenuecat_leg.ts`, `alert-critical-notify` |
| F4 | The app turns every other failure into one general sentence and reports nothing | `delete_account_screen.dart` |
| F5 | A deletion whose answer is lost (the line drops, the time limit of 150 seconds) has often gone through. The next try meets a 401, because the user is gone, and reads "Your session expired" (OI-431) | same |
| F6 | The sign-in service answers a deleted user's own token with 403 `user_not_found`, and a second deletion with 404 `user_not_found` | tried on GoTrue v2.195.0, 2026-12-26 |
| F7 | The same `catch` holds the clearing of the device after a deletion that SUCCEEDED: a fault there read "Couldn't delete account" to somebody whose account was gone | same |

## 3. The change

**Server** (`refused.ts`). From the moment the user's confirmation is checked, a watch runs over the deletion until the account is gone. It writes one critical alert (source `account_delete_refused`) when

- the sign-in service refuses the last step and still knows the user (`refused`);
- anything else goes wrong, or the last step failed and nobody can say whether the user is still there (`fault`);
- the deletion has not ended 140 seconds after the confirmation, so that it is written before the app and the gateway stop waiting at 150 (`not_finished`). Then the alert says that the account may be gone or not. What it comes to afterwards is told as well: a refusal writes its own row, and the outcome settles this one;
- the account is gone, but a subscription may run on or files are left (`left_behind`). Until now that was one line in the log of deletions, and nobody else can tell us any more.

The alert names the request in its summary; the user's id, the step it stopped at, what was done before (the subscription, Google Play, the files in numbers) and the error's short code are in `context_json`, and the suggested action holds the query that shows it. Never an error's message, never a path. A second one that says the same of the same user within 24 hours is written as `warn`: it stands on the admin page and pages nobody. A report that fails or hangs never changes the answer; with the question for the user it can hold it for nine seconds, and for eighteen when the deletion has run past the 140 (by then the app and the gateway have stopped waiting). The outcome, once told, settles the row that said "runs".

An error of the last step is not believed at once: the line can drop after the deletion went through. The sign-in service is asked for the user; `user_not_found` means gone, and the function goes on as after a success. A bare 404 does not: a gateway without a route answers so too. Without a readable answer, or when the deletion itself got none (the line dropped, a gateway spoke), nobody is told that the account is still there (a gateway that refuses with a 4xx cannot be told from the service; then the account is there in truth); the app then reads `internal_error`.

**App** (`services/account_deletion.dart`, so that a test can run it; the screen hands in the steps). `deleteAccountErrorCode` and `deleteAccountErrorText` say what is known and no more:

| Case | Sentence |
|---|---|
| The server answered `auth_delete_failed` | "The deletion stopped partway: your account is still here, but part of your data, such as photos, may already be gone. Write to upendra@icanbefitter.com and we'll finish it." |
| Any other 500, no answer, a time limit, 503, 504, 546 | "We couldn't confirm the deletion. Check your connection and try again, or write to upendra@icanbefitter.com." |
| The account is gone, this device could not be cleared | "Your account is deleted. Some of its data may still be on this device: clear the data of this app or website to remove it." |
| Too many attempts | "Too many attempts. Please wait an hour and try again, or write to upendra@icanbefitter.com." |

After any failure the app asks the sign-in service who it is. "No such user" means that the deletion went through: the device is cleared and the user is signed out, as after a success (OI-431). No answer is no proof, and nothing is cleared.

Once the account is gone every step on the device runs, whatever became of the one before: until now a sign-out without a network left the push identity on the phone, kept the user on the screen and said the deletion had failed. The user hears only of data that is left. The push identity, the shop's identity and the one of the crash reports go first: what is reported after that names nobody (unless one of them did not end in its time), and the shop does not ask again for the customer the server has just deleted. Each of these steps has five seconds: the shop's own sign-out can wait for the network for a minute.

What the user cannot settle alone stands for ten seconds instead of four, the sentence about data on the device too; the address is on the Profile page too. What the user cannot settle alone (not: an expired session, too many tries, a wrong confirmation) goes to our error reports. A fault after the deletion goes to Crashlytics only, not on the web: our own report needs a user who exists.

The case "couldn't cancel your subscription" is gone: the server has not sent it since `a2c8e6`.

**The order stays: files first.** Weighed: the account first, the files after it. Then a refusal would cost nothing, but a function that is cut off between the two (its limit is 150 seconds, and many photos take time) would leave the photos of somebody who no longer exists, and nobody could ask for them again. As it is, the user still has an account and presses the button once more. What made refusals likely goes with OI-752 (pull request 673), and its check on every pull request fills every table and deletes the user.

**What this does not do**

- A function that is killed for its memory or its computing time writes no alert. The app says that it could not confirm the deletion, and its error report comes.
- A token older than an hour can no longer ask who it is: such a late try after a deletion that went through still reads "Your session expired".
- The user's id stays in `alerts` until somebody takes it out by hand (the suggested action says so), and in `account_deletion_log`. An app that is killed between the server's answer and the clearing of the phone, and a second phone, keep a session of nobody. Both: OI-763.
- With the switch `disable_gentle_function_retry` set, the app sends the call again on 502, 503 and 504, as every other one. The question for the user covers that.
- Two requests at the same time, or a second try after the first one's answer was lost: the later one finds nobody, takes that as gone and ends as a success. The log of deletions then holds two rows for one account.
- The Google Play part writes an alert of its own at each try, before the account is deleted. Its text no longer says that the account is gone.

## 4. Tests

`refused_test.ts` (14): the row and what is in it; a second of the same kind; a look for it, or a write, that fails, throws or hangs; once for a request; nothing once the account is gone; the one that does not end, and what is told after it; what is left behind; the code; the error of the last step; where the user is; and where the function starts, feeds and ends the watch (source).
`account_deletion_test.dart` (10): every way the server and the sign-in service can answer, what runs on the device and in which order, what is reported, each case, each sentence. `delete_account_screen_test.dart`: what the screen hands in (source).
**The real function**, as it is now, was run on this machine against PostgREST 12.2, GoTrue v2.195.0 and Postgres 17 (2026-12-26): a plain deletion (200, no alert, one log row); a refused one twice (500 both times, a critical alert with the step `account` and a `warn` for the repeat, no log row); one whose answer was dropped on the way (200, the user gone, one log row, no alert); one where `alerts` answers 500 (500 for the user, the log line says why).
**Breaks:** in the diagnosis.

## 5. Order of the live step

1. Two reviews, code review and Hermes pass (catastrophic tier), GitHub green, merge. The app half is live in the web app with the merge.
2. The founder's go for the deploy of `delete-account`. Best after OI-752 is live.
3. After it: read the function back (both files, the source `account_delete_refused`); one throwaway account without a meal deletes itself: 200, no alert. A refusal cannot be made on purpose without harm, so the alert is proven by the tests and the run on our own machine.
4. Way back: the archive of the version before, on the founder's word.
