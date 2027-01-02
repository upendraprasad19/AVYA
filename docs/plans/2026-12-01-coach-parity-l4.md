# Coach/app one rule, Landing 4: server jobs and coach tools use the app's rules (OI-538, OI-536)

Plan v3, 2026-12-01, measured at `5b4f7bd6` / `2c881b4d` (main). Fact-finding reports (code read, four Sonnet seats):
`scratchpad/l4/report1_pushes.md`, `report2_rank.md`, `report3_plateau_ontarget.md`, `report4_read_tools.md`.
Reviews: round 1 (three seats, 7 P1) folded as `[R1-..]`; round 2 (three seats on v2: 4a/4c no P1, 4f and the order
converged, 4d / 4b / 4e one or two P1 each) folded as `[R2-..]`. **Split (CLAUDE.md 4.12.1):** two rounds kept surfacing
material issues, so from round 3 each piece is reviewed on its own and built as soon as it converges; this file holds
all six pieces, each self-contained. Every anchor is re-measured at build time.

## Founder decisions
- 2026-11-30: (c) coach and app follow one rule; (e) the MCPO gap rule is the server's ("days since the last
  workout > 14"), the app adopts it; (f) rank weeks count from onboarding on the server and in the snapshot; (g) one
  plateau definition, the app's e1RM `plateau_scan`, used by the push and the weekly report. OI-403 stays out.
- 2026-12-01, asked during this plan:
  1. `getExerciseHistory` becomes FREE.
  2. Rank weeks count from `user_profile.onboarding_completed_at` on BOTH sides; no stamp -> signup (app: auth
     `createdAt`; server: `users.created_at`).
  3. Both "Nutrition Compliance" numbers mean on-target days over complete days (the History screen's rule).
  4. The 8 pm protein push bar is 80 % (an in-day bar with no app counterpart; the app judges finished days at 90 %).
  5. The plateau push fires once per lift per plateau.

Facts behind 2: `onboarding_completed_at` is never overwritten once set (`auth_session_bootstrapper.dart:446-450`;
`shouldRefuseOnboardingOverwrite`); live 2026-12-01: 40 of 50 users have it, none before signup, one more than 7 days
after; an account with local evidence and no stamp is stamped "now" by the self-heal (pre-launch test accounts only).

## Method (every piece)
- **Execution: inline**, one worktree and one PR per piece, one writer. **Order: 4a, 4c, 4d-i, 4d-ii, 4d-iii, 4b-i, 4b-ii, 4e-i, 4e-ii, 4e-iii, 4f.**
- **Ports:** in `_shared/`, ONE fixture under `_shared/testdata/`, a Deno test over the port and a Dart test over the
  APP's own code on the same file. Hive-bound app code is fed through the app's real writer or restore path:
  schedule rows through `WorkoutWriteService.upsertScheduled` (`workout_write_service.dart:718`) under `setUpHiveForTests`; nutrition rows through the slot engine harness (`nutrition_slot_harness.dart` / `NslotRemote`) [R3-4c P3]; exercise rows through
  `restoreExerciseLogsForSyncDomain` with `SyncHarness` / `SyncStubServer.pagedTables`
  (`test/sync/exlog_restore_fingerprint_l1a3_behavioral_test.dart:58-62`, `workout_log_id` from `workoutLogIdForDate`;
  the restore writes `sets`) [R2-C, R2-B]; the bookkeeping harness of
  `workout_completion_bookkeeping_behavioral_test.dart`.
- **Schedule source on the server:** the week rows (`user_schedule_weeks.days`, a Monday counted only when
  `user_workout_plan.weeks` lists it), never the push-only `scheduled_workouts` copy (no cloud delete: a regenerated
  plan's old rows stay). Read through ONE SQL function (4a): `schedule_day_rows(p_user_ids uuid[], p_from date,
  p_to date, p_offset int, p_limit int)` returns `(user_id, day date, type, status, completed_at, reason,
  workout_name)` for listed weeks only, so a span read never ships the exercise arrays [R2-A, R4-4a]; `reason` is read
  by 4c and 4e (`pre_onboarding`), not by 4a. Remaining `scheduled_workouts` readers outside this landing
  (`hold_week.ts:94`: holds are signalled only by `week_number > 4` there) are listed in the 4f table with that reason.
- **Live checks without side effects** [R2-A]: every push job this landing changes gains a tested `dry_run` body flag
  (cron auth still required): it computes and returns the counters, sends nothing and writes no dedup row. Live check =
  one dry-run invoke after deploy, then the next real tick's `cron_call_log`.
- **Deploy rule:** before deploying, `deno info` each `supabase/functions/*/index.ts` and deploy every function whose
  bundle includes a changed file (e.g. `coach_memory.ts` reaches 13 bundles through `proactive_dedup.ts`;
  `rank_engine.ts` also reaches `proactive-coach-promotion`), or record why the live bundle is safe; `verify_jwt` read
  from the live function; anon boot check for `verify_jwt=true`.
- **Records:** one diagnose per piece; one closure ledger `docs/audit/coach-parity-l4.closure.yaml` (Gate 40); a
  plan-review record per branch; SoT entries with `behavioral_test_path`; registry ranges recomputed; `CRON_REGISTRY.md`.

---

## 4a The pushes follow the week strip and the streak walk (server + one migration)

### Defects
- **A1** `streak-guardian` (20:00 IST) has no schedule read (`index.ts:132-134`, `:168-171`): a rest, moved or dropped
  day draws "Don't break your streak".
- **A2** it quotes the cached `current_streak_days`; an idle user whose chain the app would break is told a streak.
- **A3** `workout-window-closing` (21:00 IST) nudges `scheduled_workouts` rows not in `(completed, skipped, rest)`
  (`index.ts:134-137`): moved / dropped / leftover / stale-plan rows draw "still happening?".
- **A4** `i-see-you-callout` says "two weeks of consistent work behind you" (`index.ts:356`) for 14 distinct logged
  days in 28 (`streak_gate.ts:13-18`): a streak claim the app's streak need not support.

### Surfaces mirrored, divergences stated
- 8 pm = the streak walk (`workout_repository.dart:430-600`) + the strip for "today is a training day not done". Push
  policy without an app number: the `current_streak_weeks >= 2` eligibility; the app banner also shows on a `skipped`
  / `pending` today and has a personal-hour gate (median + 3, clamped 18..23); the push does neither.
- 9 pm = the strip (`calendarDayStatusOf`): only `planned` today.
- i-see-you: no app concept; the copy states its own gate [R2-A].

### Design
- **Migration** (`mint_migration.sh schedule-day-rows`): `public.schedule_day_rows(p_user_ids uuid[], p_from date,
  p_to date, p_offset int, p_limit int)`: for each user, each week whose Monday is in
  `[date_trunc('week', p_from)::date, p_to]` and that `user_workout_plan.weeks` lists, each `schedule_<d>` key of
  `days` with `p_from <= d <= p_to`: `type`, `status`, `completed_at`, `reason`, `workout_name` (and every other key
  `partialDayWorkoutName`, `partial_day_count.ts:113-122`, reads; the TS rebuilds that object) as text;
  `ORDER BY user_id, day`, `OFFSET p_offset LIMIT least(p_limit, 1000)` [R3-4a P1]. `SECURITY DEFINER`,
  `search_path = ''`, EXECUTE revoked from PUBLIC / anon / authenticated, granted to `service_role` (post-apply:
  `has_function_privilege` live check); at most 100 users and 70 days per call (raises otherwise). Rehearsed in local
  docker (listed / unlisted week, missing key, two weeks, a `p_from` mid-week, paging, a malformed key, an impossible
  date `schedule_2026-02-30`, a non-object value). plpgsql: only keys matching `^schedule_[0-9]{4}-[0-9]{2}-[0-9]{2}$`
  are read, the date cast sits in a per-key `BEGIN ... EXCEPTION` block (an impossible date or a non-object value is
  skipped, never raised: one bad key must not fail the read for 100 users), as the app ignores non-date keys
  (`_scheduleRowBounds`, `workout_repository.dart:~616`) [R4-4a P2]. `applied_migrations.json` gets
  its entry (`check_migration_ledger_paired.dart`); `live_schema_columns.json` unchanged (no column) [R3-4a P2].
- **`_shared/schedule_rows.ts`**: `loadScheduleDays(supabase, userIds, from, to)` -> `{days: Map<uid, Map<dateKey,
  row>>, failed}`: chunks of 100 users, each paged with `p_offset` / `p_limit` until a short page (the
  `check_unbounded_cron_reads.dart` rpc rule, lines 97-98 / 398); a span over 70 days is sliced into calls of at most
  70 days (4b reads up to 104 weeks); any error -> `failed`. Deno test: a fake that returns
  full pages of the cap, then a short page, is read whole [R3-4a P1].
- **`_shared/strip_day.ts`**: `stripDayStatusOf(row, {isPast, isToday})`, `isStripTrainingDay`, port of
  `calendar_day_status.dart:43-63` with the SHIPPED training rule: `enable_logged_counts_as_phase_training_day` is
  default OFF and set nowhere in `lib/` (`plan_engine_flags.dart:495-499`), so training = `workout` /
  `custom_template` [R2-A]. `rowAsShown(row, dateKey)`: moved / dropped -> null; a `completed` row whose
  `completed_at` IST date is earlier than its own date -> `planned` (the only two transforms of `getScheduleForDate`,
  verified R2); `completed_at` parsed as the app does (`workout_schedule_read_service.dart:1083-1092`): a hand port
  of Dart's `DateTime.tryParse` grammar (never `Date.parse`, which reads offset-less text as UTC in Deno): with an
  offset -> that instant's IST date; offset-less or date-only -> IST wall time (the app runs on IST devices; real
  writers emit offset-less text) [R2-A, R4-4a P3].
  Fixture `strip_day_fixture.json`: statuses `planned`, `completed`, `rest`, `moved`, `dropped`, `pending`, `skipped`,
  leftover `paused`; types `workout`, `custom_template`, `logged`, `rest`, `off`, `REST`; rest hybrid; early
  completion with `completed_at` `Z` (IST next day), `+05:30`, offset-less, date-only, null, absent, unparseable (the
  app's `tryParse` null: no demotion), an impossible calendar date (`2026-02-30T10:00:00`: the Dart side decides, the
  port follows); a row with absent `type` or `status` (`'none'` defaults, `calendar_day_status.dart:48-49`); null row
  [R5-4a P3]. Dart side: rows
  seeded with `upsertScheduled`, read with `getScheduleForDate` + `calendarDayStatusOf`.
- **`_shared/streak_fresh.ts`** `streakIsCurrent(lastWorkoutDate, todayIST, rawDays)` (the RAW rows: `rowAsShown`
  nulls moved / dropped rows, which the guard must see) [R4-4a P3]: true when (1) the `last_workout_date` day itself
  has a row that is `completed`, or type `rest` / `off`, or status `moved` / `dropped` (the stored streak was computed
  with that day at `i == 0`, where a blank or a `planned` day is tolerated; at `i > 0` the walk breaks on it) [R4-4a
  P2], and (2) every IST day strictly between `last_workout_date` and today has a row (from a listed week) whose type
  is `rest` / `off` or whose status is `moved` / `dropped`; anything else (a `completed` day too: the walk counts it +1, so the stored value lags [R2-A];
  `REST`; `logged`; a rest hybrid; an absent row: a MID-gap blank day ends the chain, `:508-531`, a trailing gap is
  skipped, the guard says false for both), a span over 56 days, a null `last_workout_date` or a failed read -> false.
  The true set is a subset of the days the walk skips with no decision (`:537-540`): the guard can be quieter than the
  app, never louder [R3-4a P2]. Residual, named [R2-A]: bookkeeping writes `last_workout_date` always but
  `current_streak_days` only after the restore has settled (`workout_completion_bookkeeping.dart:159-178`); a workout
  finished on a fresh install before the restore settles leaves an older streak beside a new date until the next app
  open (the reckon pushes the walk). Not detectable from the server; accepted (pre-launch, one session wide).
  Fixture `streak_fresh_fixture.json`: the Dart test seeds rows, runs the REAL bookkeeping on the last workout day (seam
  clock), reads the stored streak, moves the clock to today, runs the walk: `fresh` true => walk == stored; the Deno
  test asserts the exact `fresh` value of every case (an "always false" mutant must redden it) [R3-4a P3]. Cases: a
  mid-gap blank day (a later row exists), `REST`, `logged`, a rest hybrid, a moved day, a completed in-between day
  (fresh false), a frozen day, a missed day with a freeze available, today planned, a `last_workout_date` day that is
  blank with a later row (fresh false), a `planned` `last_workout_date` day (fresh false) [R4-4a P2]. Dart runs under
  `TZ=Asia/Kolkata`.
- **streak-guardian**: deps gain `loadScheduleDays`. After the today-logs filter, candidates with a null
  `last_workout_date` or one before `today - 56` are not fresh (no read, no send); one read over
  `[max(min(last_workout_date of the rest), today - 56) .. today]` (the `last_workout_date` day included; at most 57
  days, inside the 70-day limit)
  [R3-4a P1]; send only when today's
  `stripDayStatusOf(rowAsShown(row), isToday)` is `planned` AND `streakIsCurrent`. Failed read -> nobody,
  `schedule_read_failed` in the response and `cron_call_log.error_summary` (status success, the `hold_read_failed`
  precedent); counters `rows_read`, `today_planned`, `fresh`, `sent`; `rows_read == 0` with candidates -> summary
  `schedule_rows_empty`. `dry_run`: the body is parsed inside try/catch (absent or unparseable = a real run); a dry
  run still writes its `cron_call_log` row via `logCronStart`, marked by an `error_summary` of `dry_run` so a reader
  can tell it from a tick [R3-4a P2]. The select grows by `last_workout_date`.
- **workout-window-closing**: candidates = users with today's row from `loadScheduleDays` over the users with a listed
  week this Monday (one paged read of `user_workout_plan` `weeks` containing the Monday, then the function); nudge only
  strip `planned`; name = `partialDayWorkoutName` of the rebuilt row; the template read and the deleted-template
  filter go (the week row is the day): `deleted_template_filter.ts` and its tests (`index_test.ts:6,31-70`) are deleted
  if nothing else imports it (verified R4: only `index.ts` and `index_test.ts`; tests `:29-70`, imports `:4-7`). The
  handler tests built on `tables()` (`:340-352`, the `scheduled_workouts` fixture), the "Template Push" assertions
  (`:400,:451,:495`), the S0 pins `:319` (`realDeps()` members gain `loadScheduleDays`) and `:326`, and the `paused`
  case `:410-422` change; the pure `selectWindowClosingMessage` test at `:305` does not. Window-closing's deps gain
  `loadScheduleDays` and a `listUsersWithWeek(monday)` read (so `makeFake`, which has no `.rpc` / `.contains`, is not
  extended: both reads are injected) [R5-4a P2]. A failed read -> nobody nudged, `schedule_read_failed` logged and in the summary [R4-4a P3]. Same
  counters, alarm, `dry_run`. `lib/features/train/CLAUDE.md:62`'s stale `WorkoutScheduleService.upsertScheduled`
  name corrected.
- **i-see-you-callout** [R2-A]: gate unchanged; copy "Saturday session, 14+ training days in the last four weeks. The
  discipline is holding, Sailor. Carry on." (the gate is >= 14; copy checked against the Wardroom soul at build); a NEW
  pin of the copy (none exists today) [R3-4a P2]. Nothing else changes.
- **Pins** [R2-A]: `streak_guardian_eligibility_test.dart` (select regex), `streak-guardian/index_test.ts` and
  `workout-window-closing/index_test.ts` (every case mapped kept / changed / removed with reason in the diagnose; the
  `paused`-nudged case at `:410-422` becomes not nudged), SoT `partial_day_reminder_count` (unchanged code, range
  check) + new concept `server_push_day_rules`, `CRON_REGISTRY.md:32,34,39` [R3-4a P2].
- `last_workout_date` can be tomorrow (migration 156 clamps to IST today + 1): a date after today is not fresh and is
  left out of the read bound [R5-4a P3].
- SQL implementation [R5-4a P3]: `#variable_conflict use_column` (the `RETURNS TABLE` names are OUT variables);
  `jsonb_typeof(days) = 'object'` before `jsonb_each`; keys validated set-based (the regex plus a date check through a
  safe helper), the per-key exception block kept only as a backstop; a key is read only from its own week row
  (`week_start <= d < week_start + 7`), so `ORDER BY user_id, day` is unique and paging cannot skip or repeat.
- No kill switch (cron pushes; the payloads in `backups/edge_function_payloads/` are the rollback; the SQL function is
  additive).

### Tests
Fixtures both sides; SQL: CI runs no SQL, so the function's body (listed weeks, key filter, impossible dates, paging
order, the caps) is pinned by the local docker rehearsal (self-attested) plus a presence-only source contract over the
migration text (`search_path = ''`, the three REVOKEs, the `service_role` GRANT, `p_offset` / `p_limit`, the key regex,
the own-week bound; mutated once); SoT `server_push_day_rules` says so, `behavioral_test_path` = the Deno fixture tests
[R5-4a P2]; handler tests: rest / moved / dropped / none today -> no send; planned + fresh ->
send; planned + blank / `logged` / completed-in-between day -> no send; failed read -> none + summary; empty -> alarm;
`dry_run` sends nothing and marks nothing. Window: planned -> nudge; moved / dropped / paused / rest / completed /
unlisted -> none. Mutants: each port branch, `completed_at` parse, span bound, failed-read direction, alarm, dry-run.

### Deploy
Migration apply; `streak-guardian`, `workout-window-closing`, `i-see-you-callout` + the deploy rule's list; dry-run
invokes (the counters come from the dry-run response and the function logs; a healthy tick's `cron_call_log` row
carries none) [R4-4a P3]; next ticks.

### Hermes folds (2026-12-01 21:55 IST; round 1 applied 22:45, round 2 applied 22:20 on 12-01; catastrophic tier by migration 194's content)
Migration 194 is applied (no caller yet: `git grep schedule_day_rows origin/main -- supabase/functions` is empty; the
live functions are the pre-4a code until the redeploy). Four Sonnet seats (L1, L2, L14, L21, L22, L23, L29, L31, L35,
L40; reports in the session scratchpad, not committed) found the defects below. Root of H-1 and H-2: the cloud week row is
NOT a live mirror of the device's day row. A day edit (`markCompleted`, `markSkipped`, a template unschedule or delete)
runs `upsertScheduled` -> `syncWorkoutData` (the fan-out, `sync_workout.dart:62-69`), which pushes `scheduled_workouts` and
`workout_logs` at once but never the week rows: those go only from `_syncWorkoutPlan` (it calls `_pushScheduleWeeks` at `sync_workout.dart:1464`, defined at 1493; plan
pushes from swap `swap_service.dart:708`, hold `workout_schedule_write_service.dart:160`, deload
`deload_evaluator.dart:251`, coach tools `tool_dispatcher.dart:1298,1410,1644`; and the full sweep at app launch at most
once a day, `sync_service.dart:743,1145,1440`), so a week row can lag a day edit by up to one app-launch day. That is
deliberate (OI-189 / OI-530 5.3: a fresh device must not overwrite the cloud copy from the fan-out), so the fix is on
the SERVER: never louder than the app while the week row lags. No client change. Round 1 (14
findings) is folded; its four bisect findings are answered by REMOVING the bisect (see H-3). Round 2
(7 findings, run on the post-round-1 text) is folded as the FR2 notes below.

- **H-1 (P1, seat C1) the 8 pm push is near-inert.** `streakIsCurrent` needs the cloud row of `last_workout_date` to
  read `completed`; a day completed since the last plan push reads `planned`. Fix: the last workout day counts as
  completed when its week-row day reads `completed`, OR when that day is absent or `planned` there (a stale copy) AND
  the user's own `scheduled_workouts` row for (that user, that user's own `last_workout_date`) reads `completed` (R2
  F2: the exact signal, pushed at once by the fan-out with the local row's own status, `sync_workout.dart:2301`; it
  replaces the earlier `workout_logs` proxy, whose `wlog_` row survives a reset to planned / skipped,
  `workout_write_service.dart:628`, and the extra read goes). A `skipped` (or any other) week-row status is NOT
  overridden (round 1 F2: louder). Pure: `streakIsCurrent(last, today, rows, { lastDayCompletedInCloud })`. It shares
  the H-2(b) read: per 100-user chunk, `scheduled_workouts.select("user_id, scheduled_date, status").in("user_id",
  chunk).in("scheduled_date", [today, ...the chunk's distinct last dates])` through `fetchAllByIds`, matched by the
  PAIR `${user_id}|${scheduled_date}` against that user's own `last_workout_date` (round 1 F1: never "any row on any
  listed date"); a failed read -> those users not fresh. The Dart parity test keeps the flag false (there the cloud
  row IS the device row). TS cases: week `planned` + own scheduled `completed` -> as completed; absent + own
  `completed` -> as completed; week `skipped` + scheduled `completed` -> not fresh; week `planned` + scheduled
  `planned` -> not fresh; user A's `completed` row on user B's date -> A not fresh. The days between are unchanged (a
  stale `planned` there reads missed: quieter).
- **H-2 (P2 louder, seats B1 + C2) a deleted template's day, and a day skipped since the last plan push, still read
  `planned` in the cloud.** The removed `deleted_template_filter.ts` (OI-252) covered the first; the old source
  (`scheduled_workouts`, pushed at once) covered the second. Fix, applied to TODAY's row in both jobs (the gap days are
  only ever quieter): (a) the new migration returns the row's `template_id` (it rides verbatim in the week row: the push copies
  each day map whole, `collectSchedules`, `sched_week_rows.dart:93-104`); a day whose `template_id` is `tmpl_<uuid>` (`cloudIdFromKey`, `template_identity.dart:28`)
  naming a deleted template is not planned (the app's `isGhostScheduleEntry`, `plan_integrity_reconciler.dart:69-77`).
  The deleted set is read exactly as the app reads it (`sync_workout.dart:1962-1967`): per user chunk,
  `workout_templates.select("id, user_id").in("user_id", chunk).not("deleted_at", "is", null)` through
  `fetchAllByIds` (round 1 F13; the unbounded-read gate); a failed read -> those users not pushed. (b) a VETO from
  `scheduled_workouts` (the same read as H-1, today's pair): when the user's row for today has a `status` that is not `planned` (null counts as planned; the app
  sends the local row's own raw status, `entry['status'] ?? 'planned'`, `sync_workout.dart:2301`, at once), today is
  not planned. A veto can only remove a push; a missing row never adds one. A failed veto read -> those users not
  pushed. Stated quieter case (round 1 F12): a completed-early row (the strip demotes it to planned; the cloud keeps
  `completed`, migration 149) loses its 8 pm / 9 pm push; a test pins it.
- **H-3 (P2, seat A1) one user can stall the read for everyone.** `jsonb_each` expands every key of every listed row,
  and one error fails the whole read. Fix: a NEW migration (number minted with `sh scripts/mint_migration.sh
  schedule_day_rows_v2` before the draft is written; round 1 F10) re-creates `schedule_day_rows` (DROP + CREATE: the
  return type gains `template_id`; nothing calls 194's) WITHOUT `jsonb_each`: `generate_series` over the requested
  days, each day read by direct key lookup `w.days -> ('schedule_' || to_char(d, 'YYYY-MM-DD'))` from the listed week
  rows with `week_start <= d < week_start + 7` (the same key set as 194: a valid key is exactly that text, `to_char`
  zero-pads the year; `jsonb_typeof(value) = 'object'` kept; `ORDER BY user_id, day, week_start` kept), and a week row
  with `pg_column_size(days) > 262144` is skipped (live max 14 940 bytes over 156 rows, 7 keys, measured 2026-12-01; a
  skipped row = that week absent = quieter for that user only; the bound caps the STORED size, not the detoast cost of
  a very compressible value, stated, round 1 F9). The migration restates the whole ACL after the CREATE (definer,
  `search_path = ''`, `STABLE`, REVOKE from PUBLIC / anon / authenticated, GRANT to service_role, the self-check
  block), then a live `has_function_privilege` check. With no `jsonb_each`, no cast of user text and no per-key
  arithmetic, no user's data can raise the statement, and a user's cost is bounded by TWO size bounds: a
  `user_workout_plan` row whose `weeks` is over 65536 bytes stored is skipped (that user lists nothing = quieter; live
  max 26 entries, about 300 bytes; FR2-F1: `weeks` is user-written with no CHECK, migration 192, and `@>` scans it once
  per candidate week row), and each listed week row is <= 256 KB stored (<= 76 listed rows in a 70-day span x 7
  lookups). Rehearsal case + mutant for the `weeks` bound. So the loader stays ALL-OR-NOTHING (any error = the whole read failed,
  nobody pushed): the bisect is REMOVED from the plan (round 1 F3 / F4 had no other cause).
- **H-4 (P2, seats A2 + C3) a mistyped dry run is a real run.** Fix: AFTER `logCronStart` (round 1 F6), a non-empty
  body that is not a JSON object, an object whose `dry_run` is present and not a boolean, or an object with any other
  key (a mistyped `dryrun` must not run for real; added at the code step), answers 400
  `{error: "bad_request", request_id}`, sends nothing and ends the cron row `failed` with summary `bad_request_body
  keys=<top-level key names>`; an empty body or `{}` is a real run (the repo's cron bodies, migrations 031 / 061).
  Before the deploy, a read-only `select jobname, command from cron.job where jobname in (...)` confirms the live
  bodies (065 re-registered some jobs). The `failed` row pages through 139 on a mistyped manual body: intended (FR2-F4;
  only a person sends a non-`{}` body, and they are told by the 400 and the page alike).
- **H-5 (P2, seat D1) a failed read is invisible to monitoring.** Fix: the whole schedule read is retried ONCE after
  about 2 s inside the handler before it counts as failed (FR2-F3: the cron fires once a day; a test: the first call
  errors, the second succeeds, it sends). Then: a WHOLE-read failure (the list read, the
  schedule read, or one of the new H-1 / H-2 reads failing for every candidate) ends the cron row `failed` (http 200,
  the response unchanged; `alert_cron_failures`, migration 139, pages); a per-chunk failure of an H-1 / H-2 read (some
  users only) ends `success` with `..._read_failed users=<n>` in the summary and the response (no daily page for one
  bad chunk, round 1 F4). `workout-window-closing`: listed users >= 10 and zero rows read is a `failed` row (round 1
  F5: every listed user has a week row by construction, so zero rows is an outage); below 10 it stays the
  `schedule_rows_empty` summary. `streak-guardian` keeps `schedule_rows_empty` as a summary (its candidates are not
  manifest-filtered: a user on a build without week rows legitimately has none; stated). A dry run stays a `success`
  row (manual, rare; stated).
- **H-6 (P3, seats D2 / D3, round 1 F7 / F8) scale.** At most 4 schedule RPCs in flight; the guardian sorts readable
  users by `last_workout_date` and cuts 100-user chunks from the sorted list, each read from its own minimum (at most
  ceil(n/100) chunks); the loader advances `offset += data.length` and stops on an EMPTY page only (a PostgREST clamp
  below 1000 can no longer skip or end a read), under a hard call cap of ceil(users x spanDays x 7 / 1000) + 1 (a day
  lies in at most 7 week rows, week_start d-6..d), past which the read throws = failed (FR2-F5: a response that ignores
  the offset can no longer loop; Deno test with such a fake), and logs the RPC error's `code` only (seat D4).
- **H-7 (P3, records)** the contract test and rehearsal script stop calling 194 a draft (the test reads both applied
  files); 194's stale "DRAFT" header is recorded in the diagnose, never edited; the new migration's pins add
  `jsonb_typeof`, the span bounds, `user_id = ANY`, `STABLE`, the size bound and the self-check (seat B4); four ACL
  mutants in its rehearsal (seat A3); the diagnose's tiers 6/7 read pending until the deploy (seat C5); the paging note
  (snapshot consistency across calls: a skip is quieter, a repeat harmless; seat B5).
- **Residuals, stated (D-1 louder unless noted):** a template ASSIGNED or UNSCHEDULED on a day after a plan push that
  carried the earlier content, with no later plan push: the cloud week row keeps the earlier day (unschedule with no
  displaced backup deletes only locally; the old source had no cloud delete either), so the 9 pm push can name or
  nudge a day the app no longer shows, until the next launch-day sweep (round 1 F14); the days between
  `last_workout_date` and today use only the week rows (quieter); a content-only edit (swap exercise, shorten,
  superset) leaves status `planned`, so the 9 pm push can carry a stale `workout_name` until the next plan push
  (cosmetic, FR2-Q8); a rest day backdated to completed with no plan push makes the quoted streak lower than the app's
  (quieter). 4c's `schedule_day_bounds` (draft, 195) takes the same direct-lookup shape and both size bounds, AND
  reports how many week rows it skipped (FR2-F6: for counts a silent skip is not quieter, it is wrong in either
  direction).
- **Order:** mint the number; the draft + its rehearsal (194's C1-C15 re-run on the new body, plus cases: size skip,
  `template_id`, direct-lookup equivalence, the ACL mutants); plan review round 2; the code; B-pass + hermes delta on
  the fold; apply; the full local suite; the staged review; merge; deploy.

---

## 4c One "on target" rule, one completion rule; the morning push reads today

### Defects
- **C1** `weekly-report`: compliance = days within 90-110 % of the CURRENT `daily_calories` over every logged day
  (`index.ts:399-410`, `:314`); averages over every logged day (`:340-343`); "Daily calorie target" from
  `daily_calories` or a tdee fallback (`:382-390`, prompt `:550-558`) [R2-A].
- **C2** the Reports card "Nutrition Compliance" = `getNutritionDaysLoggedThisWeek() / 7` (`reports_screen.dart:937-976`).
- **C3** `morning-alert` reads yesterday's snapshot as today (`index.ts:236-244`, `message.ts:19,66,105-106`; OI-550),
  streak fallbacks `current_streak_days ?? streakWeeks * 7` and the cached "N week streak" line [R2-A].
- **C4** `protein-gap-alert` on track at 60 % (`index.ts:242-243`; stale header `:7`).
- **C5** `getNutritionHistory` (`:245-258`), `getProgressSummary` (`:152-157`) average over every logged day.
- **C6** `weekly-recalc` completion over every `scheduled_workouts` row since 28 days, no upper bound (`:267`, `:85-86`).
- **C7** `re-engagement` cutoff is a UTC date (`:186-188`; latent).

### Design
- **`_shared/on_target.ts`**: ports of `countedRow`, `buildNutritionDays` (`nutrition_history.dart:91-170`),
  `dayStatusOf`, `isComplete`, `hitOf`, constants (`:218-252`, `:439-447`), `TargetEntry.parse`, `targetFor`
  (`target_history_service.dart`), `calories <= 0` = no target. Cloud `nutrition_logs` has no saved meals and a cleared
  slot deletes the row (migration 181; verified R2). `TargetEntry.tryParse` (not `parse`). Fixture
  `on_target_fixture.json` of raw cloud rows in BOTH shapes the restore reads (`entries[].t` and legacy row
  `total_*`) + a target history, with boundary cases (exactly +-10 %, 90 % protein, the 25 % and 300 kcal floors)
  [R2-A, R3-4c P3]; Dart side through the slot-engine restore + the History provider's functions.
- **Targets:** only `user_profile.target_history` via `targetFor`; none -> no target (complete days `logged`, not
  judged). No fallback.
- **Compliance (decision 3):** a pure `weeklyNutritionBlock(reads, today)` covering the whole nutrition part of the
  report (the failed-read branches of `index.ts:198-200,224-226`, no target, compliance, averages, target line), so
  the handler-level facts are mutable without a seam [R3-4c P2]; compliance `{onTarget, judged}` / null; null when no
  judged day or a failed read (never 0) [R2-A]. weekly-report: the rolling 7 IST days ending today
  (`index.ts:183-185`), `compliance_percent` `number | null`; averages over complete days; the target line from
  `targetFor(today)` or "no target set" [R2-A]; prompt lines updated; `target_history` selected. The Reports AI card's
  three consumers (text, colour band, bar width) handle null ("Not judged yet"), and its other nutrition lines
  (`reports_screen.dart:1240,1245,1250`: `calorie_target`, `protein_target`, `days_logged`, returned at
  `index.ts:792-798`) render a null as "Not set" [R3-4c P2]. The local card: same rule over its rolling 7 dates ending
  today (equal window, verified R2). Both cards labelled "Nutrition on target", sub-line "N of M judged days" (M =
  complete days with a target; Wardroom soul). The card and gauge are extracted into small widgets taking plain values
  (no test pumps `ReportsScreen`), and those are widget-tested [R3-4c P2]. Cached AI reports keep the old number until
  their next refresh (stated). Pins: `test/sync/nutrition_slot_store_readers_test.dart:64`, `sot_registry.yaml:2805`
  (the card's reader of `getNutritionDaysLoggedThisWeek`), `weekly-report/index_test.ts:92-106` (the select regex
  wants `diet_strategy` last: `target_history` goes before it or the regex is repointed), `:125-131` (protein-target
  prompt line), `weekly_report_canonical_target_test.dart:18-24` (`storedCalories` / `storedProtein`),
  `snapshot_contract_consolidated_test.dart:336-338`, SoT entries `sot_registry.yaml:1880,10153,11610,14635`
  [R3-4c P2].
- **`_shared/schedule_completion.ts`** — the whole app completion rule, owned by 4c [R2-C, R2-B]: port of
  `completionRateOverWindow` (`workout_repository.dart:644-698`: IST window, skip `rest`, `moved` / `dropped`,
  `reason == 'pre_onboarding'`, blank days between the box-global FIRST row and the LAST row counted as missed, only
  days `<= istToday`, `lastRow` over ALL rows future included) over `schedule_day_rows` (a box-global first / last row
  needs a `min/max` companion: 4c's OWN migration (`mint_migration.sh schedule-day-bounds`) adds
  `schedule_day_bounds(p_user_ids uuid[])` over LISTED weeks only, `pre_onboarding` and future rows included, with
  4a's hardening (definer, empty search_path, service_role only, 100-user cap) [R3-4c P2]. The window is the app's:
  `windowWeeks * 7` days back through today = 29 dates for 4 weeks (`workout_repository.dart:655-692`); a today row
  counts in the denominator, a blank today does not; `disable_lapse_gap_policy` is a Hive-only switch, the port uses
  its default ON (stated) [R3-4c P2]. The function returns a value or `failed`; each CALLER owns the failure
  direction: the coach tool keeps its -1.0 sentinel (`unit_c_read_hardening_test.ts:104-123`); weekly-recalc LEAVES
  the users whose read failed out of the upsert (their stored level stays, the `:243-259` precedent) and records
  `schedule_read_failed`, with a handler test (a -1.0 there would score -25 and demote every level, `:84-89`,
  `:414-432`) [R3-4c P1]. Users with no listed week rows get today's no-schedule score (stated: the user set now comes
  from week rows, not `scheduled_workouts`). Fixture `completion_fixture.json` (raw rows, today, window) with Dart
  parity under `setUpHiveForTests`. weekly-recalc's 4-week completion part uses it (pins
  `weekly-recalc/index_test.ts:360,447`: the fakes serve `scheduled_workouts`, repointed to the rpc). 4b moves
  `rank_engine` and `future-prediction` onto it.
- **morning-alert:** seam refactor (counters into the handler, `serve` under `import.meta.main`, deps `{createClient,
  loadScheduleDays, sendPush, now}`); per user: today's row -> "<name> is scheduled today" only for strip `planned`,
  "Rest day today" for `rest`, nothing for `none`; a failed schedule read -> no workout line (the snapshot's
  `today_workout_name` is never a fallback) [R3-4c P2]; yesterday from `nutrition_logs` + `targetFor` -> "Yesterday
  you were on target" only for `onTarget` (replacing the third rule, "nailed your calorie target" within 100 kcal,
  `message.ts:64-67`); streak line and milestones from `user_progress.current_streak_days` (the value `streakIsCurrent`
  is proved for, never yesterday's snapshot value) only when `streakIsCurrent`, and BOTH fallbacks
  (`?? streakWeeks * 7`, the cached week line) removed [R2-A, R3-4c P2]; `dry_run` applies to both modes (generate,
  deliver) and skips the `user_daily_snapshots` alert upsert (`index.ts:293-318`) too; pins: the streak-milestone cases
  of `morning-alert/index_test.ts`; `message.ts` anchors re-measured at build; `today_steps`, weight keys and `applyTone` unchanged
  (yesterday's own steps; latest weight); the `pro_light` branch still keys off snapshot presence (stated); the PR line
  untouched here (4e). The diagnose lists every key read with its source.
- **protein-gap-alert:** `IN_DAY_PROTEIN_BAR = 0.8` (decision 4 cited) inside a pure `proteinGapNeeded(consumed,
  target)` the loop calls (tested at 0.79 / 0.80); header `:7` fixed [R3-4c P2].
- **Nutrition tools:** complete-day averages; `days_with_logs` + totals, `complete_days` + averages; `per_day[].status`;
  descriptions via parity pairs.
- **re-engagement:** a pure `reengagementCutoffDate(nowMs)` = `istDateStr(new Date(nowMs - 3 days))` (latent: the
  06:30 UTC cron sees equal dates today; tested at 19:00 UTC) [R3-4c P2].

### Tests
Fixtures; `weeklyCompliance` (partial, today, protein miss, mid-week target change, no target, failed read -> null);
Reports card widget (null); morning-alert handler (Monday Push / Tuesday rest; on-target only; stale streak -> no line,
no fallback); protein 0.79 / 0.80; tools; weekly-recalc (rest / moved / dropped / future / unlisted stale rows
excluded); re-engagement at 19:00 UTC. Mutants.

### Deploy
`weekly-report` (verify_jwt true), `morning-alert`, `protein-gap-alert`, `re-engagement`, `weekly-recalc`, `ai-proxy`,
+ the deploy rule. APK: the Reports card. Dry-run invokes for the push jobs.

### Build deviations (2026-12-02, diagnose `4c7e1a`)
- **The restore's clamp** (`clampRestoredNutritionRow`: each total rounded and capped at 15000/2000/2000/2000/500) was
  missing from the port list; ported as `clampRestored` (the Dart parity test failed first).
- **195 redesigned on 196's shape** (4a hermes fold H-3): a direct key lookup per day of each listed week, the two size
  bounds, and two extra columns, `skipped_weeks` and `manifest_skipped`: a week or manifest skipped for size fails that
  user (`failedUsers`) instead of silently moving the first / last row. The rpc carries `.limit(100)` and a length check
  (`check_unbounded_cron_reads.dart`).
- **weekly-recalc's user set** = logs users union plan users (`user_workout_plan`, paged), not `.overlaps` (4a seat C P1:
  invalid on jsonb).
- **The strict body gained a `modes` option** (`_shared/cron_run_body.ts`): morning-alert's jobs send `{"mode": ...}`.
- **The coach tool converter** (`zodToGemini`) dropped a `ZodDefault`'s own description (found by the tool-text parity
  test); fixed, with one named golden exception (`default_description_golden.ts`) so the pre-fix goldens stay pinned.
- morning-alert's seam deps are `{createClient, loadScheduleRequests, loadDayVetoes, sendPushNotification, logCronEnd?,
  now?}` (4a's request loader and vetoes reused).
- **B-pass folds (seats A, B, C; diagnose `4c7e1a` section "B-pass folds"):** 195 finds each listed week by a key
  lookup (a `MATERIALIZED` list of the manifest's date strings joined on the primary key, no `@>`) and refuses a manifest
  of more than 260 entries (`manifest_skipped`); `loadBounds` fails a chunk on a row for a user not asked or one user
  twice; the on-target port keeps one copy per entry id (the restore's rule); weekly-report's two reads go through
  `weeklyNutritionReadsOf`; `getNutritionHistory` judges at most 3653 days; the Reports card says "Not available" on a
  failed read and names the earlier rule for a cached summary; protein-gap-alert reads today's target from
  `target_history` and today's protein through the restore's entry rule (the snapshot read is gone); morning-alert's
  veto read failing silences every user (never a louder push).

---

## 4d One plateau rule (server, two migrations) — three sub-pieces

**Split (CLAUDE.md 4.12.1, 2026-12-02):** rounds 3-6 kept finding P1s in the push half (round 6: the repeat guard rested
on a row written after the push). 4d is now three sub-pieces, each with its own worktree, PR, record and reviews, built in
the order 4d-i, 4d-ii, 4d-iii. Each new write has its reader in the same sub-piece (the cue columns excepted, read by 4e-iii
in this landing). Rounds 1-6 are summarised in the folds named `[R2..R6-4d]`; the text below is the one design.
Anchors measured at `d22dedfa` (main after 4c).

### Defects (all of 4d)
- **P1** `plateau-alert` pushes on `coach_memory.plateau_risk_score >= 0.7` (`plateau-alert/index.ts:96-103`), a
  score made from flat body weight AND calories over target (live `compute_coach_signals_for_user`, = migration 028
  `:180-229` without comments), never from lifts.
- **P2** `weekly-report` `isOnPlateau` = no `is_pr` this week AND flat weight (`weekly-report/index.ts:369`), tone line
  "No PRs this week, weight stable" (`:391-393`).
- **P3** the coach prompt's `plateau_risk` line at >= 0.5 (`_shared/coach_memory.ts:163-164`).
- **P4** the signal function's windows are UTC dates (`(now() - interval 'N days')::date`); `days_no_weigh` uses a UTC
  `date::timestamptz` cast.

### 4d-i The old plateau score goes (one migration, the coach prompt)
- **Migration** (number 197 by `mint_migration.sh coach_signals_no_plateau`): `CREATE OR REPLACE` of
  `compute_coach_signals_for_user(uuid)` from the LIVE definition (saved before apply as the rollback,
  `pg_get_functiondef`, md5 recorded; the live body is 028's logic with comments stripped). The return shape is kept
  (`plateau_risk_score real`, so `compute-coach-signals/index.ts:125-148` and the Dart model are untouched); the whole
  plateau block (weight 10-day spread, calorie target, 10-day calorie average, components) and its nine variables are
  deleted and the function returns `NULL::real` for the plateau column on BOTH paths (the early return for a missing
  `users` row today returns `0`). The windows become IST day arithmetic: `v_today date := (now() at time zone
  'Asia/Kolkata')::date`, `date >= v_today - 7` / `- 35` (integer day subtraction gives a date; `- interval` would give a
  timestamp); `days_no_weigh` = `v_today - max(date)` as whole days (was a fractional UTC difference); the 7-day
  message count `created_at >= now() - interval '7 days'` stays an instant window (not a day window). The `count(*)` from
  `ai_coach_interactions` becomes `count(id)` so `check_usage_counter_source.dart` passes with no allowlist entry (named in
  the gate loop). `SECURITY DEFINER`, `SET search_path TO 'public'` and the ACL (`postgres`, `service_role` EXECUTE only)
  are re-asserted (`REVOKE ... FROM PUBLIC, anon, authenticated`; `GRANT EXECUTE ... TO service_role`).
  Then `update public.coach_memory set plateau_risk_score = null where plateau_risk_score is not null` (users the
  nightly job no longer touches keep a stale score otherwise; `trg_coach_memory_touch` bumps `updated_at` on those rows
  only: the proactive day dedup of those users reads that stamp, so on apply day one proactive push type may wait a day:
  stated). The old `(user_id, score)` pairs are NOT exported to the repo (public): a count only goes in the record.
  [R7-4d-i] The trigger side effect is small: `compute-coach-signals` already upserts every active user nightly, so
  the extra `updated_at` bump reaches only users outside `active_users_for_signals`. Nine plateau-only variables go
  (`v_weight_min_10d`, `v_weight_max_10d`, `v_weight_logs_10d`, `v_avg_calories_10d`, `v_daily_calorie_target`,
  `v_weight_unchanged`, `v_calorie_surplus`, `v_plateau_components`, `v_plateau`). The converted day windows are the
  two workout windows, the `sleep_logs` window and `days_no_weigh`. The four migration header tags; the live body is
  committed as `test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql` (a function body, no data; the
  rehearsal installs it as the old function, and the rollback is re-applying it).
  Before apply: a live `pg_proc` / `pg_views` search for `plateau_risk_score` (readers outside the repo). After apply:
  `prosecdef`, `proconfig`, `proacl`, `has_function_privilege` for anon and authenticated (false), `md5(prosrc)` = the file's
  body, and a counts-only check that no `coach_memory` row has a non-null score.
  **Rehearsal (local docker)** [R7-4d-i P2]: the saved live body is installed as `compute_coach_signals_old` beside the
  new one; on a seeded matrix (no weigh-in, a weigh-in today IST, one 20 days ago, no `users` row, a paid and a free user,
  0 / 11 messages a day, streak 0 / 3, a sleep average under 6) the upgrade value is equal on every row, the dropout value
  is equal except where `days_no_weigh` differs (asserted within that term's own delta), the plateau value is NULL on
  both returns. Mutants killed: plateau block back, a UTC window, `count(*)`, the early return's 0, a dropped revoke, each
  dropout weight, each upgrade threshold, the `coalesce(..., 14)` default. `applied_migrations.json`; the column snapshot
  is unchanged (no column change).
- **Effect on the old push, stated:** with every score NULL the current `plateau-alert` selects no user and sends nothing
  until 4d-iii. Quieter, never louder (D-1); the push it sent was the defect P1.
- **Dropout score:** the workout and sleep windows move by up to 5.5 hours of a day (UTC to IST dates);
  `days_no_weigh` becomes whole days (it was a fractional difference), moving that term by at most 0.2/14 = 0.0143;
  `re-engagement` reads it (stated, no threshold change). [R8-4d-i P2]
- **The app's copy of the row** [R8-4d-i P2]: `daily-snapshot` returns the whole `coach_memory` row
  (`daily-snapshot/index.ts:820-828`), the app mirrors it into Hive (`sync_service.dart:1367-1368`) and the AI snapshot
  sends `mem.toJson()` (`ai_snapshot_builder.dart:985-988`; `coach_memory.dart:93` includes a non-null score). A stale
  score reaches the coach as snapshot data until the device's next mirror carries the NULL row (self-heals; stated).
- **Rollback:** re-apply the fixture body; the scores come back only at the next nightly tick (the reset has no data
  rollback; the old pairs are deliberately not exported).
- **Coach prompt:** the `plateau_risk` line removed from `coach_memory.ts`; a new Deno test
  `_shared/coach_memory_render_test.ts` over `renderCoachMemoryBlock`: a plateau score of 0.9 renders no plateau text AND a
  dropout score of 0.9 still renders the `dropout_risk` line (an over-deletion reddens it) [R7-4d-i P2];
  `docs/architecture/ai.md:84` rewritten (plateau-alert no longer reads a score; until 4d-iii it sends nothing); stale
  comments at `plateau-alert/index.ts:11-13,58` and `compute-coach-signals/index.ts:2` updated.
- **Tests:** SQL rehearsal script `test/sql/coach_signals_no_plateau_local.sh` (the matrix and mutants above), a Dart
  contract pin on the migration (plateau column NULL on both returns, no `interval ... )::date` day window, `count(id)`),
  the prompt-line test.
- **Deploy:** the migration, then every bundle that includes `coach_memory.ts` (13: ai-proxy, compute-coach-signals,
  daily-snapshot, expiry-reminder, i-see-you-callout, morning-alert, plateau-alert, pr-detection, protein-gap-alert,
  re-engagement, streak-guardian, weekly-recap-ready, workout-window-closing; re-derived with `deno info` at deploy).
  Only `ai-proxy` calls `renderCoachMemoryBlock`, but all 13 are deployed (one rule: a bundle that includes a changed
  file is deployed), each `verify_jwt` read from the live function.
  `compute-coach-signals` smoke: the next nightly tick's `cron_call_log` row and a counts-only check that no row has a
  non-null score. `CRON_REGISTRY.md:27` and `:30` (the plateau-alert row says "flags weight/lift plateaus").

### 4d-ii One plateau scan on the server; weekly-report uses it (one backfill migration)
- **Compound flag in the cloud** [R2-B P1, R3-4d P1]: the cloud `exercise_library.exercise_type` is TEXT holding only
  the first element of the asset's list (`191_reseed_exercise_library.sql`); 23 asset rows are compound but not first
  (Tricep Dip, Burpee, ...). A backfill migration (`<n>_exercise_library_types_cues_backfill.sql`; the name must not match
  `\d+_\w*seed_exercise_library\.sql$`, which two seed contract tests use to find the newest seed) adds
  `exercise_types text[]`, `breathing_cue text`, `warmup_protocol text` and fills them from the asset keyed by
  the deterministic v5 id. [R7-4d-ii P2] ONE file: `ALTER TABLE ... ADD COLUMN IF NOT EXISTS` (under `SET LOCAL
  lock_timeout`) then one idempotent `UPDATE` per asset row (measured ~184 KB), applied in ONE POST by
  `.claude/apply_migration_via_api.js` (it POSTs a whole file; migration 191, 518 KB, went this way; the ~10 KB limit is
  MCP `execute_sql`'s, not this tool's), one ledger hash. An empty warmup is NULL (139 non-empty of 872; `breathing_cue`
  on all 872; no apostrophes in the cue text, measured). The cue columns' reader is 4e-iii (same landing; `getFormCues`
  deploys only after this migration is live). Guard test: the LATEST backfill migration's embedded mapping equals the
  asset's `exercise_type` lists (and cues) for every asset row; `seed_exercise_library.js` does not write the new
  columns, so a future library change reddens the guard until a new backfill is minted (intended). A source pin that the
  scan selects `exercise_types`, never `exercise_type`. Rollback: redeploy the previous `weekly-report` payload FIRST,
  then drop the three columns. `live_schema_columns.json` regenerated in the same commit.
- **`_shared/set_rows.ts`**: the app's `rankedSetRows` cut (`exlog_restore_rules.dart:115-128`) and the cloud-to-app
  mapping (`duration_secs`); used by 4d and 4e.
- **`_shared/plateau_scan.ts`**: `flatCompoundLifts(recentWithinDays: 14)` as the coach insight calls it, with the scan
  constants of `plateau_scan.dart` (window 63 days = 64 dates, min 3 sessions, span 28, flat 5 %, `isFlat`; insufficient
  data returns early, before the flatness test), `sessionMaxE1rm` and its fallback (no positive set load -> top-level
  weight with CUMULATIVE reps), `pickPlateauLift` order (span desc, then plain code-unit name compare, never
  `localeCompare`; `pattern_detector.dart:167-172`), the readiness gate (`plateau_scan.dart:202-228`: >= 3 check-ins in
  the trailing 14 IST days, a strict majority not green; `readinessLevelFor` on raw `readiness_daily` axes coerced as
  `ReadinessCheckin.fromMap`, null axis = 1; switch default ON), the compound test = an exact case-insensitive ELEMENT match
  of "compound" in `exercise_types` of the ACTIVE library row found by the app's `getByExactName` rule
  (`exercise_repository.dart:51-62`: `trim().toLowerCase()` exact name, then `name_aliases`; two active rows with one
  name -> the lowest `id`, an approximation of the app's box order, stated: the asset has no duplicate names). A lift
  known only from a community row is never compound on the server (4f row). The library is read ONCE per run, not per
  user.
  **Return contract** [R7-4d-ii P2, R7-4d-iii P2]: `{ status: "ok" | "unavailable", fatigue: boolean, lifts: [...],
  flat: [...] }`. `lifts` has one entry per exact `exercise_name` with >= 1 e1RM session in the window: `{ name,
  sessions, spanDays, evaluated (sessions >= 3 AND spanDays >= 28), flatRaw (evaluated AND isFlat, BEFORE the recency
  cut and the readiness gate), lastDate, compound, bestE1rm }`. `flat` = the app's insight list [R8-4d-iii P2]: the
  entries of `flatCompoundLifts(recentWithinDays: 14)` (`plateau_scan.dart:150-165`: compound, flatRaw, the recency
  cut), each `{ name, sessions, spanDays, bestE1rm (the highest per-session best Epley e1RM in the window), lastDate }`
  as `FlatLift` (`plateau_scan.dart:232-250`), EMPTY when the readiness gate finds fatigue (the gate sits in the
  insight, `pattern_detector.dart:155-158`, not in the scan), in `pickPlateauLift` order. weekly-report and 4d-iii's
  message read `flat` (`name`, `sessions`, `spanDays`, `bestE1rm`: `plateauInsightFor`, `pattern_detector.dart:178-190`);
  4d-iii's cleanup reads `lifts` (`name`, `evaluated`, `flatRaw`; a lift absent from `lifts` had no e1RM session in
  the window).
  Rows and keys [R3/R4/R5-4d]: one row per (day, exercise) chosen by the APP's restore rules (`selectLiveSummaries`,
  `exlog_restore_rules.dart:77-93`): inside a `workout_log_id|exercise_id` group the winner by `_beats` (`:95-103`:
  highest `set_number`, then `completed_at`, `created_at`, `id`); across groups sharing one Hive key (the lower-cased,
  trimmed name of a day) the group whose FIRST-SEEN live row comes first in read order wins (`:85-88`). [R7-4d-ii P2]
  The read order is the sync-domain restore's (`sync_service.dart:3303`: `completed_at desc, created_at desc, id desc`,
  a null `created_at` last as Dart's desc order puts it); the sign-in single-call bundle reads oldest first
  (`restore-user-snapshot/paged_reads.ts:125-135`), so on a cross-group collision the app's winner can depend on the
  restore path: the server follows the sync-domain order and the cross-group fixture case pins only that path (stated).
  Timestamps compare at microsecond precision (Dart's `_instant`), never `Date.parse` (milliseconds): a hand parse of
  the stored text. NOT `liveSummaryRows`' rule. Set rows joined on the winner's exact `exercise_id` (a null
  `exercise_id` never joins, as the app), cut by `set_rows.ts`; lifts grouped across days by the winner's exact stored
  `exercise_name` (case-sensitive, `e1rm_history.dart:33`); a row with no positive load is no e1RM session
  (`e1rm_history.dart:19-23,35-36`).
  **Days, as the app** [R7-4d-ii P2]: a missing-date bucket row (the only unresolved id `fetchWleWindow` reads:
  `wle_window_read.ts:27-36` selects the window ids plus the bucket id; a far id is never read, stated) is dated by the
  IST date of its `completed_at`, as the app's restore does (`sync_workout.dart:1067-1076`), through `exercise_day.ts`
  `resolveDay` (`:115-123`), never left out. The app's scan has no upper date bound
  (`plateau_scan.dart:139-156`) and a coach reschedule moves logs forward, so the server's date list runs from today-63
  through today + `DAY_MAP_FUTURE_DAYS` (400), the day map's own reach (dropping a forward-dated higher session could make
  the server call a lift flat that the app does not: louder). Span arithmetic uses IST calendar dates (the app parses at
  local midnight under `TZ=Asia/Kolkata`, which has no DST). Reads: `fetchWleWindow` over that date list (selects carry
  `exercise_name` and `created_at`), set rows paged, the library through `fetchAllPages` (active rows are near the 1000
  cap); a truncated or failed summary, set-row, library or readiness read -> `status: "unavailable"` (the app falls back
  to summary-only on a per-set failure: the server is quieter, stated). [R8-4d-ii P2] The scan does its OWN read; the
  report's existing 7-day week read (`weekly-report/index.ts:246-253`) is unchanged.
- **Fixture `_shared/testdata/plateau_scan_fixture.json`**: cloud-shaped summary + set rows (stale set rows, a tombstone,
  a same-day name-case pair, a cross-day case pair, a pair with opposite `set_number` and `completed_at` order, a
  `completed_at` tie, two same-key groups whose winner is not the newest row), library rows as the cloud holds them after
  the backfill, readiness rows, `today`; boundaries: 64 dates, 15 days for the recency, span 28 vs 27, sessions 3 vs 2,
  5.0 % vs 5.01 %, a tie on span; readiness today-14 (counts) vs today-15 (does not), 2 vs 3 check-ins, exactly half vs a
  strict majority, null / string / float axes; library: an alias-only compound, an exact name beating an alias, an
  inactive row, null `exercise_types`, a compound that is not the first type; e1RM fallback: no set rows (top-level
  weight, cumulative reps), all-zero-weight sets; stub rows carry `created_at`, `date`, `id` (the paged stub answers 400
  without them) and `user_id` = `kTestUserId`; a bucket row dated by `completed_at`; a forward-dated session that keeps a
  lift from flat; a lift flat but gated (stale: last session 15+ days ago; and one under fatigue). Dart side: `SyncHarness`
  (its `setUp` already calls `setUpHiveForTests`) + the exercise box seeded explicitly, then
  `restoreExerciseLogsForSyncDomain` and `restoreReadinessForSyncDomain` from its stub serving the fixture,
  then the app's scan as `coach_plateau_insight_behavioral_test.dart` calls it; a test asserts the fixture's library
  rows that mirror asset entries equal those entries' name and types (the synthetic rows: inactive, null types,
  alias-only, are exempt and named in the test); a canary derives the EVALUATED set from `buildE1rmByDate` + the session /
  span thresholds and asserts the server's evaluated / flat sets equal it.
- **weekly-report** [R2-B, R3-4d P2, R8-4d-ii P2]: calls the same scan (its own read, above; the week read is
  unchanged) and reads its `flat` list; a pure `plateauToneLine(scan)` replaces the `isOnPlateau` / "No PRs this week,
  weight stable" branch (`noPrsThisWeek` and `weightStalled`, `index.ts:362-369`, are then unused and removed; `prs`
  stays): a flat compound lift -> the STRATEGIC tone naming the lift with
  the app's notice text; an `unavailable` scan -> the default tone, never STRATEGIC. Other tone branches unchanged. The
  lift name enters a prose literal, so it goes in as data (a `${}` value), never into a literal that
  `server_text_snapshot_paths_test.dart` scans for snake_case words.
- **Tests:** fixture parity (Deno + Dart, the `lifts` entries too), set-row cut, `plateauToneLine` (flat, none,
  unavailable; no existing test pins the tone text, so these are new); mutants. SoT: a new concept
  `server_plateau_scan` (writer: the app's exercise logs via the restore; readers: weekly-report now, plateau-alert in
  4d-iii) with `behavioral_test_path` = the Dart fixture-parity test. **Deploy:** the backfill (one POST), then a
  counts-only live check [R8-4d-ii P2]: active rows whose id is an asset v5 id = 872, rows with a non-null
  `exercise_types` = 872, and the 23 compound-but-not-first names carry "compound" in `exercise_types` (an `UPDATE ...
  WHERE id = <v5>` that matched no row would show here); then `weekly-report`. Docs: `docs/architecture/ai.md:112,198`, `docs/architecture/functions-detail.md:127-134`
  (weekly-report has no `CRON_REGISTRY.md` row: it is client-invoked).

### 4d-iii The plateau push: once per lift per plateau (decision 5)
- **Why not the proactive slot** [R5-4d, verified round 6]: `shouldSendProactive` / `markProactiveSent`
  (`_shared/proactive_dedup.ts:51-72`) keep ONE `last_proactive_type` slot judged against `coach_memory.updated_at`,
  which the nightly compute bumps for every active user (`trg_coach_memory_touch`); after one plateau push every later
  day is blocked until another type overwrites the slot, and "only the picked lift" never reaches a second flat lift.
  plateau-alert stops reading and writing the slot. Effects, stated: the coach prompt's "Last proactive nudge" line never
  shows `plateau_alert`; the old slot overwrite that let a same-day `pr_celebration` repeat is gone for this job. The
  `ProactiveType` union keeps `"plateau_alert"` (the prefs key, `notification_prefs_parity_test.dart:40-60`).
- **Table** (`mint_migration.sh plateau-notices`): `plateau_notices(user_id uuid not null references public.users(id) on
  delete cascade, lift_key text not null, pushed_at timestamptz not null default now(), primary key (user_id, lift_key))`;
  `lift_key` = the exact stored `exercise_name` the scan groups by; RLS on, no policies, `revoke all ... from anon,
  authenticated` (and `REVOKE ALL ... FROM PUBLIC`; service role only; a live `has_table_privilege` check for anon and
  authenticated after apply); `delete-account` relies on the cascade (`delete-account/index.ts:411-419`).
  `live_schema_columns.json`, `applied_migrations.json`.
- **Run, per invocation:** cron seam auth + `dry_run`; PRO users read through `fetchAllByIds`/`fetchAllPages` (throwing
  on failure -> run `failed`; not `fetchProUserIds`, which returns an empty set on error); the PRO count goes in the
  response and `cron_call_log.error_summary`. Users are processed with concurrency 4 and a 45 s budget; the start offset
  rotates by the IST day ordinal (whole days since 1970-01-01 of `istDateStr()`, a new pure helper in the
  handler, `mod n`), so a budget cut reaches a different tail each day; users not
  reached are counted `users_not_reached` (response + `error_summary`), nothing pushed or cleaned for them.
- **Per user, in this order:**
  1. Read the user's notice rows (paged by the PK `[user_id, lift_key]` with `fetchAllByIds`; one read per chunk of
     users before the per-user loop). A failed or truncated notices read -> skip the user (or the chunk), counted
     `notices_read_failed`; nothing pushed, nothing cleaned.
  2. Day stamp = the IST date of `max(pushed_at)` over the rows just read (BEFORE any cleanup or claim).
  3. Scan (4d-ii, the library read once per run). `status: "unavailable"` -> skip, counted `scan_unavailable`; no
     cleanup.
  4. Cleanup (runs for every PRO user, before the prefs gate, so an opted-out user's rows still clear), reading the
     scan's `lifts` [R7-4d-iii P2]: delete a row when its lift's entry is `evaluated` AND NOT `flatRaw` (flatness before
     the recency cut and the readiness gate, so a lift that is flat but stale or under fatigue is never "not flat"), or
     its lift has NO entry in `lifts` (no e1RM session in the window: a lift dropped for 63 days re-arms); never delete a
     row whose `pushed_at` is today (IST). An entry that is not `evaluated` never deletes. A failed delete is counted
     `cleanup_failed` (the lift stays silent: quiet direction). Re-arming on e1RM noise (a lift that wobbles above 5 %
     and back) matches the app's own insight (stated).
  5. Prefs [R7-4d-iii P2]: `fetchNotificationPrefsDetailed` (as `workout-window-closing`), ONE read per chunk of users
     (the same chunk as the notices read, before the per-user loop); a `degraded` read -> no push for that chunk's users, counted `prefs_degraded` (cleanup still ran); then `isNotificationEnabled(...,
     "plateau_alert")` (the literal stays in `index.ts` for the pins); then the day rule: day stamp == today -> no push.
  6. Pick: the scan's `flat` list (compound, recency cut and readiness gate applied, `pickPlateauLift` order); the FIRST
     lift with no notice row. None -> no push.
  7. Claim before send: `upsert({user_id, lift_key}, { onConflict: "user_id,lift_key", ignoreDuplicates: true })
     .select()`; push only when the claim returned a row (the PK arbitrates two overlapping runs). A lost claim (no row
     returned) ENDS the user's turn: no fall-through to the next lift. A failed claim write -> no push, counted
     `claim_failed`. A failed push -> delete the claim; a failed release -> that lift stays silent, counted
     `claim_release_failed`.
  Silent paths, stated: a 2xx push to a user with no device spends the lift; a lost claim response or a process kill
  between claim and push leaves the lift silent until its row clears; a lapsed PRO user gets no cleanup (rows wait for the
  next PRO run). With the day rotation each user is reached on about r of every n days when the budget cuts (r users
  reached per run of n).
  The app's coach insight names `pickPlateauLift`'s lift; on a day the push names a second lift the two differ (stated).
  First deploy: a PRO user with N flat lifts gets N pushes on N consecutive days (one per day; stated).
- **Handler shape** [R7-4d-iii P2]: `export const handler = (req, deps = realDeps())` with `if (import.meta.main)
  serve((req) => handler(req))` (as `streak-guardian/index.ts`); the logic stays in `index.ts` (the auth, telemetry and
  prefs pins read that file); the body through `readCronRunBody` (the live job sends `'{}'`,
  `031_proactive_triggers_cron.sql:73`).
- **dry_run** writes nothing (no cleanup, no claim, no push, no slot) and returns the counters; the handler test asserts
  zero writes on every table except the run's own `cron_call_log` row, and zero pushes (a spy client).
- **Message:** title "Plateau check"; body = the app's notice text exactly (`pattern_detector.dart:187-188`: "<lift>: no
  real progress over your last N weeks (est. 1RM ~X kg). Time to adjust!", `weeks = spanDays ~/ 7`, `(e1rm*2).round()/2`),
  no greeting prefix. `plateau-alert/index_test.ts` pins of the old text and the first-name body rewritten;
  `message.ts` follows.
- **Docs:** `plateau-alert/index.ts` header, `docs/architecture/ai.md:71,80-84`, `docs/architecture/functionality-flow.md`
  COACH-19 (it says plateau dedups through `proactive_dedup`), `CRON_REGISTRY.md:30`.
- **Pins that stay green:** `notification_prefs_server_guard_test.dart` (needs `isNotificationEnabled(` and
  `"plateau_alert"` in `index.ts`), `cron_auth_adoption_test.dart`, `cron_telemetry_adoption_test.dart`,
  `runbook_deploy_verify_jwt_test.dart` (`plateau-alert: false`); `check_unbounded_cron_reads.dart` (paged helpers).
- **Tests (each with a mutant):** two flat lifts -> day 1 the first in `pickPlateauLift` order, day 2 the second, day 3
  none; a second flat lift the same day -> none; order tie on span -> code-unit name; pushed and still flat 30 days later
  -> no repeat; evaluated-not-flat deletes only that lift's row, stalls again -> push; no e1RM session in the window ->
  row deleted; recency / fatigue / insufficient / unavailable scan -> rows kept; a row stamped today is never deleted;
  failed notices read -> nothing; claim write failure -> zero pushes; push failure -> claim released; two concurrent
  handler calls -> one push; the mutant "push first, claim after" reddens one of them; opted-out user's row still cleared;
  free user -> none; dry_run -> zero writes and zero pushes; budget cut on two consecutive days reaches different tails;
  a flat-but-gated lift (stale, fatigue) keeps its row; a degraded prefs read -> no push; a lost claim -> no second lift;
  a source pin that `plateau_risk_score` and `proactive_dedup` are not read by plateau-alert.
  **Claim tests run the real client** [R7-4d-iii P2]: `createClient` (the version the functions import) over a
  `FakeServer` with an intercept that models the primary key (a second insert of a key returns `[]` only under
  `Prefer: resolution=ignore-duplicates`); the test asserts the recorded `Prefer` (`resolution=ignore-duplicates`,
  `return=representation`) and `on_conflict=user_id,lift_key`, so `ignoreDuplicates: false` (which returns the row on a
  conflict) reddens it; the concurrency test holds both runs at a barrier after their reads, before either claims.
  [R8-4d-iii P2] `_shared/postgrest_fake_fetch.ts` cannot carry this today (no headers on `RecordedRequest`, DELETE
  answers 405, GET knows only `eq/neq/gt/is`, `offset` is ignored, POST ignores `on_conflict` / `Prefer` and answers 201
  with no body), so the plateau-alert tests use their OWN purpose-built fake fetch in `plateau-alert/` (headers
  recorded; GET with `in`, `gte`, `order`, `offset`/`limit` honoured; POST with `on_conflict` + `Prefer` modelling the
  PK and returning the representation; DELETE with filters); the shared fake and its other users are untouched. Seams:
  `deps` = `{ createAdmin, fetchPrefs, sendPush, now, logCronStart, logCronEnd }`.
  Accepted and stated: two overlapping runs whose scans differ (a log written between them) can push two DIFFERENT lifts
  the same day (each claim is per lift; the day rule reads rows before either claims).
- **Deploy:** the table migration, then a live check of the claim in `BEGIN ... ROLLBACK` (insert, a second insert `on
  conflict do nothing returning` returns no row, delete), then `plateau-alert`; a dry-run invoke, then the next tick's
  `cron_call_log`. Anchors: `delete-account/index.ts:411-419` (the cascade comment and `deleteUser`); `docs/sot_registry.yaml` (the plateau-alert
  citation moves; ranges recomputed).
- **Round 9 folds** [seat P, 2026-12-02: no P0/P1, 8 P2, 3 P3; claims spot-checked; these SUPERSEDE the bullets above
  where they differ]:
  - [R9-P1] **Prefs pin is RESTORED, not "stays green":** `notification_prefs_server_guard_test.dart:44-45` has
    `'plateau_alert'` commented out of `_guardOwner` and plateau-alert out of `_sharedHelperAdopters` (`:51`); put both
    back and update both comments. Mutant: delete the `isNotificationEnabled(... "plateau_alert")` call -> the pin reddens.
  - [R9-P2] **Body = `plateauNoticeText(flatLift)`** (`_shared/plateau_scan.ts:417`, already parity-tested with the app's
    rounding), the RAW stored name (no prompt sanitising; the claim key is the raw name too). There is no `message.ts`;
    `index_test.ts` (today: "no client, no push, two imports") is rewritten wholesale. Pin: body equals
    `plateauNoticeText(...)`, title "Plateau check".
  - [R9-P3] **`screen: "/ai_coach"`** (the old job's tap target, `7bdb6e5b~5`); the handler test asserts the `sendPush`
    args `{userId, title, message, screen}`.
  - [R9-P4] **One PRO predicate:** split `_shared/subscription.ts` `fetchProUserIds` into an exported throwing core
    `fetchProUserIdsOrThrow` and the existing swallowing wrapper (unchanged for its other callers); plateau-alert calls the
    core. Source pin: `plateau-alert/index.ts` has no `.from("subscriptions")`. The core's test: a page error throws, the
    wrapper still returns an empty set. (`subscription.ts` is a shared module: every bundle importing it is redeployed
    or listed at build by grep.)
  - [R9-P5] **Run status:** `failed` when the PRO read fails, the library read returns null (logged once, every user
    counted `scan_unavailable`), every reached user is `scan_unavailable`, any chunk is `prefs_degraded` or
    `notices_read_failed`, or PRO users > 0 and zero users were reached (not dry-run decisions; dry-run reports the
    same status). Each user's turn runs in its own try/catch counted `user_failed`, never aborting the run. Tests:
    library null -> row `failed`; a throw inside one user -> the other users are still processed.
  - [R9-P6] **Re-arm after a break (option a):** cleanup also deletes a row whose lift's entry is NOT `evaluated`
    (sessions fell below 3 or span below 28 days), except a row stamped today. Such a lift is not in `flat`, so it cannot
    push in that state (quiet direction kept). Replaces "An entry that is not `evaluated` never deletes". The recency /
    fatigue gates still never delete (they read the evaluated `flatRaw`). Test: pushed, the window then keeps 2 sessions
    (row deleted), flat again -> pushes; mutant "not evaluated keeps the row" reddens it.
  - [R9-P7] **Deletes one row at a time:** cleanup and claim release use `.delete().eq("user_id", u).eq("lift_key",
    name)`, never `in.(...)`. Test: a lift named with `, ( ) "` deletes only that row; the fake records the encoded filter.
  - [R9-P8] **Registry and naming:** new SoT concept `plateau_notices` (writer: plateau-alert claim + cleanup + release;
    reader: plateau-alert day stamp + pick), `behavioral_test_path` = the claim / concurrency handler test;
    `docs/naming_conventions.md` gains `plateau_notices`, `lift_key`, `pushed_at`; `docs/architecture/database.md`'s
    table list if it has one.
  - [R9-P9] **Cites:** `031_proactive_triggers_cron.sql:71` (not 73); `proactive_dedup.ts:53-75, 82-95` (not 51-72);
    `notification_prefs_parity_test.dart:35-52` (not 40-60). `logCronStart(` and `await isAuthorizedCronCall(req)` stay
    DIRECT calls (the adoption pins read the literals, as `streak-guardian`); the seams are `createAdmin`, `fetchPrefs`,
    `sendPush`, `now`, `logCronEnd` (bound `deps.logCronEnd ?? logCronEndReal`).
  - [R9-P10] **Rotation:** kept (offset by IST day ordinal); the "about r of every n days" figure goes into
    `CRON_REGISTRY.md:30`.
  - [R9-P11] **Order:** mint the migration, apply it live (its own go, under the standing authorisation), regenerate
    `live_schema_columns.json` (the schema gate blocks a `.from("plateau_notices")` reader until the snapshot has it),
    then commit with the code, PR, CI, B-pass, merge, deploy `plateau-alert` (+ the `subscription.ts` importers).
    SUPERSEDED by R10-2.
- **Round 10 folds** [seat Q, 2026-12-02: no P0/P1 (second converging round), 5 P2, 4 P3; SUPERSEDE everything above
  where they differ]:
  - [R10-1] The slug is `plateau_notices` (`mint_migration.sh:113` rejects a hyphen); file `<n>_plateau_notices.sql`.
  - [R10-2] **Migration route** (`supabase/migrations/CLAUDE.md:74`): the SQL is the draft `test/sql/plateau_notices_draft.sql`
    (four-tag header) -> rehearsed in local docker (applied twice; an in-file `has_table_privilege` self-check for anon
    and authenticated; the claim race: insert, then `on conflict do nothing returning` returns no row; mutants: PK
    dropped, revoke missing) -> reviewed in the B-pass with the code -> `mint_migration.sh plateau_notices`, copy, `cmp`
    identical, rehearse once more -> live apply (its own go, standing authorisation) -> regenerate
    `live_schema_columns.json`, ledger -> commit the migration with the code. The live check in `BEGIN ... ROLLBACK`
    inserts for `(select id from public.users limit 1)` (the FK) and asserts `service_role` keeps SELECT / INSERT / DELETE.
  - [R10-3] **Claim ordering pinned:** tests assert ZERO recorded POSTs to `plateau_notices` (not only zero pushes) for an
    opted-out user, a degraded prefs chunk, and a day stamp == today; mutants "claim before prefs" and "claim before the
    day rule" redden them.
  - [R10-4] **Push failure releases in both shapes:** `sendPush` returning false OR throwing releases the claim (a local
    try/catch around the send, inside the per-user turn); counted `push_failed`. Test: a throwing `sendPush` -> the row
    is deleted.
  - [R10-5] **Re-arm only after a real break (replaces R9-P6's rule):** a NOT-`evaluated` lift's row is deleted only when
    its `lastDate` is older than the recency cut (14 days, the scan's `plateauRecentDays`); otherwise kept. So a sparse
    trainer whose window dips below 3 sessions (sessions at -60, -35, -5) keeps the row and is not re-pushed for the same
    plateau; a lift untrained for over 14 days that falls out of evaluation re-arms; no entry at all still deletes.
    Tests: the sparse-trainer sequence -> no second push; a 3-week break then flat again -> pushes; mutants "delete on any
    not-evaluated" and "never delete not-evaluated" each redden one.
  - [R10-6] Rotation: the PRO ids are sorted (code-unit) before rotating; n = 0 -> no rotation, nothing to do.
    `CRON_REGISTRY.md:30`: "when the budget cuts, a user is reached on r consecutive days, then skipped for n-r".
  - [R10-7] **dry_run follows streak-guardian** (`streak-guardian/index.ts:466`): a dry-run row is `success`, its
    `error_summary` starts `dry_run`, the counters (and the would-be status) go in the response. Replaces R9-P5's
    "dry-run reports the same status".
  - [R10-8] Handler layout: `realDeps` is defined AFTER the handler (the auth-order pin reads `await
    isAuthorizedCronCall(req)` before the first service-role `createClient(`); the local const is `logCronEnd` and the id
    `logId` (the telemetry pin reads `logCronEnd(logId, "failed"`); the dry-run zero-writes test asserts through the
    `deps.logCronEnd` spy and the spy `createAdmin` client (the telemetry rows go through `cron_telemetry.ts`'s own
    client, invisible to the fake fetch).
  - [R10-9] Superseded bullets above are edited in place at build when the section is rewritten for the record (the
    folds win meanwhile); Docs add `supabase/functions/CLAUDE.md` (plateau-alert mentions, the SoT row) and
    `docs/architecture/functions-detail.md`; Deploy: `plateau-alert` with `verify_jwt=false` (read from the live function
    first; `runbook_deploy_verify_jwt_test.dart:68`).

---

## 4b Rank rules match on both sides (app + server) — two sub-pieces

Round 4 on 4b found a P1 and five design P2s, so 4b is split [R4-4b]: **4b-i** the promotion rules (gap, weeks,
completion, R8, ceremony, the cron and the app's gates) and **4b-ii** what the coach is told about rank
(`getPromotionStatus`, the snapshot's rank keys, the manual). Defects R1-R3, R6, R8 belong to 4b-i; R4, R5, R7 to
4b-ii. 4b-ii lands after 4b-i (it reads 4b-i's functions).

### Defects
- **R1** MCPO gap: app `longest_gap_days` (`rank_service.dart:452-453,511-512`, never written); server days since
  `last_workout_date > 14` with a UTC floor (`rank_engine.ts:84`, `evaluate :267-275`); `getPromotionStatus` longest gap
  in 365 days (`:224-247`).
- **R2** weeks / service days: app promotions `signupAt = user.createdAt` (`rank_service.dart:85-86`), app display
  profile `phase_started_at` (`:426-442`), SERVICE DAYS `user.createdAt` (`service_record_section.dart:194-201`)
  [R2-B]; server `users.created_at` (`evaluate :153,:222-225`, ceremony `:356`, `:305`, `getPromotionStatus :127-141`);
  snapshot `data_window_days / 7` (`ai_snapshot_builder.dart:1556-1557`).
- **R3** server completion: UTC, no upper bound, `scheduled_workouts` (`rank_engine.ts:144-148,221-225,284`).
- **R4** `getPromotionStatus`: own streak, own per-rung ETA projections, deployments `max(0, phase - 1)`, "10-rung".
- **R5** the manual's ladder and "MCPO STREAK MECHANICS" (`captain_manual.ts:221-247`, `:239-245`), codes `:290`.
- **R6** `ceremony_text.ts` lacks Lt (`:19-43`; today's fallback gives address "Sailor", display "Lt").
- **R7** the snapshot's next-rank ETA (`_getEtaNextPromotion`, `:1734`) is not the ETA the user sees,
  `RankService.getNextRank().daysUntilEligible` (`rank_service.dart:281,292`; `rank_chip_full_width.dart:31-36`,
  `service_record_section.dart:183-184`), and hard-codes deployments 0 [R2-B].
- **R8** `evaluate-rank-promotions` gates on the cached `current_streak_days` (`:190,277-285`): an idle user the app's
  walk would break keeps a high cached value and can be PROMOTED (permanent, with a ceremony) where the app would not
  [R2-B P1].

### Design
- **Streak on the server (R8):** the streak gates (SD1 / LS / PO / CPO) use `current_streak_days` only when
  `streakIsCurrent` (4a) holds, else 0 (the gate is not met; the next fresh run decides). Stricter than the app, by
  design, in named cases [R3-4b P2]: a completed in-between day (the stored value lags), a frozen day, a missed day
  with a freeze available; the app promotes on its next open, the cron waits. Handler tests: an idle user with a cached
  30 and a missed day is not promoted; each named case withholds. The cron's `user_profile` pre-fetch adds
  `onboarding_completed_at` (a read error stays fatal, as today). Schedule reads [R4-4b P2]: the freshness span per
  user clamped as streak-guardian's (null or older than 56 days -> not fresh, no read), completion windows through
  4c's `schedule_completion.ts`; a failed schedule read -> the streak and completion gates of that user fail CLOSED
  (not met), `schedule_read_failed` recorded in the response and `cron_call_log.error_summary`. `dry_run` [R4-4b P2]:
  the cron computes and returns would-be promotions and writes nothing (no `rank_promotions`, no ceremony, no profile
  update); the live check is a dry run before the first real tick.
- **Gap (ruling e):** `daysSinceLastWorkout` > 14 blocks, null passes; whole IST days; app reads progress
  `last_workout_date`; the `longest_gap_days` read goes (column / push stay unread; OI); every `testQualify` caller
  updated (list below). Server through one TS function. Fixture `rank_gap_fixture.json`.
- **Weeks / service days (decision 2):** unit = elapsed time from the stamp instant (today's semantics on both sides:
  whole days = floor((now - stamp) / 24 h), weeks = days ~/ 7) [R2-B]. One Dart `rankServiceDaysOf(onboardingAt,
  createdAt, now)` used by the evaluation state, `evaluateAndPromote`'s inputs, `rank_ladder_screen.dart:356-373`,
  `service_record_section.dart:194-201` and the snapshot; one TS twin in `evaluate` and `getPromotionStatus`. Fixture
  `rank_weeks_fixture.json` at elapsed boundaries (6 d 23 h 59 m vs 7 d; 13 d 23 h vs 14 d) and a malformed
  `onboarding_completed_at` (falls back to `created_at` on both sides) [R4-4b P2, P3]. `evaluateAndPromote` needs a live client, so a pure
  `rankEvaluationInputs(...)` builder is extracted and tested behaviorally; the call site is pinned presence-only
  [R2-B]. A missing stamp while the restore has not settled [R3-4b P2]: weeks from `createdAt` are LARGER than from the
  later stamp, so an evaluation then could promote early, permanently (splash runs `evaluateAndPromote` before the
  restore settles, `splash_screen.dart:206`). So the app skips the promotion WRITE while the stamp is absent and the
  restore is unsettled (`restoreCompletedTickProvider` / the restore-settled flag the build names); display may show
  `createdAt` weeks meanwhile (flag `restoreSettledForCurrentUser`, verified R4). Server: no stamp ->
  `users.created_at` (today's rule; no new risk). `dev/simulation_service.dart` (drives `evaluateAndPromote` on the
  clock seam; its unstamped account falls back to `createdAt`) is checked against stamp-based weeks. The
  `evaluateAndPromote` source-grep contracts are repointed to the extracted builder's call site.
- **Completion (R3):** `rank_engine.ts` and `future-prediction` move onto 4c's `schedule_completion.ts` (week rows, IST,
  bounded, blank days as the app, -1.0 on failure); `future-prediction` adopts the blank-day rule (same function as the
  rank cron). `future-prediction`'s separate "has schedule history" probe on `scheduled_workouts`
  (`index.ts:117-128`) goes: history = the loaded week rows hold a non-rest row; no rows -> today's no-history branch;
  a failed read -> today's failure branch [R3-4b P2]. Pins repointed: `workout_statuses_test.ts:9-16`,
  `rank_engine_blank_days_test.ts` (`:95-105`), `rank_engine_terminal_status_test.ts`,
  `_shared/tools/__tests__/unit_c_read_hardening_test.ts:104-123`, `rank_engine_test.ts`,
  `future-prediction/index_test.ts:149-160`, `test/contracts/lapse_gap_policy_writer_to_reader_test.dart:48-53`
  (greps `windowWeeks, true)`), `evaluate-rank-promotions/index_test.ts:218-236` (the shared fixture's
  `last_workout_date: null` + streak 8 becomes a fresh user with week rows; the fake gains `rpc`; M24, M35, M56a and
  the three 8b1f3d tests kept green on it), the `e5c9b2` contract text. Read budget [R4-4b P1]: windows reach 104
  weeks, beyond `schedule_day_rows`' 70-day cap per call, so `loadScheduleDays` (4a) slices any span into calls of at
  most 70 days (transparently; 4a's own spans are <= 57 days and unchanged); the longest window a user needs is read
  ONCE per user and every gate window computed from it; the call count is in the 4000 ms tool budget, measured on the
  largest live user at build.
- **4b-ii. getPromotionStatus (R4):** per rung, gates with current vs required from `GATES` and the app's inputs:
  the streak SHOWN is the stored `current_streak_days` with `streak_confirmed: streakIsCurrent` (the cron's
  fail-closed 0 is a promotion-safety rule, never a displayed number) [R4-4b P2]; deployments
  `user_progress.deployments_complete`; completion per gate window with blank days, and on a failed read
  `completion: null, completion_unavailable: true` (the -1.0 sentinel never reaches the model as a number) [R4-4b P2];
  weeks per R2; gap per R1; ETA = the user-visible rule: `RankService.getNextRank().daysUntilEligible` extracted into a pure Dart
  `nextRankDaysUntilEligible(state)` (`rank_service.dart:252-282`: weeks and streak only, streak at 1.75 days per
  workout, clamped to 365; it ignores completion, gap and deployments, as the chip does), ported, fixture
  `rank_eta_fixture.json` (incl. the 365 cap, from current rank Cdr: Capt is terminal) [R4-4b P3]. The per-rung projections go from the OUTPUT (a second ETA
  rule); the `scenario_cadence` PROPERTY stays in the declaration (the 3d-iii shape goldens, `parity_text_rules_test.ts
  :179-204,285-306`, require it) and only its description changes through a parity pair: "ignored; the time to the
  next rank follows the app's rank chip" [R3-4b P1]; `cadence.scenario` (the echo of that argument) is dropped from
  the output; the tool's top-level description gets its own parity pair [R4-4b P3]. The `cadence` block
  (`actual_4w`, `total_workouts`) stays (no app counterpart; 4f row) and its `getPromotionStatus_test.ts` pins stay;
  the test's fake client gains `rpc`.
- **Snapshot ETA (R7) shape** [R3-4b P1, R4-4b P2]: `eta_next_promotion` becomes `{days_until_eligible: int | null,
  other_gates_open: [gate names]}`: `days_until_eligible` is exactly the chip's value (null when there is no next rank
  OR when weeks and streak are already met: the chip shows "NEXT IN —"; 0..365 otherwise), and `other_gates_open`
  lists the next rank's completion / gap / deployments gates not yet met, so a null or small number never reads as
  "eligible" while such a gate is open; the tool returns the same pair; the manual line says "days_until_eligible
  covers weeks and streak only; a rank needs every gate". The old `{at_current_cadence, at_plan_cadence}` keys go;
  `test/ai_coach/snapshot_keys_test.dart:625-720` rewritten case by case (kept / changed / removed, in the diagnose);
  every server text naming the old keys found by the snapshot-path forcing test and changed. Description "11 ranks"
  from `LADDER`, via a parity pair (golden, `server_text_words.json`). `recent28Dates` export kept. The hand-mirrored
  `server_client_parity_test.dart` is replaced by `rank_ladder_fixture.json` (Dart `kRankGates` == TS `GATES`, both
  sides read it) [R3-4b P2]. Other readers of `getNextRank().daysUntilEligible` (`phase_roadmap_screen.dart:635-642`)
  are unchanged (same function).
- **4b-ii. The other ledger keys (L3B-RANK-KEYS, `docs/audit/coach-parity-l3b.closure.yaml:86`)** [R4-4b P2]: the
  snapshot's `current_rank.total_workouts` becomes the app's lifetime count (`completedWorkoutDayCount`, the Profile
  number), not a `wlog_` key count; `next_rank.remaining.deployments` reads deployments as `RankService._qualifies`
  does (no hard-coded 0); `next_rank.weeks` per R2; the snapshot's `cadence.*` has no app counterpart (4f row, kept).
  The ledger item is closed by 4b-ii. Pins: `docs/snapshot_contract.yaml` notes, the
  `check_hive_map_field_drift.dart` allowlist comment, `snapshot_keys_test.dart`.
- **Manual (R5):** ladder and codes built from `LADDER` / `GATES`; MCPO paragraph to ruling (e); the ETA lines
  "at actual cadence AND plan cadence" (`captain_manual.ts:249-253`) and "full ladder + ETA scenarios" (`:435`)
  rewritten to "the time to the next rank, the same number the rank chip shows" [R3-4b P1]; ceremony examples in
  weeks; parity pair, OFF = today's passage verbatim. `weekly-report` deployed (it imports `captainManual()`).
- **Ceremony (R6):** Lt display from `rank_ladder_data.dart`, address "Lieutenant" (SubLt's; no address field in the
  app: stated); when the old and new address are equal (SubLt -> Lt) the "Address change" line is left out; the third
  rank-name map `congrats.ts` gains Lt too [R4-4b P3]; tests for all.
- **`testQualify` callers** (enumerated) [R3-4b P2]: `test/services/rank_service_test.dart`,
  `rank_year_simulation_test`, `rank_sequential_no_skip_test`, `officer_completion_rate_test`,
  `test/sim/lt_journey_plan_export.dart`, `sd1_wed_joiner_unlocks_day_8_test` (re-grep at build).

### Tests
Fixtures (gap, weeks, ETA, ladder) both sides; `rankEvaluationInputs`; evaluate handler (IST gap 15 / 14; idle cached
streak not promoted; weeks from the stamp); completion via 4c's fixture; getPromotionStatus fake client; manual from
constants (mutate a GATE); ceremony Lt. Mutants.

### Deploy
4b-i: `evaluate-rank-promotions` (dry run first), `future-prediction`, `proactive-coach-promotion` (imports
`rank_engine.ts`), + the deploy rule; APK. 4b-ii: `ai-proxy`, `ai-media-proxy` and `weekly-report` (import
`captainManual()`) [R4-4b P3], + the deploy rule; APK (the snapshot).

### 4b-i round 5 folds (2026-12-02; two seats on `e656314d`: S server, A app; these SUPERSEDE the bullets above where they differ)
- **[R5-S1 P1] The cron's streak gate needs the cloud last-day read.** `streakIsCurrent` (`streak_fresh.ts:86-91`) treats
  a last day the week row still reads `planned` / blank as stale unless `lastDayCompletedInCloud` is passed; the week row
  lags until the next plan push, so without it the cron would zero most active users' streaks and every higher rung.
  The cron calls `loadDayVetoes` (`_shared/schedule_vetoes.ts`) for the fresh candidates with `dates: [last_workout_date]`
  and passes `completedInCloud(vetoes, uid, last)`, as streak-guardian does (`streak-guardian/index.ts:285-296`). A user
  in `vetoes.failedUsers` fails the streak gates CLOSED (`veto_read_failed`, response + `error_summary`). Tests: a user
  whose last-day week row reads `planned` and whose cloud status is `completed` IS promoted (the rule deleted reddens
  it), a stale idle user with a cached 30 is not, a failed veto read withholds.
- **[R5-S2 P2] No change to 4a's reader.** `loadScheduleRequests` already slices every span into calls of <= 70 days
  (`schedule_rows.ts:58-70,188-191`); `loadScheduleDays` is a thin wrapper. The "4a change" wording above is void.
  Budget: the longest window (Capt, 104 weeks = 729 dates) is ~11 slices, ~22 calls per user (each slice ends on an
  empty page), at most 4 in flight; the cron has no tool deadline; `future-prediction` reads 4 weeks (2 calls).
- **[R5-S3 P2] Completion reads: lazy, memoised, one export.** `schedule_completion.ts` gains
  `loadCompletionInputs(db, userIds, todayIST, windowWeeks)` returning `{rows, bounds, failedUsers}` (the reads
  `loadCompletionRates` already makes, now exported; `loadCompletionRates` calls it, golden-equal). The cron's
  completion provider reads LAZILY, only when the walk reaches a completion rung, memoised per user and window, and
  each rung's rate is `completionRateOverWindow` over the memoised rows; a failed read maps to the existing -1.0
  sentinel (`rank_engine.ts:88`, fails the gate). Test: a user stopped at a streak rung makes zero `schedule_day_rows`
  calls.
- **[R5-S4 P2] Ceremony.** `congrats.ts` already has Lt (`:16`): that item is void. The gap is `ceremony_text.ts`
  `RANK_ADDRESS` / `RANK_DISPLAY` (`:19-43`): add Lt (display "Lieutenant", address "Lieutenant"). Tests on
  `formatPromotionCeremony`: SubLt -> Lt (no "Address change" line), Lt -> LtCdr (old address "Lieutenant", not
  "Sailor").
- **[R5-S5 P2] Deploy `ai-proxy` in 4b-i too.** `getPromotionStatus.ts` imports `rank_engine.ts` and `ceremony_text.ts`
  (`:11-12`) and reaches only `ai-proxy` (`tools/registry.ts`). It imports only `LADDER` / `GATES` from `rank_engine.ts`,
  so moving completion out does not break it (pinned by `deno check` of `ai-proxy`). 4b-i deploys
  `evaluate-rank-promotions`, `future-prediction`, `proactive-coach-promotion`, `ai-proxy`.
- **[R5-S6 P2] Clock seam, dry run, run status.** `EvaluateRankPromotionsDeps` gains `todayIST` and `now` (as
  streak-guardian's deps); every gate test uses a 2031 clock. `{"dry_run": true}` (`readCronRunBody`; the cron sends
  `{}`, migration 040, safe) computes and returns the would-be promotions and writes NONE of: the `rank_promotions`
  upsert, the `ai_coach_interactions` ceremony insert (its trigger, migration 073, sends the congrats push), the
  `user_profile` update; the cron row is still written. Test: the same data promotes without `dry_run` and writes
  nothing with it (`fake.writes` empty for the three tables); the guard removed reddens it. Run status: a failed
  schedule or veto read for some users = `success` with `error_summary`; for every user = `failed` (it pages), as 4a.
- **[R5-S7 P2] Weeks on the server never promote on a bad value.** The TS weeks reader requires a finite result: the
  stamp through a strict ISO regex, else `users.created_at`, else not eligible; `qualifies` returns false on a
  non-finite weeks value (`NaN < x` is false, which would pass every weeks gate). Both sides clamp a future stamp to 0
  days (Dart `~/` and `Math.floor` differ on negatives). The pre-fetch selects `onboarding_completed_at` beside
  `current_rank_code` (`index.ts:197`) and a new map carries it. Fixture `rank_weeks_fixture.json` adds a string both
  parsers reject, a future stamp, and the elapsed boundaries.
- **[R5-S8 P2, A-Q1] The gap rule is new in the app.** The app has no `daysSinceLastWorkout`: its gate reads
  `longest_gap_days`, which nothing writes (`rank_service.dart:452-453`, `user_repository.dart:427-433`), so it never
  blocks today; the app becomes stricter (intended, stated in the diagnose). One pure Dart
  `daysSinceLastWorkoutIst(lastKey, todayKey)` over IST date keys (`utcDateOfIstDateStr`, `ist_date.dart:119`; today from
  `istTodayStr()`), reading `progress['last_workout_date']` through a new typed `UserRepository` accessor; null,
  malformed or future -> null (passes). Never `DateTime.now().difference`, never the snapshot's device-local helper or
  `WorkoutRepository.getDaysSinceLastWorkout`. The TS twin replaces `rank_engine.ts:84` with IST date keys. Fixture
  `rank_gap_fixture.json`: 14 / 15 days, null, malformed, future.
- **[R5-A1 P2, A-F2, A-F3] When the app may write a promotion.** The one signal is
  `SyncService.instance.restoreSettledForCurrentUser` (`sync_service.dart:1972`; per account, cleared on a user change):
  never `restoreCompletedTickProvider` (needs a ref) or the tick (process-lifetime, the 2026-09-17 class). A pure
  `shouldSkipRankWrite({stampAbsent, restoreSettled, lastWorkoutAbsent})` = `stampAbsent || (!restoreSettled &&
  lastWorkoutAbsent)`: with no onboarding stamp the app never writes a promotion (weeks from `createdAt` are larger, so
  louder; the cron reads the cloud stamp and promotes those accounts), and while the restore is unsettled a missing
  `last_workout_date` (null passes the gap) does not promote either. The early return sits after the inputs are built,
  before the `rank_promotions` upsert, the profile update and the celebration stamp; one LOW telemetry event names the
  skip. Measured at build and stated: when the settled marker is set on a normal cold start, and that a stamp-absent
  account is promoted by the cron, never by the splash catch-up.
- **[R5-A4 P2] The `testQualify` callers are:** `test/services/rank_service_test.dart`,
  `test/contracts/rank_year_simulation_test.dart`, `test/rank_service/officer_completion_rate_test.dart`,
  `test/rank_service/sd1_wed_joiner_unlocks_day_8_test.dart`, `test/sim/lt_journey_plan_export.dart`; plus
  `test/contracts/rank_sequential_no_skip_test.dart` through `testQualifiedRankCode` (6 calls). The hand-copied
  `_qualifies` mirror in `rank_service_test.dart` is deleted and its cases call `testQualify`. The new gap parameter
  defaults to null (passes).
- **[R5-A5 P2] The gate text.** `rank_service.dart:380` renders "no >14-day gap", false under ruling (e); it becomes
  "trained in the last 14 days" (Wardroom copy check at build); the pin `test/profile/rank_ladder_gate_text_test.dart:85`
  changes with it.
- **[R5-A6 P2] The dev year-sim.** `resetJourney` (`simulation_service.dart`) stamps `onboarding_completed_at` to the
  sim start (dev code only), so the journey's weeks run from the sim start; the sim writes `last_workout_date`
  (`:537`) before each `evaluateAndPromote`, so the skip does not fire. One behavioural test over the sim path.
- **[R5-A7 P3] Display surfaces** (`rank_ladder_screen.dart:358-373`, `service_record_section.dart:194-201`) call
  `rankServiceDaysOf(..., nowWall())`; both use one base after the change.
- **[R5-A8 P3] Anchors.** The splash call is `splash_screen.dart:271` (not `:206`). The `evaluateAndPromote` pins only
  constrain layout: `rank_service_idempotent_test.dart:15-19` reads the first 4000 characters (keep `.upsert(` and
  `onConflict` inside them), `splash_post_auth_session_gate_test.dart:40-52`, `rank_floor_never_announced_test.dart`
  (two literals kept). Registry `line_range`s on `rank_service.dart` are re-derived from the hunks.
- **[R5-A9 P3] Not rank weeks:** `UsageWeeksNotifier` (`profile_provider.dart:794-798`) and
  `referral_eligibility_provider.dart:39` mean "member since" and keep `createdAt`.
- **Round 6 (2026-12-02, seats S6 / A6 on the folded plan): CONVERGED, no P0 / P1.** Folds:
  - [R6-S1 P2] The veto ask is two-step, never "fresh candidates" (freshness needs it): (1) read the week rows of
    every user whose `last_workout_date` is inside the 56-day clamp; (2) ask `loadDayVetoes({userId, dates:[last]})`
    only for users whose last-day row is absent or `planned` / null (the `staleCopy` case, `streak_fresh.ts:87`); then
    `streakIsCurrent(..., {lastDayCompletedInCloud: completedInCloud(...)})`. A user in `failedUsers` gets streak 0; no
    veto read when that user's schedule read failed; "failed for every user" counts the users asked
    (`vetoAllFailed`, `streak-guardian:298`). A dry run ends `success` whatever failed, as streak-guardian (`:466`).
  - [R6-S2 P2] The no-completion-read test asserts zero `schedule_day_bounds` calls and zero `schedule_day_rows` calls
    with `p_from` before today-56 for that user (the freshness read uses the same RPC). Mirror: a user reaching MCPO
    makes exactly one 12-week completion read; SubLt then Lt (both 26 weeks) reuse one memo. Budget: a lazy memo per
    window (12, 26, 52, 104), ~40 calls for a user who reaches Capt (few); the "read the longest window once" bullet
    above is void.
  - [R6-S3 / A6-F2 / A6-F3 P2] Stamps. A stamp that is PRESENT but rejected by the server's parse makes that user not
    eligible on the server (no fallback; the parse accepts every form Dart `tryParse` accepts for a stored timestamptz:
    `Z`, `+00:00`, fractional digits, a space separator; fixture rows for each); an ABSENT cloud stamp falls back to
    `users.created_at` (the approved plan's "today's rule"; test accounts only pre-launch, stated in the diagnose as
    the one accepted case where the server can be louder than the app). In the app `stampAbsent` = the stamp is null
    OR `DateTime.tryParse` rejects it (the predicate `rankServiceDaysOf` uses).
  - [A6-F1 P2] The guard is behavioural at the call site: `rankEvaluationInputs(...)` returns `{state, skipReason}`,
    `skipReason` computed inside the builder from the Hive profile stamp, `progress['last_workout_date']` and an
    injected `restoreSettled`; Hive-fixture tests for the four combinations plus a malformed stamp; a source-order pin
    that the skip return precedes the first `.upsert(` and the `user_profile` update in `evaluateAndPromote`; mutants:
    the return deleted, `stampAbsent` dropped, `||` / `&&` swapped, the `!` dropped.
  - [A6-F4 P3] The Dart gap function puts the strict `^\d{4}-\d{2}-\d{2}$` key regex in front of
    `utcDateOfIstDateStr`, the TS twin the same; `2026-1-5`, `2026-+1-05` are fixture rows (malformed, null, passes).
  - [R6-S4 P3] The "Address change" line is left out ONLY for SubLt -> Lt (both "Lieutenant"); SD1 -> LS keeps
    "Address change: Sailor" (pinned, `ceremony_text_test.ts:61`).
  - [R6-S5 P3] The congrats push is sent by the trigger on `rank_promotions` (migration 073:109-110), not by the
    `ai_coach_interactions` insert; the dry-run test asserts no `rank_promotions` upsert first.
  - [R6-S6 P3] `lapseGapPolicyOn` (`rank_engine.ts:190`) is exported for the cron's `completionRateOverWindow` call;
    `completion_read_failed=N` joins the run summary; `loadCompletionInputs` keeps the `b.skipped` -> `failedUsers` rule
    (`schedule_completion.ts:367-369`) so `loadCompletionRates` stays golden-equal; a handler test at 18:30 UTC tells an
    IST gap from a UTC floor.
  - [A6-F5 P3] The sim's first weekly eval can hit `lastWorkoutAbsent` (only SD2 is reachable then: harmless, stated);
    `resetJourney`'s stamp is dev-only and may reach the dev account's cloud row (accepted, stated). The doc comment
    `rank_service.dart:338` changes with the gate text.
- **[R5-S9 P3] Stated residuals and wording.** `future-prediction`'s history probe becomes "the loaded week rows hold a
  row whose status is not rest" (status, not type); an all-moved / dropped window is history with rate 0, as today; its
  4-week adherence adopts the blank-day rule (a user-facing number: stated, a blank-day test).

### 4b-ii round 7 folds (2026-12-02; two seats on `main` after the 4b-i merge: S server, A app; these SUPERSEDE the 4b-ii bullets above where they differ)

**Ceremony.** 4b-i shipped Lt in `ceremony_text.ts`, and `congrats.ts` already had it. The "Ceremony (R6)" bullet and
R6 in 4b-ii's scope are void. What remains is the manual-example pin in S8 below.

**App: one rank view, no second copy of a gate.**
- **[A-F1 P1] One workout count.**
  - `current_rank.total_workouts` and `next_rank.current_state.workouts` read `progress['total_workouts_done']`. That
    is the rank rule's own input (`rank_service.dart:455`), the Profile number (`profile_provider.dart:511`), and the
    snapshot's existing `total_workouts_done`.
  - The `wlog_`-key count in `_getCurrentRankFromLadder` / `_getNextRankFromLadder` goes.
  - `completedWorkoutDayCount` is NOT used: it is the heal floor and the badges' count.
- **[A-F2 P2] Open gates come from the rule itself.**
  - Extract `List<String> _unmetGates(String code, _EvalState s)` from `_qualifies`. The names are `weeks`, `streak`,
    `total_workouts`, `deployments`, `gap` and `completion`, and the `entry.minWeeks` check stays.
  - `_qualifies` becomes `_unmetGates(...).isEmpty`.
  - `testQualify` and its callers stay as the golden for the refactor, and `_qualifies` is mutated once.
  - A public `RankService.nextRankView()` returns `{daysUntilEligible, otherGatesOpen, weeks, streak, totalWorkouts,
    deployments}` from ONE `rankEvaluationInputs` call. `otherGatesOpen` is the unmet list minus `weeks` and `streak`.
  - Completion is evaluated for the single next rank's window only (one `completionRateOverWindow`, measured at build).
  - The snapshot calls only `nextRankView()` / `getNextRank()`, and never re-implements a gate.
  - `binding_constraint` is derived from `remaining` AND `otherGatesOpen`: `weeks` or `streak_days` only when no other
    gate is open, else the first open gate's name.
- **[A-F3 P2] The write guard reaches the coach.**
  - The snapshot builds its view with the real restore marker (`restoreSettled` omitted).
  - When `skipReason != null`, `other_gates_open` gains `inputs_not_ready`. The manual says a rank is not final while it
    is listed, and that the app promotes once the restore settles.
  - The chip and `getNextRank` are unchanged.
  - Test: stamp absent, weeks and streak met: `other_gates_open` contains `inputs_not_ready`. Mutant: the branch dropped.
- **[A-F4 P2] The other snapshot rank keys.**
  - `next_rank.current_state` = `{workouts: total_workouts_done, weeks: weeksSinceSignup}` from `nextRankView`.
  - `remaining` is computed from those values, with deployments from `deployments_complete`. This removes the
    `data_window_days / 7` weeks and the hard-coded deployments 0.
  - The stale comment at `ai_snapshot_builder.dart:~1581-1592` ("needs a network call") goes.
  - Pins to rewrite:
    - `snapshot_keys_test.dart`: the header 20-22, `total_workouts` 453-482, `next_rank` 507-590 and `eta` 625-720;
    - the `snapshot_contract.yaml` notes and `writer_line`s;
    - the `check_hive_map_field_drift.dart` allowlist comment (and its entries if they become unnecessary);
    - the registry readers and ranges (`server_rank_rules` gains the snapshot builder, `nextRankView` and the ETA
      function).
  - `check_snapshot_contract` and `check_hive_map_field_drift` are re-run after the edit.
- **[A-F5 P2] The ETA function and the fixtures.**
  - `int? nextRankDaysUntilEligible({required String nextCode, required int weeksSinceSignup, required int
    streakDays})` lives in `rank_rules.dart`, and `getNextRank` calls it.
  - `rank_eta_fixture.json` and `rank_ladder_fixture.json` sit in `_shared/testdata/`. They are read by
    `server_rank_rules_parity_test.dart` and `rank_rules_test.ts`.
  - The ladder fixture carries every `RankGate` field (nulls included, `totalWorkoutsAtLeast` too) plus the `LADDER`
    ordinal, code and `minWeeks`.
  - `test/rank_service/server_client_parity_test.dart` is deleted in the same commit.
- **[A-F6 P3]**
  - `days_until_eligible` is 2..365 or null (weeks add whole weeks, the streak at least 2 days, combined by max).
  - The manual says 365 is a cap, not an estimate, and that the figure is rounded up to whole weeks (the chip's rule).
- **[A-F7 P3] Order.**
  - The `ai-proxy` texts name the new keys while an older APK still sends `{at_current_cadence, at_plan_cadence}`.
    Deploy the server texts after the APK is installed, or accept the window pre-launch (testing accounts only): the
    founder builds the APK, so the deploy goes after the merge and the APK window is stated in the diagnose.

**Server: `getPromotionStatus` and the manual.**
- **[S-F1 P1] The tool's ETA streak.**
  - The port takes `streakDays` = stored `current_streak_days` ONLY when `streakIsCurrent` holds.
  - When the next rank has a streak gate and the streak is unconfirmed, or its read failed: `days_until_eligible: null`
    plus `eta_unavailable: "streak_unconfirmed" | "read_failed"`. Never 0, never the stored value.
  - When the next rank has no streak gate (MCPO and above), the ETA does not read it.
  - Tests: a stale streak gives null plus the reason; a confirmed streak equals the fixture.
- **[S-F2 P2] One freshness read.**
  - `_shared/streak_fresh_read.ts` `loadStreakFreshness(db, [{userId, streak, last}], todayIST, opts)` returns
    `fresh | stale | unknown` per user. It is built from `loadScheduleRequests`, `lastDayIsStaleCopy`, `loadDayVetoes`,
    `completedInCloud` and `streakIsCurrent`.
  - The cron's `freshStreaks` calls it, so `evaluate-rank-promotions` is redeployed, with a dry run again. Its 24-test
    suite is the golden.
  - The tool calls it with the one user. A failed read gives `streak_confirmed: null`, never false.
- **[S-F3 P2] Completion inside the 4000 ms budget.**
  - ONE `loadCompletionInputs(sb, [userId], todayIST, maxWindow)`, where `maxWindow` is the largest
    `completionRateWindowWeeks` among the rungs not yet achieved.
  - Every rung's rate is `completionRateOverWindow(rows, bounds, todayIST, window, lapseGapPolicyOn())` over that read.
  - `retryDelayMs` is at most 300.
  - A handler test with an injected rpc failure returns `completion: null, completion_unavailable: true` (not a throw)
    under the budget.
  - The call count and latency are measured on the largest live user at build (counts only).
- **[S-F4 P2] No fabricated weeks, gap or deployments.**
  - Weeks = `rankServiceWeeksOf(profile.onboarding_completed_at, users.created_at, now)`. Null gives
    `weeks_since_signup: null, weeks_unavailable: true`. The `Date.now() - 28 days` fallback and the `?? 4` / `?? "SD2"`
    defaults are reviewed: a missing profile is reported, not invented.
  - Gap = `daysSinceLastWorkoutIst(progress.last_workout_date, istDateStr(now))`, shown as `days_since_last_workout`.
    The 365-day `workout_logs` streak and gap read goes.
  - Deployments = `user_progress.deployments_complete ?? 0`. The `current_phase - 1` rule and its comment go.
- **[S-F5 P2] Output shape.**
  - Per rung not yet achieved: `{code, gates: [{gate, current, required, met}]}`, built by a TS `unmetGates` that
    mirrors the app's `_unmetGates` over the ladder fixture (both suites).
  - Only the NEXT rank carries `days_until_eligible`, `other_gates_open` and `eta_unavailable`.
  - `binding_constraint` follows A-F2's rule. The per-rung ETAs go.
  - The description pair says "only the NEXT rank has a time estimate".
- **[S-F6 P2] Clock seam.** The handler takes an optional `ctx.now` (default `new Date()`), with `todayIST =
  istDateStr(now)`. Every new test uses a fixed 2031 clock (the 14 / 15-day gap at 18:30 UTC included).
- **[S-F7 P2] The manual from the constants.**
  - A pure exported `rankLadderManual(ladder, gates)` builds the passage. `PARITY_MANUAL_NEW.rankLadder` equals
    `rankLadderManual(LADDER, GATES)`, pinned.
  - The mutation test mutates a CLONE of `GATES` passed to the builder.
  - These move verbatim into `PARITY_MANUAL_OLD` under new keys: the old ladder passage (whose numbers disagree with
    `GATES`: "10-RUNG", LS 16 / PO 60 / CPO 100, "100 total workouts", no Lt), the MCPO paragraph, the ETA lines
    (`:249-253`, `:435`) and the codes line (`:290`).
  - The ON golden `manual_new` is regenerated with its capture script. The pre-3d-iii OFF golden is untouched and still
    green.
  - New snake_case words go in `server_text_words.json`.
  - The manual names the snapshot key `snapshot.eta_next_promotion.days_until_eligible`.
- **[S-F8 P2] Ceremony examples from the function.** The manual's ceremony formats are generated by
  `formatPromotionCeremony` with fixed inputs (SD2->SD1, PO->SubLt, MCPO->SubLt, SubLt->Lt, Cdr->Capt, Lt->LtCdr) inside
  the pair. A test pins each example equal to the function's output.
- **[S-F9 P2] Home of the TS ETA port.** `_shared/rank_eta.ts` (imports `GATES` only), so the four cron bundles that
  include `rank_engine.ts` do not change.
- **[S-F11 P3] Deploy list.**
  - `ai-proxy`: the tool through `tools/registry.ts`, and the manual.
  - `weekly-report`: the manual.
  - `ai-media-proxy`: only because it bundles `parity_text_legacy.ts`, no behaviour change.
  - `evaluate-rank-promotions`: S-F2.
  - The APK: the snapshot.
- **[S-F12 P3] Cites.** Line cites are re-derived at build (`getNextRank` is `rank_service.dart:~249-292` after 4b-i;
  MCPO STREAK MECHANICS `captain_manual.ts:241-247`).
- **[S-F13 P3] Fake client and the OFF switch.**
  - `tools/__tests__/fake_sb.ts` gains an `rpc(name, args)` hook once, here (4e reuses it), and the wrapper passes it
    through.
  - The diagnose states that the parity-text OFF switch restores text, not output shapes (the OFF manual promises
    cadence ETAs the tool no longer returns). Accepted: it is a kill switch only, removed with OI-552.

**Tier.** L: EF + app + `_shared`, platform by path. Full pipeline: the gate loop, PR CI, B-pass, the record. A new
`_shared` module joins the bundles listed above.

### 4b-ii round 8 folds and the split (2026-12-02; seats A8 app, S8 server on the round-7 plan: no P0 / P1, 18 P2)

**Split [§4.12.1].** Round 8 still found material P2s on both halves, so 4b-ii lands as two pieces, each with its own
review rounds, record and B-pass. Nothing on the server names the snapshot's ETA keys (grep of `supabase/functions`
2026-12-02: only `getPromotionStatus`'s own `eta_at_plan_cadence` output field), so the app half can land alone.
- **4b-ii-a (app):** A-F1..A-F7 above and the A8 folds below; the Dart `nextRankDaysUntilEligible` and
  `nextRankBindingConstraint` in `rank_rules.dart`; `_unmetGates` / `nextRankView`; the snapshot rank keys and the
  trimmer; the fixtures `rank_ladder_fixture.json`, `rank_eta_fixture.json`, `rank_unmet_gates_fixture.json` in
  `_shared/testdata/` (Dart reads all three; the existing TS `rank_rules_test.ts` reads the ladder fixture against
  `GATES` / `LADDER`, a test-only change, and `server_client_parity_test.dart` is deleted). No Edge Function changes
  behaviour, so no deploy; the APK carries it. The manual is unchanged (it names none of the snapshot's ETA keys).
- **4b-ii-b (server):** S-F1..S-F13 above and the S8 folds below; `_shared/rank_gates.ts`, `_shared/rank_eta.ts`,
  `_shared/streak_fresh_read.ts`; the TS ports read 4b-ii-a's fixtures; deploys `ai-proxy`, `weekly-report`,
  `ai-media-proxy` (bundle only), `evaluate-rank-promotions` (dry run first). Lands after 4b-ii-a.

**4b-ii-a folds (A8).**
- **[A8-F1] The trimmer.** `eta_next_promotion` joins `trimKeepKeys` (`ai_snapshot_builder.dart:340-345`);
  `other_gates_open` is the FIRST key of the ETA map, and `next_rank` (kept) carries `other_gates_open` and
  `inputs_not_ready` too. Test: an over-budget snapshot keeps both keys; mutant: the keep entry removed. Re-run
  `ai_snapshot_budget_trim_test.dart` and `coach_snapshot_trim_test.dart`.
- **[A8-F2] The lazy completion read stays lazy.** `_unmetGates(code, s, {bool firstOnly = false})` returns at the first
  unmet gate when `firstOnly`; completion stays the LAST check. `_qualifies` passes `firstOnly: true`; `nextRankView`
  passes `false` for the next rank only. Test: a counting `_EvalState` makes zero `completionRate` calls when the weeks
  gate fails; mutant: `firstOnly` ignored.
- **[A8-F3 / S8-F2] One behaviour fixture for the gate walk.** `rank_unmet_gates_fixture.json` rows `{code, weeks,
  streak, total_workouts, deployments, gap, completion, expect_unmet}` cover gap 14 / 15 / null, completion at the
  minimum, below it and -1, the `entry.minWeeks` and `minWeeksSinceSignup` paths, deployments one short, non-finite
  weeks (TS side; Dart weeks are int), and the streak boundaries. Dart reads it through `@visibleForTesting
  testUnmetGates`; 4b-ii-b's TS `unmetGates` reads the same file, plus an equivalence test `qualifies(code, s) ===
  (unmetGates(code, s).length === 0)` over the grid. Mutants: one comparison flipped on each side.
- **[A8-F4] Two causes, two reasons.** `inputs_not_ready_reason: stamp_absent | restore_unsettled` beside the flag.
  `stamp_absent`: the app never writes a promotion for this account (only the cron does, from a cloud stamp), so
  `current_state.weeks` is null and the weeks-based days are left out; `restore_unsettled`: the numbers may change once
  the restore settles. Tests for both. The manual lines land in 4b-ii-b (the manual is server text); until then the
  model sees the keys without their manual line (accepted: testing accounts only, stated in the diagnose).
- **[A8-F5 / S8-F8] `binding_constraint`, one function.** `nextRankBindingConstraint(...)` in `rank_rules.dart`, beside
  `nextRankDaysUntilEligible`, fixture rows on both sides (`rank_eta_fixture.json` gains the expected constraint):
  - days not null: compare `weeksOut * 7` with `ceil(streakOut * 1.75)` (the ETA's own two terms); the larger binds
    (`weeks` / `streak_days`), a tie goes to `weeks`; `other_gates_open` stays listed beside it;
  - days null with a gate open: the first open gate in the order `total_workouts`, `deployments`, `gap`, `completion`;
  - nothing open: `weeks` (today's fallback).
  Only the NEXT rank carries it. `snapshot_keys_test.dart:508-526` and `:634-690` rewritten case by case.
- **[A8-F6] One streak.** `nextRankView({int? streakDays, bool? restoreSettled})` takes the snapshot's already-walked
  streak (`ai_snapshot_builder.dart:112-114`). Test: `current_streak_days` equals the streak in `remaining`.
- **[A8-F7] Typed view.** `nextRankView` returns a `NextRankView` class, not a Map (the drift allowlist at
  `check_hive_map_field_drift.dart:501-511`). Property test over a weeks x streak grid:
  `nextRankView().daysUntilEligible == getNextRank()?.daysUntilEligible`. `test/profile/rank_card_eta_test.dart` holds.
- **[A8-F8] Ledger.** `L3B-RANK-KEYS` is closed for the three rank keys; a new item `L3B-CADENCE` is `upstream_blocked`,
  `reopen_when: 4f`. The ledger text naming `completedWorkoutDayCount` is corrected (A-F1 uses `total_workouts_done`).
- **[A8-F9] Cites and pins.** `data_window_days/7` `:1566`, `_getEtaNextPromotion` `:1743`, `getNextRank`
  `rank_service.dart:249-295` (re-derive at build). Expected unchanged, re-run: `purchase_literal_inventory_test.dart:38`,
  `audit_2026_06_07_batch5_regression_test.dart:63-67`, `no_silent_debugprint_in_services_test.dart:156`.
  `nextRankView` wraps its reads in try/catch with `recordNonFatal`.
- **[A8-F10] Wording and device check.** The three cases (`eta` null = top rank; days null with an empty
  `other_gates_open` = every gate met, the app promotes at its next evaluation; a non-empty `other_gates_open` = not
  eligible whatever the number) are written for 4b-ii-b's manual and stated in 4b-ii-a's diagnose. Snapshot tests set
  the marker with `debugSetRestoreSettledUserIdForTest`, else they carry `inputs_not_ready`. Device check 3 gains an
  officer account with completion open, and a fresh install mid-restore (the flag clears).
- **[S8-P3d, app side] Two workout counts.** The snapshot's `total_workouts_done` (a monotonic counter) and 4b-ii-b's
  tool `total_workouts` (distinct log dates, the cron's count) can differ under one label: named in both diagnoses; the
  tool's key is renamed `distinct_workout_days` in 4b-ii-b.

**4b-ii-b folds (S8).**
- **[S8-F1] A new user's streak is a confirmed 0.** Stored 0 or null with `last_workout_date` null is fresh 0 (the tool
  short-circuits before the read). Test: a brand-new user whose next rank is SD1 gets 13 days (`ceil(7 * 1.75)`), as the
  chip. A lapsed user (beyond the 56-day clamp) stays unconfirmed and `days_since_last_workout` is shown.
- **[S8-F2]** The TS `unmetGates` lives in `_shared/rank_gates.ts` (imports `LADDER` and `GATES` only, so no cron bundle
  changes), with the equivalence test and fixture above; each clause mutated in both functions.
- **[S8-F3] `loadStreakFreshness` returns** `{states: Map<userId, 'fresh' | 'stale' | 'unknown'>, asked, scheduleFailed,
  vetoAsked, vetoFailed}`. A schedule failure makes every asked user unknown; a user in the veto `failedUsers` is
  unknown, never stale. The MIN_STREAK_GATE and 56-day filters stay in the cron wrapper. The cron maps unknown and
  stale to streak 0; the tool maps fresh / stale / unknown to `true / false / null`. The cron suite is 26 tests (the
  golden). The tool passes `retryDelayMs <= 300`.
- **[S8-F4] Budget.** Every user pays the 104-week completion read (Capt is never achieved). The independent reads
  (profile, users, progress, all-time `workout_logs`, freshness, completion) run under `Promise.all`; the completion read
  has a soft deadline of about 2500 ms, after which every rung shows `completion_unavailable` and the rest returns;
  `retryDelayMs <= 300` on all three schedule reads. Measured: call count AND wall time on the largest live user. Test: a
  never-resolving `rpc` still returns weeks, streak and gap inside the budget.
- **[S8-F5] The cadence block** is `recent28Dates(allTimeRes.rows)` (the all-time read, ordered `date desc`); M54 stays
  green; M56b's comment is re-derived (its truncation protection moves to the all-time read); stated in the diagnose.
- **[S8-F6] Weeks and the stamp.** `weeks_unavailable` joins `eta_unavailable`; weeks null gives ETA null, never a
  streak-only number. A stamp-absent account: the tool's `other_gates_open` gains `inputs_not_ready` with
  `inputs_not_ready_reason: stamp_absent` (as the snapshot); decision, test and manual line.
- **[S8-F7] Unconfirmed values answer no gate.** The streak gate's `met` is null while the streak is unconfirmed
  (`current` stays; the manual says to quote it only when confirmed); the completion gate is `current: null, met: null`
  when `completion_unavailable`. Tests for both.
- **[S8-F8]** `binding_constraint` per A8-F5, through a TS twin of `nextRankBindingConstraint` reading the same fixture
  rows.
- **[S8-F9] Goldens.** The ON golden capture regenerates `manual_new` AND `tool_texts`; the ceremony examples block
  (`captain_manual.ts:255-288`) joins the verbatim-move list under its own key; `PARITY_TOOL_OLD` gets
  `getPromotionStatus.description` and `getPromotionStatus.scenario_cadence`; each `new` text appears exactly once in the
  declaration.
- **[S8-F10] The fake `rpc`** returns a thenable with `.limit(n)`, the test wrapper forwards `rpc`, and every named rpc
  can be injected as success, error or never-resolving.
- **[S8-F11] Clock seam.** `now?: Date` joins `ToolContext` (`tools/types.ts:12-21`); `deno check` on `ai-proxy` and
  every importer of `types.ts`.
- **[S8-F12] Defaults.** `?? "SD2"` stays (the app does the same; an unknown code is treated as SD2, never -1);
  `plan_target` null when `days_per_week` is absent; a missing profile reports `profile_missing: true`; the cadence keys
  are `actual_4w`, `plan_target`, `scenario?` -> `scenario` dropped (fixes the key list at line 761).
- **[S8-P3]** (b) the suite count is 26; (c) S-F5's per-rung shape keeps `display`, `address`, `ordinal`,
  `is_terminal`, `achieved`, drops the per-rung `remaining`; the `LadderEntry` interface and the file header follow;
  (e) optional, only with fixture rows on both sides: when the weeks term already exceeds the largest streak term,
  return the weeks value even with a stale streak; (f) re-derive `docs/sot_registry.yaml:19411-19413`.
- **Verified by S8:** the deploy list; `captain_manual.ts` gains imports of `rank_engine.ts` and `ceremony_text.ts` (no
  cycle); `scenario_cadence` stays (shape golden).

### 4b-ii-a round 9 folds (2026-12-02; seat A9 on the split plan: 1 P1, 8 P2; split and "no deploy" verified; these SUPERSEDE the A-F / A8 bullets where they differ)

- **[A9-F1 P1] Unknown weeks.** `nextRankDaysUntilEligible({required String nextCode, required int? weeksSinceSignup,
  required int streakDays})`: weeks null gives null days, never a streak-only number (as S8-F6 on the server).
  `NextRankView.weeks` is `int?`; `remaining.weeks` is left out when null. Today `rank_service.dart:~526-533` stores
  `days == null ? 0 : days ~/ 7` in the evaluation state; the VIEW carries null instead (the promotion walk keeps its 0,
  which fails the weeks gate). `rank_eta_fixture.json` gains weeks-null rows (days null, binding per A9-F3), read by
  both sides.
- **[A9-F2] The property test and the one named exception.** The `nextRankView().daysUntilEligible ==
  getNextRank()?.daysUntilEligible` grid runs with a stamp present and `restoreSettled: true`. A separate test pins the
  stamp-absent divergence: the snapshot shows days null with `inputs_not_ready: true, inputs_not_ready_reason:
  stamp_absent`; the chip (`getNextRank`, `createdAt` fallback) is unchanged. The diagnose names it as the one exception
  to ruling (c): the app never writes a promotion without a stamp, so the coach must not quote a number the app would
  not act on.
- **[A9-F3] One shape, no false binding.** `next_rank` and `eta_next_promotion` always carry `inputs_not_ready: bool`
  and `inputs_not_ready_reason: stamp_absent | restore_unsettled | read_failed | null`; `other_gates_open` lists gate
  names only (A-F3's "gains `inputs_not_ready`" is void). `binding_constraint`: days not null -> per A8-F5; days null
  with a gate open -> the first open gate (`total_workouts`, `deployments`, `gap`, `completion`); days null with none
  open (every gate met, weeks unknown, or top rank) -> null. The A8-F5 "nothing open: `weeks`" fallback is void.
  Fixture rows and the TS twin follow.
- **[A9-F4] A countable completion seam.** `_EvalState` gains an optional `double Function(int window)?
  completionRateProvider`; `@visibleForTesting testUnmetGates(code, ..., completionRateProvider, {bool firstOnly =
  false})`. The counter lives in the test closure: zero calls when the weeks gate fails with `firstOnly: true`, exactly
  one with `firstOnly: false`; mutant `firstOnly` ignored. Also pinned: `weeks` listed once when both `entry.minWeeks`
  and `minWeeksSinceSignup` fail; an unknown code returns `['unknown_rank']` (never empty, which would read as
  qualified).
- **[A9-F5] Pins the plan did not name.** Re-run and, where needed, update:
  `test/contracts/coach_snapshot_schedule_as_shown_behavioral_test.dart:388-401` (kept set < 7500: measure the added
  kept characters for an officer next rank with every gate open and the not-ready pair; state the new headroom) and
  `test/contracts/server_text_snapshot_paths_test.dart` (base JSON < 8500, and word check (c): `current_rank.total_workouts`
  stays a snapshot key because `getPromotionStatus.ts:302` names `"total_workouts"`). Every test that builds the snapshot
  without `debugSetRestoreSettledUserIdForTest` now sees `inputs_not_ready`: the list comes from `grep -rln
  buildAiContext test/` at build, each one set or asserted. `snapshot_keys_test.dart:465-482` (seeds `wlog_` rows,
  expects 5) is reseeded with `total_workouts_done`. `ai_coach_repository.dart:336-338` (null defaults) checked,
  unchanged.
- **[A9-F6] The trimmer test must reach the key.** The trim loop stops when the biggest field is under 60 characters
  (`ai_snapshot_builder.dart:406`), so the fixture's ETA map is at least 60 characters (every gate open plus the
  not-ready pair) among many mid-size decoys, as `ai_snapshot_budget_trim_test.dart` builds them. The keep-entry mutant
  is applied (`grep -c`) and its red recorded; if it stays equivalent, the diagnose says so and the entry is pinned by
  presence (the F19 precedent).
- **[A9-F7] One call, one streak, no false "top rank".** `rankEvaluationInputs` and `nextRankView` gain `int?
  streakDays` (null = today's `repo.currentStreak()`); `buildAiContext` calls `nextRankView` ONCE and hands the same
  `NextRankView?` to `next_rank` and `eta_next_promotion` (today `_getNextRankFromLadder` runs twice). A caught failure
  gives both keys `{inputs_not_ready: true, inputs_not_ready_reason: read_failed}` (and `recordNonFatal`), never null:
  null means top rank only. Test: a forced throw gives the non-null pair.
- **[A9-F8] Non-finite weeks are TS-only.** JSON has no NaN; those cases stay in `rank_rules_test.ts` (the `qualifies`
  pin at `:42-46`) and 4b-ii-b's `unmetGates` TS test. The shared fixture holds integer weeks or null only.
- **[A9-F9] The cap and the window.** `eta_next_promotion.days_capped: true` when the unclamped value exceeds 365 (the
  chip's own clamp stays). The 4b-ii-a diagnose states that the manual (`captain_manual.ts:249-253`, cadence ETAs)
  disagrees with the new keys until 4b-ii-b lands, accepted pre-launch, `reopen_when: store launch` if 4b-ii-b has not
  landed by then.
- **[A9-F10 P3]** The closure ledger's `total_findings` / `closed_count` go 17 -> 18 for `L3B-CADENCE`, and
  `closed_in_commit` entries carry the landing commit (written in the fix-up commit after it exists);
  `docs/naming_conventions.md` gains `NextRankView`, `other_gates_open`, `inputs_not_ready`, `inputs_not_ready_reason`,
  `days_capped`; the ladder fixture test asserts `entry.minWeeks == gate.minWeeksSinceSignup` per rung; A-F2's "calls
  only `nextRankView()` / `getNextRank()`" reads "calls `nextRankView()` once".

### 4b-ii-a normative spec (round 10, 2026-12-02; seat A10: 1 P1, 8 P2, 1 P3). This block REPLACES every earlier 4b-ii-a bullet (A-F1..A-F7, A8, A9); where they differ, this wins.

**Ruling (c) holds with no exception [A10-F1 P1].** The A9-F2 "stamp_absent shows null" exception is void. The snapshot
shows the chip's own number in every stamp state; `inputs_not_ready` carries the caveat. The property test therefore
holds for every state.

**Functions (Dart, `lib/core/services/rank_rules.dart`; 4b-ii-b ports them over the same fixtures).**
- `({int days, bool capped})? nextRankEta({required String nextCode, required int weeksSinceSignup, required int
  streakDays})`: the chip's rule (`rank_service.dart:249-291` today), byte for byte: weeks term `weeksOut * 7`
  (`weeksOut > 0` only), streak term `ceil(streakOut * 1.75)` (`streakOut > 0` only), the larger; `capped = unclamped >
  365`, `days = min(unclamped, 365)`; null when both terms are met (for a real next rank the only null: every rank but
  SD2 has a weeks gate, and SD2 is never a next rank). Weeks are the walk state's int (0 when the service days are
  unreadable, as the chip passes today), so the coach and the chip give the same number in every state [A11-F1].
  `getNextRank` calls it and keeps `daysUntilEligible` = `days` [A10-F2]. 365 is reachable only as the cap (weeks terms
  are multiples of 7, the streak term at most `ceil(50 * 1.75)` = 88), so `capped == (days == 365)`, pinned. Fixture rows:
  364 (not capped), 371 and 1820 (capped, 365); mutants: the cap constant 365 -> 366 (the 364 / 371 rows), `>` -> `>=`
  equivalent by construction (stated).
- `String? nextRankBindingConstraint({required int weeksOut, required int streakOut, required List<String>
  otherGatesOpen, required bool hasEta})`: callers pass CLAMPED non-negative ints (0 when that gate is absent or met;
  officer ranks have no streak gate) and `hasEta == (days != null)`. With an ETA, `weeks` when `weeksOut * 7 >=
  ceil(streakOut * 1.75)` else `streak_days` (both-met cannot occur with an ETA); without one, the first of
  `otherGatesOpen` in the order `total_workouts`, `deployments`, `gap`, `completion`, else null (nothing binds)
  [A10-F9]. Fixture rows: weeks met / streak open, streak met / weeks open, a tie (weeks; `>=` -> `>` reddens it), an
  officer rank, capped with streak open (`weeks`) [A11-F5, F6].
- `inputsNotReadyReasonOf(String? skipReason)`: `stamp_absent -> stamp_absent`, `restore_unsettled_no_last_workout ->
  restore_unsettled`, null -> null. The skip telemetry string and its pin are unchanged; stamp_absent outranks (as
  `rankEvaluationInputs` already orders them) [A10-F5].

**RankService (`rank_service.dart`).**
- `_unmetGates(String code, _EvalState s, {bool firstOnly = false, Map<String, RankGate>? gates})`, names `weeks`,
  `streak`, `total_workouts`, `deployments`, `gap`, `completion` (completion last; `weeks` once when both week checks
  fail; an unknown code -> `['unknown_rank']`). `_qualifies` = `_unmetGates(firstOnly: true).isEmpty` (`testQualify` and
  its callers are the golden). `_EvalState` gains `double Function(int window)? completionRateProvider`.
  `@visibleForTesting testUnmetGates(..., {completionRateProvider, firstOnly, gates})`; `gates` defaults to
  `kRankGates`, so the `total_workouts` clause (no real gate sets it) is tested on a synthetic gate table [A10-F8], with
  synthetic rows where `entry.minWeeks` is above, and below, `gate.minWeeksSinceSignup` (a mutant dropping either week
  check reddens one) [A11-F8]. `requirements.weeks` in the snapshot is `gate.minWeeksSinceSignup`, the value the ETA uses.
  Completion precedence: `completionRateProvider`, else `completionRateOverride` (the existing `testQualify` seam), else
  the repo; the `firstOnly` counter test sets ONLY the provider and asserts 0 calls (`firstOnly: true`, weeks failing)
  AND 1 call (`firstOnly: false`, weeks failing) [A11-F7]; a second test sets BOTH provider and override to different
  values and asserts the provider wins [A12-F3]. A throw from the completion read is caught ONLY on the view's path:
  `_unmetGates(..., {bool catchCompletion = false})`, which only `nextRankView` sets; then `completion` is listed as
  open (unknown) with `recordNonFatal`, and the view never fails on it, as the chip never reads it [A11-F3]. The
  promotion walk (`_qualifies`) keeps propagating the throw to `evaluateAndPromote`'s catch, so it writes nothing, as
  today [A12-F1]. Tests: a throwing provider gives `completion` in `other_gates_open` and the chip's days; a throwing
  provider through `testQualifiedRankCode` still throws (mutant: `catchCompletion` defaulting to true).
  `otherGatesOpen` is computed with `firstOnly: false`: an MCPO row with a gap over 14 and low completion gives
  `['gap', 'completion']` (mutant: `firstOnly: true`) [A12-F3]. Filtering `weeks` out of `otherGatesOpen` is sound
  because `entry.minWeeks == gate.minWeeksSinceSignup` on every rung (the ladder fixture asserts it); `nextRankView`
  asserts it in debug [A12-F7].
- `rankEvaluationInputs` gains `int? streakDays` (null = `repo.currentStreak()`, today's read) and returns `int?
  viewWeeks`: null iff the service days are null (stamp AND `createdAt` unreadable), else `days ~/ 7`; the walk state
  keeps its int (0 when null), and the ETA uses the walk int [A10-F4, A11-F1]. `viewWeeks` feeds only
  `current_state.weeks` (null = "weeks unknown", a caveat beside the chip's number).
- `int totalWorkoutsDone()`: the one read of `progress['total_workouts_done']` FOR THE RANK KEYS and the rank rule
  (`rank_service.dart:455`; the snapshot's top-level `total_workouts_done`, `:184` / `:196`, stays its own read), tolerant:
  `v is num ? v.toInt() : 0`, and a progress read that throws gives 0 (never a throw out of `buildAiContext`)
  [A12-F2]. `rankEvaluationInputs` calls it (the promotion rule and the chip move together), and so does the snapshot's
  `current_rank.total_workouts` in every state, top rank and read_failed included; the `wlog_` count in
  `_getCurrentRankFromLadder` goes [A11-F2]. Tests: `wlog_` count 5, `total_workouts_done` 12 -> both
  `current_rank.total_workouts` and `next_rank.current_state.workouts` read 12; a stored `12.0` reads 12 and `'x'`
  reads 0.
- `NextRankView nextRankView({int? streakDays})`, a `sealed class NextRankView` with three named final subclasses
  (`NextRankTop`, `NextRankFailed`, `NextRankReady`; `sdk: ^3.11.1`, precedent `lib/core/services/result.dart:10`): top
  (no next rank), failed, and ready(entry, daysUntilEligible, daysCapped, otherGatesOpen, weeks (int?),
  streak, totalWorkouts (progress `total_workouts_done`), deployments (progress `deployments_complete`),
  bindingConstraint, inputsNotReady, inputsNotReadyReason)`. ONE `rankEvaluationInputs` call (restore marker read for
  real); the current code read inside the same try (never through `getCurrentRank`, which swallows into SD2); any
  throw -> `recordNonFatal` + failed [A10-F3]. An unknown or null stored code is read as SD2, as the chip does.
  `otherGatesOpen` = the next rank's unmet list (`firstOnly: false`, the one completion read) minus `weeks` and `streak`.
  A `@visibleForTesting` read hook forces the throw in tests and is reset in `tearDown`.
- The chip (`getNextRank`) is unchanged in behaviour (it calls `nextRankEta`).

**Snapshot (`ai_snapshot_builder.dart`).** `buildAiContext` calls `nextRankView(streakDays: <the walked streak,
:112-114>)` ONCE and writes both keys from it; `_getNextRankFromLadder`'s `wlog_` count, `data_window_days / 7` and
deployments 0 go, and so does its second run inside `_getEtaNextPromotion`. `eta_next_promotion` joins `trimKeepKeys`
(`ai_snapshot_builder.dart:338-366`); any never-drop comment that lists the rank keys is found at build and names it
[A11-F10].

**Key lists (exact) [A11-F4].** `eta_next_promotion` = `{other_gates_open, days_until_eligible, days_capped,
inputs_not_ready, inputs_not_ready_reason}`; the old `{at_current_cadence, at_plan_cadence}` keys go (the builder,
`snapshot_contract.yaml:477-492`, `snapshot_keys_test.dart:21-22` and `:625-720`; `ai_coach_repository.dart:337-338`
holds only `null` defaults for the two top keys and is unchanged) [A12-F5]. `next_rank` = `{code, display,
requirements, current_state: {workouts, weeks}, remaining, other_gates_open, days_until_eligible, days_capped,
binding_constraint, inputs_not_ready, inputs_not_ready_reason}`. `requirements` and `remaining` carry exactly the keys
whose gate is non-null (`workouts` for `totalWorkoutsAtLeast`, `streak_days`, `weeks`, `deployments`; as the old builder
does), `remaining.deployments` from `progress['deployments_complete']`. Pinned rows: PO (`streak_days`, `weeks`,
`deployments`) and SubLt (`weeks` only) [A12-F4].
`current_rank` keeps its keys; `total_workouts` from `totalWorkoutsDone()`.

**Key / state table (normative).** "—" = key absent.

| key | normal | stamp_absent | restore_unsettled | read_failed | top rank | every gate met | weeks unknown | capped |
|---|---|---|---|---|---|---|---|---|
| `next_rank` / `eta_next_promotion` map | map | map | map | `{inputs_not_ready: true, inputs_not_ready_reason: read_failed}` only (both keys) | null (both keys) | map | map | map |
| `next_rank.code`, `display`, `requirements` | entry | entry | entry | — | — | entry | entry | entry |
| `next_rank.current_state` `{workouts, weeks}` | ints | ints (`createdAt` weeks, as the chip) | ints | — | — | ints | weeks null | ints |
| `next_rank.remaining` (required - current, >= 0; streak from the walked streak) | all | all | all | — | — | all 0 | all (`weeks` = the full gate, as the chip) | all |
| `days_until_eligible` (both maps) | an int below 365 | the chip's number | the chip's number | — | — | null | the chip's number (weeks 0) | 365 |
| `days_capped` (both maps) | false | as computed | as computed | — | — | false | false | true |
| `other_gates_open` (FIRST key of the ETA map; also in `next_rank`) | names | names | names | — | — | `[]` | names | names |
| `binding_constraint` (`next_rank` only) | weeks / streak_days | per rule | per rule | — | — | null | per rule | weeks |
| `inputs_not_ready` (both maps) | false | true | true | true | — | false | true (stamp_absent) | false |
| `current_rank.total_workouts` | `totalWorkoutsDone()` | same | same | same | same | same | same | same |
| `inputs_not_ready_reason` (both maps) | null | stamp_absent | restore_unsettled | read_failed | — | null | as the skip | null |

`inputs_not_ready` means "the app's promotion write guard holds" (`shouldSkipRankWrite`), not "the restore is
unsettled": an unsettled restore WITH a last workout is `false` [A10-F5]. The 4b-ii-b manual reads `inputs_not_ready`
FIRST (true: numbers provisional, call no rank eligible); then null days with an empty `other_gates_open` means every
gate is met; a non-empty list means not eligible whatever the number; `days_capped` means "more than a year" [A10-F9].

**Tests (each with its mutant; apply, `grep -c`, run, restore).**
- Fixtures in `_shared/testdata/`: `rank_ladder_fixture.json` (every `RankGate` field, the `LADDER` ordinal / code /
  `minWeeks`; asserts `entry.minWeeks == gate.minWeeksSinceSignup`; TS `rank_rules_test.ts` reads it against `GATES`;
  `server_client_parity_test.dart` deleted), `rank_eta_fixture.json` (days, capped, binding, weeks null rows),
  `rank_unmet_gates_fixture.json` (integer or null weeks only; synthetic-gate rows for `total_workouts`; non-finite
  weeks stay TS-only in `rank_rules_test.ts:42-46`) [A10-F8]. Read by `server_rank_rules_parity_test.dart`. Mutants: one
  comparison per clause; `>` vs `>=` on the cap is equivalent by construction (stated, the identity pinned instead).
- `firstOnly`: counter in the provider closure, 0 calls when weeks fail with `firstOnly: true`, 1 with `false`; mutant
  `firstOnly` ignored.
- Streak hand-off [A10-F7]: Hive streak 0, hand-off 9 -> `remaining.streak_days == required - 9`; mutant: the parameter
  ignored. Property grid `nextRankView().daysUntilEligible == getNextRank()?.daysUntilEligible` over weeks x streak via
  a `@visibleForTesting` streak override on `_readEvaluationState`, every stamp state included.
- Every table column has a snapshot test, including `failed()` via the read hook (non-null pair) and top rank (null).
- Trimmer: ETA map >= 60 characters among mid-size decoys, a tiny budget, every ETA key asserted; mutant: the keep
  entry removed (if equivalent, stated and presence-pinned).
- A helper `test/helpers/rank_inputs_ready.dart` `settleRankInputs({String? stamp})` sets the uid resolver, the restore
  marker and the stamp, and tears them down (`debugSetRestoreSettledUserIdForTest` alone does not settle it,
  `sync_service.dart:1972-1976`) [A10-F6]. Only tests asserting `next_rank`, `eta_next_promotion`, full-map equality or
  size use it or assert the not-ready pair; the list is derived at build from those assertions, not every
  `buildAiContext` user.
- Re-run and update as needed: `snapshot_keys_test.dart` (453-482 reseeded with `total_workouts_done`, 507-590,
  625-720), `coach_snapshot_schedule_as_shown_behavioral_test.dart:388-401` (7500: measure the officer worst case and
  state the headroom), `server_text_snapshot_paths_test.dart` (8500 and word check (c): `current_rank.total_workouts`
  stays a key), `ai_snapshot_budget_trim_test.dart`, `coach_snapshot_trim_test.dart`,
  `rank_evaluation_inputs_behavioral_test.dart`, `rank_card_eta_test.dart`, and the three expected-unchanged pins.
- Docs: `snapshot_contract.yaml` notes and `writer_line`s, the `check_hive_map_field_drift.dart` allowlist, the
  `server_rank_rules` registry readers, `coach-parity-l3b.closure.yaml` (L3B-RANK-KEYS closed; L3B-CADENCE
  `upstream_blocked`, `reopen_when: 4f`; counts 17 -> 18), `docs/naming_conventions.md`. Cites re-derived at build
  (`rankEvaluationInputs` stores weeks at `:476`, not `:526-533`) [A10-F10].

**Diagnose statements.** Until 4b-ii-b lands, the manual (`captain_manual.ts:249-253`) still asks for cadence ETAs the
snapshot no longer carries and has no line for the new keys: accepted pre-launch, `reopen_when: store launch`. The two
workout counts (`total_workouts_done` in the snapshot's two rank keys, distinct log days in the 4b-ii-b tool) are named.
One difference from the chip, by design and stated [A11-F9]: when the profile read THROWS, the chip shows its SD2
fallback rung (`getCurrentRank` swallows the error) while the coach is told `read_failed`; the coach must not quote a
rung the app could not read. In every other state the two show the same number.

**Round 11 (seat A11: 2 P1, 6 P2, 2 P3) is folded above in place** (A11-F1 weeks unknown = the chip's walk int; F2
`totalWorkoutsDone()`; F3 the completion throw; F4 the exact key lists; F5 clamped binding inputs; F6 the null
meanings; F7 seam precedence; F8 synthetic week rows; F9 the read_failed statement; F10 cites; F11 the hook reset,
the sealed subclasses, the 366 mutant).

**Round 12 (seat A12): CONVERGED** (no P0 / P1; P2 folds A12-F1..F4 and P3 F5..F7 above). Rounds 11 and 12 are the two converging rounds on this spec (CLAUDE.md 4.12.1). **Next:** build. 4b-ii-b's rounds start once 4b-ii-a is
merged.

---

### 4b-ii-b normative spec, round 18 (2026-12-02). Round 17's consolidation (rounds 13-16, every fold applied in place, one design change: the tool no longer computes the next rank's time or binding constraint) with round 17's folds (seat S 1-10, seat M 1-6) applied in place, and one more removal: the tool's `cadence` block (no rank time uses it now; it was a second copy of `snapshot.cadence` counted differently). It REPLACES every earlier 4b-ii-b text (S-F*, S8, the r13-r17 drafts and their fold blocks).

Rounds 13 to 18 reviewed this piece (two seats each; rounds 17 and 18 found no P0 or P1, so it converged with the round-18 folds below). It REPLACES every earlier 4b-ii-b bullet (S-F*, S8, the earlier drafts); where they differ, this wins. Diagnose `4b2b9e`.

**Design change (round 16 seat S Finding 7; feedback "remove the mechanism when rounds chase its symptoms").** Rounds 13-16 spent about half their folds keeping the tool's own copy of the next rank's days / binding constraint / open gates equal to the snapshot's (streak freshness for the ETA, an independence test, `eta_unavailable`, `binding_unavailable`, a next-rank completion flag, the binding call with a hasEta derivation written a third time, and a list of stated differences). The snapshot already carries the chip's own number (`eta_next_promotion`, 4b-ii-a), and the manual already says the snapshot wins. So: **the coach's next-rank time, open gates and binding constraint come ONLY from the snapshot**; `getPromotionStatus` returns the ladder with each rung's gates and the user's own current values, and names the next rank without a time. `_shared/rank_eta.ts` is not built. R4's "per-rung cadence ETAs" are removed outright rather than replaced.

**What 4b-ii-a shipped (the app side).** The snapshot's `next_rank` = `{code, display, requirements, current_state: {workouts, weeks}, remaining, binding_constraint}` and `eta_next_promotion` = `{other_gates_open, days_until_eligible, days_capped (only when true), inputs_not_ready}` from ONE `RankService.nextRankView`; a read failure sends `{inputs_not_ready: "read_failed"}` as BOTH keys; at the top rank both are null. `inputs_not_ready` is `stamp_absent` / `restore_unsettled` / `read_failed` or null. `current_rank.total_workouts` = `progress.total_workouts_done`; `current_streak_days` is the app's walked streak. Rules: `rank_rules.dart`, `RankService._unmetGates` (`rank_service.dart:617-681`), the gate words `_humanGateText` (`:435-483`, "N-workout streak" at `:441-443`), `_weeksLabel` (`:489-500`). Fixtures `_shared/testdata/rank_{eta,unmet_gates,ladder}_fixture.json`.

**Defects closed.** R4 (`getPromotionStatus`: own streak walk, own gap (longest in a year, not ruling (e)), weeks from `users.created_at` with an invented 28-day fallback, deployments `current_phase - 1`, per-rung cadence ETAs, "10-rung"); R5 (the manual's ladder: "10-RUNG", LS 16 / PO 60 / CPO 100, a "workout-count track" no gate has, no Lt, "highest by EITHER track", the MCPO "52-week active streak", cadence ETA lines naming `snapshot.cadence`, a codes line without Lt); the RANK-AWARE ADDRESS block (`captain_manual.ts:71-75` vs `ceremony_text.ts` `RANK_ADDRESS`); the routing line `:434-435` "full ladder + ETA scenarios"; SECTION 2's "200 workouts" readable as a rank promise; the `:84` example tying LS to Phase I; `proactive-coach-promotion/congrats.ts:50-54` (a streak-weeks cause no gate uses, and "the next rank is already waiting" at Capt).

#### 1. New `_shared` modules
`rank_engine.ts` is NOT edited (its importers change only where they import a new module; build checklist). No new module imports `parity_text_legacy.ts`.
- **`_shared/rank_gates.ts`** (imports `LADDER`, `GATES`): `unmetGates(code, s, {firstOnly?, gates?})`, `s = {weeksSinceSignup, streakDays, totalWorkouts, deploymentsComplete, daysSinceLastWorkout: number | null | undefined, completionRate: (window) => number | null | undefined}`. Names and order as Dart `_unmetGates` (rung weeks, `streak`, `total_workouts`, gate weeks, `deployments`, `gap`, `completion`; `weeks` once; unknown code `['unknown_rank']`). A gate field counts as set only when `!= null` (a fixture `null` is unset). Weeks not a finite number (`typeof !== "number" || !Number.isFinite`) -> `weeks` open (as `qualifies` returns false). NaN in the other comparisons passes, as `qualifies`. Completion `null` -> open (in `qualifies` too: `null < 0.8` is true); `undefined` passes (as `qualifies`). Test `_shared/rank_gates_test.ts`: every `rank_unmet_gates_fixture.json` row, `firstOnly` both ways, the synthetic table; rows for NaN streak / workouts / deployments / gap, gap undefined, completion -1 / NaN / null / undefined, weeks NaN / string / null; the equivalence `qualifies(code, s) === (unmetGates(code, s).length === 0)` over a grid including every one of those; mutants one per clause.
- **`_shared/streak_fresh_read.ts`**: `freshnessCandidate(entry: {userId, streak, last: unknown}, todayIST) -> string | null` (`last` is the raw `user_progress.last_workout_date` value; the cron wrapper maps its `lastWorkoutDate` to `last`; returns the normalised key: `slice(0, 10)`, `DATE_KEY`, `>= floorKey` (the 56-day floor), `<= todayIST`; else null) and `loadStreakFreshness(db, entries: [{userId, streak, last}], todayIST, {label, retryDelayMs?})` (`retryDelayMs` is handed to BOTH `loadScheduleRequests` and `loadDayVetoes`; absent = their default 2,000 ms, which the cron keeps) -> `{states: Map<userId, 'fresh' | 'stale' | 'unknown'>, asked, scheduleFailed, vetoAsked, vetoFailed}`. It takes candidate entries (callers filter with `freshnessCandidate`), sorts them by `last` before chunking (`fromIST: chunk[0].last` depends on it), and holds the schedule / veto / `streakIsCurrent` part of `freshStreaks` (`evaluate-rank-promotions/index.ts:157-211`) verbatim: a schedule failure -> every asked user `unknown`; a user in the veto `failedUsers` -> `unknown`. The cron's `freshStreaks` becomes a wrapper: its `MIN_STREAK_GATE` filter, then `freshnessCandidate`, then the module with `label: "evaluate-rank-promotions"`, mapping fresh -> the stored streak, stale / unknown -> absent (0); `asked`, `streak_read`, `streak_fresh` unchanged. Byte-for-byte the same decision; the 26 handler tests (`index_test.ts`) stay green unchanged, and the module gets direct tests (fresh; stale; unknown by schedule failure; unknown by veto failure; the sort; `asked`; `freshnessCandidate` on a malformed, a pre-floor and a future date). `lapse_gap_policy_writer_to_reader_test.dart:49-58` pins in the cron stay put.

#### 2. `getPromotionStatus` (rewrite; `_shared/tools/progress/getPromotionStatus.ts`)
- **Purpose.** "Beyond the immediate next rank" (the manual's routing): the whole ladder, each rung's gates with the user's own current values, and the next rank's NAME. No time estimate, no binding constraint, no open-gates verdict for the next rank (every gate of the next rung carries `met: null`; the snapshot's `next_rank` / `eta_next_promotion` is the one source of those), no cadence.
- **Reads.** Started together: (1) `user_profile` (`current_rank_code, onboarding_completed_at`), (2) `users.created_at`, (3) `user_progress` (`current_streak_days, last_workout_date, deployments_complete, total_workouts_done`) CHAINED to the freshness read for this one user (`freshnessCandidate`; no `MIN_STREAK_GATE`; `loadStreakFreshness(..., {label: "getPromotionStatus", retryDelayMs: 300})`), (4) the all-time paged `workout_logs` dates (the existing read; `distinct_workout_days` only; the 365-day read, the inline walks, `recent28Dates` and the `days_per_week` select removed). (5) Completion starts after the profile read resolves (it needs the rank) and only when it resolved without error: ONE `loadCompletionInputs(sb, [userId], todayIST, 104, {retryDelayMs: 300})` below Capt, skipped at Capt. The freshness read likewise starts only when the progress read resolved without error. All branches are awaited with `Promise.allSettled`; the first required-read error (profile, users, progress, workout_logs) is rethrown AFTER every started branch settles (the tool loop narrates it). Soft deadlines inside the tool's 4,000 ms budget through `withDeadline(promise, ms, fallback)`, which clears its own timer in `finally`: completion 2,500 ms from the start -> unavailable; freshness the earlier of 3,000 ms from the start and 2,500 ms after the progress read -> `unknown`. A deadline-abandoned read keeps running in the background (read-only; accepted, stated); only the tool's own timers are guaranteed cleared. One optional `ToolContext.softDeadlineMs?: {completion?, freshness?}` lets tests shrink them; `now?: Date` joins `ToolContext` (default `new Date()`), `todayIST = istDateStr(now)`. Deadline tests use a NEVER-resolving `rpc`; an erroring `rpc` is tested with the deadline above the retry delay. `failingSb` in `unit_c_read_hardening_test.ts` gains an `rpc` returning an error (site 12 stays a clean rejection).
- **Completion provider** (exactly the cron's): `(w) => inp.failedUsers.has(userId) || !inp.bounds.has(userId) ? null : completionRateOverWindow(inp.rows.get(userId), inp.bounds.get(userId) ?? null, todayIST, w, lapseGapPolicyOn())` (`rows` is a Map or undefined; never `?? []`). Unavailable (deadline, failed user) -> every completion gate `current: null, met: null` and the rung `completion_unavailable: true`. Tests: a user with bounds and no rows gets a number; `DISABLE_LAPSE_GAP_POLICY=true` gives the cron's rate.
- **Values (the app's own).**
  - code: `LADDER.some(r => r.code === c) ? c : "SD2"`.
  - weeks: readable stamp = `parseStampMs(stamp) !== null`; a present but unreadable stamp is treated as ABSENT (the app's `rankStampOf(stamp) ?? createdAt`; deliberately NOT the cron's "not eligible"), so `weeks = rankServiceWeeksOf(readable ? stamp : null, users.created_at, now.getTime())`; neither base readable -> 0 (the app walk's 0). `stamp_readable: false` is returned when the stamp is absent or unreadable. Test with a zoneless stamp.
  - gap: `daysSinceLastWorkoutIst(last_workout_date, todayIST)` (null passes; the MCPO gate reads this cloud value, not `plan_status.days_since_last_workout`).
  - deployments: `deployments_complete ?? 0`. total workouts: `total_workouts_done` (finite number -> `Math.trunc`, else 0; the app's `totalWorkoutsDone()`); `distinct_workout_days` is shown only as itself.
  - streak: `streak_confirmed` = fresh -> true, stale -> false, unknown -> null; a stored 0 or null with no `last_workout_date` is a confirmed 0 with no read; an entry `freshnessCandidate` rejects is `stale` with no read. `streak_days` = the stored value ONLY when confirmed, else null, with `streak_stored: n` beside it. The `streakDays` input to `unmetGates` is the stored value when confirmed, else 0 (the streak gate's result is overridden to null anyway).
- **Shape.** Top level `{current_rank_code, current_rank_display, current_rank_address, distinct_workout_days, total_workouts, weeks_since_signup, stamp_readable, streak_days, streak_stored?, streak_confirmed, days_since_last_workout, deployments_complete, next_rank, ladder, profile_missing?}` (no `cadence`; the old `cadence` / `actual_4w` / `plan_target` output is removed, with its pins). `next_rank` = `{code, display, address}` or null at the top. Every tool field is an UNQUOTED object key in the source (the words test's `tool_field` check).
- **`ladder[]`** per rung: `{code, display, address, ordinal, is_terminal, achieved, completion_unavailable?, gates: [{gate, current, required, met}]}`. Gates are the rung's set gates in display order (`streak`, `total_workouts`, `weeks`, `deployments`, `gap`, `completion`; display only, `unmetGates` keeps the Dart order), `weeks` listed once and only when its required value > 0, `required = max(entry.minWeeks, gate.minWeeksSinceSignup)`; `streak` required in workouts; `gap` required 14 (a maximum); `completion` `current` / `required` fractions 0-1 plus `window_weeks`. For the rung the tool names as `next_rank`, every gate carries `met: null` (`current` and `required` stay: the user's value and the rung's rule, not a verdict). For an unachieved rung beyond it `met` = not in `unmetGates(code, s)`, overridden to null for `streak` while not confirmed (`current` null too) and for `completion` while unavailable. For an achieved rung every gate is `met: null, current: null` (`unmetGates` not consulted).
- `scenario_cadence` stays in the schema (structural golden) and is ignored; its text says rank times do not depend on cadence.
- **Stated differences from the app** (diagnose and manual): the cloud copies (rank code, deployments, gap, stamp, stored streak, total workouts) can trail the device by one sync (a "confirmed 0" for a first workout not yet synced) OR lead it (the nightly cron writes the cloud rank first; the device learns it at its next restore), so the tool's `current_rank_code` and `next_rank.code` can differ from the snapshot's; `streak_confirmed: true` passed `streakIsCurrent`, quieter than the app, with two named residuals (the week-credit cutoff; a workout before the restore settled; `streak_fresh.ts:25-33`); completion is read from cloud week rows and can trail the app's local box by a day; with no readable stamp the tool counts weeks from `users.created_at` (larger, so louder) where the app does not promote at all; the congrats push's session count is `total_workouts_done` while the ceremony's is the cron's distinct workout days. (The tool's old `actual_4w`, distinct days against the snapshot's log rows, is removed; L3B-CADENCE stays about the snapshot's own cadence and is unchanged.) The manual's rule: where the tool and the snapshot disagree, the snapshot wins.
- **Tests** (`_shared/tools/__tests__/getPromotionStatus_test.ts`): `fake_sb.ts` gains an `rpc` hook returning a thenable with `.limit(n)`, success / error / never-resolving per rpc, success returning `[]` for `p_offset > 0`; the file's local wrapper forwards `rpc` (and `.not`). Cases: a new user (SD2, next SD1, no time field and no `cadence` anywhere in the output); the next rung's gates all `met: null` while a rung beyond it carries real `met` values; freshness with an erroring `rpc` and the deadline above 300 ms -> retried once after 300 ms, `streak_confirmed` from the retry; a profile-read error -> no completion read started, the error rethrown; a progress-read error -> no freshness read started; stale streak -> `streak_days` null, `streak_stored`, streak gate `met: null`; confirmed streak; completion never resolving -> the rest inside 4,000 ms with `completion_unavailable`; schedule and veto reads never resolving -> `streak_confirmed: null` inside budget; stored 20 with last 80 days ago -> `streak_confirmed: false`, no rpc call; weeks from the stamp, from created_at when absent or unreadable (zoneless) with `stamp_readable: false`; gap 14 / 15 at 18:30 UTC (a 2031 clock); deployments and total workouts from the columns; a synthetic `totalWorkoutsAtLeast` gate follows `total_workouts_done`; Capt -> no completion read, `next_rank` null; an unknown code -> SD2; an achieved rung -> every `met` null; per-rung gates against the fixture; no tool timer left pending after a normal call. Pins renamed `total_workouts` -> `distinct_workout_days` where they mean log days (M34, M54, "NULL-date row", "another user's"); the "28 days" / cadence pins are removed with the output they pinned; M54's name and M56b's comment re-derived; site 12 keeps rejecting. Measured at build (counts and wall time only, no ids in the repo): the 104-week read's call count for the largest live user from a SQL row count per 70-day slice (calls = the sum over the 11 slices of (0 rows -> 1; r rows -> ceil(r / 1000) + 1, the empty page that ends the loop) + 1 bounds call; round trips run 4 at a time); the wall time is read later from the first live call's `latency_ms` in `ai_coach_interactions.tool_calls` (founder device check). If 2,500 ms proves too short, the completion gate is unavailable more often (quiet direction, stated); no fallback window.

#### 3. The manual (`_shared/captain_manual.ts`) and the tool text
- **Pairs after this half: 15 manual pairs** (`parity_text_rules_test.ts:83`: 9 -> 15) **and 19 tool texts** (`:227`: 17 -> 19). Every `new` carries its own leading and trailing newlines so removing it restores the original bytes; each `old` is the original span verbatim, moved into `PARITY_MANUAL_OLD` (`parity_text_legacy.ts`; header gains "the SECTION 4 / `:71-75` / `:84` / `:434-435` entries are unchanged since 3d-iii, proven by the same golden"):
  - `rankLadder`: `old` from the `\n` before "10-RUNG" (`:222-223`) through the `Stand to."` line (`:245`) with its newline; there is no separate MCPO pair. The `NEVER frame as: "MCPO is gone forever."...` line (`:247`) stays in both states, outside every pair.
  - `rankQuestionsCeremony`: `old` from "When user asks promotion questions:" (`:249`) through the codes line (`:290`); the new text keeps the "PROMOTION CEREMONY FORMAT:" heading and the ceremony intro sentence (`ai_coach_interactions` / `promotion_ceremony` / `ceremony_text`).
  - `rankAddress` (`:71-75`), `promotionRouting` (`:434-435`), `phaseExample` (`:84`), `contractNotRank` (a pure addition: `new = "\n" + S + "\n"` inserted right after the `We rebuild."\n` line `:114` and before `\nWHY-NOW`, `old = ""`).
  - No new text contains the literal "SECTION 4" (the plan-status slices cut on it).
- **`rankLadderManual(ladder, gates, displayFor)`** and every helper it calls are FUNCTION DECLARATIONS (or sit above `PARITY_MANUAL_NEW`, which evaluates at import; a throw boot-breaks ai-proxy and weekly-report); any lookup table is built inside the function. It opens: "One ladder, earned in order. Every gate of a rung must hold, and weeks of service always count. No rung is skipped and a rank is never taken back." Then 11 rungs in words: "an N-workout streak (rest days and a used freeze do not break it)"; "N weeks of service" ("1 week" singular; weeks >= 104 add the years exactly as `_weeksLabel`: whole "(2 years)", else one decimal "(2.5 years)"); "N deployments completed (a deployment is a finished training phase)"; "N total workouts" (when `totalWorkoutsAtLeast` is set); "the last workout no more than 14 days ago" (from `maxGapDays`); "N% completion over the last W weeks" (`Math.round(min * 100)`, window `?? 26`); a rung with no gate and `minWeeks` 0 reads "earned at induction". The MCPO lines come from `GATES.MCPO` (`maxGapDays`, `completionRateMinimum`, `completionRateWindowWeeks`), not typed: "A gap of more than 14 IST days since the last workout blocks MCPO while it lasts; training again clears that gate, but 80% completion over the last 12 weeks must also hold, so a long break can take weeks to recover from. Nothing is lost; no rank is ever taken back." A rung code and a week count are always separated by words (the `2\s*[-–]\s*12`, `II-XII`, `48[- ]week` bans; grep the source and the generated text). Tests: the passage equals the expected text (literals for SD2, SD1, SubLt (104), Lt (130), PO (deployments), MCPO); a mutated CLONE of `GATES` changes the passage and the MCPO lines; an unknown `RankGate` key throws in the test.
- **Rank questions (the new `rankQuestionsCeremony` lines).** Reading order: (0) no snapshot to read (a report, a trimmed context) or either key absent = the next rank is unknown here: say nothing about it, never "top rank"; where tools exist call getPromotionStatus for the ladder; (1) both keys PRESENT and null, with `snapshot.current_rank.code` Capt = top rank; (2) `next_rank` an object and `eta_next_promotion` an object with no `inputs_not_ready` key = an older app build: name the next rank only (`snapshot.next_rank.code` / `display`), quote no `current_state`, `requirements`, `remaining` or `binding_constraint`, and ignore `eta_next_promotion.at_current_cadence` and `at_plan_cadence` (an older build's day counts, not the app's rule); this build has no time source: say the time cannot be given and quote the ladder gates from getPromotionStatus; (3) `inputs_not_ready` `"read_failed"` = no rank numbers were sent: say the next rank cannot be seen right now; any other non-null value = the numbers are provisional, call no rank due; (4) otherwise `days_until_eligible` (null with an empty `other_gates_open`: every gate holds, the app promotes at its next check; non-empty `other_gates_open`: not eligible whatever the number; `days_capped`: more than a year); `binding_constraint` names what holds it back (null = nothing binds), glossed: `weeks`, `streak_days` (the tool's gate `streak`), `total_workouts`, `deployments`, `gap`, `completion`; `other_gates_open` never holds `weeks` or `streak`. **The next rank's time, open gates and binding constraint come only from the snapshot**; the tool's `met` for the next rung is always null, and no time is ever derived from the tool's gates for it (quote `days_until_eligible` only). getPromotionStatus answers questions about the ladder beyond the next rank: for such a rung give each gate's requirement, the user's current value and the gap in the gate's own unit (weeks of service, deployments, workouts), and say plainly that the app gives a time only for the next rank; never turn gates into a date, a number of days or a pace; streak and completion cannot be forecast, say so. For the tool: `stamp_readable` false -> `weeks_since_signup` and every weeks gate are provisional (counted from the account's creation; the app does not promote without the stamp): say "about", never that the weeks gate is met; a non-null `snapshot.eta_next_promotion.inputs_not_ready` makes every `met` the tool returns provisional too; `streak_confirmed` not true -> never quote `streak_stored` or a streak gate's `current`, quote `snapshot.current_streak_days`; `met: null` = unknown, not failed; `completion_unavailable` -> say it could not be read; completion is a fraction 0-1; an achieved rung's gates are what the rung asked, not a re-check; `profile_missing` -> answer from the snapshot; where the tool and the snapshot disagree, the snapshot wins; `snapshot.current_rank.total_workouts` is the lifetime count, the tool's `distinct_workout_days` counts days. Tool fields are named as bare words, never `<snapshot-top-key>.<field>`.
- **Ceremony examples** from `formatPromotionCeremony` with STATED inputs (`newRankAddress = rankAddressFor(newCode)`, `oldRankAddress = rankAddressFor(oldCode)`, `newRankDisplay = rankDisplayFor(newCode)`, `weeksHeld` = the new rung's gate weeks except SD2->SD1 which uses 2, a fixed session count) for SD2->SD1, SD1->LS (keeps "Address change: Sailor"), PO->CPO, CPO->MCPO, MCPO->SubLt (the officer-crossing branch), SubLt->Lt (the no-address-change branch), Lt->LtCdr ("contract is met"), LtCdr->Cdr, Cdr->Capt (9); the test pins each as a LITERAL; a line: "The numbers in these examples are illustrative, never thresholds. The ceremony's 'contract is met' is the app's wording at Lieutenant Commander; the 200-workout promise is separate (SECTION 2) and is never quoted as the gate." Then "After a promotion ceremony, all subsequent messages use the new address." and the codes line from `LADDER`.
- **Other new texts.** `rankAddress`: groups codes by identical `rankAddressFor` address, "or rank" kept. `promotionRouting`: "Call getPromotionStatus (the full ladder with each rung's gates and your current values; the next rank's time is in the snapshot)". `contractNotRank` S: "The 200 workouts are the contract's promise about the plan, not a rank gate: never say reaching 200 workouts promotes the user; ranks follow the ladder gates." `phaseExample`: `- CEREMONIAL (rare) — promotions, milestones. "Phase I complete. Carry on."`.
- **Tool text:** `getPromotionStatus.description` (`new` = the WHOLE new description: the full ladder with each rung's gates and the user's current values, the next rank's name, no time estimate, the snapshot carries the next rank's time; dropping the "pace" and "plan cadence" examples and "10-rung"; `old` = the whole current string at `getPromotionStatus.ts:406`) and `getPromotionStatus.scenarioCadence` (path `scenario_cadence`).
- **Tests.** A banned-phrase test over every served ON variant of the manual and the tool description: none contains "ETA scenarios", "10-RUNG", "EITHER track", `Petty Officer" or rank`, `eta_at_`, `approx_date`, "Provide ETA", or `snapshot.cadence`; `captain_manual_limits_test.ts` bans re-run; the literal `SECTION 4` heading and its two pins (`captain_manual_plan_status_test.ts:52`, `lapse_gap_policy_behavioral_test.dart`) unchanged (re-derive the Dart cite); a literal pin on the beyond-the-next-rank line and on reading step (0). A pair-containment test: for every ordered pair (p, q), p != q, and every NON-EMPTY s in {q.new, q.old}, neither p.new nor p.old contains s. The count pins move (15, 19). Only `capture_on_3d_iii_golden.ts` is rerun; the pre-3d-iii and pre-3d-v OFF goldens stay byte-for-byte green through the pairs. `server_text_words.json`: keep `ai_coach_interactions` / `promotion_ceremony` / `ceremony_text`; delete `max_gap`; add only non-key snake_case words the new literals use (`days_capped`, `stamp_absent`, `restore_unsettled`, `read_failed`, `at_current_cadence`, `at_plan_cadence` with the reason "keys an older app build sends" (backed by the reading-step (2) literal), `deployments_complete` (db), `streak_stored`, `stamp_readable` (named in the manual's tool lines), `stamp_readable` and each other new tool field (tool_field), `last_workout_date` only if the fixture snapshot lacks it); the build runs check (c) once and adds or deletes entries by its unknown-word and stale lists. The paths test's fixture-health check asserts `next_rank` is a Map with `binding_constraint`, `requirements.streak_days`, and `eta_next_promotion.inputs_not_ready` present. `days_capped` is a bare word in the text. Every `snapshot.<path>` the lines name resolves.
- **OFF** restores text, not output shapes (the OFF manual promises ETAs the tool no longer returns): stated and accepted under founder ruling (c) (one rule; the old shape was the defect), removal OI-552.

#### 4. `congrats.ts` (`proactive-coach-promotion`, the push the `rank_promotions` trigger sends)
The three variants name the rank and the session count as a record, never a cause ("a W-week streak got you here", "W weeks of showing up don't lie", "W-week streak ... earned it" go), and make no next-rank promise ("the next rank is already waiting", "the next promotion takes care of itself" go: Capt is terminal and pushes too). The `weeks` argument, `CongratsContext.current_streak_weeks` and its select in `proactive-coach-promotion/index.ts` go. `index_test.ts:11-33` pins rewritten as new literals, plus a Capt case.

#### 5. Registry, naming, docs
Re-derive per commit from anchors (map every cite of every diffed file through the hunks): the `sot_registry.yaml` rows for `freshStreaks` (moved: `streak_fresh_read.ts` + the cron wrapper), `getPromotionStatus.ts` (fix the "cadence via recent28Dates" note), both `captain_manual.ts` rows, `proactive-coach-promotion/index.ts` (the floor guard `104-107` shifts); a new concept row `rank_gates` (the TS twin of `_unmetGates`, `behavioral_test_path` `_shared/rank_gates_test.ts`). `_shared/tools/registry.ts:59` comment -> `rank ladder with each rung's gates` (grep `test/` for the old literal first). `naming_conventions.md`: the `freshStreaks` row, plus `loadStreakFreshness`, `freshnessCandidate`, `streak_confirmed`, `streak_stored`, `stamp_readable`, `distinct_workout_days`, `profile_missing`, `completion_unavailable`. `supabase/functions/CLAUDE.md` `server_rank_rules` row. Diagnose: a new id; it names the design change and every stated difference.

#### 6. Deploys (standing authorisation; each `verify_jwt` READ from the live function, never typed; prior version noted for rollback; host-shell `emit_payload.js` / `deploy_via_api.js`, never MCP `deploy_edge_function`; avoid 18:30 UTC +/- 15 min)
`deno check --node-modules-dir=none` on every touched index.ts, every importer of `tools/types.ts`, and the touched test files. Order: `ai-proxy`, `weekly-report`, `ai-media-proxy` (bundle bytes only), `proactive-coach-promotion`; after EACH of these four, an anon-Bearer POST must answer with the module's own 4xx (booted), never a 5xx or a boot error in the function logs (the manual evaluates at import, so a throw boot-breaks ai-proxy and weekly-report); then `evaluate-rank-promotions`: `{dry_run: true}` on the live version for a baseline, deploy, `{dry_run: true}` again, both invoked from SQL with `net.http_post` and the cron's own vault key helper (the key never reaches a shell or a log), responses read from `net._http_response`, every field compared except `request_id` (a difference in `streak_fresh` / `would_promote_by_rank` explained against that interval's workouts; two cron log rows expected). The bundle list is re-derived at build from the import graph. Claude never signs in as a test account: "ask the coach about the next rank; it equals the chip" is a founder device check in the live record. APK window: the new manual names keys only a 4b-ii-a build sends; an older build is handled by the reading order (2).

#### 7. Tier and gates
L (EF + `_shared`), platform by path: gate loop, PR CI, B-pass, record, closure ledger (R4, R5, the ETA lines, the address, routing, contract, example, congrats).

#### Round 18 folds (normative; round 17 and round 18 each found no P0 or P1, so the spec is converged with these applied)
- **R18-S1 `profile_missing`.** `profile_missing: true` when the `user_profile` read returned no row and no error. Then `current_rank_code` SD2 is a default, not a fact: `next_rank` null, `achieved` false for every rung, every gate `met: null` with `current` unchanged, no completion read started. Test: a user with no profile row.
- **R18-S2 `last`.** Each entry's `last` handed to `loadStreakFreshness` is the key `freshnessCandidate` returned, never the raw value; the module does not re-normalise. Test: a raw `2031-06-14T10:00:00` reaches the module only as `2031-06-14`.
- **R18-S3 window.** The completion read's window is `max(completionRateWindowWeeks ?? 26)` over `GATES` (a function, not a literal 104). Test with a cloned `GATES` carrying a 130-week window.
- **R18-S4 / R18-M2 removed-output readers.** Delete the `recent28Dates` export, its import in `getPromotionStatus_test.ts`, its pure tests (the two M43 tests and the IST-boundary test), the four `out.cadence.actual_4w` handler tests and the header comment's cadence claim; delete the `recent28Dates` row in `naming_conventions.md`; `sot_registry.yaml` `nextRankEta` note -> no TS port exists (the server takes the next rank's time from the snapshot); drop the "and by the 4b-ii-b TS port" clause of `rank_eta_fixture.json` `_comment`. The diagnose lists every reader of the old output (handler, description, `scenario_cadence` describe, manual `:252` / `:435`, the test pins, registry `:19501`, `registry.ts:59`, the ON golden).
- **R18-S5 seams.** The `rpc` hook takes a per-call sequence (e.g. `[error, rows]`); `fakeSb` gains `hangTables`; the veto case seeds a user whose last-day row is `planned`. `softDeadlineMs.freshness` is the whole freshness budget (replaces the min of the two) in tests. `now` / `softDeadlineMs` carry the comment "test seams; production never sets them".
- **R18-S6 soft log read.** The all-time `workout_logs` read is soft: an error or truncation gives `distinct_workout_days: null` (never an under-count) and the tool still answers. Required reads: profile, users, progress. M56b asserts null instead of a throw; site 12 (`unit_c_read_hardening_test.ts`) is re-read at build: it stays a rejection if it fails a required read, else it is re-pointed to one.
- **R18-S7.** `freshStreaks` is `evaluate-rank-promotions/index.ts:157-214`.
- **R18-S8 stated differences.** A zoneless stamp (which the app would read, and a `timestamptz` never returns) is treated as absent by the tool; weeks fall back to `public.users.created_at` where the app uses the auth user's `createdAt`; a missing cloud `last_workout_date` passes the gap gate (ruling e). The cron's `totalWorkouts` gate input is distinct log days where the app's is `total_workouts_done`: inert while no rung sets `totalWorkoutsAtLeast`; ledgered `upstream_blocked`, reopen_when a rung sets that gate.
- **R18-M1 banned phrases.** Ban `snapshot.cadence.` (with the dot; `:124` and the `snapshot (cadence, ...` line stay legal) and `PO / CPO / MCPO` in place of `Petty Officer" or rank`.
- **R18-M3 words file.** `stamp_readable`: ONE entry, `tool_field`, file `getPromotionStatus.ts`. `at_current_cadence` / `at_plan_cadence`: a non-value category with the reason. A new tool field already a snapshot key (`total_workouts`, `streak_days`) gets NO entry. Check (c) run once at build.
- **R18-M4 bundle graph.** `ai-media-proxy` changes only through `parity_text_legacy.ts` and does not evaluate the manual at import; its boot check covers that module. `captain_manual.ts` importers: `weekly-report`, `ai_proxy_prompt_parts.ts` (ai-proxy); `tools/registry.ts` only via `tool-loop.ts` (ai-proxy). Re-derived from `deno info` at build.
- **R18-M5 wording = the app's.** `rankLadderManual` words weeks and windows exactly as `_weeksLabel` / `_humanGateText`: an officer rung with weeks >= 104 reads "2 years of service" / "2.5 years of service" (years alone), else "N weeks of service" ("1 week of service"); a completion window >= 104 reads "N years" (`(win / 52).toFixed(0)`), else "N weeks". The literal pins follow.
- **R18-M6.** Reading step (4): where `current_state.weeks` and `requirements.weeks - remaining.weeks` differ, quote `remaining`.

## 4e PRs, volume, adherence and form cues (app + server) [OI-548] — three sub-pieces

Round 3 on 4e found ten design points (no P1), so 4e is split [R3-4e]: **4e-i** the PR flag and every PR reader,
**4e-ii** volume, adherence and weight change, **4e-iii** form cues and the `getExerciseHistory` tier. Each has its
own PR, record and B-pass. Dependencies: `set_rows.ts` (4d), `schedule_day_rows` and the `fake_sb` `rpc` (4a / 4b),
the form-cue columns (4d's backfill migration). Rows whose IST day does not resolve are skipped by every reader
(stated; 4f row).

### Defects
- **E1** stored `is_pr` by weight alone (`workout_write_service.dart:301`, `_rescanPrFor :479-499`, `_rescanAllPrsFor
  :1511-1538`; edits go through `WorkoutWriteService.editLog`, which calls the rescan); `logExercise` flags only its
  own row, so a back-dated log leaves later rows stale.
- **E2** tools filter `is_pr` and report weight-only fields (`getPRTimeline.ts:96`, `getExerciseHistory.ts:103,110`
  with `best_weight_kg` / "stable at 0kg" notes, `getProgressSummary.ts:127`).
- **E3** volume = best weight x total reps (`getExerciseHistory.ts:104-106`, `getProgressSummary.ts:124-126`); the
  app sums weight x reps per set (`workout_write_service.dart:254-255`).
- **E4** `getFormCues` offers breathing the cloud cannot hold; cues unsplit; a partial-name stage after exact and
  alias (stage 1b, OI-507) where the app has exact-then-alias only (`lib/shared/repositories/exercise_repository.dart:51`).
- **E5** `getProgressSummary` adherence has its own rule (`:132-141`) where the app's is `getWorkoutAdherence`
  (`workout_repository.dart:263-283,1248-1259`, `schedule_day_eligibility.dart`); weight change first-to-last in the
  window (`:143-150`) vs the History month anchor (`nutrition_history_views.dart:419-441`).
- **E6** once the flag fires for every type, `future-prediction` (`:73-89`), `pr-detection/message.ts:12-18` and
  `i-see-you-callout/index.ts:262-266` read it as a weight.
- **E7** app snapshot: `_getPRTimelineSummary` (`ai_snapshot_builder.dart:1631-1670`) and `_topLevelRecentPrField`
  (`:1091-1104`) value flagged rows by weight (`recent_pr_*`, printed by `morning-alert/message.ts:21-22,54-57` with no
  recency bound); the `exercise_history` enrichment (`:439-452`) is weight-only.
- **E8** `getExerciseHistory` is PRO (decision 1: free).

### 4e-i The PR flag and its readers
- **App flag (E1):** "this row's `exercisePrValueOfRow` > the best of strictly earlier IST days
  (`exercisePrDayOfRow`), value > 0" in `_rescanPrFor` (takes the row) and `_rescanAllPrsFor`; a log that is not the
  exercise's newest day rescans its later rows; a change of km presence for a cardio exercise
  (`cardioExercisesWithKm`, `exercise_pr_series.dart:30-40`, exercise-wide) rescans ALL its rows through
  `_rescanAllPrsFor` (edit and delete already do, `:1478`, `:1597`) [R3-4e 1]. Tests per type (weight, reps, time,
  km, km arriving on an exercise with older seconds-only rows, back-dated log).
- **One-shot rescan** [R3-4e 6]: the `L2CustomAppendRepairMigrator` pattern (`l2_custom_append_repair_migrator.dart
  :30-55`, called from `heal_after_restore.dart`): a latch, a `SyncFlags` kill switch, withheld until the restore has
  settled; `_rescanAllPrsFor` per exercise; `updated_at_ms` not bumped (the push fingerprint includes `is_pr`, so
  changed rows re-push). Old-build devices keep the old cloud flag until they run this build (pre-launch).
- **`_shared/pr_value.ts`:** port of `exercisePrValueOfRow` (null type -> `weight_reps`; unknown -> top-level weight;
  single-set fallbacks; distance to 0.001; `cardioHasKm` passed in) on a summary row + its `set_rows.ts` rows, and
  `formatPrValue` = port of `ExercisePR.formattedValue` (`workout_repository.dart:72-103`) with EVERY unit branch
  (`timed` "1m 30s"; cardio via `formatSetDuration`, e.g. 90 s -> "1.5 min"; `formatDistance` m / km) [R3-4e P3].
  Fixture via the restore harness; the Dart half calls `exercisePrValueOfRow` and `formattedValue` directly;
  rounding boundaries.
- **Valuing a row on the server** [R3-4e 2]: a summary row alone holds cumulative reps and summed duration, so every
  reader that values a row reads its set rows (`set_rows.ts`); no positive value -> `null`; a failed or truncated set
  read -> the reader returns `pr_values_unavailable: true` and no values (never a weight fallback) and a push job
  sends nothing for that row (counted). The cardio unit of a FLAGGED row follows from the row's own distance (a
  flagged row without km cannot belong to an exercise that has km: its value would be 0) [R3-4e 3].
- **Counts, each defined** [R3-4e 5]: `getPRTimeline` = flagged rows (events); `getProgressSummary` `prs_hit` = days
  with a flagged row (today's meaning, kept); `weekly-report` `prs_hit` = flagged rows; each description says which.
- **Tools (E2):** `getPRTimeline` events `{date, value, unit, text}`; `getExerciseHistory`'s `best_value` /
  `best_unit` / `best_text` over ALL sessions in the window (not only flagged rows), weight fields only for weight
  types, the "stable at 0kg" note replaced per type. Latency: `getExerciseHistory` 4000 ms and `getPRTimeline`
  3000 ms budgets measured on the largest live user at build [R3-4e P3].
- **E6:** `future-prediction` adds `logging_type` to its select and keeps weight-type rows with weight > 0;
  `pr-detection` and `i-see-you-callout` add `logging_type`, `duration_seconds`, `distance_km` and read the flagged
  rows' set rows, formatting with `formatPrValue`.
- **App snapshot (E7)** [R3-4e 4]: `pr_timeline_summary` keeps its meaning (PR events = flagged rows, `total_prs`,
  `set_date`; `closeout_snapshot_keys_test.dart`) with each event valued by `exercisePrValueOfRow` +
  `formattedValue`; `recent_pr_*` from the newest flagged row the same way, plus `recent_pr_text` and `recent_pr_date`,
  emitted as explicit `null` when absent (`snapshot_merge.ts` merges key by key: an omitted key would keep yesterday's
  value); `morning-alert` prints `recent_pr_text` only when `recent_pr_date` is within 7 IST days of yesterday. The
  `exercise_history` enrichment gets a new reader with per-type values; `getExercisePRHistory` (substring match,
  also used by `PatternDetector`) stays as is.
- **Pins** [R3-4e]: `pr-detection/index_test.ts:7-31`, `i-see-you-callout/index_test.ts:19-20`,
  `future-prediction/index_test.ts:182-207`, `workout_write_durable_index_test.dart:49-57`,
  `exercise_personal_records_writer_to_reader_test.dart:46-123`, `docs/snapshot_contract.yaml` +
  `check_snapshot_contract.dart` + `_snapshotContractKeyManifest`, `streak_guardian_eligibility_test.dart:139-152`,
  `closeout_snapshot_keys_test.dart`, `snapshot_contract_consolidated_test.dart`, `morning-alert/index_test.ts`,
  `getPRTimeline_test.ts`, `getExerciseHistory_test.ts`.
- Deploy: `ai-proxy`, `future-prediction`, `pr-detection`, `i-see-you-callout`, `morning-alert`, `weekly-report` +
  the deploy rule. APK: flag, rescan, snapshot.

### 4e-i split (2026-12-03, CLAUDE.md 4.12.1, before round 1 of the piece)
4e-i is an app flag rule, a one-shot rescan, the snapshot, a new `_shared` port, three tools and four jobs. It is split
by the order the flag's meaning forces: **4e-i-a (server)** values a flagged row by its own type (the readers are
right for today's weight-only flag AND for the all-type flag), **4e-i-b (app)** then changes the flag rule, the rescan
and the snapshot (`recent_pr_text` / `recent_pr_date`, `morning-alert`'s recency bound). 4e-i-a ships and deploys
first, so no build that writes the new flag ever meets a reader that reads it as a weight.

### 4e-i-a normative spec, round 2, converged (server: value a PR by its type)
Measured at `f398a4f6` (main). Nothing under `lib/` changes; one Dart test is added (the parity half). Round 1 (seats
P and R, two P1: a read with no `exercise_name` made every cardio exercise read as seconds; a flagged cardio row with
no km of its own was valued in seconds where the app gives null) is folded by ONE change of design: every server PR
value comes from the rows the APP holds after its restore, valued by the app's rule, for the whole history of the
exercise (`loadExerciseValues`, S3). No reader values a row from its own summary or set read any more.

**Readers of `is_pr` on the server, measured (`grep -rnw is_pr supabase/functions --include=*.ts`, tests out; readers
that value a PR without `is_pr`: none, `morning-alert` / `streak-guardian` read the snapshot's `recent_pr_*`, 4e-i-b):**
| Reader | Today | 4e-i-a |
|---|---|---|
| `getPRTimeline` (`_shared/tools/progress/getPRTimeline.ts:96`) | flagged rows; `weight_kg`, `total_reps`, `best_weight_kg`, weight notes | S4 |
| `getExerciseHistory` (`getExerciseHistory.ts:103,110`) | `is_pr` per session, `pr_count`, weight-only best / change / notes | S5 |
| `pr-detection` (`index.ts`, `message.ts:12-18`) | weight, else "N total reps" | S6 |
| `i-see-you-callout` (`index.ts:262-266`) | weight, else "N total reps" | S7 |
| `future-prediction` (`index.ts:73-89`) | flagged rows as weights | S8 |
| `getProgressSummary` (`:139`) | days with a flagged row (`pr_count`) | unchanged (a count of days) |
| `weekly-report` (`index.ts:328,481,716`; `week_rows.ts:16,45` passes `is_pr` through) | flagged rows counted, names listed | unchanged (no value read) |
| `weekly-recalc` (`index.ts:192-203`) | selects `is_pr`, never reads it | unchanged |
| `_shared/recent_prs.ts`, `live_exercise_rows.ts` | the shared filter / dedupe | unchanged |

**S1. One restore mapping (`_shared/plateau_scan.ts`).** `restoredExerciseLogs` keeps its three decisions (the day:
the v5 id's day, else the IST date of `completed_at`, else `today`; the `written` rule: one log per `(day,
lower-trimmed name)`, first in read order wins, as the restore writes only an absent Hive key; the join key) and its
output order; the per-row body moves to an exported `restoredLogOf(row, joined, day)` it calls. `restoredLogOf`'s `row`
is a structural input type (`id?: string | number | null`, every column optional), so a `live_exercise_rows.ts`
`SummaryRow` also fits (`deno check`). `RestoredLog` gains what `_restoreExerciseLogs`
(`lib/core/services/sync/sync_workout.dart:1067-1150`) writes and the PR rule or the readers read: `logging_type`
(`map['logging_type'] ?? 'weight_reps'`), `is_pr` (`map['is_pr'] ?? false`), `set_number` (the raw value when not
null), `duration_seconds` (raw when not null), `distance_km` (a number when not null). `sets` stays as today
(`rankedSetRows` cut to `(set_number as num?)?.toInt() ?? 0`, `appSetOf`, only when the join is non-empty).
`plateauScanOf` reads none of the new fields (`sessionMaxE1rm` reads `weight_kg`, `reps_completed`, `sets`), so
`plateau_scan_test.ts` and `server_plateau_scan_parity_test.dart` stay green unchanged (the only two users of
`restoredExerciseLogs`).

**S2. `_shared/pr_value.ts`, the app's PR value rule.** Ports, each named after its Dart source, over a `RestoredLog`
(a restored row carries `sets` only, never `sets_detail`, so `perSetList` reduces to `sets`; stated in the header):
- `bestPerSetWeight` / `bestPerSetReps` / `bestPerSetDuration` / `aggregateDistanceKm`
  (`workout_read_service.dart:103-172,321-331`). Casts as Dart's `(x as num?)?.toInt()`: `typeof v === "number" &&
  Number.isFinite(v) ? Math.trunc(v) : 0` (a `-0` is absorbed by the `<= 0` test; a unit test says so); per-set duration
  reads `duration_sec ?? duration_seconds ?? 0` (a restored set carries only `duration_seconds`; both are read so a
  local-shaped row also works); the single-set gate is `set_number ?? sets_completed ?? 1` with `??` (null only), so a
  raw `0` passes `<= 1`; weight always falls back to the top level; distance sums only POSITIVE per-set `distance_km`,
  then the top level, rounded `Math.round(x * 1000) / 1000` (equal to Dart `round()` for x > 0).
- `defaultUnitFor` (`workout_repository.dart:55-68`): `bodyweight_reps` -> `reps`, `timed` -> `sec`, `cardio` /
  `distance` -> `km`, else `kg`.
- `cardioExercisesWithKm(logs)` (`exercise_pr_series.dart:27-37`): `logging_type === "cardio"` (on a `RestoredLog` the
  null type is already `weight_reps`, so never cardio, as the app's raw read), name key `trim().toLowerCase()`, an
  empty key skipped, km by `aggregateDistanceKm`.
- `prValueOfRow(log, { cardioHasKm })` (`exercisePrValueOfRow`, `:55-102`): `{ value, loggingType, unit, statedUnit }`
  or `null` when the value is not above 0; an unknown type reads the top-level `weight_kg`; `unit = statedUnit ??
  defaultUnitFor(type)`.
- `prRowReplaces` (`exercisePrRowReplaces`, `:122-133`): strictly greater wins; on an equal value a resolved day beats
  an unresolved one and the earlier day wins.
- `exercisePr(logs, nameKey)` (`loadAllExercisePRs`, `workout_repository.dart:948-1000`, for one name key): every log
  of the key valued (not only flagged ones), the best by `prRowReplaces` over raw values (the app compares across units
  as it does; within one exercise the unit is one by `cardioHasKm`), returned with its day.
- `formatPrValue({ value, loggingType, unit })` (`ExercisePR.formattedValue`, `:72-96`): switches on the UNIT: `reps`
  -> `${trunc} reps`; `sec` -> for `cardio` `formatSetDuration` (`cardio_format.dart:16-21`: under 60 `Ns`, else
  `(secs/60).toFixed(1)` minus a trailing `.0`, `min`), otherwise `Xm Ys` / `Xm` / `Xs` (the `distance` arm under
  `sec` is unreachable: a distance row's unit is `km`); `km` -> `formatDistance` (`:26-30`: metres rounded first, under
  1000 `N m`, else `km.toFixed(1)`); else kg whole or one decimal. Dart `toStringAsFixed` and JS `toFixed` agree on the
  exact binary value.
- **ONE fixture** `_shared/testdata/pr_value_fixture.json`, one case per scenario (each case restored on its own: a
  fresh harness per case, as `server_plateau_scan_parity_test.dart` does, so `cardioHasKm` never mixes cases). Every
  summary row carries `id`, `user_id`, `workout_log_id` as a `wl:<date>` token, `exercise_id`, `exercise_name`,
  `logging_type`, `set_number`, `completed_at`, `created_at`; every set row `id`, `user_id`, `workout_log_id`,
  `exercise_id`, `set_number`, `completed_at`, `created_at` (the restore reads sets by `completed_at` since
  2020-01-01, tie-break `created_at, id`); per-set `duration_secs` within 0..3600 (migration 061); a sub-metre
  boundary such as 0.9996 km only on a SET row (the summary's `distance_km` is `numeric(8,3)`). Expected values are
  keyed by `(day, lower-trimmed name)` (`value`, `unit`, `text` or `null`), plus the case's expected `exercisePr`.
  Cases: weight pyramid (sets win); weight with no set rows (top level); weight sets all 0 with a top level > 0;
  `weighted_bodyweight` with all-zero set weights (top level); null `logging_type`; an unknown type; bodyweight with
  sets; bodyweight multi-set without sets (null); single-set bodyweight without sets (top-level reps); `set_number`
  null (count 1); `set_number` 0 with sets (all kept); a gapped `{1,2,4}` at count 3 (rank cut); sets present with
  every rep 0 at count 1 (top-level reps); timed 90 / 120 / 45 / 59 / 60 s; timed and cardio multi-set without sets
  (null); timed single-set with `duration_seconds` on the summary and null `duration_secs` on the set row; cardio with
  km on one day and a seconds-only day (the second `null`), FLAGGED; a seconds-only cardio exercise (750 s ->
  `12.5 min`, 735 s -> `12.3 min`, 3597 s -> `60 min`, 45 s -> `45s`); a km row whose per-set km are 0 with a top
  level > 0; a non-cardio row with km on a cardio exercise's name (does not count); names `"Treadmill"` and
  `"treadmill "` (one key); distance 0.04 / 0.9996 / 5 km, `0.1 + 0.2` (0.3), a set km of 0 beside positive ones;
  `distance` sets over the top level and the top-level fallback; 82.25 kg (`82.3 kg`); two live rows of one day whose
  `exercise_id` differs only by case (the restore keeps the first in read order); a stale set row beyond the count.
- **Parity:** `_shared/pr_value_test.ts` runs `restoredExerciseLogs` + the port over the fixture;
  `test/contracts/server_pr_value_parity_test.dart` restores each case's cloud rows through the app's sync-domain
  restore (`restoreExerciseLogsForSyncDomain`, the harness of `server_plateau_scan_parity_test.dart`, `TZ=Asia/Kolkata`)
  and runs `cardioExercisesWithKm` over every restored row, `exercisePrValueOfRow`, `ExercisePR(...).formattedValue`
  and `loadAllExercisePRs`, comparing to the fixture.

**S3. `loadExerciseValues(db, userId, name)` (`_shared/pr_value.ts`).** For one user and one exercise name:
1. The summary rows over ALL history: `workout_log_exercises` selecting `plateau_scan.ts` `SUMMARY_COLUMNS` plus
   `logging_type, duration_seconds, distance_km, is_pr` (`exercise_name` and `created_at` included), `.eq("user_id")
   .ilike("exercise_id", escapeLike(name)).is("deleted_at", null)`, `fetchPagesBounded`, ordered by `id`,
   `maxPages: 10`.
2. Their set rows: `workout_log_sets` `SET_COLUMNS`, `.eq("user_id").in("workout_log_id", <chunk of <= 100 of the
   summaries' ids>).ilike("exercise_id", escapeLike(name))` (the `(workout_log_id, exercise_id, set_number)` index,
   the plateau precedent), the chunks at most 4 in flight, `fetchPagesBounded` each, ordered by `id`.
3. `restoredExerciseLogs(summaries, sets, buildDayMap(), today)`: the app's collapse, day and join; then
   `cardioExercisesWithKm` over all of them and `prValueOfRow` for each.
Returns `{ logs: [{ day, nameKey, isPr, setCount, log, value | null }], pr: { value, unit, text, day } | null,
valuesAvailable: boolean, truncated: boolean }`. A summary read that THROWS throws (the tool fails as today). A
truncated summary read, or a set read that throws or is truncated: `valuesAvailable: false`, every `value` and `pr`
null, `logs` still listed (dates and flags from the summaries), `truncated` = the summary read's (never a weight
fallback). Stated differences: the name match is `ilike` on the escaped name (case-insensitive exact) where the app keys
`trim().toLowerCase()`, so a stored name with outer spaces, or one containing `*` (`escapeLike` strips it), is not
found; a set row pushed after a failed set push is absent (the push upserts the summary first,
`sync_workout.dart:590-612`), and a multi-set bodyweight or timed row with no set rows is `null`, as on a restored
device. Cost: a per-exercise read (a heavy user is ~4k set rows over five years, far under 10 pages); measured at
build on the largest live user (read-only SQL row counts), and if the two tools' total exceeds 70 % of
`maxLatencyMs` (4000), `maxPages` is cut or the budget raised, stated in the diagnose.

**S4. `getPRTimeline`.** Its read becomes S3. Events = the logs with `isPr` whose day is in `from..to`
(newest-first by day, then `completed_at`), each `{ date, value, unit, text, sets }` (`sets` = the log's
`set_number`); a flagged log with no value keeps `date` / `sets` with `value` / `unit` / `text` null. `pr_count`,
`first_pr_date`, `latest_pr_date`, `truncated` and the 50 cap keep their meaning (now over the app's collapse instead
of `liveSummaryRows`, the readers' rule; the two pick the same row except between two live rows whose `exercise_id`
differs by case, where the app's is now used). New: `best_in_range_value / _unit / _text / _date` = the best of EVERY
flagged event in range (not only the 50 listed), by `prRowReplaces`, and `pr_value / pr_unit / pr_text / pr_date` = S3's
`pr` (the app's all-time PR, what Home shows). The weight notes become one progression note over the valued events in
the best's unit (first -> latest, up / down / unchanged), omitted when fewer than two. `valuesAvailable: false` ->
`pr_values_unavailable: true`, a note, the value fields null. Fields removed: `weight_kg`, `total_reps`,
`logging_type`, `duration_seconds`, `distance_km` per event, `best_weight_kg`.

**S5. `getExerciseHistory`.** Its window read is replaced by S3 (one read path): sessions = the logs whose day is in
the window (`istDatesEnding(weeks * 7)`), chronological. Each session keeps `date`, `weight_kg` (the log's top-level
weight), `total_reps` (`reps_completed`), `sets` (`set_number ?? 1`), `is_pr`, `total_volume_kg` (unchanged formula;
4e-ii) and gains `value`, `unit`, `text`. Top level: `best_in_window_value / _unit / _text / _date` over ALL sessions in
the window (not only flagged), by `prRowReplaces`, and `pr_value / pr_unit / pr_text / pr_date` (S3's all-time PR).
`best_weight_kg`, `current_weight_kg`, `weight_change_kg` are kept only when the newest session's type is
`weight_reps` or `weighted_bodyweight`, else null; the weight notes become S4's progression note over the window's
sessions. The empty-history return gains every new field as null. `valuesAvailable: false` -> `pr_values_unavailable:
true`, value fields null, the rest as listed. `pr_count`, `tier` (4e-iii) unchanged.

**S6. `pr-detection`.** Which rows are celebratable is unchanged (`celebratablePrsInWindow`). New pure module
`pr-detection/pr_values.ts`: `valueCelebratable(rows, load)` groups the rows by (user, lower-trimmed exercise name),
calls `load(userId, name)` (= S3; at most 4 in flight) once per group, and takes each row's value from the log with
the same `(resolved day, name key)`; a row whose group failed (throw or `valuesAvailable: false`), whose log is
absent or whose value is null is `unvalued`. The handler filters to valued rows BEFORE the preference and dedup gates;
a user with none is skipped (`unvalued += n`, no slot spent); the title (`New PR!` / `N new PRs!`), `composeMessage`
(now `{ exercise_id, text }` -> `${exercise_id} ${text}`, the `+N more` tail) and `pr_rows` use the valued list; the
response and log line add `unvalued`. A failed group never fails the run (the other users still get theirs). The
all-user reads keep their columns (`completed_at, deleted_at` stay last for the pin at `index_test.ts:92`).

**S7. `i-see-you-callout`.** `checkPRAfterBadSleep` keeps its read and `recentLivePrs`; new pure module
`i-see-you-callout/pr_moment.ts`: the FIRST row of `prs` whose S3 value is available (one `load` per distinct exercise,
in `prs` order, stopping at the first valued) gives `...hit a PR on ${exName}: ${text}`; none valued -> `null` (no
moment, never a guess). The sleep lookup uses that row's date.

**S8. `future-prediction`.** The lift read adds `logging_type`; a flagged row counts for a lift trend only when its
type is `weight_reps`, `weighted_bodyweight` or null AND `weight_kg > 0` (the summary's max weight, equal to
`bestPerSetWeight` by the writer contract). `future-prediction/index_test.ts:182-203` rows gain `logging_type`.

**Round-2 folds (normative; they amend S1-S8; round 2: seats P and R CONVERGED, no P0 or P1).**
- **F-P1 casts.** One helper `numOrNull(v)` (`typeof v === "number" && Number.isFinite(v) ? v : null`) and
  `intOrNull(v)` (its `Math.trunc`), the port of Dart `(x as num?)?.toInt()`: null for an absent or non-number value.
  Every chain uses them with `??` and only the final `?? 0` / `?? 1` supplies the default (`intOrNull(s.duration_sec) ??
  intOrNull(s.duration_seconds) ?? 0`; `intOrNull(log.set_number) ?? intOrNull(log.sets_completed) ?? 1`). A mutant that
  returns 0 from the helper must redden the timed cases.
- **F-P2 the restore's bound.** Both S3 reads add `.gte("completed_at", "2020-01-01T00:00:00Z")` (the app's
  `_kSyncDomainRestoreSince`, `sync_workout.dart:976-995`), so a row with null or older `completed_at`, which the app
  never restores, is never read.
- **F-P3 time and names.** `RestoredLog` also gains `created_at` (`completed_at ?? ""`, as the restore writes it,
  `sync_workout.dart:1088`), S4's secondary sort. `nameKey` is `exercise_name.trim().toLowerCase()` (the app's key)
  while S3 filters on `exercise_id` (the push writes both from one variable, `sync_workout.dart:349-351`); a legacy
  row whose two differ is outside S3 (stated difference). S6 / S7 match a row to its log by the row's resolved day and
  `(exercise_name ?? exercise_id).trim().toLowerCase()`; `load` receives the row's `exercise_id`.
- **F-P4 / F-R6 S3's set read and its own test.** Step 2 chunks the DISTINCT non-null `workout_log_id`s of the
  summaries (`chunkIds`, 100), never the summaries' primary keys; a summary with a null `workout_log_id` has no set
  join (as the restore). `SUMMARY_COLUMNS` / `SET_COLUMNS` are exported from `plateau_scan.ts`. New
  `_shared/pr_value_load_test.ts` on `fake_sb.ts` (`eq`, `in`, `ilike`, `gte`, `range`, `failTables`): more than 100
  distinct days (two chunks) with a multi-set bodyweight log valued from the second chunk's set rows; a summary page
  truncated at `maxPages`; a set chunk that throws; a set chunk truncated; a pre-2020 row excluded. Mutants: chunk the
  summaries' primary keys; drop a chunk; ignore `valuesAvailable`; drop the `.gte`.
- **F-P5 fixture cases added:** an equal best value on two days (the earlier wins); `80 kg` and `82.04 kg` ->
  `82.0 kg`; a single rep (`1 reps`); `logging_type` `""` (the default arm, top-level weight); a summary with null
  `exercise_id` (the join falls back to the name); 0.9995 km on a set row; a `distance` row as `N m`; a cardio km row
  as `x.y km`.
- **F-P7 stated difference:** the server values what the push stored; a row still held only on the device that logged
  it is the push's clamped shape (reps <= 10000, set duration <= 3600, `sync_workout.dart:456-458,508-526`), so a
  value beyond a clamp can read differently there. The restore source is `sync_workout.dart:1080-1156`.
- **F-P8 cost:** per set chunk <= 10 pages; requests = summary pages (+1 count) + per chunk pages (+1 count). Measured
  2026-12-03 (read-only SQL): the largest live (user, exercise) holds 18 summary rows and 64 set rows (372 / 907 rows in
  the tables), one page each; each tool's own `maxLatencyMs` (4000) is the budget, re-checked at build.
- **F-R1 pr-detection's push plan, testable.** `pr-detection/pr_values.ts` also exports the pure
  `planUserPushes(valuedByUser, unvaluedByUser)`: per user `{ title, message, prRows }` from the VALUED rows only (title
  exactly `New PR! 🏆` / `${n} new PRs! 🏆`, `composeMessage` over `{ exercise_id, text }` with its `+N more` tail), a
  user with no valued row absent from the plan. `index.ts` calls it before `isNotificationEnabled` /
  `shouldSendProactive` and loops over the plan; a source-order pin in `index_test.ts` (presence only, stated in the
  diagnose) holds the call before both gates. `PrRecord` loses `weight_kg` / `reps` (the five `composeMessage` tests at
  `index_test.ts:5-38` move to `{ exercise_id, text }`). `index.ts` never names `created_at` outside comments
  (`audit_2026_06_07_batch6_server_test.dart:88-110`): the column lives in `pr_value.ts`.
- **F-R2 a failed load is retried once.** A group whose `load` THROWS is retried once about 2 s later; a second throw
  is `unvalued` with the read's label (`readLabelOf`); `valuesAvailable: false` is `unvalued` with no retry.
  `unvalued` is reported per cause (`failed`, `unavailable`, `no_value`, `no_log`) in the response and the log line.
  Stated: the hourly windows are disjoint (`window.ts`), so a row skipped at its tick is never announced later (also a
  multi-set reps or timed row read between the summary push and its set push).
- **F-R3 a dry run.** pr-detection reads its body with `readCronRunBody(req)` after `logCronStart` (the cron sends
  `{}`, measured: job `proactive_pr_detection`, `body := '{}'::jsonb`); `{"dry_run": true}` builds the same candidate
  list, runs S3 and `planUserPushes`, skips the preference / dedup reads' side effects (`markProactiveSent`) and
  `sendPushNotification`, and returns `would_send` (per user: the title and the PR texts; no user id in the log line)
  plus the `unvalued` counts; a real run is unchanged apart from S6. To make the dry run reach rows on a quiet hour it
  uses the parser's existing `modes` (`readCronRunBody(req, { modes: ["hour", "week"] })`, the default `hour`; no
  change to the shared parser): `{"dry_run": true, "mode": "week"}` widens `since` to 168 hours and the recency rule
  (`recentLivePrs`' yesterday / today) to the same 7 IST days; `mode: "week"` on a real run answers 400 and ends the
  row `failed`. After the deploy: one dry run with `mode: "week"` from SQL (`net.http_post`, the cron secret), compared with the PR
  values the app shows for those rows (the fixture rule; a test account's Home values read through the same rows).
  The handler moves to `export const handler` + `if (import.meta.main) Deno.serve(handler)`.
- **F-R4 a SoT concept.** New `server_pr_value` (domain workout): writers the app's push of the summary and set rows
  (`_syncExerciseLogs`) and its restore; app side `exercisePrValueOfRow`, `loadAllExercisePRs`,
  `ExercisePR.formattedValue`; server side `_shared/pr_value.ts` (`loadExerciseValues`); readers `getPRTimeline`,
  `getExerciseHistory`, `pr-detection`, `i-see-you-callout`; `behavioral_test_path:
  test/contracts/server_pr_value_parity_test.dart`, `additional_tests:` the Deno files. The PR concept gains
  `pr_value.ts` as a reader; `wle_live_summary_read_contract`'s `fields_read` for the two tools are refreshed.
- **F-R5 the exact texts.** `getPRTimeline.description`: old `Returns up to 50 PRs newest-first with weight, total reps
  across all sets, set count, and a trend note.` -> new `Returns up to 50 PRs newest-first, each valued as the app
  values it (kg for a weighted lift; reps, time or km by the exercise's type; a ready text), the best in the range,
  the all-time PR the app shows (pr_text, pr_date) and a trend note.` A second `getExerciseHistory` pair
  (`getExerciseHistory.values`): old `Returns each session's best weight, total reps across all sets and set count,
  PR flags, best weight, weight change (total_volume_kg = best weight × total reps).` -> new `Returns each session's
  best weight, total reps across all sets, set count, PR flag and its value as the app values it (kg, reps, time or km
  by type; a ready text), the best in the window, the all-time PR the app shows (pr_text, pr_date), and the weight
  change for a weighted lift (total_volume_kg = best weight × total reps).` Old bytes are copied from
  `parity_texts_pre_3d_iii.json` at build and must equal it. Under `DISABLE_COACH_PARITY_TEXT_RULES=true` the
  descriptions revert and the responses keep the new fields (accepted, as 4b-ii-b). Every snake_case word in the new
  `notes` literals also needs a `server_text_words.json` entry.
- **F-R7 small:** the i-see-you text is built at `index.ts:274-287` and its `total reps` pin is
  `index_test.ts:19-20`; S8 is the one reader that keeps the summary's `weight_kg` (a forecast input, never a number
  shown; equal to `bestPerSetWeight` by the writer contract); a flagged log whose `completed_at` is unreadable resolves
  to `today` in the app's restore where `resolveDay` dropped it (part of the collapse change, stated in S4); `deno
  check --node-modules-dir=none` runs on every new or changed `*_test.ts` and the touched `__tests__` fakes too.

**Texts (exact steps).** `getPRTimeline` has no parity declaration today: add `getPRTimeline.description` (a
substring of the changed sentence, matched exactly once ON) and a second `getExerciseHistory` pair distinct from the
existing `getExerciseHistory.description` substring; `PARITY_TOOL_OLD` gets the old bytes (equal to the goldens);
`parity_text_rules_test.ts`'s count (19) goes up by the pairs added; `testdata/parity_texts_on_3d_iii.json` is
re-captured (`capture_on_3d_iii_golden.ts`); the OFF goldens (`parity_texts_pre_3d_iii.json`,
`tool_declarations_pre_3d_i.json` through `date_fields_real_day_test.ts:166-185`) stay byte-identical; every new
response field (`best_in_range_*`, `best_in_window_*`, `pr_value`, `pr_unit`, `pr_text`, `pr_date`,
`pr_values_unavailable`, `value`, `unit`, `text` where new) named in a text goes into `server_text_words.json` as
`tool_field` (a code key in the named file, `server_text_snapshot_paths_test.dart:417-422`). Docs:
`docs/architecture/ai.md:59` (the `total_reps` sentence split by tool), `docs/sot_registry.yaml` readers
(`getExerciseHistory`, `getPRTimeline`, `future-prediction`, `recent_prs`: `fields_read`, plus `pr_value.ts` and
`workout_log_sets`).

**Tests and mutants.** `pr_value_test.ts` (fixture + each branch, `-0`), the Dart parity test, `getPRTimeline_test.ts`
(the `total_reps` pin at `:91-94` rewritten), `getExerciseHistory_test.ts` (the fake gains `workout_log_sets` and a
`failTables` set-read failure: dates, `is_pr`, `pr_count` still returned), `pr-detection/pr_values_test.ts` and
`i-see-you-callout/pr_moment_test.ts` (behavioural, a fake loader; the source pins in both `index_test.ts` files
repointed where a select or text changes: `composeMessage` tests to `{ exercise_id, text }`, the `total reps`
requirement at `i-see-you-callout/index_test.ts:21-24` to the PR text), `future-prediction/index_test.ts`. Mutants at
least: each `prValueOfRow` branch swapped; the single-set gate `<= 1` -> `< 1`; `??` -> `||` in the count; the
positive-only km sum; `cardioHasKm` forced true / false; the 0.001 rounding dropped; `toFixed(1)` -> `toFixed(0)`, the
`secs >= 60` gate, the `< 1000` metre gate, the trailing `.0` strip; S1's `written` rule dropped; S3's
`valuesAvailable` on a truncated or failed set read; `prRowReplaces`' tie reversed and its resolved-day rule; S4's best
over the listed 50 only; S5's best over flagged only; S6's valued filter after the dedup gate; S6's title from the
unfiltered list; S7's first-valued walk stopping at `prs[0]`; S8's type filter removed.

**Deploy.** The list from `deno info` over every function (expected: `ai-proxy`, `ai-media-proxy` through
`parity_text_legacy.ts`, `pr-detection`, `i-see-you-callout`, `future-prediction`, `weekly-report` and `plateau-alert`
through `plateau_scan.ts`); `deno check --node-modules-dir=none` each; host-shell `emit_payload.js` /
`deploy_via_api.js` from `main` after the merge; `verify_jwt` read live; anon boot checks; avoid 18:30 UTC +/- 15 min.
`pr-detection` has no dry run: its gate is the behavioural tests of `pr_values.ts`; it is deployed just after an hourly
tick and the next tick's `cron_call_log` row and log line (`unvalued=`) are read. `weekly-report` and `plateau-alert`
change only by the `plateau_scan.ts` refactor (their behaviour is pinned by the unchanged plateau tests).

### 4e-i-b normative spec, round 2 (app: one PR rule on the device; the stored flag is not trusted)
Round 1 (seats P and R, 2026-12-03, no P0; P 6 P1, R 4 P1) found that a STORED flag rewritten across every day of a
name cannot be kept right:
- a per-day lock does not cover the other days a rescan writes, so a stale copy loses a concurrent write's sets;
- restores and older builds write flags after a one-shot repair has latched;
- five writers change a row's day, type or value with no rescan (`rekeyRestoredExerciseLog`, `_restoreExerciseLogs`,
  `_healMismatchedExerciseLogs`, `LoggingTypeRepairMigrator`, the `ExlogKeyMigrator` merge);
- the foreground restore path was missed;
- the receipt card is a fifth PR rule.

Round 2 removes the mechanism: **no device reader trusts the stored flag, and the flag the cloud receives is computed
at push time.** Rows are never rewritten to change a flag, so there are no rescan writes, no new lock and no one-shot
migrator. The round-1 findings are answered inline (P = seat P, R = seat R).

- **S1 The rule (new pure file `lib/features/train/services/exercise_pr_flags.dart`).**
  `PrFlags prFlagsOf(Iterable<MapEntry<String, Map>> keyedRows)` over the exlog rows of the WHOLE box (the caller
  passes `(key, row)` pairs; a keyed read `WorkoutReadService.keyedExlogRows(box)` is added beside `exlogRows`, the
  same key predicate, P8 / R10).
  - Rows are grouped by `exercisePrNameKey`; an empty key is skipped (the app skips empty names).
  - `cardioHasKm` is computed per group from that group's rows. This is equivalent to the box-wide
    `cardioExercisesWithKm`, whose membership depends only on a name's own rows (R10).
  - Each row: `day = exercisePrDayOfRow(row)`, `v = exercisePrValueOfRow(row, cardioHasKm: ...)`.
  - A DATED row (`day != null`) with `v != null && v.value > 0` is a PR (`isPr`) when `v.value` is strictly greater
    than every earlier value. "Earlier" means two things:
    - every dated row with a strictly earlier day;
    - every UNDATED row of the group (an undated row is "before everything", P4 / R5).
  - An undated row is never `isPr`; its value is the floor every dated row must beat. So whenever the app's PR
    (`loadAllExercisePRs`) is a dated row, it is the newest `isPr` row of the name with the same value and day. When
    the app's PR is undated, no dated row is `isPr` at or above it. Stated; pinned by the oracle test.
  - Two dated rows of the SAME day are each compared only with strictly earlier days, so both can be `isPr`
    (legacy rows whose `date` differs from the key's date; P15). Stated and tested.
  - Values are compared raw across units, as `loadAllExercisePRs` does.
  - `PrFlags` gives per key `PrFlag {isPr, beaten, value, unit, loggingType, text, day, earlierBest}`:
    - `beaten` = `isPr && earlierBest != null && earlierBest.value > 0` (the badge and banner rule: a first-ever log
      is a PR, not a beaten one; today's badge and banner both require an earlier positive best);
    - `earlierBest` is the row that held the best before (its `{value, unit, loggingType, text, day}`, R12);
    - `text` is `ExercisePR(...).formattedValue`, built as `loadAllExercisePRs` builds it (one helper, `prTextOf`).
  - Pure and total: it never throws on a malformed row (such a row has no value and is skipped).
- **S2 The flag the cloud gets.**
  - `_syncExerciseLogs` (`sync_workout.dart:557`) computes `prFlagsOf(keyedExlogRows)` ONCE at the start of the pass.
  - `_buildExlogPushBundle(userId, key, log, {required bool isPr})` puts `isPr` in `summaryPayload['is_pr']`
    (`:456` today reads `log['is_pr']`).
  - The push passes the computed flag. The RESTORE's fingerprint recording (`:1203`) passes the cloud's own flag
    (`map['is_pr'] == true`), so `restoredBundleEqualsCloud` still compares like with like. A restored row whose
    computed flag differs from the cloud's has a different payload on the next pass and re-pushes once. This is how a
    restore, an older build's row, a type repair or a re-key heal: the next push pass recomputes everything from the
    rows the device holds.
  - `completed_at` is `latestWriteIso(resolved, updated_at_ms)` (`:359-367`). No field it reads changes when only the
    computed flag changes, so the re-push keeps `completed_at`. pr-detection's hourly window (on `completed_at`) and
    `recentLivePrs` (resolved day yesterday or today) never announce an old row (P10).
  - A row the pass computes as a PR within the last hour (a new log, or a later edit of a row within the hour)
    reaches pr-detection: today's behaviour, now for every type.
  - A row written during the pass after the compute may push one pass with a stale flag; the coalescer's dirty flag
    runs the next pass, which recomputes (stated).
  - Two devices whose rows differ (one restore unfinished) can push different flags for one row. The cloud holds the
    last pusher's flag until the other device next pushes that row (stated; pre-launch).
  - Cost: one O(rows) pass per push pass, no Map copies beyond `keyedExlogRows`' own.
  - On upgrade, every row whose computed flag differs from its fingerprinted payload re-pushes once, bounded by the
    rows whose flag changes.
- **S3 The writers stop writing the flag.**
  - `_rescanPrFor` (`workout_write_service.dart:479-497`) and `_rescanAllPrsFor` (`:1511-1538`) are DELETED, with
    their calls at `:301`, `:1478` and `:1597`. This also removes today's stale-copy put race (P1 / R1).
  - `logExercise` keeps the incoming row's `is_pr` key out of the entry (it writes no flag).
  - The restore still writes the cloud's `is_pr` into Hive (`:1086`); nothing reads it there except as the cloud's
    copy.
  - A test bans every `['is_pr']` read under `lib/` except the restore's map read and the bundle's parameter (a new
    `test/contracts/is_pr_stored_flag_read_ban_test.dart`, with fixtures for the forms it must catch).
- **S4 Every device reader derives from S1.**
  - **Receipt** (`workout_receipt_card.dart:428-486`, R3): the PR lines are the session's rows with `isPr`, each as
    `<name> — <text>`. Today it prints the top-level weight or the cumulative SUM of reps. Kept from today: the
    receipt lists PRs including first-ever logs, the banner lists beaten ones.
  - **Train rows** (`expanded_exercises.dart:44,114`, `exercise_preview_sheet.dart:44,259`): `isPr`.
  - **Snapshot exercise rows** (`ai_snapshot_builder.dart:1283`): `isPr`.
  - Each reader computes `prFlagsOf` once per build or call, never per row.
- **S5 Snapshot (`ai_snapshot_builder.dart`, P11 / R7).**
  - `prFlagsOf` is computed ONCE per `buildAiContext` and passed to `_getPRTimelineSummary` and the top-level fields
    (today the summary runs three times per build).
  - `pr_timeline_summary`:
    - `total_prs` = the count of `isPr` rows;
    - `recent_prs[]` = per name key, the newest `isPr` row (by day, then the app's order: name), at most 5, newest
      first, each `{exercise, set_date, pr_value, pr_unit, text, weight, reps}`.
    - `pr_value` / `pr_unit` are named so they do not collide with `personal_records[].value`, which is a formatted
      string.
    - `weight` = `pr_value` for `weight_reps` / `weighted_bodyweight`, else `null`; `reps` = `prSetRepsForExlog` for
      those types, else `null`.
    - `exercise` is the row's stored name, the newest row's spelling.
  - Top level: `recent_pr_exercise`, `recent_pr_weight` (the entry's `weight`), `recent_pr_text`, `recent_pr_date`
    (`set_date`), each an explicit `null` when there is no PR.
  - Add the two new keys to `ai_coach_repository.dart:299-300` (the null map and `_snapshotContractKeyManifest`),
    `docs/snapshot_contract.yaml` (fix the stale `recent_pr_*` cites and the comment-only streak-guardian reader),
    `closeout_snapshot_keys_test`, and `snapshot_contract_consolidated_test.dart:321-328` (repoint the pinned literal).
  - `pr_timeline_summary` is `prompt_passthrough`; the entry grows by three short fields at most 5 times (size
    stated).
- **S6 `exercise_history` enrichment (P6).** `getExercisePRHistory` (`workout_repository.dart:1086`, substring match,
  weight > 0 only) stays for `PatternDetector`. The coach enrichment (`ai_snapshot_builder.dart:484`) gets a new
  reader, `exerciseValueHistory(name, days: 90)`:
  - exact name key, one entry per day of the newest value (`exercisePrValueOfRow`);
  - entries `{date, value, unit, text, is_pr}` with `is_pr` from S1;
  - `records` keeps its name and cap (20).
- **S7 `morning-alert` (R8 / P12).**
  - `generateFreeAlert(name, snap, facts, yesterdayIST)` takes the date from `generateAndStoreAlert`.
  - The PR line needs `recent_pr_exercise` and `recent_pr_text` (non-empty strings, the text cut to 40 characters
    and passed through `sanitizeIdentifier`-style cleaning) and a valid `recent_pr_date` within
    `[addDaysToKey(yesterdayIST, -6), yesterdayIST]` (`_shared/schedule_rows.ts:49`).
  - Text: `You hit a new PR on ${recentPR} (${text}) recently!`. `recent_pr_weight` is not read.
  - An old-build snapshot (no date) gets no PR line.
  - Rewrite `index_test.ts:24-26`; test both edge days, one day outside each, and each missing field. Deploy
    `morning-alert`.
- **S8 Badge count (`badge_service.dart:96`, P7 / R6).** `countBeatenPrs(Iterable<MapEntry<String, Map>> keyedRows)`
  = the number of `beaten` keys. `checkAll` passes `keyedExlogRows`. The name keys are already equal
  (`exerciseNameKey` == `exercisePrNameKey`; round 1's claim otherwise was false). The day is now the normalised
  `exercisePrDayOfRow` (today: raw `date` strings). Badges now unlock on non-weight PRs; `firstPr` / `prs5` unlock
  one-way, so existing test accounts may unlock on the next `checkAll` (pre-launch). Repoint
  `exlog_type_filter_reader_drift_behavioral_test.dart:104-190`, keeping the weight-only rule as a mutant.
- **S9 FINISH banner (`train_provider.dart`, R2 / P13 / R12).**
  - The scan moves AFTER `afterCompletion`, immediately before the `state = state.copyWith(... detectedPRs: ...)`
    assignment (`:2711`), inside a try/catch that records `finish_pr_scan_failed` and shows no banner. A throwing
    scan never stops completion or bookkeeping.
  - The banner lists the rows saved by this session (the keys `logExercise` returned with `success`) that are
    `beaten`, as `<name>: <text> (was <earlierBest.text>)`.
  - Stated: the saved row of a day includes a coach log of the same day (same key), so the value is the day's,
    which is the flag's rule.
  - The old per-dimension scan and its fallbacks are deleted. A multi-set row with no `sets[]` has no value, so the
    `Dip` average-fallback case in `exlog_type_filter_reader_drift_behavioral_test.dart:244-340` is removed and the
    banner strings change to `formattedValue` (e.g. `110 kg (was 100 kg)`); both stated.
- **Pins to repoint or remove (R11):** `exercise_personal_records_writer_to_reader_test.dart:46-49,128-129`,
  `workout_write_durable_index_test.dart:49-56`, `coach_derived_pr_and_completion_test.dart:6`,
  `workout_write_to_read_contract_test.dart:153`, `docs/sot_registry.yaml` (`_rescanPrFor` entries),
  `lib/features/train/CLAUDE.md:66`, `lib/features/ai_coach/CLAUDE.md:91`, plus the 4e-i block's list.
- **Tests and mutants (each mutated red):**
  - **The oracle (P5 / R5):** `test/contracts/pr_flag_one_rule_behavioral_test.dart`. Over generated histories
    (ties, undated rows, same-day pairs, mixed types, cardio with and without km, back-dated logs), the newest `isPr`
    row of each name equals `loadAllExercisePRs()` in value and day whenever the app's PR is dated. Mutants: `>` to
    `>=`, a weight-only value, `cardioHasKm` dropped, undated rows not counted as earlier.
  - **The push (S2):** a stub-server test showing three things:
    - the pushed `is_pr` follows the rows, not the stored field;
    - a flag-only change re-pushes once with the same `completed_at`;
    - a restored row whose cloud flag is wrong re-pushes once and a correct one does not.
    Mutants: reading `log['is_pr']`; computing at restore time.
  - **The ban (S3):** fixtures for `log['is_pr']`, `m["is_pr"]` and an `is_pr` const.
  - **Readers (S4 to S9):** one behavioural test each, the old output as its mutant. S9 also gets a throwing scan.
- **Out of scope:** 4e-ii, 4e-iii, 4f; the server readers are 4e-i-a and are live.

### 4e-i-b split after round 2 (2026-12-03, CLAUDE.md 4.12.1)
Round 2 (seat P 5 P1, seat R 4 P1, no P0) again found new material issues, mostly in the readers, so the piece is split.
Each part gets its own two review rounds:
- **b1, the cloud flag** (spec below, round 3): the rule and the flag the push sends. No device reader changes.
- **b2, the device readers:** receipt, Train rows, preview sheet, snapshot `recent_prs` / `recent_pr_*` (S5), coach
  `exercise_history` (S6), through one keyed provider.
- **b3, the rest:** badge (S8), FINISH banner (S9), morning-alert (S7), then deleting `_rescanPrFor` /
  `_rescanAllPrsFor` and the `is_pr` read ban (S3). The rescans go LAST, once nothing on the device reads the stored
  flag.

Round-2 findings carried into b2 and b3, so none is lost:

| Finding | Goes to | Gist |
|---|---|---|
| P3, R5 | b2 | Readers hold no Hive key: add a keyed day read, and key injection in `getExerciseLogsForDate`'s fallback path. Test a legacy-keyed row. |
| R4, P (P2) | b2 | One `exercisePrFlagsProvider`, invalidated beside `allExercisePRsProvider` (`train_provider.dart:2719`) and after a restore; never one whole-box pass per Home build (`home_screen.dart:873`). |
| R3 | b2 | `exercise_history`: keep the substring name match (`_detectExerciseName` returns "bench press"); one entry per matched name key. Delete `getExercisePRHistory`, which has no other caller. State the `records` shape. |
| R9 (c, d) | b2 | Only the manifest lists `recent_pr_*` (`ai_coach_repository.dart:299-300`). `_topLevelRecentPrField` reads the entry's `weight` only. |
| R7 (reader pins), P (P2) | b2 | Pins: `snapshot_cardio_fields_test`, the `snapshotLoggedExercise` pre-D4 contract, `pr_snapshot_uses_pr_set_reps_test`, `snapshot_keys_test:99`, contradicting-flag reader tests. |
| P4 | b3 | The FINISH banner must not re-announce a PR from the day's first session on a second same-day session. |
| R9 (a, b) | b3 | A named seam for the throwing-scan test. The banner prints the day row's value, so the pinned "mirror" case changes by name. |
| R8 | b3 | morning-alert: sanitise the exercise name, make the new fourth parameter optional, reject a future or malformed date, skip an empty text, add contract-yaml readers. |
| R7 (writer pins), R11 (S3, S8) | b3 | `edit_log_pr_rescan_test`, `workout_write_to_read_contract_test:141-209`, `exercise_personal_records_writer_to_reader_test` (all cites), `hive_field_name_exlog_writer_to_reader_test:57`, `restore_round_trip_field_coverage_test:85`, `check_hive_map_field_drift.dart:66-67`, the docs list. Badge fixtures change shape. `editLog` keeps a dead legacy flag (harmless; the ban covers reads). |
| b1 round 7 G1 | b2 | Twin local rows (one day and exercise, from legacy or non-canonical keys, or a `date` that differs from the key's day): the cloud keeps one live summary per `(workout_log_id, lower(exercise_id))` (migration 155, `_shared/live_exercise_rows.ts`), so pushing cannot choose the PR row. Fix on the device: find what `ExlogKeyMigrator` leaves unmerged and merge it, with the OI b1 mints. |
| b1 round 3 Q5 | b3 | Deleting the rescans also deletes b1's `disable_exlog_push_pr_rule` switch and its OFF path, in the same commit (OFF reads the stored flag only the rescans write). |

### 4e-i-b1 normative spec, round 9 (the cloud flag: computed by the app's PR rule at push time)
Round 3 (P, Q) and round 4 (A, B) found no P0; their exclusion findings led round 5 to drop every lock. Round 5
(C, D, no P0) found two P1 in that design: a pass during a restore could still push a restored in-window row with
a partial-box flag (C1), and a stale pass could commit its fingerprint last so the follow-up skipped the key (D1).
Round 6: a pass that meets a restore SKIPS (never waits), contested keys are forgotten before the follow-up, a
wedged pass stops blocking it after 60 s, and cloud-key twins push only the flagged row. Round 6 (E, F, no P0; F found
the design sound): E1 showed the 60 s stale rule never terminates, E2 that one malformed row blocked the plan. Round 7
removed the stale rule and sent contested keys through the existing `forcePushKeys` (no box write). Round 7 (G, H, no
P0; both found the tracker, the restore skip, the force-push and the chain sound) found the twin plan keyed one level
too narrow (G1) and the stub unable to show a final row (H1). Round 8 removed the twin plan,
entered the tracker before the drain, and recontested on any throw. Round 8 (I, J, no P0) found that the removal
regressed today's twin outcome (I1), contesting keyed on the wrong signal (I2), handed-back keys could be stranded
(I3), and the teardown helpers would construct `SyncService` in 264 files (J1). Round 9: a pure twin OR keeps today's
twin outcome, contest by attempt, an ordinary exit claims a contested-only debt (a follow-up's own exit never does),
a finally-only recontest, the seq-only in-loop check, and a never-constructing test accessor. B1.1 is unchanged.

**Why first.** The flag the cloud gets is the device's stored `is_pr` (`sync_workout.dart:456`). That flag is written by
`_rescanPrFor` (`workout_write_service.dart:479-497`): weight only, the `date` field only, strictly earlier days. The
app's PR card (`loadAllExercisePRs`, `workout_repository.dart`) values a row by its type (reps, seconds, km) and dates
it by `istDateForExlogRow`. So a bodyweight, timed or cardio PR, or a row with no `date`, is flagged by a second rule.
The 4e-i-a server readers (pr-detection's announce read, getProgressSummary, weekly-report week rows,
future-prediction `isLiftTrendPr`) read the cloud flag. b1 changes only what the cloud receives.

- **B1.1 The rule.** New pure file `lib/features/train/services/exercise_pr_flags.dart`:
  `Map<String, bool> prFlagsOf(Iterable<MapEntry<String, Map<String, dynamic>>> keyedRows)`. It returns one entry for
  EVERY input key (pinned: the key set equals the input's).
  - **Keyed read.** `WorkoutReadService.keyedExlogRows(Box box)` yields `MapEntry(key.toString(), copy)` with the same
    predicate and order as `exlogRows` (box key order, the order `loadAllExercisePRs` walks). `exlogRows` is unchanged.
  - **Groups.** Rows are grouped by `exercisePrNameKey(exercise_name ?? '')`. A row with an empty key is `false` (the
    app skips empty names).
  - **Units.** `cardioHasKm` is per group: some row has raw `logging_type == 'cardio'` and
    `aggregateDistanceKm > 0`. This is the same membership as `cardioExercisesWithKm`. Values are compared raw across
    logging types, as the app does; only cardio splits units.
  - Each row has `v = exercisePrValueOfRow(row, cardioHasKm: ...)` and `d = exercisePrDayOfRow(row)`.
  - **Undated rows** (`d == null`) are `false`. Their greatest value `U` (0 when none) is a floor.
  - **Dated rows.** A row is `true` iff `v != null` and all three hold:
    - **(a)** `v.value` > the greatest value of the dated rows with a strictly earlier day (0 when none);
    - **(b)** `v.value >= U`. An undated row at an equal value loses to a dated one in `exercisePrRowReplaces`
      (round 2 P1 / R1);
    - **(c)** it is its day's best: `v.value` is >= every value of its day, and among the rows of its day at that
      value it is the FIRST in walk order. The app keeps the first-walked row on an equal value and day (P2 / R6).
  - **Pure and total:** a malformed row has no value and is `false`.
  - **Non-String names.** A non-String `exercise_name` is treated as no name, so the row is `false`. The app's walk
    would throw a TypeError on such a row. This rule stays total instead (round 3 P4), a stated divergence on input
    the app cannot handle.
  - **The oracle statement**, for every name:
    - (i) **at most one per day:** no day has more than one `true` row;
    - (ii) **dated PR:** if the app's PR row has a resolved day (by `exercisePrDayOfRow`), the `true` row with the
      latest day IS that row, by key;
    - (iii) **no dated PR:** if the app's PR has no resolved day, or the name has no PR, no row is `true`.

    The test recomputes the app's PR row BY KEY with the app's own walk (`exercisePrRowReplaces` over the
    `exlogRows` order) and checks it against `loadAllExercisePRs()` on value and day. "Resolved" never comes from
    `ExercisePR.date`: its `DateTime(2020)` fallback cannot tell an undated PR from a real day (round 3 P1, P2).

    Why (ii) holds:
    - the app's PR row has the greatest value V and is the earliest-day, first-walked row at V among dated rows, and
      V >= U, so (a), (b) and (c) hold for it;
    - any later-day row would need a value above V.
  - **Stated, not changed (R11, round 3 P3).** The push dates a row by `date`, else the key's day, else the IST day of
    `created_at` (`sync_workout.dart:330-337`). The app's PR rule dates it by `date`, else `created_at`, never by the key
    (`istDateForExlogRow`, then `exercisePrDayOfRow`, which also drops an unparseable `date`). So three kinds of row are
    flagged on the app's day but stored under another:
    - no `date`, with a key day: undated here;
    - no `date`, with the key day D1 and `created_at` on D2: ruled on D2;
    - a malformed `date`: pushed under that text, undated here.

    That is the app's PR card today. Changing it changes the card, so it is noted for 4f. Each kind gets a unit test.
- **B1.2 The push.** Round 9: no lock and no wait. A pass that meets a restore SKIPS; every state that can leave a
  wrong flag is followed by one more pass.
  - **Exposure (stated, corrected in round 5 C1).**
    - No pass pushes while a restore row loop is active, or after one started since its snapshot. A restored row
      therefore never reaches the cloud with a flag from a partial box.
    - What is left is a row logged on a device whose history is not restored yet. Before b1, `_rescanPrFor` flagged
      such a row on the same partial box, so that exposure is today's.
  - **Signature:** `_buildExlogPushBundle(String userId, String key, Map<String, dynamic> log, {required Object isPr})`.
    - The summary sends `'is_pr': isPr`.
    - The prefix `_buildExlogPushBundle(String userId` stays.
    - `Object`, so the OFF path and the restore pass today's exact expression.
  - **The tracker** (public `ExlogPushTracker`, pure, new file `lib/core/services/sync/exlog_push_tracker.dart`; no
    clock).
    - **State:**
      - live entries `{id -> kind (pass|restore)}`;
      - `restoreSeq`, bumped on every restore enter;
      - `dirty`;
      - `contested`, the keys pushed while anything else was live.
    - **Methods:**
      - `enterPass({bool followUp = false})` and `enterRestore()` return an id. Entering while anything is live sets
        `dirty`. A follow-up pass's entry is marked as such.
      - `markDirty()`.
      - `restoreSeq` and `restoreActive`.
      - `notePushed(key)` adds the key to `contested` when another entry is live.
      - `recontest(keys)` puts keys back into `contested` (a follow-up pass that did not finish its loop). It is a set
        union, so it is idempotent.
      - `exit(id)` is clamped: an unknown id is a no-op. It returns whether the exiting entry was a follow-up.
      - `takeFollowUp({required bool byFollowUp})` returns the `contested` set and clears it and `dirty`, only when
        NOTHING is live and a debt exists. Otherwise it returns null. The debt depends on which exit claims it
        (round 8 I3):
        - after an ordinary exit, the debt is `dirty || contested.isNotEmpty`, so keys handed back by a failed
          follow-up are claimed by the next ordinary pass;
        - after a follow-up's own exit, the debt is `dirty` only, so a follow-up that keeps failing cannot re-fire
          itself. It waits for the next organic pass.
    - **No stale exception (round 6 E1).** Round 6 let a pass older than 60 s stop blocking the follow-up. Round 6 E1
      showed that a slow but healthy pass then spawns follow-up after follow-up, and that a stale pass landing late
      is left uncorrected, so the rule is removed.
      - While any pass is live, the follow-up waits for its exit.
      - Every pass that runs meanwhile pushes the rule's flags from its own snapshot.
      - A wedged upsert, OR a wedged drain request (the drain now runs inside the live window, round 8 I5), delays the
        follow-up until the request returns or the app restarts. Today it delays that pass's own rows the same way
        (stated).
    - **Termination.** A follow-up fires only when nothing is live, so the next one needs this one to have exited
      after an overlap. A follow-up that runs alone ends clean.
  - **On `SyncService`** (fields in the class body of `sync_service.dart`; helpers at the END of `sync_workout.dart`,
    so no existing source slice moves):
    - `ExlogPushTracker _exlogTracker`;
    - `final List<Future<void>> _exlogFollowUps`.
    - `_onUserChanged` REPLACES the tracker. Old work exits the old object only, and `_maybeFireExlogFollowUp(t)` fires
      only when `identical(t, _exlogTracker)` (round 4 A6).
  - **`_maybeFireExlogFollowUp(t)`** is called at the end of every exit, wrapped in its own try/catch so it never
    replaces a pass's result or error.
    - It returns without claiming under `pausedForSimulation` or with the kill switch OFF, so the debt stays for the
      next exit.
    - Otherwise `takeFollowUp(byFollowUp: ...)` (true only from a follow-up pass's own exit). On a non-null set, it fires `_runExlogFollowUp(contested)`, unawaited, and adds
      it to `_exlogFollowUps` (entries removed on completion).
  - **`_runExlogFollowUp(contested)`:**
    - resolves the user (`_ensureSessionOpen()`; null: `t.recontest(contested)` and return);
    - then `await _syncExerciseLogs(uid, forcePush: contested, followUp: true)`, catching every error to
      `ErrorTelemetry.recordNonFatal` (`sync_exlog_follow_up`).
    - It is exlog-ONLY, never the fan-out.
  - **Contested keys go through `forcePushKeys` (round 5 D1, round 6 E6).** `_syncExerciseLogs` gains an optional
    `{Set<String> forcePush = const {}}`, passed to the `SyncSkipIndex` constructor's existing `forcePushKeys`.
    - Those rows push even when their stored fingerprint matches, so a stale pass that committed last cannot make the
      follow-up skip them.
    - No Box write is needed and there is no read-merge race (the `forgetKeys` of round 6 is dropped).
    - If the pass does not finish its loop (a restore skip or stop, an abort, a throw), its `finally` calls
      `t.recontest(forcePush)` before the exit, so the keys survive to the next follow-up.
  - **`_syncExerciseLogs(userId, {Set<String> forcePush = const {}, bool followUp = false})`.**
    1. **Kill switch.** OFF runs today's body unchanged (drain, then the loop over live keys with
       `isPr: log['is_pr'] ?? false`): no tracker, no snapshot, no follow-up.
    2. **Enter FIRST (round 7 G3, H5).** The first statements on the ON path are `final t = _exlogTracker;` and
       `final id = t.enterPass(followUp: followUp);`. Everything else, the drain included, is inside one
       `try { ... } finally { if (!loopDone) t.recontest(forcePush); t.exit(id); _maybeFireExlogFollowUp(t, byFollowUp:
       followUp); }`, with no catch (round 8 I4 / J3).
       - Every way out of the loop that is not its end (a restore skip, an abort, an in-loop stop, a throw before or
         after the drain) hands the force-push keys back, and the union makes that idempotent.
       - The tracker is the one captured before any await.
    3. **Inside the try:**
       - `_drainPendingExlogDeletes`, as today;
       - build the `SyncSkipIndex` as today, with `forcePushKeys: forcePush`;
       - **restore skip:** if `t.restoreActive`, set `t.markDirty()`, commit the index (nothing pushed) and return;
       - `seq = t.restoreSeq`;
       - take the snapshot: `entries = keyedExlogRows(box).toList()`, `flags = prFlagsOf(entries)`,
         `twinFlags = exlogTwinPrFlags(entries, flags)` (below); `debugExlogSnapshotCount++` (test seam);
       - loop over `entries`:
         - stop when `exlogIndex.aborted`;
         - stop with `t.markDirty()` when `t.restoreSeq != seq`. That one test is enough (round 8 J2): `restoreSeq`
           bumps on every restore enter, and nothing awaits between the start-of-pass `restoreActive` check and the
           `seq` read. So a restore live at loop time without a changed seq cannot happen, and an
           `|| t.restoreActive` leg would be an equivalent mutant;
         - skip a key the box no longer holds (`containsKey`);
         - otherwise push the snapshot row with `isPr: twinFlags[key]!` (below) inside today's per-row try/catch;
         - contest by ATTEMPT (round 8 I2): the push closure's first statement sets a local `attempted = true`, and
           after `pushIfChanged` returns or throws (in the row's `finally`) `if (attempted) t.notePushed(key)`.
           - A fingerprint skip (`pushIfChanged` returns true WITHOUT entering the closure) never contests, so an
             overlap never force-pushes the whole box.
           - A failed, unconfirmed or thrown attempt does contest, because its request may have reached the server.
         - then, unless this was the last entry, `await debugExlogPushBetweenRowsHook?.call()`. The hook runs AFTER a
           row's push and BEFORE the next row's checks, never before the first row nor after the last (round 7 H3);
       - `loopDone = true` only when the loop ran to its end;
       - commit the index as today.
    - An awaited `syncWorkoutDataNow` caller that meets a restore gets no exlog push from its own call. The restore's
      exit fires the follow-up. (Stated: the boot migrators that await it run before or after a restore, not inside its
      row loop.)
  - **Twin rows (round 7 G1, round 8 I1).** A twin is a second LOCAL row for the same day and exercise. `exlogKey`
    lower-cases and trims the name per IST day, so canonical keys never twin. Twins come from legacy or non-canonical
    keys, and from a row whose `date` differs from its key's day. `ExlogKeyMigrator` exists to merge those.
    - **The server side.** The server keeps ONE live summary per `(workout_log_id, lower(exercise_id))` across set
      counts (migration 155, `_shared/live_exercise_rows.ts`), so pushing cannot choose which twin is live.
    - **History.** Round 7's "cloud-key plan" tried to choose, was keyed one level too narrow, and was removed.
    - **Today.** The rescan flags BOTH same-day twins whenever the day's best beats every earlier day, so the live
      twin is `true` whichever it is.
    - **b1's rule alone would regress that.** Clause (c) flags one twin, so a live loser would carry `false`
      (round 8 I1).
    - **b1 therefore keeps today's outcome with one small pure step.**
      - `exlogTwinPrFlags(entries, flags)` groups rows by `(pushed day, lower-trimmed exercise_name)`. The pushed day is
        resolved as the bundle resolves it: `date`, else the key's day, else the IST day of `created_at`. It is
        computed by a total helper, and a row it cannot resolve stays ungrouped.
      - It gives every member the OR of the group's flags. So the live twin carries `true` exactly when the day held
        the PR, which is today's outcome on the rule's PR.
      - It lives in the push path only; `prFlagsOf` stays per row for b2.
    - **Still open.** Which twin's CONTENT is live is the pre-existing collision. The real fix is merging the twins on
      the device. It joins b2's scope (split table row "b1 round 7 G1"), and an OI is minted in this batch.
  - **The restore** (`_restoreExerciseLogs`, `:972`), after its fetches and just before the row loop:
    - `final t = _exlogTracker; final id = t.enterRestore(); await debugExlogRestoreEnteredHook?.call();`. The hook
      fires once after the enter, outside the loop, and is AWAITED, so a test can hold a restore, including a zero-row
      one (round 5 C4, round 6 E7).
    - In a `finally` after `recordConfirmedAll`: `if (processed > 0) t.markDirty(); t.exit(id);`, then (an ordinary
      exit)
      `_maybeFireExlogFollowUp(t)` in its own try/catch.
    - `processed` counts the loop iterations that passed the `deleted_at` and queued-delete filters: a put, a re-key
      or a local row that won. **Superseded at the B-pass (seat A F2, diagnose 4e1b1a):** it counts a put or a re-key
      only, before the await; a local row that won writes nothing and owes no follow-up.
    - The new code adds no `Future<void> ` declaration at two-space indent inside the method, and keeps the
      `if (_hive.workoutBox.get(logId) == null)` line, so the restore's source slices hold.
    - Under the kill switch the restore still enters and exits; nothing fires.
  - **The restore's fingerprint** (`:1203`): `isPr: logMap['is_pr']`, the cloud's flag (`map['is_pr'] ?? false`).
    The follow-up recomputes: a flag equal to the rule is skipped; a different one re-pushes once.
  - **Untracked writers (stated, round 5 C7).** `ExlogKeyMigrator` and the heal rewrite exlog keys without the
    tracker. They rely on the trailing `syncWorkoutData()` their callers fire (`restoring_screen.dart:416-422`), as
    they do today.
  - **`completed_at`.** A flag-only re-push keeps it.
    - pr-detection's window never re-reads an old row.
    - A row inside the current hour whose flag flips to `true` on the first pass after the update can be announced
      once, late. That is correct by the rule.
  - **Cost.** Every ON pass copies the exlog rows once and runs `prFlagsOf`, synchronously on the UI isolate, like each
    `loadAllExercisePRs` build. Both are timed together.
    - The build measures it per row on the VPS (2,000 synthetic rows, a timing print removed before commit) and
      states the figure with a 5x phone factor in the diagnose doc.
    - Above 50 ms on the phone estimate, the plan comes back before review.
  - **One-time cost.** On the first pass after the update, each row whose rule flag differs from its stored flag
    re-pushes once.
- **B1.3 Kill switch.**
  - `SyncFlags.exlogPushPrRuleEnabled` (`configBox['disable_exlog_push_pr_rule']`), on by default; with the box not
    open, the rule stays ON.
  - OFF runs today's loop with today's expression, enters no tracker and fires nothing.
  - b3 deletes the switch with the rescans (split table).
  - A test asserts the OFF pass pushes the stored flag and leaves `debugExlogTracker.dirty == false` with no live
    entry.
- **B1.4 Unchanged in b1 (stated).**
  - The rescans (`logExercise` / `editLog`), every device reader of the stored flag, and the restore's Hive write of
    the cloud flag are not touched.
  - After b1 the device row and the cloud row may hold different flags. Nothing on the device reads the cloud's, and
    no cloud reader reads the device's.
  - b2 and b3 move the device readers.
- **B1.5 Records.**
  - **Registry:** a new concept `exlog_push_pr_flag`.
    - Writers: `_syncExerciseLogs` and `_buildExlogPushBundle`; the rule is `prFlagsOf`.
    - Readers: the 4e-i-a server readers, each cited by file, method and line range, so
      `check_sot_registry_parity` resolves them (round 6 F6).
    - `sync_methods: [_syncExerciseLogs, _runExlogFollowUp]`, both `Future<void>` declarations (Gate 11).
    - `restore_methods: [_restoreExerciseLogs]`.
    - `behavioral_test_path: test/sync/exlog_push_pr_flag_behavioral_test.dart`, in the same commit (Gate 42).
  - The `sync_exercise_log_payload_hash_index` entry gains the tracker, the follow-up and the contested force-push.
    Its `sync_methods` gains `_runExlogFollowUp` too (round 7 H7), cited with its own line range at the end of
    `sync_workout.dart`.
  - **Docs:** the `lib/core/services/CLAUDE.md` exlog rows, `docs/architecture/sync.md` and
    `docs/naming_conventions.md`. New names to record: `prFlagsOf`, `keyedExlogRows`, `ExlogPushTracker`,
    `exlogTwinPrFlags`, `disable_exlog_push_pr_rule`, `sync_exlog_follow_up`,
    `debugAwaitExlogFollowUpsIfCreated`.
  - The context-artifact budget is re-baselined if a tracked doc drifts. Gate 44 runs in the loop.
  - A diagnose doc, with `related_bugs` citing 4e1a7c.
  - An OI for the twin-row cloud collision (content and flag, round 7 G1), minted with `scripts/mint_oi.sh` and
    carried into b2's scope.
- **B1.6 Tests (each mutated red, the mutation confirmed applied).**
  - **Unit, rule** `test/train/exercise_pr_flags_test.dart` (drafted, green).
  - **Oracle** `test/contracts/pr_flag_one_rule_behavioral_test.dart` (drafted, green).
  - **Unit, twins** `test/sync/exlog_twin_pr_flags_test.dart`:
    - a twin group with one `true` makes all `true`;
    - no twin leaves the flags alone;
    - the pushed day by `date`, by key day, and by `created_at`;
    - an unresolvable row stays ungrouped;
    - a non-String name.
  - **Unit, tracker** `test/sync/exlog_push_tracker_test.dart`:
    - overlap sets dirty (a count);
    - a contested-only debt (recontest while clean): an ordinary exit claims it, a follow-up's own exit does not;
    - only the last exit fires;
    - a restore marks dirty;
    - an unclaimed debt stays;
    - `takeFollowUp` refuses while anything is live, including a pass that never exits;
    - `notePushed` contests only while another entry is live;
    - `recontest`;
    - the restore seq;
    - the exit clamp;
    - termination: a follow-up that enters while nothing else is live and exits leaves `dirty` false.
  - **Push** `test/sync/exlog_push_pr_flag_behavioral_test.dart`, on `SyncHarness`.
    - **Holding upserts (round 8 J4).** The stub server's awaited `beforeWrite` per-table hook
      (`sync_stub_server.dart:126` on main at the time), wrapped by a small ONE-SHOT helper.
      - It matches method POST, the table and a predicate on the body (an `is_pr` value, or a counter over POSTs
        only; the drain's PATCH to the same table never counts), and holds only the first match.
      - It returns a `Completer` to release that write.
      - Rows that edit a row first write the Hive row directly, or await the edit's coalesced pass, and then drive
        passes with `syncWorkoutDataNow`, so no coalesced pass starts at an uncontrolled moment.
    - **Apply order (round 7 H1).** The stub records requests on ARRIVAL, before the hold (`sync_stub_server.dart:422-427` on main at the time)
      and keeps no row state, so "the final row" is undefined. b1 adds to the stub:
      - an apply-order log, appended only once a write's status is decided and is 2xx (rejected or responder-served
        writes are not applied), recording the table, the `on_conflict` columns from the query, the rows (a Map or a
        List body) and a sequence number (round 8 J5);
      - `finalUpsertRow(table, naturalKey)`, the last applied row for a natural key, keyed by the `on_conflict`
        columns;
      - a stub self-test: two held writes released in reverse order are logged in RELEASE order, which proves row 8's
        premise once.

      Rows 8 and 8b assert on that log, and row 8 also asserts that A's old-flag request was APPLIED after B's (the
      premise).
    - **Seams** (`@visibleForTesting` on `SyncService`):
      - `debugExlogTracker`: read the live tracker;
      - `debugExlogSnapshotCount`;
      - `debugExlogPushBetweenRowsHook` and `debugExlogRestoreEnteredHook`: both `Future<void> Function()?`, awaited
        where they are called;
      - `Future<void> debugAwaitExlogFollowUps({Duration timeout})`: loops until no follow-up is pending and the
        tracker has no live entry, or until the timeout;
      - `void debugResetExlogPushForTests()`: a fresh tracker and an empty list;
      - every `Future`/`void` member is added to `sync_service_public_api_snapshot_test.dart`.
    - **Hooks that start a restore** return only once the restore has ENTERED (they await a completer the entered
      hook completes). Two held restores use a list of completers, one per call.
    - **The harness** (`test/sync/sync_domain_skip_harness.dart`, used by about 75 files). Every step is idempotent: a body
      calls `h.tearDown()` and the registered `tearDown` calls it again in about 14 files (round 7 H6).
      - `setUp` calls the reset, even after a previous tear-down timed out.
      - `tearDown` runs these steps in order, each in its own try:
        1. release every hold the test registered on the harness;
        2. `debugAwaitExlogFollowUps(timeout: 5 s)`, which also waits for in-flight passes to exit and drains the
           follow-ups they fire;
        3. null the client override and the uid resolver;
        4. stop the server;
        5. close Hive.

        The client and uid stay set until the follow-ups are done, so a wanted follow-up is never dropped
        (round 6 F3).
      - The extra wait is zero for a test with no exlog work, and at most 5 s for a stuck one.
    - **Tests outside the harness (round 7 H4, round 8 J1).** About 30 files run restores or `syncWorkoutDataNow` with
      their own Hive setup. The shared teardown helpers wait for follow-ups, but must NEVER construct `SyncService`:
      its constructor attaches listeners and registers `_onUserChanged`, which would change about 264 unrelated test
      files.
      - So the tracker and the follow-up list live in a static holder, and a static
        `SyncService.debugAwaitExlogFollowUpsIfCreated({Duration timeout})` returns at once, with no timer and no
        await, when nothing was ever created or nothing is pending (safe under `testWidgets` FakeAsync).
      - Both helpers call it before `closeAll`, inside a try that never throws: `tearDownHiveForTests`
        (`test/helpers/hive_test_setup.dart`) and `wwsTestTeardown`
        (`test/workout_write_service/helpers/wws_test_setup.dart`).
      - The harness keeps its own explicit wait (it releases holds first); the helper's is the safety net.

    | # | Case | Observed | Mutant it reddens |
    |---|---|---|---|
    | 1 | a stored `false` on a first-ever bodyweight row; a stored `true` on a lower later row | upserted `is_pr` true / false | the ON path pushes `log['is_pr'] ?? false` |
    | 2 | an unchanged second pass; a flag-only change | 0 upserts; 1 upsert, equal `completed_at` | (pins the claims) |
    | 3 | a pass while a restore is held after its enter | no upsert, `debugExlogSnapshotCount` unchanged, tracker dirty; after the release, exactly one follow-up and the final flags upserted | the start-of-pass restore skip dropped (the snapshot count rises) |
    | 4 | a restore enters between two rows of a pass (the pass hook starts a held restore and waits for its enter) | the pass stops after the first row; the follow-up pushes the rest | the in-loop check removed entirely |
    | 4b | a restore enters AND exits between two rows (the hook runs a whole restore that writes a row) | the pass stops; one follow-up after the pass exits pushes the rule flags | the `restoreSeq != seq` leg dropped (round 7 H2) |
    | 5 | two restores, one with zero rows, both held at the enter hook | one follow-up, only after the second release | firing while a restore is live |
    | 6 | a restore that only re-keys a stale-key row, no pass running (dedupe ON) | a follow-up fires and upserts the re-keyed row's rule flag | dirty only on puts |
    | 7 | a restored row whose cloud flag equals the rule / differs; 7b a restore adds an older, higher row | 0 / exactly 1 upsert, by the follow-up; the local row's flag upserted `false` | the restore fingerprint from the rule flag; the follow-up never fired |
    | 8 | pass A (`syncWorkoutDataNow`) is held on row R's upsert; an edit flips R's rule flag; pass B pushes R (the new flag) and is held on a LATER row; A's R upsert is released, lands, A commits; B is released and commits LAST, so the stored fingerprint equals the live one (asserted) | the follow-up force-pushes R, and the final stub row has the new flag | `forcePush` not passed; `notePushed` never contesting |
    | 8b | as 8, but A commits last | the follow-up re-pushes R by fingerprint | (the weaker order; pins it) |
    | 9 | an edit between two rows of a direct `syncWorkoutDataNow` pass, plus a second direct call | the pass pushes the snapshot content and flag; the follow-up pushes the new state | the loop over live keys; the overlap dirty dropped |
    | 10 | a row deleted between rows | not upserted | `containsKey` dropped |
    | 11 | two overlapping passes on the old tracker, then a user change before they exit | no follow-up for the new user | `identical` dropped |
    | 12 | kill switch OFF: a pass and a restore | the stored flag upserted; the tracker has no live entry and is not dirty | OFF entering the tracker |
    | 13 | a follow-up skipped by a held restore (contested `{R}`) | after the release, the next follow-up still force-pushes R | `recontest` dropped |
    | 14 | a follow-up handed `{R}` throws before its loop (a seeded malformed `pending_exlog_deletes` entry makes `PendingExlogDeletes.read` / the casts throw) | no self re-fire; the NEXT ordinary pass's exit claims `{R}` and the follow-up force-pushes R | the finally's recontest dropped; the ordinary-exit claim of a contested-only debt dropped (round 8 I3) |
    | 14b | as 14, with the malformed entry left in place | after one ordinary pass: exactly one follow-up attempt, no loop | the follow-up's own exit claiming a contested-only debt |
    | 15 | the tracker is replaced (user change) while the drain's PATCH is held (one pending delete seeded; `SingletonLifecycleRegistry.notifyUserChanged`) | the pass exits the OLD tracker; the new one has no live entry | the tracker read after the drain (round 7 H5) |
    | 18 | an unchanged row during an overlap (a fingerprint skip) | `contested` stays empty (tracker read) | contest on `pushIfChanged == true` |
    | 19 | row 8's interleaving with A's set upsert failing after its summary landed | the follow-up force-pushes R; the final row has the new flag | contest only on a confirmed push |
    | 20 | twins: canonical "bench press" 80 kg and a legacy key "Bench Press" 100 kg on day D, pushed in both orders | both upserts carry `is_pr` true; the final row is `true` | `exlogTwinPrFlags` dropped (round 8 I1) |
    | 16 | one row with a non-String `date` among good rows | the good rows push; the bad one is reported as today | (pins today's per-row catch) |
    | 17 | termination: a pass overlapping a held restore, then both released | exactly the expected upserts, and `debugAwaitExlogFollowUps` returns within 2 s | a follow-up that re-fires itself |

    The `pausedForSimulation` guard is kept but has no case (the sim clears it before its awaited pass).
- **B1.7 Pins and gates.**
  - **Fixtures to the honest flag** (never a looser assertion):
    - `exlog_restore_fingerprint_l1a3_behavioral_test.dart:32`;
    - `exlog_migrator_keeps_restored_fingerprints_test.dart:75,121`;
    - `sync_skip_index_incremental_flush_test.dart:553`.
  - **Await the follow-ups.** Tests whose restore now fires a follow-up before their own `clear()` or count call
    `debugAwaitExlogFollowUps` first. These are:
    - l1a3;
    - candidates: `exlog_restore_u2_behavioral_test.dart`, `server_pr_value_parity_test.dart:69`,
      `restore_legacy_paging_behavioral_test.dart:582-589` and `pr_list_follows_restore_tick_behavioral_test.dart`.

    A test that calls `h.tearDown()` in its body (for example `exlog_restore_u2_behavioral_test.dart:93`) gets the
    same waits there.
  - **Other candidates:** `exlog_push_u3_behavioral_test.dart`, `exlog_delete_u4_behavioral_test.dart`,
    `sync_exercise_log_payload_hash_index_writer_to_reader_test.dart`, the other flush fixtures.
  - **Source slices to repoint, never loosen:**
    - `_syncExerciseLogs`:
      - `exlog_tombstone_delete_writer_to_reader_test.dart:255-262`;
      - `completed_at_preservation_test.dart:97-118`;
      - `hive_field_name_exlog_writer_to_reader_test.dart:105`;
      - `sync_fanout_contract_test.dart:51`;
      - `sync_onconflict_natural_key_test.dart:40`;
      - `sync_exlog_no_library_id_test.dart:36`.
    - `_restoreExerciseLogs`:
      - `restore_field_canonical_test.dart:34-37`;
      - `restore_keys_deterministic_test.dart:19-28`;
      - `restore_round_trip_field_coverage_test.dart:48`;
      - `restore_local_wins_additive_test.dart:99-101`.
    - The bundle:
      - `duration_seconds_aggregate_populated_test.dart:95-99`;
      - `workout_log_exercises_cumulative_reps_test.dart:82-87`.
    - No new `Future<void> ` declaration at two-space indent inside either method. The new helpers go after the end
      of `_restoreExerciseLogs`, at the END of `sync_workout.dart`.
  - **Gates:**
    - G1 (`check_sync_hash_skip_atomicity`), Gate 11, Gate 42, Gate 44 and the budget check;
    - `sync_service_public_api_snapshot_test.dart`, with `debugAwaitExlogFollowUps` and
      `debugResetExlogPushForTests` named.
  - **The full list** of other reds comes from the PR's CI run (`land_pr.sh --ci-only`), each with its cause.
- **Execution:** inline (one writer of shared files).

### 4e-i-b1 round 9 folds (2026-12-03; seats K design, L tests; these SUPERSEDE the round-9 spec above where they differ)
Round 9 found no P0.
- **Design: converged.** Seat K could not build any history or interleaving with a wrong pushed flag or a lost push.
  Seat L's one design point (L6) is folded below.
- **Tests and consistency:** the rest are fixes to test mechanics and to internal consistency.

The plan is converged after this fold; the build starts from it.

- **K2 / L3, kill switch.** OFF restores do not enter the tracker at all, so OFF never marks dirty and leaves no debt
  for the first ON exit. Row 12 asserts this after a row-writing restore under OFF: the tracker has no live entry and
  is not dirty. Mutant: the OFF restore enters the tracker.
- **K5, the tracker that issued the follow-up.** It is `_runExlogFollowUp(t, contested)`.
  - After `await _ensureSessionOpen()`: when the session is null, `t.recontest(contested); t.markDirty()` and
    return (K8).
  - When `!identical(t, _exlogTracker)` (the user changed during the await), `t.recontest(contested)` and return.
  - Otherwise call `_syncExerciseLogs(uid, forcePush: contested, followUp: true, tracker: t)`. The pass uses the
    passed tracker instead of reading `_exlogTracker`; an ordinary pass reads `_exlogTracker` as its first statement.
  - The one signature is `_maybeFireExlogFollowUp(t, {bool byFollowUp = false})`.
- **K7, the restore.** The tracker enter sits after the fetches. The row loop and `recordConfirmedAll` get their own
  inner `try { ... } finally { if (processed > 0) t.markDirty(); t.exit(id); _maybeFireExlogFollowUp(t); }`, so a throw
  inside the loop still exits and fires. New row 22: a put that throws inside the loop still exits, and the follow-up
  fires.
- **K6, `loopDone`.** It is set by the loop's LAST statement after the final entry. Every stop (abort, seq change) is
  a `break` before it.
- **K3 / K4 / L6, twins.**
  - **Server side, stated precisely.**
    - Write side: migration 155's `single_live` trigger is exact-case on `exercise_id` and tombstones only live
      siblings with a DIFFERENT `set_number`. Same `exercise_id` with the same count is one natural key, last write
      wins.
    - Read side: `liveSummaryRows` keys `(user, workout_log_id, lower(exercise_id))`, untrimmed, and picks the highest
      `set_number`, then the highest id.
  - **The OR's group key** is `(pushed day, lower(pushed exercise_id))`, with no trim, exactly the reader's key.
    - The pushed `exercise_id` is the bundle's: the raw `exercise_name`, else the Hive key.
    - So "Bench Press " and "bench press" are two reader keys and are NOT ORed (the reader shows both).
  - **Wording.** "Keeps today's outcome" and "as before b1" are dropped. Before b1 the stored flag was per row, per
    write and weight-only. Now the OR gives every candidate live twin the day's flag, whichever twin the reader
    picks, which is better than before b1.
  - The doc comment of `exlogTwinPrFlags` and its unit test are fixed the same way.
  - **K10, stated divergence.** A row with no `date`, a key day D and `created_at` on D0 is ruled on D0 but pushed
    under D. If it is the PR on D0, the OR also flags its twin X on D. This is bounded by the R11 divergence, and one
    unit case pins it.
  - Row 20 uses one exact name under two Hive keys (a legacy key and a canonical key of the same day, the same count),
    which is one natural key, last write wins, and the final row `true` in both orders. Row 20b adds a case twin
    ("Bench Press" / "bench press"): two natural keys, both pushed `true`.
- **Rows 14 / 14b (K1 / L1).** A malformed `pending_exlog_deletes` entry is filtered by `PendingExlogDeletes.read`
  and never throws, so the throw comes from a seam the code calls.
  - **Row 14:** `debugExlogPushBetweenRowsHook` throws inside a follow-up handed `{R}` (seed at least two rows so the
    hook runs). `loopDone` stays false, the finally recontests R, and the follow-up's own exit does not claim it. The
    next ordinary pass (the hook cleared) exits alone, claims `{R}` and fires a follow-up that force-pushes R.
    Mutants: the finally's recontest dropped; the ordinary-exit claim of a contested-only debt dropped.
  - **Row 14b:** the hook keeps throwing. After one ordinary pass there is exactly one follow-up attempt and no loop.
    Mutant: a follow-up's own exit claims a contested-only debt.
  - **New row 21:** the session is null when the follow-up resolves the user. R is recontested and the tracker marked
    dirty; the next ordinary exit fires. Mutant: the `markDirty` dropped.
- **L2, row 19 dropped.** The interleaving cannot isolate contest-by-attempt: the other pass that pushed R was live
  and contested R itself, and A's failed attempt forgets R.
  - Contest-by-attempt stays, because a skip must never contest; row 18 pins that and kills "contest on
    `pushIfChanged == true`".
  - The plan records that attempt-versus-confirmed has no distinguishing case.
- **L8, the mutant column.**
  - Rows 4 and 4b name the same mutant, "the in-loop seq check removed"; 4b is kept for its scenario.
  - Row 17 pins termination; its mutant is "`takeFollowUp` claims while an entry is live".
  - Rows 2 and 16 pin claims and have no mutant.
  - The B1.6 heading means: each listed mutant reddens its row.
- **L4, state and seams.**
  - The tracker and the follow-up list live in a static holder `ExlogPushState` in the pure
    `lib/core/services/sync/exlog_push_tracker.dart`, which has no imports. It also holds the static
    `debugAwaitExlogFollowUpsIfCreated({Duration timeout = const Duration(seconds: 1)})` and `debugReset()`.
  - The teardown helpers import only that file, so they never pull in `sync_service.dart` and never construct
    `SyncService`.
  - When nothing is pending, the call is not `async` and returns `Future.value()`; the caller's `await` costs one
    microtask.
  - Both helpers call it as their FIRST statement (before `GuardedBox.testBypassOwnership = false` and the uid reset),
    then `ExlogPushState.debugReset()`, inside a try that never throws.
  - `_onUserChanged` replaces the tracker as its FIRST statement, as with b4e7a1, so an earlier throwing callback
    statement cannot leave the old tracker in place.
  - The hook fields live in the same holder, not in the `SyncServiceWorkout` extension.
  - `sync_service_public_api_snapshot_test.dart` is at `test/contracts/`.
- **L5, hold dispatcher.** The test helper is a dispatcher over a list of holds, each with its own method (POST or
  PATCH), table and body predicate, so rows 8 and 15 can hold two writes on one table.
  - Row 15 asserts WHILE the drain's PATCH is held: the old tracker has one live entry and the new one has none.
    Mutant: the tracker read after the drain.
- **L7, the apply log.** Only the default upsert branch and the `return=representation` branch log. Responder-served
  writes and PATCH writes never log. `finalUpsertRow` reads upserts only.

### 4e-i-b1 round 10 cost fold (2026-12-03, at build; B1.2 "Cost" sent the plan back; seat M folded)
- **First measurement (VPS, aarch64, 4 cores, 2,000 synthetic rows over 10 names, steady state, median of 20 runs).**
  - One ON pass computed the snapshot copy (4.5 ms), `prFlagsOf` (10.0 ms) and the twin OR (1.0 ms) in ONE synchronous
    block: 15.4 ms, about 77 ms with the 5x phone factor, over the 50 ms bar.
  - The rule's cost is the app's own per-row helpers (`exercisePrValueOfRow`, `exercisePrDayOfRow`), the work
    `loadAllExercisePRs` does on every build; b1 does not change shared code.
- **Fold 1, the rule pauses.** The rule runs a name group at a time with a pause between groups (`prFlagsOfYielding`,
  one body with `prFlagsOf`: a private `_PrFlagsRun`), and the pass pauses once after its ONE synchronous snapshot
  copy. The rule reads only that copy.
  - A restore that enters during a pause moves `restoreSeq`; the loop's seq check runs at every row, the first
    included, so the pass stops before its first push and marks the tracker dirty, as in row 4b.
  - An edit during a pause is the snapshot's own overlap case: the edit's pass contests what it pushes.
  - A delete during a pause is skipped by `containsKey`.
- **Seat M (round 10, no P0/P1; all five folded).**
  - **F1 (P2), the real longest block.** A fingerprint skip completes on a microtask, so a mostly-unchanged history
    walks every row in one synchronous block. Measured as the longest gap a 1 ms timer sees during a whole steady-state
    pass (every row skipped): about 200 ms with the kill switch OFF (today's loop) and about 211 ms ON before the fix.
    Fix: the ON loop lets the event loop run every `kExlogPushYieldEvery` (25) rows; the seq check still runs at every
    row. OFF stays byte-identical. Row 24 pins the yield with a timer canary; removing it reddens row 24.
  - **F2 (P2), a user change during a pause.** The boxes may be closed when the loop starts. After the rule, the pass
    returns when `ownerChangedSince(userId)` (as an abort); the old tracker is no longer current, so nothing fires.
    Row 23d; removing the guard reddens it (a closed-box throw).
  - **F3 (P2), no test saw the window.** `ExlogPushState.debugRulePauseHook` replaces the pauses. Rows 23a-c: a restore
    entering and exiting in the pause (reading `restoreSeq` after the pause reddens 23a), an edit with its own pass in
    the pause, a delete in the pause.
  - **F4 (P3), the default pause.** A unit case schedules a timer before the call and asserts it fires first; a
    microtask-only default reddens it.
  - **F5 (P3), totality.** A row whose value, day or cardio check throws (a non-String `logging_type`) has no value;
    before the fix one such row failed every ON pass. Unit case; removing the per-row guard reddens it.
- **Seat N (round 10, second seat, on the post-fold state; no P0/P1; all folded).**
  - **N1 (P2).** The every-25-rows yield was the first await a fingerprint skip can reach, so a user change during it
    met a closed box at `containsKey`. After the yield the pass returns when the owner changed (before any box read,
    the commit included). Row 24b; removing the check reddens it.
  - **N2 (P2), loose pins.** Row 24 now pins the cadence exactly (timers scheduled at rows 1 and 26 fire at the yields
    of indexes 25 and 50, not before) and `kExlogPushYieldEvery == 25`; row 24c pins (presence only) that the OFF loop
    never yields; row 23e uses ONE name so the post-snapshot pause is the only window. Each mutant (a yield only at
    25, the stride 100, the OFF loop yielding, the post-snapshot pause removed, the yield's owner check removed) is red.
  - **N3 (P2), the bound.** The rule paused only between name groups, so a history of one exercise ran the whole rule
    in one block: 15.5 ms median, 18.6 ms max at 2,000 rows of one name (about 78-93 ms on the phone estimate). The
    group walk now also pauses every `kPrFlagsRowsPerStep` (250) rows (`flagGroupSteps`, a `sync*` step list that
    `prFlagsOf` drains without pausing: one body). A unit case pins 2 pauses for a 600-row group and the same result.
- **After the folds (whole steady-state pass, every row fingerprint-skipped, longest gap a 1 ms timer sees).**
  - 2,000 rows over 10 names: 6.4 ms median, 8.2 ms max (about 32-41 ms on the phone estimate).
  - 2,000 rows of one name: 7.6 ms median, 9.1 ms max (about 38-45 ms).
  - OFF (today's loop): about 198-209 ms in both shapes.
  - Not measured: a first pass that pushes (each push awaits the network, so it yields per row), the `SyncSkipIndex`
    constructor and `commit` (map copies of the fingerprint index, linear and pre-existing), histories far above
    2,000 rows (the snapshot copy is linear: about 2.7 ms per 1,000 rows here).
- **Tests.** The oracle asserts the yielding form equals `prFlagsOf` on all 300 histories; a unit case pins one pause
  between groups and none inside one.

### 4e-i-b2 split at plan time (2026-12-03): b2a device readers, b2b OI-567
b2 as routed (the device readers plus OI-567, the twin rows) is two changes of different risk:
- **b2a, the readers** (this spec): every device reader of a PR derives from the one rule. No row is written or
  deleted; the risk is a reader showing the wrong thing.
- **b2b, OI-567:** two device rows of one exercise on one workout day become one (a merge that DELETES rows and queues
  cloud tombstones). It is a data-deleting path, so it gets its own plan, tier and review rounds after b2a merges.
Survey at `9f9242c0` (one read-only seat, 2026-12-03): every b2 reader still reads the stored `is_pr` or its own
valuation; `prFlagsOf` returns only `Map<String, bool>` (the round-2 S1 `PrFlag` was never built);
`getExercisePRHistory` has one live caller (`PatternDetector` does not call it, so S6's "keep it for PatternDetector"
is wrong and round-2 R3's "delete it" stands); the receipt values a PR by top-level `weight_kg` or the SUM of reps;
no reader output is pinned for the receipt's PR lines or `exercise_history`. OI-567's sentence "case twins are not
merged anywhere" is stale: `ExlogKeyMigrator` (v8) merges case and whitespace twins that share a `date`, once per
device (b2a corrects the OI text).

### 4e-i-b2a normative spec, round 1 (every device reader of a PR derives from the one rule)
- **A. The rule's details (`lib/features/train/services/exercise_pr_flags.dart`).**
  - `class PrFlag { final bool isPr; final bool beaten; final ExercisePrRowValue? value; final String? day;
    final String text; final PrEarlier? earlierBest; }` and `PrEarlier { double value; String unit; String
    loggingType; String text; String? day; }` (immutable, `const PrFlag.none`).
  - `Map<String, PrFlag> prFlagDetailsOf(keyedRows)`: the SAME body as `prFlagsOf` (`_PrFlagsRun` records the details
    while it walks; no second walk, no second rule). `prFlagsOf` and `prFlagsOfYielding` keep their signatures and
    results (b1's push is unchanged; the oracle `pr_flag_one_rule_behavioral_test.dart` gains "the bool map equals the
    details' `isPr`").
  - `value` / `day` are the row's own (`exercisePrValueOfRow`, `exercisePrDayOfRow`); `text` is
    `ExercisePR(...).formattedValue` built from the row's value exactly as `loadAllExercisePRs` builds it (one
    formatter, no new one); a row with no value has `text: ''`.
  - `earlierBest` = what the row had to beat: the greater of the undated floor and the best dated value on a strictly
    earlier day (the row that set it, `day: null` for the floor). `beaten` = `isPr && earlierBest != null &&
    earlierBest.value > 0` (S1's badge/banner rule, for b3; b2a does not read it).
  - Malformed, nameless or valueless rows: `PrFlag.none` (`isPr: false`). Total: never throws.
- **B. One keyed provider (`lib/features/train/providers/home_provider.dart`, beside `allExercisePRsProvider`).**
  - `exercisePrFlagsProvider` (a `Notifier<Map<String, PrFlag>>`): watches `authUserIdTokenProvider` (`'<anon>'` gives
    `const {}`), `restoreCompletedTickProvider` and `allExercisePRsProvider` (so every existing invalidation of the PR
    list rebuilds it: `train_provider.dart:2720`, `edit_workout_log_sheet.dart:147`, `graduation_screen.dart:480`,
    `day_rollover_service.dart:341`, `day_swap_provider.dart:86`, `workoutSurfaceProviders`); returns
    `prFlagDetailsOf(WorkoutReadService.keyedExlogRows(box))`. One whole-box pass per rebuild, never per widget build.
  - **Freshness (round-2 R4):** every writer of an `exlog_` row must leave the provider fresh before a reader shows it.
    The build names each writer and where the PR list (hence this provider) is invalidated after it: `logExercise`
    (active workout, coach log), `editLog`, `deleteLog`, `moveExerciseLogs`, the restore (tick), `ExlogKeyMigrator`
    and the heal (before the UI / the tick). A writer with no invalidation today gets one (the Train rows read the
    STORED flag today, which `logExercise` writes synchronously, so a missing invalidation would be a regression the
    stored flag never had).
- **C. Keyed day reads.** `WorkoutReadService.exerciseLogEntriesForIstDate(istDate)` returns the same rows as
  `exerciseLogsForIstDate` (same index-then-scan order) as `MapEntry(key, row)`; `exerciseLogsForIstDate` becomes
  `.map((e) => e.value)` of it (byte-identical output, pinned). `WorkoutRepository.getExerciseLogsForDate` already
  injects `id` = the Hive key on both paths.
- **D. Kill switch `configBox['disable_device_pr_rule']`** (`SyncFlags`-style getter, default ON = the rule; a stored
  `true` = today's readers byte for byte, the old code paths kept). It governs every reader below and nothing in the
  push (b1 keeps `disable_exlog_push_pr_rule`). b3 deletes both switches with the rescans (b3 table row "b1 round 3
  Q5" extended).
- **E. The readers (each reads the provider, or the details computed once by its caller).**
  - **Receipt** (`WorkoutReceiptData.fromExerciseLogs`, `workout_receipt_card.dart:320`, PR lines `:428-487`): a new
    optional `Map<String, PrFlag>? prFlags`. ON: a PR line is a session row whose key's `isPr`, printed
    `<name> — <flag.text>`; when the receipt merges same-name rows (`mergedWith`), the line uses the merged rows' PR
    with the highest value. The three call sites (`home_screen.dart:873`, `day_detail_sheet.dart:395`,
    `completion_sheet.dart:127`) pass `ref.watch`/`ref.read(exercisePrFlagsProvider)`. The receipt's rows need their
    keys: the index path has them; the scan fallback is moved onto `exerciseLogEntriesForIstDate`'s keyed rows. OFF:
    today's lines. `fromActiveWorkout`'s `detectedPRs` (the banner, b3) is untouched.
  - **Train rows** (`expanded_exercises.dart:44`, `:114`; `exercise_preview_sheet.dart:44`, `:259`): `isPr =
    flags[key]?.isPr ?? false`, the key from `log['id']` (`getExerciseLogsForDate`) or the keyed day read.
  - **Snapshot exercise rows** (`ai_snapshot_builder.dart:1283`, `snapshotLoggedExercise`): an optional `bool? isPr`
    argument; `_buildWorkoutSnapshotForDate` passes `details[key]?.isPr` (it already walks the day's index keys). Null
    (OFF) keeps `log['is_pr'] ?? false`.
  - **Snapshot PR summary (S5)**: `buildAiContext` computes `prFlagDetailsOf` ONCE (OFF: not at all) and passes it to
    `_getPRTimelineSummary(details)` and the top-level fields (today the summary walks the box three times per build,
    `:296`, `:201`, `:202`).
    - `total_prs` = the count of `isPr` rows.
    - `recent_prs[]` = per name key, the newest `isPr` row (by `day`, then the name), at most 5, newest first, each
      `{exercise, set_date, pr_value, pr_unit, text, weight, reps}`: `exercise` the row's stored name; `set_date` =
      `flag.day`; `pr_value` / `pr_unit` / `text` from the flag; `weight` = `pr_value` for `weight_reps` /
      `weighted_bodyweight`, else null; `reps` = `AiCoachRepository.prSetRepsForExlog(row)` for those types, else null.
    - Top level: `recent_pr_exercise`, `recent_pr_weight` (the entry's `weight`), NEW `recent_pr_text`,
      `recent_pr_date`; each an explicit null with no PR. The two new keys go into `ai_coach_repository.dart:299-300`
      (null map and `_snapshotContractKeyManifest`), `docs/snapshot_contract.yaml` (with the stale cites fixed),
      `closeout_snapshot_keys_test`, `snapshot_contract_consolidated_test.dart:316-328`.
    - OFF: today's summary and fields (the two new keys stay null).
  - **`exercise_history` (S6, `ai_snapshot_builder.dart:484`)**: a new `WorkoutRepository.exerciseValueHistory(name,
    {int days = 90})`: every name key that CONTAINS the detected name (round-2 R3: `_detectExerciseName` returns
    "bench press"; today's substring match is kept), per name key and IST day the day's best row (the rule's day
    value), within `days` of today (IST), newest first, cap 20 per answer; each record `{exercise, date, value, unit,
    text, is_pr}` (`is_pr` from the details). `records` keeps its name. OFF: `getExercisePRHistory`, kept verbatim
    until b3 removes the switch (no other caller).
  - `personal_records`, `PrSnapshot`, `pr_series_provider` and `graduationStatsProvider` already read the app's PR list
    (`loadAllExercisePRs`); unchanged.
- **F. Cost.** The provider: one whole-box pass per rebuild (the PR list's own rebuilds); the snapshot: one pass
  replacing three. Measure the provider's build on 2,000 rows (expected the same order as the rule's 10 ms) and state
  it; it runs on rebuild, not per frame.
- **G. Tests (each behavioural, each with the old output as its mutant).**
  - Details: per-row fields against hand-built histories (ties, undated floor, same-day pairs, cardio with and
    without km); `earlierBest` / `beaten`; the oracle: `prFlagsOf == details.isPr` on the 300 generated histories,
    and the newest `isPr` detail of each name equals `loadAllExercisePRs()`'s value, text and day when the app's PR is
    dated.
  - Provider: rebuilds after each writer of B; `'<anon>'` gives `{}`; a restore tick rebuilds.
  - Each reader (receipt, Train rows, preview, snapshot rows, summary, top-level fields, `exercise_history`): a fixture
    whose stored `is_pr` contradicts the rule (a stored `true` on a non-PR and a stored `false` on a PR, plus a
    non-weight PR); ON shows the rule; OFF shows today's output byte for byte.
  - Pins to repoint (survey section 5): `snapshot_cardio_fields_test`, `today_workout_reads_logged_contract_test:89-162`,
    `snapshot_keys_test:99`, `closeout_snapshot_keys_test:33-130`, `pr_snapshot_uses_pr_set_reps_test`,
    `snapshot_contract_consolidated_test.dart:316-328`; the provider joins every invalidation-list test that lists
    `allExercisePRsProvider` (`workout_surface_invalidation_test`, `cold_start_day_rollover_test`,
    `pr_list_follows_restore_tick_behavioral_test`, `signed_out_provider_rebuild_behavioral_test`).
- **H. Records.** SoT concept `device_pr_rule_readers` (writers: the rule; readers: each of E), naming row, nested
  `lib/features/train/CLAUDE.md` and `lib/features/ai_coach/CLAUDE.md` rows, the OI-567 text fix.
- **Out of scope:** b2b (OI-567 twin merge); b3 (badge, banner, morning alert, deleting the rescans, the read ban and
  both switches); 4e-ii, 4e-iii, 4f.

### 4e-i-b2a normative spec, v2 (after round 1; SUPERSEDES "round 1" above)
Round 1 (seats 1 and 2, 2026-12-03): no P0; P1s on the receipt's rows, freshness, the two day reads, the snapshot
plumbing, reps against weight, the details' semantics and how a reader knows the switch is off. Each is answered
below (`[1.n]` = seat 1 finding n, `[2.n]` = seat 2).

- **A. The rule's details (`lib/features/train/services/exercise_pr_flags.dart`).**
  - `Map<String, PrFlag> prFlagDetailsOf(keyedRows)` runs the SAME `_PrFlagsRun` walk with a `recordDetails` switch;
    `prFlagsOf` / `prFlagsOfYielding` pass `false` and are unchanged in output and work (no `ExercisePR`, no text, no
    extra record on the push path) [2.3.5]. Pinned: `prFlagsOf(h) == {k: details[k].isPr}` on the oracle's 300
    histories, plus b1's push tests unchanged.
  - `PrFlag {bool isPr; ExercisePrRowValue? value; String? day; double? repsAtValue; PrEarlier? earlierBest; bool
    beaten; String get text}`; `PrEarlier {double value; String unit; String loggingType; String? day; String get
    text}`; `PrFlag.none`. Determinate [2.3]:
    - every row with a value carries `value`, `day` (null when undated) and `repsAtValue`; a row with no value, no name
      or a malformed shape is `PrFlag.none`;
    - `earlierBest` is set ONLY on an `isPr` row: the greater of the undated floor row (the first walked on equal
      values) and the best row of a strictly earlier day; on a tie between the floor and an earlier day's best, the
      floor wins ("before everything"); null when neither exists;
    - `beaten = isPr && earlierBest != null && earlierBest.value < value.value` (a row that only TIES the floor is a PR,
      not a beaten one) [1.6, 2.3.4];
    - `text` is a getter: `ExercisePR(exerciseName: '', loggingType, bestValue, date: <day or epoch>, unit:
      statedUnit).formattedValue` inside its own try; a throw (NaN, infinity) gives `''` and never changes `isPr`
      [2.3.6]; computed only when read;
    - `repsAtValue` = the reps of the set at the flag's own value for `weight_reps` / `weighted_bodyweight` (the
      helper `_repsAtWeight` in `exercise_pr_series.dart` made public as `exercisePrRepsAtValue`), null otherwise or
      with no per-set detail [2.2].
- **B. One provider, fresh from the box itself (`lib/features/home/providers/home_provider.dart`, declared at EOF so
  no registry range shifts) [1.7, 2.7].**
  - `devicePrFlagsProvider`: a `Notifier<DevicePrFlags>`; `DevicePrFlags {bool ruleOn; Map<String, PrFlag> byKey}`.
    OFF (switch engaged): `ruleOn: false`, `byKey: {}` and every reader uses today's code. ON: `byKey =
    prFlagDetailsOf(keyedExlogRows(box))`. `'<anon>'`: `ruleOn` as the switch says, `byKey: {}` [2.4].
  - Freshness without a writer list [1.2, 2.10]: the build watches `authUserIdTokenProvider` and
    `restoreCompletedTickProvider`, and subscribes to `workoutBox.watch()` filtered to `exlog_` keys; events are
    coalesced (one `Timer(Duration.zero)` per burst) into ONE `ref.invalidateSelf()`; the subscription is cancelled in
    `onDispose`; a stream that ends (the box closed) also invalidates once. Every writer, the unawaited
    `_healMismatchedExerciseLogs` (`auth_session_bootstrapper.dart:1139`) and `dev/simulation_service.dart` included,
    is covered by construction. Residue stated: a box reopened under the same owner with no token or tick change is
    picked up at the next tick or auth change.
  - The writer table seat 1 built (round 1 F2) goes into the diagnose doc as the audit; the box subscription makes it
    a check, not a dependency.
- **C. Keys.** The receipt keeps its own row selection and takes the key from its `logId` (index or synthesized `ks`
  list; nothing moves) [1.1, 2.1]. The DONE-day Train row and the preview chip read
  `WorkoutRepository.getExerciseLogsForDate` (`id` = the Hive key on both paths). The rest-day rows and the not-done
  preview rows read `exerciseLogsForIstDate`, which carries no key: a keyed sibling
  `WorkoutReadService.exerciseLogEntriesForIstDate` (same index-then-scan order, the same rows), and
  `exerciseLogsForIstDate` returns its values (output pinned byte for byte) [1.3].
- **D. Kill switch `configBox['disable_device_pr_rule']`**, its getter in a new
  `lib/features/train/services/device_pr_rule_flag.dart`; read ONCE, synchronously, at the top of each entry point
  (the provider build, `buildAiContext`, `enrichContextForQuery`), never per row or per widget [1.4, 2.4, 2.11]. It
  does not touch b1's push (the push path is unchanged by A). b3 deletes it with `disable_exlog_push_pr_rule` and the
  rescans.
- **E. The readers.**
  - **Receipt** (`WorkoutReceiptData.fromExerciseLogs`, `workout_receipt_card.dart:320`; PR lines `:428-487`): new
    optional `DevicePrFlags? prFlags`; null or `ruleOn: false` = today. ON: rows keep today's selection and merge; PR
    lines are grouped by the receipt's own `seen` name key: one line per name, the receipt's flagged row of that name
    with the highest value, `<name> — <flag.text>`. A name with no flagged row in this receipt gets no line, also when
    its twin outside the receipt's `workoutLogId` scope is flagged (stated; b2b) [1.1]. Callers [1.1, 2.10]:
    `day_detail_sheet.dart:395` and `completion_sheet.dart:127` (its `_showWorkoutReceipt` gets the caller's `ref`;
    the sheet runs after `completeWorkout`'s writes and the box subscription) pass `ref.read(devicePrFlagsProvider)`;
    `home_screen.dart:873` uses only `volume` / `bestLift` and passes nothing.
  - **Train rows** (`expanded_exercises.dart:44`, `:114`; `exercise_preview_sheet.dart:44`, `:259`): ON: `isPr =
    flags.byKey[key]?.isPr ?? false`; OFF: `log['is_pr'] == true`. Watched once per `_TrainScreenState` build.
  - **Snapshot** (`ai_snapshot_builder.dart`). `buildAiContext` reads the switch once and, ON, computes `final details
    = prFlagDetailsOf(keyedExlogRows(box))` once, then the PR summary ONCE (`_prTimelineSummary(details)`), and hands
    both down as PARAMETERS (no mutable field) [2.5]: `pr_timeline_summary` and the two old plus two new top-level
    fields read the one summary (today three walks, `:201`, `:202`, `:296`); `_getTodayWorkout` /
    `_getYesterdayWorkout` / `_buildWorkoutSnapshotForDate` take an optional `details`.
    `_topLevelTodayWorkoutName()` keeps its signature (it needs no PR; pins `snapshot_contract_consolidated_test:317,
    351` stay). OFF: today's calls verbatim.
    - Exercise rows: `snapshotLoggedExercise(log, {cardioFields, bool? isPr})`; ON passes `details[key]?.isPr ??
      false` (never null, so the stored flag cannot leak for a non-`exlog_` index entry); OFF passes null = today
      [2.4].
    - `pr_timeline_summary` ON: `total_prs` = the count of `isPr`; `recent_prs[]` = per name key the newest `isPr` row
      (by `day` descending, then name ASCENDING, the PR list's order), at most 5, each `{exercise, set_date, pr_value,
      pr_unit, text, weight, reps}`: `exercise` the row's stored name, trimmed (the PR list trims) [2.12]; `set_date`
      `= day`; `weight = pr_value` for `weight_reps` / `weighted_bodyweight`, else null; `reps = repsAtValue` (null with
      no per-set detail) [2.2].
    - Top level: `recent_pr_exercise`, `recent_pr_weight` (the entry's `weight`), NEW `recent_pr_text`,
      `recent_pr_date`; explicit null with no PR (OFF: the two new keys null). One edit to `_snapshotContractKeyManifest`
      (`ai_coach_repository.dart:289-300`; there is no separate null map) and a `keys:` entry per new key in
      `docs/snapshot_contract.yaml` (`readers: []`), which `check_snapshot_contract.dart` checks; the drift-section
      cites for `recent_pr_*` are corrected as documentation [2.6]. The new keys are under 60 characters, never
      trimmed.
    - Live server reader: only `morning-alert/message.ts:28-29` (`recent_pr_exercise`, `recent_pr_weight` truthy for
      the kg part). ON, bodyweight / timed / cardio PRs start to produce its "You hit a new PR on X recently!" line
      without a kg part; true, and b3 (S7) adds the date window. No server reader of `pr_timeline_summary`,
      `recent_prs`, `total_prs` or `exercise_history` (grep of `supabase/functions` empty) [1.8, 2 live].
  - **`exercise_history`** (`enrichContextForQuery`, `:470-489`) ON [1.4, 2.8]: when an exercise is detected,
    `prFlagDetailsOf` runs once for that call (one whole-box pass per detected-exercise query, stated) and
    `exerciseValueHistory(details, rows, detected, {days: 90})` (a pure function beside the rule) builds the records:
    name keys = the exact name key when it exists in the box, else every name key that contains the detected name
    (today's substring match); per name key and IST day the day's best row (highest value, first walked on a tie);
    window: `day >= istDateStr(istNow - 90 days)`; newest first (today's reader returned the OLDEST 20, stated as an
    intended change); at most 10 per name key and 20 in all; each record `{exercise, date, value, unit, text,
    is_pr}`. Shape change is safe: no server reader. OFF: `getExercisePRHistory` verbatim (deleted by b3 with the
    switch).
  - Twins: the device shows each row's own flag; the cloud's twin OR (`exlogTwinPrFlags`) can flag a twin the device
    does not, until b2b merges twins (stated residue) [1.5].
  - Unchanged: `personal_records`, `PrSnapshot`, `pr_series_provider`, `graduationStatsProvider` (the PR list).
- **F. Cost.** Provider: one whole-box pass per coalesced burst of exlog writes, auth change or restore tick; measured
  on 2,000 rows and stated. Snapshot: one details pass and one summary replace three summary walks (other walks of
  `buildAiContext` unchanged); `exercise_history`: one pass per detected-exercise query.
- **G. Tests (behavioural; the old output is each one's mutant).**
  - `test/train/exercise_pr_flag_details_test.dart`: every field on hand-built histories (floor ties, same-day pairs,
    a non-flagged day row, cardio with and without km, a NaN weight: `isPr` kept, text empty); `beaten` on a floor tie
    is false.
  - `pr_flag_one_rule_behavioral_test.dart`: `prFlagsOf == details.isPr`; the newest `isPr` detail of each name equals
    the PR list's value, text and day when the app's PR is dated.
  - `test/contracts/device_pr_rule_readers_behavioral_test.dart` (the SoT test name): one fixture where the stored flag
    contradicts the rule (a stored `true` on a non-PR, a stored `false` on a PR, a timed and a cardio PR, a 82.5 kg
    PR), for each reader ON (the rule) and OFF (today byte for byte): receipt (also a twin and a `workoutLogId`-scoped
    case), Train rows, preview, snapshot rows, summary, top-level fields, `exercise_history` (window edge days, the cap,
    a substring name, newest first).
  - Provider: a put, an edit and a delete of an `exlog_` row each rebuild it once per burst (a 50-row burst rebuilds
    once); a non-`exlog_` put does not; `'<anon>'`; the tick; OFF.
  - Pins repointed (each with its reason): `snapshot_cardio_fields_test`, `today_workout_reads_logged_contract_test:
    89-162`, `snapshot_keys_test:99`, `closeout_snapshot_keys_test:33-130` (a lone first `is_pr: false` Squat IS a PR
    under the rule: the fixture's expectation changes, not the code), `pr_snapshot_uses_pr_set_reps_test`,
    `snapshot_contract_consolidated_test:316-328`, `server_text_snapshot_paths_test:283` (the bench fixture inside the
    window). Train row widget tests that now build the provider (`train_past_week_in_place_behavioral_test`,
    `train_logged_so_far_behavioral_test`, `past_week_scale_guard_test` with its 3,700-row budget) get a Hive-backed
    provider or an override, and the budget is re-measured [2.9]. The provider joins the invalidation-list tests that
    list `allExercisePRsProvider` where they enumerate PR providers.
- **H. Records and tier.** Tier platform (`exercise_pr_flags.dart` is platform; ai_coach and core/services account):
  full pipeline, record `docs/plan-reviews/<branch>.md` with `bpass: accepted` [2.11]. SoT: new concept
  `device_pr_rule_readers`; `exercise_personal_records` re-ranged and its `class_constraints` amended
  ("allExercisePRsProvider is the only UI read path for the PR LIST; per-row PR flags come from
  devicePrFlagsProvider"); naming rows; nested `lib/features/train/CLAUDE.md` and `lib/features/ai_coach/CLAUDE.md`;
  the OI-567 text fix (the v8 migrator merges same-`date` case twins once per device).
- **Out of scope:** b2b (OI-567 merge); b3 (badge, banner, morning-alert window, rescans, the read ban, both switches);
  4e-ii, 4e-iii, 4f.

### 4e-i-b2a v3 (after round 2; SUPERSEDES v2 where it differs, v2 stands elsewhere)
Round 2 (seats 3 and 4, 2026-12-03): no P0. Seat 3's P1s 1, 4 and seat 4's P1 2 (a closed-box rebuild throwing during
a sign-out, one whole-box pass per restored row, a timer pending at dispose) all come from v2's box subscription, a
mechanism added in v2 to cover writers with no invalidation. It is REMOVED (memory: remove the mechanism when rounds
chase its symptoms). The other points are folded (`[3.n]` / `[4.n]`).

- **B (replaces v2's B).** `devicePrFlagsProvider` (`Notifier<DevicePrFlags>`, at EOF of
  `lib/features/home/providers/home_provider.dart`) watches `authUserIdTokenProvider`, `restoreCompletedTickProvider`
  and `allExercisePRsProvider` (every existing synchronous invalidation of the PR list reaches it: `train_provider.dart:
  2720`, `edit_workout_log_sheet.dart:147`, `graduation_screen.dart:480`, `day_rollover_service.dart:341`,
  `day_swap_provider.dart:86`, `workoutSurfaceProviders` for every coach write) [3.5, 4.3]. No box subscription, no
  timer.
  - **Total build [3.1]:** the read is inside a try; `'<anon>'`, `HiveUserSession.isSessionWipeRunning`, or any throw
    (a closed or guarded-empty box) give `DevicePrFlags.unavailable` = `ruleOn: false`, so every reader falls back to
    today's stored-flag code, never to "no PR anywhere". OFF also gives `ruleOn: false`.
  - **Writers the PR list's invalidations do not cover (stated, no regression):** `_healMismatchedExerciseLogs`
    (unawaited at session start) and `dev/simulation_service.dart`: the PR list is equally stale after them today, and
    the stored flag was never recomputed by them either. Seat 1's round-1 writer table goes into the diagnose doc.
  - `DevicePrFlags` has value equality on `ruleOn` and the `isPr` map; rebuilds are rare (invalidations), stated.
- **D (replaces v2's D) [3.8, 4.11]:** the switch getter `SyncFlags.devicePrRuleEnabled`
  (`configBox['disable_device_pr_rule']`, a stored `true` = OFF) sits beside `exlogPushPrRuleEnabled` in
  `lib/core/services/sync_flags.dart` (platform); no new file. Read once per provider build, per `buildAiContext`, per
  `enrichContextForQuery`; a flip reaches the provider readers at their next rebuild (stated).
- **A amendments [4.4, 4.5]:** `repsAtValue` is `int?`; it is computed inside the same per-row try as the value. It is
  `exercisePrRepsAtValue(row, value)`: the reps of the set at the flag's value; for a row with no `sets[]` and a set
  count of at most 1, `reps_completed` (the legacy fallback `prSetRepsForExlog` and
  `pr_snapshot_uses_pr_set_reps_test.dart:46-58` already define); null otherwise. Two earlier days at the same best:
  the earliest day is `earlierBest` (the walk's order, the PR list's rule). The walk extends `dayBest` and the floor to
  the row's value only when `recordDetails` is true. NaN: a NaN-valued row is never flagged (b1's existing behaviour,
  unchanged here); `text` is built in a try and `''` on a throw (+Infinity); the test says exactly that.
- **E receipt (replaces v2's receipt callers and adds the rule's details) [3.2, 3.3, 3.9, 3.11]:**
  `fromExerciseLogs(..., {DevicePrFlags? prFlags})`; the key is `logId.toString()`. ON: during the row loop collect,
  per the receipt's own `seen` name key, the flagged rows; after the loop, one line per name in the order of the first
  flagged appearance: the flagged row with the highest value among rows of the same unit as the first flagged row
  (other units ignored), printed `<that row's stored name, trimmed> — <its flag.text>`. Callers:
  - `home_screen.dart:873` (`_buildTodayRow` has `ref`): passes `ref.read(devicePrFlagsProvider)`; its "View Card"
    sheet shows `data.prs` (seat 3 F2: v2 was wrong that Home shows no PR lines);
  - `DayDetailSheet` is a `StatelessWidget`: `DayDetailSheet.show` takes an optional `DevicePrFlags? prFlags` from its
    host (`home_screen.dart:519`, which has `ref`); null = today's lines (its existing test pumps no `ProviderScope`);
  - `completion_sheet.dart:127`: the top-level `_showWorkoutReceipt` takes the flags from its caller's `ref`.
  - Stated until b3: the completion sheet's "NEW PERSONAL RECORDS!" banner (`detectedPRs`, `completion_sheet.dart:76`)
    and the `fromActiveWorkout` fallback receipt stay on today's path, so the banner and the receipt in one sheet can
    differ.
- **E Train rows [3.10]:** `ref.watch(devicePrFlagsProvider)` inside the part helpers that build the rows (not in
  `screen.dart`'s `build`); keys `log['id'].toString()` / the keyed day read's key.
- **E snapshot [4.6, 4.10, 4.11]:** the snapshot helpers take a non-null `DevicePrFlags` (built once per
  `buildAiContext`: ON = `ruleOn: true` with the details, OFF = `unavailable`), never a nullable map, so a caller cannot
  silently fall to the stored flag; `_topLevelTodayWorkoutName()` keeps its signature (reads only the name) and passes
  `DevicePrFlags.unavailable` explicitly. `_topLevelRecentPrField` takes the one summary (its signature pin
  `snapshot_contract_consolidated_test:351-355` is repointed). The two new keys' yaml `keys:` entries carry
  `readers: []` and `prompt_passthrough: true` (the coverage test requires a signal). `recent_pr_exercise` can be
  trimmed by the budget like today when long (v2's "never trimmed" was false for it).
- **E exercise_history [4.1, 4.9]:** window `day >= istDateStr(nowWall().subtract(const Duration(days: 90)))` (never
  `istNow()`, OI-494); undated rows excluded; order newest day first, ties by name ascending, then at most 10 per name
  key and 20 in all; the embedded `workout_log.exercise_logs[]` scan of the old reader is not carried (those are the
  pre-exlog legacy copies; the exlog rows are the PR rule's input; stated); the records shape change is safe (no
  server reader).
- **S7 pulled into b2a (morning-alert date window) [4.8, 1.8].** With the rule ON nearly every user has a
  `recent_pr_exercise` (a lone first dated row is a PR), and the morning push would say "You hit a new PR on X
  recently!" about months-old rows. b2a adds `recent_pr_date`, so the window lands with it, as round 2's S7 specifies:
  `generateFreeAlert(name, snap, facts, yesterdayIST)` takes the date from `generateAndStoreAlert`; the PR line needs
  `recent_pr_exercise` and `recent_pr_text` (non-empty strings; the text cut to 40 characters and cleaned like
  `sanitizeIdentifier`) and a valid `recent_pr_date` within `[addDaysToKey(yesterdayIST, -6), yesterdayIST]`
  (`_shared/schedule_rows.ts`); text `You hit a new PR on ${exercise} (${text}) recently!`; `recent_pr_weight` is not
  read; an old-build snapshot (no date) gets no PR line. `index_test.ts` rewritten for both edge days, one day outside
  each and each missing field; `deno check` on the function and its tests; deploy `morning-alert` after the merge.
- **G amendments [3.7, 4.7, 4.10]:** add `signed_out_provider_rebuild_behavioral_test` (the `home_provider.dart`
  token-watch count 18 to 19 and a case row: `'<anon>'` gives `unavailable`), `finisher_sections_test` and
  `coach_chat_log_train_refresh_behavioral_test` (they pump `TrainScreen`: the total build makes them fall back, and
  the coach-log test asserts the flag follows the coach write), `day_detail_sheet_start_behavioral_test` (unchanged
  call, null flags). Remove `snapshot_cardio_fields_test` and `snapshot_keys_test:99` from the repoint list (the
  optional parameter keeps them compiling and they assert stored values only). Provider tests: each explicit
  invalidation rebuilds it; a closed box and the wipe flag give `unavailable`; `'<anon>'`.
- **H amendment:** tier platform (plus `supabase/functions/morning-alert/**`); the SoT `exercise_personal_records`
  `provider_invalidation_set` gains `devicePrFlagsProvider`; Live record for the morning-alert deploy in the diagnose
  doc.

### 4e-i-b2a split after round 3 (2026-12-03, CLAUDE.md 4.12.1): b2a-i UI readers, b2a-ii coach readers
Rounds 1-3 each found new P1s, in both halves (round 3: seat 5 three on the UI half, seat 6 one on the coach half).
b2a is split at its seam; each part gets its own review rounds, and every round-3 point goes to the part that owns it:
- **b2a-i (spec below):** the rule's details, the device provider, the switch, the keyed day read, and the UI
  readers (receipt, Train rows, preview sheet). Round-3 seat 5 F1-F6 and seat 6 F6-F7 are folded.
- **b2a-ii (next, after b2a-i merges):** the coach snapshot (exercise rows, `pr_timeline_summary`, `recent_pr_*`,
  `trimKeepKeys`), `exercise_history`, `exercisePrRepsAtValue` (seat 6 F1), the registry re-range of
  `ai_snapshot_builder.dart` (seat 6 F2), and the morning-alert window S7 (seat 6 F3, F5). v2/v3's snapshot,
  `exercise_history` and S7 texts plus seat 6 F1-F5 and F8 are its starting point. The morning-alert line is not
  changed by b2a-i (the snapshot is untouched), so splitting creates no window.

### 4e-i-b2a-i normative spec, v4 (self-contained; supersedes round 1, v2 and v3 for the UI half)
- **A. The rule's details (`lib/features/train/services/exercise_pr_flags.dart`).**
  - ONE body: `_PrFlagsRun` takes an optional details sink (null on `prFlagsOf` / `prFlagsOfYielding`, so their work
    and output are unchanged; b1's push untouched). `Map<String, PrFlag> prFlagDetailsOf(keyedRows)` passes a sink.
    The `isPr` decision stays in the shared walk [6.6.3].
  - Key set: every input key, seeded `PrFlag.none` exactly as `out` is seeded `false` today (empty-name and
    non-String-name rows included) [6.6.1].
  - `PrFlag {bool isPr; ExercisePrRowValue? value; String? day; PrEarlier? earlierBest; bool beaten; String get
    text}`; `PrEarlier {double value; String unit; String loggingType; String? day; String get text}`.
  - With the sink, the walk records for EVERY valued row its `value` and `day`, keeps the floor as a ROW (the first
    walked undated row at the floor value) and `dayBest` as rows [6.6.2].
  - `earlierBest` only on an `isPr` row: the greater of the floor row and the best row of a strictly earlier day; a tie
    between the floor and an earlier day's best: the floor; two earlier days at the same best: the earliest day.
  - `beaten = isPr && earlierBest != null && earlierBest.value < value.value`.
  - `text`: `ExercisePR(exerciseName: '', loggingType, bestValue: value, date: <day parsed, else epoch>, unit:
    statedUnit).formattedValue`, built lazily in a try; a throw gives `''`.
  - NaN / Infinity (b1's walk, unchanged): a NaN-valued row is never flagged (and, walked first on a day, it masks
    that day: existing behaviour, stated); a +Infinity row can be flagged and its `text` is `''` (formattedValue
    throws). Fixtures prove exactly these two [6.6.5].
  - Oracle: on the 300 generated histories `prFlagsOf(h) == {k: details[k].isPr}`, and the newest `isPr` detail of
    each name equals the PR list's value, text and day when the app's PR is dated.
- **B. The provider (`lib/features/home/providers/home_provider.dart`, at EOF).**
  - `devicePrFlagsProvider`: `Notifier<DevicePrFlags>`; `DevicePrFlags {bool ruleOn; Map<String, PrFlag> byKey}`
    with `==`/`hashCode` = `ruleOn` plus a DEEP compare of the keys' `isPr` (`mapEquals` over a derived bool map)
    [5.5]; `DevicePrFlags.unavailable` = `ruleOn: false, byKey: {}`.
  - Build: first `ref.watch(authUserIdTokenProvider)`; `'<anon>'` gives `unavailable`. Then ONE try that holds the
    other two watches (`restoreCompletedTickProvider`, `allExercisePRsProvider`) AND the box read; the switch OFF,
    `HiveUserSession.isSessionWipeRunning`, or any throw (a watched provider in error, a closed or guarded box) give
    `unavailable` [5.2]. A watch registers its dependency before it reads, so the provider rebuilds when a failed PR
    list recovers. Stated coupling: a row that makes the PR list throw also turns the rule off for these readers
    (they fall back to today's stored flag).
  - Rebuilds: once per PR-list invalidation (every Train, Home and coach write; the list is a new object each time)
    [5.5]; a `ref.read` after an invalidation always computes fresh details; the deep equality only spares watchers a
    notify. Cost: one whole-box pass per rebuild, measured on 2,000 rows and stated.
  - The token watch is the only mention of the token provider in the new code (the tripwire
    `signed_out_provider_rebuild_behavioral_test` counts mentions: 18 to 19, plus a case row) [5.6].
- **C. Freshness and the fallback [5.1].**
  - **UI readers fall back to the stored flag for a key the provider has not seen:** `isPr = byKey.containsKey(key)
    ? byKey[key]!.isPr : (log['is_pr'] == true)`. A row written with no PR-list invalidation yet (a completion whose
    `afterCompletion` threw, a coach write whose dispatcher returned early) shows today's stored flag, never "no PR".
  - **Edit sheet** (`edit_workout_log_sheet.dart:134-147`): the invalidations move BEFORE `if (!mounted) return;`
    (they need only `ref`, valid until dispose), so an edit saved while the sheet is dismissed still refreshes the PR
    list and the provider.
  - **`_persistCompletion`** (`train_provider.dart` ~2660-2720): the `ref.invalidate(allExercisePRsProvider)` moves
    into a `finally` around the writes and `afterCompletion`, so a throw after rows were written still refreshes it.
  - Stated residue (no regression): `_healMismatchedExerciseLogs` and the dev simulation change rows with no
    invalidation; a key the provider already knows keeps its last flag until the next invalidation, as the PR list
    does today. The writer table (round 1 seat 1 F2, round 3 seat 5 F1) goes into the diagnose doc.
- **D. Kill switch.** `SyncFlags.devicePrRuleEnabled` (`configBox['disable_device_pr_rule']`, a stored `true` = OFF)
  beside `exlogPushPrRuleEnabled` in `lib/core/services/sync_flags.dart`; its catch returns ON like b1's [6.7]; read in
  the provider build only (b2a-ii adds the snapshot's reads). A flip reaches the UI at the next PR-list invalidation
  or restart (stated). OFF: every reader below runs today's code.
- **E. Keys.** The receipt uses its own `logId.toString()` (index or synthesized list; row selection untouched).
  DONE-day Train rows and the preview's done rows use `getExerciseLogsForDate`'s `log['id'].toString()` (the Hive key on
  both paths). Rest-day rows and the preview's not-done rows read a keyed sibling,
  `WorkoutReadService.exerciseLogEntriesForIstDate(istDate)` (same index-then-scan order and rows);
  `exerciseLogsForIstDate` returns its values (output pinned byte for byte).
- **F. The readers.**
  - **Receipt** (`WorkoutReceiptData.fromExerciseLogs`, `workout_receipt_card.dart:320`; PR lines `:428-487`): new
    optional `DevicePrFlags? prFlags`; null or `ruleOn: false` = today. ON: in the loop, a row's PR state is C's rule;
    collect flagged rows per the receipt's `seen` key (`name.toLowerCase().trim()`); after the loop, one line per name
    in order of first flagged appearance: among that name's flagged rows of the SAME unit as the first, the highest
    value; text `<its stored name, trimmed> — <its flag.text>`, or, for a key the provider has not seen, today's line
    for that row. Selection, merging and every other field unchanged.
  - Callers: `home_screen.dart:873` (`_buildTodayRow`, has `ref`; its "View Card" sheet shows `prs`) passes
    `ref.read(devicePrFlagsProvider)`. `DayDetailSheet.show` takes an optional GETTER `DevicePrFlags Function()?
    prFlags`, called inside each "View Workout Card" tap (so a receipt reopened after an edit gets fresh flags) [5.4];
    the host (`home_screen.dart:519`) passes `() => ref.read(devicePrFlagsProvider)` guarded by the host's `mounted`
    (a disposed host gives null = today's lines); null = today (its test pumps no `ProviderScope`).
    `completion_sheet.dart:127`: `_showWorkoutReceipt` takes the flags from its caller's `ref`, read after
    `completeWorkout` returned.
  - Stated until b3: the completion sheet's "NEW PERSONAL RECORDS!" banner (`detectedPRs`) and the `fromActiveWorkout`
    receipt stay on today's path, so the banner and the receipt in one sheet can differ.
  - **Train rows** (`expanded_exercises.dart:44`, `:114`; the planned expansion): `ref.watch(devicePrFlagsProvider)`
    inside the build-chain helpers (reached from `week_rows.dart:88-105`), not in `screen.dart`'s `build`; C's rule per
    row.
  - **Preview sheet** (`exercise_preview_sheet.dart`, opened from a tap at `week_rows.dart:230`): ONE
    `ref.read(devicePrFlagsProvider)` in `_showExercisePreviewSheet` before `showModalBottomSheet`, used for the
    not-done rows (`:44`) and the done chip (`:259`); the sheet shows the flags at open, as it shows its rows at open
    [5.3].
- **G. Tests (behavioural; each with the old output or the removed guard as its mutant).**
  - `test/train/exercise_pr_flag_details_test.dart`: every field; floor tie (`beaten` false); the earliest-day tie;
    same-day pairs; a non-flagged day row (value and day, no `earlierBest`); cardio with and without km; a NaN row (never
    flagged, masks the day); a +Infinity row (flagged, `text` empty); the key set (every input key, `none` for nameless).
  - `pr_flag_one_rule_behavioral_test.dart`: the two oracle clauses of A.
  - `test/contracts/device_pr_rule_readers_behavioral_test.dart` (the SoT test name): a box where the stored flag
    contradicts the rule (a stored `true` on a non-PR, a stored `false` on a PR, a timed and a cardio PR, an 82.5 kg PR):
    for the receipt (also: a twin pair, a `workoutLogId`-scoped receipt, mixed units under one name), the Train rows, the
    preview sheet: ON = the rule, OFF = today byte for byte, an unseen key = the stored flag.
  - Provider: each listed invalidation rebuilds it; the deep equality (an invalidation that changes no `isPr` notifies
    no watcher, and `ref.read` still sees fresh details); `'<anon>'`, the wipe flag, a closed box and a PR list in error
    give `unavailable`, and the provider recovers when the list does; OFF.
  - Freshness: the edit sheet dismissed mid-save refreshes; a completion whose `afterCompletion` throws refreshes.
  - Pins and harness: `signed_out_provider_rebuild_behavioral_test` (count 19 + case row), `finisher_sections_test`,
    `coach_chat_log_train_refresh_behavioral_test` (the Train row follows a coach write),
    `train_past_week_in_place_behavioral_test`, `train_logged_so_far_behavioral_test`, `past_week_scale_guard_test` (its
    3,700-row budget re-measured), `day_detail_sheet_start_behavioral_test` (unchanged call), the receipt tests
    (null default), the invalidation-list tests that enumerate PR providers.
- **H. Records and tier.** Tier platform (`exercise_pr_flags.dart`, `sync_flags.dart`); record
  `docs/plan-reviews/<branch>.md` with `bpass: accepted`. SoT: new concept `device_pr_rule_readers` (writer: the rule
  and the provider; readers: receipt, Train rows, preview), `exercise_personal_records`' `class_constraints` amended
  (the PR LIST's only UI read path is `allExercisePRsProvider`; per-row flags come from `devicePrFlagsProvider`) and
  its `provider_invalidation_set` gaining the provider; every registry range of a touched file recomputed from anchors
  at the final state; naming rows; nested `lib/features/train/CLAUDE.md`; the OI-567 text fix (the v8 migrator merges
  same-`date` case twins once per device).
- **Out of scope:** b2a-ii (coach), b2b (OI-567 merge), b3.

### 4e-i-b2a-i normative spec, v5 (after round 4; SUPERSEDES v4 where it differs, v4 stands elsewhere)
Round 4 (seats 7 and 8, 2026-12-03): no P0. Both seats found the same P1: v4 moved the edit sheet's invalidations
above `if (!mounted) return;` on the claim that `ref` is valid until dispose. That claim is false. In flutter_riverpod
3.3.1 `ConsumerStatefulElement.invalidate` / `read` start with `_assertNotDisposed()`, which throws a `StateError`
whenever `!context.mounted`, in release builds as well as debug (`consumer.dart:454-461`, `:563-566`). Seat 7's second
P1: a key the provider already knows goes stale when a row changes with no invalidation, so v4's "no regression" was
false (the stored flag is written at write time). The other points are folded below (`[7.n]` / `[8.n]`).

- **A (narrowed) [8.3, 8.5, 8.6].**
  - `PrFlag {bool isPr; ExercisePrRowValue? value; String get text}` only. `earlierBest`, `PrEarlier`, `beaten` and
    `day` have no b2a-i reader, so they move to b2a-ii, where the coach reads them; the v4 tie rules go with them.
  - With the sink, the walk records `value` for every valued row. A row whose value or day throws stays
    `PrFlag.none`, as the walk `continue`s today.
  - `text` is built lazily in a try (`''` on a throw).
  - Stated NaN divergence: the walk never flags a NaN row. The PR list can pick one, because `exercisePrRowReplaces`
    falls through to the day comparison when `NaN > best` and `NaN < best` are both false. The oracle's second clause
    (the newest `isPr` row's value and text equal the PR list's, the newest found in the TEST via `exercisePrDayOfRow`)
    is over the generator's histories, which emit no NaN; the NaN fixtures pin the walk's side only. A non-flagged
    NaN row's `text` is `'NaN kg'` (never read).
- **B amendments [7.wording, 8.6].**
  - `devicePrFlagsProvider` is a `NotifierProvider<DevicePrFlagsNotifier, DevicePrFlags>`.
  - `DevicePrFlags {bool ruleOn; int builtAtMs; Map<String, PrFlag> byKey; Map<String, bool> _isPrByKey}`. The bool
    map is computed once in the constructor. `==` / `hashCode` = `ruleOn` + `mapEquals(_isPrByKey)`; `builtAtMs` is
    NOT in `==`, so a rebuild that changes no flag notifies nobody.
  - Build watches `authUserIdTokenProvider` and `allExercisePRsProvider` only. The restore tick is dropped: the PR
    list already watches it, so it was a redundant third watch.
  - `builtAtMs = DateTime.now().millisecondsSinceEpoch`, read before the box read. That is the same clock the exlog
    writers stamp `updated_at_ms` with (`workout_write_service.dart:296`, `:773`, `:909`, `:1234`, `:1260`, `:1319`,
    `:1472`).
  - The switch is a `configBox` key. `configBox` is per account, so a flip applies to the account it was set on and
    a new account starts ON (stated).
- **C (replaces v4's C): freshness by construction [7.P1-2].**
  - **The reader rule (one helper, `DevicePrFlags.isPrOf(String key, Map row)`)**:
    - `ruleOn == false` returns `row['is_pr'] == true`, which is today.
    - The key is absent from `byKey`, or the row's `updated_at_ms` (an int) is `>= builtAtMs`: return
      `row['is_pr'] == true`. That is the stored flag, which the row's writer set at write time, exactly as today.
    - Otherwise: `byKey[key]!.isPr`.
    - So a row written after the provider last built never shows an older rule result. The rule takes over at the next
      invalidation, which the writer paths below fire right after the write.
  - **Residue that remains (stated, measured in the diagnose doc's writer table):** a row whose rule result changes
    WITHOUT its own write, while no invalidation has happened yet.
    - Case: a sibling's PR state moves because another row of the same name was edited, deleted or moved.
    - Every UI writer of that kind invalidates the PR list (hence this provider) right after it: the edit sheet (fixed
      below), `_persistCompletion` (fixed below), graduation, day rollover, day swap, and the coach dispatcher.
    - The dispatcher's `if (!result.success) return result;` returns before `_invalidateWorkoutProviders`. Per the
      Landing 2a rule (`lib/features/ai_coach/CLAUDE.md`, `_settle`), a handler that changed rows returns SUCCESS. The
      one failure that wrote (injury, all swaps failed) already invalidates at `tool_dispatcher.dart:223-225`. A
      failed `logSet` / `editLog` result wrote nothing. So no dispatcher `finally` is added; the builder pins the
      claim with one test: a failed coach `logSet` leaves the box unchanged.
    - Writers with no invalidation: `_healMismatchedExerciseLogs` (`auth_session_bootstrapper.dart:1265`, session
      start, before the UI's first read in practice; it changes `sets`, not the stored flag) and the dev simulation.
      For these the provider stays stale until the next invalidation, as the PR list does today.
    - The restore rewrites rows and then ticks; the PR list watches the tick, so the provider rebuilds.
    - The rekey (`:1041`, not stamped) produces a NEW key, which is absent, so it gets the stored flag.
    - A device clock set backwards between a build and a write makes that write read the rule (stated).
  - **Edit sheet (replaces v4) [7.P1-1, 8.1].** In `_save` (`edit_workout_log_sheet.dart:91`), before the first
    `await`, capture `final container = ProviderScope.containerOf(context, listen: false);` (the repo pattern,
    `lib/features/profile/CLAUDE.md:72`). The five invalidations run on `container`, which has no mounted check, and
    move above `if (!mounted) return;` (`:136`). The snackbar code below stays behind the mounted check. Test: the
    sheet is disposed mid-`editLog`; nothing throws; the PR list and the provider rebuild.
  - **`_persistCompletion` [7, 8.1 P3].** The `allExercisePRsProvider` invalidation moves into a `finally`, wrapped in
    its own `try { ref.invalidate(...) } catch (e, st) { recordNonFatal(reason: 'persist_completion_pr_invalidate') }`.
    A disposed notifier (an account switch mid-completion) therefore never replaces the original exception. The other
    invalidations stay where they are.
- **F amendments.**
  - **Receipt [7, 8.2] (replaces v4's line rule).** ON: per the receipt's `seen` name key, in loop order:
    - The line comes from the FIRST row of that name for which `isPrOf` is true. A seen row and an unseen row are
      treated alike: `isPrOf` already decides between the rule and the stored flag for each row, so one rule covers
      both.
    - Text: `<that row's stored name, trimmed> — <text>`. The text is the row's `PrFlag.text` when the rule decided,
      else today's per-row metric. When it is empty (+Infinity), it is the name alone, as today's no-metric branch
      does.
    - One line per name. Lines are ordered by first appearance. There is no same-unit or highest-value clause.
    - Twins (two rows of one name in one session) show one line. Today they can show two, so this is the one stated
      output change beyond the flag itself.
  - **Getter [8.6].** `DayDetailSheet.show(..., DevicePrFlags? Function()? prFlags)`. The host's getter returns null
    when the host is unmounted. Null means today's lines.
  - **Home [7].** `_buildTodayRow` (`home_screen.dart:800`) uses `ref.watch(devicePrFlagsProvider)`, because it builds
    the receipt during build. That replaces v4's `ref.read`.
  - **Train rows [7].** `_loggedExerciseRows` has three callers: `expanded_exercises.dart:114`, `:127` and
    `planned_expansion.dart:28`. The watch goes inside `_loggedExerciseRows` and `_buildExpandedExercises`, so every
    caller is covered.
- **G additions [8.4].**
  - One case per receipt caller (Home `_buildTodayRow`, the `DayDetailSheet` getter at open and on a reopen after an
    edit, `completion_sheet`). Each shows that a stored-true non-PR has no PR line when ON. A case shows that a
    disposed host gives today's lines.
  - Preview: separate cases for the not-done rows (`:44`) and the done chip (`:259`).
  - `isPrOf`: absent key, `updated_at_ms` at `builtAtMs` and at `builtAtMs - 1`, a non-int `updated_at_ms`, and OFF.
    Mutants: `>=` to `>`; the absent-key arm removed.
  - Freshness end to end: build the provider; write a row through `logExercise` with no invalidation; the reader shows
    the stored flag. Invalidate, and the reader shows the rule.
  - Pins added: `test/contracts/exercise_logs_read_path_behavioral_test.dart` (the byte-for-byte
    `exerciseLogsForIstDate` pin), `workout_surface_invalidation_test`, `receipt_scoping_test`,
    `workout_receipt_rendering_behavioral_test`.
  - The token tripwire stays at 18 to 19 (one watch line).
- **H amendment.** The SoT ranges seat 8 listed (receipt, day detail sheet, `train_provider`, edit sheet, Home,
  `exercise_pr_flags`) are recomputed from anchors at the final state; `sync_flags.dart` and `workout_read_service.dart`
  cites sit before the insertion points.

### 4e-i-b2a-i v5.1 (after round 5; amends v5; CONVERGED)
Round 5 (seats 9 and 10, 2026-12-03): no P0 and no P1 from either seat. Their P2 and P3 points are folded here as
written, so the builder does not have to invent behaviour (`[9.n]` / `[10.n]`).

- **The provider lives in its own file [10.1].**
  - File: `lib/features/home/providers/device_pr_flags_provider.dart` (feature tier, like `home/**`).
  - Why: appending to `home_provider.dart` would add imports at the top and shift its 26 registry ranges.
  - The token tripwire `signed_out_provider_rebuild_behavioral_test` gains a NEW `_kTokenWatchSites` row (the new
    file: 1). `home_provider.dart` stays at 18.
- **No equality override [9.1, 10.6].**
  - `DevicePrFlags` keeps identity equality, so every rebuild notifies its watchers.
  - The v5 deep `==` let a widget that rebuilt between a write and the invalidation keep an object with an old
    `builtAtMs`. That widget would show the stored flag until an unrelated rebuild.
  - The PR list's watchers already rebuild on every invalidation, so the saving was nil.
  - The v5 test "an invalidation that changes no isPr notifies no watcher" is replaced. The new test: after a
    same-`isPr` edit (100 to 105 kg), a watcher shows the new text, and Home's receipt reads 105.
- **The coach's early returns refresh too [9.2, 9.3].**
  - `tool_dispatcher.dart`: for `intent.type == 'log_set'`, a failed result calls `_invalidateWorkoutProviders(ref)`
    before `if (!result.success) return result;`. `logExercise` can write the row and still return a failure when a
    later step throws (the index append, the pending-delete cancel).
  - `conversational_log_handler.dart` `submitWorkoutDraft`: each early return that follows at least one saved row
    calls `invalidateWorkoutSurfaces(container.invalidate, source: 'chat_draft')`, the same call as `:543`. These
    are the returns on `!stillCurrent()` and on an owner change.
  - Tests: an injected `_appendToIndex` throw (the row exists, the result is a failure, and the PR list rebuilds); a
    draft stopped after one save rebuilds it.
  - The remaining residue is only the heal and the dev simulation (v5 C), plus a row stamped in the future (the device
    clock moved forward and was then reset). Such a row reads its stored flag until its next write [9.7].
- **Receipt text, stated as an intended change [9.4, 10.2].**
  - ON, a rule-decided line is `<stored name, trimmed> — <PrFlag.text>`, where the text is
    `ExercisePR.formattedValue`.
  - Today's line is `82kg` (`toStringAsFixed(0)`), `N reps` (the row's TOTAL reps), or the name alone.
  - Under the rule it becomes `82 kg`, `82.5 kg`, the best set's reps, `2m 30s` (timed) or the distance or duration
    (cardio), the same text as the PR list.
  - A line decided by the stored flag (an absent or fresh key) keeps today's text.
  - Fixtures: an 82.5 kg PR, an integer kg PR, a reps PR, a timed PR and a cardio PR. Each asserts the exact string.
- **Twin choice, stated [9.5].**
  - The line comes from the first row of that name, in the receipt's index order, for which `isPrOf` is true. Lines
    are ordered by the index position of their chosen row.
  - A lower-valued twin can therefore be the one shown. This is accepted: twins are OI-567, and b2b merges them.
- **`isPrOf` details [9.7, 10.4].**
  - `updated_at_ms` is read as `num` (`is num`, then `.toInt()`); anything else counts as absent.
  - The `>=` compare and the `row['is_pr']` read sit on DIFFERENT lines, so the Gate 50 forbidden pattern
    `is_pr.*>=` stays clear. The builder runs `dart run scripts/check_reader_manifest_complete.dart`.
  - The test rows say "non-numeric".
- **`_persistCompletion` [9.8, 10.3].**
  - The original `ref.invalidate(allExercisePRsProvider)` (`train_provider.dart:~2720`) is REMOVED. ONE call remains,
    in the `finally`.
  - Intended new order: the PR list is invalidated before `isComplete` is set and before the four other
    invalidations, which stay where they are.
  - Test seam: `WorkoutCompletionBookkeeping.debugOnCall` throwing (called outside any try, `:112`), or
    `debugBeforeMarkGate` completed with an error. `afterCompletion`'s own steps catch their throws, so
    `debugThrowAtStep` cannot reach the `finally`.
  - The test also asserts that `_completing` resets on the rethrow.
- **Cost case [10.5].** A timed provider-build case on a 2,000-row box, with an ABSOLUTE budget (memory: CI sweep
  lessons). `past_week_scale_guard_test` stays pinned for the `exerciseLogsForIstDate` split only.
- **Cites corrected [9.6].**
  - The exlog writers that stamp `updated_at_ms`: `workout_write_service.dart:296` (`logExercise`), `:1234` (merge),
    `:1260` (move) and `:1472` (`editLog`). `:773`, `:909` and `:1319` are schedule-row code.
  - `_loggedExerciseRows` has TWO callers, `expanded_exercises.dart:127` and `planned_expansion.dart:28`. `:114` is the
    `is_pr` read inside it.
- **Records.**
  - Touched tiers: `tool_dispatcher.dart` and `conversational_log_handler.dart` (check `docs/blast_radius.yaml`), plus
    the files in H. The batch stays at platform.
  - The ranges seat 10 listed are recomputed from anchors at the final state.
  - Naming rows go beside `prFlagsOf` (`naming_conventions.md:812`) for every new name.

### 4e-i-b2a-i as built (after the B-pass, 2026-12-03)
Where the build differs from v5.1, or v5.1 left a case unbuilt (B-pass seats A and C):

- **`_persistCompletion` order.** The PR-list invalidation runs LAST, in the `finally`: after the writes, `isComplete`
  and the four other invalidations. v5.1 said "before `isComplete`"; the wrapper kept the original order. No frame
  falls between them (the `finally` runs in the same microtask the writes return in).
- **Draft early stops.** The three early returns after a save share one local tail, `stopEarly()`, which calls
  `_refreshAfterEarlyStop`. A source pin counts three `return stopEarly();`.
- **Disposed host.** The Home getter's `mounted` guard is presence-pinned only: there is no HomeScreen widget harness.
- **Cost.** 72 ms (warm) to 341 ms (cold, solo) for 2,000 rows on the VPS, against the 2,000 ms budget.
- **A cached `unavailable`.** A build that failed (the box not open yet) shows the stored flag until the next PR-list
  invalidation or token change. It never shows "no PR".

### 4e-i-b2a-ii normative spec, v6 (self-contained; the coach half of b2a, after b2a-i merged as PR 407)
Starting point: v2/v3's snapshot, `exercise_history` and S7 texts, round-3 seat 6 F1-F5 and F8 (`[6.n]`). b2a-i
shipped `prFlagDetailsOf` (`PrFlag {isPr, value, text}`), `DevicePrFlags`, `SyncFlags.devicePrRuleEnabled` and the
keyed day read; this piece reuses them and adds NO field to the rule's walk: a row's day is `exercisePrDayOfRow(row)`
and its reps are read by the reader from the row itself (below). `earlierBest` / `beaten` go to b3 with the banner.

- **A. One rule read per entry point (`ai_snapshot_builder.dart`).**
  - `buildAiContext` (synchronous; called on every chat send and every snapshot push) reads
    `SyncFlags.devicePrRuleEnabled` once (its catch returns ON, as b1's [6.7]). ON: inside a try, `flags =
    DevicePrFlags(ruleOn: true, builtAtMs: <clock before the read>, byKey: prFlagDetailsOf(
    WorkoutReadService.keyedExlogRows(box)))`; a throw (closed or guarded box) gives `DevicePrFlags.unavailable`, so
    every helper below falls back to today's code. OFF: `unavailable`. Built ONCE and passed down as a parameter (no
    mutable field); the snapshot reads `flags.byKey[key]` directly (it built from the same box in the same synchronous
    call, so no freshness rule is needed).
  - The PR summary is computed ONCE from `flags` and handed to `pr_timeline_summary` and the top-level fields (today
    three whole-box walks, `:201`, `:202`, `:296`).
  - Cost: measured on 2,000 rows (the build's `buildAiContext` before / after, warm and cold) and stated in the
    diagnose doc; the snapshot already pays one whole-box value pass for `personal_records` (`loadAllExercisePRs`).
- **B. Snapshot exercise rows [6.4].** `snapshotLoggedExercise(log, {required bool cardioFields, bool? isPr})`: the one
  deliberate nullable (the static has no Hive key, and its test passes none); null = `log['is_pr'] ?? false` (today).
  `_buildWorkoutSnapshotForDate(dateStr, flags)` resolves `isPr: flags.ruleOn ? (flags.byKey[key]?.isPr ?? false) :
  null` with the index entry's key (`key.toString()`), so ON never leaks the stored flag. `_getTodayWorkout(flags)`,
  `_getYesterdayWorkout(flags)`; `_topLevelTodayWorkoutName()` keeps its signature and passes
  `DevicePrFlags.unavailable` (it reads only the name).
- **C. `exercisePrRepsAtValue(row, value)` [6.1]** (a NEW pure function in `exercise_pr_flags.dart`; `_repsAtWeight`
  and the PR chart are untouched): for `weight_reps` / `weighted_bodyweight` only (else null): the MOST reps among the
  row's `sets[]` entries whose `weight_kg == value` and `reps > 0`; when `sets[]` is absent or empty AND
  `WorkoutReadService.aggregateSetCount(row) <= 1`, `reps_completed` when > 0; otherwise null. Total (any throw gives
  null). Stated ON/OFF difference: today's `prSetRepsForExlog` takes the FIRST set at the TOP-LEVEL weight and falls
  back to the SUM; ON takes the most reps at the flag's own value and never a sum. `prSetRepsForExlog` stays for OFF.
- **D. `pr_timeline_summary` and the top-level fields.**
  - ON: `total_prs` = the count of `isPr` keys. `recent_prs[]`: per name key (`exercisePrNameKey`) the `isPr` row with
    the newest day (a flagged row always has a day: the rule flags dated rows only); on the same day the first walked.
    Sorted by day descending, then name key ascending; at most 5. Each `{exercise, set_date, pr_value, pr_unit, text,
    weight, reps}`: `exercise` the row's stored name, trimmed; `set_date` the day; `pr_value` / `pr_unit` the flag's
    value and unit; `text` the flag's text; `weight = pr_value` for the two weighted types, else null; `reps =
    exercisePrRepsAtValue(row, pr_value)`.
  - Top level from `recent_prs[0]`: `recent_pr_exercise`, `recent_pr_weight` (its `weight`), NEW `recent_pr_text`,
    NEW `recent_pr_date`; each an explicit null with no PR. OFF: the two old keys as today; the two new keys explicit
    null (the server merges a day's pushes key by key, so a null clears an older ON push; stated: under OFF the morning
    push has no PR line, because S7 needs the date).
  - `trimKeepKeys` gains the four `recent_pr_*` keys [6.5] (a trimmed `recent_pr_exercise` would sit beside a newer
    push's date and text after the key-by-key merge); pinned by a trim test with a 70-character exercise name.
  - Contract: `_snapshotContractKeyManifest` (`ai_coach_repository.dart`) gains `'recent_pr_text': null` and
    `'recent_pr_date': null`; `docs/snapshot_contract.yaml` gains two `keys:` entries citing their reader
    `supabase/functions/morning-alert/message.ts` (not `readers: []`) [6.8]; the `orphan_readers:` cites for the old two
    are corrected as documentation.
- **E. `exercise_history` (`enrichContextForQuery`, synchronous, one detected-exercise query per chat message).**
  - Read the switch once. ON: the detected name (a lowercase generic from `_detectExerciseName`) matches the name keys
    of the box's exlog rows: the exact name key when one exists, else every name key that contains it (today:
    substring always). The rule runs over the rows of the matched name keys ONLY (`prFlagDetailsOf` groups by name key
    and `cardioHasKm` is per name, so each matched group's answers equal the whole-box run's; pinned).
  - Records: per name key and IST day the day's best valued row (highest value; on a tie the first walked); window
    `day >= istDateStr(nowWall().subtract(const Duration(days: 90)))` (inclusive, 91 calendar days; never `istNow()`,
    OI-494); undated rows excluded; newest day first, then name key ascending; at most 10 per name key and 20 in all;
    each `{exercise, date, value, unit, text, is_pr}`. Today's reader returned the OLDEST 20 with weight-only values
    and the SUM of reps (stated intended change); the embedded `workout_log.exercise_logs[]` scan is not carried (one
    writer, `saveWorkoutLog`, zero callers). No server reader of `exercise_history` (grep of `supabase/` empty). OFF:
    `getExercisePRHistory` verbatim (b3 deletes it with the switch).
  - A throw in the ON path is caught by the existing per-block try (the key is omitted, as today on a throw).
- **F. S7, the morning push's PR line (`supabase/functions/morning-alert/message.ts`) [6.3].**
  - `generateFreeAlert(name, snapshotJson, facts = NO_FACTS, yesterdayIST?: string)`: the fourth parameter is
    OPTIONAL (seven tests call it with two or three); absent = no PR line. `generateAndStoreAlert` passes its
    `yesterdayIST`.
  - The PR line needs ALL of: `recent_pr_exercise` a string, cleaned `sanitizeIdentifier(x, {maxLen: 60, fallback:
    ""})` and non-empty; `recent_pr_text` a string, cleaned `sanitizeIdentifier(x, {maxLen: 40, fallback: ""})` and
    non-empty; `recent_pr_date` matching `^\d{4}-\d{2}-\d{2}$` and within `[addDaysToKey(yesterdayIST, -6),
    yesterdayIST]` (`_shared/schedule_rows.ts`). Text: `You hit a new PR on ${exercise} (${text}) recently!` and the
    rest of today's sentence. `recent_pr_weight` is no longer read. Otherwise the branch is skipped and the later
    branches run as today. An old-build snapshot (no date) gets no PR line (every account is a test account, CLAUDE.md
    1).
  - `generateProLightAlert` reads no PR field (unchanged). No other server reader of `recent_pr_*` (grep).
  - Tests (`index_test.ts`): both edge days, one day outside each, each missing or non-string field, an all-stripped
    text (no line, never "(there)"), the 2- and 3-argument calls, a cardio text. `deno check` the function and its
    tests; deploy `morning-alert` after the merge (founder standing go; Live record in the diagnose doc).
- **G. Tests.**
  - `test/contracts/device_pr_rule_coach_readers_behavioral_test.dart`: one box where the stored flags contradict the
    rule (as b2a-i's), for the snapshot rows, `pr_timeline_summary`, the four top-level keys and `exercise_history`,
    each ON (the rule) and OFF (today byte for byte); the matched-group equality; `exercise_history` edge day at
    18:31 and 00:01 IST on the 90th day (the `nowWall` seam), the caps, a substring name, newest first; the trim test.
  - `exercisePrRepsAtValue` fixtures: a tie (5 vs 8 at the value gives 8), `sets[]` with no set at the value (null), a
    restored multi-set row with no `sets[]` (null), a legacy single-set row (`reps_completed`), a non-weighted type
    (null), a String reps value (null, no throw).
  - Pins repointed (each with its reason): `closeout_snapshot_keys_test` (a lone first `is_pr: false` Squat IS a PR
    under the rule), `today_workout_reads_logged_contract_test` (asserts `is_pr` propagation),
    `snapshot_contract_consolidated_test:351-355` (the `_topLevelRecentPrField` signature string),
    `server_text_snapshot_paths_test` (its bench fixture). Every other failing test found at build is listed in the
    diagnose doc with its reason; none is loosened.
- **H. Records and tier.** Tier platform (`exercise_pr_flags.dart`, `supabase/functions/morning-alert/**`; ai_coach
  account): full pipeline, record with `bpass: accepted`. Every `ai_snapshot_builder.dart` and
  `ai_coach_repository.dart` cite in `docs/sot_registry.yaml` is recomputed from anchors at the final state, in the
  same commit [6.2] (the parity gate checks the method inside the range). SoT: `device_pr_rule_readers` gains the
  coach readers and the server reader; `exercise_personal_records` notes the snapshot. Naming rows for
  `exercisePrRepsAtValue` and the new keys. `lib/features/ai_coach/CLAUDE.md` `ai_snapshot_building` row.
- **Out of scope:** b2b (OI-567 twin merge), b3 (badge, banner, rescans, read ban, both switches), 4e-ii, 4e-iii, 4f.

### 4e-i-b2a-ii v6.1 (after round 6; SUPERSEDES v6 where it differs, v6 stands elsewhere)
Round 6 (seats 11 and 12, 2026-12-03): no P0, no P1. Seat 12 F1 changes the design: the server merges a day's pushes
key by key (`_shared/snapshot_merge.ts`, a shallow spread), so separate top-level `recent_pr_*` keys can mix two pushes
(an old build pushing after a new one names its own exercise beside the new push's text and date). The other points
are folded as written (`[11.n]` / `[12.n]`).

- **D (replaces v6's top-level and contract bullets) [12.1, 12.2, 11.1, 11.4].**
  - NO new top-level keys. The morning push reads `pr_timeline_summary.recent_prs[0]`, which the merge replaces as ONE
    value, so its `exercise`, `set_date` and `text` always come from the same push. An old build's entry has no
    `text`, so it gives no line.
  - `recent_pr_exercise` / `recent_pr_weight` stay: ON from the rule's summary (`recent_prs[0].exercise` /
    `.weight`), OFF as today. After S7 no server code reads them (stated; their `orphan_readers:` yaml entries are
    corrected as documentation: the `streak-guardian/index.ts:151` cite is removed, that branch is gone).
  - The summary is built ONCE from `flags` (`_prTimelineSummary(flags)`; OFF = today's walk body, verbatim) and passed
    to `_topLevelRecentPrField(String field, Map<String, dynamic> summary)` (new signature string; the call literals
    `'recent_pr_exercise': _topLevelRecentPrField(` / `'recent_pr_weight': _topLevelRecentPrField(` are kept, so
    `snapshot_contract_consolidated_test.dart:321-329` still match; its signature pin at `:353` is repointed).
  - `trimKeepKeys` gains `pr_timeline_summary` (at most 5 entries of 7 short fields, about 600 characters; the size
    test's kept-set limit is re-measured), not the `recent_pr_*` keys (no reader). OFF: today's VALUES; the one shape
    difference is this keep-set entry (an over-budget snapshot no longer halves the summary) [11.4].
  - `docs/snapshot_contract.yaml` `pr_timeline_summary` entry: `readers:` on its own line, then `- { fn:
    morning-alert, file: supabase/functions/morning-alert/message.ts, line: <the line that reads
    snap.pr_timeline_summary> }` [12.4]; no manifest change (no new key).
  - Stated ON differences: a name whose app PR is undated, or below the undated floor, has no flagged row, so the coach
    shows no recent PR for it while Home's PR list does [11.5]; the newest PR with an empty text (an infinite value)
    hides an older one from the morning push, which then has no PR line [12.4].
- **F amendments [12.3, 12.6].**
  - The line reads `const pr = (snap.pr_timeline_summary as any)?.recent_prs?.[0]` guarded: `pr_timeline_summary` an
    object, `recent_prs` an array, `[0]` an object; then `exercise` and `text` strings (cleaned as v6), `set_date` a
    valid day.
  - Valid day: matches `^\d{4}-\d{2}-\d{2}$` AND round-trips (`addDaysToKey(d, 0) === d`, so `2026-12-99` fails); the
    same for `yesterdayIST` (absent or invalid = no PR line). Window as v6.
  - `index_test.ts` has 15 `generateFreeAlert(` calls in 13 tests; the "(82.5kg)" test (`:24-27`) is REWRITTEN for
    the new shape, the rest keep their arguments.
- **A amendments (cost) [11.2, 11.9].**
  - Budget: `buildAiContext` ON over a 2,000-row box under 2,000 ms in an absolute test (the b2a-i convention), and
    the measured warm and cold numbers ON and OFF in the diagnose doc. The three old summary walks are removed.
  - The builder constructs `DevicePrFlags` directly (a plain data class; no cycle: `home_provider.dart` imports nothing
    from ai_coach).
- **E amendments [11.2, 11.3, 11.8].**
  - No whole-box copy: iterate the box's `exlog_` keys, read each row, compute `exercisePrNameKey(name is String ?
    name : '')` (a non-String name is no group and no match, as the rule) and copy only rows of the matched name keys;
    the rule runs on those.
  - Caps: per name key keep its newest 10 days, then merge all, sort by day descending then name key ascending, take
    20. `value` the raw double, `unit` the value's unit, `text` the flag's text, `is_pr` the flag's. The block keeps
    `'exercise': <the detected lowercase name>`.
  - Stated intended change: with an exact name key present ("squat"), the substring siblings ("front squat") drop out.
  - The ON path assigns through the single existing literal `context['exercise_history'] =` (the
    `server_text_snapshot_paths_test` scan reads that literal).
  - The matched-group test includes a cardio name with km in one row and none in another.
- **C amendments [11.7].** Fixtures add: `sets[]` all at weight 0 with a top-level weight (null), and exact double
  equality stated.
- **H amendments [12.6].** A pre-deploy rollback payload for `morning-alert` under `backups/edge_function_payloads/`;
  stated: after the deploy and before the new app build, an old build's summary has no `text`, so the PR line is off
  for it (every account is a test account).

### 4e-i-b2a-ii v6.2 (after round 7; amends v6 and v6.1; CONVERGED)
Round 7 (seats 13 and 14, 2026-12-03): no P0 and no P1 from either seat; seat 14 verified the same-day merge sequences
(new ON then old build, ON then OFF or `unavailable`, a trimmed push, two ON pushes) and the impossible-date checks
(`deno eval`). Their P2 and P3 points are decided here (`[13.n]` / `[14.n]`).

- **The summary's rows [13.1, 14.5].** `_prTimelineSummary(flags)` ON walks the box's `exlog_` keys once more in the
  same synchronous call (box order), reads `flags.byKey[key.toString()]`, keeps the keys whose flag `isPr` is true,
  reads each row with `box.get(key)`, skips a non-Map row and a row whose `exercise_name` is not a non-empty String
  after trim; the day is `exercisePrDayOfRow(row)` (a flagged row has one; a null day is skipped). One flagged row
  per name and day exists, so no tie rule is needed.
- **Guard [13.2].** The whole ON summary runs in a try; a throw gives today's OFF summary (the old walk body) for that
  build. A malformed flagged row is a fixture.
- **Non-finite numbers [14.1].** `pr_value`, `weight` (summary) and `value` (`exercise_history`) are null when the
  value is not finite (`text` is already `''` then; the server line needs a non-empty text, so none). Found while
  planning, same class: `snapshotLoggedExercise`'s `top_set_weight_kg` is omitted when not finite (today an infinite
  set weight makes `jsonEncode` in `trimSnapshotToBudget` throw, so every chat send and push fails). Fixtures: a
  +Infinity row through `buildAiContext`, which must not throw; each guard mutated.
- **Keep set [14.2, 13.3] (replaces v6.1's trimKeepKeys bullet).** `pr_timeline_summary` is NOT added to
  `trimKeepKeys` (the kept set is already at 7,555 on the PO rank case against `keptSetLimit` 7,500). A trimmed summary
  is atomic: the trim halves the two-key map to `{total_prs}`, so the morning push has no PR line on that day (stated).
  OFF is therefore today's output byte for byte.
- **Wiring test [14.3].** `handler_test.ts`: a YDAY snapshot carrying a valid `pr_timeline_summary` inside the window
  stores a `morning_alert` with the PR line; one dated outside the window stores none. Mutant: the fourth argument
  dropped at `index.ts:292`.
- **Records [13.4, 14.4, 14.5].**
  - `docs/snapshot_contract.yaml`: the `pr_timeline_summary` `writer_line` and every other cite into the moved code
    recomputed from anchors; the reader line must carry the literal `.pr_timeline_summary`; the `orphan_readers:` cites
    `morning-alert/message.ts:28/29` and `streak-guardian/index.ts:151` for `recent_pr_*` are removed; the `summary:`
    count updated.
  - `scripts/check_hive_map_field_drift.dart`: run in the gate loop; an allowlist entry only if it fires on a summary
    map key, with the reason.
  - Deploy (`.claude/skills/edge-function-deploy-rollback/SKILL.md` 6.12-6.14): the rollback payload of the live
    `morning-alert` captured from a scratch clone into `backups/edge_function_payloads/morning-alert/`; the forward
    deploy states `verify_jwt=false`, with `--token-file` and `--yes`; smoke = the function's 401, then the next
    `cron_call_log` run; a rollback is quoted `--rollback morning-alert <sha>` in the diagnose doc.
  - The B-pass file `docs/reviews/l4e1b2-coach-readers-bpass.md` with its `## Tuning entry`.
- **Wording [13.6, 14.5].** `index_test.ts` has 15 `generateFreeAlert(` calls in 10 tests. The import note: there is no
  DIRECT import from `home_provider.dart` into ai_coach; a transitive cycle exists through `sync_service` (Dart allows
  it; no gate). Stated ON differences also: `recent_pr_weight` and `reps` are null for a non-weighted PR (OFF: 0 and
  `reps_completed`); a `sets_detail`-only multi-set row gives null reps (a C fixture).
- **Tests [13.5].** Also confirm `snapshot_cardio_fields_test` and `snapshot_keys_test` stay green;
  `today_workout_reads_logged_contract_test` is repointed at its `is_pr` assertion (`:162`) with a rule-consistent
  fixture.

### 4e-i-b2b normative spec, v1 (OI-567: one exercise, one day, one cloud row)
Survey at `080cbf73` (one read-only seat, 2026-12-03) plus a live count. It re-scopes b2b from "merge twin rows (a
data-deleting path)" to the writer that produces them.

- **Measured.**
  - Live cloud (`workout_log_exercises`, `deleted_at is null`, 2026-12-03 14:2x IST): 289 rows, 8 accounts, and ZERO
    groups of `(user_id, workout_log_id, lower(btrim(exercise_id)))` with two or more live rows (no case or space
    variant, no exact name at two set counts).
  - Device: on a box that holds only canonical keys (`WorkoutWriteService.exlogKey`, which hashes
    `name.toLowerCase().trim()`), no writer creates a second key for one (IST day, exercise): `logExercise`, the
    restore (`_restoreExerciseLogs`, writes only an absent key, `sync_workout.dart:1323`) and `moveExerciseLogs` all
    hit the one key. A legacy-formula key exists only on a box written by a pre-v8 build (hashCode / timestamp keys;
    `ExlogKeyMigrator` merges them once per device, gated by `configBox['exlog_key_migration_v8']`).
- **The producer that remains (any build, any account): a re-log renames the row.** `logExercise` merges a re-log of
  the same exercise into the one key but writes `'exercise_name': exerciseName` (`workout_write_service.dart:267`),
  the CALLER's spelling. Train passes the plan's name; the coach passes the model's or the draft's
  (`conversational_log_handler.dart:424`, `tool_dispatcher.dart:437`). The push's natural key is
  `(user_id, workout_log_id, exercise_id = row['exercise_name'] exact, set_number)` (`sync_workout.dart:344-345,
  689-693`), so a renamed row upserts a NEW cloud row and the old spelling's row stays live: OI-567 item 2. Migration
  155's `single_live` trigger matches the exact `exercise_id`, so it does not tombstone it. Effects: `liveSummaryRows`
  (key `lower(exercise_id)`, UNTRIMMED) reads one of a case pair (the higher `set_number`, then the higher id) and BOTH
  of a trailing-space pair; a restore on another device writes the first cloud row it walks into the one key and skips
  the second (local wins), which can be the older, smaller row (lost sets on restore).
- **A. The fix (`WorkoutWriteService.logExercise`).** The stored name is sticky, as W3.3 made `exercise_id` sticky:
  `'exercise_name': (existing is Map && existing['exercise_name'] is String && (existing['exercise_name'] as
  String).trim().isNotEmpty) ? existing['exercise_name'] : exerciseName`. A new row stores the caller's name as today.
  The lock key, the key, the type resolution and every other field are unchanged. One spelling per (day, exercise) on
  the device means one `exercise_id` in the cloud.
  - Kill switch `configBox['disable_exlog_sticky_name']` (exactly `true`; a closed box = the fix ON): OFF = today's
    overwrite, byte for byte. Read once per call through a new `SyncFlags.exlogStickyNameEnabled` (`lib/core/services/sync_flags.dart`, the configBox switch reader b2a-i used; its catch returns ON); `workout_write_service.dart` imports it.
  - The other writers already keep the stored name: `editLog` writes in place, `moveExerciseLogs` keeps the
    destination row's name on a collision, the restore writes only an absent key. Each is re-read and stated in the
    diagnose doc.
- **B. Not built, with reasons (OI-567 item 1 and the merge).**
  - Legacy-key twins (item 1) and the migrator's device-wide flag (a second account on a pre-v8 device is never
    migrated): reachable only on a box a pre-v8 build wrote. No store build was ever pre-v8; every account is a test
    account (CLAUDE.md 1). `verified_clean` for real users; the OI text says so, with the survey's two sequences.
  - A twin MERGE (delete rows, queue tombstones): nothing to merge (zero cloud groups; no device producer once A
    lands). Not built.
  - Server key trimming (`liveSummaryRows` untrimmed vs the device's trimmed key): with A, a re-log cannot change the
    stored spelling, so the two keys stay one row; the difference is stated, not changed.
- **C. Tests** (`test/contracts/exlog_sticky_name_behavioral_test.dart`, real Hive, through `logExercise`):
  - log "Bench Press", re-log "bench press" and "Bench Press " the same day: one key, `exercise_name` stays "Bench
    Press", sets merged; the push bundle (`_buildExlogPushBundle` or the push seam the sync tests use) carries ONE
    `exercise_id` "Bench Press";
  - a coach re-log through `tool_dispatcher`'s path (or the handler's) keeps the Train spelling;
  - OFF: the second spelling overwrites (today's behaviour);
  - a row whose stored name is blank or not a String takes the caller's name;
  - a different exercise (different name key) on the same day is a different key (unchanged).
  - Mutants: the sticky expression reverted; the blank guard removed; the switch ignored; the switch polarity.
- **D. Records.** Tier: platform (`sync_flags.dart`; `workout_write_service.dart` is account in `docs/blast_radius.yaml`):
  full pipeline (plan x2, gate loop, CI, B-pass). SoT `hive_field_name_exlog` notes the sticky name; naming row for
  the switch; `lib/features/train/CLAUDE.md` `hive_field_name_exlog` row; OI-567 closed with the measured evidence
  (item 2 fixed, item 1 verified clean for real users). Switch removal joins b3 (which removes the landing's switches).
- **Out of scope:** b3, 4e-ii, 4e-iii, 4f.

### 4e-i-b2b v1.1 (after round 1; SUPERSEDES v1 where it differs) — split: b2b-i (this) and b2b-ii
Round 1 (seats 1 and 2, 2026-12-03): no P0. Both refuted claim 2 as worded (seat 1 P1): fix A stops ONE device's
re-log from renaming its row, but two devices, or a restore racing a local log, still push two spellings. That needs
a different mechanism (one spelling across devices: a canonical `exercise_id` or a server-side sibling rule), so the
unit is split. b2b-i is v1's writer fix with every round-1 point folded; b2b-ii (next on the board, before b3)
owns the cross-device twin. Points are cited `[r1s1.n]` / `[r1s2.n]`.

- **Claim 2, corrected [r1s1.1, r1s2 claim 2].** The rename is the one producer of a second live cloud row ON ONE
  DEVICE. Two producers remain across devices, both b2b-ii:
  - (S1) two devices: A logs "bench press" (coach), B (not yet synced) logs "Bench Press" (Train); one Hive key on
    each, two exact `exercise_id`s in the cloud; migration 155's `single_live` matches the exact id, so both stay live.
  - (S2) a restore race: B logs before its restore reaches the row; the restore finds the key and skips the cloud row
    (local wins, `sync_workout.dart:1323`); B pushes its own spelling.
  - Also a pre-v8 device's `ExlogKeyMigrator` can pick a merged name that differs from an already pushed spelling
    (same class, legacy only). A delete or move tombstones the stored spelling only, so an existing twin's other
    spelling stays live (residual; the live count is zero today).
- **A, amended.**
  - One stored name per call: `storedName = sticky && existing is Map && existing['exercise_name'] is String &&
    (existing['exercise_name'] as String).trim().isNotEmpty ? existing['exercise_name'] : exerciseName`, used for
    `'exercise_name'` AND for the `PendingExlogDeletes.cancelFor(exerciseName: ...)` call at the end of `logExercise`
    (`:319-322`), whose queue is keyed by the stored name [r1s1.P2-1, r1s2]. OFF: the caller's name in both
    (byte-identical).
  - `moveExerciseLogs`: on a collision the destination keeps its own name (`merged = Map.from(existing)`), but the
    destination's `cancelFor` passes the SOURCE row's name (`:1262-1272`) [r1s2 P3]. With the switch ON it passes the
    name the destination row ends with; OFF unchanged.
  - The switch getter `SyncFlags.exlogStickyNameEnabled` follows `exlogAllCountDrainEnabled` (`sync_flags.dart:426-434`).
- **Display, stated [r1s1.P2-2, r1s2].** "Last caller's spelling" becomes "first caller's spelling" for the day's row
  (the receipt, Train's expanded and preview rows, the coach snapshot). The spellings can differ only by case and
  outer whitespace (the key requires equality under lowercase-trim); a coach-first lowercase spelling then stays for
  that day. Accepted: it is the price of one cloud row. b2b-ii's canonical spelling would also fix the display.
- **Claim 1, precise [r1s1 P3].** No second key for case or outer-whitespace variants; a different string (an
  unresolved coach slug, `tool_dispatcher.dart:394`) is a different exercise, not a twin.
- **Claim 4, sourced [r1s2 P3].** "No store build was ever pre-v8": CLAUDE.md 1 (the app is not live in any store;
  every account is a test account).
- **C, amended.** Add: an untimed pending delete under the stored spelling plus a re-log in another spelling is
  cancelled (mutant: the caller's name passed); the move-collision cancel uses the destination's name (mutant: the
  source name); a whitespace-only stored name takes the caller's name (mutant: `trim` removed); a closed config box
  reads ON (the catch); OFF overwrites and cancels with the caller's name, byte for byte; a Train re-log after a
  coach log keeps the coach spelling (the stated display). After the change, `grep -rn "exercise_name" test/` for any
  test pinning the overwrite (CLAUDE.md 4.9) and repoint it with its reason.
- **D, amended.** OI-567 stays OPEN, re-scoped to S1/S2 (b2b-ii); item 1 (legacy keys) and the migrator's
  device-wide flag are recorded `verified_clean` for real users with the source above. Board: a b2b-ii row before b3.

### 4e-i-b2b v1.2 (after round 2; SUPERSEDES v1 A and v1.1 A) — rename tombstones the old spelling
Round 2 (seats 3 and 4, 2026-12-03): no P0. Seat 4 P1 refuted claim 3 for the sticky name: exact-name readers key
history on the stored `exercise_name` (`progression_resolver.dart:92-102` builds `lastSession[name]`, looked up by the
plan's name at `:157`; `e1rm_history.dart:33-40` `byExercise[name]`; the id fallback needs a Hive `exercise_id`, which
the conversational coach path never passes). A sticky first spelling would lock a coach-lowercase name in after
Train's own re-log, which today corrects it. Seat 3 P2-2 found two more exact readers of the same kind (the type
heals `auth_session_bootstrapper.dart:1280`, `logging_type_repair_migrator.dart:125-132`). So the stored name is NOT
made sticky. Points cited `[r2s3.n]` / `[r2s4.n]`.

- **A (replaces v1 A and v1.1 A): a re-log that changes the stored spelling queues a timed delete of the OLD
  spelling.** In `logExercise`, after `await box.put(key, entry)` and `_appendToIndex` succeed: when the switch is ON,
  `existing is Map`, `existing['exercise_name'] is String`, it is not blank after trim, and it differs EXACTLY from
  `exerciseName`, call `PendingExlogDeletes.add(workoutLogId: SyncService.workoutLogIdForDate(dateStr), exerciseId:
  <old stored name>, setNumber: resolveSummarySetCount(existing))` (no explicit time: `add` stamps now). Inside its own
  try/catch with `ErrorTelemetry.recordNonFatal(reason: 'workout_write_service_rename_exlog_queue')`: a queue failure
  leaves today's state (the twin), never fails the log.
  - Why it is right: it is exactly `deleteLog(old spelling)` followed by a log of the new spelling, the path L1a-2
    built ("the newest action wins"). The drain (`sync_workout.dart` `_drainPendingExlogDeletes`, all-count branch)
    tombstones live cloud rows with `exercise_id` = the old spelling and `completed_at <= deleted_at_ms`; the new
    spelling is a different `exercise_id`, untouched. The exercise-log summary upsert body never carries `deleted_at` (`sync_workout.dart:447-466`).
  - Rename back (X -> Y -> X the same day): the X delete (time T1) stays queued (`cancelFor` cancels only untimed
    entries); the X push carries `completed_at = max(resolved, updated_at_ms)` > T1, so in either order (push then
    drain, or drain then push) the newest X row survives and the older X rows are tombstoned; Y is tombstoned by its
    own entry (T2). One live row per spelling at most, and only the current spelling live.
  - Old spelling never pushed (renamed before the first push): the drain touches 0 rows, `empty_pass`, the entry
    goes after the next pass (the same as a `deleteLog` of a never-pushed row).
  - Order: after the put, never before: a failed put must not tombstone a cloud row the box still holds under that
    spelling (the skip index would not re-push an unchanged row).
  - Hive is byte-for-byte today's: the stored name is the caller's (last wins), every reader (progression, e1RM,
    the heals, the receipt, Train rows, the snapshot) sees exactly what it sees today. Only `userBox`'s
    `pending_exlog_deletes` gains an entry on a rename.
  - The `cancelFor` at the end of `logExercise` is unchanged (it passes the new = stored name; v1.1's change is
    dropped, as is v1.1's move-collision change: both reach only untimed entries, which no current build writes
    [r2s3 P2-1, r2s4 P2-4]).
  - Kill switch `configBox['disable_exlog_rename_tombstone']` (exactly `true`) through `SyncFlags.exlogRenameTombstoneEnabled`
    (`sync_flags.dart`, the `exlogAllCountDrainEnabled` shape: closed box -> ON). OFF = no queue entry, byte for byte.
- **Claim 2 restated.** On one device the rename was the one producer of a second live cloud row; with A the old
  spelling's row is tombstoned instead of left live. S1/S2 (two devices, the restore race) stay b2b-ii, unchanged.
- **Benefit stated [r2s3 P3-5].** Today a rename leaves the old spelling's cloud row live after a later `deleteLog`
  (which queues only the current spelling), and a restore resurrects it; with A the old spelling was already
  tombstoned.
- **C (replaces v1 C and v1.1 C)**, `test/contracts/exlog_rename_tombstone_behavioral_test.dart`, real Hive through
  `logExercise`:
  - log "Bench Press", re-log "bench press": the queue holds ONE entry {the day's id, `exercise_id` "Bench Press",
    set count of the first row, a time}; the Hive row's name is "bench press" (today's behaviour, pinned);
  - re-log in the SAME spelling: no entry; a different exercise the same day: no entry;
  - stored name blank / whitespace-only / not a String: no entry;
  - OFF (`disable_exlog_rename_tombstone` true): no entry; closed config box reads ON;
  - X -> Y -> X: two entries (X at T1, Y at T2), X's T1 < the row's `updated_at_ms`;
  - a put that throws (test seam or a closed workoutBox) queues nothing;
  - the drain, through the existing delete harness (`test/sync/exlog_delete_u4_behavioral_test.dart`'s fake), sends
    the all-count UPDATE filtered on `exercise_id` = the OLD spelling with the entry's cutoff [r2s4 P2-1: the seam is
    named; the push bundle itself is not called].
  - Mutants: the guard's `!=` -> `==`; the new name queued instead of the old; the switch ignored; the switch
    polarity; the `trim().isNotEmpty` clause removed; the add moved before the put; the set count from the new row.
  - After the change, `grep -rn "pending_exlog_deletes\|PendingExlogDeletes" test/` for tests that assume an empty
    queue after a re-log, and repoint with reason.
- **D, amended.** Tier unchanged (platform). SoT: `pending_exlog_deletes` gains the writer `logExercise` (rename);
  `lib/core/services/CLAUDE.md` row and naming row for the switch. OI-567 stays OPEN for b2b-ii (S1/S2), item 2's
  single-device producer recorded fixed by this unit, item 1 verified_clean for real users (CLAUDE.md 1). Switch
  removal joins b3. The live count (289 rows, 0 twin groups) is re-run before the OI text changes [r2s4 P3-2].
- **Cites re-anchored [r2s3 P3-1, r2s4 P3-1].** `moveExerciseLogs` queue `add` `:1273-1277`, `cancelFor`
  `:1278-1281`; push `exercise_id` `sync_workout.dart:347-348`; restore guard `:1321`, put `:1323`.

### 4e-i-b2b v1.3 (after round 3; amends v1.2) — cutoff = the old row's own pushed time; both drain switches
Round 3 (seats 5 and 6, 2026-12-03): no P0; v1.2's mechanism (a rename queues a delete of the old spelling) stands,
with two P1s on HOW it queues. Points cited `[r3s5.n]` / `[r3s6.n]`.

- **Cutoff [r3s5 P1-1].** v1.2 stamped "now". The drain tombstones every live old-spelling version with
  `completed_at <= cutoff`, so "now" also took another device's NEWER sets under the old spelling that this device
  never saw (a twin became lost sets). The entry's `deletedAtMs` is instead the `completed_at` this device's push
  sends for the OLD row: every version this device pushed carries that time or an earlier one, and anything newer
  (another device's append, or this device's own re-log back to that spelling) is later and is spared.
  - One rule, extracted: a public helper on `SyncService` (beside `workoutLogIdForDate`; static or on `SyncService.instance`, as the
    private resolver allows), `exlogPushedCompletedAtOrNull(
    Map row, {required String hiveKey})`. It derives the day exactly as `_buildExlogPushBundle` does (`date`, else the
    key's date, else `created_at`'s IST day) and returns `latestWriteIso(_resolveCompletedAtOrNull(row,
    dateKeyPrefix: day), row['updated_at_ms'])`, or null when nothing resolves. `_buildExlogPushBundle` calls the SAME
    helper for its `completedAt` (keeping its own now-fallback with the `sync_completed_at_fallback` event when the
    helper returns null), so the pushed value and the cutoff cannot drift. Byte-identical push output: pinned by the
    existing push tests plus a new equality test over the resolver chain's shapes (created_at only, updated_at_ms
    only, both, date-prefix only).
  - Null (no resolvable time): queue NOTHING (an unknown cutoff never tombstones).
  - X -> Y -> X: the X entry's cutoff is the old X row's pushed time T_x; the re-logged X row's `updated_at_ms` is
    later, its pushed time is later, it survives in either order. The tie (same millisecond) is the L1a-2 clock
    residual, stated [r3s6 P2-1].
- **Both drain switches [r3s5 P1-2, r3s6 P1-1].** With `disable_exlog_allcount_drain` engaged the drain is the
  pre-L1a-2 same-count upsert, which ignores the entry's time and would tombstone the CURRENT live row on a rename
  back. The rename queues only when `SyncFlags.exlogRenameTombstoneEnabled && SyncFlags.exlogAllCountDrainEnabled`.
  The new switch's removal waits for the drain switch's removal.
- **Residuals, stated (pre-launch, test accounts only, CLAUDE.md 1):**
  - the queue is a read-modify-write list with unserialised writers (`add` / `remove` / `markEmptyPass`); a lost
    rename entry = today's twin; the class `deleteLog` already has [r3s6 P2-4];
  - the restore's queued-delete skip (`sync_workout.dart:1140-1169`, keyed `wlid|exercise_id`, no time) also skips
    the OLD spelling's cloud rows while the entry is queued; with the local key present (the rename case) nothing
    changes; v1.2's "every reader byte-identical" now lists this reader [r3s6 P2-5];
  - per-set rows (`workout_log_sets`) under the old spelling stay live, as after `deleteLog`; restore and the server
    readers join them to LIVE summaries by exact `exercise_id`; "one live row per spelling" is about summaries; the
    4e-ii volume design must join set rows the same way (added to its open points) [r3s5 P2-3, r3s6 P3-2];
  - the drain runs before the new spelling's push: a new-spelling upsert that is rejected leaves the exercise absent
    from the cloud until its next edit (today the old row stays live); same class as `deleteLog` [r3s5 P2-4];
  - a push snapshotted before the rename that lands after the first drain pass is caught by the second (`empty_pass`)
    pass, which survives an app restart (the queue is in `userBox`) [r3s5 P2-5];
  - an account swap between the put and the `add` (`WorkoutWriteService` has no owner guard; the same window
    `deleteLog`/`cancelFor` have): the build reads `HiveUserSession.currentOwnerFullId` before the put and
    skips the `add` when it differs after the put [r3s5 P3-1];
  - a legacy row with a null/blank stored name was pushed under the Hive key (`exercise_name ?? key`); the guard
    queues nothing for it [r3s6 P3-1].
- **C (amends v1.2 C):**
  - the entry's `deleted_at_ms` equals `exlogPushedCompletedAtOrNull(old row)` (mutant: now); a row with no
    resolvable time queues nothing;
  - drain switch engaged -> no entry (mutant: the `exlogAllCountDrainEnabled` clause dropped) [both seats];
  - the fixture's re-log adds a NON-duplicate set (different weight or reps), so the old and new set counts differ
    and the entry carries the OLD count (mutant: the new row's count) [r3s6 P2-3];
  - times pinned through explicit `updated_at_ms` in seeded rows (no wall-clock race) [r3s6 P2-1];
  - the put-before-add ORDER is pinned by source position, PRESENCE-ONLY, as
    `pending_exlog_deletes_writer_to_reader_test.dart:90-103` already does for the move (a box put cannot be made to
    throw from a test; v1.2's "put throws" test is dropped) [r3s5 P2-1, r3s6 P2-2];
  - after a rename the timed entry survives the tail `cancelFor` [r3s5 P2-2];
  - the rename entry equals (workout_log_id, exercise_id, set_number) of the entry `deleteLog` would write for the
    old row [r3s5 P2-2];
  - a restore with the entry queued and the local key present leaves the Hive row untouched [r3s5 P2-2];
  - drain through the U4 harness, both orders (push then drain; drain then push), the UPDATE filtered on the OLD
    spelling with the row's own cutoff; the server-side suffix and key release are proven by
    `test/sql/workout_log_exercises_delete_final_rename_live_verify.sql`, not by the Dart fake;
  - the helper equality test (push value == helper value) over the resolver shapes, and a mutant in the helper turns
    the push tests red too;
  - grep `exlog_delete_u4_behavioral_test.dart` and the two writer-to-reader queue tests for a re-log in another case.
- **D (amends v1.2 D).** `workout_write_service.dart` gains a `sync_flags.dart` import (a new platform -> account
  edge): run `blast_radius_sync_engine_platform_test.dart` locally [r3s5 P3-2]. The `pending_exlog_deletes` SoT entry
  (`docs/sot_registry.yaml`) and `lib/core/services/CLAUDE.md`'s row gain the rename writer and the helper.
  Cite fix: the summary body is `sync_workout.dart:443-463`.

### 4e-i-b2b v1.4 (after round 4; amends v1.3) — the rename's reach is bounded by the push's own reach
Round 4 (seats 7 and 8, 2026-12-03): no P0. Seat 8: the mechanism is sound on one device in every order walked,
four P2s. Seat 7: two P1s, both cross-device. Points cited `[r4s7.n]` / `[r4s8.n]`.

- **The bound, stated [r4s7 P1-1, r4s8 P2-1].** Seat 7: the entry also tombstones OLDER old-spelling rows another
  device pushed that this device never merged; seat 8: the cutoff is the old row's last LOCAL write, so another
  device's versions pushed between this device's last push and that write are taken too. Both are true and neither
  is new loss: migration 155's `workout_log_exercises_single_live` (BEFORE INSERT, `155_wle_single_live_summary.sql:236-268`)
  keeps ONE live summary per `(user_id, workout_log_id, exercise_id)`, "last push wins", whatever the rows'
  `completed_at`; and a same-count push overwrites in place (natural-key upsert). So when this device pushes its
  old-spelling row (as it does today, on the next pass after any local write), every other device's live row of
  that spelling and day is superseded already, older or newer. The rename's entry tombstones a SUBSET of that: only
  rows with `completed_at <=` this device's own time for the row. The cloud's cross-device rule for one spelling
  (last writer wins, no set merge) is unchanged; merging sets across devices is b2b-ii (S1/S2).
  - The one case where today differs: the old spelling was never pushed from this device (renamed before its first
    push). Today the other device's row stays live beside this device's new spelling (a twin); with A it is
    tombstoned up to this device's time, exactly what this device's push of the old row would have done.
    `v1.2`'s "the drain touches 0 rows" is corrected to: 0 rows unless another device pushed that spelling for the
    day [r4s7 P1-1].
  - Cutoff wording corrected: "the old row's last local write time, as its push would send it" (not "its pushed time").
- **The time rule as one pure function [r4s8 P2-4, r4s7 P3-2, r4s7 P2-1, r4s8 P3-1/P3-2].** Steps 1-6 of
  `_resolveCompletedAtOrNull` move, unchanged, into a pure top-level function in `lib/core/services/sync/exlog_push_rules.dart`
  (beside `latestWriteIso` and `exlogPushDayOf`), `resolveCompletedAtOrNull(Map row, {String? dateKeyPrefix})`;
  `_resolveCompletedAtOrNull` becomes a one-line wrapper (it also feeds `workout_logs`, unchanged). A second pure
  function `exlogPushedCompletedAtMsOrNull(Map row, {required String day})` returns the push's value as a UTC
  instant in whole milliseconds, rounded UP (`+1` when the parsed instant has sub-millisecond digits), with an
  offset-less string read as UTC (as Postgres reads it), or null when nothing resolves or the string does not parse
  [r4s7 P2-2, r4s8 P2-2]. The bundle keeps its own `date` derivation (byte-identical, including its throwing cast)
  and its own now-fallback; `logExercise` passes `day = exlogPushDayOf(key, existing)` (the total function), and
  queues under `SyncService.workoutLogIdForDate(that day)` [r4s7 P2-1, r4s8 P3-2]. For canonical keys this equals
  the call's `dateStr`; a row whose `date` field differs is queued under the day it was pushed under.
- **Mid-flight drain switch, stated [r4s7 P1-2, r4s8 P2-3].** The drain reads `exlogAllCountDrainEnabled` at each
  pass; engaging `disable_exlog_allcount_drain` AFTER a rename entry is queued runs the pre-L1a-2 same-count upsert,
  which ignores the cutoff and, on X -> Y -> X at an equal count, tombstones the current X row. `deleteLog`'s entries
  have the same latent class today; the switch is dev-panel only (`sync_flags.dart:419-425`) and exists to fall back
  in an incident. Stated residual, test accounts only (CLAUDE.md 1). The queue-time gate stays (no rename entry is
  queued while the old drain is selected).
- **Residuals added:** the restore skip also hides another device's newer old-spelling rows from a restore on this
  device while the entry is queued (until it drains) [r4s8 P3-3, r4s7 P3-4]; `add` replacing a same-triple entry
  takes the arriving time (a rename entry can replace an undrained `deleteLog` entry with an earlier cutoff; the
  earlier cutoff still covers every version this device pushed) [r4s7 P3-1]; a restored row whose cloud
  `exercise_id` differs from its `exercise_name` is not reached (same class as the null-name residual) [r4s7 P3-3].
- **Owner guard, testable [r4s7 P2-3, r4s8 P2-5].** `logExercise` reads `HiveUserSession.currentOwnerFullId` before
  the put and passes it with the queue call to a small `@visibleForTesting static Future<void>
  queueRenameTombstone({required Map existing, required String key, required String newName, required String? ownerAtPut})`
  that returns without queuing when the owner now differs; the guard is tested by calling it with a mismatched owner,
  and its call position after the put is pinned by source position (PRESENCE-ONLY). The function touches no Supabase
  client (pure rules + `PendingExlogDeletes.add`).
- **C additions:** day shapes in the helper-equality test (`date`, key day, `created_at` day; the bundle and the
  helper agree) [r4s7 P2-4]; the ceiling (`...00.123456Z` and `...+00:00` and offset-less) with a floor mutant;
  null / unparseable -> no entry, with a "now" mutant; owner mismatch -> no entry, with the compare dropped as a
  mutant; the queue's `workout_log_id` from the old row's day, with a `dateStr` mutant on a row whose `date` field
  differs; a fake cloud holding another device's OLDER old-spelling row, asserting the UPDATE's filter (the U4 fake
  evaluates `lte`, `exlog_delete_u4_behavioral_test.dart:126-153`); before the extraction, `grep -rn
  "_resolveCompletedAt\|_buildExlogPushBundle" test/` and repoint the slicing tests (`completed_at_preservation_test.dart`,
  `workout_logs_null_ts_test.dart`, `sync_natural_key_guard_test.dart`, `duration_seconds_aggregate_populated_test.dart`),
  never loosen.
- **Cite.** Summary body `sync_workout.dart:443-465`; re-anchor every cite at build time.

### 4e-i-b2b v2 normative spec (SUPERSEDES v1 to v1.4) — one spelling at the writer, no cloud delete
**Why v1.x is dropped (round 5, seats 9 and 10, 2026-12-03, both independently).** Every v1.x mechanism that
tombstones the OLD spelling from the device reaches rows another device pushed: the cloud key `exercise_id` (the
exact spelling) is shared by every device, and `completed_at` is a write time, not a "who pushed it" stamp, so no
cutoff a device can compute limits the delete to its own rows (seat 9/10 P1: device B pushes the old spelling after
this device with an older `completed_at`; the rename's delete takes it; B never re-pushes it). Rounds 1 to 5 each
found a new cross-device leak of that one mechanism; the lesson `feedback_remove_mechanism_when_rounds_chase_its_symptoms`
applies: remove the delete, remove the cause.

**The cause.** Two spellings of one exercise exist only because callers pass different spellings for the same
library exercise: Train passes the plan's (library) name; the coach passes the model's text or a draft name
(`conversational_log_handler.dart:424`, `tool_dispatcher.dart:394-437`); `logExercise` stores the caller's text
(`workout_write_service.dart:267`), and the push keys the cloud row on it (`sync_workout.dart:347-348`).

- **A. Canonical spelling at the writer.** `logExercise` stores, for `'exercise_name'`, the canonical spelling of
  the caller's name: a new pure function `canonicalExerciseSpelling(String callerName, Iterable<Object?> knownNames)`
  (the call site passes the `name` of every `exerciseBox` value and of every `customBox` value under a
  `custom_exercise_` key) in `lib/core/utils/exercise_name_identity.dart` (beside `exerciseNameKey`):
  - collect the `name` of every library row (`exerciseBox` values) and every custom EXERCISE row (`customBox`
    values of the custom-exercise shape) whose `name.trim().toLowerCase() == callerName.trim().toLowerCase()`
    (the SAME equality as `exlogKey`, so the Hive key never changes; aliases are NOT used: an alias is a different
    key);
  - exactly one distinct spelling among them -> that spelling (the stored name, trimmed as the row stores it);
  - two or more distinct spellings (ambiguous) -> the caller's name unchanged (today's behaviour);
  - none (an UNKNOWN name) -> the existing row's stored name when the row exists and its `exercise_name` is a
    non-blank String (sticky), else the caller's name. Sticky is safe here and only here: an unknown name is never
    a plan name (plans are built from the library), so the exact-name readers seat 4 found (progression,
    e1RM) cannot be keyed on the caller's spelling of it. This is a second step in `logExercise`, not in the
    pure function (which returns null for none);
  - total: a closed/unreadable box counts as no rows (try/catch at the call site, as `_resolveLoggingType` does).
  - The result is used for `'exercise_name'` only. The lock key, the Hive key (both normalised already), the type
    resolution (already case-insensitive), `_rescanPrFor` (case-insensitive) and the tail `cancelFor` take it too, so
    the queue key equals the stored name; every one of these is unchanged in effect.
  - Kill switch `configBox['disable_exlog_canonical_name']` (exactly `true`) via `SyncFlags.exlogCanonicalNameEnabled`
    (the `exlogAllCountDrainEnabled` shape: closed box -> ON). OFF = the caller's name, byte for byte.
- **Effect.** Every writer and every device stores the library's (or the user's custom row's) spelling for a known
  exercise, so a re-log cannot change it, the push keys one `exercise_id`, and migration 155 keeps one live summary.
  This also removes S1 (two devices, one library) and S2 (a restore of the canonical spelling racing a local log)
  for known exercises, with no cloud delete. Readers keyed on the exact name (progression `lastSession[name]`,
  `e1rm_history`, the type heals) now see the plan's spelling for coach logs too: the coach-lowercase miss seat 4
  found in round 2 is FIXED, not frozen.
- **Residuals, stated (CLAUDE.md 1: every account is a test account).**
  - Unknown names (not in the library or the user's customs, e.g. an unresolved coach slug): one device never
    renames (sticky); two devices logging case variants of the same unknown name the same day still make two cloud
    rows (S1 for unknown names only). Counted live before closing (today: 0 twin groups of 289 live rows).
  - A row stored BEFORE this build in a non-canonical spelling, re-logged the same IST day after the upgrade, is
    renamed once (today's behaviour); from then on the spelling is stable.
  - A cloud row restored in a non-canonical spelling (older build) is written to Hive as is (the restore writes the
    cloud's `exercise_name`); the next same-day re-log renames once.
  - Ambiguous libraries (two spellings of one name) keep the caller's name.
  - A library update that changes a spelling renames once on the day of the update.
- **B. Not built:** the twin merge and any cloud delete (above); OI-567 item 1 (legacy keys) `verified_clean` for real
  users (CLAUDE.md 1).
- **C. Tests.** `test/core/canonical_exercise_spelling_test.dart` (pure): one match -> its spelling; case and outer
  whitespace variants -> the same result; none -> caller; two distinct spellings -> caller; a custom row; an alias
  is NOT used; non-Map / non-String rows ignored. `test/contracts/exlog_canonical_name_behavioral_test.dart` (real
  Hive, through `logExercise`): library "Bench Press", a coach log "bench press" stores "Bench Press"; then a Train
  log "Bench Press" leaves one row named "Bench Press" (no rename); a custom exercise likewise; an unknown name is
  stored as given and a re-log of it in another case keeps the first spelling (sticky); the sticky step does NOT
  apply to a known name (a legacy non-canonical stored row is renamed to the canonical); OFF stores the caller's name; a closed `configBox` reads ON; a closed `exerciseBox` stores the
  caller's name; the tail `cancelFor` receives the stored (canonical) name (seeded untimed entry); a progression
  read (`ProgressionResolver` path or its `lastSession` builder) keyed by the plan's name finds a coach-logged
  session. Mutants: canonical result ignored at the put; ambiguity guard removed (first match wins); equality
  changed to exact case; switch ignored; switch polarity; alias added to the match; sticky applied to known names too; sticky removed.
  Before building: `grep -rn "exercise_name" test/` for tests asserting the coach's raw spelling is stored, and
  repoint with reason.
- **D. Records.** Tier: platform (`sync_flags.dart`), account (`workout_write_service.dart`), feature
  (`exercise_name_identity.dart`: `lib/core/utils` default, `docs/blast_radius.yaml:710`): full pipeline. SoT `hive_field_name_exlog` (the
  stored name is canonical), `lib/features/train/CLAUDE.md`, `lib/core/services/CLAUDE.md` row, naming row for the
  switch. OI-567 stays OPEN only for the unknown-name residual if the live count shows any; otherwise closed with the
  measured evidence. Switch removal joins b3. The board's b2b-ii row is not needed if A covers S1/S2 for known names
  (the plan review decides).
- **Out of scope:** b3, 4e-ii, 4e-iii, 4f.

### 4e-i-b2b v2.1 (after v2 round 1; amends v2)
v2 round 1 (seats 11 and 12, 2026-12-03): no P0; one P1 (seat 12), the rest P2/P3. Points cited `[v2r1s11.n]` /
`[v2r1s12.n]`.

- **Sticky step REMOVED [v2r1s12 P1-1].** "An unknown name is never a plan name" is false: a plan keeps a library name
  the seed later retired (`seed_service.dart:373` `pruneRetired`; the old name becomes an alias, `:140`), and a custom
  exercise can be absent from `customBox` until its restore ran (`sync_community.dart:354-384`). Sticky would then
  freeze a coach spelling against Train's plan name in the exact-name readers. Unknown names keep today's behaviour
  (the caller's name, last writer wins); no second mechanism is added for them. `canonicalExerciseSpelling` returning
  null means: store the caller's name.
- **The cause, corrected [v2r1s11 P2-1, v2r1s12 P3-2].** The coach's `log_set` already stores the library or custom
  row's own name when its id resolves (`tool_dispatcher.dart:396-397`, `_resolveExerciseName` `:2193-2220`). Model or
  draft text reaches `logExercise` through the chat-draft handler (`conversational_log_handler.dart:424`,
  `exercise.name`) and a `log_set` whose id does not resolve (name = the id). Other callers (the
  `WorkoutRepository.logExercise` shim `workout_repository.dart:1373`, the dev simulation `simulation_service.dart:522`)
  go through the same writer and get the same rule.
- **Name sources, exact [v2r1s11 P2-2/P2-5, v2r1s12 P2-2].** `knownNames` = the `name` of every `exerciseBox` value,
  plus the `name` of every `customBox` row for which `ExerciseRepository.isCustomExerciseRow(key, row)` is true (the
  app's own predicate: `type == 'exercise'` or the `custom_exercise_` prefix; foods and other rows excluded). Aliases,
  `swapped_from`, plan rows: NOT sources. The bundled library has 872 names, none with outer whitespace and none equal
  under lowercase (checked by seat 12), so ambiguity is reachable only through custom or community rows; ambiguity ->
  the caller's name.
- **Equality and return value [v2r1s11 P3-5, v2r1s12 P2-3].** Match with `exerciseNameKey` (the one definition);
  return the matching row's RAW `name`, untrimmed (Train passes the plan's raw copy of it; the cloud key is exact).
- **Read failures [v2r1s11 P2-3, v2r1s12 P2-4].** One try/catch PER box: a closed `customBox` still lets the library
  match. With sticky removed, an unreadable `exerciseBox` simply means the caller's name (today's behaviour).
- **Residuals, restated (CLAUDE.md 1: every account is a test account) [v2r1s12 P2-1, v2r1s11 P2-4, P3-6].**
  - Unknown names (unresolved coach ids, retired library names, a custom not yet restored): today's behaviour; a
    case variant logged after the other the same day renames the row, and the push keys a second cloud row that
    stays live (the OI-567 item-2 effect, for those names only).
  - The ONE rename on upgrade: a row stored before this build in a non-canonical spelling (or restored so from an
    older build's cloud row), re-logged the same IST day, is renamed to the canonical spelling once; the old
    spelling's cloud row stays live for that day (and a later `deleteLog` queues only the new spelling); from then on
    the spelling is stable.
  - Mixed builds: a device on an older build logging a case variant the same day recreates S1 for that day.
  - A case-only library spelling change: a plan generated before it keeps the old spelling, logs store the new one,
    and the exact-name readers (progression, e1RM) miss that day until the plan regenerates.
  - Historic coach rows already stored in lowercase stay as they are; the exact-name improvement applies to new logs.
- **Display [v2r1s12 P2-5].** The tool reply (`tool_dispatcher.dart:455-456`) and the draft receipt
  (`conversational_log_handler.dart:422`) keep showing the caller's text; no reader compares them exactly;
  `loggedNameForPlannedExercise` and `chat_logged_exercises` key through `exlogKey`. Unchanged.
- **C, amended.**
  - pure tests: raw untrimmed return (mutant: trim); " bench press " for library "Bench Press" -> "Bench Press";
    a library row and a custom row of the same lowercase name in two spellings -> null (caller); aliases ignored;
    the ambiguity and alias mutants use a caller spelling that differs from every candidate [v2r1s11 P3-3];
  - behavioural: a `type: 'exercise'` custom row under a non-prefixed key canonicalises; closed `customBox` + open
    `exerciseBox` still canonicalises; closed `exerciseBox` stores the caller's name; a legacy non-canonical row for a
    known name re-logged -> renamed to the canonical (the stated one-time rename); the seeded untimed queue entry is
    written RAW into `userBox['pending_exlog_deletes']` (`add` stamps a time) [v2r1s11 P3-2]; a progression lookup by
    the plan's name finds a coach-draft session.
  - mutants dropped as unobservable: the canonical name in the lock key and in `_rescanPrFor` (both already
    case-insensitive) [v2r1s11 P3-4]; the sticky mutants (sticky removed).
  - before coding: `grep -rln "logExercise(" test/` (48 files) and `grep -rn "exercise_name" test/` for an asserted
    raw coach spelling; list the repoints in the diagnose doc [v2r1s11 P3-8].
- **D, amended.** `exercise_name_identity.dart` is account tier (`lib/core/**`, `docs/blast_radius.yaml:710-711`)
  [both P3-1]; the batch is platform (`sync_flags.dart`). Recompute the `hive_field_name_exlog` / `logExercise` SoT
  ranges per commit (`docs/sot_registry.yaml:2419-2420`) [v2r1s11 P3-7]. OI-567 stays OPEN (not parked: the unknown-name
  residual reaches real users after launch too) with the unknown-name and mixed-build residuals as its remaining
  scope; the board gets a b2b-ii row (before b3) that decides them: a server-side canonical cloud key for those
  names, or a founder call to accept. The live count is re-run after the build.

### 4e-i-b2b v2.2 (after v2 round 2; CONVERGED) — final amendments
v2 round 2 (seats 13 and 14, 2026-12-03): no P0, no P1 from either seat; converged. Folded (P2/P3):

- **The one rename on upgrade, true wording [v2r2s13 F1, v2r2s14 P2-1].** The old spelling's cloud row stays live
  PERMANENTLY (no cloud delete exists in v2; migration 155 keeps one live summary per EXACT `exercise_id`). A
  fresh-device restore then sees two live summaries that map to one Hive key; the restore is local-wins, so the first
  one processed is written (possibly the older, smaller one) and later pushed under its spelling; a `deleteLog` of
  the canonical row leaves the other to be restored. NEW with v2 for this case only: today a coach re-log of a legacy
  lowercase row keeps its spelling. Exposure: a same-IST-day re-log of a known exercise whose row was stored before
  the build in a non-canonical spelling; test accounts only (CLAUDE.md 1). The post-build live count also counts
  rows whose stored name differs from the library spelling, not only twin groups.
- **Community rows excluded [v2r2s14 P2-2].** `exerciseBox` values with `source == 'community'` are NOT name sources
  (another user's spelling must never become this user's stored name; PR #408 removes them anyway). The worktree is
  synced with `origin/main` (which carries #408) before the build.
- **Other residuals [v2r2s13 F4].** A custom exercise created after logs of that name exist renames the next same-day
  re-log once (the same class as a library spelling change). An untimed pre-L1a-2 queue entry under a non-canonical
  spelling is no longer cancelled by a canonical re-log; it tombstones only the old spelling's cloud key (harmless).
- **Template names [v2r2s13 F5].** A template row can carry the coach's raw text (`workout_repository.dart:1662`); a
  Train log of it is now canonicalised. The build greps that no template name feeds the exact-name progression and
  e1RM lookups and records the result in the diagnose doc.
- **C additions [v2r2s13 F2, v2r2s14 P2-3, P3-2].** A `custom_food_*` / `type: 'food'` row matching the caller does
  NOT canonicalise (mutant: the custom predicate removed); a `custom_exercise_*` row with no `type` canonicalises
  (mutant: predicate narrowed to `type`); a community row is ignored (mutant: the community clause removed); the trim
  mutant is killed by a SYNTHETIC library row whose own name has outer whitespace, returned raw; a closed box is
  closed with `Box.close()` on that box only, and the test asserts the getter's access throws before asserting the
  stored name (a setup error must not pass).
- **Exact-name readers that improve, listed [v2r2s13 F6].** `progression_resolver.dart` `lastSession`,
  `e1rm_history.dart:33`, `ai_snapshot_builder.dart` (`:845`, `:1835`, `:1915`), `_healMismatchedExerciseLogs`
  (`auth_session_bootstrapper.dart:1277-1283`), `logging_type_repair_migrator.dart`.
- **Records.** `docs/blast_radius.yaml:711` (`lib/core/**` account); the switch reader is
  `lib/core/services/sync_flags.dart` (platform, `:668`). The 872-name / no-lowercase-collision fact is re-run at
  build time with a command recorded in the diagnose doc.

### 4e-i-b2b-ii normative spec, v1 (OI-567's remaining scope after b2b, board row l4-4b)
b2b (PR 411, `00b2eae4f`, diagnose `b2b6c1`) made `logExercise` store the canonical spelling of a KNOWN exercise
(`canonicalExerciseSpelling` over non-community `exerciseBox` names and own custom-exercise names). Its stated
residuals: (a) unknown names (an unresolved coach id, a retired library name, a custom exercise not yet restored)
keep today's rename; (b) mixed builds; (c) the one rename on upgrade. v2.1 removed a sticky step for unknown names
because a plan can hold a RETIRED library name (seat 12). This piece closes (a) on one device and decides (b).

- **Measured.** The retired names live on: `SeedService.pruneRetired` deletes retired rows by id (`merged_ids`) and
  the surviving row lists the old name in `name_aliases` (`seed_service.dart:105-106, 341-377`;
  `ExerciseRepository.getByExactName` falls back to aliases, `exercise_repository.dart:58-71, 143-160`). The bundled
  library has 13 alias strings on 13 rows, none with outer spaces, none equal under lowercase to any name or other
  alias (a `python3` scan of `assets/data/exercise_library.json`, 2026-12-03).
- **A1. Alias spellings are known spellings.** `storedExerciseNameFor` adds every String in `name_aliases` of every
  non-community `exerciseBox` row to the known names. Matching stays within one `exerciseNameKey` (an alias string is
  a spelling of ITS OWN key, not of the row's name), so the Hive key never changes; the stored spelling of a retired
  name is the alias text, which is the spelling a plan generated before the retirement carries. Ambiguity rule
  unchanged.
- **A2. Sticky for UNKNOWN names only.** A new pure `hasKnownExerciseSpelling(callerName, knownNames)` (true when any
  known name shares the caller's `exerciseNameKey`). In `logExercise`, when it is FALSE (no library, alias or custom
  spelling of that key: unknown, not ambiguous) and the existing row's `exercise_name` is a non-blank String, store the
  existing name (sticky); else today's rule (the canonical spelling, or the caller's name when none or ambiguous). Why
  it is now safe: the exact-name readers seat 4 found (progression, e1RM) are keyed by plan names; plan names come
  from the library (generator) or a template / custom row; a retired name is now known through A1; a custom name is
  known once `customBox` holds it. What stays: a plan carrying a CUSTOM name logged by the coach before the custom
  row was restored on that device (the restore runs at sign-in) freezes the coach's spelling for that day.
  - The sticky step reads `existing` inside the lock (as W3.3's sticky `exercise_id` does, `workout_write_service.dart`).
  - Kill switch `configBox['disable_exlog_unknown_name_sticky']` (`SyncFlags.exlogUnknownNameStickyEnabled`, closed box
    = ON). A1 rides b2b's `disable_exlog_canonical_name` (it widens the known names).
- **B. (b) mixed builds: verified_clean for real users.** Every build without b2b is pre-launch; the first store build
  carries b2b (CLAUDE.md 1: not live in any store; every account is a test account), so no store user ever runs a
  build that writes a non-canonical spelling of a known name. Recorded in OI-567, not built.
- **C. Residuals stated.** Cross-device unknown names (two devices, two spellings of a name no library knows, one day):
  two cloud rows (the cloud key is the spelling; no device-side fix, b2b's v1.x history). The custom-not-yet-restored
  window above. The one rename on upgrade (b2b, 0 live rows today).
- **D. Tests.** Pure: `hasKnownExerciseSpelling` (match, none, alias text, blank). Behavioural (real Hive, through
  `logExercise`): a library row with alias "Dip (Parallel Bars)": a coach log "dip (parallel bars)" stores the alias
  text; an unknown name logged "zercher carry" then "Zercher Carry" keeps "zercher carry" (sticky); a known name is
  NEVER sticky (a legacy lowercase row of "Squat" is renamed to "Squat", as b2b); an ambiguous name is not sticky
  (caller's name); sticky OFF = b2b's behaviour; the canonical switch OFF disables A1 too; a closed configBox reads ON.
  Mutants: alias source removed; sticky applied to known names; sticky applied to ambiguous names; the switch
  ignored / polarity; the blank guard on the existing name removed.
- **E. Records.** Tier: platform (`sync_flags.dart`). Diagnose (new id, grep first); SoT `hive_field_name_exlog`;
  naming row; the train and services CLAUDE.md rows; OI-567: (a) closed on one device, (b) verified_clean, (c) and
  cross-device unknown names stated; OI-567's status decided in the build (close with stated residuals, or keep OPEN
  only if a reviewer shows a real-user path). Board l4-4b. Switch removal joins b3.

### 4e-i-b2b-ii v1.1 (after round 1) — DECISION: no build; OI-567 (a) goes to the founder
Round 1 (seats 15 and 16, 2026-12-03), both independently: A2 (sticky for unknown names) is unsafe. 56 retired
library ids carry NO alias (`lib/core/services/library_retired_ids.dart` `kRetiredLibraryIdsNoTwin`, pruned by
`seed_service.dart`), so old plans and templates hold names nothing knows; templates can hold the coach's raw text
(`workout_repository.dart:1662`); the community copies PR 408 deletes leave names behind; and a box that cannot be read
turns every known name into an "unknown" one. Sticky would freeze the coach's first spelling against the plan's in the
exact-name readers (`progression_resolver.dart:100,157`, `e1rm_history.dart:33`, `ai_snapshot_builder.dart:845,1835,1915`),
where today the plan's own log corrects it. A1 (aliases as known spellings) is a small gain with its own regression
(a custom exercise differing only in case from an alias makes a b2b-canonical name ambiguous; several aliases are
synonyms, not retirements; seed v28 already had to remove a wrong one). Both are DROPPED: this is the second
mechanism after b2b's v1.x to fail review for the same reason (no device can tell which spelling the other surfaces
hold), so no third device-side attempt is planned.

- **(b) Mixed builds: verified_clean for real users.** Every build without b2b is pre-launch; the first store build
  carries b2b. The web app (app.icanbefitter.com) serves b2b from its next deploy; a stale web tab on an older bundle
  is a test account today (CLAUDE.md 1).
- **(a) Unknown names: blocked on the founder.** What remains: a name no library row, alias or custom row knows (a
  no-twin retired name in an old plan, a coach-text template name, an unresolved coach id) logged the same IST day in
  two case or outer-space spellings (coach first, then Train, or two devices). The row is renamed and the old
  spelling's cloud row stays live (two cloud rows for that day; a restore keeps one). Live today: 0 such groups (289
  rows). The only fix that does not reach other devices' rows is a server-side canonical cloud key (the server
  decides one spelling per (user, day, lower(trim(name))) at write time), a catastrophic-tier change to the exercise-log
  table, its triggers and every device's drain and restore matching. Founder decision, asked in the final report:
  accept (record at launch) or build the server key as its own landing.
- **(c) The one rename on upgrade:** b2b's stated residual, unchanged (0 live rows).
- **Records:** OI-567 stays OPEN, "Blocked on: founder decision (accept, or a server-side canonical cloud key)";
  board row l4-4b done with this decision; no code, no switch.

### 4e-i-b3 split and 4e-i-b3-i normative spec, v1 (board row l4-2)
b3 as written (badge S8, banner S9, morning-alert S7, deleting the rescans, the `is_pr` read ban S3, three switches) is
split before round 1 (CLAUDE.md 4.12.1: b2 needed four sub-landings; b3 touches the writer, the push, four readers and
three switches). S7 is already live (b2a-ii, PR 410: `morning-alert/message.ts` reads `recent_prs[0]` with the
`[yesterday-6, yesterday]` window, sanitised name, optional `yesterdayIST`); nothing of R8 remains.
- **b3-i (this spec): the badge and the FINISH banner read the rule.** Two readers, no deletions. Feature tier plus
  `lib/core/services/badge_service.dart`.
- **b3-ii (next): the stored flag dies.** Delete `_rescanPrFor` / `_rescanAllPrsFor` and every write of `is_pr` to
  Hive (logExercise, the edit sheet, the restore writer); delete the three switches `disable_exlog_push_pr_rule`,
  `disable_device_pr_rule`, `disable_exlog_canonical_name` with their OFF paths (b1 round 3 Q5); move the last
  fallback readers (`DevicePrFlags.isPrOf`'s stored read for an unseen or newer key, `ai_snapshot_builder.dart:1315`
  `isPr ?? log['is_pr']`, `_getPRTimelineSummary`, the receipt's `log['is_pr']` at `workout_receipt_card.dart:446`,
  `sync_workout.dart:674` OFF) to the rule; the ban test (S3: `log['is_pr']`, `m["is_pr"]`, a const) allowing only
  the push payload key (`sync_workout.dart:460`); repoint the R7/R11 writer pins. Own spec and two rounds.

**b3-i, measured (2026-12-03, branch base main `ea0e20431`).**
- Badge: `BadgeService.checkAll` (`badge_service.dart:125-145`) calls `countBeatenPrs(WorkoutReadService.exlogRows
  (box))` (`:96-121`): per name key, a row counts when its best per-set WEIGHT is > the max weight of every strictly
  earlier IST date and that max is > 0. Weight only; every row (two rows of one day both count); no undated floor.
- Banner: `ActiveWorkoutNotifier._persistCompletion` (`train_provider.dart:2495-2613`) builds three maps (best weight,
  best reps, best duration; the duration map is built and never read) over every exlog row NOT dated the session's
  save day, then a per-exercise loop compares the session's checked working sets: weight types by max weight, and
  `bodyweight_reps` by max reps; every other type gets no line. Lines `Name: 110.0kg (was 100.0kg)` /
  `Name: 13 reps (was 12 reps)`. The scan runs BEFORE the saves; `state.copyWith(detectedPRs:)` at `:2730`, after
  `markCompleted` and `afterCompletion`. Reader: the completion sheet (`completion_sheet.dart:76`).
- `logExercise` MERGES into the day's row (same `exlog_<date>_<hash>` key; sets appended after the 60 s dedup,
  `workout_write_service.dart:200-260`), so a second same-day session and a coach log of that day share one row and
  one value (the day's best). `WriteResult.logKey` carries the key.
- The rule: `prFlagDetailsOf` (`exercise_pr_flags.dart:107`), one walk shared with the push and the device readers.

**A. `PrFlag` carries the earlier best (pure, one walk).**
- `PrFlag` gains `earlierBest` (`ExercisePrRowValue?`): for a flagged row, the value of the best row of the strictly
  earlier resolved days of its name (the day-best row the walk already holds), else null. Filled only in the details
  run (`values != null`); `prFlagsOf` / `prFlagsOfYielding` (the push) are unchanged in output.
- `bool get beaten => isPr && earlierBest != null` (a first-ever log, or a first dated log over only undated rows, is a
  PR and not beaten). `String get earlierBestText` = the same formatter as `text` over `earlierBest`.
- Invariant pinned: `prFlagDetailsOf(rows)[k].isPr == prFlagsOf(rows)[k]` stays (the existing oracle test).

**B. S8 badge.** `countBeatenPrs(Iterable<MapEntry<String, Map<String, dynamic>>> keyedRows)` = the number of
`beaten` values of `prFlagDetailsOf(keyedRows)`; `checkAll` passes `WorkoutReadService.keyedExlogRows(box)`. Stated
changes: non-weight PRs count (reps, time, distance, by the rule's value); one row per name per day (the day's best);
an undated row raises the floor as the PR list does; `firstPr` / `prs5` unlock one way, so a test account may unlock
on the next `checkAll` (pre-launch, CLAUDE.md 1). Repoint `exlog_type_filter_reader_drift_behavioral_test.dart:104-
242` to the new signature; keep the weight-only rule and the "every row counts" rule as mutants.

**C. S9 FINISH banner.**
- Delete the three maps and the per-exercise PR loop (`train_provider.dart:2495-2613`; keep `now` and anything else
  the save path reads).
- BEFORE the first `logExercise`: `before = _finishPrScan(keyedExlogRows(box))` in a try; a throw sets `before = null`.
- Collect `saved` = the `(logKey, exercise.name)` pairs of every `logExercise` that returned `success` with a logKey,
  in session order, first occurrence per key.
- AFTER `afterCompletion` (or after the failed-mark telemetry), immediately before the `state = state.copyWith(...)`
  assignment: `lines = finishPrLines(before: before, after: _finishPrScan(rows), saved: saved)` inside a try/catch;
  any throw (either scan, or `before == null`) gives `lines = []` and one `ErrorTelemetry.logEvent(
  'finish_pr_scan_failed')`. A throwing scan never stops completion, bookkeeping or the state assignment.
- Seam (R9 a): `@visibleForTesting static Map<String, PrFlag> Function(List<MapEntry<String, Map<String, dynamic>>>)
  debugFinishPrScan = prFlagDetailsOf;` on `ActiveWorkoutNotifier`; `_finishPrScan` calls it.
- `finishPrLines` is a new pure function (`lib/features/train/services/finish_pr_lines.dart`): for each saved pair
  `(k, name)`: `a = after[k]`; skip unless `a != null && a.beaten`; `b = before[k]`; P4: skip when `b != null &&
  b.isPr && b.value != null && a.value != null && a.value!.value <= b.value!.value` (the day's PR was already there
  before this session and this session did not raise it); else add `'$name: ${a.text} (was ${a.earlierBestText})'`.
- Stated: the saved row of a day includes a coach log and an earlier session of that day (same key), so the value is
  the day's best, which is the flag's rule. The old mirror case (earlier day 100 kg, a same-day 110 kg coach row,
  session 105) now reads `110 kg (was 100 kg)` (R9 b). The `Dip` average fallback (a multi-set row with no `sets[]`)
  has no value under the rule and is removed. Strings change to `formattedValue` (`110 kg (was 100 kg)`,
  `13 reps (was 12 reps)`). Every logging type now gets a line, not only weight and bodyweight reps.

**D. Tests (each mutated red).**
- Pure `PrFlag.earlierBest` / `beaten`: first-ever, beaten, tie (not a PR), an undated floor only (PR, not beaten),
  same-day pair, two names; the oracle test still green. Mutants: `beaten` = `isPr`; earlierBest taken from the
  undated floor; earlierBest the row's own day.
- Badge: repointed pure cases plus a non-weight case (reps) and a same-day pair counting once; `checkAll` with real
  Hive. Mutants: weight-only value; counting `isPr` instead of `beaten`.
- `finishPrLines`: beaten new row; not beaten; P4 (before flagged, same value: none; before flagged, raised: a line;
  before not flagged: a line; before missing key: a line); duplicate saved key once; order kept. Mutants: P4 dropped;
  `<=` to `<`; `before == null` treated as empty.
- Banner behavioural (real Hive, `completeWorkout`): the 110-after-100 line in the new text; a second same-day
  session at the same weight gives no line (P4 end to end); `debugFinishPrScan` throwing gives no banner,
  `isComplete == true`, the day completed and `finish_pr_scan_failed` recorded. Mutants: scan moved before the saves;
  the try removed.
- Records: tier `platform` (badge_service is under core/services); diagnose (new id, grep first); SoT
  `exercise_personal_records` reader rows; train CLAUDE.md row text (FINISH scan, badge); plan-review record; B-pass.
- **Out of scope:** b3-ii (above), 4e-ii, 4e-iii, 4f.

### 4e-i-b3-i v1.1 (after round 1: seats 17 and 18, no P0, 3 P1, 10 P2)
Amends v1; where they differ, v1.1 wins.

- **[17 P1-1 / 18 P1-1] The mirror case prints NO line.** Earlier day 100 kg, a same-day 110 kg coach row, session
  105 kg: the session merges into the coach row (one key), which was already the day's flagged PR at 110 before the
  session; the session did not raise it, so P4 skips. v1's "`110 kg (was 100 kg)`" was wrong. Tests: this case
  expects `[]` (mutant: P4 dropped prints `110 kg (was 100 kg)`); a 110 kg coach row then a 115 kg session expects
  `115 kg (was 100 kg)`.
- **[18 P1-2] Owner guard.** The after-scan runs after awaits. Immediately before it, `HiveUserSession.
  currentOwnerFullId != owner` (the owner captured at `train_provider.dart:2486`) gives `lines = []` with no scan and
  no telemetry. The before-scan runs synchronously before the first await, as the old scan did. Test: switch the
  owner before the after-scan, expect no lines; mutant: the guard removed.
- **[17 P2-1 / 18 P2-4] P4 by (name, day), not by saved key.** Twin same-day rows of one name (legacy keys, b2 G1)
  make the flag sit on whichever equal-value row is walked first, so a saved key alone is not the record. `PrFlag`
  (details run only) also carries `nameKey` (`exercisePrNameKey`) and `day` (`exercisePrDayOfRow`, null when
  undated). `finishPrLines` works per saved pair `(k, name)`: `dk = (after[k].nameKey, after[k].day)`; skip when
  `after[k]` is missing, has no `day`, or `dk` was already handled. `a` = the one row of `after` with `isPr` and that
  `(nameKey, day)` (at most one per name per day, the rule's (c)); skip unless `a != null && a.beaten`. `b` = the
  `isPr` row of `before` with the same `(nameKey, day)` (none when the day had no PR before). P4: skip when `b != null`
  and `b.value.unit == a.value.unit` and `a.value.value <= b.value.value`. Tests: twin rows (legacy L flagged before,
  the session's K equal and walked first: no line); the saved row losing the equal tie after the session (line
  printed from the flagged twin when it is beaten and raised).
- **[17 P2-2] `earlierBest` includes the undated floor.** "Was" is what the PR list showed before that day: the row
  with the larger value of (the best row of the strictly earlier resolved days, the largest undated row), the dated
  one on a tie. The walk tracks the key of each (the running dated best's key where `best.value > earlierBest`
  updates, `exercise_pr_flags.dart:202`; the undated floor's key where `undatedFloor` updates, `:184`) and records
  `earlierBests[best.key]` only when the `values` sink is present (`values?[e.key] = v` runs before the day check, so
  both keys have values). `beaten = isPr && earlierBest != null && value.value > earlierBest.value` (strict, so a
  dated row tying the undated floor is a PR and not beaten). `prFlagsOf` output unchanged (the oracle test).
  Stated: a first dated log above an undated row is now beaten (v1 said not).
- **[17 P2-5] Cardio unit flip.** P4 compares only when `before` and `after` values have the same `unit` (`ExercisePr
  RowValue.statedUnit`); otherwise the session counts as raising. Test: seconds-only history, a same-day 1800 s row,
  the session adds km.
- **[18 P2-1] Mixed types.** Values compare raw across types (the PR list does too). When `earlierBest`'s
  `statedUnit` differs from the value's, the line omits the "was" part: `Name: 120 reps`. Pure case added.
- **[17 P2-3] Banner vs receipt, one rule, two questions (ruling (c)).** Both read the same walk. The receipt (Hive,
  `fromExerciseLogs(prFlags:)`, `completion_sheet.dart:127-133`) lists rows that ARE a PR by the rule (`isPr`,
  first-ever logs included). The banner lists records THIS session RAISED (`beaten` plus P4), a subset of the
  receipt's rows. So a first-ever log or an unraised same-day PR appears on the receipt and not on the banner: stated,
  same rule, not a second rule (the plan's S1 already split `isPr` / `beaten`, lines 1895-1900). The
  `fromActiveWorkout` fallback (`workout_receipt_card.dart:282`, only when Hive lacks the logs) prints the banner
  lines; stated.
- **[18 P2-2] Badge: stated changes completed.** The day is the normalised `exercisePrDayOfRow`; a row whose date
  does not parse (`2026-3-5`) is now undated (raises the floor, never counted), where the old raw string compare
  counted it. Test with such a row.
- **[17 P2-4 / 18 P2-3] Cost.** `checkAll` stays synchronous (`badge_service_synchronous_invariant_test.dart`) and
  makes one rule walk (the old code walked the box with an O(n^2) loop per name; the walk is O(n log n) per name).
  Callers measured: `slim_achievements_card.dart:27`, `badges_grid.dart:30`, `home_provider.dart:934`,
  `nutrition_provider.dart:1092`, `coach_meal_log.dart:58`, `workout_completion_bookkeeping.dart:293`. Completion now
  makes three walks (before, after, `checkAll`). The build measures the walk on a generated 3,000-row box (about two
  years of daily logs of four lifts) with a `Stopwatch` in a test and records the number in the diagnose doc; above
  16 ms per walk the banner scans move to `prFlagsOfYielding`-style yielding (an async details variant) before review.
- **[18 P2-5] Tests.** The seam throws on call 1 (before) and, separately, on call 2 (after); both give no banner,
  `isComplete`, the day completed and one `finish_pr_scan_failed`. `tearDown` restores `debugFinishPrScan =
  prFlagDetailsOf`. Mutants added: owner guard removed; `saved` taking a failed `logExercise`; `before == null` treated
  as "nothing before" end to end; the day normalisation (unparsable date) in the badge.
- **P3.** The past-day session is unreachable (`resolveSessionDate`, `train_provider.dart:580-587`, returns today
  unless the scheduled date is today); not tested. The line's name is the saved pair's `exercise.name`, trimmed
  (pinned: `Push Up ` prints `Push Up: ...`). Tie across days takes the first day's row and type. The coach's
  `total_prs` counts `isPr` rows (`ai_snapshot_builder.dart:1774`), the badge `beaten`: same split as receipt/banner,
  stated. Whole-project analyze for the unused locals the deletion leaves.
- **Tier (18 P3).** Platform because A edits `exercise_pr_flags.dart` (`blast_radius.yaml:564`, above the feature
  glob); `badge_service.dart` is account (`lib/core/services/**`). B-pass required.
- **Records (18 P3).** SoT concept `exlog_rows_read_path` (`sot_registry.yaml` ~22380-22414: the FINISH reader row,
  `countBeatenPrs`, `checkAll`) plus every other `badge_service.dart` range (~2278, 2682, 5309, 6256, 7004),
  recomputed from anchors after the edit; `docs/naming_conventions.md` ~693, ~709 (`countBeatenPrs` signature);
  `lib/core/services/CLAUDE.md:44`; `lib/features/train/CLAUDE.md:66` (badge and FINISH sentences only).
  Old banner test group `exlog_type_filter_reader_drift_behavioral_test.dart:244-360` repointed case by case (the
  `Dip` average case removed, stated); badge pure group `:104-190` mints unique keys.
- **b3-ii keeps the R7/R11 list verbatim:** `edit_log_pr_rescan_test`, `workout_write_to_read_contract_test:141-209`,
  `exercise_personal_records_writer_to_reader_test` (all cites), `hive_field_name_exlog_writer_to_reader_test:57`,
  `restore_round_trip_field_coverage_test:85`, `check_hive_map_field_drift.dart:66-67`, the docs list; plus
  `disable_device_pr_rule` and `disable_exlog_canonical_name` added to b1 round 3 Q5's switch.

### 4e-i-b3-i v1.2 (after round 2: seats 19 and 20, no P0, 1 P1 found by both, 9 P2)
Amends v1 and v1.1; where they differ, v1.2 wins, then v1.1. The older S8 / S9 bullets (around 1974-1990) are
superseded for b3-i by v1, v1.1 and v1.2.

- **[19 F2 / 20 P1-1] One unit field: the effective `unit`.** `ExercisePrRowValue.statedUnit` is null for every
  weight, bodyweight-reps and timed row (`exercise_pr_series.dart:44-49, 100`), so v1.1's "statedUnit differs" never
  fired for kg vs reps. Both the P4 guard and the "was" omission compare `value.unit` (always set: the stated unit,
  else `ExercisePR.defaultUnitFor(loggingType)`). Pure case: day 1 `weight_reps` 80 kg, day 2 `bodyweight_reps` 120
  reps prints `Name: 120 reps` (mutant: `statedUnit` as the comparator prints `(was 80 kg)`). `beaten` still compares
  raw across types, as the PR list does.
- **[19 F1 / 20 P2-1] The cardio flip prints nothing.** The session's first km makes `cardioHasKm` true for the whole
  name (`exercise_pr_flags.dart:156-165`), so every km-less cardio row of that name has no value
  (`exercise_pr_series.dart:84-97`): `earlierBest` is null, the row is a PR and not beaten, `[]`. The test expects
  `[]` and says why. The same flip can drop the badge count (old seconds PRs lose their flags); unlocks are one-way,
  so nothing is taken back: stated. P4's unit check is mutated with the kg-vs-reps fixture, not a cardio one.
- **[19 F3 / 20 P2-4] The walk's additions, exactly.** All are sinks filled only when the run has `values != null`
  (the push's `prFlagsOf` / `prFlagsOfYielding` allocate nothing new and their output is unchanged, pinned by the
  existing oracle test):
  - `nameKeyOf[e.key]` and `dayOf[e.key]` for every valued row (the group key; the resolved day or null);
  - in the group walk: `floorKey` (the key of the row that last raised `undatedFloor`, `:184`, strictly greater; null
    while there is none) and `datedBestKey` (set where `best.value > earlierBest` updates, `:202`, strictly greater,
    so the first day wins a tie);
  - at flag time (`:199-200`), before `datedBestKey` moves: `earlierKeyOf[best.key]` = the dated key when its value
    is >= the floor's (the dated row wins a tie), else the floor key; null when both are null.
  - `PrFlag` gets nullable `nameKey`, `day`, `earlierBest` with null defaults; `PrFlag.none` stays `const` and
    nameless or valueless rows stay `PrFlag.none`; `prFlagDetailsOf` builds `earlierBest` from `values[earlierKeyOf
    [k]]`. `finishPrLines` treats a null `nameKey` or `day` as "skip".
  - Mutants: the floor key taken when the dated value ties it; `earlierKey` read after `datedBestKey` moves (the
    row's own day); `>=` for the dated key.
- **[19 F4] v1 section D, overridden.** The undated cases are two: a floor at or above the day's best gives a PR and
  not beaten (or no PR); a dated row above the floor gives `beaten` with "was" the floor's value. v1's mutant
  "earlierBest taken from the undated floor" is withdrawn. Every `finishPrLines` case is stated by (nameKey, day):
  "nothing flagged that day before: a line"; "two saved pairs of one (name, day): one line".
- **[20 P2-2] Cost, decided now.** The badge walk is no slower than today's O(n^2) loop; it needs no fallback. The
  build records, in the diagnose doc, the measured time of `keyedExlogRows(box).toList()` plus `prFlagDetailsOf` on a
  generated 3,000-row box whose rows carry `sets[]` (four lifts, two years). CI pins only a loose ceiling (under 250
  ms for that box) to catch an order-of-magnitude regression, never a 16 ms bound. If the recorded time is over 16 ms
  on this VPS, the banner's before-snapshot stays synchronous (`.toList()`) and the walks move to a yielding details
  variant (one walk body, as `prFlagsOfYielding`) before review; under it, no variant is added.
- **[20 P2-3] The before-scan input.** `final beforeRows = WorkoutReadService.keyedExlogRows(hive.workoutBox).
  toList();` runs synchronously after the owner capture and before the first `await`; `before` is computed from that
  list (no lazy iterator held). The seam's parameter type is `List<MapEntry<String, Map<String, dynamic>>>`.
- **[20 P2-6] Old banner tests, case by case** (`exlog_type_filter_reader_drift_behavioral_test.dart`):
  `:267-271` 110 after 100 prints `Bench Press: 110 kg (was 100 kg)`; `:273-277` (same-day coach 100 kg, no history,
  session 105) stays `[]` (both rows are first-ever days: PR, not beaten); `:279-285` (earlier 100, same-day coach
  100, session 105) prints `Bench Press: 105 kg (was 100 kg)` (the coach row was not a PR before); `:287-293`
  (mirror) becomes `[]`; `:295-298` (100 after 100) stays `[]`; `:301-305` trailing space prints
  `Bench Press: 110 kg (was 100 kg)` (trimmed name); `:308-322` (per-set weight) stays `[]` (the rule values a weight
  row by best per-set weight, `exercise_pr_series.dart:66`); `:325-335` (12 reps) stays `[]`; `:337-347` prints
  `Push Up: 13 reps (was 12 reps)`; `:349-361` (`Dip` average fallback) is removed.
  The file header `:10-11` is rewritten. The owner-switch test uses the existing `debugBeforeMarkGate`
  (`train_provider.dart:1670`, awaited at `:2702`) to switch the owner between the saves and the after-scan.
- **[20 ruling (c)] Counts mean `isPr`.** Every count of PRs in the app means `isPr`: the coach's `total_prs`
  (`ai_snapshot_builder.dart:1774`), the server's `getProgressSummary.pr_count` and `getExerciseHistory.pr_count`, the
  push's `is_pr`, the receipt, the Train rows, the PR list. Only two things use `beaten`: the badge unlock count and
  the FINISH banner (a record raised over an earlier one). Stated in the diagnose doc and the train CLAUDE.md row.
- **[19 F8, P3] Midnight.** A session that crosses midnight IST saves to the session date (`resolveSessionDate`), and
  the (name, day) lookup uses the saved row's day, so nothing changes.
- **[20 P3] Records added.** Comments that describe the old scan go (`train_provider.dart:2492-2496`, the
  `prDescriptions` note at `:2634-2643`; the "chronological is_pr rescan" mention stays for b3-ii);
  `badge_service.dart:93-95` doc rewritten; `docs/naming_conventions.md`: the new file and symbols (`finish_pr_lines.
  dart`, `finishPrLines`, `PrFlag.earlierBest` / `beaten` / `nameKey` / `day`, `debugFinishPrScan`); the 4e2a1d
  diagnose's "Until b3" line (`docs/diagnoses/2026-12-03-device-pr-readers-one-rule-4e2a1d.md:125`) gets a pointer to
  this landing's diagnose (a dated note, not a rewrite).

### 4e-i-b3-i v1.3 (after round 3: seat 21, no P0, no P1, 3 P2; converged) and the build's measurement
Amends v1 to v1.2; where they differ, v1.3 wins.

- **[21 P2-1] The twin cases, reachable ones only.** A session changes one row per (name, day), its saved key K; a
  legacy twin L is untouched. K can lose the tie only when L >= K, and then the day's best did not rise, so P4 skips.
  Whenever the day's best rises, K is the unique maximum and the flagged row. So "a line printed from the flagged
  twin" never occurs end to end and is not tested. Tests: L flagged before and K equal, walked first (no line; kills
  "P4 by saved key"); L larger, K lower (no line). Both are pure `finishPrLines` cases on hand-built maps.
- **[21 P2-2] A non-finite value prints no line.** `PrFlag.text` is `''` for a value the PR list cannot print (a
  coach `1e999`); the line is skipped. A "was" whose text is `''` is omitted.
- **[21 P2-3] Three exact points.** (a) The after-snapshot is `WorkoutReadService.keyedExlogRows(hive.workoutBox).
  toList()`, read right after the owner check, with no await between them. (b) When the before-scan failed
  (`before == null`) the after-scan is SKIPPED: no lines, one `finish_pr_scan_failed`. (c) Test paths:
  `test/train/exercise_pr_flags_earlier_best_test.dart` (the walk), `test/train/finish_pr_lines_test.dart` (pure
  lines), `test/contracts/finish_pr_banner_one_rule_behavioral_test.dart` (end to end: P4 across sessions, a scan
  throwing on call 1 and on call 2, the owner switch through `debugBeforeMarkGate`, the cost ceiling), and the
  repointed `test/contracts/exlog_type_filter_reader_drift_behavioral_test.dart`.
- **[21 P3] Wording.** P4's unit check has no end-to-end fixture (a cardio flip leaves no earlier valued row; a same-
  day type change needs a custom exercise whose type the library cannot fix); it is pinned by the pure kg-vs-reps
  cases. v1 B's mutant "every row counts" is "a same-day pair counted twice". The badge case "a row without a date"
  (undated 200, dated 110) now gives 0 because of the floor, not because the row is skipped; a new case (undated 100,
  dated 110) gives 1 and pins that the undated row is read. The `detectedPRs` read is `completion_sheet.dart:12`
  (`:76` renders it).
- **The build's measurement (v1.2 cost rule applied).** On this VPS, in the test VM, warmed: the new badge walk
  takes 22-30 ms on a 3,000-row box (four lifts, 750 days, three sets a row) against 49-152 ms for the old
  `countBeatenPrs` on the same rows (both count 156), so the badge needs no fallback. The banner walk is over 16 ms,
  so per v1.2 its two scans use a new `prFlagDetailsOfYielding` (the same run and the same `_detailsOf` build as
  `prFlagDetailsOf`, pausing like `prFlagsOfYielding`) over row snapshots taken synchronously (`.toList()`): the
  before-snapshot before the first await, the after-snapshot right after the owner check. The seam
  `debugFinishPrScan` is that async walk. CI pins a 2,000 ms ceiling for two synchronous and two yielding walks of
  that box (the B-pass fold below raised it from 500 ms, which flaked under load; measured 107-125 ms alone).

### 4e-i-b3-i B-pass fold (PR 414, three seats, 16 findings; review `docs/reviews/l4e1b3-badge-banner-bpass.md`)
- **[A1, P1] The snapshot read stays outside any try.** v1.2 put the before-snapshot read inside the banner's catch, so
  an unreadable box no longer failed the completion before any write (`log_exercise_flip_behavioral_test.dart`
  "completeWorkout throws (no Hive)" went red). The read is synchronous at FINISH start, outside any try.
- **[A2] Both walks run after the saves.** The before-walk awaited before the save loop, which reads the live session
  "before any await" (a cancel during it saved nothing and still marked the day). The snapshot holds copies, so
  walking it after the saves gives the same answer; nothing awaits before the loop.
- **[A4] The owner is checked again after both walks** (they yield); a switch at any point gives no lines.
- **[A3] Stated:** a same-day write between the snapshot and the save is the session's in the banner (the old scan's
  window); test F3 pins the synchronous read.
- **[B1-B4] Tests** for the survivors: a middle day below the running best, one name flagged on two days, a microtask
  write not in the before-snapshot, the yield cadence. **[C1-C6]** records and pre-existing cites.

### 4e-i-b3-ii split and 4e-i-b3-ii-a normative spec, v1 (board row l4-2)
b3-ii as written (delete the rescans and every Hive `is_pr` write, three switches, the last fallback readers, the read
ban, the R7/R11 writer pins) touches the writer, the push loop, the restore writer, four readers, three switches and
about 25 test files. Split before round 1 (CLAUDE.md 4.12.1), readers first, so the writers stop only once nothing
reads what they write:
- **b3-ii-a (this spec): no reader reads the stored flag.** Every fallback reader moves to the rule; the two switches
  whose OFF path is a stored-flag read (`disable_device_pr_rule`, `disable_exlog_push_pr_rule`) go with their OFF
  paths; the read ban lands (the writers still write; nothing reads).
- **b3-ii-b (next): the stored flag dies.** `_rescanPrFor` / `_rescanAllPrsFor` and every Hive `is_pr` write
  (logExercise :311, the edit/delete rescans :1529 / :1648 / :1586, the restore writer `sync_workout.dart:1208`), the
  third switch `disable_exlog_canonical_name` with its OFF path (`workout_write_service.dart:374`), the R7/R11 writer
  pins (kept verbatim at "b3-i v1.1": `edit_log_pr_rescan_test`, `workout_write_to_read_contract_test:141-209`,
  `exercise_personal_records_writer_to_reader_test`, `hive_field_name_exlog_writer_to_reader_test:57`,
  `restore_round_trip_field_coverage_test:85`, `check_hive_map_field_drift.dart:66-67`), and the ban's write half.

**Measured (2026-12-03, tree = PR 414 head `5112a5839`; every cite re-read).** Stored-flag readers in `lib/` (grep
`is_pr` minus comments): `device_pr_flags_provider.dart:73` (`isPrOf` fallback), `workout_receipt_card.dart:446`
(+ the `rule == null` branch :496-500 and the null-flag branch :502-507), `ai_snapshot_builder.dart:1315`
(`isPr ?? log['is_pr']`), `:1913` (`_getPRTimelineSummary`, reached OFF and as the throw fallback at :1756-1765),
`sync_workout.dart:674` (OFF push). Switch sites: `SyncFlags.exlogPushPrRuleEnabled` (`sync_flags.dart:393`; read at
`sync_workout.dart:572`, `:1153`, `:3161`), `SyncFlags.devicePrRuleEnabled` (`:411`; read at
`device_pr_flags_provider.dart:86`, `ai_snapshot_builder.dart:496`, `:1729`). `WorkoutRepository.getExercisePRHistory`
(`workout_repository.dart:1092`) has one lib caller, the OFF arm at `ai_snapshot_builder.dart:498`. Kept reads of a
CLOUD row's `is_pr` (not a device row): the restore writer `:1208` (b3-ii-b removes it) and the restore fingerprint
`:1334` (`isPr: logMap['is_pr']`, the cloud's own flag, so a restored row's fingerprint equals the cloud row; stays).

**A. The device provider.** `DevicePrFlagsNotifier.build` loses the switch line (:86); everything else stays (anon,
the wipe flag and a throw give `DevicePrFlags.unavailable`). `DevicePrFlags.isPrOf(key, row)` = `ruleFlagOf(key,
row)?.isPr ?? false`: no stored read. `ruleFlagOf` is unchanged (a key the build did not see, or a row stamped at or
after `builtAtMs`, gives null). Consequence, stated: such a row reads "not a PR" until the provider rebuilds (it
watches `allExercisePRsProvider`; the build verifies every exlog writer that a UI shows invalidates it: Train FINISH,
the edit sheet, the coach `invalidateWorkoutSurfaces`, delete, the restore's tick); `unavailable` shows no PR
anywhere, where it showed the stored flag. Header comment rewritten (no "stored flag", no switch).

**B. The receipt.** `fromExerciseLogs(prFlags:)` keeps its nullable parameter (three callers); null or
`!ruleOn` = no PR lines. Deleted: `final isPr = log['is_pr'] ...` (:446), the `rule == null` branch, the
`ruleFlag == null` stored-line arm, `_storedPrLine` when it has no other caller. A row's line comes only from
`ruleFlag.isPr` (one line per name key, the rule's `text`, as today ON).

**C. The coach snapshot.** `snapshotPrFlagsOf({required build})` (no `enabled`): a throw gives `unavailable`.
`snapshotLoggedExercise(..., bool? isPr)`: `is_pr` is written only when `isPr != null` (no stored fallback); the
caller passes `prFlags.byKey[key]?.isPr ?? false` when `prFlags.ruleOn`, else null (the key is then absent: an
unreadable rule never claims "no PR"). `_prTimelineSummary`: `!ruleOn` or a throw of `_rulePrTimelineSummary` gives
NO summary: the builder omits `pr_timeline_summary`, `recent_pr_exercise` and `recent_pr_weight` (the server merges a
day's pushes key by key, so an absent key keeps the last good one; an empty summary would overwrite it). Deleted:
`_getPRTimelineSummary`. `enrichContextForQuery` always calls `_ruleExerciseHistory`; `getExercisePRHistory` is
deleted with its OFF arm (its tests repointed or removed, stated per test). The build checks every server reader of
`today_workout.exercises[].is_pr` and of an absent `pr_timeline_summary` (morning-alert `recentPrLine` already
refuses a missing `recent_prs`).

**D. The push and the restore tracker.** `exlogPushPrRuleEnabled` deleted. `_syncExerciseLogs`: the tracker is
always `tracker ?? ExlogPushState.tracker`; the `snapshot == null` arms (`workoutBox.keys`, the live `workoutBox.get`
read, `log['is_pr'] ?? false`) are deleted: a pass either skips for a live restore or walks its snapshot; `isPr:
flags[key]!`. The restore row loop always enters the tracker (:1153). `_maybeFireExlogFollowUp` loses its switch
line (:3161). No other change to the loop (yields, owner checks, contest-by-attempt stay byte for byte).

**E. The switches.** `SyncFlags.exlogPushPrRuleEnabled` and `devicePrRuleEnabled` deleted with their doc comments; a
stored `disable_exlog_push_pr_rule` / `disable_device_pr_rule` value is ignored (nothing reads it; no cleanup write).
Docs: `lib/core/services/CLAUDE.md` (`exlog_push_pr_flag` row), `lib/features/train/CLAUDE.md`
(`device_pr_rule_readers` row), `lib/features/ai_coach/CLAUDE.md` (the snapshot PR sentence), `docs/sot_registry.yaml`
entries citing either switch or a deleted symbol, `docs/naming_conventions.md` rows, `docs/ship_dark_pending_review.yaml`
if either is listed.

**F. The read ban (S3).** New `test/contracts/exlog_is_pr_read_ban_test.dart`: in `lib/**/*.dart`, comments
stripped, every occurrence of the string literal `is_pr` (either quote) is a finding unless its whole line is on an
allowlist of exact trimmed lines, each with its file: the push payload key (`'is_pr': isPr,` in `sync_workout.dart`),
the restore fingerprint (`isPr: logMap['is_pr']);`), and the writes b3-ii-b removes (`entry['is_pr'] =
_rescanPrFor(...`, `{...entry.value, 'is_pr': isPr}`, `'is_pr': map['is_pr'] ?? false,`), the last three marked
"b3-ii-b deletes". A `const` holding the literal is caught by the same scan. Negative control: the test's matcher run
on fixture lines (`log['is_pr']`, `m["is_pr"]`, `const k = 'is_pr';`, an allowlisted line moved to another file).

**G. Tests.** Behavioral, new or extended: a box where the stored flag DISAGREES with the rule both ways (stored
`true` on a tie day, stored `false` on a beaten day) gives the rule's answer at every reader: `isPrOf`, the receipt
lines, the snapshot's `today_workout` `is_pr` and `pr_timeline_summary`, the push payload (with no switch state to
set). `unavailable` gives no receipt line, no `is_pr` key, no summary keys. Every test that sets either deleted switch
is repointed or its OFF case deleted, listed in the diagnose doc file by file. Mutants: restore the stored fallback in
each of A, B, C and D (four), drop the `isPr != null` guard, emit an empty summary instead of omitting it, the ban's
allowlist matched by substring instead of whole line.

**Tier and pipeline.** `sync_workout.dart` / `sync_flags.dart` platform (`blast_radius.yaml`), the rest feature or
account. Two plan rounds, the 4.12.8 loop, CI via `land_pr --ci-only`, B-pass, merge. No migration, no deploy, no
kill switch (removing two). Diagnose: new id, `recurrence:` of `4e2a1d` / `4e1b1a` (the stored flag's readers).

### 4e-i-b3-ii-a v1.1 (after round 1: seats 22 and 23, 2 P0, 4 P1, P2s; SUPERSEDES v1 where it differs)
Round 1 found no flaw in the design (the reader list is complete, both seats verified it by `git grep`); every P0/P1
was a missing site or test in the plan's lists. Folded:

- **D, every dead null-aware site (22-F1, P1).** With the switch gone `t` is non-null (`ExlogPushState.tracker` is a
  non-null static) and so is the snapshot on the walking path. The build rewrites, so `flutter analyze --no-fatal-infos`
  on the WHOLE project stays at 0 warnings (counted with `^ *(warning|error) [-•]`): `_syncExerciseLogs` `ruleOn`
  local gone; `final t = tracker ?? ExlogPushState.tracker;` (non-null); `passId` an `int`; `t?.` / `t != null` /
  `passId!` at :575, :576, :598, :634, :640, :653, :738, :750, :752 made plain; the `snapshot` computed only on the
  walking path and declared non-null there (the skip-for-restore path returns through the same `finally` without a
  walk); `snapshot != null` tests at :586, :625, :629, :674 gone. The restore loop: `final exlogT =
  ExlogPushState.tracker;`, `exlogRestoreId` an `int`, the `exlogT != null` / `?.` / `!` sites at :1152-1157 and :1364
  made plain. `_maybeFireExlogFollowUp` loses the switch line and its doc's "or the kill switch". The call prefix
  `final bundle = _buildExlogPushBundle(userId, key, log` is kept verbatim (`sync_natural_key_guard_test.dart:78`
  anchors on it). Loop behaviour (yields, owner checks, contest by attempt, restoreSeq stop) byte for byte otherwise.
- **F, the ban, exact (22-F2, 23-F3, P1).** Pattern `['"]is_pr['"]` (the closing quote required: `is_pro` exists at
  `subscription_service.dart:1085`, `play_billing_service.dart:299`). Comments stripped as
  `exlog_type_field_read_ban_test.dart` does (copied, not re-invented; a `//` inside a string literal is not a comment:
  the copied stripper's rule is stated in the test header). Allowlist keyed by (file, exact trimmed line):
  permanent `sync_workout.dart` `'is_pr': isPr,` (push payload), `sync_workout.dart` `isPr: logMap['is_pr']);` (cloud
  fingerprint), `ai_snapshot_builder.dart` `'is_pr': hit.flag.isPr,` (`exercise_history` output key, a rule value),
  `ai_snapshot_builder.dart` `'is_pr': ?isPr,` (the new `snapshotLoggedExercise` output key, C); marked "b3-ii-b
  deletes": `workout_write_service.dart` `entry['is_pr'] = _rescanPrFor(box, storedName, dateStr, maxWeight);`,
  `workout_write_service.dart` `final mut = <String, dynamic>{...entry.value, 'is_pr': isPr};`, `sync_workout.dart`
  `'is_pr': map['is_pr'] ?? false,`. Negative control on fixture lines: `log['is_pr']`, `m["is_pr"]`,
  `const k = 'is_pr';`, an allowlisted line placed in another file; and `'is_pro'` must NOT match.
- **G, every test that changes, by name (22-F3, 23-F1, 23-F2, P0/P1).** Repointed or deleted, each recorded in the
  diagnose doc:
  `test/contracts/snapshot_contract_consolidated_test.dart:321-329` (kept as is: C emits the two keys with a
  collection-if, so `'recent_pr_exercise': _topLevelRecentPrField` stays a substring; the test gains no change, the
  build confirms it green);
  `test/contracts/snapshot_cardio_fields_test.dart:46,52-66` (exact-map assertions with a stored `'is_pr': false`
  seed: the calls pass `isPr: false`, the expected maps unchanged; one added case: no `isPr` gives no `is_pr` key);
  `test/contracts/device_pr_rule_caller_wiring_test.dart:78-88` (the receipt's one `['is_pr']` read becomes 0: the
  count expectation goes to 0 for every file, the ban test then owns the rule);
  `test/contracts/device_pr_rule_coach_readers_behavioral_test.dart` (`_ruleOff` and its OFF cases :89, :159-162,
  :236-252 deleted; `snapshotPrFlagsOf(enabled:)` cases :167-180 become "a throw gives unavailable"; :186-194 inverts
  to "no isPr gives no key"; the `getExercisePRHistory` parity case :507-525 deleted with the method);
  `test/ai_coach/closeout_snapshot_keys_test.dart:46` (the "rule OFF" total_prs case becomes "rule unavailable gives
  no summary keys");
  `test/contracts/device_pr_rule_readers_behavioral_test.dart:107-111` and
  `device_pr_rule_widget_readers_behavioral_test.dart:82-84` (OFF cases deleted; the stored-fallback cases invert to
  "a row the build did not see reads not a PR, and reads the rule after the PR list is invalidated");
  `test/sync/exlog_push_pr_flag_behavioral_test.dart:575,648` (OFF cases deleted; no tracker hook is removed, so its
  other cases stand).
  `test/ai_coach/pr_snapshot_uses_pr_set_reps_test.dart` (see the helper below).
- **C, how keys are omitted (22-F6, 23-F1, 23-F4).** `_prTimelineSummary` returns `Map<String, dynamic>?` (null when
  `!ruleOn` or the rule summary throws); the three keys are emitted with `if (prSummary != null) '<key>': ...` (the
  `'k':` spelling the contract gate `check_snapshot_contract.dart:72` and the consolidated test read stays intact);
  `_topLevelRecentPrField` keeps its non-null parameter (promotion inside the collection-if). The build verifies
  `trimSnapshotToBudget` / `capKeptSessionExercises` read nothing of a summary that is absent. `is_pr` in a logged row:
  `'is_pr': ?isPr,`. What the omission does on the server, stated from the code: `_shared/snapshot_merge.ts:23-28` is
  a shallow spread, so the three TOP-LEVEL keys keep the day's last good value (built by the same rule; a PR row
  deleted after that push shows until the next good build); `today_workout` / `yesterday_workout` are replaced whole,
  so their rows simply lack `is_pr` (not carried over); with `DISABLE_SNAPSHOT_MERGE_SAFE_UPSERT` the keys are
  dropped. Server readers refuse an absent key (morning-alert `recentPrLine`), and no prompt names these keys; the
  chat path sends the JSON as is, where an empty summary or `false` would be a false "no PR".
- **A, the freshness gaps, stated (22-F5).** Every UI writer invalidates `allExercisePRsProvider` (seat 22 listed
  them with lines: FINISH, the edit sheet, the coach log / move / chat draft, planned expansion, rollover, swap,
  graduation; a restore through `restoreCompletedTickProvider`). Two windows read "not a PR" where the stored flag
  showed before: (1) a FAILED restore that wrote rows (no heal, no tick): the PR list on the same screen is stale in
  the same way, so the flag now agrees with the PR list shown, which is the one-rule requirement; accepted, stated;
  (2) the edit sheet's multi-row loop before its single invalidation: nothing reads in between. `deleteLog` has no
  lib caller (the v1 "delete" entry is dropped); `simulation_service.dart:522` and the uncalled
  `WorkoutRepository.logExercise` / `editLog` do not invalidate (dev only, unchanged). New behavioral test: a row
  written after the build reads not a PR, then the rule's answer after `invalidate(allExercisePRsProvider)`.
- **E, docs (22-F4, 23-F6).** Added: `docs/architecture/sync.md:432`, `docs/snapshot_contract.yaml:628-633` (the
  "Off: the old stored-is_pr walk" text and the `recent_pr_*` notes), `docs/architecture/train-detail.md:12`
  (`getExercisePRHistory`), `docs/sot_registry.yaml` 5687, 5751-5766, 19909, the `fields_read: is_pr` of readers that
  stop reading it (:2461, :2471, :2501, :5607), the receipt comment at `workout_receipt_card.dart:340` and the
  provider header. Every structured `line_range:` / `line:` cite of every diffed file is re-mapped through the
  `git diff -U0` hunks by the session's shifter (any extension), then re-checked by hand inside hunks.
- **Dead helpers (22-F7, 23-F7).** `AiCoachRepository.prSetRepsForExlog` loses its only lib caller with
  `_getPRTimelineSummary`: deleted with `test/ai_coach/pr_snapshot_uses_pr_set_reps_test.dart` (it pins only that
  helper; the rule path's reps come from `exercisePrRepsAtValue`, pinned by `device_pr_rule_coach_readers`).
  `getExercisePRHistory` never read `is_pr`: it is deleted because its only caller (the OFF arm) goes, not as a
  reader move.
- **Mutants (G), as v1** plus: the null-aware sites restored with a nullable `t` (analyze must flag it, not a test).

### 4e-i-b3-ii-a v1.2 (after round 2: seats 24 and 25; amends v1 and v1.1)
Round 2 confirmed the design (null-aware sites complete, collection-if compiles and keeps the contract substrings,
null-aware elements on SDK ^3.11.1, server readers refuse absent keys, FINISH ordering sound). One behavioural miss
(24-F2) and list misses. Folded:

- **D, the skip-for-restore path keeps its commit (24-F2, P1).** No early return. The walk stays inside
  `if (!skipForRestore) { ... }` and `liveExlogKeys` / `await exlogIndex.commit(liveKeys: ...)` run after it exactly
  as today (the commit prunes the fingerprints of rows no longer live, on both paths). The snapshot is a non-null
  local (`var snapshot = <String, Map<String, dynamic>>{};`, assigned on the walking path; `flags` likewise); the owner
  check after the rule becomes `if (!skipForRestore && ownerChangedSince(userId)) return;` (today the
  `snapshot != null &&` term makes the skip path pass it, same answer); `loopDone` stays false on the skip path, so the
  `finally` still calls `t.recontest(forcePush)`. `keys = snapshot.keys.toList()`; the `key is! String` test and the
  `workoutBox.keys` arm go (24-F3). New behavioural case: a push that meets a live restore still prunes a deleted row's
  fingerprint (the commit ran), and hands its forced keys back.
- **Unused code after deletion (24-F1, P0).** The build deletes every import, private helper and field left unused:
  at least `sync_flags.dart` in `ai_snapshot_builder.dart:29` and `device_pr_flags_provider.dart:21`,
  `ai_coach_repository.dart` in `ai_snapshot_builder.dart:45` (its one code use was `prSetRepsForExlog`), and any
  `unused_element` after `_getPRTimelineSummary`, `_storedPrLine`, `getExercisePRHistory`. The whole-project analyze
  count (0 warnings) is the check.
- **The test list is a floor, decided by running (25-F1..F6, 24-F4).** Two rounds each found more test sites; the
  build therefore runs EVERY test file under `test/` that names a changed or deleted symbol or key (grep:
  `snapshotPrFlagsOf|snapshotLoggedExercise|_storedPrLine|isPrOf|ruleFlagOf|DevicePrFlags|disable_device_pr_rule|`
  `disable_exlog_push_pr_rule|getExercisePRHistory|prSetRepsForExlog|prTimelineSummaryForTest|fromExerciseLogs|`
  `_syncExerciseLogs|ExlogPushState|is_pr`), plus the CI full suite before review dispatch (4.12.8). Known sites,
  each recorded in the diagnose doc as repointed / inverted / deleted / audited-unchanged:
  `device_pr_rule_readers_behavioral_test.dart` :107-111 (OFF), :244-247 (unseen key: now false), :249-254
  (unavailable: now false), :300-303 (unseen: false), the receipt group :306-345 (null / unavailable: `[]`; the rule
  case kept); `device_pr_rule_widget_readers_behavioral_test.dart` (the whole `for (off in [false, true])` loop, the
  `ruleOff` parameter and the `_seed` flag write go; ON assertions kept; a disagreeing stored flag both ways added);
  `closeout_snapshot_keys_test.dart:46` (as v1.1; the file's other cases stay); 
  `today_workout_reads_logged_contract_test.dart:130-163` (reason "from the rule"; one stored value seeded against
  the rule); `snapshot_cardio_fields_test.dart:150-160` (renamed: no stored-flag meaning; passes `isPr: true`);
  `exlog_push_pr_flag_behavioral_test.dart` test 12 (:575-596, wholly OFF) deleted and the `'kill switch'` iteration
  of 12b/12c (:640-668) removed, the `'simulation pause'` case kept; audited-unchanged: `receipt_after_write_service`,
  `exlog_aggregate_read_behavioral`, `snapshot_keys`, `last_performance_per_set_contract`, `server_pr_value_parity`,
  `device_pr_rule_freshness_writers_behavioral`, `exlog_restore_fingerprint_l1a3`, `sync_skip_index_incremental_flush`,
  `exlog_restore_u2`; `ai_snapshot_builder_only_test.dart:134` confirmed green (its boxes are open, so the summary is
  built).
- **Unavailable shows no PR line, stated (25-F8).** `unavailable` (no session, a wipe running, a build that threw) is
  transient; the receipt, the day sheet and the completion sheet then show no PR line where the stored flag showed
  one. Accepted: an unreadable rule claims nothing, the coach half's rule. Home watches and refreshes; the two sheets
  read at the tap. A case per caller: `unavailable` gives `prs == []`.
- **FINISH order pinned (25-F9).** New case at the completion-sheet level: provider built before FINISH, FINISH
  writes a row, the tap's read gives the rule's line for it.
- **Comments citing deleted symbols (25-F7).** `supabase/functions/streak-guardian/index.ts:425` and
  `test/contracts/streak_guardian_eligibility_test.dart:20` repointed to `_prTimelineSummary` (comment only; the EF is
  not redeployed for a comment: stated); `docs/naming_conventions.md` rows for `prTimelineSummaryForTest`,
  `snapshotPrFlagsOf` and the deleted helpers.
- **Mutants (25 list), added to v1's:** `ruleFlagOf` / `isPrOf` falling back to a stored true on an unseen key; the
  receipt line added without `prNameKeys.add`; a stored `disable_device_pr_rule: true` still read (test: stored value
  present, rule flags still built); `snapshotPrFlagsOf` returning `ruleOn: true` with empty flags on a throw; the
  ban's comment stripping removed; the skip-for-restore path returning before the commit (24-F2's test).

### 4e-i-b3-ii-a v1.3 (after round 3: seat 26, no P0, no P1, 2 P2/P3; CONVERGED)
Round 3 verified the mechanism: the skip-for-restore path and the walking path of `_syncExerciseLogs`, and the restore
row loop, are identical to today's ON path under v1.2; the coach snapshot reads `byKey` directly (no freshness
window); no reader is worse than today's ON path beyond the stated cases. Folded:
- **The restore fingerprint reads the CLOUD row (26-F1, P2, taken in b3-ii-a).** `sync_workout.dart:1334`
  `isPr: logMap['is_pr']` reads the HIVE row being restored; it equals the cloud's flag only because `:1208` copies
  `map['is_pr'] ?? false` into it. b3-ii-b deletes `:1208`, which would make every restored row's fingerprint hash
  `null` and push once after every restore. Now: `isPr: map['is_pr'] ?? false);` (`map` = the cloud row, in scope;
  byte-identical result today). The ban's permanent allowlist line is that text. Test: a restored row records the same
  fingerprint as the push of the same content with the cloud's flag (a stored-flag-free row included, ready for
  b3-ii-b); mutant: the read back on `logMap`, with `:1208`'s field removed in the fixture, reddens it.
- **`ExlogKeyMigrator` in the freshness audit (26-F2, P3).** It re-stamps `updated_at_ms` (`exlog_key_migrator.dart:
  189`) from `heal_after_restore.dart:19` and `restoring_screen.dart:402`; both run before the restore tick that
  rebuilds the PR list, so a rewritten row reads the rule after that tick; before it, "not a PR" (the stated window).

### 4e-i-b3-ii-b normative spec, v1 (board row l4-2): the stored PR flag stops being written
After b3-ii-a (PR 415, branch `l4e1b3ii-stored-flag-readers`, diagnose `b3a2f7`) no device code READS an exercise-log
row's stored `is_pr` (ban `test/contracts/exlog_is_pr_read_ban_test.dart`). b3-ii-b removes its WRITERS and the last
switch of the b1-b3 series. Base: b3-ii-a merged.

**Measured (tree = b3-ii-a head `9cd0ccd46`).** Writers of the stored flag:
`workout_write_service.dart:311` (`logExercise` step 4, `entry['is_pr'] = _rescanPrFor(...)`; method `_rescanPrFor`
:530-549, strict `>` over `weight_kg` of strictly earlier dates); `editLog` :1529 and `deleteLog` :1648 await
`_rescanAllPrsFor` (:1562-1589, a weight-only chronological rewrite of EVERY row of the name, each `box.put`
awaited; `deleteLog` has no lib caller); the restore writer `sync_workout.dart:1198` (`'is_pr': map['is_pr'] ??
false` into the Hive row). The edit sheet (`edit_workout_log_sheet.dart`) calls `WorkoutWriteService.editLog`, its
own rescan was already removed (comment :200). The third switch: `SyncFlags.exlogCanonicalNameEnabled`
(`sync_flags.dart`, `disable_exlog_canonical_name`), read once at `workout_write_service.dart:374`
(`storedExerciseNameFor`, OFF = the caller's name verbatim).

**A. logExercise.** Step 4 (the rescan call and its comment) deleted; `_rescanPrFor` deleted. The row map is a fresh
literal (no spread of the existing row), so a re-log of a day no longer carries any `is_pr`.
**B. editLog / deleteLog.** The `_rescanAllPrsFor` calls and the method deleted, with the comments that cite them.
`editLog`'s `updated` map is a copy of the existing row: an old row keeps its stale `is_pr` (no reader, ban; not
pushed: the payload's flag is the rule). Stated, no cleanup write (it would rewrite every row and move
`updated_at_ms`).
**C. The restore writer.** `'is_pr': map['is_pr'] ?? false,` removed from `logMap` (the restore fingerprint already
reads `map`, b3-ii-a v1.3). A restored row has no `is_pr`.
**D. The canonical-name switch.** `SyncFlags.exlogCanonicalNameEnabled` deleted; `storedExerciseNameFor` always
resolves the canonical spelling; its doc loses the kill-switch sentence. A stored `disable_exlog_canonical_name` is
ignored.
**E. The ban's write half.** The three "b3-ii-b deletes" lines leave the allowlist (the test's "every allowed line
still exists" check forces it); the allowlist keeps the four permanent lines. The header says no device code reads
or writes the stored flag (the two snapshot output keys and the push payload key are rule values; the fingerprint
reads the cloud row).
**F. The R7/R11 pins, repointed (never loosened):**
`test/workout_write_service/edit_log_pr_rescan_test.dart` (asserts the rescan's stored flags: rewritten to assert
the RULE after an edit, `prFlagDetailsOf` over the box gives the reassigned PR, and the rows hold no fresh `is_pr`);
`test/contracts/workout_write_to_read_contract_test.dart:141-209` ("PR rescan flags the heaviest set", "is_pr must be
set explicitly": rewritten to the rule and "logExercise writes no is_pr");
`test/contracts/exercise_personal_records_writer_to_reader_test.dart` (source pins requiring `_rescanPrFor` and
`is_pr` in the writer and the edit sheet: inverted to absence pins, the forbidden `>=` check kept where it still has
a subject, else replaced by the rule's strict `>` pin in `exercise_pr_flags.dart`);
`test/contracts/hive_field_name_exlog_writer_to_reader_test.dart:57` (the exlog field list drops `is_pr`; header :7);
`test/contracts/restore_round_trip_field_coverage_test.dart:85` (`is_pr` out of the must-round-trip core);
`scripts/check_hive_map_field_drift.dart:67` (`is_pr` out of the exlog emit set; :88 is the nlog set, its `is_pr`
checked separately: removed only if no nlog writer emits it);
`test/contracts/workout_write_durable_index_test.dart:49-54` (the rescan durability pin: deleted with the rescan,
the index-durability half kept);
`test/contracts/exlog_canonical_name_behavioral_test.dart` (switch cases: "a stored value is ignored").
The build runs every test file naming a changed symbol or key (`_rescanPrFor|_rescanAllPrsFor|is_pr|
exlogCanonicalNameEnabled|disable_exlog_canonical_name|storedExerciseNameFor|logExercise|editLog|deleteLog|
_restoreExerciseLogs`), then the CI suite.
**G. Docs.** `lib/features/train/CLAUDE.md` (`exercise_personal_records` "logExercise -> _rescanPrFor stamps is_pr",
`workout_log_edit_surface` "chronologically rescans is_pr", `hive_field_name_exlog` field list, the pitfall "Edit
log saves but volume / PR flag doesn't update" step 3), `lib/core/services/CLAUDE.md` (`exlog_rows_read_path` switch
mention, `exlog_push_pr_flag` "b3-ii-b stops writing it"), `docs/architecture/sync.md` (Hive field-name contract for
exlog, the b1 paragraph), `docs/sot_registry.yaml` (writers and `fields_written` naming `is_pr`, every cite of the
diffed files re-mapped), `docs/naming_conventions.md` rows, `.claude/skills/debugging` if a bug-class row cites the
rescan.

**Tests (new).** A logExercise write, an edit and a restore leave no fresh `is_pr` on the row; the push still sends
the rule (unchanged b1 tests); a restored row's fingerprint still equals the cloud row (no re-push after a restore,
the b3-ii-a D3 trap now live); the canonical spelling is stored with a stale `disable_exlog_canonical_name: true`.
Mutants: restore each writer (A, B, C) in turn; restore the switch read; the ban allowlist re-admitting a deleted
write.

**Tier and pipeline.** `workout_write_service.dart` account/platform, `sync_workout.dart` platform. Two plan rounds,
the 4.12.8 loop, CI, B-pass, merge. No migration, no deploy. Diagnose: new id, `related_bugs: [b3a2f7, b2b6c1,
4e1b1a]`.

### 4e-i-b3-ii-b v1.1 (after round 1: seats 27 and 28, both converged, no P0/P1; amends v1)
Round 1 verified: no runtime consumer of the stored flag or of the rescans' side effects is left (push payload and
fingerprint take the rule's flag as an argument; the restore fingerprint takes the cloud row's; `restoredBundleEqualsCloud`,
the local-wins check and `ExlogKeyMigrator`'s byte-equal skip never read `is_pr`; no re-push storm after an upgrade;
the rescans fired no invalidation or sync of their own and preserved `updated_at_ms`). Folded:
- **No vacuous pins (27-F1).** In `exercise_personal_records_writer_to_reader_test.dart` the forbidden-`>=` check
  (:109-122, its extractor returns `''` once `_rescanPrFor` is gone) and the "strict >" check (:58-66, true of any
  file) are deleted, replaced by a behavioral case on the rule (`prFlagsOf`: a later day repeating the best is not a
  PR; a strictly heavier later day is), mutated to `>=` in `exercise_pr_flags.dart`. No section extractor that can
  return `''` is kept.
- **Canonical-name tests (27-F2).** The switch group's three cases become: a stored `disable_exlog_canonical_name:
  true` is ignored; a closed configBox does not change the stored name (kept as a statement of independence); the
  closed exerciseBox case stays.
- **The restore guard (28-F1).** The test reads the Hive row after a real `_restoreExerciseLogs` run from a cloud row
  with `is_pr: true` and asserts no `is_pr` key; mutant: the `:1198` line restored (the ban also catches it).
- **The fingerprint, both ways (28-F2).** A restored row whose cloud flag equals the rule is not pushed back; one
  whose cloud flag differs is pushed once (unchanged from today, the existing test 7 pair), so no storm either way.
- **editLog (28-F3).** The pre-write `box.put(logKey, updated)` stays; only its comment changes. One write per edit
  replaces N (stated in the diagnose doc).
- **Docs, complete list (27-F3, 28-F4, 28-F5, 27-F4).** `docs/sot_registry.yaml` :242, :2423-2424 (switch sentence
  deleted), :2559, :5546-5557, :5640 (the forbidden pattern kept only if the new pin uses it, else removed), :5648-5650,
  :9896, :19977-19978 (the fingerprint text now `map['is_pr']`), the `fields_read: [is_pr, ...]` entries 5721-5758
  checked one by one; `docs/architecture/train-detail.md:12`; `docs/architecture/sync.md` :88, :436, :630, :660;
  `docs/naming_conventions.md` :141, :378, :660; `lib/core/services/CLAUDE.md` (the switch sentence in
  `exlog_rows_read_path`, "b3-ii-b stops writing it" in `exlog_push_pr_flag`); `lib/features/train/CLAUDE.md` :58,
  :66, :69 and the edit-log pitfall; comments in `edit_workout_log_sheet.dart` :23, :96, :199-200,
  `train_provider.dart` :2537, :2939, `workout_write_service.dart` ~:1525, and the test comments
  `coach_derived_pr_and_completion_test.dart:6`, `derive_only_tool_surface_test.dart:6`,
  `edit_log_id_injection_test.dart:62`. `check_hive_map_field_drift.dart` drops `is_pr` from both the exlog (:67) and
  nlog (:88) sets (no nutrition writer emits it).
- **Kill-switch removal record (28-F5).** D removes `disable_exlog_canonical_name` (4.12.4): this plan's two rounds
  are that removal's review; the record says so. The switch is not in `docs/ship_dark_pending_review.yaml` (the build
  checks; if it is, its entry goes).

### 4e-i-b3-ii-b v1.2 (after round 2: seat 29, no P0/P1; CONVERGED)
Round 2 re-verified the deletions (every `_rescanPrFor` / `_rescanAllPrsFor` caller and every `is_pr` write
accounted for; `storedExerciseNameFor` has one lib caller and `canonicalExerciseSpelling` is pure). Folded:
- **The strict-> pins, per comparison (29-F1).** In `exercise_pr_flags.dart`: `:294` (`best.value > earlierBest`,
  the cross-day rule) is pinned by "a later day repeating the best is not a PR"; `:280` (`v.value > cur.value`, the
  first row at a day's best) by "two same-day rows at the best: only the first walked is flagged". Each mutated to
  `>=` on its own, counts recorded. `:305` changes only `earlierKey` (details sinks), not `prFlagsOf`'s output: the
  build mutates it and records which test reddens (`exercise_pr_flags_earlier_best_test` F1 pins the middle-day case),
  or states it unpinned.
- **The restore case lives in the L1a3 harness (29-F2).** One case in
  `test/sync/exlog_restore_fingerprint_l1a3_behavioral_test.dart` (its cloud summary already carries `is_pr: true`):
  after `restore()`, the Hive row has no `is_pr` key; the existing `exlogUpserts() == 0` there is the no-storm half.
  `exlog_restore_u2_behavioral_test.dart` checked for key-set assertions.
- **Gates (29-F3).** `check_hive_map_field_drift.dart` is run after its edit (bidirectional for the exlog set).
- **Fixtures (29-F4).** Test files that seed a stored `is_pr` as setup are audited-unchanged (listed by the grep run).

### 4e-ii Volume, adherence, weight change
- **Volume (E3)** [R3-4e 10]: a pure Dart `volumeOfSets(sets)` extracted from `workout_write_service.dart:254-255`
  (the writer calls it) and its TS port over `set_rows.ts` rows; fixture both sides (pyramid 100x5 + 60x10 = 1100,
  a stale set row cut, a zero-weight set). No set rows -> today's rule + `volume_estimated: true`; truncated or failed
  -> `volume_unavailable`. Page cap sized to the 6000 ms budget of `getProgressSummary`.
- **Adherence (E5)** [R2-C P1, R3-4e 9]: port `getWorkoutAdherence` + `_eligibleDaysBack` + `classifyScheduleDay` and
  its anchor (the earlier of the IST date of `onboarding_completed_at` and the earliest `workout_logs` date,
  `:229-251`) over `rowAsShown` rows of `schedule_day_rows` (with `reason`): the window is N + 1 days, the rate is
  floored, omitted when planned is 0; `workouts_planned` / `workouts_completed` (= completed scheduled days) from the
  same computation. Fixture with Dart parity under `setUpHiveForTests` (cases: planned 0, a floor boundary, the N + 1
  edge, a `pre_onboarding` row, an anchor from a log before onboarding).
- **Weight change (E5)** [R3-4e 7]: a pure Dart `weightChangeOver(weighIns, from, to)` with the semantics of
  `weightFor` (`nutrition_history_views.dart:419-441`: same-day dedupe via `weighIns()`, the anchor = the last
  weigh-in before `from`, change = last inside - anchor; one weigh-in inside and no anchor -> null, as `weightFor`)
  that `monthlyRows` calls with month bounds; a golden test proves `monthlyRows` output byte-identical; the tool
  reads the last weigh-in before its window (`limit 1`); port + fixture (month-aligned and not).
- **Pins:** `get_progress_summary_math_test.dart:31,45-62`, `get_progress_summary_parallel_queries_test.dart`,
  `getExerciseHistory_test.ts:94-98`, `getProgressSummary_test.ts`, `unit_c_read_hardening_test.ts:90-92`;
  `fake_sb.ts` gains `workout_log_sets` and `rpc`.
- Deploy: `ai-proxy` + the deploy rule.


### 4e-ii split and 4e-ii-a normative spec, v1 (board row l4-2): volume and weight change, as the app computes them
4e-ii ("### 4e-ii Volume, adherence, weight change") is split before review: **4e-ii-a** volume (E3) and weight change
(E5 second half), pure rules over reads the tools already make or one bounded extra read; **4e-ii-b** adherence (E5
first half), which brings new reads (`schedule_day_rows`, the anchor, `schedule_day_bounds`). Each its own PR, record
and B-pass. Base: main `f0f4c3c8b` (4e-i-b3-ii merged). Branch / worktree `l4e2-progress-summary`.

**Measured (tree = f0f4c3c8b).**
- App volume of ONE row = sum over its sets of `weight_kg x reps`: the writer `logExercise`
  (`workout_write_service.dart:263-264`, over `cleanedSets` ExerciseSet objects), `editLog` (`:1492-1493`, over
  `newSets`), the restore (`sync_workout.dart:1271-1277`, over the joined set maps; it writes `volume_kg` only when the
  join is non-empty, else the row has no `volume_kg`). Readers: the receipt (`workout_receipt_card.dart:~455-475`: the
  per-set sum when `sets` is present, else stored `volume_kg ?? weight_kg x reps`) and the lifetime tile
  (`workout_repository.dart:912-931` `totalLifetimeVolumeKg`: `volume_kg > 0`, else `weight_kg x reps_completed`).
- Server: `getProgressSummary.ts:124-127` `totalVolume += weight_kg x reps` per live summary row (row max weight x
  cumulative reps: a pyramid 100x5 + 60x10 gives 1500 where the app gives 1100); `getExerciseHistory.ts:107-119`
  `total_volume_kg = round(weight_kg x reps_completed)` per session over `loadExerciseValues` logs (`pr_value.ts:378-
  440`), which are the restore's port `restoredExerciseLogs` (`plateau_scan.ts`) WITH the joined `sets` when the set
  read succeeded (`setsOk`), `best_volume_kg = max`.
- App weight change (Nutrition History, the only weight-change surface): `monthlyRows` -> `weightFor(from, to, label)`
  (`nutrition_history_views.dart:419-441`) over `weighIns(weights)` (`:308-319`: day key = first 10 chars, unparseable
  dropped, same-day: the LAST in input order wins, sorted by day): inside = weigh-ins whose MONTH is in [from, to]; none
  -> null; anchor = the last weigh-in whose month is before `from`; no anchor -> `inside.last - inside.first` when at
  least 2 inside (note "within <label>"), else null; anchor -> `inside.last - anchor` (note null when the anchor is in
  the month right before `from`, else "since <month>").
- Server weight change `getProgressSummary.ts:143-150`: `weight_logs` rows dated inside the window (ordered `date,
  id`), `last - first` when at least 2 rows (no same-day dedupe, no anchor), `toFixed(2)`; `weight_logs_count` = raw
  row count.

**A. Volume, one rule.**
- Dart `volumeOfSetMaps(Iterable<Map> sets)` in a new `lib/core/utils/exercise_volume.dart`: sum of
  `(weight_kg as num?)?.toDouble() ?? 0` x `(reps as num?)?.toInt() ?? 0` (the restore's casts, `:1273-1274`).
  `logExercise` and `editLog` compute `volume_kg` as `volumeOfSetMaps(sets.map((s) => s.toMap()))` (the same maps
  they store; byte-identical for every ExerciseSet: the build proves `toMap` carries `weight_kg` and `reps` as the
  fields the fold read, or keeps an `ExerciseSet` overload with the same body), the restore calls it on `setsDetail`.
  Receipt and lifetime readers unchanged (their with-sets value already equals it).
- TS `volumeOfSets(sets: AppSet[])` in `_shared/set_rows.ts` (same casts: `weight_kg` a number else 0, `reps` already
  truncated by `appSetOf`). Shared fixture `_shared/testdata/volume_fixture.json` read by a Dart test and a Deno test:
  pyramid 100x5 + 60x10 = 1100; a set with no weight (bodyweight) adds 0; a set with no reps adds 0; a decimal weight
  (82.5 x 3); an empty list = 0.
- `getProgressSummary`: volume per live in-window summary row from its joined sets (the restore's join:
  `setGroupKeyOf`, `rankedSetRows(sets, summary set_number)`, `appSetOf`), else the row's `weight_kg x reps` (today's
  rule, = the app's lifetime fallback for a restored row with no sets) counted as estimated. Set rows are read for the
  window's `workout_log_id`s (`windowLogIds(dates)`, the same ids `fetchWleWindow` uses), chunked, in the SAME
  `Promise.all` (no extra round trip), `user_id` filtered, `maxPages` bounded. Output: `total_volume_kg` (rounded, as
  today) plus `volume_estimated: true` when any row used the fallback; a set read that fails or is cut by its page
  budget -> `total_volume_kg: null`, `volume_unavailable: true` (never a silently low number); `truncated` also covers
  the set read.
- `getExerciseHistory`: `history[].total_volume_kg` = `round(volumeOfSets(log.sets))` when the log has sets, else
  `round(weight x reps)` with `volume_estimated: true` on that entry; when the set read failed (`valuesAvailable`
  false) every `total_volume_kg` is null and the top level carries `volume_unavailable: true`; `best_volume_kg` = max
  over non-null (null when none). Description text: "total_volume_kg = sum of weight x reps over the session's sets".

**B. Weight change, one rule.**
- Dart pure `weightChangeOver(List<(String, double)> weighIns, String from, String to, {required int keyLength})` in
  `nutrition_history_views.dart`: compares `e.$1.substring(0, keyLength)` with `from` / `to` (7 = months, 10 = days);
  returns `({double? change, String? anchorKey})` with exactly `weightFor`'s branches (inside empty -> null; no anchor ->
  last - first when >= 2 inside, else null; anchor -> last - anchor). `weightFor` keeps its label / note logic and calls
  it with `keyLength: 7`. Golden test: `monthlyRows` output byte-identical (labels, notes, changes) on the existing
  history fixtures plus a year-fold case.
- TS port `weightChangeOver` in a new `_shared/weight_change.ts` (with `weighIns`: day key = first 10 chars, a key
  that is not `YYYY-MM-DD` dropped, same day: the last in input order wins). `getProgressSummary` reads the window's
  weigh-ins (today's read) plus ONE anchor row (`weight_logs` `date < sinceDate`, ordered `date desc, id desc`,
  `limit 1`, in the same `Promise.all`) and returns `weight_change_kg` = `weightChangeOver(weighIns([anchor?,
  ...window]), sinceDate, today, keyLength 10)` rounded to ONE decimal (superseded by the 4e-ii-a2-i v3.1 spec below: the app's rounding), `weight_change_since` = the anchor's day when
  an anchor was used (so the coach can say "since 12 Nov"), and `weight_logs_count` = distinct weigh-in DAYS inside the
  window. The anchor read failing throws like every other read (Unit C).
- Shared fixture `_shared/testdata/weight_change_fixture.json` for the pure function both sides: month keys and day
  keys; no anchor + 1 inside = null; no anchor + 2 inside = last - first; anchor + 1 inside = last - anchor; same-day
  duplicates (the later wins); a malformed date dropped.
- Server same-day order: `weight_logs` has no time column; the order is `date, id` (uuid, not time-ordered), so for
  two rows on one day the server's "last" may differ from the device's (device input order = its Hive list order).
  Stated, not fixed: the weight writer upserts one row per (user, date) (the build verifies the conflict key; if it
  does, the case cannot occur).

**C. Pins and tests.**
- Repoint `test/contracts/get_progress_summary_math_test.dart:31-41` (the `totalVolume += w * reps` source pin) to
  the rule (`volumeOfSets` used, no `w * reps * sets`); keep `get_progress_summary_parallel_queries_test.dart` (one
  `Promise.all`, now with the two new reads inside).
- Deno: `getProgressSummary_test.ts` (pyramid volume 1100 from set rows; fallback + `volume_estimated`; a failed /
  truncated set read -> null + `volume_unavailable`; anchor weight change; no anchor; same-day dedupe),
  `getExerciseHistory_test.ts:94-98` (volume from sets), `unit_c_read_hardening_test.ts:90-92` (the anchor read
  failing throws). `fake_sb.ts` already serves `workout_log_sets` (pr_value_load_test) — checked by the build.
- Dart: the fixture tests for `volumeOfSetMaps` and `weightChangeOver`; the `monthlyRows` golden; `logExercise` /
  `editLog` / restore volume unchanged (existing tests: run every test naming `volume_kg`, `monthlyRows`, `weightFor`,
  `weighIns`, `getProgressSummary`, `getExerciseHistory`).
- Mutants: each fold replaced by the old formula (server volume back to `w x reps` on a row with sets; history back);
  the set-read failure returning 0 instead of null; the anchor dropped; same-day dedupe removed; `keyLength` ignored
  in `weightFor`'s call.

**D. Tier and pipeline.** `ai-proxy` tools (Edge Function) + Dart writers: L (EF). Two plan rounds, the 4.12.8 loop,
CI, B-pass, merge, then `ai-proxy` deploy (standing go; emit_payload + deploy_via_api, smoke with a real call shape
per the deploy skill). No migration. Diagnose: new id, `related_bugs` (E3/E5 of the 4e findings).

**Out of scope:** 4e-ii-b adherence (`workouts_planned` / `workouts_completed` / `adherence_pct` unchanged here),
4e-iii, 4f.

### 4e-ii-a1 normative spec, v2 (board row l4-2): training volume as the app computes it
Round 1 (seats 33, 34) on v1 ("4e-ii split and 4e-ii-a normative spec, v1"): not converged (6 P1 across both
seats, design sound in part). 4e-ii-a is split again by the findings' own line: **4e-ii-a1** volume (this section),
**4e-ii-a2** weight change on EVERY surface (the tool, `weekly-report`'s "+X kg over N entries" and the coach
snapshot's raw `weight_trend`: 34-F2), **4e-ii-b** adherence. Order a1, a2, b, then 4e-iii, 4f. Base main
`f0f4c3c8b`, branch / worktree `l4e2-progress-summary`.

**Measured (tree = f0f4c3c8b, cites re-read, 33-F9).**
- App volume of ONE exlog row = sum over its sets of `weight_kg x reps` (Dart casts `(weight_kg as num?)?.toDouble()
  ?? 0`, `(reps as num?)?.toInt() ?? 0`). Writers with that fold: `logExercise` (`workout_write_service.dart:263-264`,
  ExerciseSet objects), `editLog` (`:1492-1493`, only when `sets` is in the updates), the restore
  (`sync_workout.dart:1269-1277`, only inside the non-empty join: a restored row with no sets has NO `volume_kg`), the
  key migrator (`exlog_key_migrator.dart:130-135`, over merged set maps; 33-F7). The edit sheet's flattened legacy path
  (`edit_workout_log_sheet.dart:1077-1198`, rows with no `sets`) stores `weight x reps` or 0 by logging type; such a
  row keeps its stored value (not touched here).
- App readers: the receipt (`workout_receipt_card.dart:447-475`: per-set sum when `sets` is non-empty, else stored
  `volume_kg ?? weight x reps`), the lifetime tile (`workout_repository.dart:912-931`: `volume_kg > 0`, else `weight x
  reps_completed`), `training_history_analyzer._sessionVolume` (a heuristic, unaffected).
- Server `getProgressSummary.ts`: live rows `liveSummaryRows(...).filter(inWindow)` (`:125-127`), volume fold
  `:131-139` = row `weight_kg x reps` (row max x cumulative reps: pyramid 100x5 + 60x10 = 1500, app 1100); select
  `:59` lacks `exercise_name`, `created_at`, `logging_type`, `duration_seconds`, `distance_km` (33-F2).
  `getExerciseHistory.ts:107-123` = `round(weight x reps_completed)` per session over `loadExerciseValues` logs
  (`pr_value.ts:378-446`), which ARE the restore port `restoredExerciseLogs` (`plateau_scan.ts:213-244`: restore read
  order, `selectLiveSummaries`, ONE row per `(day, lower(trim(name)))`, the first wins; the join `<wlid>|<exercise_id
  ?? name>` with `rankedSetRows`) with `sets` joined when the set read succeeded.
- The two tools therefore pick rows differently today (33-F1): `liveSummaryRows` keeps twin rows of one exercise on
  one day (two exercise_id spellings, two sessions) and per-day missing-date-bucket rows; the restore keeps one row per
  (day, name).

**A. One volume rule, one row set (33-F1).**
- Dart `volumeOfSetMaps(Iterable<Map> sets)` in a new `lib/core/utils/exercise_volume.dart` (the restore's casts).
  Called by `logExercise` and `editLog` over `sets.map((s) => s.toMap())` (byte-identical: `ExerciseSet.toMap`,
  `write_result.dart:~172`, carries `weight_kg` double and `reps` int; seat 33 verified), the restore (`setsDetail`) and
  the key migrator (`mergedSets`). Receipt and lifetime unchanged (their with-sets value already equals it).
- TS `volumeOfSets(sets: AppSet[])` in `_shared/set_rows.ts`: `weight_kg ?? 0` x `reps ?? 0` (`appSetOf` already
  keeps a number weight and truncated reps = the Dart casts). Shared fixture `_shared/testdata/volume_fixture.json`
  (Dart test + Deno test): pyramid 100x5 + 60x10 = 1100; no weight; no reps; 82.5 x 3; empty = 0.
- `getProgressSummary` volume = the restore port over the window, the SAME rows `getExerciseHistory` sees:
  `restoredExerciseLogs(wle.rows, setRows, dayMap, today)` filtered to `log.date in dates`; per log
  `volumeOfSets(log.sets)` when `log.sets` is non-empty, else `weight_kg x reps_completed` (the app's lifetime
  fallback for a no-set row) counted estimated. `workouts_completed` and `pr_count` keep `liveSummaryRows` (unchanged
  here; adherence is 4e-ii-b), stated in the diagnose doc.
- The wle select becomes `plateau_scan.ts` `SUMMARY_COLUMNS` plus `is_pr` and `user_id` (a test pins it a superset of
  `SUMMARY_COLUMNS`, as `pr_value_load_test.ts` does; 33-F2).

**B. The set read (33-F4, 33-F5).**
- Ids = the window's v5 day ids (`workout_log_id` of each window date) WITHOUT the missing-date bucket, chunked by
  `chunkIds` (100), `SET_COLUMNS`, `.eq("user_id")`, `.in("workout_log_id", chunk)`, at most 4 chunks in flight
  (`inPool`, as `pr_value.ts`), `maxPages: 10` per chunk (= the wle read). Started in the SAME `Promise.all` as the
  other reads (the ids come from `dates`, no dependency).
- The bucket's set rows are read in a SECOND step only when a live in-window summary row carries the bucket id
  (`MISSING_DATE_BUCKET_ID_PROMISE`): `.eq("workout_log_id", bucketId).in("exercise_id", <those rows' exercise_ids>)`,
  `maxPages: 10`. A user with no in-window bucket row never pays for it; the bucket's all-time size cannot make a normal
  period unavailable.
- Budget arithmetic (365 days): 4 day-id chunks; at ~25 sets per training day, a full year of daily training is about
  9,000 set rows = 9 pages over 4 chunks, 4 in flight; plus the wle chunks (the read the tool already makes). The build
  MEASURES one 365-day call against a fixture of that size in the Deno test (calls counted) and records the page
  count; the 6000 ms budget is unchanged.
- Failure: the set read (either step) runs inside its own try/catch, like `loadExerciseValues` (`pr_value.ts:409-426`,
  logs `prReadLabelOf(e)`): a throw or a page-budget cut -> `total_volume_kg: null`, `volume_unavailable: true`; every
  other number still returns. The other reads keep throwing (Unit C; `unit_c_read_hardening_test.ts` unchanged and
  re-run). `truncated` stays the OTHER reads' flag (a cut set read is `volume_unavailable`, not a lower bound).

**C. getExerciseHistory (33-F8).**
- `history[].total_volume_kg` = `Math.round(volumeOfSets(log.sets))` when `log.sets` is non-empty, else
  `Math.round(weight x reps)` with `volume_estimated: true` on that entry. When `valuesAvailable` is false (the summary
  read was cut OR a set read failed or was cut), every `total_volume_kg` is null and `best_volume_kg` is null; no
  separate flag: the existing `pr_values_unavailable` and its note cover it, the note text extended to say volume too.
  `best_volume_kg` = max over the non-null entries (null when none; never `Math.max` over nulls).
- Empty-data branch unchanged (`best_volume_kg: null`).

**D. What the coach is told (33-F3, 33-F6, 34-F1).**
- `getExerciseHistory` description: "total_volume_kg = sum of weight x reps over the session's sets (approximate
  when volume_estimated is true; null when the values could not be read)". `getProgressSummary` description: "total
  volume lifted (sum of weight x reps over every set; call it approximate when volume_estimated is true; when
  volume_unavailable is true say it could not be read, never 0)", keeping the complete-days sentence that
  `getProgressSummary.completeDays` pins.
- Parity text machinery: both descriptions are ON texts of `parity_declarations.ts` (`getExerciseHistory.values`
  :72-73, `getProgressSummary.completeDays` :60-61) with OFF bytes in `parity_text_legacy.ts` (:111, :99, kill switch
  `DISABLE_COACH_PARITY_TEXT_RULES`): the declarations' `new` strings change with the tool files, the OFF bytes stay
  byte-identical, any new declaration id goes into `parity_text_rules_test.ts`'s id lists, and the ON golden
  `_shared/testdata/parity_texts_on_3d_iii.json` is re-captured with `testdata/capture_on_3d_iii_golden.ts` (the
  reviewed wording above). New snake_case words in description strings (`volume_estimated`, `volume_unavailable`) get
  `tool_field` entries in `_shared/testdata/server_text_words.json` (`server_text_snapshot_paths_test.dart`).
- `ProgressSummary.total_volume_kg: number | null`, the stale "weight*reps*sets" comment (`:23`) corrected.
- `docs/architecture/ai.md:59` ("volume = best weight x total reps") corrected.

**E. Tests and pins.**
- Repoint `test/contracts/get_progress_summary_math_test.dart:31-41` to the rule (`volumeOfSets` called; no `w *
  reps * sets`); `get_progress_summary_parallel_queries_test.dart` still holds (one `Promise.all`).
- Deno `getProgressSummary_test.ts`: the table-set test (`:117-131`) gains `workout_log_sets` plus filter asserts
  (`user_id` eq, `workout_log_id` in, no bucket id in the first step); existing cases at `:65`, `:77`, `:96` (1500), the
  bucket case `:144` gain `volume_estimated: true` (no set rows) and are listed as changed; new cases: pyramid from set
  rows = 1100; the stale-set cut (summary `set_number` 3, 5 set rows -> first 3); twin rows of one exercise on one
  day counted once (as `getExerciseHistory`); an `exercise_id` case difference; a bucket row with sets (second step) and
  without; `failTables: ["workout_log_sets"]` -> other numbers present, `total_volume_kg: null`,
  `volume_unavailable: true`; a 365-day page-count case.
- Deno `getExerciseHistory_test.ts:93-100` retitled ("no set rows: weight x total reps, estimated") with
  `volume_estimated: true`; new: volume from sets; `valuesAvailable` false -> volume null; `best_volume_kg` ignores nulls.
- Dart: `volume_fixture.json` test for `volumeOfSetMaps`; `logExercise` / `editLog` / restore / migrator volume
  unchanged: run every test naming `volume_kg` (incl. `exlog_migrator_keeps_restored_fingerprints_test.dart`).
- Registry: a new `docs/sot_registry.yaml` concept `exercise_volume_rule` (writers: the four Dart folds via
  `volumeOfSetMaps`; readers: receipt, lifetime, the two tools) with `behavioral_test_path` (Gate 42).
- Mutants: the tool's fold back to the row's `weight x reps` on a log with sets; the set join skipped (`log.sets`
  ignored); twin rows counted twice (`liveSummaryRows` reused for volume); the bucket second step dropped; the set-read
  catch removed (the whole call throws) or returning 0 instead of null; `best_volume_kg` over nulls; an empty `sets`
  array treated as having sets; the Dart helper's reps cast changed to `toDouble`.

**F. Tier and pipeline.** `ai-proxy` (Edge Function) + four Dart writers: L. Two plan rounds, the 4.12.8 loop, CI,
B-pass, merge, then `ai-proxy` deploy (standing go; emit_payload + deploy_via_api, smoke per the deploy skill). No
migration. Diagnose: new id, `related_bugs` E3 of the 4e findings.

**Out of scope:** weight change (4e-ii-a2: 34-F1's parity/golden work for its own description, 34-F2's surfaces,
34-F4..F12), adherence (4e-ii-b), 4e-iii, 4f.

### 4e-ii-a1 v2.1 (after round 2: seats 35 and 36, 4 P1 all precision, design held; AMENDS v2)

**A'. One per-row volume rule on the device, and every fold on it (35-F3, 36-F5).**
- `lib/core/utils/exercise_volume.dart`: `volumeOfSetMaps(Iterable sets)` (a non-Map entry skipped; `weight_kg`
  `(as num?)?.toDouble() ?? 0` with a non-num = 0; `reps` `(as num?)?.toInt() ?? 0`, truncating) and
  `exlogRowVolume(Map row)` = `volumeOfSetMaps(sets)` when `sets` is a non-empty List, else stored `volume_kg` when it
  is a num > 0, else `weight_kg x reps_completed` when both > 0, else 0.
- FIVE writer folds call `volumeOfSetMaps`: `logExercise` (`:263-264`), `editLog` (`:1492-1493`), the day-move merge
  `sideVolume` set branch (`workout_write_service.dart:1205-1213`, its no-set branch keeps the stored value), the
  restore (`sync_workout.dart:1269-1277`), the key migrator (`exlog_key_migrator.dart:130-135`). Byte-identical (same
  casts, same left-to-right fold from 0.0).
- Readers: the receipt's with-sets sum (`workout_receipt_card.dart:455-468`) calls `volumeOfSetMaps`; its no-set
  branch (`volume_kg ?? weight x reps`) is unchanged (stated: a legacy row the edit sheet zeroed by type stays 0). BOTH
  lifetime readers move onto `exlogRowVolume`: `totalLifetimeVolumeKg` (Rank Ladder, `workout_repository.dart:912-931`,
  same values today) and `getAllExerciseLogKeysForLifetimeSum` (Profile Service Record, `:1863-1871`, which summed
  stored `volume_kg` only: a restored no-set row counted 0 there and `weight x reps` on the Rank Ladder, two different
  lifetime totals in one app; FIXED here, the Service Record total rises to the Rank Ladder's). Behavioural test: one
  box with a with-sets row, a restored no-set row and a zeroed legacy row; both readers agree.
- The edit sheet's per-set branch (`edit_workout_log_sheet.dart:1077-1109`) writes a type-switched `volume_kg` that
  `editLog` overwrites from `sets` (stated); its flattened legacy branch (`:1165-1197`, no `sets`) keeps its value.

**A''. One per-log rule on the server (36-F4).** TS `volumeOfLog(log: RestoredLog): { kg: number; estimated: boolean }`
in `_shared/set_rows.ts`: `log.sets` non-empty -> `{volumeOfSets(log.sets), false}`; else `weight_kg x reps_completed`
when both are numbers > 0 (`numOrNull` / `intOrNull`), else 0, `estimated: true` (= `exlogRowVolume` for a restored
row: no `volume_kg` on a no-set row). Both tools call it. Unit-tested with `sets: undefined`, `sets: []`, one set,
all-zero sets (non-empty, not estimated).

**B'. Rows and reads, precise (35-F1, 35-F4, 35-F6, 35-F7, 35-F8, 36-F7).**
- Statement replacing v2's "the SAME rows": both tools use the restore port; they agree except where one (day, name)
  holds rows under different `exercise_id` spellings (`getExerciseHistory` reads `ilike exercise_id` only,
  `pr_value.ts:386-418`): the OI-567 residual (founder question (a)), stated in the diagnose doc, pinned by a
  getProgressSummary twin test asserting the app's winner (`restoredExerciseLogs` over all rows).
- Day ids WITHOUT the bucket: `Promise.all(dates.map(workoutLogIdForDate))` (not `windowLogIds`, which appends the
  bucket). Concurrency: the set chunks run through `inPool` (exported from `pr_value.ts`, additive; its importers
  `pr-detection`, `i-see-you-callout`, `weekly-report`, `plateau-alert` need no redeploy for an added export) with
  4 in flight. Log label: the new read logs its own `getProgressSummary:sets#i` label (not `prReadLabelOf`).
- Bucket step: only when a live in-window summary carries the bucket id; keys = `exercise_id ?? exercise_name` of those
  rows (empty / null dropped; the step skipped when the list is empty), chunked with `chunkIds`, inside the same
  try/catch. The restore collapses bucket summaries ACROSS days (`selectLiveSummaries` keys `wlid|exercise_id`), and
  the set group `bucket|exercise_id` holds that exercise's sets from every bucket day, as on the device; volume counts
  that one winner while `workouts_completed` counts per day: stated; a two-day bucket test pins it.
- Stated divergences (diagnose doc): an unparseable `completed_at` on a bucket row gives volume TODAY (the restore's
  fallback) but no workout day (`resolveDay` null); a summary with a non-v5 / null `workout_log_id` is never read
  (as `plateau_scan.ts:30-34` states); no `.gte(completed_at, RESTORE_SINCE)` on the window reads (a no-op for sane
  data; the ids already bound them).
- Type: `fetchWleWindow` returns `live_exercise_rows.ts` `SummaryRow`; the restore port takes `plateau_scan.ts`
  `SummaryRow`: one cast or a typed read, `deno check` on the whole `_shared` tree.

**C'. Failure cases testable (36-F3, 36-F10).**
- `fake_sb.ts` gains a per-call failure hook `failIf?: (call: FakeCall) => boolean` evaluated with the call's filters.
  Tests: only the first-step set read fails; only the bucket step fails (`eq workout_log_id = bucket`); a cut set
  read (`pageCap: 1`, 1 summary row, 11 set rows) -> `volume_unavailable: true`, `total_volume_kg: null`, the other
  numbers present. Mutants: the first-step catch removed; the bucket-step catch removed; the truncated flag ignored.
- `getExerciseHistory`: entries are all null or all non-null (`valuesAvailable` is per call); the test is "all null ->
  `best_volume_kg: null`" (kills `Math.max` over nulls); the mixed case is dropped.

**D'. Text, exact (36-F1, 36-F9, 36-F11).**
- `getProgressSummary.completeDays` is WIDENED to the contiguous span "total volume lifted (...), weight change,
  average calories over complete days only (...), days nutrition was logged"; its legacy value
  (`parity_text_legacy.ts:100`) widened to "total volume lifted, weight change, average daily calories, days nutrition
  was logged" (the pre-3d-iii bytes); the count stays 21; the OFF golden `parity_texts_pre_3d_iii.json` stays
  byte-identical (`parity_text_rules_test.ts:180-191`); the ON golden re-captured. "weight change" in that span is left
  as today's words (a2 owns its wording).
- `getExerciseHistory.values`: only the parenthetical changes, to "(total_volume_kg = sum of weight × reps over the
  session's sets; approximate when volume_estimated is true; null when the values could not be read)" with the file's
  "×"; tool file and declaration `new` byte-equal.
- OFF restores TEXT only, not output shapes (as 4b-ii-b and 4e-i-a): with the switch off the history description says
  "best weight × total reps" while the value is the set sum; stated.

**E'. Tests, exact (35-F2, 36-F2, 36-F5, 36-F9).**
- `getProgressSummary_test.ts`'s `wle()` helper (`:43-55`) stamps `exercise_name` (default = the row's
  `exercise_id`); the 1500-row case (`:89-97`) keeps 1500 because each row has its own name (the one-row-per-(day,
  name) rule is the point of the change, stated); `:65`, `:77`, `:144` (bucket row outside the window) survive; the
  table-set test (`:117-131`) gains `workout_log_sets`, the `wleCalls` filter loop stays on `workout_log_exercises`.
- Volume fixture `_shared/testdata/volume_fixture.json` in RAW cloud-set shape (TS through `appSetOf` first): pyramid
  1100; no weight; no reps; 82.5 x 3; reps 2.7 -> 2; weight "80" (a string) -> 0; empty = 0; Dart side also a null
  entry. Dart test `test/contracts/exercise_volume_rule_parity_test.dart` (= `behavioral_test_path` of the new
  registry concept `exercise_volume_rule`), plus the two-lifetime-readers behavioural case.
- `getExerciseHistory_test.ts:96-103` retitled, `volume_estimated: true`.

**F'. Records and deploy (36-F6, 36-F8).**
- Docs that state the volume rule: `docs/architecture/ai.md:59` (sentence rewritten, not only the cite),
  `docs/architecture/functionality-flow.md:146,156`, `docs/architecture/sync.md:629`, `docs/architecture/subscription.md:59`,
  `lib/features/train/CLAUDE.md:98`, `docs/naming_conventions.md` (`volumeOfSetMaps`, `exlogRowVolume`,
  `volumeOfSets`, `volumeOfLog`, `volume_estimated`, `volume_unavailable`); `docs/sot_registry.yaml`: the new concept,
  `wle_live_summary_read_contract`'s volume sentence and the `getProgressSummary.ts` reader `fields_read`, every
  range citing the two tool files and the five Dart files recomputed from anchors.
- Plan-review record `docs/plan-reviews/l4e2-progress-summary.md`, the B-pass closure ledger, the diagnose doc.
- Deploy `ai-proxy` per the deploy skill (emit_payload --auto, deploy_via_api, decoded-file hashes §6.16), then a
  live-shape check (§6.10) with one real-user-token call each of `getProgressSummary` and `getExerciseHistory`; the
  device half (four writers, two lifetime readers) reaches phones with the next build (founder's APK).

### 4e-ii-a1 v2.2 (after round 3: seat 37, mechanism only, no P0/P1; CONVERGED)
- **37-F1.** "Same values today" for the Rank Ladder is replaced by: equal for every row whose stored `volume_kg`
  equals its per-set sum (every writer fold keeps that); a row with non-empty `sets` whose stored value differs, a row
  with all-zero sets and a stored value > 0, and a row whose sets sum negative now follow the sets (rare shapes; no
  clamp: the writers store the same unclamped sum, so a clamp would make the reader disagree with the stored value).
- **37-F2.** The two-readers fixture: the zeroed legacy row carries NO weight / reps (both readers 0); a second zeroed
  row WITH `weight_kg` and `reps_completed` expects `weight x reps` on both lifetime readers (as `totalLifetimeVolumeKg`
  does today); the receipt keeps its own no-set branch (0 for the stored zero).
- **37-F3.** `getAllExerciseLogKeysForLifetimeSum` now adds a `0.0` entry for a row with no volume (its only caller
  sums, unchanged total); its pin `exlog_type_filter_reader_drift_behavioral_test.dart:437-441` (`[800.0, 1200.0]`)
  stays green and is kept; the restored-no-set case is added beside it.
- **37-F4.** `volumeOfLog` inlines its casts in `set_rows.ts` (`typeof v === "number" && Number.isFinite(v)`,
  `Math.trunc` for reps) instead of importing `pr_value.ts` (no set_rows -> pr_value -> plateau_scan -> set_rows cycle).
- **37-F5.** The Dart lifetime fallback reads `reps_completed` as a double, TS truncates: equal for the integer reps the
  column holds; stated in the diagnose doc.
### 4e-iii Form cues and the history tier
- **Form cues (E4)** [R3-4e 8]: the columns `breathing_cue`, `warmup_protocol` come from 4d's backfill migration
  (with `exercise_types`; rollback = drop the columns; the guard test also covers them). `getFormCues` keeps exact and
  alias (stage 1b) and drops the partial stage (the ~12 `getFormCues_test.ts` cases that pin it rewritten, each listed
  in the diagnose); no match -> today's general-knowledge hint; parses through a TS port of `exerciseCuesOf` (fixture
  shared with the Dart parser; numeric breathing dropped, `;` split).
- **Tier (E8)** [R3-4e P2]: `getExerciseHistory` `tier: "free"`. Counts: PRO stays 19 (`allTools(true)` returns
  every tool; 20 / 21 with capabilities), free 9 -> 10 (11 with the completion-tile capability);
  `registry_completion_tile_test.ts` updated. `parity_text_rules_test.ts:236-246,285-305` pin the free list against
  the golden's `offered` lists: those lists are updated with decision 1 cited (a tier change, not a text change; the
  OFF text bytes are untouched). Description via the parity pair.
- Deploy: `ai-proxy`.

---

## 4f The one-rule requirement, written down and tested

### 4f-i normative spec, v4.1 (board row l4-2; the ONE normative text: replaces v3; v4.1-v4.4 edits in place, marked)
History: rounds 1-6 (seats A..L) each found material points; each is folded here (v4 changes over v3 are marked [v4]).
4f is split (CLAUDE.md 4.12.1): **4f-i (this)** = rule 25, the surfaces table, its test; **4f-ii (OI-609, next row)** =
NEW TS<->Dart constant pins (a constant an existing parity test already pins is a `test:` row here) [v4, L-F8]. Base
main 9d2519cb3; branch / worktree `l4f-one-rule`; own PR, record, B-pass; tier platform; inline, one writer. No Edge
Function, schema or `lib/` change. Commits `docs(...)` / `test(...)` only (rule 22 keys on `fix|bug|regression`; 4f
fixes no bug: by the founder's 2026-11-12 rule a measurement's defects are OIs for later rows).

**Measured (base 9d2519cb3).** 21 tools in `registry.ts` `ALL_TOOLS`; each `name: "<name>"` is in exactly one file of
depth 2 under `_shared/tools/<family>/` (other `_test.ts` files outside `__tests__` also hold `name: "logSet"` etc.)
[v4, K-F1]. 47 function directories. Two-sided fixtures: adherence, volume, weight change, on target, PR value, plateau
scan, rank ladder / weeks / gap / unmet gates, completion, streak fresh, strip day, form cues, food types, diet strategy,
cart reply, supplement card. One-sided (never `pinned`): `rank_eta_fixture.json`, `server_text_words.json`, every
`*_pre_*` / `parity_texts_*` / `tool_declarations_*` golden, `revenuecat_customer_*`. Rule count "24" at `CLAUDE.md:144`
and `process-invariants-detail.md:96` (rule 24 text :200); `docs/naming_conventions.md:864` "the 23 coding rules".
Inventory: one-rule defects OI-591..605, 607, 608, 610, 611, 613 (20); OI-612 not a defect (v4.2); 4f-ii OI-609; OI-606 a removal (store-blocked).

**A. Rule 25** in root `CLAUDE.md` §4.4 after rule 24 and after `process-invariants-detail.md:200`; both headings 24 -> 25;
`naming_conventions.md:864` "the 23 coding rules" -> "the 25 coding rules"; the glossary in `naming_conventions.md` gains
surface, pinned row, `test:` / `own:` / `none:` row, coverage index [v4, L-F10]; a §7 row for
`docs/architecture/coach-one-rule.md`; budget checked (no `--record` unless it warns). Text:
"25. **Coach and app use one rule** (founder 2026-11-30). A coach tool, coach text or server function that states a
number or rule the app shows reuses the app's rule: a `_shared/` port its own code imports, pinned by a fixture that a
Deno test of the port and a Dart test of the app's own code both read. Never a second copy; a difference is a defect (unless the server cannot close it: an `own:` row),
filed as an OI by the founder's 2026-11-12 rule (a measurement's findings become OIs for the next step). Every tool and
function directory has rows in `docs/architecture/coach-one-rule.md` (test `coach_one_rule_registry_test.dart`), each
`pinned`, `test:` (an existing parity test), `OI-<n>` (an open defect), `own:` (a number only the server states, or a difference the server cannot close, with the reason and where it was
decided) or `none:` (states nothing the app shows). Coach prose (the manual, prompts) is
never `pinned`. The rows describe the texts with `DISABLE_COACH_PARITY_TEXT_RULES` off."

**B. The doc.** Header prose: what a row means; `pinned` = the surface's own code imports the port symbol and its fixture
is shared (a surface that also states a rule of its own carries it as a separate row); `test:`, `own:` and `none:` are
self-attested and read at every 4.12 review; the guarantee of `pinned` is the compilers' (the Dart test calls the App
symbol, the Deno test imports the Port symbol) and holds while the name is unique among the Dart test's imports; the
test's stated limits (C); closing a cited OI turns the test red until the row changes in the same PR; this doc is the
coverage index, `docs/sot_registry.yaml` stays the contract (rule 21); new constant pins are 4f-ii; the SQL copies
(migrations 159, 161) are out of scope. Port aliases: `LADDER` = `kRankLadder`, `GATES` = `kRankGates` [v4, L-F3].
ONE table; header line exactly once outside code fences: `| Surface | States | App rule | Port | Fixture | Status |`.
Cells (no `|`; `|---|` row skipped; exactly 6; trimmed): Surface = one code span `tool:<name>` / `fn:<dir>`; States =
non-empty text, (Surface, States) unique; App rule / Port = `-` or two code spans `` `<full repo path>` `<symbol>` ``
(symbol `Ident` or `Ident.Ident`); Fixture = `-` or one code span `` `supabase/functions/_shared/testdata/<f>.json` ``;
Status = `pinned` | `test:` + one code span path | `OI-<n>` | `own:` + one code span path under `docs/plans/`, `docs/diagnoses/` or `docs/architecture/` that exists AND contains the
surface's tool or function name as a whole word, is NOT `docs/architecture/coach-one-rule.md` itself and has no `..`
segment, + a reason >= 15 chars (further code spans allowed in the reason) [v4.1, N-F5; v4.3, O-F2, O-F9] | `none:` + reason >= 15 chars
[v4, L-F1]. Presence: `pinned` needs App, Port and Fixture; `none:` has all three `-` and is its surface's only row;
`test:` / `OI-<n>` / `own:` have App / Port / Fixture optional; a `test:` row's Fixture must be named by its cited test
[v4.4, Q-F1, R-F1].

**C. `test/contracts/coach_one_rule_registry_test.dart`** (`library;`, `@Timeout(Duration(minutes: 2))`, plain `test()`,
synchronous reads, strictly typed (no dynamic calls), NO subprocess, no `Platform.environment`, no `Process.run(`
token anywhere in the file; header cites only `CLAUDE.md §4.4`). Files: relative walks `Directory('supabase/functions')`
and `Directory('test')`, `followLinks: false`, skipping any RELATIVE segment that starts with `.` or is `node_modules`
[v4, K-F4]; floors: >= 340 `.ts` under supabase/functions, >= 1000 `_test.dart` under test, >= 21 tools (T1 equality covers the
rest) [v4.1]. Candidate files are prefiltered by `contains(basename)` before any lexing. CI's clean checkout is the
authoritative run. Stated limits (in the header): the TS side uses `tsStringLiterals` / `tsCodeOnly`
(`test/helpers/ts_string_lexer.dart`) as they are; the Dart side is LINE-based [v4, K-F2]: a line whose trimmed start
is `//` (incl. `///`) or `*` / `/*` is a comment; on other lines a `//` outside quotes ends the line; a symbol on a
code line counts even if it sits inside a string or interpolation there (stated false-pass, read at review). Also
stated [v4.1, M-F6, M-F7]: T3b reads import clauses, so an imported but unused symbol keeps a row `pinned`; T3 proves
the test names the fixture and the symbol, not that the fixture's cases are asserted against it. `parseAllTools`
checks "preceded by `name:`" on the ORIGINAL source at the literal's offset (`tsCodeOnly` shifts offsets); "ONE" file
means at least one. [v4.3, O-F6] Import specifiers resolve with `Uri.parse('<dir>/').resolve(spec)` (no
`package:path`); comments inside a multi-line import clause are removed (`tsCodeOnly`) before reading its names; the
header line is matched only on a line starting with `|`; every check is a pure function over an in-memory
`Map<String, String>` (path -> text, each file read once) plus the doc text, and the mutants are tests in the same file.
More mutants: header absent; `IN_PROGRESS` (green); a 14- vs 15-char `none:` reason; a Surfaces line with other
spacing (green); a `test:` citing a non-test file (red); a `test:` row carrying a two-sided fixture its cited test names (green, T6
satisfied) and the same row whose test does not name it (red) [v4.4, Q-F2]; an `own:` citing the registry doc (red); an `own:` path with a `..` segment (red) [round 11, U-P3].
- `parseAllTools(registryText)`: `tsCodeOnly`, the `const ALL_TOOLS` block to `];`, `^\s*(\w+)Tool,`; none = fail. Per
  name: exactly one depth-2 file under `_shared/tools/<family>/` (excluding `index.ts`, `types.ts`, `*_test.ts`,
  `*.test.ts`, `__tests__`) holding a `tsStringLiterals` literal `"<x>"` where the ORIGINAL text before the literal's offset ends with `(?<!\.)\bname\s*:\s*` (anchored at the end) [v4.3].
- `functionDirs`: immediate children of `supabase/functions/` holding `index.ts`, names not starting `.` / `_`.
- T1 set equality: `tool:` surfaces == tools, `fn:` surfaces == directories (missing and extra listed).
- T2 the grammar and presence rules of B, B's `own:` path rules included (exists, doc tree, whole-word surface, not the registry doc, no `..`) [v4.4, T-F2].
- T3 (`pinned`), Dart: ONE `_test.dart` with a line `import 'package:icanbefitter/<App path below lib/>'`, a code line
  holding the fixture basename as a whole path segment inside quotes, and code lines holding every part of the App
  symbol as a whole word. Deno: ONE `[._]test\.ts` holding the fixture basename as a whole segment in a non-import
  `tsStringLiterals` literal (U+0000 starts a segment) and an import whose specifier, resolved against the test's
  directory, equals the Port path and whose clause (multi-line; `import type` / inline `type X` excluded; `X as Y` counts
  X) names the Port symbol. A Port symbol the Port file declares as `export (interface|type) <Sym>\b` on a code line is never `pinned` (mutant:
such a row, red) [v4.3, O-F5]. T3 is canonical-only (no alias on the Deno test side).
- T3b (`pinned`) the surface's own code imports the Port SYMBOL: an edge from the surface's own files (`fn:` = non-test
  files directly in `supabase/functions/<dir>/`; `tool:` = the one file holding its `name:`), resolved path = Port path,
  clause names the Port symbol or its listed alias [v4, L-F3]; `export ... from` counts (not `export type`); `import
  type` and dynamic `import()` do not.
- T3c (`pinned`) [v4.3, O-F1] the app's production code uses the App symbol: its last part occurs as a whole word on
  code lines of `lib/**/*.dart` at least twice (a declaration and a use); a `@visibleForTesting` seam alone fails
  (`RankService.testUnmetGates` has one `lib/` occurrence, so the unmet-gates row is `test:`, not `pinned`). Mutant: the
  single production call site of a pinned App symbol renamed (red).
- T6 [v4.3, O-F4; v4.4 S-F1: candidates are exactly `supabase/functions/_shared/testdata/*.json`] every fixture named by a Dart test code line AND a non-import Deno literal is the Fixture of at least
  one row of ANY status (a `test:` row's Fixture counts), except the listed one-sided set. Mutant: a stub fixture plus a Dart / Deno pair naming it (red).
- T4 (`test:`) the cited path matches `_test.dart` or `[._]test\.ts` [v4.3, O-F3] (for a `.ts` test, code lines =
  `tsCodeOnly`, quoted paths = `tsStringLiterals`); the cited test exists and contains each cited symbol's last part on a code line, and the row's Fixture basename (if
any) as a whole segment inside quotes on a code line [v4.4]; with App and Port both
  `-`, States names a repo path the test holds inside quotes. (`OI-<n>`) each cited symbol is on a code line of its own
  App / Port file; the board section (`^## OI-<n>\b` to the next line starting `## `, or EOF; the Status word with `**` stripped) of `docs/audit/open_issues.md` has
  a first `- **Status**:` word OPEN or IN_PROGRESS and a `- **Surfaces**:` line listing the surface as an exact
  comma-separated code-span token.
- T5 prints the `none:` / `test:` / `own:` rows (count + surfaces); never fails on them.
Mutants (on copied text; each confirmed applied, then red unless marked green): an `own:` with no / a short reason, an
`own:` path outside the three doc trees, an `own:` path that does not name the surface [v4.1]; fake `tool:` / `fn:` rows; a fake
directory; a directory without `index.ts`; a `_`-prefixed directory; `.dart_tool`; an absolute walk root containing
`.claude` (floors red); an `ALL_TOOLS` entry commented out; a renamed `name:`; `name:` only in a comment; a tool name in
a `_test.ts` outside `__tests__` (green); in `types.ts` / `__tests__` (green, not counted); an `e.name : "x"` ternary; a
deleted row of each prefix; a duplicate (Surface, States); 5- and 7-cell rows; the table in a fence; the header twice;
`pinned` missing App / Port / Fixture; `none:` with a Fixture; an `OI` / `own:` row with a Fixture (green) [v4.4, T-F1]; a Fixture outside `_shared/testdata/`; a
three-part symbol; two symbols in a cell; a malformed Status; an `own:` path that does not exist; `none:` with a cell,
beside a second row, or short; a fixture basename only on a comment line / not a whole segment / only in an import
specifier / only in TS / only in Dart; an interpolated-prefix literal `${here}testdata/x.json` (green) and
`${here}xtestdata.json` (red); the Dart test without the App import; only the class part of `A.b` present; the App
symbol only on comment lines; the Port symbol absent from the clause / `type`-only; a Port import resolving to another
directory's same-named file (red) and a correct relative path (green); the surface importing a different symbol of the
Port file (red) and the alias `LADDER` (green); every surface edge cut (red; `fn:weekly-report` weight change edge is
`weight_block.ts:8`); `export ... from` (green), `export type ... from` (red), dynamic `import()` (red); a `pinned` tool
row whose Port only a sibling tool imports; a `test:` file lacking a symbol; a `test:` both-`-` row whose path the test
lacks; an OI row symbol only in a comment of its file; a CLOSED OI; an OI absent; a Surfaces line lacking the surface,
`fn:ai-proxy` vs `fn:ai-proxy-pro`, one in the next section; a TS regex literal holding a backtick and one holding an odd
quote (the helper skips regex literals; green, no throw). Floor test: `tsStringLiterals` and `tsCodeOnly` run over every
in-scope `.ts` without throwing.
Measured run (rule 21: the `pinned` protection IS a compile error): `rsync -a --exclude .git --exclude node_modules` the
tree into the scratchpad, `flutter pub get --offline` there (else plain `pub get`, scratch only); green control first
(`TZ=Asia/Kolkata /home/ubuntu/flutter/bin/flutter test test/contracts/weight_change_rule_parity_test.dart`,
`~/.deno/bin/deno check --node-modules-dir=none supabase/functions/_shared/weight_change_test.ts`), then delete
`weightChangeOver`'s declaration in `lib/core/utils/weight_change.dart` (flutter test red) and its `export` in
`_shared/weight_change.ts` (deno check red); outputs quoted in the record and the B-pass file; tracked files untouched.

**D. Records and board.** Every OI the doc cites gets a `- **Surfaces**:` line; OI-608..613 get evidence (file:line, both sides); OI-593 and
OI-597 quote the source text exactly (`${FREE_VISION_DAILY_CAP}/day combined`; `expiry.difference(DateTime.now()).inDays`)
[v4, L-F11]. Ledger `docs/audit/coach-parity-l4f.closure.yaml`: header quotes the founder 2026-11-12 rule, says
`closed_count` counts terminal entries (filings), not fixed defects, and that it differs from L2a/L3a; entries are the
FILING ACT for OI-591..605, 607..611, 613 (`closed_in_commit`, `commit: "l4f-one-rule (OI filed)"`, `verification:` the
evidence lines) and OI-606 (`upstream_blocked`, blocker "store builds parse the field", reopen_when "store launch");
OI-612 `verified_clean` (evidence above; moved to `closed_issues.md`, append-only); `total: 26`, `closed_count: 26` (OI-614, OI-615 added at build, OI-616 at the B-pass; OI-596 verified_clean at the B-pass). `docs/audit/coach-parity-l3b.closure.yaml` `L3B-CADENCE` -> `closed_in_commit`,
`commit: "l4f-one-rule"`, verification "filed as OI-613 (the coach reads a device-built cadence; one rule decides)",
its `blocker:` and `reopen_when:` lines deleted
[v4, L-F1]. Board "Blocked on" stays `none` except OI-606. B-pass: review file with a dated `## Tuning entry`
(§5.1) and `docs/audit/coach-parity-l4f-bpass.closure.yaml` (header keys `batch:`, `plan_review_record:`) [v4, L-F5].
Plan-review record `docs/plan-reviews/l4f-one-rule.md` (`branch`, `review_rounds`, `ground_truth_verified: true`,
`verdict: converged`, `bpass: accepted`, `bpass_review`). The 4e3f1c `## Live` section is in the first commit.

**E. Rows: GUIDANCE, not normative [v4.1, M-F1..M-F5, N-F2].** The test is the arbiter: a row that cannot pass T3 / T3b
as `pinned` (the surface does not import the symbol the Deno test imports with the fixture) becomes `test:` (an existing
test that names it), `own:` or `OI-<n>`; the build reads each surface's imports first. Known corrections: protein-gap-alert
imports `dayTargetOf` (not in `on_target_test.ts`) -> `test:`; pr-detection and i-see-you-callout import
`loadExerciseValues` -> `test:` `supabase/functions/_shared/pr_value_load_test.ts`; only getExerciseHistory /
getPRTimeline pin `bestOf`; weekly-recalc imports `loadCompletionRates` (pinned if `schedule_completion_test.ts`
imports it with the fixture); fn:ai-proxy cart imports `cartBodyFor`; the unmet-gates row is `test:` `test/contracts/server_rank_rules_parity_test.dart`, App `RankService.testUnmetGates`,
Port `-`, Fixture `rank_unmet_gates_fixture.json` (T3c: `testUnmetGates` is a test seam; `unmetGates` is not on a code
line of that test) [v4.3, v4.4]; food types / diet strategy use the symbol each
surface imports (`normalizeFoodType`, `dietPreferenceLine`, `normalizeDietStrategy`, `weeklyReportDietStrategyLine`; a
symbol the fixture does not exercise is `test:`); weekly-report's `nutrition_block.ts` on-target share is its own row
(`onTargetShare` if pinnable, else OI-592). The doc writes full repo paths. Cite the symbol the test CALLS.
- strip day: App `lib/core/utils/calendar_day_status.dart` `stripWeek`, Port `supabase/functions/_shared/strip_day.ts`
  `stripDayStatusOf`, `strip_day_fixture.json` (streak-guardian, morning-alert, workout-window-closing).
- streak fresh: App `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.currentStreak`, Port
  `_shared/streak_fresh.ts` `streakIsCurrent` (streak-guardian, morning-alert). getPromotionStatus and
  evaluate-rank-promotions reach it through `streak_fresh_read.ts`: `test:` `test/contracts/server_push_day_rules_parity_test.dart`,
  App `WorkoutRepository.currentStreak`, Port `-`.
- on target: App `lib/features/nutrition/providers/nutrition_history_provider.dart` `buildNutritionHistoryData`, Port
  `_shared/on_target.ts` `nutritionWindow` (getProgressSummary, getNutritionHistory, morning-alert); protein-gap-alert is `test:` (it imports
  `dayTargetOf`) [v4.4, S-F2].
- PR value: App `lib/features/train/services/exercise_pr_series.dart` `exercisePrValueOfRow`, Port `_shared/pr_value.ts`
  `prValueOfRow` / `bestOf` (getExerciseHistory, getPRTimeline, pr-detection, i-see-you-callout). getProgressSummary has
  no PR-value or completion row (`pr_count` is OI-602).
- rank (Port `supabase/functions/_shared/rank_engine.ts`): ladder `kRankLadder` (App `lib/core/services/rank_ladder_data.dart`
  `kRankLadder`; surfaces import `LADDER`, the listed alias); weeks App `lib/core/services/rank_rules.dart`
  `rankServiceDaysOf`, Port `rankServiceWeeksOf` (States "weeks = days / 7"); gap `daysSinceLastWorkoutIst` both; unmet
  gates App `lib/core/services/rank_service.dart` `RankService.testUnmetGates`, Port `_shared/rank_gates.ts` `unmetGates`
  (getPromotionStatus only).
- completion: App `WorkoutRepository.completionRateOverWindow`, Port `_shared/schedule_completion.ts`
  `completionRateOverWindow` (getPromotionStatus, evaluate-rank-promotions, future-prediction via its own `adherence.ts`,
  weekly-recalc). adherence: App `WorkoutRepository.getWorkoutAdherence`, Port `_shared/adherence.ts` `workoutAdherence`.
- volume: App `lib/core/utils/exercise_volume.dart` `volumeOfSetMaps`, Port `_shared/set_rows.ts` `volumeOfLog`. weight
  change: `weightChangeOver` both. plateau: App `lib/shared/repositories/plan_engine/plateau_scan.dart`
  `PlateauScan.flatCompoundLifts`, Port `_shared/plateau_scan.ts` `plateauNoticeText`. form cues: `exerciseCuesOf` both.
- food types / diet strategy: Port `_shared/food_types.ts` / `_shared/diet_strategies.ts` (suggestMeal,
  protein-gap-alert, weekly-report), the App symbol the Dart test calls (`test/core/food_types_test.dart`,
  `test/core/diet_strategy_vocabulary_test.dart`). cart reply (fn:ai-proxy): Port `_shared/cart_reply.ts`
  `normalizeCartReply`, App the symbol `test/widgets/cart_auditor_reply_shape_test.dart` calls from
  `cart_auditor_section.dart`. supplement card: prose (`captain_manual.ts`), so `test:`
  `supabase/functions/_shared/captain_manual_diet_supplements_test.ts` (Port symbol `DIET_SUPPLEMENTS_MANUAL_PASSAGE`)
  with Fixture `supplement_card.json`, on fn:ai-proxy and fn:weekly-report [v4, L-F2, K-F5; v4.4]. cart reply Port is
`cartBodyFor` (what `ai-proxy/index.ts:93` imports), not `normalizeCartReply` [v4.4, R-F2].
- chat caps: `test:` `test/contracts/ai_message_limit_parity_test.dart`, App `AppConstants.freeAiMessagesPerDay`, Port
  `_shared/ai_limits.ts` `FREE_CHAT_DAILY_CAP`. free report: `test:` `test/contracts/weekly_report_pro_gate_writer_to_reader_test.dart`,
  App `-`, Port `-`, States names `supabase/functions/weekly-report/index.ts`.

**F. Carried obligations (items earlier landings handed to 4f) [v4, L-F1].** Each becomes a row: hold signal by
`week_number > 4` (`_shared/hold_week.ts`; weekly-recap-ready, weekly-report): `own:` (cannot close: the cloud has no
`is_hold` column) citing this plan; a name shared by an approved community row and a bundled compound row (the app's `getByExactName` returns the first
row in box order; community rows carry no `exercise_type` or cue columns, so a community-ONLY name is not compound and
has no cues on either side) (plateau-alert, weekly-report): OI-610; the same shadowing for cues (getFormCues): OI-611
[v4.2, P-F2, P-F3; possible only for rows older than the one-name guard f2a6c8 or approved from another user]; the snapshot's `cadence.*` (device-built, read by the coach via fn:ai-proxy;
getPromotionStatus has NO cadence block, its test forbids one): OI-613, which closes L3B-CADENCE [v4.1, N-F4]; rows whose IST day does not resolve are skipped by every server reader, and the app's restore dates rows by the same
rule (`exlog_restore_rules.dart:17-21` vs `_shared/exercise_day.ts` `resolveDay`; the PR series skips an undated row,
`exercise_pr_series.dart:200`), so the app never holds such a row: NOT a difference; OI-612 is archived as
`verified_clean` with this evidence [v4.2, P-F4]; the PR card's undated-row treatment (noted for 4f): the server matches the card, covered by the PR-value
rows' States; the other server readers of `scheduled_workouts` (`_shared/hold_week.ts`, `schedule_vetoes.ts`,
`adherence.ts`, `streak_fresh.ts`; morning-alert, streak-guardian, workout-window-closing, weekly-recalc,
restore-user-snapshot): each a row (`own:` for the veto overlay stated in 4a / 4e-ii-b, `none:` for the restore copy);
weekly-report's own `adherencePct`: OI-592; getFormCues and community rows: OI-611 (shadowing only).
Coverage rule: every tool's zod bounds and description are compared with the app before its rows (a stated bound the
app does not apply is an OI row: OI-604 incl. shortenWorkout 10-120); every function directory is READ before a
`none:` row; future-prediction's forecasts and weekly-recalc's `completed_days.ts` get an `own:` / OI / `none:` after reading.

**Build-time `own:` decisions (4f-i build, 2026-12-04; read by three inventory readers, each surface read whole).** A number
only the server states and the app never shows, so no app rule exists to reuse: ai-media-proxy (free 5 lifetime photo
analyses, PRO 10 images and 5 videos per IST day: enforced and worded only by the server, the app shows its reply);
assess-body-composition (once every 30 days, the app shows the server's `next_allowed_at`); compute-coach-signals
(`dropout_risk_score`, `pro_upgrade_probability`, read only by re-engagement); create-razorpay-order (30 order attempts per
hour, the app relays the server text); revenuecat-sync (20 checks per hour, server text); future-prediction (its weight, lift
and streak forecasts: no reader in `lib/` or the coach today; a reader added later needs a row change); weekly-recalc
(the detected experience score, read only by the coach snapshot, and the `total_workouts_done` floor from completed IST
days, the same count the app keeps); proactive-coach-promotion (the session count it quotes is the stored
`total_workouts_done` the app shows; only the cloud copy can lag)); weekly-report (the stored `current_streak_weeks` and `total_workouts_done` in the report prompt: the app's own stored values, B-pass seat B finding 4). New one-rule defects found by the readers: OI-614
(assess-body-composition inputs), OI-615 (proactive-coach-promotion rank names). OI-609's TS twins also include
admin-dashboard-data, founder-digest, telegram-admin-bot, razorpay-webhook, verify-payment, consume-day-swap (1 / 3) and
redeem-referral (7); OI-604 also covers createCustomTemplate's sets 10 / exercises 15 / days 7 bounds and the
ai-media-proxy logging types.

### 4f-ii normative spec, v1.2 (board row l4-2; OI-609, the constants table; v1.1 text below plus the v1.2 changes)
Round 1 (seats A, B) on v1: both not converged (A: 3 P1, 5 P2, 4 P3; B: 2 P1, 5 P2, 3 P3); every claim re-read on both
sides and folded here. Base main 8a86662f0; branch / worktree `l4f2-constants`; own PR, record, B-pass; inline, one
writer. No Edge Function, schema or `lib/` change, no deploy: one Dart contract test pins every number below, TS / SQL
against Dart, and the doc's OI-609 rows become `test:` rows; OI-609 closes. Commits `test(...)` / `docs(...)` only.

**The test** `test/contracts/server_constants_parity_test.dart` (`library;`, `@Timeout(Duration(minutes: 2))`, plain
`test()`, no subprocess, no `Platform.environment`). Dart values come from the real constants and functions (imports:
`AppConstants`, `DaySwapAllowance`, `ReferralEligibility`, `estimatePaidEndDate`, `ReferralCopy`). TS is read with
`tsCodeOnly` (code) and `tsStringLiterals` (strings, plan names) from `test/helpers/ts_string_lexer.dart`; a
`const <NAME> = <int expr>;` resolver accepts an integer literal (with `_` separators) or a product of them and requires
the name declared EXACTLY once per file; an identifier initialiser is a red, never a skip. SQL is read with
`test/helpers/migration_cap_reader.dart` (`latestMigrationDefining` + `functionBlock`, comment-stripped; a `private.`
schema prefix must resolve, extended in the test if the helper does not). Widget copy outside `ReferralCopy` is a
source read of quoted strings on code lines (stated limit).
- P1 prices: `MONTHLY_PAISE` / `YEARLY_PAISE` in `create-razorpay-order/index.ts`, `razorpay-webhook/index.ts`,
  `verify-payment/index.ts` and `_shared/payment_writer_harness.ts` == `monthlyPriceInr * 100` / `yearlyPriceInr * 100`;
  polarity: every `plan === "<p>" ? MONTHLY_PAISE : YEARLY_PAISE` (create-razorpay-order:259, webhook:177) has the
  monthly constant on the monthly arm (plan name from the string literal list).
- P2 other price statements: `MONTHLY_PRICE_INR` / `YEARLY_PRICE_INR` (admin-dashboard-data, telegram-admin-bot),
  `PLAN_PRICES_RUPEES` monthly / yearly (`_shared/founder_digest_content.ts`), and every `₹<n>` in the string literals
  of `_shared/parity_text_legacy.ts` (the OFF-path coach text: "₹349/month or ₹2,999/year", "₹349") is one of the two
  app prices (commas removed), with at least one of each.
- P3 plan days, exactly `razorpay-webhook/index.ts` and `verify-payment/index.ts` (create-razorpay-order holds
  `ORDER_QUOTA_LIMIT = 30` and is out of P3): every `\b(30|365)\b` code literal is in one `setDate(endDate.getDate() + N)`
  branch pair or the one `plainEndDate(now, plan === "<p>" ? A : B)` (counts pinned: one pair, one call per file); the
  plan each number belongs to is read from the string literal of its condition (webhook pair monthly-first,
  verify-payment pair yearly-first); monthly == 30-day and yearly == 365-day results of `estimatePaidEndDate` (a fixed
  mid-year `now`, `DateTime.parse(result).difference(now).inDays`). P3b (stacked ON path): `v_days := N` in the latest
  migration defining `record_paid_subscription` (161) for monthly / yearly == the same app days.
- P4 day swap: `FREE_LIMIT` / `PRO_LIMIT` of `consume-day-swap/index.ts` (the enforcing pair, `index.ts:48-49,104`)
  AND `FREE_DAY_SWAP_LIMIT` / `PRO_DAY_SWAP_LIMIT` of `logic.ts` == `DaySwapAllowance.freeLimit` / `proLimit`
  (`founder_digest_caps_mirror_test.dart:412-430` stays the index-to-logic leg).
- P5 referral: `DAYS_GRANTED` == `SIGNUP_WINDOW_MS / 86 400 000` == 7-day window of the app, probed through
  `computeDaysRemaining`: a signup 1 day ago -> 6, 6 days 1 hour ago -> 1, 7 days ago -> 0, 3 days in the future -> 7
  (the clamp); `ReferralCopy.inviteDescription` (imported) "within N days of signing up" == window, "N days of PRO" ==
  `DAYS_GRANTED`, "within M days" (the conversion window) == `c_window interval 'M days'` and "you get K days too" /
  "(Y for the yearly plan)" == the reward `CASE ... 'yearly' THEN Y ... 'monthly' THEN K` of the latest migration
  defining `process_referral_conversions` (182); `ReferralCopy.codeApplied` "+N days PRO" == `DAYS_GRANTED`; the widget
  strings `invite_friends_sheet.dart:168` ("within N days → N days of PRO"), `apply_referral_sheet.dart:117` ("within N
  days of your signup"), `profile_content.dart:516,540,562` ("N days of PRO", "N days PRO"), `sign_in_screen.dart:1056`
  ("+N days PRO") each found and == 7. Stated: the server refuses only above the window (`age > SIGNUP_WINDOW_MS`) and the
  app says 0 at exactly 7 days, a pre-existing millisecond edge (not a fix target).
- P6 body composition: `daysSince < N` and `N * 86_400_000` in `assess-body-composition/index.ts` and its message
  "once every N days" (string literal) == the N of the app's fallback "Try again in N days." (source read of
  `lib/features/profile/screens/edit_profile_screen.dart`).
Stated limits (test header): `lib/features/profile/services/est_seal_date.dart:20` is a display-only approximation;
Play prices (₹449 / ₹3,499) appear only in server comments, the store sets them.
Mutants (same file, copied text, each confirmed applied, then red unless marked): each TS / SQL constant changed by
one (incl. `index.ts` `PRO_LIMIT`, the harness, a legacy ₹); a second declaration; a product factor changed; an
identifier initialiser; a new `+ 31` site; a pair's numbers swapped; a ternary's arms swapped; a price ternary's arms
swapped; a condition's plan string changed; `v_days` changed; the referral copy's 7 / 90 / 30 changed; a widget
literal changed; the fallback N changed; the server message N changed; `computeDaysRemaining` given `8 -` and
`clamp(0, 8)` (Dart mutants run in a scratch tree: the measured run).
**Rows and records.** Rows citing OI-609 become `test: test/contracts/server_constants_parity_test.dart`, one rule per
row ((Surface, States) unique; one App / Port pair each): prices rows App `lib/core/constants/app_constants.dart`
`AppConstants.monthlyPriceInr`, Port `<file>` `MONTHLY_PAISE` (create-razorpay-order, razorpay-webhook, verify-payment);
plan-days rows (razorpay-webhook, verify-payment) App `lib/core/services/payment_end_estimate.dart` `estimatePaidEndDate`,
Port `-`, States naming the function's `index.ts` path (held in quotes by the test); swap App
`lib/core/services/day_swap/day_swap_allowance.dart` `DaySwapAllowance.freeLimit`, Port
`supabase/functions/consume-day-swap/index.ts` `FREE_LIMIT`; referral App
`lib/features/profile/providers/referral_eligibility_provider.dart` `ReferralEligibility.computeDaysRemaining`, Port
`supabase/functions/redeem-referral/index.ts` `DAYS_GRANTED`; body composition App `-`, Port `-`, States naming
`lib/features/profile/screens/edit_profile_screen.dart`. Every cited symbol's last part sits on a code line of the test
(T4). The founder-only `none:` rows say "pinned by test/contracts/server_constants_parity_test.dart" in the reason;
`coach-one-rule.md` prose "New constant pins ... are OI-538 4f-ii (OI-609)" is updated. All six OI-609 rows change in
the same commit as OI-609's archive (CLOSED + Outcome) and the ledger `docs/audit/coach-parity-l4f2.closure.yaml`;
record `docs/plan-reviews/l4f2-constants.md`.

**v1.2 changes (round 2, seats C, D: 6 P1 between them, all one class: a string that restates a number no pin reads;
every site re-read).** The hand-listed widget lines of P5 are REPLACED by scans, so the next copy added is caught:
- S-ref: every quoted string on a Dart code line of `lib/**/*.dart` and every non-import string literal of a non-test
  `.ts` under `supabase/functions/` whose text (case-insensitive) holds `referral`, `invite`, `recruit`, `signup`,
  `sign up`, `signing up`, `days of PRO` or `days PRO` contributes each `(\d+)[ -]days?` number; every number must be one
  of {window, `DAYS_GRANTED`, `c_window`, `c_vest`, the two reward days}; the total hit count and the per-file counts are
  pinned (a new string forces a reading). Anchored pins stay on top: `ReferralCopy.inviteDescription` "within N days of
  signing up" == window, "N days of PRO" == `DAYS_GRANTED`, "If they subscribe within M days" == `c_window`, "a week
  after their first payment" <=> `c_vest = '7 days'` (a week = 7), "you get K days too" == monthly reward, "(Y for the
  yearly plan)" == yearly reward; `ReferralCopy.codeApplied` "+N days PRO" == `DAYS_GRANTED`; the server refusal
  "within N days of signup" (`redeem-referral/index.ts:111`) == window; `welcome_screen.dart:307` "within N days of
  signup" == window. Both reward `CASE` texts of `process_referral_conversions` (182:324, :328) must be identical.
- S-swap: every such string (Dart and TS, same sources) holding `swap` contributes each `(\d+) swaps?` number, which
  must be `freeLimit` or `proLimit` (counts pinned); anchored: `DAY_SWAP_FREE_FALLBACK_LINE` (`_shared/day_swap_routing.ts:35`)
  "You have N swap" == `freeLimit`, `DaySwapCopy.spentBodyFree` (`day_swap_copy.dart:199`) "PRO gets N swaps" ==
  `proLimit`. New registry row `fn:ai-proxy` "the free day-swap allowance in the coach's routing line", App
  `DaySwapAllowance.freeLimit`, Port `supabase/functions/_shared/day_swap_routing.ts` `DAY_SWAP_FREE_FALLBACK_LINE`, `test:`.
- P1 polarity also covers `amountPaise === MONTHLY_PAISE` -> the returned `plan: "monthly"` (and the yearly / promo
  twins: webhook:118-122,149-156, verify-payment:93-97,127-134): each return's plan string matches the constant its
  condition names.
- P2 reads `PLAN_PRICES_RUPEES` with an object-key reader (`monthly: N`, `yearly: N` inside the literal, once each).
- P3: every `setDate(endDate.getDate() + <digits>)` and every `plainEndDate(` call is counted (pinned) and must be one of
  the read shapes, so a `+ 31` site reddens; plan names come from `tsStringLiterals` offsets in the raw source (the
  literal nearest before the number inside its condition), never from `tsCodeOnly` positions.
- P5 adds the probe "a signup 10 days ago -> 0" (a `clamp(-1, 7)` mutant reddens).
- SQL: the test resolves `private.<fn>` itself (a local copy of the latest-definition rule accepting `private.`),
  leaving the shared helper unchanged; it ignores timestamp-named migrations only after asserting none defines either
  function.
- Records: the "constant pins ... 4f-ii (OI-609)" sentences in `coach-one-rule.md`, `docs/naming_conventions.md` and
  `docs/architecture/process-invariants-detail.md` are updated.
Mutants added: the server refusal N, the routing line N, the "PRO gets N" N, the welcome line N, `c_vest`, the second
CASE, a new referral string holding "8 days", a new swap string holding "2 swaps", an `amountPaise` return's plan
swapped, a `setDate(... + 31)` site, a `clamp(-1, 7)` Dart mutant (scratch tree).

**4f-ii build measurements (2026-12-04).** First measured run of the scans: S-ref read each string whole, so the
coach manual (one template holding "referral" once) flagged five unrelated day counts; the unit is now one line of a
string, giving 12 referral hits (all 7) and 3 swap hits (1, 3, 1), pinned. Not seen by the scans: a referral number on
a line without a keyword (inviteDescription's second literal; the anchored pins cover it); `grep` found no other
swap or referral number. Polarity: `tsCodeOnly` does not keep offsets, so the reads use a new offset-preserving
`tsCommentsBlanked` (test/helpers/ts_string_lexer.dart, additive) and pin per file the ternaries / `=== price)`
returns / `*_PAISE` uses (1/0/4, 1/4/12, 0/4/10); each return also checks `originalPaise`. Three in-file mutants were
hollow on the first run (a `$1` that `replaceFirst` does not expand deleted the return instead of swapping it; a new
`+ 31` site crashed the pair reader; the second-CASE mutant hit the commented copy at migration 182 line 788): all
fixed, and a deleted return / rewritten ternary now red through the counts. Dart mutants on the real files (restored
by copy, `git status lib` clean): yearly 366 -> 4 red; `8 -`, `clamp(0, 8)`, `clamp(-1, 7)`, `proLimit = 4` -> 3 red
each; `codeApplied` +8 -> 1 red; no load failures. No value differed on the base tree. A new `fn:ai-proxy` row (the
routing line) and the six OI-609 rows are `test:` rows; OI-609 archived; ledger `docs/audit/coach-parity-l4f2.closure.yaml`.

**4f-ii round 3 folds (plan plus code, seats E and F).** F converged; E found 4 P1, all verified by the coordinator
and folded: (E-F1) `sqlFunction` finds a definition in any case, quoted or not, with block comments stripped (12
migrations use lowercase `create function`); a later lowercase quoted redefinition reddens, the same text in a block
comment does not. (E-F2) the S-ref allowed set is {signup window, grant} (it held 30 / 90 too) and both scans pin
their hits PER FILE (v1.2 said so; the build pinned totals). (E-F3) beside each value its uses are pinned: `isPro ? PRO
: FREE` per swap file, the referral `> SIGNUP_WINDOW_MS)` compare and `p_days: DAYS_GRANTED`, the SQL `+ c_window` /
`now() - c_vest` uses with exactly 4 day intervals in the body, `make_interval(days => v_days)`, the body-composition
`/ 86_400_000`. (E-F4) the plan-day pair is read whole (`if (plan === "<p>") { +A } else { +B }`) and must hold the
file's only two `.setDate(` calls; `!==` reddens. P2/P3 folded: a repo-wide rupee scan (3 hits, all in the legacy
text), a `dartStrings` scanner (escapes, `//` inside quotes), exactly two reward CASEs, a direct `tsCommentsBlanked`
test, the pair-numbers-swapped mutant, the founder alert's "(30 monthly, 365 yearly)" pinned, `redeem_referral_atomic`
stated (no literal; takes `p_days`), a naming row. The memoised readers bring the file to 39 s. Dart mutants re-run on
the folded test: yearly 366, `8 -`, `clamp(0, 8)`, `clamp(-1, 7)`, `proLimit = 4` -> 4 red each; `codeApplied` +8 -> 3 red.

**4f-ii round 4 folds (seat G, one fresh seat on the folded code).** Two P1, both read on the code first: (G-F1)
`!isPro ? PRO : FREE` matched the unanchored polarity regex; it is now `(?<![!\w.])isPro` with `isPro` counted. (G-F2)
`c_scan` (97 days) bounds which never-converted redemptions the hourly job reads at all, so a later migration shrinking
it stops a day-31 payment converting while the app says 90 days; `c_scan` is pinned to `c_window + 7`, `c_stall` to
`c_vest +` the days its alert states, and the four SQL uses are pinned with their comparison operators. P2 folded: the
window start column (`referee.created_at`), `Rs` / `INR` figures, two migrations with one number refuse. Dart mutants
re-run: 4 red each, `codeApplied` 3.

**4f-ii round 5 folds (seat H).** One P1, read on the code: (H-F1) the Rs / INR scan sat behind a `contains('₹')`
prefilter and the app writes the sign as `\u20B9`; prefilter and regex widened, mutants moved to files with no glyph.
P2/P3 folded: the c_vest mutant moves c_stall with it, the app's signup-date source and the swap `p_limit` / `isPro`
initialiser are pinned, both grant ceilings (30) must hold the largest grant or reward, a migration with no leading
number refuses. Runtime 100 s -> 12 s by memoising `stripSql` and the scans. Not pinned, by design: the `ORDER BY
s.start_date` / `OR rr.converted_at IS NOT NULL` clauses carry meaning but state no number.

**Outside read (founder-relayed, before the merge).** The price ternary check read only the arm named by the plan
literal; `plan === "monthly" ? MONTHLY_PAISE : MONTHLY_PAISE` (a yearly checkout charged the monthly price) reported
nothing, and the use count cannot tell the two names apart. Confirmed with the mutant on the unfixed code, then both
arms are checked; mutants red for create-razorpay-order and razorpay-webhook.

**4f-ii round 6 folds (seat I).** Two P1, one class (a pin closed on the left only): the swap ternary is pinned as a
whole statement (`FREE_LIMIT + 1` and `(...) * 2` stay red) and the four SQL interval uses end with a negative
lookahead for arithmetic (`c_window * 2` stays red). Rupee scan: prefilter as wide as the regex, trailing forms and the
HTML entity. Lesson for the code-review skill: for every anchored use pin, ask what is allowed to the LEFT and the RIGHT
of the match.

**4f-ii round 7 (seat J): change of mechanism.** Nine P1, one class again (rounds 3 to 6 each found one). Hand-written
use shapes are bounded by what their author imagined; extending them is the symptom-chasing the founder's rule forbids.
`kUseLines` replaces them as the closing guarantee: every comment-free line of the payment, swap, referral,
body-composition and founder-price sources that mentions a pinned number or a derived name is pinned whole, and the SQL
function bodies by an FNV fingerprint; the shape pins stay for their messages. Round 8 (seat K, 4 P1, all read on the
code): the writer of the 30-day stamp, renamed price / end-date locals, line order and `redeem_referral_atomic` /
`consume_quota` were outside the name sets; the name sets are widened, the lists are compared in order, six SQL
functions are fingerprinted. 218 pinned lines after round 9, 45 mutants (the round-7 count of 152 lines and 31 mutants was wrong), each
red with the mechanism and the first of each test silent without it. Round 9 (seat L, stopping rule stated in its brief,
2 P1): a loose leading-digits reader (`tsObjectKey`, the rupee figure) and the `const plan` lines were outside the sets;
readers made strict, sets widened. Limit: a new line naming none of the names; an alias.

**4f-ii B-pass (seats A, B, C, no P0/P1, 19 findings, `docs/reviews/l4f2-constants-bpass.md`).** Folded: a named
refusal when a pinned source is renamed or deleted (`_src`; the legacy coach text is slated for deletion by OI-552, whose
removal list now names these pins), a pin hint on every failure, `recruit` dropped from the referral keywords, the
invite-sheet mutant tightened, the migration number of `redeem_referral_atomic` corrected (182), the nested-quote limit
stated. Runtime measured: 25 s for the constants test alone (17 tests), 39 s with the registry test, against the
2-minute file timeout. The converging read is the B-pass; the record says so.

## OIs
OI-538 / OI-536 progress per piece; OI-548 closed by 4e; OI-550 closed by 4c; new OIs: remove `longest_gap_days` (OI-565, actionable) and `coach_memory.plateau_risk_score` (OI-606,
upstream_blocked until store launch: store builds parse the field).
4f inventory defects (one rule, fixed in later rows): OI-591..595, OI-597..605, OI-607, OI-608, OI-610, OI-611, OI-613,
OI-614, OI-615, OI-616 (OI-612 and OI-596 verified_clean, archived: OI-596 at the B-pass, the sync projects the program
week into the cloud column); the 4f-ii constants table OI-609 closed in 4f-ii (archived).

## Device checks (founder, after the APK)
1. A rest day: no 8 pm streak push, no 9 pm push.
2. A 20-rep push-up day after an 18-rep day: the receipt shows PR; the coach's "my push-up PR" -> 20 reps.
3. Profile rank: service days from onboarding; the coach's next-rank time = the rank chip's.
4. Reports: "Nutrition on target" N of M complete days; no target set -> "Not judged yet".
5. A free account asks the coach for an exercise's history: it answers.

### 4e-ii-a2-i normative spec, v3.1 (board row l4-2): the server states weight change as the app computes it
Round 2 (seats 40, 41) on v2: seat 41 converged (3 P2, 5 P3); seat 40 not converged (1 P0: a source pin, 40-F1;
3 P2, 4 P3). v3 folds all 16 (round-2 fold map at the end). The golden (A2) is already captured on the base:
`test/features/nutrition/weight_change_golden_test.dart`, 5 cases, green on 00c72aec3.
Round 1 (seats 38, 39) on a2 v1: not converged (38: 2 P0, 4 P1; 39: 3 P1). a2 is split (CLAUDE.md 4.12.1):
**a2-i (this spec): the rule written once per language, and the two SERVER surfaces** (getProgressSummary,
weekly-report). **a2-ii (next, its own spec): the DEVICE surfaces** (snapshot `weight_trend` + its manual text,
`_weightTrendAlert` notice AND userMessage, the nudge's row source (`TrainingHistoryAnalyzer.bodyweightTrendSignal`,
a 28-day-mean metric: move its rows onto the one weigh-in list, or state why it stays a different quantity), the
comparison screen text AND its source line (`stat_snapshot_service.dart` `weightDeltaKg` and the `X kg -> Y kg` line,
a snapshot-to-snapshot difference: state it as such or move its text; a2-i B-pass B-F1), deleting
`getWeightHistory`, registry rows for those): findings 38-F1, 38-F10 (comparison), 38-F11 (manual text), 39-F1..F7,
39-F10 belong to a2-ii and are carried there verbatim. Base: main 00c72aec3. Branch / worktree `l4e2a2-weight-change`.
Own PR, record, B-pass. Tier: L (ai-proxy tool + weekly-report EF + a Dart helper moved). Fold map at the end.

**Measured (base 00c72aec3).**
- The app's weigh-in list: `weightEntriesOf` (lib/core/utils/weight_entries.dart:21-57): a `weight_log` row or one
  carrying `weight_kg`, a NUMBER weight > 0, a non-empty String date; oldest first, same day by `updated_at_ms`,
  `created_at`, key.
- The app's change rule (Nutrition History): `weighIns` (lib/features/nutrition/services/nutrition_history_views.dart:308-319:
  length >= 10, day = first 10 chars, `parseDayKey` non-null (nutrition_history.dart:13-24), same day the last in input
  order wins, sorted by day); `weightChangeText` (:321-326: null -> '—'; `r = (w*10).round()/10`; r == 0 -> '0.0 kg';
  else sign '+' / U+2212 and `r.abs().toStringAsFixed(1)` + ' kg'); `monthlyRows.weightFor` (:419-441, a closure over
  `w` and `_monthLabel` / `_prevMonth`): inside = weigh-ins whose key's first 7 chars lie in [from, to]; none -> null;
  anchor = the last weigh-in whose key < from; no anchor: >= 2 inside -> last - first ("within <label>"), else null;
  anchor -> last - anchor, note "since <month label>" unless the anchor's month is `_prevMonth(from)`.
- Tests pinning `weightFor` today: nutrition_history_v2_test.dart:293-305 (three weigh-ins) and :309-313 (text), :279
  (no weigh-ins). Not pinned: the month-right-before null note, a year-qualified label, a folded year row, same-day
  duplicates, one inside with no anchor, a date longer than 10 chars, an unparseable date.
- getProgressSummary (supabase/functions/_shared/tools/progress/getProgressSummary.ts): the window weight read at
  :213-227 (`fetchPagesBounded`, maxPages 5, can be `truncated`), the change at :287-295 (`last - first` over >= 2 rows,
  `toFixed(2)`), `weight_logs_count` = rows (:325). The description's span `getProgressSummary.completeDays` lives in
  THREE places that must stay byte-identical: `parity_declarations.ts` (the ON text), the tool description
  (getProgressSummary.ts:~341) and the ON golden `_shared/testdata/parity_texts_on_3d_iii.json`; OFF bytes in
  `parity_text_legacy.ts:100` ("total volume lifted, weight change, average daily calories, days nutrition was
  logged") with golden `parity_texts_pre_3d_iii.json` (unchanged).
- `_shared/tools/__tests__/unit_c_read_hardening_test.ts:33-52` `failingSb` defines from/select/eq/gte/lte/in/is/
  range/order/limit/upsert/insert only (no `lt`, no `gt`) and asserts the rejection message contains "query failed".
  `fake_sb.ts` supports `lt`, `gt`, `order` desc, `limit` and `failIf`.
- weekly-report (supabase/functions/weekly-report/index.ts): `weekDates = istDatesEnding(7, now)` (:186-188),
  `sevenDaysAgoStr = weekDates[0]`, `todayStr` = last; the weight read (:305-310) is the LAST 14 `weight_logs` rows by
  date, whatever their age, `error` discarded (a failed read = `[]` = "N/A"); the line (:349-356) "+X kg over N
  entries" (`toFixed(1)`, "+0.0" possible) rendered under `**WEIGHT TREND:**` (:484-485). `serve(...)` runs at module
  scope (no seam): index_test.ts is source-grep; pure parts live in their own modules (`nutrition_block.ts`,
  `plateau_tone.ts`, `week_rows.ts`), each with a behavioral test. No test pins the old weight line.
- Cloud: `weight_logs` unique (user_id, date) (migration 082); `weight_kg numeric NOT NULL`, no check (migration 004).
- Other server readers of `weight_logs` (seat 38 F11): future-prediction (a regression forecast, not a stated change),
  restore-user-snapshot / delete-account (storage), re-engagement (comment): none states a change.

**A. One rule, written once per language.**
1. Dart: NEW `lib/core/utils/weight_change.dart` holds the rule: `weighIns` and `weightChangeText` MOVE there
   unchanged; NEW `typedef WeightChange = ({double change, String? anchorKey});` and `WeightChange?
   weightChangeOver(List<(String, double)> ins, String from, String to, {required int keyLength})` (null or a record), with exactly `weightFor`'s
   four branches (none inside -> null; no anchor and < 2 inside -> null; no anchor and >= 2 -> last - first, anchorKey
   null; anchor -> last - anchor value, anchorKey = the anchor's day). `nutrition_history_views.dart` re-exports
   `weighIns` / `weightChangeText` (existing importers unchanged: nutrition_history_v2_test.dart,
   nutrition_history_screen_test.dart, history_sections.dart, history_more.dart) and `weightFor` becomes a thin caller
   with `keyLength: 7` that keeps the label and the note (from `anchorKey`: `_monthLabel`, `_prevMonth`).
   `weighIns` calls `parseDayKey` (lib/features/nutrition/services/nutrition_history.dart:13-22, pure): it MOVES to
   NEW `lib/core/utils/day_key.dart` unchanged and `nutrition_history.dart` re-exports it (`export
   'package:icanbefitter/core/utils/day_key.dart' show parseDayKey;`), so lib/core imports no feature (41-F1); its
   other callers (history_sections, history_heatmap, history_common, nutrition_provider, nutrition_history_provider,
   tests) compile unchanged through the re-export; no test pins its file of origin (grep before the move).
2. Golden FIRST (DONE on the base; 41-F2 and 41-F6 added the folded year row with no anchor, "within Jan-Aug 2025",
   and the January row whose anchor is in December, no note): a test captures `monthlyRows(...)`'s weight fields
   (`weightChange`, label, note) over: the existing three-weigh-in case; an anchor two months back ("since <month>");
   the anchor in the month right before (null note); a year-qualified label (anchor in another year); a folded year
   row; same-day duplicates (last wins); one weigh-in inside and no anchor (null); none inside; a date longer than 10
   chars; an unparseable date (dropped). Committed as `test/features/nutrition/weight_change_golden_test.dart` with
   the expected values written in; it stays green after the refactor.
3. TS: NEW `_shared/weight_change.ts`: `weighIns(rows: {date: unknown, weight_kg: unknown}[])` (a string date whose
   first 10 chars pass `isRealCalendarDate` (`_shared/tools/iso_date.ts`) and whose length >= 10; a weight that is a
   finite NUMBER > 0 (the Dart list is filtered by `weightEntriesOf`, the server row is not); same day the last in
   input order wins; sorted by day), `weightChangeOver` (the same four branches, `keyLength`), `roundChange(x)` =
   `Math.sign(x) * Math.round(Math.abs(x) * 10) / 10` normalised so -0 is 0, and `weightChangeText(x: number | null)`
   (null -> "—", `roundChange` 0 -> "0.0 kg", else "+" / "−" + `abs.toFixed(1)` + " kg"). Imports nothing but
   `iso_date.ts`.
4. ONE fixture `_shared/testdata/weight_change_fixture.json`, read by `_shared/weight_change_test.ts` and
   `test/contracts/weight_change_rule_parity_test.dart` (the Dart test feeds its rows through `weightEntriesOf`-shaped
   maps, then `weighIns`): day keys and month keys; each of the four branches; the anchor two periods back;
   same-day duplicates; a malformed, a shorter-than-10 and a non-calendar date (`2026-02-30`) dropped; a date longer
   than 10 chars (`2026-11-25T10:00:00`) kept by its first 10; weight 0, negative, a string ("72"), null and NaN
   dropped (TS checks a finite number; the Dart side feeds the rows through `weightEntriesOf`, which drops a non-num);
   change values compared within 1e-9 (never hand-rounded), texts exactly (41-F5, 40-F7);
   `weightChangeText` and `roundChange` at +-0.05, +-0.25, -0.04 (-> 0 / "0.0 kg"), 0.0, 1.25, and a
   binary-representation case (72.45 - 72.4).
5. Stated differences (38-F7): TS `Date.UTC` maps years 0-99 to the 1900s and its regex refuses a signed part, where
   Dart `parseDayKey` accepts both; app dates are IST `YYYY-MM-DD`, so neither occurs; the fixture carries neither.

**B. The two server surfaces.**
1. getProgressSummary.
   - The window read stays. ONE anchor read joins the same `Promise.all`: `weight_logs` `select("date, weight_kg")`
     `.eq("user_id", userId).lt("date", sinceDate).gt("weight_kg", 0).order("date", { ascending: false }).limit(1)`
     (38-F5: a non-positive row is never the anchor); `if (error) throw new Error("getProgressSummary: weight anchor
     query failed")` (38-F2).
   - `const wc = weights.truncated ? null : weightChangeOver(weighIns([...anchor, ...window]), sinceDate, today, 10);
     const weight_change_kg = wc ? roundChange(wc.change) : null;` (a number, one decimal, -0 normalised; 38-F8; the
     program doc's "2 decimals" line is corrected in the same commit; 40-F3), `weight_change_text =
     weightChangeText(weight_change_kg)` ("—" for null), `weight_change_since` = `wc?.anchorKey` when set (else
     absent). A truncated window read gives null / "—" (38-F5: a cut read drops the LAST weigh-ins). Tests pin an
     exact 0 (`weight_change_kg === 0`, text "0.0 kg"). `weight_logs_count` = weigh-in DAYS inside the window (equal to rows on the server, unique per
     day; 38-F9).
   - The three new fields are declared on the `ProgressSummary` interface (literals for the words check).
   - Description: inside the `getProgressSummary.completeDays` ON span, "weight change" becomes "weight change
     (weight_change_text: the last weigh-in in the period minus the last one before it, or first to last when there
     is none, as Nutrition History computes it; weight_change_since names the earlier day: say that day when you
     quote the change; "—" means no change can be stated)"; edited in all three
     ON places; OFF bytes and golden unchanged; ON golden re-captured with `capture_on_3d_iii_golden.ts`;
     `weight_change_text`, `weight_change_since` declared `tool_field` for getProgressSummary.ts in
     `server_text_words.json` (getExerciseHistory's lift `weight_change_kg` untouched).
   - Tests: `failingSb` gains `lt` and `gt`; getProgressSummary_test.ts: anchor used (`weight_change_since`, the
     value); none (first to last); one inside + no anchor -> null; anchor-read failure throws (fake `failIf` on the
     `weight_logs` call with an `lt` filter); count = days with same-day rows; a non-positive older row is not the
     anchor (the fake honours `gt`); a second user's earlier row is never the anchor (proves `.eq`); truncated ->
     null; exact 0. The Dart pins `get_progress_summary_parallel_queries_test.dart` (>= 4 `.from(`) and the 6000 ms
     latency pin stay green. The interface comment at getProgressSummary.ts:~39 ("first, <2 logs null") is rewritten.
2. weekly-report.
   - NEW module `weekly-report/weight_block.ts` (40-F1: both reads live here, so index.ts keeps its two
     `.gte("date", sevenDaysAgoStr)` and `week_rows_test.ts`'s count pin of 2 stays true):
     - `readWeekWeights(sb, userId, from, to)` -> `{ windowRows, anchorRows, windowFailed, anchorFailed }`: window
       `weight_logs` `select("date, weight_kg").eq("user_id", userId).gte("date", from).lte("date", to)
       .order("date").order("id").limit(7)` (one row per day); anchor `.eq("user_id", userId).lt("date", from)
       .gt("weight_kg", 0).order("date", { ascending: false }).limit(1)`; each `{ data, error }` destructured, an error
       or a throw sets its `Failed` flag (never an empty list read as no weigh-in). Never throws.
     - `weeklyWeightLine({ windowRows, anchorRows, windowFailed, anchorFailed, from, to })` -> string, through
       `_shared/weight_change.ts` (40-F2, 40-F5: the window is the trailing 7 IST days, `istDatesEnding(7)`, not
       Mon-Sun; the number names its span):
       - either read failed -> "Weight change over the last 7 days: unavailable (the weigh-in read failed)";
       - no weigh-in in the window -> "Weight change over the last 7 days: no weigh-in in the last 7 days";
       - one weigh-in and no earlier one -> "Weight change over the last 7 days: one weigh-in (<kg.toFixed(1)> kg),
         none earlier to compare";
       - anchor -> "Weight change since the last weigh-in before these 7 days (<anchor day>): <weightChangeText>";
       - no anchor, >= 2 -> "Weight change over the last 7 days: <weightChangeText> (within the 7 days)".
   - index.ts: the 14-row read and the old line go; `const weekWeights = await readWeekWeights(supabase,
     targetUserId, sevenDaysAgoStr, todayStr)` (41-F7, 40-F6: the file's reads use `targetUserId`); the line under
     `**WEIGHT TREND:**` is `weeklyWeightLine({ ...weekWeights, from: sevenDaysAgoStr, to: todayStr })`.
   - Tests: `weekly-report/weight_block_test.ts` (behavioral, `fake_sb`): each line; the anchor read failing alone ->
     "unavailable", never "within"; the window read failing alone -> "unavailable"; a thrown read -> "unavailable";
     a non-positive older row is not the anchor; a second user's rows are never read (proves `.eq`); one row per day
     at most 7. index_test.ts source pins (40-F8): index.ts calls `readWeekWeights(supabase, targetUserId,` and
     `weeklyWeightLine(`, contains no `over ${weights.length} entries` and no `from("weight_logs")`;
     `week_rows_test.ts` unchanged (its pin of 2 still holds; verified by running it).

**C. Stated.**
- Window semantics: the app's only weight-change screen is monthly; a day window uses the same branches over day keys,
  the anchor being the last weigh-in BEFORE the period, any age, as the month rows do. The server returns the
  anchor's DAY (`weight_change_since`), not the app's month note.
- The server holds one row per day; the device may hold two same-day rows until the push (the last-written wins on
  the device, the pushed one on the server; equal after the push).
- `DISABLE_COACH_PARITY_TEXT_RULES` restores the description bytes only; the new fields stay in the output (38-F6).
- a2-ii carries the device surfaces (header). Until a2-ii lands, three known differences remain, all pre-existing,
  none made worse (41-F3): `PatternDetector._weightTrendAlert` states "Weight up X kg in 2 weeks" / "trending up by X
  kg in 14 days" by first-to-last over 14 days with no anchor; the snapshot `weight_trend` is the raw 90-day series
  the model computes from itself; the weekly line spans the trailing 7 days. a2-ii is the next step and moves them.

**D. Mutants.** The anchor dropped (TS and Dart `weightChangeOver`); `< from` -> `<=`; same-day dedupe removed (both);
`keyLength` ignored in `weightFor`'s call; JS half-up rounding (`Math.round(x*10)/10`); the -0 normalisation removed;
the `> 0` filter removed in TS `weighIns`; the anchor `.gt` removed; the anchor `.eq("user_id")` removed; the anchor
throw removed; the truncated -> null branch removed; the old 14-row read restored; the anchor-failed-alone branch
reading "within"; `readWeekWeights` swallowing an error as `[]`; Dart (41-F8): `weightFor`'s
`anchorKey == null` -> "within" mapping, the `am == _prevMonth(from)` note condition, `>= 2` -> `>= 1`. Each mutation
confirmed applied (`grep -c`) before its run.

**E. Pipeline.** Three plan rounds (converged at round 3, seat 42), the 4.12.8 loop, CI via `land_pr --ci-only`, B-pass (3
seats), merge, deploy `ai-proxy` and `weekly-report` from main (standing go; read `verify_jwt` from live first),
boot check. Registry: new concept `weight_change_rule` (writers: none, a rule; readers: `weightFor`, getProgressSummary,
weekly-report weight_block; `behavioral_test_path: test/contracts/weight_change_rule_parity_test.dart`;
`nutrition_history_views.dart` reader rows repointed where helpers moved). Every structured `line_range:` / `line:` cite of every diffed file (getProgressSummary.ts, weekly-report/index.ts,
nutrition_history_views.dart, nutrition_history.dart, the moved helpers) is re-mapped through the diff hunks after the
LAST edit of each commit, inline flow-map cites included, and checked by the text it points at (40-F4). Diagnose doc
new id (grep first). Docs:
ai.md (getProgressSummary fields), supabase/functions/CLAUDE.md table row, naming_conventions.

**Fold map (round 1).** 38-F2 B1; 38-F3 B2 module; 38-F4 B2 reads and lines; 38-F5 B1 `.gt` + truncated; 38-F6 B1
description + C; 38-F7 A5; 38-F8 A3 + B1 + program doc; 38-F9 B1; 38-F12 B1 tests (`.eq`) and the re-measured cites;
39-F8 A1; 39-F9 A2 + D. To a2-ii: 38-F1, 38-F10, 38-F11 (manual text), 39-F1..F7, 39-F10.

**Fold map (round 2).** 40-F1 B2 (`readWeekWeights` in the module); 40-F2 B1 description + B2 lines; 40-F3 B1 `wc`;
40-F4 E; 40-F5 B2 one-weigh-in line; 40-F6 / 41-F7 B2 `targetUserId`; 40-F7 A4 + B1 description + A1 typedef;
40-F8 B2 pins; 41-F1 A1 `day_key.dart`; 41-F2 / 41-F6 A2 (done); 41-F3 C; 41-F4 A1; 41-F5 A4; 41-F8 D.

**v3.1 addendum (round 3, seat 42: converged, 0 P0/P1; 3 P2, 7 P3, each folded here).**
- 42-F1: NaN and Infinity are NOT in the shared JSON fixture (JSON cannot hold them, and Dart `weightEntriesOf` keeps
  a NaN `num` since `NaN <= 0` is false). The TS `weighIns` drops them (finite check); a TS-only inline test pins it;
  A5 adds: the device never stores them (Hive holds JSON-able values).
- 42-F2: the Dart parity test gives every fixture row an ascending `updated_at_ms` (input order), so
  `weightEntriesOf`'s same-day order equals the TS input order; a longer-date row comes after its same-day sibling.
- 42-F3: `nutrition_history.dart` does `import` AND `export ... show parseDayKey` of `core/utils/day_key.dart`;
  `nutrition_history_views.dart` does `import` AND `export ... show weighIns, weightChangeText` of
  `core/utils/weight_change.dart`.
- 42-F4: the description span uses no double quotes and no `word.word` shape: "... say that day when you quote the
  change; a dash means no change can be stated". The two new words are fields of the `ProgressSummary` interface.
- 42-F5: `weight_logs_count` counts weigh-in days with keys in [sinceDate, today] only (never the anchor); test with an
  anchor present; mutant: count the merged list.
- 42-F6: `anchorKey` is the anchor's full stored day key (10 chars); `weightFor` takes `substring(0, 7)` of it for
  `_prevMonth` / `_monthLabel`.
- 42-F7: the "thrown read" weekly test uses a hand-rolled client whose builder rejects (fakeSb never throws).
- 42-F8: E also re-maps the prose cite at `docs/sot_registry.yaml` (~19750, "nutrition_history.dart buildNutritionDays
  129, dayStatusOf 236") and lists `lib/features/nutrition/CLAUDE.md` (it names where `parseDayKey` lives) in Docs;
  re-baseline the context budget if the gate reacts.
- 42-F9: header fixed. 42-F10: C states that an old anchor in the weekly line is deliberate (the line names its day).
- Execution mode (4.12.7, decided now): inline, one worktree (`l4e2a2-weight-change`).
- Bug history (4.1.5): related, not a recurrence: c7d4e2 (the coach's `latest_weight` onto `weightEntriesOf`, the same
  one-rule class), a9c3e2 (the size bound of `weight_trend`, relevant to a2-ii).

### 4e-ii-a2-ii normative spec, v2 (split after round 2: section A is a2-ii-b's starting spec; 0 and B-F are superseded by a2-ii-a v3.1 below) (the DEVICE weight surfaces; founder ruling (c))

v2 folds round 1 (seats 50, 51; fold map at the end). Base: main after PR 418 (a2-i). Branch / worktree
`l4e2a2ii-device-weight`. Execution: inline. Tier: L (ai_coach snapshot, a captain-manual parity text -> ai-proxy
deploy, and `lib/shared/repositories/plan_engine/training_history_analyzer.dart`, platform tier per
docs/blast_radius.yaml). Carries round-1 a2 findings 38-F1, 38-F10, 38-F11, 39-F1..F7, 39-F10 and a2-i B-pass B-F1.

**0. Shared pieces (lib/core/utils/weight_change.dart).**
- `deviceWeighIns(Map box)` = `weighIns(weightEntriesOf(box))` mapped to `(day, kg)`; reads no Hive (the caller passes
  `HiveService.instance.healthBox.toMap()`, the user-scoped wrapper; a box that cannot be read throws at the caller's
  `.toMap()`, inside each caller's existing catch: `_tryAdd`, the weight branch's try, the signal's catch).
- `roundChange(double x)` = `(x * 10).round() / 10` (half away from zero, never -0.0: it goes through an int), the
  Dart twin of the TS `roundChange`; `weightChangeText` calls it. The fixture's `text_cases[].round` is asserted on the
  Dart side too (it is today only on TS).
- `weightChangeLine(WeightChange c)` = `'${weightChangeText(c.change)} since <day>'` where `<day>` is the earlier
  weigh-in the change is measured from: `c.anchorKey`, else the first weigh-in inside the period (`weightChangeOver`
  gains `fromKey`: the anchor's key, else the first inside key; `anchorKey` is kept for Nutrition History's notes).
  The TS `weightChangeOver` gains the same `fromKey` (fixture `expected.fromKey`; the server's `weight_change_since`
  is unchanged: it still names only an anchor, a stated difference of the tool field).

**A. Snapshot `weight_trend` (ai_snapshot_builder.dart enrichContextForQuery, the weight branch).**
- Same trigger. Period: `from = istDateStr(nowWall().subtract(Duration(days: 89)))`, `to = istDateStr(nowWall())`.
  Absent when no weigh-in lies in the period (as today).
- ONE map key, keys in this order (50-F2, 51-F3): `{change, change_kg, since, entries}`.
  - `change` = `weightChangeLine` (for example "−1.4 kg since 2026-10-05"): the whole statement in the FIRST key, so
    any halving by `trimSnapshotToBudget` (keeps the first ceil(n/2) keys in insertion order) keeps it: 4 keys -> 2
    (`change`, `change_kg`), a second halving -> 1 (`change`).
  - `change_kg` = `roundChange(change)`, `since` = `fromKey`, `entries` = the in-period weigh-ins `[{date, weight_kg}]`,
    one per day, oldest first (about 3.5 KB at 90 entries, the old list's size).
  - When the rule gives no change (one weigh-in in the period, no anchor; 50-F4): the map is `{entries}` only (one key:
    a halving removes it whole). `since` is then absent, but the fixture builds three in-period weigh-ins, so every
    path the manual names resolves (50-F1, 51-F2): `weight_trend.change`, `weight_trend.entries`. Test (a) of
    server_text_snapshot_paths_test.dart also asserts `weight_trend.change` is built (the fixture cannot silently lose
    it). No `server_text_words.json` entry (nested keys are collected by `_collectKeys`).
- Manual (50-F3, 51-F7): ONE new line in `PARITY_MANUAL_NEW.whatTheAppSends` (the "## What the app sends" list; its OFF
  side is "" in parity_text_legacy.ts, so OFF bytes are unchanged): "- weight_trend (when present): quote
  weight_trend.change as written (the change in weight since the day it names, the app's own rule); never work a change
  out of weight_trend.entries; with no weight_trend.change there is no change to state." The ON golden
  `testdata/parity_texts_on_3d_iii.json` is recaptured with `capture_on_3d_iii_golden.ts`; the pair-containment and
  exactly-once rules apply; inert in weekly-report (no snapshot). An app build before this one sends a list: the model
  finds no `weight_trend.change` and states none (pre-launch: test accounts only; ai-proxy deploys after the merge).
- `_compactContext` drops `weight_trend` whole at step 3 (unchanged). Tests: the shape, an anchor of any age, within
  (since = first in-period day), one weigh-in (entries only), absent, a forced trim keeps `change` and drops `entries`,
  a double halving keeps `change`, the real `enrichContextForQuery` path with 90 entries where `weight_trend` is the
  largest field, compaction. `ai_snapshot_budget_trim_test.dart` fixture moves to the map shape (50-F7).

**B. `_weightTrendAlert` (pattern_detector.dart), notice AND userMessage (39-F1, 39-F2, 50-F5, 51-F1, 51-F4).**
- Number: `weightChangeOver(recent, today-13, today, keyLength: 10)` where `recent` = the device weigh-ins on or after
  today-27 (`kWeightAlertLookbackDays = 28`, named). So an anchor can be at most 14 days before the period; an older
  history is not an anchor, and two or more in-period weigh-ins then give first to last, as today (the DEDUP fixture
  [1,72.0],[13,70.5],[35,70.0],[45,70.0] fires +1.5 unchanged). No in-period weigh-in, or one with no recent anchor:
  no alert.
- Fires (HIGH, unchanged goals) on the ROUNDED change (`roundChange`): `lose_fat` and > 1.0, `build_muscle` and
  < -1.0 (1.04 no longer fires while saying "+1.0 kg"; stated).
- Words, both strings, through `weightChangeLine`: coachNotice "Weight <line>. Opposite of fat loss goal." /
  "... muscle building goal."; userMessage "Weight <line>. Review calories and activity." / "... You may need to eat
  more." The old "in 14 days" / "in 2 weeks" are gone. The live reader is the coach notice (`_getCoachNotices`,
  non-low, take 5); the userMessage surfaces are not mounted (seat 51 verified: `InsightCard(` and `DeepAnalysisCard(`
  are constructed nowhere; `CoachDeepAnalysisCard` reads no insight).
- Stated: an anchor up to 27 days back lets a slower trend fire (about 0.26 kg a week against about 0.5 before).
- Tests: anchor on today-14 (fires, since that day), on today-27 (fires), on today-28 (not an anchor: first to last or
  nothing), on today-13 (inside, not an anchor), two in-period plus an anchor (last minus anchor), the DEDUP test
  unchanged and green, a raw 1.04 does not fire. Mutants: the lookback 28 -> 29 and `>=` -> `>` on it; raw vs rounded.

**C. Nudge (39-F6, B-F1, 51-F5).** `TrainingHistoryAnalyzer.bodyweightTrendSignal` keeps its metric (a 28-day mean vs
the prior 28: an average comparison, not a change between two weigh-ins; low severity, never reaches the coach, no
mounted surface), on `deviceWeighIns` and IST day keys: recent = days [today-27, today], prior = [today-55, today-28],
one value per day, the plain mean over days (the old code took every `weight_*` row, a same-day pair twice, with
`DateTime.now()` instants, which for date-only strings is the same day ranges). Only caller: pattern_detector.dart
(`git grep` over lib, test, scripts, docs); no golden or sweep reads it, so plan-engine output is unchanged. Tests:
edges at -27/-28 and -55/-56, a same-day pair counted once, an unparseable date dropped.

**D. Comparison screen (38-F10, 39-F6, B-F1, 51-F6).** `progress_comparison_screen.dart`: the weight delta text through
`weightChangeText`, and `deltaSign` through `roundChange` (a -0.04 reads "0.0 kg" in the neutral colour).
`StatSnapshotDiff.weightDeltaKg` stays the snapshot-to-snapshot difference (each snapshot's weight is `latestWeightKg`
at save time; readers: the screen and stat_snapshot_service_test.dart): a different quantity, stated.
`shortDescription`'s `X kg -> Y kg` states two values, not a change: unchanged. Test: -0.04 shows "0.0 kg", neutral.

**E. Delete `NutritionRepository.getWeightHistory`** (39-F5; callers exactly the two above). The nudge test's comment
(:74) updated; a source pin: no `getWeightHistory` under lib/.

**F. Registry and docs (39-F7, 51-F5, 51-F7, 50-F7).** `weight_change_rule` readers gain the snapshot builder,
`_weightTrendAlert`, the signal and the comparison text; `weight_logs` reader row (:6292) rewritten (stale
`ai_coach_repository.dart` cite, `getWeightHistory`); `weight_entries` manifest gains the four readers;
`ai_snapshot_building` fields_read (`weight_trend.change` ...); `bodyweight_trend_nudge` row (:12525-12553);
`weekly_report_data` `reader_allow_files` note (:2295, "scans weight_* for volume/deload cues" is false);
`lib/features/ai_coach/CLAUDE.md` rows and `docs/architecture/ai-coach-detail.md:45`; naming (`deviceWeighIns`,
`roundChange`, `weightChangeLine`, `fromKey`, `kWeightAlertLookbackDays`); `weight_logs_writer_to_reader_test.dart:118-123`
(reads ai_coach_repository.dart, vacuous) repointed at the builder; context budget re-baselined if a doc grows.

**G. Mutants.** `change` not first (trim test); `since` = anchor only (within case); the lookback bound (28 -> 29,
`>=` -> `>`); raw vs rounded threshold; the alert words back to "in 14 days"; the signal back to the key prefix / a
same-day pair twice; `deltaSign` raw; getWeightHistory restored (source pin); Dart `roundChange` via `toStringAsFixed`.

**Fold map, round 1:** 50-F1/51-F2 -> 0 (`fromKey`) + A (since always with a change; fixture assertion); 50-F2/51-F3 ->
A key order with the whole line first; 50-F3 -> A manual line in `whatTheAppSends`; 50-F4 -> A no-change shape; 50-F5/
51-F1/51-F4 -> B lookback (first to last on a stale history), rounded threshold, edge tests; 50-F6 -> 0 `roundChange`;
50-F7 -> A tests + F; 51-F5 -> C windows + F rows; 51-F6 -> D; 51-F7 -> F docs + A deploy order.

**Round 2 seat 52 (on v2 section A; carried to a2-ii-b).** - F1: inferFrom (captain_manual.ts:197-198, used at :551) tells the model to infer from weight_trend: conflicts with "never work a change out of entries". Reword the inferFrom NEW side (parity_text_rules_test.ts:132 bans "(cadence, weight_trend," in ON); golden manual_new.inferFrom changes.
- F2: the fixture says "regenerate with the build script" but no script is in the tree (it is scratchpad a2_gen_fixture.py). Add fromKey to every non-null expected (anchor key else first inside, 10 chars, also for keyLength 7), assert in weight_change_test.ts:36 and the Dart parity test :66; put a generator in the tree or fix the sentence.
- F3: whatTheAppSends is a string built by [...].join("\n") ending in two "" entries (captain_manual.ts:201-215, used at :604; OFF "" parity_text_legacy.ts:37); insert the new element before the two trailing "".
- F4 P3: {change, change_kg} ~54-58 chars, under the 60 floor; fine.
Verified: fromKey callers (views:407 anchorKey only; GPS:309; weight_block:73); halving n=4->2, 2->1, 1-key removed; _compactContext drops whole; fixture resolves weight_trend.change/entries; no word-list entry; golden recapture via parity_text_rules_test.ts:151; Dart round twin.

### 4e-ii-a2-ii split, and 4e-ii-a2-ii-a normative spec, v3 (device weight surfaces without the coach snapshot)

**Split (CLAUDE.md 4.12.1, after round 2; seat 53-F5).** Rounds 1 and 2 on a2-ii v1/v2 each found material points
in both halves. a2-ii splits:
- **a2-ii-a (this spec):** the shared Dart pieces (`roundChange`, `fromKey`, `weightChangeLine`, `deviceWeighIns`)
  with the TS `fromKey` and the fixture, plus the device surfaces with no server leg: `_weightTrendAlert`, the nudge
  signal, the comparison screen, the `getWeightHistory` deletion's alert half, and the registry/doc rows. No EF
  deploy, no golden.
- **a2-ii-b (next):** the snapshot `weight_trend` map, the manual line in `whatTheAppSends`, the `inferFrom` reword
  (52-F1), the ON golden recapture, the ai-proxy deploy, and deleting `getWeightHistory` once its last caller (the
  snapshot branch) moves. v2 section A and the round-2 seat-52 findings carry there verbatim.

Base: main after PR 418. Branch / worktree `l4e2a2iia-device-weight`. Execution: inline. Tier: platform
(`lib/shared/repositories/plan_engine/training_history_analyzer.dart`, docs/blast_radius.yaml:120) plus the TS port
(`_shared/weight_change.ts`): full x2 + B-pass.

**0. Shared pieces.**
- Dart `lib/core/utils/weight_change.dart`:
  - `roundChange(double x) => (x * 10).round() / 10` (half away from zero, never -0.0: through an int);
    `weightChangeText` calls it (output unchanged).
  - `weightChangeOver` returns `({double change, String? anchorKey, String fromKey})`: `fromKey` = the anchor's key,
    else the first in-period key (ten chars, also for `keyLength` 7).
  - `weightChangeLine(WeightChange c) => '${weightChangeText(c.change)} since ${c.fromKey}'`.
  - `deviceWeighIns(Map box) => weighIns(<rows of weightEntriesOf(box) as (date, kg)>)`; reads no Hive (callers pass
    `HiveService.instance.healthBox.toMap()`, the user-scoped wrapper; a throw from `.toMap()` lands in each caller's
    existing catch: `_tryAdd`, the signal's catch).
- TS `_shared/weight_change.ts`: `WeightChange.fromKey` the same; callers (getProgressSummary, weight_block) unchanged
  (they read `change` / `anchorKey`; the server's `weight_change_since` still names only an anchor, stated).
- Fixture: a generator in the tree, `supabase/functions/_shared/testdata/capture_weight_change_fixture.ts` (Deno,
  no import of the rule: its cases carry their expected values written out, as the scratchpad generator did), writes
  `weight_change_fixture.json`; the `_comment` names it (52-F2, 53-F6). Every non-null `expected` gains `fromKey`.
  Both sides assert `fromKey`; the Dart parity test also asserts `roundChange(x) == text_cases[].round` (TS does).

**B. `_weightTrendAlert`, coachNotice AND userMessage.**
- `recent` = `deviceWeighIns` with day >= `istDateStr(nowWall().subtract(Duration(days: kWeightAlertLookbackDays - 1)))`,
  `kWeightAlertLookbackDays = 28`. Change = `weightChangeOver(recent, today-13, today, keyLength: 10)`: an anchor is at
  most 14 days before the period; with an older history two or more in-period weigh-ins give first to last, as today.
- Fires on `roundChange(change)`: `lose_fat` and > 1.0, `build_muscle` and < -1.0 (a raw 1.04 no longer fires while
  saying "+1.0 kg").
- Words: coachNotice "Weight <weightChangeLine>. Opposite of fat loss goal." / "... muscle building goal.";
  userMessage "Weight <line>. Review calories and activity." / "... You may need to eat more." ("in 14 days" /
  "in 2 weeks" are gone; no source pin greps them, seat 53 checked.) The live reader is the coach notice
  (`_getCoachNotices`, non-low, take 5); the userMessage surfaces are unmounted.
- Stated: an anchor up to 27 days back lets a slower trend fire (about 0.26 kg a week against about 0.5), and the
  nudge's dedup on the alert's outcome then hides the nudge more often (53-F7).
- Tests seed DATE-ONLY keys from `istDateStr(nowWall().subtract(Duration(days: n)))` with the test clock pinned
  (53-F3); the existing helper stays for the old cases (their margins hold, seat 53 worked them). Edges: anchor on
  today-14 (fires, "since" that day), today-27 (fires), today-28 (not an anchor), today-13 (inside), two in-period plus
  an anchor (last minus anchor), a stale anchor plus two in-period (first to last), a raw 1.04 (no alert), a
  today-27 anchor plus one weigh-in today fires and the nudge is empty (53-F7), DEDUP and GOAL COVERAGE unchanged.
  Mutants: 28 -> 29; `>=` -> `>` on the lookback; raw vs rounded; the words back to "in 14 days".

**C. Nudge signal.** `TrainingHistoryAnalyzer.bodyweightTrendSignal` keeps its metric (28-day mean vs the prior 28, an
average comparison, not a change between two weigh-ins; low severity, no mounted surface), on `deviceWeighIns` and IST
day keys: recent = days [today-27, today], prior = [today-55, today-28], one value per day, the mean over days.
Precisely what changes (53-F4): for date-only rows (every production writer: health_write_service, the restore, the
health sync) the day ranges are the old ones on an IST device; a row with a time part was placed by its instant and is
now placed by its day; a future-dated row no longer counts; the old code read only `weight_` keys, `weightEntriesOf`
reads any `weight_log` / `weight_kg` row (the one list every weight reader uses); device-local becomes IST. Only caller:
pattern_detector.dart; no golden or sweep reads it. Tests (date-only seeds): -27/-28, -55/-56, a same-day pair once, an
unparseable date dropped.

**D. Comparison screen (53-F1).** A public pure function in `progress_comparison_screen.dart` (or beside it):
`weightDeltaView(double? kg) -> ({String? text, double? sign})` = `(weightChangeText(kg), roundChange(kg))`, null
through. `_DiffLine` gets `delta` and `deltaSign` from it. Tests: -0.04 and +0.04 -> "0.0 kg", sign 0.0 (neutral);
null -> null; 1.25 -> "+1.3 kg"; a source pin that the weight line calls it and holds no `toStringAsFixed`. An exact
zero now reads "0.0 kg" (was "+0.0 kg"; stated). `weightDeltaKg` stays the snapshot-to-snapshot difference (a different
quantity, stated); `shortDescription` unchanged.

**E. `getWeightHistory`:** the alert stops calling it here; the method and the snapshot caller go in a2-ii-b. A test
pins that pattern_detector.dart does not call it.

**F. Registry and docs.** `weight_change_rule` readers += `_weightTrendAlert`, `bodyweightTrendSignal`, the comparison
view; `weight_entries` readers += the same three (manifest); `weight_logs` rows: the `getWeightHistory` reader row
(:6289-6293) notes the alert moved; the analyzer allow rows at :2295 (`weekly_report_data`) and :6314 (`weight_logs`,
"calorie cue" false) removed, the analyzer listed as a `weight_entries` reader (53-F2; run
`check_reader_manifest_complete.dart`); `bodyweight_trend_nudge` (:12525-12553) and lib/features/ai_coach/CLAUDE.md:42
+ docs/architecture/ai-coach-detail.md:45 (still "no live surface"); naming (`roundChange`, `weightChangeLine`,
`fromKey`, `deviceWeighIns`, `kWeightAlertLookbackDays`, `weightDeltaView`, the capture script; :828's "NOT the
snapshot's weight_trend (4e-ii-a2-ii)" -> "(4e-ii-a2-ii-b)"); context budget re-baselined if needed.

**Fold map, round 2 (52, 53):** 52-F1, 52-F3, 52-F4 -> a2-ii-b (snapshot/manual); 52-F2 -> 0 (generator, fromKey
asserts); 53-F1 -> D seam; 53-F2 -> F rows; 53-F3 -> B/C date-only seeds; 53-F4 -> C precise differences; 53-F5 -> the
split; 53-F6 -> 0; 53-F7 -> B stated + test.

**v3.1 fold, round 3 (seats 54, 55: both converged, no P0/P1).**
- 55-F1: the "alert hides the nudge" test seeds a prior-window row (today-40 70.0, today-27 71.0, today 72.2,
  `lose_fat`: alert +1.2, nudge eligible 71.6 - 70.0 = 1.6) so the dedup line is what empties the nudge; mutant: the
  dedup removed -> red.
- 55-F2: the clock is pinned only inside the new tests (`setTestClockTo`, `addTearDown(resetTestClock)`); the alert and
  the signal read `nowWall()`, never `DateTime.now()`.
- 55-F3: the `weight_logs` reader row (:6289-6293) is repointed to `ai_snapshot_builder.dart` `enrichContextForQuery`
  (`line_range: 1-9999`), "the one caller of getWeightHistory until a2-ii-b".
- 55-F4: threshold tests: 71.0 -> 72.0 no alert, 71.0 -> 72.1 fires, `build_muscle` -1.04 none / -1.1 fires, a
  today-28 anchor plus one weigh-in today none.
- 55-F5 + 54-F3: the capture script writes `JSON.stringify(out, null, 1)`; a Deno test runs the script's case builder in
  memory and compares it to the committed fixture (the script exports `buildFixture()` and writes only under
  `import.meta.main`).
- 55-F6: new record `docs/plan-reviews/l4e2a2iia-device-weight.md`; "the TS `fromKey` ships with no deploy (additive,
  nothing on the server reads it)" stated (also 54-F5); `deviceWeighIns` drops a non-finite weight (Dart `roundChange`
  would throw on NaN).
- 54-F1: Section D's visible changes, stated in full: +0.0 / -0.0 -> "0.0 kg"; ASCII hyphen -> U+2212 on every
  negative delta; a .x5 half case follows the app's rounding (0.15 -> 0.2). Test `weightDeltaView(-5.0)` = "−5.0 kg"
  built from a code-point escape.
- 54-F2: the source pin is scoped to the `_DiffLine(label: 'Weight', ...)` block (to the next `_DiffLine(`): it calls
  `weightDeltaView(` and holds no `toStringAsFixed`; mutant: the old inline expression restored.
- 54-F4: a direct `weightChangeLine` test (anchor, no-anchor first key, a rounded zero); mutant `anchorKey` for
  `fromKey`.
- 54-F6: stated: a date-only and a timed row of one day sort date-only first in `weightEntriesOf` (the timed row wins
  whatever the write time); production writers are date-only.

### 4e-ii-a2-ii-b normative spec, v3 (the coach snapshot's weight_trend on the one rule; getWeightHistory deleted)

Base: main after PR 421 (a2-ii-a: `roundChange`, `fromKey`, `weightChangeLine`, `deviceWeighIns`, the alert, the
signal, the comparison). Branch / worktree `l4e2a2iib-snapshot-weight`. Execution: inline. Tier: L (ai_coach
snapshot; a captain-manual parity text, so ai-proxy deploys after the merge; platform per docs/blast_radius.yaml).
Starts from v2 section A (rounds 1 and 2: seats 50, 51 on v1; seat 52 converged on A) and folds seat 52's F1-F4.

**A. Snapshot `weight_trend` (`ai_snapshot_builder.dart` `enrichContextForQuery`, the weight branch).**
- Same trigger (`weight` / `scale` / `kg` / `lost` / `gained` and a historical query) and the same try/catch.
- `final now = nowWall();` `ins = deviceWeighIns(HiveService.instance.healthBox.toMap())`; period
  `from = istDateStr(now.subtract(const Duration(days: 89)))`, `to = istDateStr(now)` (90 IST days, today included);
  `inPeriod` = the `ins` whose key lies in [from, to]. Absent (no key) when `inPeriod` is empty, as today.
- `wc = weightChangeOver(ins, from, to, keyLength: 10)` over ALL `ins` (the anchor may be of any age: Nutrition
  History's rule).
- ONE map, keys in this order: `{change, change_kg, since, entries}`:
  - `change` = `weightChangeLine(wc)` (for example "−1.4 kg since 2026-10-05"), the whole statement in the FIRST key,
    so `trimSnapshotToBudget`'s map halving (keeps the first ceil(n/2) keys) keeps it: 4 keys -> 2 (`change`,
    `change_kg`), a second halving -> 1 (`change`). Its minimum (biggestLen < 60 stops the loop) is not reached by the
    2-key map (~54-58 chars, seat 52-F4): the loop stops on it.
  - `change_kg` = `roundChange(wc.change)`; `since` = `wc.fromKey`; `entries` = `inPeriod` as `[{date, weight_kg}]`,
    one per day, oldest first.
  - No change (`wc == null`: one weigh-in in the period and no anchor): `{entries}` only.
- Visible differences from the old list (stated): one entry per day (the old list kept a same-day pair twice); a
  future-dated weigh-in is out (the old list had only a lower bound); a row with a time part is placed by its day;
  a non-finite weight is dropped; the period is 90 IST days through today (was the instant `now - 90 days`).
- `_compactContext` (ai_service.dart) drops `weight_trend` whole at step 3, unchanged; its two comments "30-day weight
  series" become "the weight change and its weigh-ins (90 days)".

**B. The manual (`_shared/captain_manual.ts`, parity texts ON only).**
- ONE new element in `PARITY_MANUAL_NEW.whatTheAppSends`, inserted BEFORE its two trailing `""` (seat 52-F3): "-
  weight_trend (when present): quote weight_trend.change as written (the change in weight since the day it names, the
  app's own rule); never work a change out of weight_trend.entries; with no weight_trend.change there is no change to
  state." OFF side unchanged (`parity_text_legacy.ts` `whatTheAppSends: ""`).
- `inferFrom` NEW (seat 52-F1): "snapshot (cadence, latest_weight, today_workout, nutrition_trend_7d, and
  weight_trend.change when present) and convert". OFF unchanged. `parity_text_rules_test.ts`'s ban on "(cadence,
  weight_trend," still holds.
- The ON golden `testdata/parity_texts_on_3d_iii.json` is recaptured with `capture_on_3d_iii_golden.ts`; the pair
  containment and exactly-once rules apply; inert in weekly-report (no snapshot). An app build before this one sends a
  list: the model finds no `weight_trend.change` and states no change (pre-launch: test accounts only).
- Deploy: ai-proxy after the merge, from a tree equal to origin/main for supabase/functions; boot check; rollback
  `--rollback ai-proxy previous`. weekly-report bundles the manual too but has no snapshot: redeploy it as well so the
  two bundles carry one manual (stated), boot-checked with an anon-key Bearer.

**C. Delete `NutritionRepository.getWeightHistory`** (its last caller is the branch above). Source pin: no
`getWeightHistory` under lib/ (the a2-ii-a pin on pattern_detector.dart widens to lib/).

**D. Tests.**
- `test/contracts/snapshot_weight_trend_test.dart` (new, behavioral, real Hive and the real `enrichContextForQuery`,
  clock pinned to a PAST instant inside each test): the shape and key order; an anchor of any age (since = the
  anchor's day, 200 days back); no anchor (since = the first in-period day); one weigh-in (entries only); none (absent);
  a future-dated row out; a same-day pair once; 90 entries plus a forced trim keeps `change` (and `change_kg`) and
  drops `entries`; a double halving keeps `change`.
- `ai_snapshot_budget_trim_test.dart`: the enriched fixture's `weight_trend` moves to the map shape; the assertion
  becomes "change survives, entries gone or shrunk".
- `server_text_snapshot_paths_test.dart`: its fixture (three in-period weigh-ins, no anchor) builds
  `weight_trend.change`; test (a) asserts it is built, so the manual's paths resolve.
- `weight_logs_writer_to_reader_test.dart:118-123` (reads ai_coach_repository.dart, vacuous) repointed at the builder:
  the weight branch calls `deviceWeighIns(` and `weightChangeLine(`.
- Deno: the golden recapture test, the pair rules.
- Mutants: `change` not first (trim test); `since` = `anchorKey` (the no-anchor case); `wc` over `inPeriod` instead of
  all `ins` (the 200-day anchor case); `<= to` dropped (the future row); the manual line removed (golden / pair
  test); `getWeightHistory` restored (pin).

**E. Registry and docs.** `weight_change_rule` readers += the snapshot builder's weight branch; `weight_entries` +=
the same; `weight_logs`: the reader row (now through `deviceWeighIns`) rewritten, `getWeightHistory` gone;
`ai_snapshot_building` notes (`weight_trend` map); lib/features/ai_coach/CLAUDE.md `ai_snapshot_building` row;
supabase/functions/CLAUDE.md `coach_server_text_snapshot_paths` / `weight_change_rule` rows if they name the list;
naming (`weight_trend` map keys); the diagnose (new id); context budget.

**v3.1 fold, round 4 (seats 56, 57: no design flaw; 57-F1 / 57-F2 P1 mechanical, 56-F1..F3 P2, the rest P3).**
- 57-F2: the weight branch's body moves to a private static helper OUTSIDE `enrichContextForQuery`,
  `_weightTrendBlock(DateTime now)` returning the map or null; the branch keeps the literal form
  `context['weight_trend'] = block;` (56-F5: `_derivedEnrichKeys` reads `context['<key>'] =`). The method body then
  shrinks, so `ai_snapshot_budget_trim_test.dart`'s 6000-char window (the return measured at 5025) keeps its margin;
  the margin is measured again after the edit and written in the diagnose.
- 57-F1: section E adds "recompute every structured `line_range` / `line` that cites ai_snapshot_builder.dart,
  nutrition_repository.dart or ai_service.dart from the merge's main parent through the diff hunks (anchored on the
  method), then run check_sot_registry_parity.dart" (getWeightHistory's deletion moves getHydrationDeficitStreak and
  getCaloriesForDate up ~31 lines; the builder's rows after the branch move).
- 57-F3: the manual sentence is scoped to the snapshot: "- weight_trend (when present): quote weight_trend.change as
  written (the change in weight since the day it names, the app's own rule); never work a change out of
  weight_trend.entries; when weight_trend has no change, the snapshot states no weight change (getProgressSummary's
  weight_change_text gives one for a period)." weekly-report is redeployed too (one manual in both bundles; the line is
  about the snapshot, which it has none of), boot-checked.
- 57-F4: the golden recapture's diff must touch only `manual_new.inferFrom` and `manual_new.whatTheAppSends`
  (`git diff` read before commit).
- 57-F5: weight_logs_writer_to_reader_test.dart's header (:14) and its setUpAll source load move to the builder with
  :118-123; the registry row's `behavioral_test_path` is the new snapshot test (the pin is presence only);
  supabase/functions/CLAUDE.md's `weight_change_rule` row names the snapshot reader.
- 56-F1: the real-builder trim assertion is strict (a Map with `change` and `change_kg`, no `entries` key); the double
  halving is a synthetic `trimSnapshotToBudget` call on a hand-built map with a long `change` value (the real 2-key map
  is 52-58 chars, under the loop's 60 floor, so the loop never halves it); "54-58" corrected to 52-58.
- 56-F2: a boundary test (today-89 in `entries`; a weigh-in on today-90 is the anchor: `since` = that day, absent from
  `entries`) and an IST test (clock at 20:00 UTC = 01:30 IST next day: `from` / `to` are IST days). Mutants 89 -> 90,
  89 -> 88, `istDateStr` -> a UTC date.
- 56-F3: the real-builder forced trim pads with KEEP keys (or several non-keep keys each under 3.5 KB) so
  `weight_trend` is the field halved; it asserts `entries` absent and `change` present. That test is the one that
  catches "change not first". The budget_trim fixture keeps a 250-entry `entries` list and asserts
  `wt is Map && wt['change'] != null && !wt.containsKey('entries')`.
- 56-F4: the same-day pair is seeded with two direct `healthBox.put` rows (`type: 'weight_log'`) on one date under
  different keys (`logWeight` keys by IST day); the future row and the 200-day anchor go through `logWeight`; harness
  `setUpHiveForTests` + `setTestClockTo` (as device_pr_rule_coach_readers_behavioral_test.dart).

**v3.2 fold, round 5 (seat 58: converged, no P0/P1; 58-F1 / 58-F2 P2, 58-F3 / 58-F4 P3).**
- 58-F1: the real-builder forced trim pads ONLY with keep keys (`profile`, `progress`, `today_workout`,
  `subscription` are in `trimKeepKeys`); the non-keep alternative is dropped. Before the trim call the test asserts the
  encoded total exceeds 9500 and that `weight_trend` is the largest non-keep key.
- 58-F2: the IST test builds the clock with `DateTime.utc(y, m, d, 20)` (a local `DateTime` under TZ=Asia/Kolkata is
  14:30 UTC, the same IST day) and pre-asserts that `istDateStr(nowWall())` differs from the UTC date.
- 58-F3: seeds through `logWeight` pass `utcDateOfIstDateStr(day)` so the key is that IST day on any host.
- 58-F4: no change; the trim pin's window starts at `enrichContextForQuery(`, so the helper's placement does not
  move it; the margin is measured after the edit and written in the diagnose.


### 4e-ii-b normative spec, v1 (board row l4-2): the coach's adherence, as the app computes it
Base main `7b6c9906f` (4e-ii-a2-ii-b merged). Branch / worktree `l4e2b-adherence`. Defect E5 (first half).

**Measured (tree = 7b6c9906f).**
- App (the one adherence rule): `WorkoutRepository.getWorkoutAdherence({days})` (`workout_repository.dart:1088-1100`)
  over `_eligibleDaysBack(days, includeTodayIfCompleted: true)` (`:270-292`): IST days `today-days .. today-1`, plus
  today only when its kind is `completed`; each day's row is `getScheduleForDate` (the strip's read: a `completed` row
  completed on an earlier IST day reads `planned`, a `moved` / `dropped` row reads absent), classified by
  `classifyScheduleDay` (`lib/core/utils/schedule_day_eligibility.dart:41-51`: null, type `rest` / `off`
  (`isTrainingDayType`), status `rest` / `moved` / `dropped`, reason `pre_onboarding`, or a not-completed `logged` row
  = excluded; status `completed` = completed; else pending); a day before the anchor key `_earliestUserAnchorKey`
  (`:236-257`: the smaller of the IST date of `profile.onboarding_completed_at` (`DateTime.tryParse`) and the earliest
  `wlog_` `date`, first 10 chars when it matches `^\d{4}-\d{2}-\d{2}`) is dropped; `planned` = days kept, `completed`
  = kept days of kind completed, `rate_percent` = `completed * 100 ~/ planned`, OMITTED when planned is 0.
- Server: `getProgressSummary.ts` reads `scheduled_workouts` (a push-only copy with no cloud delete, CLAUDE.md
  `server_push_day_rules`) for the period, planned = distinct dated rows whose status is not in `NON_WORKOUT_STATUSES`
  (null status dropped; type, reason and the strip's demotion not read; today counted planned before it is done),
  `workouts_completed` = distinct days with a live logged exercise (`liveSummaryRows`, scheduled or not),
  `adherence_pct = round(completed / planned * 100)`, `0` when planned is 0. So it can exceed 100, it counts rest-type
  and pre-onboarding rows, it never sees the week rows the app restores, and "0 %" stands for "nothing planned".
- Existing server pieces: `_shared/strip_day.ts` `rowAsShown` (= `getScheduleForDate`, with `dartTryParseIstDate`, a
  port of Dart `DateTime.tryParse`), `_shared/schedule_completion.ts` `loadCompletionInputs` (the week rows over
  `[today - weeks*7, today]` through `schedule_day_rows` plus `schedule_day_bounds`; never throws; `failedUsers`
  includes a user whose box a size bound skipped). Cloud: `workout_logs.date` is a NOT NULL `date` (live
  `information_schema`, 2026-12-04), pushed from `wlog_<date>.date` and restored to `wlog_<date>` (`sync_workout.dart`
  push `:131-190`, restore `:1010-1050`, every row created since 2020-01-01); `user_profile.onboarding_completed_at`
  is a nullable `timestamptz`. Readers of the three fields: the model only (the tool's output and description); the
  `workouts_planned` / `workouts_completed` in `lib/` are the weekly-streak row's own columns (a different concept).

**Spec.**
- **A. `_shared/adherence.ts` (new, pure):** `classifyScheduleDay(row)` (port of the Dart table, `isTrainingDayType`
  = type not `rest` / `off`, so a null type is training) and `workoutAdherence(rows, anchorKey, fromIST, todayIST)`:
  for each IST date `fromIST .. todayIST`, `rowAsShown(rows.get(d), d)` then the class; today kept only when
  `completed`; a date `< anchorKey` dropped; returns `{planned, completed, ratePercent?}` with
  `ratePercent = Math.floor(completed * 100 / planned)` only when planned > 0 (integer division of non-negative
  integers). `anchorKeyOf(onboardingCompletedAt, earliestLogDate)`: the smaller of `dartTryParseIstDate(onboarding)`
  and the first 10 chars of the log date when it matches the shape; null when neither.
- **B. The window:** the tool's own period, `dates = istDatesEnding(periodDays)` (`fromIST = dates[0]`, today last),
  i.e. the app's `getWorkoutAdherence(days: periodDays - 1)`. Stated: the snapshot's `getWorkoutAdherence(days: 90)`
  is a different window and is not compared.
- **C. Reads in `getProgressSummary`:** the `scheduled_workouts` read is removed. Added to the one `Promise.all`:
  `loadCompletionInputs(sb, [userId], today, Math.ceil(periodDays / 7))` (rows cover the period; never throws) and
  the earliest log `sb.from("workout_logs").select("date").eq("user_id", userId).order("date", { ascending: true })
  .limit(1)`; the existing `user_profile` read selects `target_history, onboarding_completed_at`. Adherence is
  UNAVAILABLE (no number, never 0) when the schedule read failed or the user is in `failedUsers`, the profile read
  failed, or the earliest-log read failed: `adherence_unavailable: true`, and `workouts_planned`,
  `workouts_completed`, `adherence_pct` are `null`. The rest of the summary stands (as `volume_unavailable`).
- **D. Output:** `workouts_planned` = planned, `workouts_completed` = completed planned days (the app's `completed`),
  `adherence_pct` = `ratePercent`, ABSENT (key omitted) when planned is 0 and the read succeeded; new
  `workout_days_logged` = the old `workouts_completed` (days with a live logged exercise, scheduled or not), so the
  number the model could quote before is still there under its own name.
- **E. Description (parity pair, `_shared/parity_declarations.ts` ON / `parity_text_legacy.ts` OFF):** "workouts
  completed/planned with adherence %" becomes: "planned training days in the period and how many were completed, with
  adherence_pct (the app's own count: rest days, moved or dropped days, days before the user joined, and today until
  it is done are not counted; no adherence_pct means nothing was planned, never 0 %; adherence_unavailable means it
  could not be read, so say so), and workout_days_logged (days the user logged any workout, planned or not)". The
  OFF text is today's; the ON golden is recaptured (`capture_on_3d_iii_golden.ts`, diff touches only the
  getProgressSummary description entry).
- **F. Fixture both sides:** `_shared/testdata/adherence_fixture.json` written by an in-tree generator
  (`capture_adherence_fixture.ts`, a Deno test checks file = generator); cases: planned 0 (no key), a floor boundary
  (2 of 3 -> 66), today pending (dropped) and today completed (kept), a completed-early row on a later date (reads
  planned, pending), a moved and a dropped row, a rest-type row, an `off`-type row, a `pre_onboarding` row, a
  not-completed and a completed `logged` row, a null type, an anchor from a log before onboarding, an anchor from
  onboarding, no anchor, a malformed onboarding stamp. Dart parity test `test/contracts/server_adherence_parity_test.dart`
  runs the APP's `getWorkoutAdherence` under `setUpHiveForTests` + `setTestClockTo` (rows seeded as `schedule_<date>`
  through the writer where it can be, `wlog_` and `profile` as stored) and the TS port over the same cases.
- **G. Tests:** `getProgressSummary_test.ts` (the existing adherence test moves to week rows through the `rpc` fake;
  unavailable for each failed read; a key absent at planned 0; `workout_days_logged`); `unit_c_read_hardening_test.ts`
  (the read list loses `scheduled_workouts`, gains `workout_logs`); `get_progress_summary_*` Dart pins re-read; a
  source pin that no tool reads `scheduled_workouts` for adherence.
- **H. Records:** registry concept `server_adherence_rule` (writer: the app's week rows and `wlog_` / profile; readers:
  `getProgressSummary`; behavioral test the parity test); supabase/functions/CLAUDE.md row; naming; diagnose (new id);
  the diagnose `a2e9b7` "## Live" section (ai-proxy v130, weekly-report v53, boot check) in the first commit.
- **I0. Dead code:** `_shared/workout_statuses.ts` (`NON_WORKOUT_STATUSES`) and `workout_statuses_test.ts` are deleted
  (`getProgressSummary` is the only importer). Stated: a `skipped` status (which the server excluded) is, by the app's
  rule, a planned day not done (pending); the app's writer does not write `skipped` (checked at build by grep).
- **I. Deploy:** ai-proxy (the tool lives there) from a tree equal to origin/main; smoke. weekly-report does not
  import the tool (checked at build).
- **Mutants:** floor -> round; today kept when pending; anchor ignored; anchor `<=`; `rowAsShown` bypassed (raw row);
  `off` not excluded; `pre_onboarding` not excluded; a not-completed `logged` counted; rate emitted at planned 0;
  failed schedule read giving numbers; failedUsers ignored; window `periodDays` instead of `periodDays - 1`.

**Out of scope:** the snapshot's `workout_adherence` key (it already calls the app's function); other server readers of
`scheduled_workouts` (4f inventories them).

**v1.1 fold, round 1 (seat 59: converged, P2/P3; seat 60: not converged, 60-F1..F4 P1).** Each point verified against
the code before folding.
- **60-F2 (P1) a bounded read:** the adherence reads (`loadCompletionInputs` and the earliest-log read) run inside
  `withDeadline` (imported from `getPromotionStatus.ts`, which exports it; it clears its own timer), soft budget
  `ADHERENCE_READ_DEADLINE_MS = 3500` inside the tool's 6000 ms, fallback = unavailable; `loadCompletionInputs(...,
  { retryDelayMs: 300 })` as `getPromotionStatus` does. A seam `ToolContext.softDeadlineMs.adherence` (types.ts) and
  the retry delay from the ctx let tests run fast. The adherence promise starts with the others (it is one entry of the
  `Promise.all`, its own failure never rejects it). A test: a hung schedule rpc (`"hang"`) returns the rest of the
  summary with `adherence_unavailable` inside the budget; the existing Unit C throw tests must leave no timer behind
  (the loader's retry timer: pass `retryDelayMs: 0` through the seam in tests, as getPromotionStatus_test does).
  Sequential RPCs on the normal path: rows (slices of 70 days, <= 4 in flight: 1 wave for <= 280 days, 2 for 365) plus
  their empty-page calls, then bounds: 3 to 5 round trips.
- **60-F8 / 59-F4 unavailable rule:** unavailable when the loader's user is in `failedUsers` OR absent from `bounds`
  (as future-prediction/adherence.ts:27-30), or the profile read has `.error` set, or the earliest-log read has
  `.error` set, or the deadline fired. A profile read with no row and no error = no onboarding anchor (not a failure);
  no log row = no log anchor; a user present in `bounds` with no rows = planned 0 (key absent).
- **60-F3 (P1) the test file:** `getProgressSummary_test.ts` gets a default `rpc` answering `schedule_day_rows` and
  `schedule_day_bounds` with empty pages (a wrapper `sbWith(...)`), and a seam that makes retries 0 ms; the ten
  old-meaning `workouts_completed` assertions (lines 71, 80, 90, 161, 234, 299, 368, 383, 404, 470) become
  `workout_days_logged`; the table-list test (:121-137) drops `scheduled_workouts`, adds `workout_logs`, and checks the
  two rpc names in `rpcCalls`; the failTables user_profile test now also expects `adherence_unavailable`. G's
  "unit_c_read_hardening_test.ts read list" was wrong (it has none): that file's throw tests are only re-run.
- **60-F1 (P1) the Dart math pin:** `test/contracts/get_progress_summary_math_test.dart` ("planned-workouts filter
  excludes rest days") is REPOINTED: it pins that the tool takes adherence from `workoutAdherence(` and has no
  `from("scheduled_workouts")`, and no longer reads the deleted `workout_statuses.ts`.
- **60-F4 (P1) the word list:** `_shared/testdata/server_text_words.json` loses its stale `scheduled_workouts` entry
  and gains `tool_field` entries (file getProgressSummary.ts) for each new snake_case word of the description that is
  not a snapshot key (`adherence_pct`, `adherence_unavailable`, `workout_days_logged`, and any other the check names);
  `onboarding_completed_at` gets none (a snapshot key).
- **60-F5 parity pair:** a NEW entry `getProgressSummary.adherence` in `parity_declarations.ts` (ON) with its OFF row in
  `PARITY_TOOL_OLD` (`parity_text_legacy.ts`) = exactly "workouts completed/planned with adherence %"; its `new` does
  not overlap `getProgressSummary.completeDays`; `parity_text_rules_test.ts`'s count 21 -> 22 (and its comment). OFF
  restores the text only: `workouts_completed` changes meaning and `workout_days_logged` exists in both modes (stated).
- **60-F6 deploy list:** taken from `deno info` per function at build. Expected: ai-proxy (behaviour), ai-media-proxy
  and weekly-report (bundle bytes only: both import `parity_text_legacy.ts`); each `deno check`, smoke, and a boot check
  for the two `verify_jwt=true` ones. Live versions recorded.
- **60-F9 records:** `docs/sot_registry.yaml` entries citing getProgressSummary.ts by line (e.g. :19968, :20214) are
  recomputed from the diff hunks in the same commit; naming rows for `workout_days_logged`, `adherence_unavailable`,
  `adherence.ts`, `server_adherence_rule`.
- **60-F10 parallel pin:** `get_progress_summary_parallel_queries_test.dart` also asserts the main `Promise.all`
  destructure carries the adherence read (and the Deno hung-rpc test proves it runs in parallel).
- **60-F11:** `truncated` loses the `sched.truncated` term (the loader has no truncation: a call cap fails it, which is
  unavailable); a test.
- **59-F1 fixture cases added to F:** a day equal to the anchor (kept) and one before it (dropped); `completed` rows
  with type `rest` / `off`, with reason `pre_onboarding`, with status... (a terminal status cannot be `completed` at
  once: `moved` / `dropped` rows read absent); a completed `logged` row (counted); a `completed` row with null
  `completed_at` (kept), completed the same IST day (kept), completed an earlier IST day (pending), an unparseable
  `completed_at` (kept); status `skipped`, an unknown status and a null status on a training type (pending); an absent
  type key (as null); a `custom_template` row; today moved / dropped / completed early for a later day (dropped);
  a row on `fromIST` (counted) and one the day before (ignored); window sizes 7 and 8. Mutants added: the reason check
  after the completed check, a not-completed `logged` row counted.
- **59-F2 onboarding stamps:** the fixture carries `...Z` (the app's writer) and `...+00:00` with fractional seconds
  (supabase-js), one whose UTC date differs from its IST date (`2026-05-01T19:00:00Z` = IST 05-02; catches a
  `slice(0, 10)` mutant), and a zone-less stamp (stated: the app reads it as device-local, the server as IST wall
  time, as strip_day.ts states; the Dart test runs with TZ=Asia/Kolkata).
- **59-F3 / 59-F5 / 60-F12 stated divergences (diagnose + CLAUDE.md row):** the adherence port inherits
  schedule_completion.ts's (rows of unlisted weeks still on a phone count there, not here; an impossible date key; a
  manifest over 260 entries is unreadable here); a `wlog_` row not yet pushed counts in the app's anchor, not the
  server's (no writer deletes a `wlog_` row, local or cloud: grep at build, and sync_workout.dart:2192 deletes template
  keys, not `wlog_`). weekly-report's own `adherencePct` is 4f.
- **59-F6 / 60-F7 `skipped`:** "a writer exists (`markSkipped`, workout_schedule_write_service.dart:101) with no caller
  in lib or test; legacy rows may carry it; by the app's rule such a day is pending (the old server excluded it): a
  deliberate change".
- **59-F7:** G also re-reads `derive_only_tool_surface_test.dart`, `registry_completion_tile_test.ts` and the
  parity goldens; the source pin "no tool reads `scheduled_workouts` for adherence" scans `_shared/tools/**`. The
  `information_schema` date is the IST date of the read (2026-12-04 02:3x IST), kept.
- **59-F8:** the value-semantics sweep is recorded (grep of `test/` and `supabase/functions/` for the three keys: only
  getProgressSummary.ts and its test; `lib/` hits are the weekly-streak row's columns).

**v1.2 fold, round 2 (seat 61: not converged, 61-F1 / 61-F2 P1; seat 62: not converged, 62-F1 P0 mechanical).** Each
point verified against the code before folding.
- **61-F1 / 61-F2 (P1) what the week row does not know yet:** the week rows are pushed only with a plan push, so a
  completion, a move or a template delete made since then is not in them (schedule_vetoes.ts header; 4a's Hermes folds
  H-1 / H-2). The adherence read therefore adds ONE `loadDayVetoes(sb, [{ userId, dates, templateIds }], { label:
  "getProgressSummary", retryDelayMs })` inside the same deadline, AFTER the rows arrive (it needs them):
  - `dates` = the window days whose week row reads due (`classifyScheduleDay(rowAsShown(row, d)) === "pending"`) plus
    today (bounded by the planned days, so the `.in("scheduled_date", ...)` list stays short: at most ~200 dates in a
    365-day window of a 4-day plan, about 2.6 KB of URL);
  - `templateIds` = every window row's `template_id`.
  - Per day, BEFORE `rowAsShown` / classify, a pure `overlayVetoes(row, d, v, userId)` in `adherence.ts`:
    `isGhostDay` -> no row (the app drops it at restore, `sync_sched_weeks.dart:188-199`); else `completedInCloud(v, u,
    d)` -> the row with `status: "completed"`, `completed_at: null` (a row absent from the week rows becomes
    `{type: null, status: "completed", ...nulls}`, a training day: the app's local row exists and is completed); else
    when every cloud status of the pair is `rest`, `moved` or `dropped` -> that status (excluded); else the week row.
  - A veto read that failed (the user in `v.failedUsers`) or threw = adherence unavailable.
  - Stated: a PAST day that was added (no week row) and completed since the last plan push, and is not asked because
    its week row is absent, counts in the app and not here until the next plan push (only today is asked without a row);
    a `skipped` status in the cloud leaves the week row's reading (both pending).
  - Fixture/test cases: today completed in the cloud while the week row reads planned (counted completed); today
    completed with no week row (counted); a ghost template day (not counted) and a live template day (counted); a day
    moved in the cloud (not counted); mixed cloud statuses (week row kept).
- **62-F1 (P0) the word list:** BOTH `scheduled_date` and `scheduled_workouts` entries go (their last scanned literal
  is in the removed read; `schedule_vetoes.ts` is not scanned). Before commit, every entry whose last literal use was
  in a removed line is listed and removed (re-run of test (c)).
- **62-F2 / 62-F3 no timer outlives the handler:** the adherence promise is started BEFORE the main `Promise.all` and
  is NOT one of its entries; the handler does `try { [...] = await Promise.all(...) } catch (e) { await adherenceP;
  throw e }` and on success `await adherenceP`. The promise resolves within its deadline and every timer inside it is
  cleared (`withDeadline` clears its own; the loader's and the veto read's retry delays come from the ctx and are 0 in
  tests). `unit_c_read_hardening_test.ts` needs no edit by this mechanism (it is re-run and must pass with no leak).
- **62-F4 seam fields:** `ToolContext.softDeadlineMs` gains `adherence?: number`; a new `ToolContext.readRetryDelayMs?:
  number` (default 300 in the tool) feeds both retry delays; `getProgressSummary_test.ts`'s `sbWith` sets both to small
  values and its default rpc answers `schedule_day_rows` with `[]` for EVERY call (any `p_offset`) and
  `schedule_day_bounds` with `[]`.
- **62-F5:** the adherence thunk wraps the earliest-log read in try/catch; a throw or `.error` = unavailable.
- **62-F6:** the ON golden gains ONE new `tool_texts` key (`getProgressSummary.adherence`); no other entry changes; the
  description holds the entry's `new` exactly once and its OFF text exactly once in OFF mode.
- **62-F7 budget:** `ADHERENCE_READ_DEADLINE_MS = 4500` (inside the 6000 ms cap; the main reads run in parallel with
  it, and its rows + vetoes are 4 to 6 round trips); an unavailable answer on a slow cold read is accepted and is the
  safe direction (the description tells the model to say it could not be read).
- **61-F3:** the "absent from bounds" clause stays as a guard; no test expects it to fire through the loader.
- **61-F4 more fixture cases:** a `logged` row completed early (demoted, then excluded as a not-completed `logged`); a
  training-type row with status `rest`; a completed day before the anchor (neither planned nor completed); a
  `completed_at` across the UTC/IST boundary (`T17:00:00Z` = 22:30 IST same day, `T19:00:00Z` = next IST day); an empty
  string type / status. Mutants added: classify before `rowAsShown` (demotion skipped), a completed day before the anchor
  counted, ghost not dropped, the cloud completion ignored.
- **61-F5:** `getProgressSummary` keeps the real clock (`istDatesEnding`); the Deno adherence tests build dates from the
  real IST today (stated).
- **61-F6:** a `wlog_` row with an empty `workout_name` or `date` is not pushed (`sync_workout.dart:116-139`) but counts
  in the app's anchor: stated with the not-yet-pushed divergence. An account reset clears the local box
  (`user_repository.dart:1271`); the cloud rows are the delete-account path's (checked at build).
- **62-F8:** the b8def0 diagnose and the coach-history-correctness mutants/closure files name the deleted
  `workout_statuses_test.ts`: noted in the new diagnose (history files are not rewritten). `withDeadline` moves to
  `_shared/with_deadline.ts` (getPromotionStatus imports it from there; its own export kept as a re-export) so one tool
  does not import another.

**v1.3 fold, round 3 (seat 63: not converged, 63-F1 P1; seat 64: not converged, 64-F1 P1, the same defect).** Each
point verified against the code before folding (`schedule_vetoes.ts:111` selects `user_id, scheduled_date, status`
only; `strip_day.ts` `rowAsShown` demotes a completed row by its `completed_at`; migration 149:233 keeps a cloud
`completed` row completed; no app path un-completes a day: `grep -rniE "uncomplete|revertComplet|markPlanned|undoComplet"
lib` finds nothing).
- **63-F1 / 64-F1 (P1) the overlay must not un-demote a day completed early.** v1.2's "the row with status completed,
  completed_at null" is REPLACED:
  - `loadDayVetoes` gains an option `withCompletedAt?: boolean` (default false: the existing select string, pinned by
    `schedule_vetoes_test.ts:95`, and every existing caller stay byte-identical). With it, the select is
    `user_id, scheduled_date, status, completed_at` and `DayVetoes` gains `completedAts: Map<pair, Array<string | null>>`
    (the same pairs as `statuses`; absent without the option).
  - `overlayVetoes(row, d, v, userId)`, applied only to the asked days (week row pending after `rowAsShown`, or today):
    1. when `completedInCloud(v, userId, d)` AND the week row's own status is not `completed`: the row becomes the week
       row (or, absent, `{type: null, status: null, completed_at: null, reason: null, template_id: null}`) with
       `status: "completed"` and `completed_at` = the FIRST cloud `completed_at` of the pair whose
       `dartTryParseIstDate` is a day before `d` (so `rowAsShown` demotes it: pending, the quieter reading), else
       `null` (completed). When the week row's own status is `completed`, the week row is kept (and `rowAsShown`
       demotes it as before);
    2. else when every cloud status of the pair is `rest`, `moved` or `dropped`: the week row with that status (the
       first one; excluded);
    3. else the week row.
  - Stated residual: a cloud row stays `completed` once completed (migration 149); the app has no un-complete path, so
    this cannot read louder than the app today. A new un-complete path in the app would have to clear the cloud row.
  - Cases (fixture + Deno): a past day, week row planned, cloud completed with `completed_at` on an earlier IST day
    (pending); the same with `completed_at` on the same IST day (completed); week row completed early AND cloud
    completed early (pending); today, cloud completed early for today (dropped); cloud completed, `completed_at` null
    (completed); two cloud rows, one demoting (pending). Mutants: overlay forces `completed_at: null`; the week-row
    `completed` exception removed; the first non-demoting stamp taken instead of the demoting one.
- **63-F2 (P2) the ghost drop is REMOVED from the overlay.** The app's local clean-up (`TemplateService.cleanSyncTemplateSchedule`,
  `lib/core/services/template_service.dart` `cleanSyncTemplateSchedule`) touches today on only, `custom_template` rows only, and skips `completed` / `moved`;
  past ghost days stay in the box and count as missed. Today not completed is dropped anyway and today completed is kept
  by the app, so on the deleting device a ghost overlay has no effect in this window. The adherence read passes no
  `templateIds` (no `workout_templates` read). Stated: a device that RESTORED after the delete drops the ghost rows at
  restore (`sync_sched_weeks.dart:188-199`), so its app counts fewer missed days than the server (the server's rate is
  the lower one, never louder). Case: a past planned day on a deleted template (counted, pending).
- **63-F3 (P2) the week count is pinned:** a span-honouring `schedule_day_rows` fake (answers only rows whose day is in
  `[p_from, p_to]`), a completed row exactly on `dates[0]`, `periodDays` 7, 8, 9, 30 and 365 (each counts it). Mutant:
  `Math.floor(periodDays / 7)` (30 and 9 redden).
- **63-F4 (P2) the whole adherence thunk is one `try { ... } catch { return UNAVAILABLE }`** (the reads, the overlay,
  `anchorKeyOf`, `workoutAdherence`), and the promise also carries `.catch(() => UNAVAILABLE)` so it can never reject
  while unawaited. Test: a rows answer that makes the pure step throw (a row whose `type` is an object) gives
  `adherence_unavailable` and the rest of the summary.
- **64-F3 (P2) a cancelled flag:** the thunk holds `let cancelled = false`, set when the deadline fires; it is checked
  before the earliest-log / veto read starts and before returning. The loader's and the veto read's own retry sleeps use
  `ctx.readRetryDelayMs` (0 in tests). Test: a rows rpc that answers after the deadline (a delayed promise, not a hang)
  gives `adherence_unavailable` and NO veto read starts (the fake's call log has no `scheduled_workouts` read), and the
  Deno test ends with no pending timer or op.
- **63-F5 / 64-F4 (P3) the real bound:** the asked dates are at most `periodDays` (365 at most, about 4.4 KB in the
  `.in("scheduled_date", ...)` list); no template ids now. A test asks 365 pending days and checks one request.
- **63-F6 (P3):** `getProgressSummary` passes `ctx.now` to `istDatesEnding`, the loader and the window (`types.ts:25`;
  absent = the real clock); the Deno adherence tests set `now` (supersedes 61-F5).
- **63-F7 (P3) the overlay in the Dart parity test:** overlay cases carry the APP's local row (completed, completed
  early, moved, rest) on the Dart side and, on the TS side, a stale `planned` week row plus the matching cloud statuses
  and `completed_at`s; the expected counts are equal.
- **63-F8 (P3):** stated in the diagnose: the loader always reads `schedule_day_bounds`, which adherence does not use;
  a bounds failure makes adherence unavailable (quieter), accepted.
- **64-F2 (P2):** 60-F10 is SUPERSEDED: the parallel pin asserts the source declares `adherenceP` before
  `await Promise.all(`, awaits it on the success path and in the `catch`, and the hung-rpc Deno test proves it runs in
  parallel.
- **64-F5 (P3):** one wave of row slices holds to `periodDays` 273 (not 280); the budget is unaffected.
- **64-F6 (P3):** v1's I ("ai-proxy only") is SUPERSEDED by 60-F6 (ai-proxy, ai-media-proxy, weekly-report).

**v1.4 fold, round 4 (seat 65: converged, P2/P3; seat 66: converged, P2/P3).** Each point checked against the code
before folding; no design change.
- **66-F3 (P2):** overlay rule 0: a week row whose own status is `moved` / `dropped` is kept (never turned into a
  completion by a cloud `completed`); a Deno case and a mutant.
- **66-F2 / 65-F2 (P2) two guards:** the reads promise (try/catch + `.catch` -> null; no ordinary input reaches its
  outer catch: the loader passes every field through `text()` and never throws, `loadDayVetoes` never throws) and the
  handler's fold (anchor + `workoutAdherence`, its own try/catch -> unavailable). Tests: an rpc that throws
  synchronously (unavailable). 63-F4's "a row whose type is an object" is dropped (unreachable).
- **66-F1 (P2) deploy list:** `schedule_vetoes.ts` changes the bytes of morning-alert, streak-guardian,
  workout-window-closing and evaluate-rank-promotions (via `streak_fresh_read.ts`) too; their path is byte-identical
  without the option. Decision: redeploy every bundle `deno info` shows importing a changed file (ai-proxy,
  ai-media-proxy, weekly-report and those four), each `deno check`ed, smoked, and boot-checked where `verify_jwt=true`,
  so the deployed code equals main.
- **66-F4 (P2):** one `scheduled_workouts` row per user and day (migration 013 UNIQUE); the several-rows and
  first-demoting-stamp cases are pure-function tests only (stated).
- **65-F1 (P2) stated:** the completing device's ms-only stamp is not demoted by the app; the server (and a restored
  device) reads such a day due. The Dart parity test seeds the restored shape (ISO `completed_at`).
- **65-F3 (P2) wording:** the ghost divergence is "differs from a device that restored after the delete, in either
  direction; the server mirrors the device that did the delete"; a completed past day of a deleted template is a
  fixture case (counted). `cleanSyncTemplateSchedule` walks today to plan end.
- **65-F4 (P3) fixture cases:** onboarding after today (0 planned), a `+05:30` stamp, a year end and a leap day
  (a per-case `today`), a rest-type week row with a cloud completion (excluded). The stale-`moved`-today case is
  answered by 66-F3 instead (kept, quieter).
- **65-F5 / 66-F8 (P3) stated:** past days with no week row (ad-hoc `logged`, added since the push) and a type change
  since the push are not read; a no-week-row cloud completion reads as a training day.
- **65-F6 / 66-F5 (P3):** retry sleeps run at `ctx.readRetryDelayMs` (0 in tests); the deadline test waits for the
  late answer and clears its timer before it ends.
- **66-F6 / 66-F7 (P3):** `markSkipped` is reached only through `markWorkoutSkipped` (no production caller; a test
  calls it); the registry cites of getProgressSummary.ts to recompute are all five.

### 4e-iii normative spec, v1 (board row l4-2): form cues by the app's reader; getExerciseHistory free
Base main `970b0eb8f` (4e-ii-b merged). Branch / worktree `l4e3-form-cues`. Defects E4, E8. Own PR, record, B-pass.

**Measured (base 970b0eb8f; live read-only 2026-12-04).**
- App: the cue panel, the plate sheet and the logging viewer resolve a row by `ExerciseRepository.getByExactName`
  (`lib/shared/repositories/exercise_repository.dart:51-80`: name trimmed + lower-cased equal to the query trimmed +
  lower-cased, first row; else a row whose `name_aliases` holds it the same way, `_hasAlias :153-157`; nothing else)
  and parse it with ONE parser, `exerciseCuesOf` (`lib/shared/widgets/exercise_plate/exercise_cues.dart`): cues =
  `coaching_cues` items `toString()`, split on `;`, trimmed, blanks dropped; mistakes = `common_mistakes` items
  `toString()`, trimmed, blanks dropped, NOT split; breathing = `breathing_cue` if a non-blank String (trimmed), dropped
  when it is a bare number `^\d+(\.\d+)?$`; warm-up = `warmup_protocol` if a non-blank String (trimmed); a non-list is
  no items.
- Server: `_shared/tools/exercise/getFormCues.ts` reads exact (`ilike` escaped, `is_active`, `order name, id`,
  `limit 1`), then alias (fails OPEN: an error or a 200-row cap goes on), then a PARTIAL `%name%` stage the app does not
  have (`matched_via: "partial"`); it returns the arrays as stored (no split, no trim, no blank drop) and never the
  breathing / warm-up columns (its header says they do not exist; migration 198 added them, live).
- Live `exercise_library`: 936 rows, 872 active; 13 active rows with aliases (cap 200 far away); 0 numeric
  `breathing_cue`; 64 rows with no breathing cue (the retired ones), 797 with no warm-up; 0 cue items with `;`; 0 names
  with outer or double spaces.
- `getExerciseHistory` is `tier: "pro"` (`getExerciseHistory.ts:182`); founder decision 1: free.

**Spec.**
- **A. `_shared/exercise_cues.ts` (new, pure):** `exerciseCuesOf(row)` -> `{cues, mistakes, breathing, warmup}`, a
  port of the Dart parser rule for rule (null row -> all empty / null). Fixture `_shared/testdata/exercise_cues_fixture.json`
  from a generator `capture_exercise_cues_fixture.ts` (a Deno test checks file = generator; expectations written by
  hand): `;`-joined cues, blank and whitespace items, a number item, a nested non-string item, a non-list cues /
  mistakes value, a `;` inside a mistake (kept whole), a `;` inside breathing / warm-up (kept whole), numeric breathing
  (`5`, `5.5`, ` 5 `), blank and non-string breathing / warm-up, a null row. Dart test
  `test/contracts/server_exercise_cues_parity_test.dart` runs the APP's `exerciseCuesOf` over the same cases.
- **B. `getFormCues`:** selects `breathing_cue, warmup_protocol` too; returns `coaching_cues`, `common_mistakes`,
  `breathing_cue` (string or null), `warmup_protocol` (string or null) through `exerciseCuesOf`; keeps
  `instructions`, the muscles, `difficulty_level`, `logging_type` as today. The PARTIAL stage is removed: exact, then
  alias, then the not-found hint (`matched_via` is `"exact" | "alias"`). The alias stage no longer fails open into a
  partial stage: an alias read error THROWS (`execution_failed`, as the exact stage's error does: a failed read is not
  "no saved cues"); the 200-row cap stays as a guard and, when hit, also throws. The retired filter stays on both reads.
  Stated: the app's box also holds approved community rows (`user_custom_exercises`), which the server does not read
  here; such a name gets the general-knowledge hint (the app shows the community row's cues if it has any).
- **C. Description through a parity pair** (`getFormCues.description`, ON `parity_declarations.ts`, OFF
  `parity_text_legacy.ts` = today's sentence "When matched_via is 'partial' or 'alias', tell the user which exercise's
  cues you are giving (exercise_name)."): ON "When matched_via is 'alias', tell the user which exercise's cues you are
  giving (exercise_name). breathing_cue and warmup_protocol are the app's own; when they are null, the app shows none."
  Count 22 -> 23; ON golden gains one key. Word list: `breathing_cue`, `warmup_protocol` as `tool_field` if the check
  asks. With the OFF switch the description reverts; the partial stage does NOT come back (behaviour change, stated).
- **D. Tests (`getFormCues_test.ts`):** every case that pins the partial stage is rewritten to the new outcome and
  listed in the diagnose (T1 alias beats partial -> alias; the partial cases -> not found + hint; T2 determinism ->
  dropped with the stage; T3 / T5 -> unchanged meaning: short queries read nothing past alias; T4 capped / failed alias
  -> throws; T9 the description sentence -> the new one; the 3-reads test -> 2 reads); new: the split and trimmed cues,
  breathing / warm-up returned, numeric breathing dropped, an alias match returns cues parsed the same way.
- **E. Tier (E8):** `getExerciseHistory` `tier: "free"`. Free list 9 -> 10 (11 with the completion-tile capability),
  PRO unchanged (19 / 20 / 21); `registry_completion_tile_test.ts` counts; the golden `offered` lists (both goldens'
  `pro_false_*` keys) gain `getExerciseHistory` with decision 1 cited in the test comment (a tier change, not a text
  change); grep the manual and every server text for a statement that history is PRO-only.
- **F. Records:** registry concept `server_form_cues_rule` (writer: the seeded library rows / migration 198; readers:
  `getFormCues`; behavioral test the parity test); `exercise_coaching_content` (lib/features/train/CLAUDE.md) names
  the server reader; supabase/functions/CLAUDE.md row; naming; diagnose (new id, grep first); the 4e2b7d "## Live"
  section in the first commit.
- **G. Deploy:** from `deno info` (expected ai-proxy for behaviour; ai-media-proxy and weekly-report for the
  `parity_text_legacy.ts` bytes); boot checks.
- **Mutants:** no split of cues; mistakes split; numeric breathing kept; blank kept; partial stage restored; alias
  error swallowed; retired filter dropped from the alias read; tier back to pro.

**Out of scope:** community rows in the server lookup (stated); 4f.

#### 4e-iii v1.1: round-1 fold (seats A and B, both "not converged"; every finding verified against the code)
- **A-F1 / B-F2 (P0):** `test/contracts/exercise_library_cloud_seeded_test.dart:702-737` counts 3 reads and 3 `is_active`
  filters in getFormCues.ts; with the partial stage gone there are 2 and 2. REPOINT both to exactly `2` (as built: a
  partial stage put back reddens it too) with "exact + alias" reasons, and reword `:28`, `:617-625`, `:717-735`. Sweep `grep -rn "partial" test/` and
  `grep -rn getFormCues test/ docs/ lib/` before the commit; reword `docs/sot_registry.yaml` (~14840, "exact + alias +
  partial stages"), `docs/architecture/database.md`, `docs/architecture/ai.md:57`, `lib/features/train/CLAUDE.md:70`.
- **B-F1 (P0):** `getExerciseHistory_test.ts:62` pins `tier "pro"` -> `"free"` with founder decision 1 cited.
- **A-F2/A-F3/A-F4/B-F3 (P1) D, case by case (getFormCues_test.ts):** `:83` retired exact -> not found + hint;
  `:94` partial skips retired -> deleted (the alias retired case in T4 and the exact twin keep the filter killed);
  `:109` reads test -> 2 reads, each `is_active`; T1 `:130` kept, renamed "an alias match" (decoy comment reworded);
  T2 `:144` deleted; T3 `:153` -> `ilikeValues == [escaped]`, renamed "escaped on the exact stage"; T3 `:166` kept;
  T4 `:207` -> `assertRejects`: the 200-row cap throws (message names the cap), an alias `error` throws with its
  message; T5 `:241` deleted (no partial stage, `MIN_PARTIAL_LENGTH` deleted); T9 `:276` -> the new description;
  T10 `:284` partial leg dropped; T11 `:298` -> "an alias read that throws makes the tool throw" (the try/catch is
  removed, else the catch absorbs it); new: an exact miss with a failing alias read throws (A-F7); cues split +
  trimmed, breathing / warm-up returned, numeric breathing dropped, an alias match parsed the same way; a row with
  nothing to show returns `found: true` + `EMPTY_CUES_HINT` (A-F10, a new hint sharing NOT_FOUND_HINT's tail).
- **A-F5 (P1) port:** Dart `trim` strips U+0085 and JS does not -> `dartTrim`; Dart `toString` of a List / Map is
  `[a, b]` / `{k: v}` -> ported recursively; a `null` item prints `"null"` (parity, as the app); an absent key = null.
  The one stated divergence: a whole-number double item (`1.0`) prints `1` (JSON.parse cannot tell). Live: both
  columns are arrays on all 936 rows and every item is a string (3067 cues, 2159 mistakes; measured 2026-12-04).
  Fixture (17 cases, ASCII-only file, invisibles as escapes) is run by the Deno test AND the app's own code
  (`server_exercise_cues_parity_test.dart`, 18/18 green on the draft).
- **A-F6 (P2) stated:** the server strips `*` before the exact stage (the app does not; no name holds one); the exact
  stage folds case by `ilike`, the alias stage by `toLowerCase`, the app by Dart `toLowerCase`: equal for ASCII, and
  every live name and alias is ASCII; the server does not trim the stored name (0 such rows).
- **A-F8 / B-F7 / B-F8 (P2) C, two pairs (count 22 -> 24):** `getFormCues.description` spans the WHOLE description
  (so the first sentence may name the breathing cue and warm-up; OFF = today's whole description, byte-identical);
  ON: "Returns the app's own form cues for a named exercise: coaching cues, common mistakes, breathing cue and
  warm-up (what the app's form panel shows), plus instructions, target muscles, difficulty level, and logging type.
  Call when the user asks how to do an exercise, requests a form check, asks 'what should I focus on for X', or asks
  about technique, breathing, or mistakes to avoid. When matched_via is 'alias', tell the user which exercise's cues
  you are giving (exercise_name). When breathing_cue or warmup_protocol is null, none is saved: do not invent one."
  `getFormCues.exercise_name` (the parameter, today "Exact or close match ...", false once the partial stage goes):
  ON "The exercise's name as the app shows it, or another name the library lists for it (e.g. 'Bench Press',
  'Romanian Deadlift', 'Pull Up'). Use the name from the user's workout if available." ON golden re-recorded
  (`capture_on_3d_iii_golden.ts`); OFF golden `parity_texts_pre_3d_iii.json` text bytes unchanged.
- **B-F4 (P1):** `server_text_words.json` gains `breathing_cue` and `warmup_protocol` as
  `{"category":"tool_field","file":"supabase/functions/_shared/tools/exercise/getFormCues.ts"}` (unconditional: the
  COLUMNS literal is scanned); both appear outside strings in getFormCues.ts (`FormCuesResult` fields).
- **B-F5 / B-F6 (P1/P2) E sites:** `registry_completion_tile_test.ts` (`FREE_TODAY` gains getExerciseHistory after
  getNutritionHistory; names `:54` "(19 PRO / 10 free)", `:67` "free (11)", `:71` 10 -> 11); the OFF golden's two
  `pro_false_*` `offered` lists gain it at the same position (the ON golden has no `offered`; round 2 R2B-F4), edited by hand (`captured_at_base` kept; the tier is
  a behaviour change, not a text change; the comment at `parity_text_rules_test.ts:249` cites decision 1); the free
  OFF test `:304-313` stays consistent (declarations captured with PRO already hold it). Counts in
  `docs/architecture/ai.md:30,40-45`, `docs/architecture/ai-coach-detail.md:119-124`,
  `lib/features/ai_coach/CLAUDE.md:16` (already stale: set from `registry.ts`), and the stale title at
  `test/contracts/derive_only_tool_surface_test.dart:80`.
- **B-F9 (P2) §4.6 position:** the parity switch restores TEXT only. The tier flip, the stage removal, the throwing
  alias read and the new output fields are behind no switch (precedent 4e-i-a, "OFF restores text, not output
  shapes"); rollback = code revert + redeploy of the three functions (`backups/edge_function_payloads/` holds the
  previous payloads). Under OFF the description names `'partial'`, which can no longer occur (harmless, stated).
- **A-F9:** getFormCues.ts header rewritten (the "no breathing_cue" schema note is false since migration 198);
  generators `scripts/seed_exercise_library.js` / `library_batch_c2_removals_gen.js` are not gates (checked by grep).
- **A-F11 mutants added:** alias error swallowed (try/catch restored); JS `trim` for `dartTrim`; `JSON.stringify` for
  the Dart toString; empty-row hint dropped; the cap throw turned into a skip.
- **G deploy** confirmed by seat B's import trace: ai-proxy, ai-media-proxy, weekly-report.

#### 4e-iii v1.2: round-2 fold (seats A and B on v1.1 + the build ae89e136e; both converged, no P0/P1)
- R2A-F1 (P3, a real parity gap): the query and the aliases were trimmed with JS `trim` (keeps U+0085) where
  getByExactName uses Dart's; both now `dartTrim` (T18; two mutants red).
- R2A-F2 / R2A-F3 (P3): stated divergences widened (non-string item print forms; ties: box order vs `name, id`).
- R2A-F4 (P3): fixture +2 cases (null fields; a non-string item among strings), 19 cases, both sides green.
- R2B-F1 (P2): registry.ts comment said history PRO -> FREE.
- R2B-F2 (P2): `exercise_coaching_content` gains the server port as a reader and a pointer in its WARNING.
- R2B-F3 (P3): the mutant count stated as distinct mutants and runs (27 in 30 runs).
- R2B-F4 (P3): the v1.1 E bullet corrected (only the OFF golden has `offered`).
- R2B-F5 (P3): the record set to 2 rounds, converged. R2B-F6: dated ADRs keep their counts (decision records).
- R2B-F7 (P3): the `server_form_cues_rule` getFormCues.ts cite recomputed to 77-162.
