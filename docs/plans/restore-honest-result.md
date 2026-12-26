# A failed reload must not report success (board item 1c)

Status: v3, after review round 2; built. Tier: platform (sync, auth screen). Execution: inline. No migration, no Edge Function, no change to how a restore op merges.

## 1. The defect (confirmed 2026-12-22, code and live data)
Every step of `restoreFromCloudForUser()` runs in `_safeRestoreOp`, which swallows errors and the 45 s ceiling. Both exits then log
`restore_completed status=success` and return `RestoreResult.success()` (`_restoreFromCloudForUserCore`, `_attemptSingleCallRestore`). The set of failed
streak-critical ops exists (`RestoreFailureCollector`) but only the streak marker reads it. Home then shows the saved copy with no word about it.
Live, 30 days to 2026-12-22: 158 restores said success; 22 of them (9 accounts) had a failed op from `kStreakCriticalRestoreOpTypes`.

## 2. Design
### 2.1 Honest result
`RestoreResult.partial(Set<String> failedOps)`: `succeeded` false, `cancelled` false, `failedOps` an unmodifiable copy, not empty. The other constructors carry
an empty set. At both exits: when `RestoreFailureCollector.current` (new, a copy of the active zone's set) is not empty, log
`restore_completed userId=.. status=partial total_ms=.. path=.. failed=<sorted ops>` and return partial. `failed=` stands last (a test reads `total_ms` near the
name). Cancelled stays cancelled. `kindOf` treats `status=partial` like `status=failed`. A step abandoned at the 45 s ceiling that fails later is not counted.
"Honest" means failures that a step REPORTS; the blind spots in the collector's header stay.
### 2.2 What runs after which result
Only the wrapper's guards wait for a true success: title heal, goal heal, `syncProposalDecisions`, streak marker. They are repeatable and run at the next success.
The background heal (`_healAfterRestoreInBackground`) runs after a partial restore exactly as it did when that was called a success (`RestoreResult.reachedEnd`):
its last step is what makes the tabs show the rows that did arrive. Failed and cancelled: no heal, as before.
### 2.3 Health
`RestoreHealth` (new, `lib/core/services/restore_health.dart`, no widget, does not know `SyncService`): one `ValueNotifier<RestoreStatus>` (issue, last complete time, retrying,
note). `restoreFromCloudForUser()` calls `begin(uid)` and, in its `finally`, `end(token, ..)`, which always takes the run off the list, however it ended. It says something only
when the run was not ended by an account change and its account is both the live user and the open Hive owner. Success clears the issue and stores the time; partial or
failed sets the issue; cancelled, thrown and "no user" change nothing. `_onUserChanged` calls `ownerChanged(owner, liveUid:)`: runs of every OTHER account are dropped for good (A, B, A).
A run of the new owner or of the live user goes on, because the restore at launch begins BEFORE it opens the boxes, and that opening arrives there too.
The time is `userBox['restore_last_ok_at']` (UTC ISO): per account, and not in `workoutBox`, whose length the export counts.
### 2.4 Retry
In `RestoreHealth`, with the probe, the restore plus heal (`restoreAndHealForRetry`) and the workout check bound from `app.dart`. It NEVER starts while a restore is running; the
latch is set before the first await and the check is repeated after the probe. A run older than 15 minutes no longer counts as running.
- First `probeBackendReachable()` (one request, 8 s). No answer: no restore, the gap starts again; by hand the banner says so. This also covers being offline.
- By hand: within 30 s of the last end, during a workout, or beside a running restore the banner says so, and for 30 s only.
- By itself, on `resumed`, from ONE listener in `app.dart`: only with an issue, not during a workout, and only 10, 20, 40, 60 minutes and then every 6 hours (+-30 %, rolled once
  per attempt) after the END of the last restore (the launch one included) or failed probe. A success starts the gaps over. No timer.
### 2.5 What the user sees
`RestoreIssueBanner` (new) inside Home's scrolling list, above the streak warning: a 44 px button, a live region for screen readers. Texts in `lib/core/copy/restore_copy.dart`.
| State | Text |
|---|---|
| a retry runs | Refreshing your data... |
| the restore failed, or 4 or more critical steps did | Couldn't refresh your data. Last refreshed {time}. |
| fewer steps failed | Couldn't refresh some of your data. Last refreshed {time}. |
| a tap found no server | Still can't reach the server. Try again in a minute. |
| a tap within 30 s | That was just tried. Give it a minute, then try again. |
| a tap in a workout | Finish your workout first, then tap Retry. |
| a tap beside a running restore | A refresh is already running. |

The second sentence only with a known time, IST: "today 10:32 AM", "yesterday 9:05 PM", else "18 Dec". `SyncBanner` stays: it speaks about changes going up.
### 2.6 Kill switches (read at call time, only a literal `true` counts)
`disable_restore_honest_result`: both exits as today, no health, no stamp, no banner, no retry. `disable_restore_auto_retry`: only the automatic retry off.

## 3. Not in this change
Non-critical steps (nutrition logs, weight, water) do not count, by the founder's definition. Fewer requests per reload is Phase 2 and 4. No join of two restores; the
restoring screen can still start one while a retry runs, after a sign-out and sign-in, as today. No second reader of `connectivity_plus`: the probe answers better.

## 4. Tests
- Result, through the real `restoreFromCloudForUser()` with `SyncHarness`, both paths: all ok; one critical step 500; a non-critical failure is success;
  cancelled; no user; switch on gives today's result and log text.
- After partial: the wrapper's guards stay closed; the background heal runs and bumps the tick. After failed or cancelled: no heal.
- Health: set, cleared, reset on account change; a run that ends after an account switch writes nothing, no time either; the time only on success; the launch restore reports although the boxes open during it.
- Retry: probe first; a failed probe starts nothing; never beside a running one; 15 minutes; the gap from the launch restore; gaps grow; every 6 hours at the end; ten resumes in a row give one;
  not in a workout; 30 s by hand; both switches.
- Banner: every text at 320 px and text size 1.5, one tap one call, no tap while running, gone on success.
- To change: `streak_reckon_restore_settled_behavioral_test` (b, b-*), `restore_legacy_single_plan_fetch_test` (two cases), `telemetry_event_kinds_test`.
- Every new rule is broken once. Web: Chrome against a local stub server that answers late, never the live project.

## 5. Review log
**Round 1 (2026-12-23, two seats, needs changes).** Accepted: the launch restore counts for the first gap; probe first; a cap; a listener that does not need Home; no automatic
retry in a workout; truer texts; the banner in the list; a second switch; the stamp's owner check; `syncProposalDecisions`; the corrected decay sentence; the 800-line limit; the
existing tests that change; "no user" sets nothing. Replaced: sharing one running future (account switch A-B-A, hangs, two heals on one run) by never starting beside a running one.
Not taken: one snapshot for the marker too (the marker reading a later, larger set only withholds more); merging the two banners.

**Round 2 (2026-12-23, one fresh seat, needs changes).** Accepted: every end takes the run off the list, thrown and cancelled too; account changes end a run for good (A, B, A);
the latch before the first await and the second check after the probe; the statements that source-scan tests pin stay as they are; the retry logic out of the auth screen; a
visible answer to a tap in the 30 s window; `userBox`; the background heal after a partial restore stays as it was. Found while building: the launch restore opens the boxes
itself, so a plain "new generation" on every opening would have silenced exactly that restore; the owner is compared instead.
Limits: a step abandoned at its ceiling may still write later; a web tab that is never hidden is not retried by itself; the tick moves in mid-session as it does at launch.

**Code review (2026-12-23, two seats on the built change, no P0 or P1).** Taken: Retry by hand also waits for a workout; the workout check is the open session alone (the stored
one starts only with the first set) and a check that cannot answer counts as busy; a reload that starts while another account's boxes are still open reports; answers to a tap
go away after 30 s; a tap beside a running restore is answered; no time from the future; tests for eleven rules that had none. Not taken: the 15-minute release may let a hung
run overlap a later one (a hung run must not block for good); the year is not shown; the repairs that wait for a success stay as in 2.2.
