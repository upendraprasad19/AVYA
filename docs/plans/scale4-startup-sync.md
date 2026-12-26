# Scale Phase 4: the reload in one trip

Status: step 4a-2 built as v5 after review round 3; 4b is next. Step 4a-1 is merged (pull request 616) and switched off on the server. Tier: platform (sync, schema). Every migration and deploy: shown first, applied only on the founder's go.
Founder's outline (2026-12-22): a full restore only when the phone is empty or another account signs in; `updated_at` and `deleted_at` on the synced tables; `sync_since(cursor)`; a new device first gets 90 days. Target: 1 or 2 small requests per opening, Home in about 1 s.
Founder's decisions 2026-12-23: the logo screen about 1 s instead of 3 for people whose data is on the phone; a reload may be skipped for 30 minutes (no longer needed by this version).

## 1. Measured
- Web opening of the founder, 2026-12-23 17:16 IST: 55 browser requests in 27 s, and the full restore (`restore_completed total_ms=14456`, function 12.8 s). The server functions sent 231 requests to the database in the same 40 s (restore, two daily summaries, a coach message, crons).
- Full restores that day: 12.8, 14.7, 33.8, 47.8, 48.1 s. The function makes 31 reads, three at a time, at least two requests per paged table.
- **The same data in ONE SQL statement, live, same account, read-only: 418 ms** (26 tables, as the database owner, so without row security). 3.0 MB as JSON: 1.06 MB is `user_progress.plan_json`, which the function reads and throws away; 0.90 MB the 30 schedule weeks; 0.53 MB exercise logs and sets; 0.15 MB the plan; the rest 0.35 MB.
- The same as a signed-in user (role `authenticated`, row security on, without `plan_json`): **369 ms**, 1.93 MB.
- A full restore runs at every fresh start (`restoring_screen.dart:117`), next to `checkAndSync`'s light restore of nine tables.

So the reload is not slow because it is too much; it is slow because it is 60 trips.

## 2. Slices
### 4a-1. One trip (one migration: a read-only function; one Edge Function deploy; NO app update)
1. `public.restore_bundle() returns json` (jsonb needed 33 s for one row with a very long list), `stable`, SECURITY INVOKER (row security decides, as for every read of the app), `search_path` and time zone UTC pinned. The user is `auth.uid()`; no parameter; null: an error. `REVOKE ALL` from `public` and `anon`, `GRANT EXECUTE` to `authenticated` only, checked live.
2. It returns the `tables` object of `restore-user-snapshot` with `week_rows: true`: the same keys, columns, order of rows and limits. By name, never `*`: `referral_redemptions` (five columns; the others are not granted), `coach_memory` (ten), `users` (two), `referral_codes` (three), the freezes. `user_progress` without `plan_json`. `workout_plan` always []. Schedule rows keep a deleted or
   foreign template as a null embed (left join). No rows: [] for lists, null for single objects. No table, column, trigger or index changes.
3. A guard on size, not on rows: over 8 MB it answers `{"too_large": true}`.
4. `restore-user-snapshot`, after it has checked the token as today, asks this function first with the CALLER'S token (so row security applies): a plain `fetch` to the rpc with an abort after 31 s (12 s until 2026-12-24). Only when the app sends `week_rows` (every build since OI-530 Landing C); older ones get the reads. The answer is put together as text around the rows (`schema_version`, `generated_at`, `tables`), so
   2 to 8 MB are not parsed and written again. It keeps its shape, so **every installed app gains without an update**.
   - The 31 reads of today follow when the function is missing (PGRST202), not allowed (42501), `too_large`, of a wrong shape, switched off, or stopped by its time limit (57014; 8 s at first, 20 s of its own since the second try, section 8; changed after the code review: a 500 there would lock a user with much data out of every reload, the reason ADR-0017 gave). No connection, no resources or no answer in 31 s: a 500 at once, and the app already knows what to do then (`endsRestoreWithoutFanout`).
   - No anon key in the environment: the reads, never a failed start.
   - Log line `restore_source=bundle|reads` with the size. Lever without a deploy: secret `RESTORE_BUNDLE`, exactly `off`.
Expected: 13 to 48 s becomes about 2 to 4 s; about 60 database requests per reload become 2.
### 4a-2. One reload per opening (app only) - v5, built 2026-12-24
Measured the same evening: a reload takes 12 to 90 s on live, and the opening burst itself is what stalls the server (`memory lab`, section 6). v3 let the second reload start after 15 s, so it would have run beside the first exactly when the server is slow. Changed: 15 s to BEGIN; once begun, its END is awaited.

New `lib/core/services/launch_reload.dart` (`LaunchReload.instance`, in memory, keyed by user id): `expect(uid)`, `withdraw()`, `started(uid, future)`, `running(uid)`, `accountChanged(liveUid)` (drops other accounts only: at a launch the opening of the boxes arrives AFTER `expect`), and `settled(uid)` with one of: never (not begun 15 s after `expect`, or withdrawn), cancelled, tooLong (5 min after it began: more than the function's 120 s and the single reads together), incomplete or success. An ended reload is remembered for 10 min, because `/splash` can mount twice in one process. The end is said as the LAST thing of `restoreFromCloudForUser`, after the marker, the heals and the epoch.
1. `restoreFromCloudForUser`: while a run of the same account is going, was not cancelled and is younger than 15 min, a second call gets its result. Otherwise it runs as today and is noted with `started`.
2. Splash: `expect(uid)` right before it starts `checkAndSync`, when signed in and not in password recovery. Not when the late tail runs after the app went elsewhere. `_navigateNext` to anything but `/restoring` calls `withdraw()` (`/restoring` without a user goes back to the splash, which does).
3. At the top of `_restoreIfNeeded`: with an expected or known reload it waits for `settled`. Then, in this order:
   - the account changed meanwhile: nothing is read for the old one;
   - ended with success: done, no second restore;
   - ended partial or failed: done, also on an empty phone (the banner and Retry own it; a second fan-out on a struggling server is what 2a removed). With `disable_restore_honest_result` there is no banner: today's code;
   - never, cancelled, tooLong: today's code, unchanged.
   In the "done" cases `LegacyGoalHealer.run` still runs (the light restore ran it on every launch); the swap allowance is not asked again (the full restore's `finally` did).
   Everything before this place (health steps, owed pushes) runs at once as today. What follows (onboarding replay, cross-channel pull, meals pull, fitness summary, weekly sweep, custom items, snapshot) now waits for the reload instead of for the light restore: later, and no longer inside the burst. It must not run before the cloud's profile and progress were merged: the weekly sweep would push the older local ones.
4. `sync_epoch`: applied at the end of a full restore too, from the row `_restoreUserProgress` read, on both paths, without a request of its own. Not when the account changed.
5. Switch `configBox['disable_single_launch_restore']` = true: today's behaviour in every point above.
6. Telemetry: `launch_restore_joined` (debug, not sent) and `launch_restore_second` (product; result and waited ms), so a second restore in the field is visible.
Expected: nine browser requests fewer per opening, about 30 for a new phone.
Tests: the class with fake time; the real `checkAndSync` step and `restoreFromCloudForUser` against the stub server, counting requests per table: begins late, never, withdrawn, cancelled, fails with and without local history, partial, hangs past 3 min, account change while waiting, Retry, a second call joins, a call after a cancel does not join, epoch after both paths, switch off = today; splash and `/restoring` wiring. Every rule broken once.
### 4b. Ask once (app only) - v5, 2026-12-24, scope cut
Everything in memory and per account; a new start asks again. One switch for the first two: `configBox['disable_ask_once']` = true.
1. **Rank check** (`RankService.evaluateAndPromote`; the splash and the catch-up after each restore): two reads each time. It remembers the highest rank the server has confirmed (all rungs recorded, `current_rank_code` not lower) and returns before the reads while the qualifying rank is not higher. The server's record only grows, so nothing can be missed; a failed run confirms nothing. Nor does one that found no profile row.
2. **Subscription** (`refreshFromSupabase`; the splash, then again at the end of every full restore): the restore's call uses `refreshUnlessJustAnswered()`: skipped when the server answered for this account in the last 2 minutes. Every other caller (payments, paywall, sign-in, splash) asks as before. A skipped or failed refresh is no answer, nor is one the phone could not store.
3. **Meals pull**: the pull of `checkAndSync` counts for the first resume (the existing 2-minute rule).
4. **Logo screen**: 1 s instead of 3 when the shared settings box holds `splash_data_on_device`, written when a full restore reached its end. Sign-out and account deletion clear that box, so the next start shows 3 s again. The services still have to be ready first. Switch `disable_short_logo`.
Dropped: the invite summary (built, then taken out: `referral_credit_notice_behavioral_test.dart` says that Home and the tick are never throttled, so that earned days show at once; it would have saved one or two small requests); the five week rows (none was pushed in the opening of 2026-12-23) and fingerprints for the daily write of profile, progress and preferences (three small writes a day against the risk of losing an edit). The streak settle and the warm-up stay.
Expected: 6 to 8 requests fewer per opening, and Home 2 s earlier.
Tests: each rule with the real service against the stub server, requests counted; each switch; an account change; a failure; every rule broken once.
### 4c. Later, when size or traffic asks for it
The app asks the function itself (saves the hop through the Edge Function), with a start date: the last 7 days, a complete one every few days. Columns, triggers and tombstones of OI-280 only when two devices editing the same row matter. Dropping `user_progress.plan_json` (about 1 MB for a user with history) belongs to OI-530.

## 3. Tests
- On the throwaway Supabase in CI (OI-632), for a user with rows in EVERY table (seeded with the admin connection; the test fails if one is empty) and a second user: the function's answer equals the 31 reads, key by key (numbers by value, timestamps as text, ties sorted); no row of the second user; `anon` and no session refused; `too_large`; a user without rows.
- Three lists must agree: the reads of the Edge Function, the keys the app requires, the keys in the SQL. A later synced table that is added to one only turns it red.
- Edge Function (Deno): bundle first; each fault goes to the reads; the secret; the caller's token is the one used; nothing of the token in the log.
- App (4a-2): a reload that begins late, never, fails, hangs; an account change while waiting; Retry; a fresh sign-in; the order of `checkAndSync`; `sync_epoch` after both. Every rule broken once.
- The migration: a draft in `test/sql/` first, rehearsed locally with its reverse (`drop function`); shown to the founder; applied; then file and ledger in one commit.

## 4. Order
4a-1: code and tests; the founder sees the SQL and gives the go; migration applied; Edge Function deployed (own go; the old payload ready); the founder opens the app; numbers. Then 4a-2, then 4b, each with its own pull request, reviews and numbers.

## 5. Risks
- One statement has one time limit (8 s for signed-in users, 20 s for this function). On a frozen server it fails as a whole; then the 31 reads follow, as today, and the app's own limits (scale 2a) stand.
- About 2 MB uncompressed per opening for a user with 7 months of data, as today; about 200 kB on the wire (to be measured). At 10,000 users this is the reason for 4c.
- The function and the reads must stay the same: the comparison in CI is the guard.
- Whole numbers written as `12.00` arrive as 12.0 instead of 12: the week fingerprints miss once, one extra merge.

## 6. Review log
**Round 1 (2026-12-23, on v1: skip the reload for 30 minutes, then columns, triggers and `sync_since`; needs changes).** It showed that the skip helps only people who reopen within minutes, that "complete" is not recorded strictly enough, that the light restore alone would hold back streaks and ranks, and that the columns are over-built for today. While checking its points the author measured the single
statement; v2 follows from that. Taken from it for v2: `sync_epoch` in the shared end, one decision for both drivers, OI-422, no site of `refreshFromSupabase` deleted, rank memo only for the cold start, the referral cache by account, the cause of the week writes before batching, conditions for the fingerprints.
**Round 2 (2026-12-23, another seat, on v2, needs changes).** The security model holds. Taken: the Edge Function asks the SQL function with the caller's token, so installed apps gain and the app's error handling stays untouched; columns by name; limits by size; the start order of the two drivers and the rule for waiting; grants; seeding and the three lists; no parameters before they are used;
the mark for the short logo screen.
**Check of v3 (same seat).** Needs three corrections, all in the text above: only with `week_rows`; a missing key is not a failed start; the ended reload is remembered. Also taken: the answer as text, 5xx on a time limit, no second fan-out after a failed reload. Tier platform: plan-review record and code review; the text of the migration must not contain the two words that mark an owner-rights
function.

## 6. Review round 3 (2026-12-23 night, one fresh seat on 4a-2 v4): converged with changes
Ten points. Taken: an ended reload expires; join only a fresh run, before `RestoreHealth.begin`; the end is said after everything else; no "done" without the banner; the wait sits inside `_restoreIfNeeded`; no second fan-out on an empty phone; 5 min instead of 3; the epoch from the row already read; an account change wakes the waiter at once.
Not taken: chaining a new reload behind a cancelled one. The cancelled run notices only after its call returned, up to 120 s; a user who comes back would wait for it. It stays as it was (a second run beside it).

## 7. The memory lab (2026-12-23 night)
4a-1 went live at 21:36 IST and was taken back at 21:54: in two real openings the statement ran into its 8 s (57014) and the 12 s abort. Cause: the live server (Nano, about 410 MB) has over 400 MB in swap even when idle; an opening waits for the disk (CPU work under 6 %). Branch `scale4-memory-lab` (never merged) replays both openings on a throwaway Supabase with 170 MB for the database and a disk of 500 operations and 20 MB a second.
Round 1, averages of six: today's reads 15 s (web) and 19 s (phone, old app); one statement with 8 s 17 and 18 s, falling back 4 of 12 times; one statement with 25 s 11 and 15 s, one reload failed and 28 other requests with it. With a fast disk everything takes about 1 s. 
Round 2, five runs each (the web opening always ran right before the one with few requests, so those two are not comparable), reload average with the reads / with one statement and 25 s: web 12.5 / 8.5 s; an opening with the few requests left after 4a-2 and 4b 17.4 / 8.7 s, all worked; the old phone app's flood 18.1 / 20.6 s, and only 2 of 5 and 3 of 5 reloads worked at all. With 600 MB for the database, and nothing pushed out while idle: 0.1 to 1 s for every opening, both ways, no failure. (A first try on a runner with compressed memory as swap was thrown away: nothing was slow there.)
So: memory is the bottleneck; the statement with 25 s about halves the reload for the current app; fewer requests do not make the reload itself faster on this server, they end the failures and the load.
Round 3, the values of the second try (20 s in the database), same fixed order: few requests 18.2 / 9.9 s (8 runs each), on a still slower disk (150 MB, 350 operations) 27.0 / 16.0 s (4 runs each); every reload worked, one other request failed.
**Round 4 (its gain was NOT confirmed later, see round 6): every version in every place equally often, 12 runs each, reload with the reads / in one statement with 20 s: the web opening before 4a-2 and 4b 12.7 / 8.2 s, the opening after them 15.4 / 9.3 s (spread 2 to 3 s). All 48 reloads worked and no other request failed.** In this round the one statement took 35 to 40 % off. Fewer requests do not make the reload faster; with the reads it may even be 2 to 3 s slower (the many small requests load the same pages beside it), a difference near the noise. What they save is requests and load.
Round 5 (step 4c tried: the same statement with only the last 7 days, 0.49 instead of 2.11 MB; 12 runs each): reads 12.3 s, one statement 11.7, 7 days 11.3, 7 days asked directly without the Edge Function 7.9. Not trusted: the script renamed functions before every opening, so PostgREST re-read its schema, for three of the four ways possibly during the measurement.
**Round 6, the best of the six: nothing changes in the database between openings, every way in every place and after every other way equally often, no warm-up, 16 runs each (mean and 95 % range):** reads 17.0 +- 1.6 s, one statement 15.0 +- 1.4, 7 days 12.3 +- 1.0, 7 days directly 11.4 +- 1.0. One statement against the reads: 2.0 +- 2.2 s, not proven. 7 days against one statement: 2.8 +- 1.8 s. Inside the statement 9.3 s (all) and 7.3 s (7 days). Before the memory was limited the same calls took 85, 64, 30 and 19 ms.
In round 6 the reads ended with a 500 in 9 of 16 openings and the other ways never. Not used as an argument: on live the reads answered 8 of 8 reloads between 2026-12-23 11:24 and 2026-12-24 07:55 IST (2.6 to 89 s), and why they failed in the lab was not looked into.
**What follows: the amount of data and the number of trips are worth seconds, memory is worth almost everything. Step 4c is not built now: about 3 s of a reload that runs in the background, for a deep change to the sync. The one statement was faster on average in every round, by 0.6 to 9 s; how much it gives on live only a real opening shows.**
Limits of the lab: a model of the live server, one user at a time, a runner's processor; memory with room was only tried in round 2.

## 8. 4a-1, second try (2026-12-24, pull request 626; nothing applied, nothing deployed)
1. `public.restore_bundle()` gets `statement_timeout = '20s'` of its own (draft `supabase/local/drafts/restore_bundle_time_limit.sql`). PostgREST sets it for the transaction, since version 12 (its documentation; the live service logs media type handlers, which came with 12). CI shows 10 s of sleep cut off without the setting and allowed with it.
2. The Edge Function gives up after 31 s: up to 10 s for a free connection of the API plus the 20 s. Then as before: too long (57014) goes to the reads, no answer is a 500 at once. The app waits 120 s.
3. What it costs: one of the API's 10 connections for up to 20 s instead of 8. In round 1 (25 s) the old phone app's flood of reports (build +53) lost one reload and 28 other requests; in round 2 it had only 2 of 5 and 3 of 5 reloads through, with and without the one statement. That flood ends with a new Android build, so the order is: more memory if the founder wants it, the new Android build, then this.
4. Order: the founder's go; `sh scripts/mint_migration.sh`; apply; the migration file replaces the draft; merge; the founder's go for the deploy; one real opening on the web and on the phone; back to the old function (payload v21) when either is not better.
