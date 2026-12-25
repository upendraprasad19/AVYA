# Switch on, the Progress Review's server half (`PROGRESS_REVIEW_BUILT` goes)

Programme: Captain's Log, wave 4, the server's part (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS6c and AS6d). Built dark by `docs/plans/athlete-state-as6c-progress-review-server.md`, `-as6d-review-safety.md` and `-as6e1b-review-app.md`, each after its own independent reviews. OI-300. Status: v3 (both reviews answered, sections 9 and 10; step 7 of the check added after them, for the app's half). One Edge Function changes; no migration, no app file. It goes before the app's half (`docs/plans/flip-progress-review.md`), which needs the deploy. **Moved ahead on 2026-12-25:** it stands on `main` with the Captain's Log on (pull requests 654 to 656), before the suggestion and calorie cards; nothing in it needs them, and nothing in it waits for a phone. The pull request touches `supabase/functions/**`, so its push and its merge each start a live test run. Execution: inline, one worktree.

**In one sentence.** The constant that made `progress-review` answer `disabled` to everybody goes; the function then judges safety, says where a user stands, and writes and stores a review, as built and tested.

**Goes in only after** all of:
1. `user_profile.goal_changed_at` exists in the live database (pull request 643, its migration): the safety check reads it, and without it every call is `try_later`;
2. the founder's yes to the page "Captain's Log Switch-On" (decisions 6, 7, 8 and 9: when a weight change is too fast, our own sentences, the one free review, no reading without internet), quoted in the review record;
3. the record says `review_rounds: 2`, `verdict: converged`, `bpass: accepted`; GitHub's checks are green; live tests are allowed again.
**Live only with** one deploy of `progress-review` on the founder's own go (section 6). No app asks the function until the app's half is merged.

## 1. What a user sees
Nothing, on any day: every installed app and the web app still have `enable_progress_review` off, and an app that is off sends no request. What a user will see is in the app's plan, section 1. One exception: a debug build of ours with the switch on in the developer panel gets real answers from the deploy on, and its "write it" spends that account's one free review.

## 2. Facts (read again on `main` at 0fb8002a4, 2026-12-25)
- S1 `progress-review` v1 is live since 2026-12-24 and answers `disabled` to every signed-in call. It is the version before the server's own safety check (AS6d-1), the `status` question (AS6e-1b) and the day the goal changed (pull request 643).
- S2 The constant is read in one place, with the env switch `DISABLE_PROGRESS_REVIEW`; `deps.built` is a seam for tests only.
- S3 The app knows the answer `disabled` (`progress_review_answer.dart`, `paused`): its page is then the one line "Reviews are paused for now.", without parts and without a button; Home tells nobody anew, and a line it already shows stays for the rest of its three days. So the env switch is worth keeping, and one name for "off" is enough.
- S4 The table `progress_reviews` is live and empty (migration 221). The service role may read and add rows, nobody may change or delete one; they go with the account.
- S5 From the deploy on, somebody with a valid login can call the function without the app. They can only store their own review, once for the period, made of our sentences, the numbers they sent and the names they typed for their lifts (free text of up to 60 characters, which stays in a reduced review; the app sends the library's names); the body is at most 10,000 characters and every value has limits (`contract.ts`). No AI model is called, so a call costs up to six small reads and one write. There is no limit on how often somebody may ask (section 7).

## 3. What is changed
**P1** `progress-review/index.ts`: the constant, `deps.built` and their condition go. With `DISABLE_PROGRESS_REVIEW` at exactly "true" every signed-in call answers `disabled` before anything is read. The file's head says who calls it and what the switch does.
**P2 No user id in the log, and not what a finding says** (both reviews). `readProState` (`_shared/subscription.ts`) printed the text of an error when the read of the subscription broke on the way; it holds the address of the request, with the user id in it. It prints the code, the kind or the name of the error now (diagnose `86fca1`); `clean-orphan-media`, its other caller, takes the change with its own next deploy. The function's own line says how many findings were sent, no longer which: "weight down" beside a time and a request id is more than the line needs.
**Not changed:** the contract, the order of the steps (login, the off switch, body, user, safety, period, stored review, write), the sentences, the quota, the safety rule.

## 4. Tests
The case "as shipped: off for everybody" goes. The off switch is asked for both questions (a review, the status): the login is checked, then nothing is read; without a login it is still 401; "1", "True" and an empty value are not off. The recorded answers the app's reader is held to are the same file, unchanged: `disabled` in it now comes from the env switch. `progress_reviews_migration_test.dart` pins the one condition and that the file asks for three settings and no more: this switch and the two of its database client. New after review 1: switched off, a body of any size is not read; the list of weigh-ins is cut where the request cuts it, and the last of 28 daily ones decides, so a limit under 28 is seen; somebody who wants to gain is not flagged for a low target weight; a subscription read that breaks prints no user id, whichever way it breaks.
Before the commit: `deno check` of the function, its tests and `_shared/subscription.ts`; no hook runs it.
Mutants on a copy: see section 8.

## 5. Documents
The ledger's entry to `resolved:`, and the order in the entry of the app's half; `SECRET_INVENTORY.md`, `sot_registry.yaml`, `ai.md`, `coach-one-rule.md` (four rows), `supabase/functions/CLAUDE.md`, `functionality-flow.md` (PROF-28), OI-300. They say "switched on in the code, live with its deploy"; the commit that closes the deploy takes the second half out. The version of before (v1) is saved already. After the deploy: the new version's archive under `backups/edge_function_payloads/progress-review/`.

## 6. The deploy, the check with real accounts, the way back
- **The deploy** goes from the host shell (its files hold the nested path `_shared/tools/iso_date.ts`), from a `main` that holds this change, with `verify_jwt` true. Read first, all read-only: the names of the secrets (management API; `DISABLE_PROGRESS_REVIEW` must not be there), the column `goal_changed_at`, and the grants of the service role on `progress_reviews` (read and add, not change or delete). Read after: the version and `verify_jwt`.
- **From the deploy to the end of the check** anybody with a login could call the function by hand; no app does. That is why the check comes at once.
- **The check** is asked for with the deploy, because it writes to the live project. It uses **three accounts made for it** and nobody else's: F (free), P (free, with a subscription of two days written for it) and N (without a profile). They are made through the project's own interface, with passwords made on the spot. No app uses them before step 7, because an app that signs in writes a profile and sends its own over ours. Each signs in like any user, and each call carries that login. F and P get a profile and weigh-ins of a healthy adult, written with their own login. Every request says `safety_flags: []`, so that the server's own safety check runs and not the phone's word, and one for a review carries five findings: about the goal, about weight, about logging, about protein, and a lift; a `status` carries none, or it is a 400. **Rehearsed on 2026-12-25** on our own machine, with a throwaway database, the project's own sign-in and REST servers and the function of this branch: steps 1 to 5 and the clean-up gave every answer of the table (without the platform's part: its 401, the wait of step 1 and its log).

| Step | Right |
|---|---|
| 1. the way back: `DISABLE_PROGRESS_REVIEW` = `true` stands before the deploy; `status` of F; then it is taken out, and `status` again until the answer changes (up to ten minutes, because a warm instance can hold the old value; then a new deploy of the same code) | `disabled`; then `state` |
| 2. no login; the project's public key as login (the signed token the app uses today); F's login with P's id in `for_user` | 401 of the platform; 401 of the function, with a `request_id`; 409 |
| 3. F: `status`, `review`, `free_review`, `free_review` again | `free_lifetime` and not done; `confirm_free` and no row; stored, one row; the same review, one row |
| 4. P: `status`, `review` | this month's period; stored, one row |
| 5. F, with its review stored, in turn under 18, underweight, losing fast (its profile and weigh-ins are changed with its own login); and N: `status` and `free_review` each time | `status`: `reduced: true` and no review. `free_review`: `reduced: true`, `stored: false`, the lift is there, and no finding of the goal, weight, logging or protein; F's stored review is not shown |
| 6. the function's log of these calls, and one record of the platform | no user id, no value, no name and no finding in ours; what the platform's own record holds is written down. A failed read cannot be made to happen here: that its line holds no user id is what the tests prove |
| 7. the app itself, for its own half's condition 3: F's profile is a healthy adult's again and says that the sign-up is finished; the web build of the app's half, on our own machine and not published, is signed in as F and its Progress Review is opened | the page shows F's stored review and "This was your one free review. It stays here." So the app's own request, with the app's own login, arrives, and the app can read what the server sends |
| 8. F deletes its account the way the app does (`delete-account`, its own login) | its review is gone |

  Each text is read by a person and kept in the record.
- **The clean-up:** P and N are deleted through the project's own interface; what belongs to an account goes with it. Then the rows of the three ids are counted in `progress_reviews`, `subscriptions`, `user_profile` and `weight_logs`, and F's in every table with a `user_id` as well, because the app of step 7 sends its own profile, settings and progress: none. One line stays on purpose: `account_deletion_log`, which `delete-account` writes for F.
- **The way back:** the secret `DISABLE_PROGRESS_REVIEW` = `true` (lower case), then `status` calls as in step 1. Or the version before, from its archive, with `verify_jwt` true: it answers `disabled` to everybody. Stored reviews stay in both.

## 7. Risks
- **A safety rule that errs.** It runs over the server's own copy, also when the app sent no flag; a read that fails is `try_later`, never a full review. The copy can be older than the phone's: the phone's own flags count too. It is a rule for people who tell the app the truth, not a lock: a profile and its weigh-ins belong to the user. "Eats very little" is the one reason only the phone knows, because the server has no reading of a complete food day: a caller without the app who leaves it out can get "enough protein" about their own numbers.
- **Somebody without a date of birth, a height or a weight** gets the reduced review until it is there. The sign-up asks all three, so this is an old or a broken profile; Edit Profile fills it in.
- **One review cannot be deleted alone**, only with the account. It holds our sentences, the user's numbers and the names of their lifts.
- **A free user's one review is spent by a call without the app.** Only by themselves, with their own login and the explicit `free_review`.
- **Many calls.** Nothing counts how often somebody asks, and a body that does not say its length is read before it is measured. A call costs no AI model and reads the caller's own rows; the login is needed. Accepted before the store launch; the scale programme's load test is where a limit would be decided.
- **What our log line holds:** a request id of its own, the status, the outcome, the question, how many findings and how many were left out and why, the tier, whether that period's review was written, how many flags the phone sent, what the server's safety check said (`clear`, `flagged`, `unknown`), whether the review is reduced, a code or name of an error, and the time it took. No user id, no value, no name, and not which finding or which flag. `flagged` stays: `reduced` says almost the same, and it tells a person without a profile from a flagged one. The platform keeps its own record of each call; the check writes down what is in it.

## 8. Mutants
18 breaks on a copy of the functions, each applied alone, the tests of its file run, the file put back. All are caught.

- **The off switch (0 to 4):** gone; the wrong way round; off for any value; "True" also off; asked before the login.
- **What is now live behind it (5 to 8):** the server's own safety answer ignored, a failed safety read taken as safe, a failed read of the weigh-ins ignored, a free user's one review written without the yes.
- **After review 1 (9 to 12):** the off switch asked after the body is read, one weigh-in read instead of all, the goal not read, the whole error printed again.
- **After review 2 (13 to 17):** a bare text printed when the read throws, the message printed when it answers with an error, 27 weigh-ins read instead of 28, the findings' codes back in the log line, the kind of the error dropped from it.

## 9. Review 1 (one independent seat, 2026-12-24): what was done with each point
0 P1, 6 P2, 9 P3, all taken but for one: no limit on the number of calls is built (section 7 says why). What the screen says when the function is off was wrong in this plan, in the inventory of secrets and in the app's plan; the check with real accounts would have passed without ever asking the server's own safety check; and nobody could have deleted the test rows as written.

## 10. Review 2 (another seat, 2026-12-24)
No P0, no P1, 3 P2, 10 P3; 26 breaks of its own, four of them green. **Taken:** the user id that still reached the log by the more usual way (P2-1); the check as something one can run, with accounts made for it (P2-2) and steps that fail when the function is wrong (P2-3); the limit of the weigh-ins and the bare text (P3-1); the documents (P3-2; the app's plan is put right in its own second version); the tier of the diagnose document (P3-3); the debug builds, the log line, "eats very little", `deno check`, the ledger's branch, no deletion of one review.
**Not taken:** the sentence "Start your squat a little lighter and build it up again" stays for every drop, whatever the cause: the review's line about a doctor stands on the same page, and the founder reads all sentences on theirs (P3-9). The closed OI-321 ledger is history and stays (P3-2).
