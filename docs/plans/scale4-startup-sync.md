# Scale Phase 4: the reload in one trip

Status: v3, after review rounds 1 and 2. Step 4a-1 is built (pull request 616), nothing is live. Tier: platform (sync, schema). Every migration and deploy: shown first, applied only on the founder's go.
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
4. `restore-user-snapshot`, after it has checked the token as today, asks this function first with the CALLER'S token (so row security applies): a plain `fetch` to the rpc with an abort after 12 s. Only when the app sends `week_rows` (every build since OI-530 Landing C); older ones get the reads. The answer is put together as text around the rows (`schema_version`, `generated_at`, `tables`), so
   2 to 8 MB are not parsed and written again. It keeps its shape, so **every installed app gains without an update**.
   - The 31 reads of today follow when the function is missing (PGRST202), not allowed (42501), `too_large`, of a wrong shape, switched off, or stopped by the 8 s limit of one statement (57014; changed after the code review: a 500 there would lock a user with much data out of every reload, the reason ADR-0017 gave). No connection, no resources or no answer in 12 s: a 500 at once, and the app already knows what to do then (`endsRestoreWithoutFanout`).
   - No anon key in the environment: the reads, never a failed start.
   - Log line `restore_source=bundle|reads` with the size. Lever without a deploy: secret `RESTORE_BUNDLE`, exactly `off`.
Expected: 13 to 48 s becomes about 2 to 4 s; about 60 database requests per reload become 2.
### 4a-2. One reload per opening (app only)
1. `restoreFromCloudForUser` keeps its running future per account, and how it ended for as long as the app runs. The splash notes "a reload is expected" just before it starts `checkAndSync`, only when signed in; routes that never reach the reload (password reset, sign-in, `/restoring` without a user) and a sign-out take the note back.
2. `_restoreIfNeeded` waits for that reload to begin and end (15 s at most in all), checks the account again, and does nothing more when a reload ended, well or badly (the banner and Retry own a failed one; a second fan-out on a struggling server is what 2a removed). No reload began, it was cancelled, or 15 s passed: today's light or empty-phone restore (OI-422). Everything before it in `checkAndSync` (steps, owed pushes) runs at once; what follows waits at most those 15 s.
3. The `sync_epoch` check, which only the light restore does, also runs at the end of the full one.
4. Switch `disable_single_launch_restore`.
Expected: about nine browser requests fewer.
### 4b. Ask once (app only)
Rank check once at a cold start (the resume and midnight runs stay). `refreshFromSupabase` shares a running or very recent answer, except for payments. `referrer_summary` once in 6 hours per account, except the invite sheet, a redeem and a sign-out. The launch pull of meals counts for the first resume. Why five week rows go up without a change: find the cause first (log the differing fields),
then fix it. Fingerprints for the daily write of profile, progress and preferences, with a forced write every 7 days. The logo screen: 1 s with data on the phone, known from a mark in the shared settings box (the splash may not read a user's box, OI-563); unknown: 3 s. The start of the app's services can still take longer than 1 s. The streak settle and the warm-up stay as they are.
Expected: about 25 to 30 requests.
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
- One statement has one time limit (8 s for signed-in users). On a frozen server it fails as a whole; then the 31 reads follow, as today, and the app's own limits (scale 2a) stand.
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
