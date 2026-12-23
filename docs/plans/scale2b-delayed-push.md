# Scale Phase 2b: push later, never lose an edit (app only)

Status: v3, built after review round 2, changed after the code review. Tier: platform (sync, auth). Execution: inline, on top of 2a. No migration, no Edge Function.
Founder's outline: sync 30 s after the last write (60 s at most), at once on finishing a workout or leaving the app; the daily summary at launch and on leaving; midnight work spread out. Founder's decision 2026-12-23: a sign-out that could not
send everything asks first.

## 1. What was wrong
- Every write started a push at once: ten logged foods, up to ten nutrition passes and ten `daily-snapshot` calls (p50 3.3 s, p95 76 s).
- `hive_service.dart` listened for `paused` only. Flutter web sends `hidden`, never `paused`: leaving a web tab sent nothing.
- A sign-out wipes Hive and sent no pending rows first. Its dialog said "Your data is safe locally", which is not so.
- `_restoreWorkoutTemplates` always takes the cloud copy, `_restoreStreaks` too, and `_restoreWaterLogs` takes a 0 for "nothing": an edit still unsent at a relaunch was overwritten and lost. Rare with a push at once, common with a delay.

## 2. Design
### 2.1 `DelayedPush` (`lib/core/services/delayed_push.dart`)
`arm()` restarts a timer, never past a cap counted from the first; then the coalescer runs the pass. Workout and nutrition: 30 s, 60 s. The daily summary: 5 min, 15 min, besides launch and leaving, because an app that is left open would give
the alerts at 02:00, 02:30 and 20:00 IST the data of its launch. `syncWorkoutData()`, `syncNutritionData()` and `pushSnapshot()` arm; the `...Now()` forms push. Freezes, profile, weight, plan rows and custom items were never in these and do not wait.
### 2.2 At once
`flushPendingSyncs()`: the app `paused` or `hidden`, the end of `_persistCompletion`, the end of onboarding. It sends what waits, what an earlier pass could not send (`UnsentPushes`, `_sweepOwed`), and the summary if it changed. A flush on web
`hidden` may not get out before the tab is gone: 2.4 is the guarantee. Before a coach turn, text and photo, what waits goes first, for 3 s at most, because the coach's tools read cloud rows.
### 2.3 Sign-out
- The two places where a user signs out ask `confirmUnsentBeforeSignOut` first. Nothing unsent: nothing shows. Else "Saving your latest changes", at most 10 s, in the foreground (not in line at the gate). Not everything sent: "Some changes haven't
  been saved online yet. If you sign out now, they are lost. Sign out anyway?" with STAY SIGNED IN and SIGN OUT. Closing the question means stay.
- `_teardown` does the same flush for every other way in, beside its three short pushes; after the question it returns at once.
- From the end of the flush to the end of the sign-out the account is SEALED: no push of it starts. A pass that started after the wipe would send an empty daily summary over the good one.
### 2.4 An unsent edit survives (`UnsentPushes`)
A mark per kind in the account's `userBox`, never among the rows (`push_owed_workout`, `push_owed_nutrition`: the time of the first unsent write). It goes only after a pass with no reported failure, no part that stepped aside (a meal push that met a pull, exercise logs during a restore), no write since and the same account. After 14 days the cloud wins again.
- `checkAndSync` and the full restore push what is owed first, 8 s at most.
- A restore takes a mark BEFORE it fetches. Local templates, streak weeks and a water count of 0 stay when their kind was unsent then or was written since. New rows and deletes in the cloud are applied as always.
### 2.5 Midnight
The date and the counters turn at 00:00:00 as today. On that path only, the rank catch-up waits a random 0 to 10 min, for the account of that moment. The PRO ensure starts at once: Train's repair waits for it, and it asks the server only when a PRO phase just ended. The streak settle keeps its own rhythm.
### 2.6 Kill switch
`disable_sync_push_delay` (configBox, a literal `true`): a push at every write, all three on `paused`, nothing on `hidden`, no question, and old marks count no more. The midnight spread has none: it only delays one repeatable call.

## 3. Tests
`test/core/delayed_push_test.dart`, `test/sync/delayed_push_sync_test.dart` (real Hive, stub server), `test/widgets/unsent_before_sign_out_test.dart`, T8 in `day_rollover_no_session_behavioral_test.dart`.

Measured on the stub: ten edits one after the other gave ten passes, now one.
Seen in a browser against the stub: water logged and nothing sent for 5 s; the tab hidden (event simulated): `water_logs` and `daily-snapshot` at once; uploads refused: the question; stay: the water goes up; sign out again: no question.

## 4. Risks and limits
- A write reaches the server up to 60 s later; a killed app sends it at the next launch. Two devices within that minute: the later push wins, as before, over a longer window.
- A row the server refuses for good keeps its kind marked for 14 days, so template changes from another device arrive late.
- Two web tabs of one account do not see each other's mark (each keeps its boxes in memory): not supported before either.
- A session that ends by itself (no dialog) is flushed with a dead token, then wiped: up to a minute of edits.
- Leaving no longer pushes what no writer asked to push. Those writers are the launch migrators and local flags; the daily sweep sends their rows.
- The alerts at 20:00 IST can miss a meal logged in the minute before.
- A deleted saved meal is never deleted in the cloud (older defect, OI-735).

## 5. Review log
**Round 1 (2026-12-23, seat B of the combined plan, needs changes).** The owed push before the restore, `hidden`, the sign-out flush, the coach turn, the summary's timer, an own mark, no delay of the settle.
**Round 2 (2026-12-23, one fresh seat, needs changes).** The mark goes only after a clean pass; the mark before the fetch; it lives in the account's box; the owed push is bounded and also precedes the full restore; the foreground option of the
coalescer; sealing; a flush on leaving also for what is owed to the sweep; the date turns at once; water. The founder decided the sign-out question.
**Code review (2026-12-23, two fresh seats on the built change, accept with fixes).** `docs/reviews/c7b2c8b4e-review.md`: two P1 (the mark went although a part had stepped aside; a write during the question had none), both fixed.
