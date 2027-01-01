# AS7, landing 2: the workout reminder at the usual training time, switched on

Date: 2026-12-24 (v3, after its two reviews; the findings of the code review are taken in). Issue: OI-708. Landing 1 and the rule: `docs/plans/athlete-state-as7-server-reminder.md` (v5, three reviews; migration 220 and `workout-window-closing` v31 are live, switched off). This plan changes no rule, no text and no table. Execution: inline, one worktree. Tier platform (a migration, an Edge Function). Two independent reviews of this plan and one code review before the merge (CLAUDE.md §4.12.4: a flip gets the full pass), with the record `docs/plan-reviews/as7-switch-on.md` (`review_rounds: 2`, `ground_truth_verified: true`, `verdict: converged`, `bpass: accepted`).

**One sentence.** One cron job asks every quarter of an hour whether somebody is due, and the constant that keeps the early reminder off goes.

## 1. What a user sees
- Whoever has a usual training time in the profile, a planned session today that is not finished, the workout reminder on, and a training time that is not within about half an hour of waking up: one message about 30 minutes before it (`Push Day at 7:00 PM`) and none at 21:00 that day, also when the workout is still open then (founder decision 21).
- Everybody else: the 21:00 message, as today.
- Free and PRO alike. A new user gets the usual time from Edit Profile, or from the R1 card once that is on; until then the 21:00 message.
- Live today (read 2026-12-24, all accounts are testers): 22 profiles have a usual time. 12 would get an early reminder (usual times 03:30, 06:30 three times, 07:30 three times, 17:45, 18:00, 18:30, 19:45, 22:30; the reminders open at 03:00, 06:00, 07:00, 17:15, 17:30, 18:00, 19:15 and 22:00), 10 train too close to waking up and keep 21:00.

## 2. The three conditions of landing 1
1. **OI-737, the times under Notifications.** Merged with pull request 631. The row now says `On training days, when your workout is not finished yet`, which is true before and after. Phones get it with the next Android build, the web app at once. An older phone app keeps the picker that does nothing, exactly as today, so the flip does not have to wait for the build.
2. **With the R1 card or before it: before (recommendation; the founder decides with the go).** R1 hangs on the suggestion cards, which go on with the whole Captain's Log. Without R1 a usual time can be out of date; the title names it (`... at 7:00 PM`), so the user sees it at once and can change it in Edit Profile. R1's own ship-dark row asks for this order too: the card says that the reminder reads the time, which is only true after this flip.
3. **The cron job first, the deploy second** (section 4).

## 3. The changes
**Migration B** `<n>_workout_reminder_early_job.sql` (number from `scripts/mint_migration.sh`, right before the apply):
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
Safe to run twice: `cron.schedule` with a name rewrites the job of that name (pg_cron 1.6.4, as in 188). The file has the four header lines every migration has (Intent, Destructive, Rollback strategy, Linked diagnose-doc) and its rollback as a comment without a quoted name: one inside `cron.unschedule(...)` would make Gate 31 read the job as gone, in a comment too (188:57).
Until the apply the text waits as `test/sql/workout_reminder_early_job_draft.sql`: a file with a number may not be committed before it is applied (`supabase/migrations/CLAUDE.md`). The Dart test reads the draft or the migration, whichever is there (as landing 1 did; there the draft lay in `supabase/local/drafts/`, which `land_pr.sh` no longer lets through), and the commit after the apply moves it byte for byte, with the ledger entry, the registry row and the snapshot. It is not run in a rehearsal: the first run is the first tick, and until the deploy the function answers it `disabled`.

**The function.** `reminder_timing.ts`: `WORKOUT_REMINDER_TIMING_BUILT` goes; `workoutReminderTimingOn(killSwitch = Deno.env.get("DISABLE_WORKOUT_REMINDER_TIMING"))` returns `killSwitch !== "true"`. No other statement of the function changes; the comments that say "built, switched off" do (`index.ts:4-5, 20-26, 98`, `reminder_timing.ts:6`), line for line in `index.ts`, because four entries of `sot_registry.yaml` cite lines further down in it. The path of today stays behind the switch, word for word: it is what the switch goes back to. It goes four weeks after the deploy; OI-739 (with that date) holds this, not the ship-dark row, which the flip closes.

**Tests that say "switched off" today** and must say the new thing: `index_test.ts` (it imports the constant, so today the whole file would not load; `the switch is built off ...` becomes the switch's own four values; `mkDeps`, line 331, gets `timingOn: () => false`, or 22 tests of the old 21:00 run meet the new one; the four `AS7 off` cases take that seam out again and set `DISABLE_WORKOUT_REMINDER_TIMING=true` in the environment, and a new case takes it out with nothing set: both runs claim. Without this last one a switch that never reaches the handler passes every test: the second review tried it), `test/contracts/workout_reminder_sends_migration_test.dart` (`built switched off, and no migration schedules the early run yet`). New in the Dart test, as landing 1 planned: exactly one migration schedules the job; every 15 minutes; `mode` `early`; the `WHERE EXISTS` guard over `workout_reminder_due(0, 1)`; the secret from `private.cron_get_secret()` and no literal; the whole URL with this project's id (a wrong one would answer 404 every quarter while the job counts as succeeded); the timeout; a mode the function takes; no quoted name inside `cron.unschedule(`. `deno check` on both functions touched, and the four registry ranges of `index.ts` read again.

**Documents:** `CRON_REGISTRY.md` (the row, in the commit of the migration: Gate 31) and `backups/live_cron_jobs.json` (read back after the apply), `SECRET_INVENTORY.md` (what the switch does now), `ai.md`, `supabase/functions/CLAUDE.md`, `sot_registry.yaml` (`server_workout_reminder_sends`: its text, and its three line ranges worked out again from the functions, because `reminder_timing.ts` gets shorter than the range that stands there), `coach-one-rule.md` (the function's row), `functionality-flow.md`, `ship_dark_pending_review.yaml` (this row goes; the R1 row, which names the constant), `athlete-state-r1-usual-start.md` (says "switched off" twice), OI-708. While the merge waits for the deploy, `main` describes the reminder as switched on; the texts name OI-708 for what is live. And the header of `morning-alert/index.ts`: it says "for PRO users", but since OI-202 every user gets the message, a free one its own text (`index.ts:253-260`); the first review took the header at its word.

## 4. Order; every live step has its own go
Before each of the two: read the scale session's board and the open pull requests, and take in the latest `main`; one session at a time does a migration or a deploy.
1. Plan reviews, code (with the SQL as a draft), tests, mutants, pull request, GitHub green, code review. The merge waits for step 2: what is on `main` must be true, and the code on it says "on".
2. **Go A: the cron job.** `sh scripts/mint_migration.sh workout_reminder_early_job` (the number only, no `--stub`); run the job's own condition alone, which only reads (`SELECT 1 WHERE EXISTS (SELECT 1 FROM public.workout_reminder_due(0, 1))`); apply the draft's text under `<n>_workout_reminder_early_job`; read the job back (`jobid, schedule, active, command`). The live function answers `mode: early` with `disabled`: nobody gets anything. Watch two quarters: `SELECT * FROM workout_reminder_due(0, 1000, '<the quarter>')` says who was due; a quarter with somebody has a `mode=early; disabled` row in `cron_call_log`, one without has none; `cron.job_run_details` says succeeded for both. Draft to migration (`cmp`), ledger, registry row and `backups/live_cron_jobs.json` in one commit; checks green; merge.
3. **Go B: the deploy** of `workout-window-closing` from merged `main` (`verify_jwt` false, as today), begun after 08:00 and finished by 17:00 IST: no reminder of the live list opens between 07:15 and 17:15, and nobody had the 21:00 message of the day yet. Read the list again on the day, and the dashboard's list of secrets: `DISABLE_WORKOUT_REMINDER_TIMING` must not be there (a dry run does not ask it, so it would not show). (Not after 21:15, as v1 allowed: whoever trains at 23:00 would have today's message at 21:00 and the early one at 22:30.) Read the deployed files back, then one early dry run (it can only show that the new code runs: nobody is due at that hour).
4. **Watch.** The table shows claims (`kind`, `sent_day`), not deliveries; those stand in the function's log line (`sent`, `errors`, `claim_errors`, `released`) and in OneSignal's own list, where two messages to one person on one day would show.
   - The day of the deploy: early rows for those of the five evening trainers who have a planned session. The seven who train in the morning are past their time and get the 21:00 message, as today: no fault.
   - The next morning: the seven, at 03:00, 06:00 and 07:00.
   - The founder's own phone gets a usual time an hour ahead, on a training day, and the message is read there.
   - No `failed` row in either.

**The way back.**
1. `DISABLE_WORKOUT_REMINDER_TIMING=true` in the dashboard. The next `mode=early` row must say `disabled`; how fast a running function sees a new setting is not measured. If it does not: deploy the saved v31 (`backups/edge_function_payloads/workout-window-closing/v31_6124e98.json`), in which the reminder is off in the code. From then on everybody has the 21:00 message again. Whoever was reminded earlier that day gets both, once.
2. Then unschedule the job, never the other way round: with the reminder on and no job, whoever trains after 21:00 has no message at all.
3. Then the repository, or it says "on" while nothing runs: a migration that unschedules, the registry row, the snapshot, the ship-dark row back, OI-708.
Never below v31: the version before it answers the job with 400, a failed row every quarter with somebody due.

**Accepted, written down so that nobody looks for it later:**
- The claim is written before the push. When the database wrote it and its answer was lost, or the push service gave no clear answer (a timeout, a 5xx), the person gets no further reminder that day, not at 21:00 either: it may have arrived, and nobody is reminded twice (landing 1, section 3, point 5). In a bad quarter of an hour at OneSignal that is everybody due in it, and the run still says `success` with `errors` in the log.
- The 21:00 run needs the claim for everybody. When that function fails for all, nobody is reminded, the run says `failed` and `alert_cron_failures` tells of it.
- A run in which every push was refused (a 4xx) says `failed` too: that is what a revoked push key looks like. A single person without a phone could look the same. On 23 December OneSignal took all four pushes of the 21:00 run; a person it refuses would show as an alert, and is then looked at by hand.
- A workout finished on the phone and not yet sent up is reminded all the same, as at 21:00 today; a reminder at 18:30 meets it more often than one at 21:00. A session moved or swapped after the reminder went out was reminded under its old name.
- The times are read as Indian time, also for somebody who travels, as every push here.
- Whoever trains after 21:00 and gets a session for today only after the half hour before it has begun has no reminder that day.
- Whoever has not opened the app for a week gets no morning message, and the rule still leaves out the early reminder close to waking up: they keep the 21:00 one.
- `alert_cron_function_dead` looks at the newest success of a function, which the early runs now give every day; a 21:00 job that stops is found by `alert_cron_job_silent`.

## 5. Load
- The database has slow spells: 13 of 1,898 cron starts in the last seven days failed with `job startup timeout`, in eight clusters. A quarter whose run never started has a second one (landing 1, section 3, point 1), and whoever trains by 21:00 and got no reminder still gets the 21:00 one.
- One quarter with nobody due costs one query: 0.3 ms when warm, 130 ms in a fresh connection (measured on the live data, read only). It makes no request and writes no log row. The query looks at every profile with a usual time, so it is measured again before the store launch (OI-708).
- The run takes one user after the other: a claim, a push and a few reads each, and the push has no time limit of its own. One push that hangs can cost the rest of that quarter; they are due once more in the next. Both are measured with the due query before the store launch (OI-708).
- 96 starts a day on top of about 270. `cron.job_run_details` is cleaned once a day by `db_maintenance_nightly`.
- `alert_cron_job_silent` covers the new job without a change: for `*/15` it pages after 79 minutes without a start.

## 6. Not in this step
The R1 card's own switch; the port of the rule into the app (R1 shows no reminder minute, so there is no second copy); any other push.

## 7. What the reviews were asked
Round 1: is anything in landing 1's plan or code not true any more on today's main; the order of the two live steps; the tests that pin "off". Round 2, on v2: is what round 1 found closed, and is anything in v2 itself wrong.

## Review log
Round 1 (one seat, v1): `needs-changes`, 0 P0, 0 P1, 7 P2, the rest P3. Taken: the tests that would have gone red, the draft of the SQL, the hour of the deploy (v1's evening option reminded a late trainer twice), the losses that are accepted, the record, the documents and comments, the four header lines, the date for deleting the old path, a real phone. Not taken: "the morning message is PRO only, so a free user loses the early reminder for nothing": not so, the code sends it to every user; the file's header was wrong and is corrected here.
Round 2 (a fresh seat, v2): `needs-changes`, 0 P0, 0 P1, 6 P2, the rest P3. It put v2's code and tests together in a copy: 73 green, and two wrong switches green as well. Taken: the test with the real switch and nothing set; what the table can and cannot show; the way back to its end, with the saved version as the second brake; the push service without an answer; the right alert; the comments line for line; the commands of the day. Not taken: another meaning for "every push refused" (it is how a revoked key is noticed; one person without a phone has not been refused so far).
