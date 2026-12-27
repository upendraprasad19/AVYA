# Record each day a user opens AVYA; `users.last_active_at` follows

Branch `user-open-days` off main 36542dc18. Inline. Tier L (schema, sync, auth). The migration stays a DRAFT: no live
apply and no merge without the founder's go.

## Confirmed (2026-12-27)
- `users.last_active_at` writers: `auth_session_bootstrapper.dart:806` (`hydrateFromCloud`, whose only caller is
  `_ensureLocalUser`: email / phone sign-in, NOT Google OAuth), `onboarding_provider.dart` (~941) and
  `sync_service.dart` `_replayPendingOnboardingSync`. No trigger, no server writer. A normal open writes nothing.
- Readers: `morning-alert`, `weekly-recap-ready`, `i-see-you-callout`, `find_reengagement_silent_candidates`,
  `active_users_for_signals` (`compute_coach_signals`), `founder_metrics` (migration 152), `telegram-admin-bot`.
- Live, read-only: 8 accounts logged events in the last 7 days, 4 of them have a `last_active_at` older than 7 days.

## Database (draft `supabase/local/drafts/user_open_days.sql`, safe to run twice)
- `public.user_open_days(user_id uuid not null references public.users on delete cascade, opened_on date not null,
  first_opened_at timestamptz default now() (nullable), platform text not null check in ('android','ios','web'),
  app_version text not null check length 1..32, primary key (user_id, opened_on))`.
- RLS on. `REVOKE ALL ... FROM PUBLIC, anon, authenticated` FIRST (default privileges hand both roles everything on a
  new table, TRUNCATE included), then authenticated gets SELECT and column INSERT (user_id, opened_on,
  first_opened_at, platform, app_version). No UPDATE, DELETE, TRUNCATE. `DROP POLICY IF EXISTS` before each policy. Policies: select own; insert own AND `opened_on` between
  IST today - 7 and IST today (`(now() at time zone 'Asia/Kolkata')::date`). The row rules therefore hold for a direct
  REST insert too.
- `public.record_open_day(p_opened_on date, p_opened_at timestamptz, p_platform text, p_app_version text) returns
  boolean`, `CREATE OR REPLACE`, SECURITY INVOKER,
  `search_path = ''`, EXECUTE revoked from PUBLIC and anon. No user id parameter. Raises 28000 with no `auth.uid()`,
  22023 for a null / future / older-than-7 date. `insert .. on conflict do nothing`; then
  `update public.users set last_active_at = X where id = auth.uid() and (last_active_at is null or last_active_at < X)`,
  X = `now()` for today. A late day: the phone's open time `p_opened_at` if its IST date is `p_opened_on`, else 00:00
  IST of that day (never "now" for a late send). Stored `first_opened_at`: today = `p_opened_at` when its IST date is
  today and it is not later than now() + 5 min, else now(); a late day = `p_opened_at` when its IST date is that day,
  else NULL (never the send time, which would be days off).
  Returns true. A missing `users` row fails on the foreign key.
- Proof: `test/sql/user_open_days_local.sh` (local docker, mutated) and a test in `test/supabase/` that CI's
  `Supabase Integration Tests` job runs against the draft.

## Client: `lib/core/services/open_day_recorder.dart`
- `OpenDayRecorder.instance.seen(trigger)`: ref-free, never throws, never awaited by any caller, one run at a time.
- Does nothing unless: switch on (`configBox['disable_open_day_record']`, default on); a signed-in user; the app is on
  screen. One seam `app_on_screen.dart` (+ `_web.dart`, conditional import): web = `document.visibilityState ==
  'visible'`; else `lifecycleState == resumed` (null or other = not yet).
- Also does nothing while `AuthNotifier.signOutInProgress` (reads, writes and sends): sign-out wipes `syncBox` BEFORE
  `auth.signOut`, so the uid alone does not stop a late write from putting the record back.
- On screen: read `nowWall()` ONCE (the test-clock seam of `ist_date.dart`); the day and `at` both come from it. Put
  `{day: {at: <that instant, UTC>, platform, AppConstants.appVersion}}` into the account's pending days,
  unless that day is already pending or is the last confirmed one. Store: `syncBox['open_days_<uid>'] = {pending,
  sent}`. Every store write re-checks that the signed-in uid is still `<uid>` (a sign-out clears syncBox; a late write
  must not put it back).
- Then drop pending days older than IST today - 7 and send the rest oldest first: rpc `record_open_day` with a bearer
  pinned to the account through a new public `SyncService.ownerBearerFor(uid)` (wraps `_ownerBearerFor`; added to the
  public API snapshot). Null or a throw = keep the day, end the pass. A day leaves pending only on the reply `true`.
  22023 drops that day and it is remembered as refused for one hour (a wrong clock must not re-send at every
  resume, and a date that was early becomes valid). Each request is given up after 20 s. Nothing is sent or written
  while this phone deletes its account. Any other failure ends the pass and no send is tried for 60 s FOR THAT ACCOUNT (the day is noted).
  PGRST202 (function not there): stop sending for this run of the app.
- A call that arrives while a run is in flight sets a rerun flag; the run goes round once more (an account change or a
  new day is not lost).
- Triggers:
  1. Cold start: `attachOpenDayRecorder(Stream<AuthState>)`, called INSIDE `SupabaseService._doInitialize` (beside
     `attachProgressPhotoFileSweep`), acting on `initialSession` and `signedIn`, WITH `onError` (gotrue adds errors to
     the stream; an unhandled one is recorded as fatal). Supabase is not initialised at first frame, and a cold start
     gets no resume event; a late listener gets `initialSession` (ReplaySubject).
  2. Resume: `AppLifecycleListener` in `lib/app.dart`.
  3. Web: a `visibilitychange` listener in the `_web.dart` seam (a tab loaded hidden).
  4. After sign-in: (1). After onboarding: not needed for the FK (the `on_auth_user_created` database trigger makes the
     `users` row at sign-up), but `completeOnboarding` calls `seen` too, as the owner asked.
  NOT from the midnight timer, `DayRolloverObserver`, `checkAndSync`, health sync or any push handler.

## Kept
The three existing `last_active_at` writers stay. Launch awaits nothing. No backfill. No other data stored.

## Limits
- A day opened offline and then lost to sign-out or uninstall before signal returns is not recorded.
- Sign-out, and the cross-account clear at sign-in, wipe the device's memory of what was sent: a same-day re-sign-in
  sends again (the server keeps one row).
- A direct REST insert (not through the function) obeys the own-row and date rules but may set any `first_opened_at`.
- An app left open and in use across midnight records the new day at its next resume, not at midnight.
- Until the migration is live, nothing is recorded and `last_active_at` behaves as today.
- The kill switch lives in configBox, which sign-out clears; there is no remote off.
- Once `last_active_at` is right, `morning-alert`, `weekly-recap-ready` and `i-see-you-callout` reach more people (more
  pushes, some AI cost).
- The day is the phone's clock in IST; a phone whose clock is wrong records the wrong day or is refused.

## Records
Diagnose-doc for `last_active_at`; SoT concept `user_open_days`; `docs/naming_conventions.md`; `docs/sot` readers of
`last_active_at`; kill switch removal OI. `backups/live_schema_columns.json` and the ledger at apply time.

## Tests (each fails without the change)
Dart, stub server, signed-in stub session, test clock, the lifecycle state SET in every test (null by default):
5 opens = one call; a new IST day on resume = one more; offline then online = the earlier date goes with today's;
18:40 UTC = the next IST day; hidden app / no session / sign-out in progress (with a reply held across `clearAllData`,
the key stays gone) = nothing, each beside a positive control in the same fixture; account switch: each uid's days only,
and a switch between pin and send; refused date dropped and not re-sent; missing function stops; reply not `true` keeps
the day; `attachOpenDayRecorder` attached late after `setInitialSession` = exactly one call, `signedIn` = a call,
`addError` = nothing thrown; the `DayRolloverObserver` midnight seam driven = no call (positive control: resume).
Source pins (presence only, said so): the attach call in `_doInitialize`, the `onResume` call in `app.dart`, the call in
`completeOnboarding`, no `seen(` in `checkAndSync`, and the web seam reads `visibilityState == 'visible'` with a
`visibilitychange` listener (a VM cannot run it; checked by hand in Chrome).
SQL (local script, with two made-up users; `test/supabase` has one shared user and runs only what it can): own-row isolation (read and write), future and 8-days-old refused (function AND direct insert), 7-days-old taken,
`last_active_at` forward only, late day does not set now, cascade on user delete, anon refused, no update/delete.
`scripts/ci/delete_account_check.py` reads the structure, so the new table is covered once CI applies the draft; its
made-up row needs `"user_open_days.platform": "'android'"` in `VALUES` (the CHECK refuses the plain guess).
