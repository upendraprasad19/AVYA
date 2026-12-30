# The date free AI ends (unit C1)

Version 3, after review rounds 1 and 2: converged. The SQL draft gets its own code review and, as a
SECURITY DEFINER migration, the deep review of the catastrophic tier.

Part of `2026-12-30-ai-stops-after-week-four.md`; replaces its C1 section. Founder decision A,
2026-12-30: free AI ends 4 weeks after the plan starts, a fixed date. This unit makes the date and one
reader of it. Nothing is refused yet (that is C2), and the switch is off. Tier: schema, so catastrophic
or as the classifier says. Inline.

## No trigger

Review round 2 of the main plan showed what a trigger on `user_progress` risks: a failure inside it
fails the user's progress sync, it takes locks next to `delete-account`, and bare progress rows exist
before any plan. The date is needed only when somebody asks for it, so it is made then.

## Migration (`supabase/migrations/240_free_ai_window.sql`, live 2026-12-30)

1. `free_ai_windows(user_id uuid PK -> public.users ON DELETE CASCADE, ends_at timestamptz NOT NULL,
   created_at timestamptz NOT NULL DEFAULT now())`. RLS on, no policy, never FORCE; no privilege for anon
   and authenticated; SELECT for service_role. Shape, privilege check and `SET LOCAL lock_timeout` for the
   foreign key as migration 237.
2. `free_ai_config(id boolean PK DEFAULT true CHECK (id), is_on boolean NOT NULL DEFAULT false)`, one row.
   **The one switch**, for server and app; precedent `streak_settle_config`. An emergency off is one
   UPDATE run as postgres. RLS on, no policy; SELECT for service_role only, proven in the migration.
   Logged in `docs/ship_dark_pending_review.yaml`. It replaces `ENABLE_FREE_AI_STOP` and the `verify-subscription` field in the main plan.
3. `free_ai_window_end(start_day date) RETURNS timestamptz`, IMMUTABLE: Monday of that week, + 28 days, computed on
   the date, then read as 00:00 Asia/Kolkata. The instant after the first plan's last day (`plan_end` =
   Monday + 27, `workout_schedule_read_service.dart:258`).
4. `free_ai_ends_at(p_uid uuid) RETURNS timestamptz`, SECURITY DEFINER, VOLATILE, `search_path = ''`,
   `lock_timeout = '2s'`, service_role only. A stored row wins. Else:
   - `onboarded` = IST date of `user_profile.onboarding_completed_at`, normally the sign-up day. A repair
     can set it later (`auth_session_bootstrapper.dart:448`) and its owner may edit it: it is a range, not
     a proof. It is held between the sign-up and now, and the start at 60 days from now
     (reviews, 2026-12-30: 2099 gave an end in 2099; '-infinity' and the last date there is made every call
     fail, which the server reads as open). `user_progress.phase_started_at` alone is worse: every phase advance overwrites it
     (`pro_phase_advance.dart:559`).
   - With `phase_started_at`: `start_day` = its IST date, held between the Monday of `onboarded`'s week
     and that Monday + 14 days (+ 7 is the normal end; one more week for a sign-up that crosses Sunday
     midnight). **Only then is a row stored.**
   - Without it (a bare progress row, a start still on its way): the formula on `onboarded`, returned and
     NOT stored. Storing here would keep a date that is a week early for good. From 14 days after the sign-up
     it IS stored, else an owner without a start could move `onboarded` along day by day.
   - The row is inserted `ON CONFLICT DO NOTHING` and read back. Only the INSERT sits in an exception
     block (`foreign_key_violation`, `lock_not_available`, `deadlock_detected`, `read_only_sql_transaction`): then the computed value
     is returned and not stored.
   - Not onboarded: the formula on `auth.users.created_at` (the owner can write `public.users`), not stored; that person cannot reach a screen
     with AI yet. No date at all: NULL.
5. `my_free_ai_ends_at() RETURNS timestamptz`, SECURITY DEFINER, authenticated only, no argument. It
   ALWAYS calls `free_ai_ends_at(auth.uid())`, so rows are stored from the first app start while the
   switch is still off, and returns NULL while it is off, and to PRO: a phone that has not read the
   subscription yet must not show a paying user the end.
6. All functions: REVOKE ALL FROM PUBLIC, anon, authenticated, then the grants named here, proven with
   `has_function_privilege` in the migration.
7. Backfill through the same function for every onboarded account. All are test accounts.

The value is stored once and never changed: hold weeks, a rebuild, an advance, a deleted progress row do
not move it. An owner who edits their dates before the first row gains some weeks, once; a new account gives as
much. When the switch goes on, the AI of every account older than its 4 weeks ends at once.

## The start date that is sent (existing bug, own diagnose-doc)

Writer: onboarding stores the chosen start in Hive (`onboarding_provider.dart:666`) but sends
`DateTime.now()` (`:979`) to `user_progress.phase_started_at`. "Next Monday" therefore reaches the
server as today, until a later sync sends the Hive value. Reader: `free_ai_ends_at`, which stores the
first value it sees. Fix: `_syncOnboardingToSupabase` (both its first call and its retry) reads the
stored start back from Hive and sends that. It is midnight without a zone; the server reads it as 00:00 UTC, 05:30 IST, the same IST date.
`DateTime.now()` late in the evening would have landed on the next day.
The replay (`sync_service.dart:2087`) and `_syncUserProgress` already send the Hive value.

## The server's reader

`_shared/ai_access.ts`: `aiAccessFor(client, userId, now)` -> `pro | open | ended | unknown`.
`readProState` first: `pro` ends it. `free`: reads `free_ai_config`, and only when it is on asks
`free_ai_ends_at`. Off or NULL = `open`; past = `ended`; a failed read = `unknown`. What `unknown` means is each door's choice (C2).

## The app's reader

- `FreeAiWindow` (`lib/core/services/free_ai_window.dart`): asks `my_free_ai_ends_at` beside
  `refreshFromSupabase` at start and after sign-in, after onboarding reached the server, and on resume
  (`SyncService._onAppResumed`) when the last answer is older than 6 hours. Stores `free_ai_ends_at` (user-scoped, `userScopedKeys`) after checking that the account is
  still the same. A NULL answer deletes it (switched off again); a failed call changes nothing. When it
  last asked is a second user-scoped key.
- `freeAiStateProvider`: `open | endsSoon | ended`, watching the account token and
  `subscriptionInfoProvider`. PRO or no date = `open`. `endsSoon` = from Wednesday 00:00 IST of the last
  week. It joins the list `day_rollover_service.dart` invalidates at midnight, so both edges pass
  while the app stays open. It reads the phone's
  clock: a wrong clock shows the wrong card, the server still decides. Nothing reads it before unit D.

## The second rating request

`ratingAskDue` counts week four from `plan_start_date`, which a plan rebuilt in phase 1 moves; the end
date does not move. Once this phone knows the end date (switch on), the request counts from it: the
Monday and Tuesday of its last week. Without one it keeps the plan's start.

## Changed while building

The date is worked out and stored by `free_ai_window_of` (called by the other functions only, no role may).
`free_ai_ends_at(p_uid)` (service_role) and `my_free_ai_ends_at()` answer it, or NULL while the switch is off;
both store it either way. So the server makes one call, and the switch is read in one place. `aiAccessFor`
does not read `free_ai_config`.

## Tests

- SQL, local docker: start today, this Monday, next Monday, Sunday 23:59 and Monday 00:00 IST, a bare
  row whose start arrives later, a sign-up over Sunday midnight, a plan five weeks after sign-up, far future and removed start, an advance before the first call, second plan, deleted progress row,
  two calls at once, switch off, privileges, account deletion.
- One fixture of start day -> end instant, read by the SQL test and by a Dart test that runs the app's
  own `generateAndSchedule` for the three start choices and compares with `plan_end` + 1 day.
- Onboarding: Hive and the sent payload hold the same start for each choice.
- `ai_access_test.ts`: the four answers, PRO never asks for a date, two active subscriptions.
- App: account switch during the call, NULL, failure, offline, PRO, the Wednesday edge.
- Each guard broken once.

## Records

`sot_registry.yaml`, `naming_conventions.md`, `coach-one-rule.md`, `database.md`, the ledger and the live
columns file with the apply; the `reset-test-user` skill lists every table with a `user_id`, so it finds the row.

## Order

Done on 2026-12-30: code review of the draft, founder's go, apply, live check. Then the merge.
