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
- **Execution: inline**, one worktree and one PR per piece, one writer. **Order: 4a, 4c, 4d, 4b-i, 4b-ii, 4e-i, 4e-ii, 4e-iii, 4f.**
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

## 4d One plateau rule (server, one migration)

### Defects
- **P1** `plateau-alert` pushes on `plateau_risk_score >= 0.7` (`index.ts:61,100-102`) from flat body weight AND
  calories over target (migration 028 `:181-226`).
- **P2** `weekly-report` `isOnPlateau` = no `is_pr` AND flat weight (`index.ts:429-435,457-459`).
- **P3** the coach prompt's `plateau_risk` line at >= 0.5 (`coach_memory.ts:163`).
- **P4** migration 028 windows are UTC dates; `days_no_weigh` uses a UTC `::timestamptz` cast.

### Design
- **Compound flag in the cloud** [R2-B P1]: the cloud `exercise_library.exercise_type` is TEXT holding only the first
  element of the asset's list (`191_reseed_exercise_library.sql:11,:472`); 23 asset rows are compound but not first
  (Tricep Dip, Burpee, ...). A backfill-only migration [R3-4d P1] adds `exercise_types text[]` and fills it from the
  asset keyed by the deterministic v5 id; the seed generator and the seed-migration tests
  (`exercise_library_cloud_tuples_match_test.dart`, `exercise_library_cloud_seeded_test.dart`, tied to the newest SEED
  migration 191) are untouched. Guard test: the migration's embedded mapping equals the asset's `exercise_type` lists
  for every asset row, so an asset change reddens it until a new backfill is minted. The port reads `exercise_types`
  of `is_active` rows only (56 retired rows in the cloud; all 872 asset rows are active). Community rows the app's box
  holds are not in the cloud library: a lift known only from a community row is never compound on the server (stated;
  4f row).
- **`_shared/set_rows.ts`**: the app's `rankedSetRows` cut (`exlog_restore_rules.dart:115-128`) and the cloud-to-app
  mapping (`duration_secs`); used by 4d and 4e.
- **`_shared/plateau_scan.ts`**: `flatCompoundLifts(recentWithinDays: 14)` as the coach insight calls it, with the
  scan constants of `plateau_scan.dart` (window 63 days = 64 dates, min 3 sessions, span 28, flat 5 %, `isFlat`;
  insufficient data returns early, before the flatness test), `sessionMaxE1rm` and its fallback (no positive set load
  -> top-level weight with CUMULATIVE reps), `pickPlateauLift` (tie-break by plain code-unit compare, never
  `localeCompare`), the readiness gate (`plateau_scan.dart:202-228`: >= 3 check-ins in the trailing 14 IST days, a
  strict majority not green; `readinessLevelFor` on raw `readiness_daily` axes coerced as `ReadinessCheckin.fromMap`,
  null axis = 1; switch default ON), the compound test = an exact case-insensitive ELEMENT match of "compound" in the
  types list of the library row found by the app's `getByExactName` rule (exact, then `name_aliases`) [R3-4d P3].
  Rows and keys [R3-4d P2, R4-4d P2]: one row per (day, exercise) chosen by the APP's restore rules
  (`selectLiveSummaries`, `exlog_restore_rules.dart:77-100`): within a `workout_log_id|exercise_id` group the highest
  `set_number`, then `completed_at`, `created_at`, `id`; across groups sharing one Hive key (the lower-cased name of a
  day) the first group in read order (`completed_at desc, created_at desc, id desc`) wins. NOT `liveSummaryRows`'
  rule. Set rows joined on the winner's exact `exercise_id`, cut by `set_rows.ts` (`:121-128`); lifts grouped across
  days by the winner's exact stored `exercise_name` (case-sensitive, `e1rm_history.dart:33`). Summary rows whose day
  cannot be resolved (the app's missing-date bucket, grouped across days on one id) are left out by the server: a
  stated divergence, 4f row. Selects carry `exercise_name` and `created_at` (weekly-report's select gains both).
  The app has no upper date bound (a log moved to a future date counts there): the server reads up to today (stated).
  Reads: `fetchWleWindow` (63 days); a truncated or failed summary OR set-row read skips the user (counted; the app
  instead falls back to summary-only on a per-set fetch failure: the server is quieter, stated); the library through
  `fetchAllPages` (active rows are near the 1000 cap) [R4-4d P3].
  Fixture `plateau_scan_fixture.json`: cloud-shaped summary + set rows (stale set rows, a tombstone, a same-day
  name-case pair, a cross-day case pair, a pair with opposite `set_number` and `completed_at` order, a `completed_at`
  tie), library rows as the cloud holds them after the migration, readiness rows (with a null axis), `today`;
  boundaries (64 dates, 15 for the recency, 28 / 27 span, 5.0 % / 5.01 %, tie on span). Dart side: one Hive set-up
  (`setUpHiveForTests` + the exercise box seeded explicitly), then `restoreExerciseLogsForSyncDomain` and
  `restoreReadinessForSyncDomain` (both public) from a `SyncHarness` stub serving the fixture, then the app's scan as
  `coach_plateau_insight_behavioral_test.dart` calls it; a test asserts the fixture's library rows equal the asset
  entries' name and types.
- **plateau-alert (decision 5)** [R2-B]: cron seam + `dry_run`; PRO users; only the PICKED lift; state in a new table
  `plateau_notices(user_id uuid references public.users(id) on delete cascade, lift_key text, e1rm_at_push, pushed_at,
  primary key (user_id, lift_key))`, `lift_key` = the exact stored `exercise_name` the scan groups by [R4-4d P2] (the
  cascade `delete-account` relies on) [R3-4d P2], RLS on, no policies, `revoke all ... from anon, authenticated`
  (service role only), so `coach_memory.updated_at` is never touched by it. Order per user [R4-4d P2]: scan and row
  cleanup for EVERY PRO user first (so an opted-out or dedup-blocked user's rows still clear), then the prefs gate,
  then the day dedup, then the row check, push, and the row write only AFTER the push succeeds [R3-4d P3] (a failed
  row write after a sent push is logged and counted `notice_write_failed`; the day dedup stops a same-day repeat, a
  later day may repeat once: stated). A row is deleted when, on a COMPLETE read, that lift was EVALUATED (>= 3 sessions
  spanning >= 28 days in the window) and is NOT flat [R3-4d P2], or has NO session in the window (a lift dropped for
  63 days re-arms) [R4-4d P2]; insufficient data, readiness fatigue, the recency cut and a skipped read never delete.
  Run budget [R4-4d P2]: users in bounded concurrency (4), a per-run time budget (45 s); users not reached are counted
  `users_not_reached` in the response and `cron_call_log.error_summary` (nothing pushed or cleaned for them). Message = the app's notice text exactly
  ("<lift>: no real progress over your last N weeks (est. 1RM ~X kg). Time to adjust!"; the app has no separate advice
  line; the push title keeps today's greeting, the body is the app's text). The per-type day dedup stays (it reads
  `coach_memory.updated_at`, bumped by the nightly compute through `trg_coach_memory_touch`: a second lift waits a day;
  stated). `plateau-alert/index_test.ts` pins of the old text and the first-name body rewritten.
- **weekly-report** [R2-B, R3-4d P2]: runs the SAME scan (recency cut and readiness gate included) over its own
  63-day `fetchWleWindow` read; a pure `plateauToneLine(scan)` replaces "No PRs this week, weight stable"; a failed or
  truncated scan -> the default tone, never STRATEGIC.
- **coach prompt:** the `plateau_risk` line removed; a test pins its absence; `docs/architecture/ai.md:84` updated.
- **Pins** [R3-4d P2]: `plateau-alert/index_test.ts` (old `buildPlateauMessage` text), and on the rewritten handler the
  source contracts `notification_prefs_server_guard_test`, `cron_auth_adoption_test`, `cron_telemetry_adoption_test`,
  `runbook_deploy_verify_jwt_test` stay green.
- **Migration** (`mint_migration.sh coach-signals-one-plateau`): `compute_coach_signals_for_user`'s whole plateau
  block (`028:180-229`) deleted and `plateau_risk_score = NULL` written (early return too), windows as integer day
  arithmetic `(now() at time zone 'Asia/Kolkata')::date - N` (a date; `- interval` would give a timestamp), the
  `days_no_weigh` cast fixed the same way, the copied `count(*) ... from ai_coach_interactions` select rewritten as
  `count(id)` so `check_usage_counter_source.dart` (`usage_counter_source_lib.dart:138-144`, closed allowlist
  `:196-208`) stays green without an allowlist entry; that gate is named in 4d's gate loop [R4-4d P1];
  `SECURITY DEFINER`, the live `proconfig` (`SET search_path`) and grants copied from the live definition
  (`pg_get_functiondef` saved before apply as the rollback); `update coach_memory set plateau_risk_score = null where
  plateau_risk_score is not null` (stale scores of inactive users; the old `(user_id, score)` pairs exported to
  `backups/` before apply; the `updated_at` trigger fires only on those rows) [R4-4d P2]; `plateau_notices`. The
  library backfill (~70 KB: `exercise_types`, plus 4e-iii's `breathing_cue` and `warmup_protocol`, all from the asset by
  v5 id; rollback = drop the three columns) is its OWN migration of idempotent `UPDATE` chunks (each under the ~10 KB
  execute limit), applied chunk by chunk, ledger entry after the last; the guard test compares the asset with the
  LATEST backfill migration [R4-4d P3]. Rehearsed in local docker. The dropout windows
  `re-engagement` reads move to IST (stated). `live_schema_columns.json`, `applied_migrations.json`.

### Tests
Fixture parity; set-row cut; plateau-alert handler (flat bench -> push; next day -> none; not-flat complete read ->
row deleted, stalls again -> push; fatigue / recency / skipped read -> row kept; flat weight + rising lifts -> none;
free -> none; dry-run); `plateauToneLine` incl. failure; prompt line absent; SQL rehearsal. Mutants.

### Deploy
Migration apply; `plateau-alert`, `weekly-report`, `compute-coach-signals`, `ai-proxy` and every `coach_memory.ts`
importer (13 bundles). `CRON_REGISTRY.md:27,30`.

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

---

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

- Root `CLAUDE.md` §4.4 rule 25: "Coach and app use one rule (founder 2026-11-30): a coach tool, coach text or server
  job that states a number or rule the app shows reuses the app's rule (a `_shared/` port pinned by a fixture the app's
  own code also runs), never a second copy. Every such pair is a row of `docs/architecture/coach-one-rule.md`; a row
  without a fixture carries an OI or a recorded founder decision." Rule count 24 -> 25 in `CLAUDE.md:144` and
  `process-invariants-detail.md:96`.
- `docs/architecture/coach-one-rule.md`: every tool (21, `registry.ts`) and every job function (from
  `supabase/functions/*/`, 47 directories, minus an allowlist of non-job functions) beside its app rule (Dart file +
  function, port, fixture) or "no app counterpart: <reason>" (the 80 % in-day protein bar; the i-see-you gate; the
  "beaten" PR deciders; `hold_week.ts`'s `scheduled_workouts` read; push policy gates).
- `test/contracts/coach_one_rule_registry_test.dart`: every tool and job has a row; a fixture row's fixture exists and
  is read by a Dart test AND a Deno test (grep); a cited Dart function exists; a row with no fixture cites an OI or a
  decision. Mutants: delete a row; add a tool; a missing fixture; a no-fixture row without a citation.
- Context-artifact budget re-recorded.

## OIs
OI-538 / OI-536 progress per piece; OI-548 closed by 4e; OI-550 closed by 4c; new OIs (`upstream_blocked` until the
store build stops reading them): remove `longest_gap_days` (4b) and `plateau_risk_score` (4d).

## Device checks (founder, after the APK)
1. A rest day: no 8 pm streak push, no 9 pm push.
2. A 20-rep push-up day after an 18-rep day: the receipt shows PR; the coach's "my push-up PR" -> 20 reps.
3. Profile rank: service days from onboarding; the coach's next-rank time = the rank chip's.
4. Reports: "Nutrition on target" N of M complete days; no target set -> "Not judged yet".
5. A free account asks the coach for an exercise's history: it answers.
