---
reviewed_at: 2026-12-27T01:25:38+05:30
staged_against: 6ea6921a2419399efb9de8980b101e243762a40b
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, unawaited_no_error_sink, guard_without_its_mirror, test_green_for_wrong_reason, moved_cites]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; all six findings answered
---

# Code Review — 678f046ac..6ea6921a2 (OI-763 part 2, second-phone-sign-out)

Summary: 0 P0, 0 P1, 1 P2, 5 P3. The clearing itself is sound for a user who never deletes an account: it needs `signedOut` with reason `sessionExpired`, then the sign-in service's `user_not_found` (or `bad_jwt` plus this phone's own note). All other answers change nothing. The one real defect is in the note's removal (Finding 1).

## Finding 1 — P2 — writer_reader_drift
- **file:line:** lib/features/profile/services/account_deletion.dart:73 (`accountStillThere`), :135-139 (`stillThere()` call); test/features/profile/account_deletion_test.dart:48-53 pins it
- **claim:** `accountStillThere` says the account is there for every code except `generic`/`cleanup`, so it includes `session_expired`. That code is a 401 of `delete-account` (supabase/functions/delete-account/index.ts:129,149, "unauthenticated") or the client's own "No active session". Neither says the account exists. A 401 is exactly what a deletion that already worked answers on the retry (OI-431). Sequence: try 1 deletes the account but the answer is lost (`generic`, the note stays); the user retries later (or the screen stays open); the library has dropped the session, so `asked` is null and `getUser(null)` throws `AuthSessionMissingException` (= `unknown`); code `session_expired`; `accountStillThere` is true, so `stillThere()` forgets the note. The refusal event was already swallowed by `ownDeletionRunning`, the session is gone, the note is gone: nothing will ever clear this phone, and the screen tells the user to "sign out, sign back in". The plan (section 3, point 3: "an answer that the account is there, from the server") is false for this code.
- **verification:** read `deleteAccountErrorCode` (:24-31 `session_expired` from 401 / 'No active session'), `runAccountDeletion` (:128-141), the EF's two 401 returns; the test asserts `accountStillThere('session_expired')` is true. `rate_limited` (429, after auth and quota) and `confirmation_token_mismatch` (after auth) do prove the account exists; `session_expired` does not.
- **suggested-fix:** keep the note on `session_expired` unless the sign-in service answered `there` (only `refused` and the other post-auth codes, `rate_limited`, `confirmation_token_mismatch`, forget it on the server's word alone). Change the test's list accordingly and add the sequence above as a test (generic, then session_expired with an unknown answer: the note stays).
- **status:** fixed: `session_expired` says no longer that the account is there (`accountStillThere`); the sign-in service alone takes the note away then. By itself that left the phone as it was, because nothing came back to the refused session: with Finding 2 it is looked at when the screen ends. The whole course is a test.

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/deleted_account_watch.dart:106-111 (`ownDeletionRunning` return), lib/features/profile/screens/delete_account_screen.dart:100,139
- **claim:** A refusal that arrives while the delete screen waits is dropped for good (`last = null` was already set, no later look). The screen's own course covers it only when its question is answered. When the screen ends without an answer (offline, `generic`) and the library has already dropped the session, nothing asks later: the data of a possibly-deleted account stays, as before the change. Also `DeletedAccountWatch.ownDeletionRunning = false` (:139) is not in a `finally`; `runAccountDeletion` says it never throws, but `report` is a caller-supplied callback, and an exception there leaves the watch off for the life of the process (fails towards the old behaviour, silently).
- **verification:** read attach (:92-115) and the screen (:96-139); the event is consumed before the flag is read again.
- **suggested-fix:** `try { ... } finally { ownDeletionRunning = false; }`; and when the screen ends with a code other than null/cleanup and `currentSession == null`, hand the last token to the watch for a later look (or leave the note and let the next start look).
- **status:** fixed: the watch keeps the look at a session refused meanwhile, and `ownDeletionEnded` starts it unless the phone is clear. A `finally` is not needed: `runAccountDeletion` never throws (its own contract, tested), and nothing stands between it and the call.

## Finding 3 — P3 — test_green_for_wrong_reason
- **file:line:** lib/app.dart:63-75 (the `signOut:` closure and its catch), lib/core/services/supabase_service.dart:197-202 (the reload's `.catchError` body)
- **claim:** Both are pinned only as text prefixes. Two breaks left every test green (all 6 allowed files, 0 red):
  1. app.dart `return SignOutOutcome.unrecovered;` in the catch changed to `return SignOutOutcome.completed;`.
  2. supabase_service `.catchError((Object e, StackTrace st) => unawaited(ErrorTelemetry.recordNonFatal(...)))` replaced by `.catchError((Object e, StackTrace st) {})` (a failing reload is no longer reported; the record's P3-7 answer says it is). The text pin in two test files ends at `.catchError(`.
- **verification:** run in my copy of the tree: `deleted_account_clears_the_other_phone_behavioral_test.dart` 36 passed, `hive_web_signout_wipe_behavioral_test.dart` 25 passed for break 2; the first file for break 1.
- **suggested-fix:** extend both source pins to the full closure text (`return SignOutOutcome.unrecovered;`, `reason: 'cross_tab_sign_out_reload'`), or move the closure body into a function in `leave_deleted_account.dart` that a test calls with a throwing sign-out.
- **status:** fixed: both handlers are pinned to their last word, the report and the outcome.

## Finding 4 — P3 — test_green_for_wrong_reason
- **file:line:** lib/core/services/deleted_account_watch.dart:42-51 (`_write`), :113 (`Future.wait([_settled, ...])`), :127 (`&& askedHere`)
- **claim:** Three behaviours have no assertion. Breaks that stayed green: (a) `_write` ends with `rethrow` (a note that cannot be written then stops the deletion: `remember` runs inside `askServer`'s try, so the request is never sent, and the user sees "couldn't confirm"; the doc comment says it never stops a deletion); (b) `_settled = Future.wait([_look(...)])` (two refusals: the web page reloads after the second look only, not after both, which the record's P3-7 answer calls "every look is waited for"); (c) `if (answer == AccountAnswer.there)` without `&& askedHere` (an answer for a session of A takes away the note of B who asked on this phone).
- **verification:** each applied alone to my copy; 36/36 (a), 36/36 (b), 36/36 (c) on the big file; (a) also 12/12 and 35/35 on the two profile files.
- **suggested-fix:** (a) a test with a closed `configBox` that runs `runAccountDeletion` through the screen's `askServer` shape, or an extracted `rememberThenAsk` function; (b) two refusals with the first `onGone` pending, `settled` must wait for both; (c) a `there` answer with the note of `_b`: the note stays.
- **status:** fixed: a test each: a closed `configBox`, two refused sessions, an answer for somebody else.

## Finding 5 — P3 — blast_radius_mismatch
- **file:line:** lib/core/services/hive_user_session.dart:639 (`_wipeFailures.clear()`), lib/features/auth/services/leave_deleted_account.dart:170-173
- **claim:** `lastWipeFailures` is one static for the whole process, cleared by every call of `_deleteAllFilesForCurrentUserLocked` (also the ones that return at once with nobody open, which the test pins as intended). `leaveDeletedAccount` reads it after `await done`, i.e. after `auth.signOut()` and `unbindSessionIdentity()` have run. Any other wipe call in that window (the ownership handler in `main.dart`, a second sign-out run) empties the record of a failed wipe, and the notice says "cleared" for a phone that still holds files. Narrow, and it fails in the honest-to-the-user direction only when no one else wipes.
- **verification:** read :637-641 and the test "A wipe that finds nobody open has nothing left over either".
- **suggested-fix:** keep the failures of the wipe that belonged to this sign-out: let `deleteAllFilesForCurrentUser` return them, or snapshot `lastWipeFailures` in the `signOut` closure right after the wipe step.
- **status:** fixed: the failures are kept by user (`wipeFailuresOf(uid)`); a wipe of somebody else, or with nobody open, changes nothing about them.

## Finding 6 — P3 — moved_cites
- **file:line:** docs/sot_registry.yaml:19578 (`account_deletion_asked_by` writer `delete_account_screen.dart`, `line_range: 115-130`); docs/diagnoses/2026-12-26-second-phone-keeps-a-deleted-account-c4a96e.md:13 (`line: 121`)
- **claim:** the writer of the note is `DeletionAsked.remember` at delete_account_screen.dart:107 inside `askServer` (:104-109); the range 115-130 holds `stillThere:`, `release:` and the OI-51 comment; line 121 of the diagnosis is a comment line. The flag `ownDeletionRunning` is at :100 and :139. A range that starts inside the method rather than at its signature is stale by the review skill's own rule.
- **verification:** `grep -n "DeletionAsked\|ownDeletionRunning" lib/features/profile/screens/delete_account_screen.dart` gives 100, 107, 115, 139.
- **suggested-fix:** `line_range: 96-139` (the method body of `_onConfirmDelete` from `final messenger`), diagnosis `line: 107`.
- **status:** fixed: the method's whole range, and the lines of the diagnosis.

## Triage

All six are true. None was a false alarm. Finding 1 needed more than its suggested fix; the rest was done as suggested. Sixteen new breaks were run on the changed code; the table stands in the diagnosis.

## Seat notes

K1 Result: no lib line changes anything for a session that ends for another reason, except one extra `GET /auth/v1/user` on a `sessionExpired` refusal (answers `there`/`unknown`/`tokenRanOut` clear nothing) and, on the web, the page reload now waits for that question (at most ten seconds; before, 500 ms). `_wipeFailures.clear()` and the `debugCloseBoxForTests` call run in every wipe; the hook is null in a release. The reload wiring has the same error path as before (the timer's try/catch is replaced by `.catchError`, same reason string, see Finding 3).

K2 Result: clean except Findings 2 and 4. The stream is gotrue 2.27.1's `ReplaySubject` (gotrue_client.dart:94): replayed events rebuild `last` from `initial`, so a refusal before the attach is still seen; first `initialSession(null)` leaves `last` as `initial`; a `signedOut` with `ended == null` returns; two refusals chain through `_settled`; a refusal during the question is looked at on its own (`last` was nulled at the first). `tokenRefreshed` forgets the note only for the same user; the screen's own `remember` comes after `ensureFreshToken`, whose refresh event is delivered one microtask hop after `add`, before the await returns, so it does not forget its own fresh note (I could not run a real timing probe: reasoned from `_AsyncBroadcastStreamController`). `settledAtMost` 40 s covers 10 s + 23 s (20+3) + 4 s on the web, leaving about 3 s for `openForUser`: tight, and a sign-out at its ceiling is cut by the reload (the old reason for the wait). `enabled` fails open when `migrationBox` is unreadable (tested, intended). `ownDeletionRunning`: Finding 2 (no `finally`; the screen left or the app paused changes nothing, a kill resets the static).

K3 Result: Finding 1 (`session_expired`). Otherwise as planned: `gone` proceeds to the cleanup; `there` and the server's post-auth codes forget the note; `tokenRanOut` forgets only with a `refused`-type code; `generic` leaves it. The token: the screen asks with the live session's token, else the one it checked before the request (`asked`), else `getUser(null)` throws `AuthSessionMissingException` = `unknown` (the old code also failed there, so it is no worse). A deletion that worked: the note dies with `configBox` in `clearAllData`; if `clearDevice` fails (`cleanup`) it may stay, harmless (the uid is never used again). A mid-deletion renewal (the EF still running, the auth user not yet deleted, within 150 s) forgets the note by design; not new.

K4 Result: clean. Checked every await of `leaveDeletedAccount`: `signedInNow()` is read before `openForUser`, after it, and `signOut()` starts with no await between that read and `TeardownGate.capture()`; a sign-in after that is handled by the gate (`departingUid = authUid() ?? owner = uid`; `_stepMayRun` per step). The files deleted are those of `currentOwnerFullId`, which equals `uid` on every path that reaches `signOut()` (open == uid, or opened here and rechecked). Nobody open: `openForUser(uid)` then wipe; `flushForSignOut` returns at once without a live user (sync_service.dart:619-620); `clearAllData` fails its seven user boxes under the guard (seven `recordNonFatal`, telemetry noise, accepted in the plan) and clears `configBox`/`syncBox`; the wipe does the rest on native and web. If B signs in while `openForUser(uid)` runs, A's boxes stay open under B until B's `openForUser` closes them (same as any owner switch). `openForUser` throwing leaves the phone as it was and reports once. A new notifier caller passes the DERIVED sweeps `signout_callers_use_outcome_test` (first test: statement `final outcome = await ...`, referenced) and the identity-release sweep (catch releases). Not run (outside my six files).

K5 Result: `lastWipeFailures`: cleared at the top of every locked wipe, before the owner-null return; the superseded return leaves it empty but `currentOwnerFullId != null`, so `cleared` is false; the skipped-step case is `superseded`, not `completed`. Web path adds the root only after both attempts fail. Second wipe: Finding 5. `debugCloseBoxForTests` inside the native wipe is `null?.call(...)` in a release: no change.

K6 Result: clean except Finding 3. The attach order is not needed for correctness (the reload timer fires 500 ms after the event; `settled` is read then), the pin is stricter than required. Web: with no deleted account `settled` is completed or the question's length; a second tab gets a broadcast `signedOut` with no reason, so the watch ignores it and the reload runs at once; the 40 s cap holds; `onGone` is cleared in `dispose`, symmetric with the set. Unsafe order only if the watch were attached after the cross-tab listener and the event came with no 500 ms gap: it does not.

K7 Result: round 1 and 2 answers are all in the code and tests (service always asked, `migrationBox` switch re-read, `cleared` only after `completed` + owner null + no failures, 40 s and 4 s, `stillThere`, the second `signedInNow`). New holes from the answers: the `stillThere` answer treats a 401 as "the account is there" (Finding 1); `ownDeletionRunning` swallows the event without a later look (Finding 2); `_wipeFailures.clear()` per wipe (Finding 5).

K8 Result: all six allowed files green at HEAD (36, 12, 35, 25, 22, 6 tests). Six breaks of mine, not in the diagnosis: red: removing `onError` on the watch's listener (1 red); green (gap): app.dart catch returns `completed`; the reload `.catchError` empty; `_settled` not chained; `_write` rethrows; `&& askedHere` dropped. Details in Findings 3 and 4. Every break was put back (`git status` clean after each).

K9 Result: false statements found: plan section 3 point 3 / rule row "an answer that the account is there, from the server" (true for 429 and the mismatch code, false for `session_expired`: Finding 1); the registry range and the diagnosis writer line (Finding 6). Checked and true: "40 tests"/"83 tests" (36+12+35), the six-key list in the plan, OI-763 text (the one-hour limit is stated), the rule row's tests, naming_conventions row, `ownSignOutRunning` cite 196, the app.dart range 45-147.

## Not done
- No probe test written (Finding 1 follows from the test's own assertion and the EF's code; Finding 2 from the code).
- The microtask-order claim in K2 (the screen's note is not forgotten by its own refresh event) is reasoned from the Dart broadcast controller, not run.
- Not run (outside the six allowed files): the DERIVED sweeps `signout_callers_use_outcome_test`, `signout_unbinds_sdk_identity_test`, the registry/gate scripts, `check_sot_registry_parity`, the config-key scans (`user_scoped_hive_keys_writer_to_reader_test` could name the new `configBox` key; I did not check it).
- No real GoTrue: the answer codes (`user_not_found`, `session_not_found`, `bad_jwt`) and the API-version body shape (`code` as a string under `2024-01-01`; the test stub sends `error_code` with no version header) are taken from the diagnosis, not tried.
- No device or web run; the snackbar on the real sign-in screen (the messenger above `navigatorKey.currentContext`) was read, not seen.
- The OneSignal/Crashlytics release in the catch and the router redirect while `signOutInProgress` is up on `/sign-in` were read, not exercised.

## Tuning entry
- **2026-12-27** - blast-radius account - 6 findings; 0 false_alarm; tuning: none. (Pattern for the skill: a retry-after-lost-answer code that a server derives from authentication, a 401, must not be read as proof the object exists; and a source-grep pin that ends at `.catchError(` leaves the handler body free.)
