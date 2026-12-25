# AS7 (server part): the workout reminder at the usual training time

Date: 2026-12-23 (v5: after three review rounds and the founder's three decisions of 2026-12-23). Issue: OI-708. Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` (decisions 18 and 21, G10, section 5 AS7, section 6 criterion 12).
Session: the third session (server side only). Branch `as7-server-reminder`. Execution mode: inline, one worktree.
Out of scope: the R1 card and every file under `lib/` (founder, 2026-12-23).
Tier: platform (a migration, `_shared/`). No code before two review rounds (founder, 2026-12-23).

## 1. Problem and goal

`workout-window-closing` runs once a day at 21:00 IST and nudges every user whose day is still planned. It ignores `user_profile.preferred_workout_time`. Goal: a user with that field is reminded 30 minutes before it (at the first quarter hour from then on, so 30 to 16 minutes before), and does not get the 21:00 push that day.

**What changes in the number of pushes.** Nobody gets more than one workout reminder a day. But a user with a usual time who trains and logs before 21:00 gets none today, and will now get the early one on every planned day. That is what a reminder before training means (decision 18), and there is no new kind of push (decision 21), but it is more pushes for exactly the people who train on time. **Decided by the founder, 2026-12-23:** everyone with a usual time gets it on every planned day, also people who train on time (the other option was to remind only people who often miss a workout).

## 2. Measured facts (2026-12-23, live, read-only)

| Fact | Value |
|---|---|
| Profiles with the field | 22 of 50; 5 of them have a plan that lists this week |
| Stored forms | all 22 are `HH:MM`. Writers: `edit_profile_screen.dart:2132` (`HH:MM`), `induction_service.dart:165-169` (a retired answer copied as it is). The app parses `HH:MM:SS` too. The column is free `text`, so anything can be in it |
| Values | 07:00 (11), 08:00 (3), 04:00, 06:00, 07:29, 18:15, 18:30, 19:00, 20:01, 23:00 |
| Cron job 13 | `30 15 * * *`, body `'{}'::jsonb`, bearer `private.cron_get_secret()`; last 8 runs `success` |
| `service_role` | may read `user_profile`; has NO usage on schema `private` |
| pg_cron / pg_net | 1.6.4 / 0.20.0 |
| `sendPushNotification` | returns `false` both for a refused request and for a network error, which may have been delivered |
| `coach_memory.last_proactive_type` | one slot per user, shared by all push types (`_shared/proactive_dedup.ts:60-77`) |

**A second, dead time setting.** Profile, Notifications, "Workout Reminder" has a time picker stored as `notification_preferences.workout_reminders.time`. No server code reads it, so it does nothing today. The app also writes 18:30 there as a default (`profile/screen.dart:287`), so a stored 18:30 may never have been chosen. The two live rows that have it say 18:30 while the same users' `preferred_workout_time` says 07:00 and 07:29. This plan keeps ignoring it: decision 21 names the usual training time, and the value cannot be trusted. But once reminders are timed, that picker shows a time the user does not get. It is client work, filed as OI-737, and is a **condition of the flip** (section 9), not of this build.

## 3. The rule

- `u` = the field in minutes after midnight, IST; `m` = the IST minute of the day now.
- The field counts when it matches `^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$` after `btrim` (spaces only). Seconds are accepted and ignored. Anything else is "no usual time".
- `f` = the first quarter hour at or after `u - 30`: the nominal moment of the reminder.
- `w` = `user_profile.wake_up_time` in minutes, 07:00 when it is empty (when `morning-alert` sends to such a user); `q` = `w` rounded down to the quarter: when the morning message goes out.
- **A user has an early reminder** when `u >= 30` and
  - morning message on (`morning_checkin`, absent = on): `f > q`;
  - morning message off: `f >= w`.
- **Early** is open when the user has an early reminder and `u - 30 <= m < u`.
- **Evening** (the 21:00 run) is open when the user has no early reminder, or `m >= u`.

Whether a user has an early reminder depends on `f`, never on `m`. Otherwise the second tick (06:45) would send what the first one (06:30, the wake-up time) left out.

The two are never open for one user at the same moment. Consequences:

0. Live, 22 users with the field, counted with the morning message on: 12 have an early reminder. 10 do not: 07:00 with a 06:30 wake-up (7 users), 06:00 with 05:30, 07:29 with 07:00, 07:00 with 07:00. They keep the morning message and the 21:00 push, exactly as today. With the morning message off, all but the last of these are reminded at the wake-up time.
1. With a tick every 15 minutes, every user with an early reminder has exactly two nominal ticks in its window. 19:00 is reminded at 18:30; 07:29 at 07:00. Never at or after the usual time. The second tick is a spare, not a guarantee: it lies 1 to 15 minutes before the usual time (15 for a time on the quarter, which the app's users mostly choose; 1 for 07:01), and a tick that starts late can miss a short one. Then point 5 applies.
2. Someone who trains shortly before going to bed, or works nights, can have a usual time that is earlier on the clock than the wake-up time (train 00:45, wake 06:30). They have no early reminder and keep the 21:00 push, as today.
3. **Midnight:** a usual time of 00:00 to 00:29 gets no early reminder (its moment would fall on the day before, whose plan is another day) and keeps the 21:00 push.
4. **Late trainers:** a user with an early reminder and a usual time after 21:00 (23:00) is not nudged at 21:00: the window is not closing yet. The reminder comes at 22:30. If both its ticks fail, that user gets nothing that day; stated, accepted.
5. A user with the field who was not reminded early (field set later in the day, both ticks failed, a refused push) still gets the 21:00 push when `u <= 21:00`. **One exception:** when the push service gave no clear answer, the early reminder counts as sent and the 21:00 push does not come, because a double push is the worse mistake.
6. A user whose stored time is out of date and who did not train after the early push gets nothing at 21:00: the evening safety net is gone for them. Decision 21 and criterion 12 want it so; R1 is what keeps the time right.
7. Who is asked is unchanged: today `planned` on the strip, not vetoed, not a deleted template, no `workout_logs` row for today, `workout_reminders` not switched off. All of it by the code that runs today.

## 4. The send record

New table, one row per user (it holds the last day, so it never grows and needs no cleanup job):

```sql
CREATE TABLE public.workout_reminder_sends (
  user_id    uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  sent_day   date NOT NULL,                 -- the IST day
  kind       text NOT NULL CHECK (kind IN ('early', 'evening')),
  claimed_at timestamptz NOT NULL
);
```

RLS on, no policy; all rights revoked from PUBLIC, anon and authenticated; `service_role` gets SELECT, INSERT, UPDATE only (the way `plateau_notices` is closed, migration 199, with the same kind of in-migration checks; that table has DELETE where this one needs UPDATE). The app never reads it and it does not sync, so it has no `updated_at` / `deleted_at` and no restore method (deviation from principle 8 and from the board rule for synced tables: this is server bookkeeping). `delete-account` is covered by the cascade. It holds no health data (OI-310 does not apply).

Four functions in `public`, all `SECURITY INVOKER`, `SET search_path TO ''`, EXECUTE revoked from PUBLIC, anon and authenticated, granted to `service_role`. They are in `public` because `service_role` has no usage on `private`; no elevated mode is needed. The migration file never writes the two words of the elevated mode, not even in a comment: `blast_radius_content_rules_lib.dart:37` would rate it catastrophic. Each function exists once, with one signature, so PostgREST has nothing to choose between. The casts of the parsed minutes sit inside a `CASE` behind the pattern check, because `AND` does not promise an order. After the apply, `has_function_privilege` is read live for `anon` and `authenticated` on all four (the platform grants EXECUTE to them directly).

1. `workout_reminder_open(p_usual text, p_wake time, p_morning_on boolean, p_kind text, p_now timestamptz) returns boolean`: section 3, the only place the rule exists. Raises on an unknown kind; an empty `p_morning_on` counts as on.
2. `workout_reminder_due(p_offset int, p_limit int, p_now timestamptz default now()) returns table(user_id uuid, usual_minute int)`: profiles for which early is open and which have no record for today. It does not know the preference (that has one reader, `_shared/notification_prefs.ts`: `user_preferences` with a snapshot fallback), so it asks with the morning message off. That is always the wider answer (`f > q` implies `f >= w`), and the claim asks again with the real one. `usual_minute` is for the text. `ORDER BY user_id`, called with literal `p_offset` / `p_limit`, so `check_unbounded_cron_reads.dart` holds; the claim and release calls return one value and carry an `// oi79-ok:` reason. All pages are read before the first claim of the run. Above 1000 due users another run's claims could shift a page; a user missed so is due again at the second tick.
3. `workout_reminder_claim(p_user uuid, p_day date, p_kind text, p_morning_on boolean, p_dry boolean default false, p_now timestamptz default now()) returns text`:
   - `not_open` when `p_day` is not the IST day of `p_now`, or the rule says no for the two profile times as they are now;
   - `taken` when a record for `p_day` exists;
   - else writes the record and returns `ok`. The write is one statement: `INSERT ... ON CONFLICT (user_id) DO UPDATE ... WHERE workout_reminder_sends.sent_day < excluded.sent_day`, and `ok` only when it touched a row. Two callers at once: one gets `ok`.
   - `p_dry` answers the same question and writes nothing.
   - `claimed_at` is `p_now`. No code reads it or `kind` except the release; they are there to answer "what was sent, and when" by hand.
   - A user deleted during the run raises a foreign key error; the function counts it as an error and sends nothing.
4. `workout_reminder_release(p_user uuid, p_day date, p_kind text) returns boolean`: sets `sent_day = p_day - 1` where the row is that day's and that kind's.

**Deviation from the design, on purpose.** The design says the record is "claimed in the pick RPC". The pick runs before the function knows whether today is planned, logged or switched off. A claim there would block the 21:00 push for users who were never reminded, which breaks point (4) of the design. So the pick only reads, and the claim is its own atomic call directly before the push.

**The promise:** at most one `workout_window` push per user per IST day, early or evening, and none at 21:00 after an early one. It is at-most-once: a crash or an unknown network result after the claim means no second try that day. Only a definite refusal releases the claim.

## 5. The Edge Function

`supabase/functions/workout-window-closing/` stays one function.

- Body: `readCronRunBody(req, { modes: ["evening", "early"] })`. `{}` stays the evening run, so cron job 13 is not touched. An unknown mode is still 400.
- **The switch:** `workoutReminderTimingOn()` = the code constant `WORKOUT_REMINDER_TIMING_BUILT` (`false` in this landing) and env `DISABLE_WORKOUT_REMINDER_TIMING` not exactly `true`. A `deps` seam lets tests turn it on.
  - Off, evening: today's code path. No new call of any kind. (One difference that no caller meets: the body `{"mode": "evening"}`, a 400 today, is accepted.)
  - Off, early: answers `{status: "disabled"}`, reads nothing, sends nothing. With `dry_run: true` it does run, read-only, so the live data can be checked before the flip.
- **How tests reach it:** the new `deps` members are optional (`timingOn`, `sendDetailed`), absent = the real function, like `logCronEnd` today. The off path keeps calling `deps.sendPushNotification`; the on path calls `sendDetailed` and never falls back to the boolean one, which cannot tell a refusal from an unknown. New cases wrap the fake client with their own `rpc`; `makeFake` and the existing cases are not edited.
- **Early run (on):** page `workout_reminder_due` to the end first, then the same steps as today over those users (schedule rows, vetoes, today's logs, names, preferences, partial days). It does not call `listUsersWithWeek`: `schedule_day_rows` already returns nothing for a user whose plan does not list the week. Zero rows is normal here, so `schedule_rows_empty` is evening only: a schedule function that wrongly returns nothing is found at 21:00, not before.
- **Before each push (on, both modes):** claim, with `isNotificationEnabled(prefs, user, "morning_checkin")` from the preference read the run already makes (a failed read sends to nobody, as today). `ok` sends; `not_open` and `taken` are counted and skipped; an error sends nothing and counts as an error. The claim is the last step before the send, so a slow run cannot remind after the usual time.
- **Result of the push:** `_shared/send_notification.ts` gets `sendPushNotificationDetailed`, returning `sent`, `refused` (no credentials, or a 4xx answer other than 408) or `unknown` (the request threw, 408, or any 5xx: a gateway can fail after the push was accepted). `sendPushNotification` becomes `=== "sent"` over it, so the eight other functions that import it see no change, and they are not redeployed. `refused` releases the claim; `unknown` keeps it. (429 is `refused`: the service did not take the request.)
- **The shared one-slot dedup:** the evening run keeps `shouldSendProactive` and `markProactiveSent` as they are. The early run calls neither. Writing `workout_window` into the slot in the morning would let another push type (a PR push, hourly) through a second time that day; the record is the early run's only dedup.
- **Telemetry:** same `cron_call_log` name, with `mode=early` in `error_summary` so the rows can be told apart; counters `claim_not_open`, `claim_taken`, `claim_errors`, `released`, `release_failed`. A failed due read, schedule read, whole veto read, preference read, every claim failing, or every push refused (`pushes_refused`, a revoked push key) ends the row `failed`. `alert_cron_failures` then pages at most once an hour while it lasts. Early successes hide a dead 21:00 job from `alert_cron_function_dead`, which goes by function name; `alert_cron_job_silent` goes by cron job and still sees it, and a 21:00 run that fails still writes its own `failed` row.

## 6. The cron job (migration B, with the flip)

```sql
SELECT cron.schedule('workout_reminder_early', '*/15 * * * *', $job$
  SELECT net.http_post(
    url := 'https://dedsavbjuwgarrhphgnl.supabase.co/functions/v1/workout-window-closing',
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'Authorization', 'Bearer ' || private.cron_get_secret()),
    body := '{"mode": "early"}'::jsonb,
    timeout_milliseconds := 120000)
  WHERE EXISTS (SELECT 1 FROM public.workout_reminder_due(0, 1));
$job$);
```

A quarter with nobody due makes no request and no log row. A due user who has no plan or already trained still causes a run (the pick knows only times); at 22 users with the field that is a few runs a day. IST quarters are UTC quarters (5:30). The pick scans `user_profile` 96 times a day: nothing at 50 rows; an index on the parsed minute is worth it from about 100,000 rows, and is not built now.

## 7. The text

Decided by the founder, 2026-12-23. Early, opens `/train`:

- title `Push Day at 7:00 PM`: today's workout and the user's own usual time, 12-hour clock; without a workout name `Workout at 7:00 PM` (the shared helper answers `your workout` there, so the title compares with `PARTIAL_DAY_FALLBACK_NAME`). The helper cuts a name at 40 characters;
- body `Don't overthink it, Rahul. Just show up.`; without a name `Don't overthink it. Just show up.`

The title says why the push came now, and shows an out-of-date time to the user at once. No guilt, no streak threat, no slang. A user who has already logged part of the day through the coach gets the same title with today's partial line as the body, unchanged (`Rahul — 2 exercises left in Push Day. Finish up and tap Complete.`); title and body then both use the name of the partial-day read. The 21:00 text does not change.

## 8. Tests (each new protection is broken once on purpose and must turn a test red)

**SQL** (`test/sql/workout_reminder_sends_local.sh`, local docker only):
- **the founder's promise as its own check**, over every `u`, every wake-up minute and none, message on and off: at each minute early is open, `m >= w`, and with the message on also `m >= q + 15`; plus named pairs off the quarter (wake 06:50 with 07:10: none; with 07:20 and the message off: 07:00) and an empty wake-up time with 07:00: none;
- the pick returns a user whom the message-on rule refuses, and the claim then says `not_open`;
- the rule over all 1440 minutes, every `u`, every wake-up quarter plus odd minutes and none, the morning message on, off and empty: early and evening are never both open; at 21:00 every user is open for evening or has an early reminder with `u > 21:00`; whether a user has an early reminder does not change during a day; "on" is never wider than "off"; the live pairs of section 3 by name; and a table of field values: null, empty, `7:00`, `24:00`, `07:00:00`, spaces, `morning`, 00:00, 00:29, 00:30, 21:00, 21:01, 23:59; every user with an early reminder has exactly two nominal quarter ticks;
- claim: ok, then taken, next day ok, yesterday refused, wrong day `not_open`, dry writes nothing; **two sessions at once: exactly one `ok`**; release only its own day and kind, then ok again;
- a user with no profile row; a deleted user; the cascade; anon and authenticated refused on the table and on all four functions.

**Deno** (`index_test.ts`, new cases; the existing cases stay unedited):
- off: the evening run makes no `workout_reminder_*` call; early reads and sends nothing;
- on: early sends only to due, planned, unlogged, enabled users; `not_open`, `taken`, error send nothing; the claim comes before the push; evening after an early send sends nothing; evening for a 23:00 user sends nothing; the preference `morning_checkin` reaches the claim (on, off, absent) in both modes, with `workout_reminders` set to the opposite so the wrong key shows; the title's clock (00:30, 12:00, 12:05, 13:00, 23:59) and the texts with and without a name, a workout name (none, `workout`, over 40 characters) and a partial day under another name; refused releases, unknown does not; early never reads or writes the shared dedup slot; dry run claims and sends nothing; each failed read ends the row `failed`; unknown mode 400;
- the due read has more than one page: users of the second page are reminded, and no claim happens before the last page is read;
- `sendPushNotificationDetailed`: 200, 400, 408, 429, 500, 502, throw, no credentials; the boolean version is unchanged for each.

**Dart:** a contract test pins the migration text to the reviewed draft (shape, grants, `ON CONFLICT` guard) and that the rule exists once. A second one, with migration B: the schedule, `mode` `early`, the `WHERE EXISTS` guard, the secret from `private.cron_get_secret()` and never a literal.

## 9. Order of work; every live step waits for its own founder go

**Landing 1 (built, switched off)**
1. Draft migration A at `supabase/local/drafts/workout_reminder_sends.sql` (so CI's throwaway database has it before the live apply; its README's rules: safe to run twice, deleted in the commit that adds the migration); code; tests; mutations; local gates; pull request; CI; code review.
2. **Go 1:** migration A (table and four functions). It is inert until the new code is deployed. Number from `scripts/mint_migration.sh` right before. Ledger and `live_schema_columns.json` in the same commit.
3. Merge. **Go 2:** deploy `workout-window-closing` from merged `main` (`verify_jwt=false`, as today). Inert too: the constant is false. Smoke: evening dry run, early disabled, early dry run.

**Landing 2 (the flip), its own two reviews**
Conditions: the dead time picker (OI-737) is resolved in the app; the founder wants the flip now rather than with R1.
4. **Go 3:** migration B (the cron job), first. The function of Landing 1 already knows `mode: early` and answers `disabled`, so the ticks do nothing yet and prove that the job works. In the other order a 23:00 user would be left out at 21:00 while no early job exists.
5. The constant goes; the env switch stays. Merge. **Go 4:** deploy.
6. Watch the first ticks: `cron.job_run_details`, `cron_call_log`, the record table.

**Undo:** set `DISABLE_WORKOUT_REMINDER_TIMING=true` (from the next run on, the single 21:00 run again); unschedule the job; only then roll the function back, because the version before Landing 1 answers `mode: early` with 400 and would page every hour. The table can stay. On the day the switch is set, a user already reminded early can also get the 21:00 push.

## 10. Files

New: the draft and its rehearsal script, migration A, one Dart contract test. Changed: `workout-window-closing/index.ts`, `message.ts`, `index_test.ts`; `_shared/send_notification.ts` and a test.
Documents: `docs/operations/CRON_REGISTRY.md` (Landing 2), `SECRET_INVENTORY.md`, `docs/sot_registry.yaml` (concept `server_workout_reminder_sends`), `docs/naming_conventions.md`, `docs/architecture/{ai,database,coach-one-rule,functionality-flow}.md`, `supabase/functions/CLAUDE.md`, `docs/ship_dark_pending_review.yaml`, `docs/audit/open_issues.md` (OI-708 and the picker).
Existing guards that name this function and must stay green unedited: `cron_auth_adoption_test.dart:45`, `cron_telemetry_adoption_test.dart:37`, `runbook_deploy_verify_jwt_test.dart:87`, `notification_prefs_parity_test.dart`, `notification_prefs_server_guard_test.dart:39`, `server_push_day_rules_parity_test.dart`. `check_cron_registry.dart` needs the registry row in the commit of migration B.
Coach-one-rule: a new row `fn:workout-window-closing`, "reminder 30 minutes before the usual time", `own:` this plan. When R1's card says the time of the reminder, it must reuse this rule through a fixture.

## 11. Overlap with the other two sessions (read 2026-12-23 21:36 IST)

- Captain's Log session: no server file, no migration in work. Its part 4a-3 will need one migration later. Shared documents only.
- Scale session: pull request 616 is merged and migration 219 is live; its `restore-user-snapshot` deploy may be waiting. One migration or deploy at a time, so I ask before mine.
- OI-502 (the design's point 6) is about chat times and counts. It shares no code with this.

## 12. Known limits

- **Early mornings:** decided by the founder, 2026-12-23: no early reminder at or before the wake-up time, or together with the morning message (section 3; with the morning message switched off the rule allows it at the wake-up time itself). The rule goes by when the message is due, not by whether it arrived; `morning-alert` sends only for wake-up times from 03:30 to 12:29, so a user who wakes outside those hours (13:00 and trains at 13:30, or 03:00 and trains at 03:15) can have neither and keeps the 21:00 push. Seconds of the wake-up time are ignored.
- **Mondays:** the weigh-in sentence is sent at the wake-up time also when the morning message is off. Such a user, training within half an hour of waking up, gets that sentence and the reminder together, on Mondays only. No live user has the message off.
- When the preferences cannot be read at both ticks, the early reminder is lost that day; the 21:00 run reads them again.
- The push service answers 200 also for a user without a registered device. That counts as sent, as today.
- `streak-guardian` (20:00) is unchanged and can still come on the same day, as today.
- `coach_memory` has a column of the same name. It is empty live; the app's own field is in `user_profile`, and only that is read.
- A stored usual time that is out of date moves the reminder to the wrong hour. R1 is the fix.
- Reminders are in IST for everyone, like every other push.

## 13. Review log

**Round 1** (one independent seat, 2026-12-23, on v1): needs-changes; 0 P0, 2 P1, 3 P2, the rest P3.

| Finding | Answer in v2 |
|---|---|
| P1: "no user gets one push more" is false for people who train before 21:00 | Section 1 says it; a condition of the flip |
| P1: a 5xx can follow an accepted push, so a release could double it | Only a clear refusal releases. 429 stays a refusal, against the reviewer's list: a rate limit means not taken |
| P1, second part: an unknown result also costs the 21:00 push | Rule 4, exception |
| P2: the second tick can be 1 minute wide | Rule 1 calls it a spare. The window is not widened: `m = u` would remind at the training time itself |
| P2: draft folder, the two words, live privilege check, grants wording, cron registry | Sections 4, 9, 10 |
| P2: paging and log rows | Sections 5, 6 |
| P3: mode body, offset, cast order, importers, `coach_memory` column, order of steps, undo | Taken over |
| P3: the table count in CLAUDE.md would break a gate | Not so: that gate has one location to compare and cannot fail on a new table (`check_doc_internal_consistency.dart:53-64`) |
| P3: cut `p_now` and `p_dry` | Kept: there is one signature each, `p_now` is the only way to test the clock and `p_dry` the only way an evening dry run counts right |
| Not checked by the seat: two sessions at once | A named test in section 8 |

**Round 2** (a second independent seat, 2026-12-23, on v2; it built and ran the SQL of section 4 from the plan's words, with two real sessions, all roles, 1440 minutes): needs-changes; 0 P0, 0 P1, 3 P2, 6 P3. The SQL behaved as written.

| Finding | Answer in v3 |
|---|---|
| P2: how the new calls are injected is not said, and the test kit has no `rpc` | Section 5, "How tests reach it". Not taken: a fallback to the boolean sender |
| P2: migration B has no test | Section 8 |
| P2: between deploy and cron job a late trainer gets nothing | Section 9: the cron job comes first |
| P3: undo order, same-day switch | Section 9 |
| P3: early mornings | Section 12, measured again live: 9 of 22 meet the morning message; a founder decision before the flip |
| P3: stale time, the 200 without a device, paging test, wording of 30 minutes, words missing for the SQL | Taken over |
| P3: cut `claimed_at` and the dry run while off | Kept: a day's record without a time cannot be checked by hand, and the dry run is the only look at live data before the flip |

No finding of round 2 changed the rule, the table or the four functions.

**After round 2** the founder decided three points (v4): everyone with a usual time is reminded (section 1), the early mornings (section 3), the words (section 7). The second changes the rule, so v4 gets a third review. Landing 2 gets its own two reviews.

**Round 3** (a third independent seat, 2026-12-23, on v4; it ran the rule over every pair of times, 4.15 million rows): needs-changes; 0 P0, 1 P1, 3 P2, 4 P3. The rule does what the founder decided. The P1 and one P2 are missing tests (the promise as its own check, the wrong preference key), two P2 are the title's fallback name and the partial-day line (section 7), the P3 are unstated cases (section 12) and how to write the SQL. All taken over in v5; nothing in the rule, the table or the signatures changed. **Converged for Landing 1.**

**Code review of Landing 1** (a fourth independent seat, 2026-12-23, `b7d99c944`): 0 P0, 0 P1, 2 P2 (missing tests), 4 P3; `docs/reviews/b7d99c944-review.md`. It compared the 21:00 run with the old version over 190 cases: identical.
