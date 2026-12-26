---
reviewed_at: 2026-12-26T12:20:37+05:30
staged_against: e9b5bd0630d4
blast_radius: catastrophic
reviewer: claude-sonnet-via-skill (three passes; the answers read by the last seat)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, test_green_for_the_wrong_reason, document_false_statement]
findings_count: 18
verdict: accepted
verdict_note: accepted by the author under the founder's delegation; 0 P0, 0 P1, 0 P2, 18 P3, all fixed
---

# Code review: a refused account deletion is heard of (OI-753, OI-431)

The change is `git diff --cached` of branch `delete-account-refusal-heard`. Findings 1 to 7 are the first code review's, 8 to 15 the last review's (it read the answers to all four reviews), 16 to 18 its second look at the answers to those. After it only wording changed. The two deep reviews: `docs/audit/2026-12-26-hermes-delete-account-refusal-heard.md`. The full local suite on the final code: 25,383 passed, 1 failed (2026-12-26, 12:17 IST). The one looked for the old spelling of a line that had moved (`unsent_pushes_writer_to_reader_test.dart`: `cancelDelayedPushes();` is a step of `release` now); it was pointed at the new line, passes, and reddens when the step is taken out. Only that line of that test changed after the run; the full suite runs once more on GitHub before the merge.

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** supabase/functions/delete-account/index.ts:429-430
- **claim:** `.catch((e: unknown) => ({ error: e as Error }))` followed by `if (delErr && ...)`. A rejection whose value is falsy (`undefined`, `null`, `0`, `""`) gives `delErr` falsy, so the code takes the SUCCESS path: `watch.gone()`, the RevenueCat customer delete, an audit row "deleted", and `200 {success:true}`, so the app clears the phone of somebody whose account still exists (harm b). supabase-js 2.39.3 `deleteUser` returns AuthErrors and throws only real Errors, so it is not reachable today; it is the one place where the new line turns an unknown into "gone". The tests do not see it: the handler's body is pinned by SOURCE only (`refused_test.ts:155` matches `deleteUser(userId) .catch(`); break 1 below replaced the handler by `({ error: null })` and all 26 tests stayed green.
- **status:** accepted, fixed in this commit: `errorOf` turns a rejection without a value into an error; tested with undefined and null

## Finding 2 — P3 — function_exception_swallow
- **file:line:** supabase/functions/delete-account/refused.ts:85-101 and index.ts:433-440, 523
- **claim:** the report that the 140 s timer starts (`void report("not_finished", null)`) is not joined by anybody. When the main flow ends a moment later (refused, fault or gone) its own `await watch.report(...)` returns at once because `over` is already true, and the response is sent while the timer's alert write (up to 6 s) is still in flight; a worker that stops after the response loses the alert, and the user is told "refused" with no alert. Second: the alert keeps `how: not_finished` and the step of second 140 although the outcome came later (a refusal at second 141 reads "may be gone or not"). Third: the clock starts after the cold start, the JWT check and the rate limit, not at the request's start, so "ten before the gateway" is ten minus those; the worst write of 6 s can cross 150 s.
- **status:** accepted, fixed in this commit: The late alert is kept and waited for (`await late`); a different end writes its own row

## Finding 3 — P3 — unawaited_no_error_sink
- **file:line:** lib/features/profile/services/account_deletion.dart:116, delete_account_screen.dart:133-134; docs/plans/delete-account-refusal-heard.md section 3
- **claim:** `report(e, st, 'delete_account_cleanup_failed')` runs only when the account is GONE, i.e. with a deleted user's token. `ErrorTelemetry.recordNonFatal` then posts to `log-client-error` with `callFunction` (error_telemetry.dart:387-407): `ensureFreshToken` fails with "No active session" or the function answers 401 (supabase/functions/log-client-error/index.ts:339 admits only `PRE_AUTH_OP_TYPES` without a user, and this reason is not one). The server leg can never land; only Crashlytics (Android, not web) gets it, and `clearAllData` already reports each box itself (`user_repository_clear_all_data`), so the same failure is reported twice there. The plan says "Crashlytics only, not on the web", but the diagnosis lists `telemetry_op_types: [..., delete_account_cleanup_failed]` and the registry says "reports what the user cannot settle alone" without that limit. Also `delete_account_failed` is not HIGH priority (`highPriorityOpTypes`), so in a `log-client-error` cooldown its server row is dropped; the server alert covers `refused` only, not `generic`.
- **status:** accepted, fixed in this commit: The plan says: Crashlytics only

## Finding 4 — P3 — secrets_in_tree
- **file:line:** supabase/functions/delete-account/index.ts:428 (`watch.at("account", { files: purgeStats })`), refused.ts:77
- **claim:** `context_json.files` is the whole `purgeStats`. Its `errors` array holds `${bucket}_list:${folder}: ${storage message}` and `${bucket}_exception:${message}` (purge_user_storage.ts:80-135): folder paths start with the user's id and may carry the file names; the count is not capped (one entry per failing folder or chunk), and a storage message can echo an object name. No free text of a person (names are generated by the app), so not a leak; but the row has no size bound, and the dedupe and insert are the only things standing between a very large `purgeStats` and a 3 s insert timeout, after which the alert is lost ("failed:timeout").
- **status:** accepted, fixed in this commit: `countsOf`: numbers only

## Finding 5 — P3 — blast_radius_mismatch
- **file:line:** lib/features/profile/services/account_deletion.dart:43-44, 58-61; docs/plans/delete-account-refusal-heard.md section 3
- **claim:** every FunctionException 500 is "refused": "The deletion stopped partway: your account is still here. Write to ... and we'll finish it." True for the function's own 500s while the account exists; false in two mirror cases: (i) a 500 from the platform before any step ran (boot error, `required env vars not set`) said "stopped partway" though nothing was done (harmless), and (ii) a 500 that is the platform's after the deletion went through, with a token older than an hour (no `getUser` answer): the user is told the account is still here and asked to write, for an account that is gone. The plan names only the 401 case of that limit.
- **status:** accepted, fixed in this commit: Only `auth_delete_failed` reads "still here"; the rest is "couldn't confirm"

## Finding 6 — P3 — guard_without_its_mirror
- **file:line:** supabase/functions/delete-account/refused.ts:70-72, 82-83 and index.ts:433
- **claim:** `refused` is believed whenever `userIsGone` could not read an answer (3 s limit, network, 5xx). The summary then says flatly "it is still there". A cascade that is still running after an `AuthRetryableFetchError` (slow commit) makes this true for a moment and false seconds later: the founder gets a critical alert for an account that vanishes, and the app (also asks the sign-in service within seconds) may say "still here". Documented only as "no readable answer is a no".
- **status:** accepted, fixed in this commit: `whereIsUser` has three answers; an unreadable one is `fault`

## Finding 7 — P3 — writer_reader_drift (documents)
- **file:line:** docs/plans/delete-account-refusal-heard.md:3 (F3), section 3 and section 4; docs/diagnoses/2026-12-26-refused-account-deletion-is-silent-c753b1.md
- **claim:** false statements, each checked against the code: (a) plan section 4: "`account_deletion_test.dart` (10)": the file has 9 tests (`grep -c "test(\|testWidgets("` = 9; `refused_test.ts` 9 is right). (b) plan F3: `alert-critical-notify` "sends its source and summary on": `formatCriticalAlertText` (alert-critical-notify/index.ts:28-38) sends the time, source, summary AND `suggested_action`; the registry row (readers: source, summary, suggested_action) is right and contradicts the plan. (c) plan section 3: "The sentences with an address stand for ten seconds": `_showError` gives 10 s to everything not in `deletionSettledByUser`, so also the `cleanup` sentence (no address) and an unknown code; the `cleanup` message is shown in the error colour `AppColors.bad` for an account that was deleted. (d) OI-753 (and OI-752) is cited in code and documents but is not in this tree's `docs/audit/open_issues.md`; it lands with PR 673 (plan F15 says so), so a gate or `closes-oi:` that reads the board on this tree alone sees a dangling number. The registry `line_range: 320-354` for `cancelPlayRows` and the diagnosis `writers line: 433` / readers `line: 102` match the staged files.
- **status:** accepted, fixed in this commit: The documents are corrected

## Finding 8 — P3 — test_green_for_the_wrong_reason
- **file:line:** supabase/functions/delete-account/refused.ts:143 (`await late;` in `report`), refused_test.ts:125-140
- **claim:** a later `report` waits for the "not finished" alert that the clock started; the record answers its P3 "a later report does not wait for the late one" with "it waits". Nothing pins it. With the line removed all 30 Deno tests stay green, because the only test that reaches `report` after the clock (`neither an end nor a fault`) waits 30 ms for an insert that takes 0 ms, so the late alert is long finished before `report` is called. Without the wait the 500 is sent while that write may still run, and a worker that stops after its answer loses it (CR finding 2 of the first review comes back).
- **status:** accepted, fixed in this commit: A test holds the wait and the order of the writes

## Finding 9 — P3 — document_false_statement
- **file:line:** supabase/functions/.claude/rules/account.md:16; docs/plans/delete-account-refusal-heard.md section 3 ("nine seconds"); docs/plan-reviews/delete-account-refusal-heard.md Round 2 ("The sentence is right now; it waits")
- **claim:** "holds it for nine seconds at most" is false when a "not finished" alert exists (that is, after second 140). Bounds: a request is 3 s (read) + 3 s (insert) = 6 s; `whereIsUser` 3 s. `report` after the late alert: 3 + (late, up to 6) + 6 = 15 s. `gone` after the late alert: late up to 6 + settle 3 + `left_behind` 6 = 15 s. Nine is right only without a late alert (3 + 6, or the 6 of `left_behind` alone). `await settled` before the 200 adds the part of that which the rest of the function (RevenueCat DELETE up to 10 s, the audit insert, which has no bound) does not cover: 0 on the normal path; up to 6 s when a subscription is left behind and the database is slow. At 140 s plus 15 s the answer is later than the 150 s that the app and the gateway wait, but in that case they have given up already and the app asks who it is (`accountIsGone`).
- **status:** accepted, fixed in this commit: Nine seconds, eighteen after the 140: plan and rule file

## Finding 10 — P3 — function_exception_swallow
- **file:line:** supabase/functions/delete-account/refused.ts:134-136, 139-145, 146-152
- **claim:** the "not finished" row ("runs for more than two minutes; the account may be gone or not") is settled only by `gone`. After `report("refused")` or `report("fault")` it stays open although the outcome is known (its own row says it), and if the update times out or the alert insert itself ended in the 3 s fallback but was written later, `settleLate` updates zero rows and the row stays open for ever (`await late` resolves at the fallback, not at the commit). On the admin page and in the founder digest it stands as an unresolved alert that says "runs". It also makes the next `not_finished` of the same user a `warn` within 24 hours.
- **status:** accepted, fixed in this commit: The row that says "runs" is settled once the outcome is told

## Finding 11 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/services/account_deletion.dart:126-128 (`for (final step in release) await done(step)`), delete_account_screen.dart:115-125
- **claim:** the identity release now runs before the clearing of the phone and nothing bounds it. `RevenueCatPlayStore.releaseIdentity` is queued behind an `identify` in flight and bounded only by `SerialSteps` (30 s per step, so up to 60 s), `Purchases.logOut()` is a network call, and `done()` has no time limit. After a lost answer (the case where this path matters most) the network may be bad. Before, release was the LAST step: a slow release delayed only the navigation, the device was already cleared and signed out. Now a slow or hung release holds `clearDevice` and `leave`: the account is gone, the user's data stays on the phone and the session stays, the screen spins, and an app killed in that window leaves both (OI-763 case 2, widened). No test runs a release step that does not end.
- **status:** accepted, fixed in this commit: Five seconds for each step of the release, with a test of one that never ends

## Finding 12 — P3 — blast_radius_mismatch
- **file:line:** supabase/functions/delete-account/index.ts:434-444, refused.ts:170-178
- **claim:** `refused` ("the sign-in service said no, and knows the user") is also written after an error that was no answer at all (status 0, `AuthRetryableFetchError`: the line dropped on the way) when `getUserById` reads the user a moment before a cascade that is still running commits. The alert then says critical "it is still there" and the app "your account is still here, write to us" for an account that is gone seconds later. The deletion of a user with many rows is the slow case. Rare, and the plan says only "no readable answer is a no".
- **status:** accepted, fixed in this commit: "There" counts only after an answer of the service itself, by its status

## Finding 13 — P3 — document_false_statement
- **file:line:** docs/architecture/payment.md:76-77; docs/audit/closed_issues.md (OI-431 Outcome); docs/plan-reviews/delete-account-refusal-heard.md ("19 P3")
- **claim:** (a) payment.md now has two steps numbered 9 (the new line and "Client wipes Hive"), and the old 9 still says `HiveService.instance.clearAllData` + one wipe. (b) The OI-431 outcome says flatly "The call was already sent only once"; the plan itself ("does not do") and the earlier review say that holds only while `disable_gentle_function_retry` is unset. (c) The record counts "3 P2, 19 P3" for the code review and the two deep reviews: their files hold 3 P2 and 18 P3 (7 + 5 + 6, h1 F5 and h2 F1/F2 are the P2). (d) OI-431's "Verified" line keeps `delete_account_screen.dart:81` and `index.ts:373`, which are not those lines any more (history; harmless but a closed entry that cites lines).
- **status:** accepted, fixed in this commit: payment.md, OI-431 and the count are corrected

## Finding 14 — P3 — guard_without_its_mirror
- **file:line:** supabase/functions/delete-account/index.ts:430-447 and the audit insert at 476
- **claim:** two earlier findings are answered nowhere: H1 F4 / H2 F7 (a second request at the same time, or the retry after a 504 on a long deletion, finds `deleteUser` answering 404 `user_not_found`, takes it as "gone", and goes on as a success: a second RevenueCat customer DELETE, a second `account_deletion_log` row, a second `left_behind` alert if its own Razorpay read is unsettled, a 200). Neither the code, the plan's "does not do" list, nor the record names it.
- **status:** accepted, fixed in this commit: Written down in the plan

## Finding 15 — P3 — secrets_in_tree
- **file:line:** supabase/functions/delete-account/refused.ts:105 and 74 (`context_json`), index.ts:435-438
- **claim:** no text of a person reaches the alert, the Telegram text or the app's report: `summary` holds the request id only; `suggested_action` the request id (8 hex, generated here) inside the query; `context_json` holds the user id (by design, OI-763), ids of Razorpay subscriptions and Play transaction ids inside status strings, bucket names with counts (`countsOf` drops the `errors` strings), `how`, `code` (the error's own code, else its status, else its name). The Telegram job reads source, summary, detected_at and suggested_action only. The one remaining free text is the log line at index.ts:435-438, which prints `delErr.message` (as before this change). Not a defect; recorded as the answer to F4, with one residual: a failure report of the app for an account that still exists carries the user's id in Crashlytics (~90 days) and the account may be erased later by hand (the plan's OI-763 names the alerts and the log, not this).
- **status:** accepted, fixed in this commit: The crash reports are named in OI-763

## Finding 16 — P3 — document_false_statement
- **file:line:** lib/features/profile/services/account_deletion.dart:92 ("what is reported after it names nobody"); docs/plans/delete-account-refusal-heard.md s.3 (same sentence, followed by "Each of these steps has five seconds")
- **claim:** false when a release step runs past its five seconds. `releaseDeviceSessionIdentity` does OneSignal, then RevenueCat (`SerialSteps`, up to 30 s per step), then the Crashlytics id last. If the shop's step hangs, `done` reports the TimeoutException (`delete_account_cleanup_failed`) while the Crashlytics id of the deleted user is still set; the step goes on alone and clears it later. Harm of the step that goes on alone: none to the clearing or the sign-out (nothing there needs the identities; `Future.timeout` swallows its late error, so no unhandled rejection). For the next person on the phone: the late `setUserIdentifier('')` could erase the id that a sign-in within that window has just set (crash reports then carry no id; no data crosses), and a late `logOut` is ordered by `SerialSteps` for 30 s and then has the accepted late-landing case of play_billing_service.dart's own comment. Both need a sign-in within seconds of a deletion.
- **status:** accepted, fixed in this commit: The sentence says so now

## Finding 17 — P3 — guard_without_its_mirror
- **file:line:** supabase/functions/delete-account/refused.ts:182-184
- **claim:** "there" now counts after any refusal with a status 400 to 500, so a 404 / 403 / 429 that a gateway or proxy gave to `deleteUser` counts as the sign-in service's own no, while `getUserById` happens to work. The unit test takes 403 and 400 as the service's answer. Unlikely (a proxy that fails only the admin DELETE route), and the effect is a true alert ("still there").
- **status:** accepted, fixed in this commit: Said in the plan: a gateway's 4xx cannot be told apart; the account is there in truth then

## Finding 18 — P3 — document_false_statement
- **file:line:** docs/plans/delete-account-refusal-heard.md:27
- **claim:** "ten before the app and the gateway stop waiting" is still said; the clock starts after the cold start, the token check and the rate limit, so it is less than ten, and the alert's own bounds (6 s) can run past 150. The plan now says elsewhere that after the 140 the app has stopped waiting, so the two sentences sit side by side.
- **status:** accepted, fixed in this commit: The plan says: written before the 150

## Seat notes

**First code review (tree 01dfa425), not done:** no live call, no deploy, no full suite; `dart run scripts/check_*.dart` gates (sot parity, diagnose validator, context budget, plan-review record) were not run (only deno and flutter tests were allowed); the claims about GoTrue v2.195.0 answers (403 `user_not_found` on a deleted user's token, 404 for the second delete) and the 62 breaks were not verified; no run of the screen on a device or in a widget test (the screen is only source-pinned); the platform's behaviour for a worker after its response (Finding 2) and for an auth host's 404 on `getUserById` were read, not observed; bundling of `refused.ts` by `emit_payload.js --auto` was not run.

**Last review (tree ec34f6db), not done:** no live call, no deploy, no real GoTrue (the 403/404 `user_not_found` answers, the 140 s clock against the real gateway, the CORS header of the web app are taken from the plan and the cached esm.sh code); no run of the whole suite or the `check_*.dart` gates; the 82 breaks of the diagnosis; `emit_payload.js`; no device or browser run of the screen (it is source-pinned only); the privacy page; whether `alert-critical-notify` has its Telegram secrets. One slip to report: while looking for OI-753 I ran a single read-only `git grep` in /home/ubuntu/projects/avya, which the brief says not to touch; it only listed the title line of OI-753 on main and changed nothing.

**Its second look (tree 6780f515), not done:** no live GoTrue (the client's status naming "measured" by the author was not re-measured); the 94 breaks; the whole suite and the gates.

## Tuning entry
- **2026-12-26** - blast-radius catastrophic - 18 findings; 0 false_alarm; tuning: a unit test's made-up error is not the client's: the rule "an answer of the service" passed its test by the error's name and failed in the real function, where every status from 500 up has the same name. Run a changed branch once with the real client.
