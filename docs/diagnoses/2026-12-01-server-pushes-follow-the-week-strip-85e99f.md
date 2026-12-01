---
bug_id: 85e99f
date: 2026-12-01
batch: coach-parity-l4a
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. Three evening pushes
  decided a day with their own rules instead of the app's. (A1) The 8 pm `streak-guardian` push read no schedule:
  a user whose day was a rest, moved or dropped day was told "Don't break your streak". (A2) It quoted the cached
  `user_progress.current_streak_days`; a user whose chain the app's walk had since broken (a missed day, a blank
  mid-gap day) was told a streak the app no longer shows. (A3) The 9 pm `workout-window-closing` push nudged every
  `scheduled_workouts` row not in (completed, skipped, rest): that table is a push-only copy with no cloud delete,
  so moved, dropped, leftover `paused` and old-plan rows drew "still happening?" on days Home draws as nothing.
  (A4) The Saturday `i-see-you-callout` said "two weeks of consistent work behind you" for 14 distinct logged days
  in 28: a streak claim the app's streak need not support.
concept: >
  A second derivation of what the app already decides (the initiative's class). Home's week strip decides a day
  with `calendarDayStatusOf` over the row `getScheduleForDate` returns; the streak is the walk
  `WorkoutRepository._calculateStreak` over the stored rows. The server had neither: it had no reader of the app's
  schedule rows at all (only the stale `scheduled_workouts` copy and `partial_day_loader.ts`'s one-day read).
sot_registry_entry: >
  server_push_day_rules (new): the server ports of the strip rule (`_shared/strip_day.ts`) and of the
  "stored streak is the walk's value" guard (`_shared/streak_fresh.ts`), read over the app's week rows through
  `public.schedule_day_rows` (`_shared/schedule_rows.ts`), by `streak-guardian` and `workout-window-closing`.
  partial_day_reminder_count: code unchanged; its two callers' line ranges re-anchored.
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "upsertScheduled — every schedule_<date> row the app writes", line: 718 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_pushScheduleWeeks — one user_schedule_weeks row per IST week + the user_workout_plan.weeks manifest (OI-530)", line: 1493 }
  - { file: lib/features/train/services/workout_completion_bookkeeping.dart, method: "afterCompletion step 4 — current_streak_days (only once the restore settled) and last_workout_date (always, later-wins)", line: 244 }
readers:
  - { file: lib/core/utils/calendar_day_status.dart, method: "calendarDayStatusOf — the app's strip rule (ported)", line: 43 }
  - { file: lib/core/services/workout_schedule_read_service.dart, method: "getScheduleRowForDate — the completed-early demotion (ported); getScheduleForDate drops moved / dropped", line: 1083 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "_calculateStreak — the walk the freshness guard is a strict subset of", line: 430 }
  - { file: supabase/functions/_shared/schedule_rows.ts, method: "loadScheduleDays — the one server reader (rpc schedule_day_rows, chunked, sliced, paged)", line: 65 }
  - { file: supabase/functions/_shared/strip_day.ts, method: "stripDayStatusOf / rowAsShown / dartTryParseIstDate — the port", line: 135 }
  - { file: supabase/functions/_shared/streak_fresh.ts, method: "streakIsCurrent — the freshness guard", line: 60 }
  - { file: supabase/functions/streak-guardian/index.ts, method: "handler — today strip-planned AND fresh, else no send", line: 262 }
  - { file: supabase/functions/workout-window-closing/index.ts, method: "handler — only a strip-planned today, named from today's row", line: 194 }
  - { file: supabase/functions/i-see-you-callout/saturday.ts, method: "SATURDAY_IN_STREAK_TEXT — the copy names its own gate", line: 8 }
hive_key_prefix: schedule_
hive_key_formula: "schedule_<YYYY-MM-DD> (istDateStr of the IST day), unchanged; read on the server from user_schedule_weeks.days."
sync_methods: none changed (the server reads what _pushScheduleWeeks already pushes).
restore_methods: none changed.
cloud_table: user_schedule_weeks (read), user_workout_plan (read), user_progress (read; last_workout_date added to the streak-guardian select). New function public.schedule_day_rows (migration 194).
cloud_columns: none changed.
contract_test_path: test/contracts/server_push_day_rules_parity_test.dart
related_bugs: [c97729, e3b9d7, d6b9c7, 5b8e3d]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule
  2026-11-30), not a recurrence of a fixed bug. Nearest priors: e3b9d7 (streak-guardian quoted a number from a
  second cache: the fix made one row gate and supply the copy; this fix keeps that and adds the app's schedule),
  c97729 (the partial-day count: the first server read of the week rows, one day only), d6b9c7 (moved / dropped
  rows are absent for every display reader: the strip port follows it), 5b8e3d (the coach snapshot moved onto the
  strip rule; this is the server half). Known-good fix applied: port the app's rule into _shared with one fixture
  both sides run.
ist_handling: >
  Every date is an IST date key. Today = the handlers' existing getTodayIST. The port parses `completed_at` as the
  app does (Dart DateTime.tryParse grammar, hand-ported; never Date.parse): with Z or an offset it is an instant
  converted to its IST date; offset-less or date-only text is IST wall time (the app parses it as DEVICE-local
  time; the two agree on an IST device, the app's market; the Dart test asserts the process runs at +05:30).
  The SQL takes IST date keys and the IST Monday of each week row.
cross_account_guard: >
  The SQL function is SECURITY DEFINER with search_path '' and EXECUTE for service_role only (REVOKE from PUBLIC,
  anon, authenticated; a self-check DO block aborts the migration otherwise). Every read is scoped to the user ids
  the cron passes.
provider_invalidations: none (server only).
telemetry_op_types: >
  None on the client. Server: response counters rows_read / today_planned / fresh / would_send; flags
  schedule_read_failed and schedule_rows_empty in the response and in cron_call_log.error_summary (status stays
  success, the hold_read_failed precedent); a dry run's row carries error_summary `dry_run`.
forbidden_patterns_checked: >
  Every new rpc chain carries literal p_offset / p_limit (check_unbounded_cron_reads.dart rpc rule). The plan-row
  read in workout-window-closing goes through fetchAllPages. No new Gemini call. No kill switch (founder rule for
  cron pushes in this plan: the payload archives in backups/edge_function_payloads are the rollback; the SQL
  function is additive).
proposed_fix: >
  Migration 194 public.schedule_day_rows (listed weeks only; date keys only, checked by arithmetic; a key read only
  from its own week row; ORDER BY user_id, day; pages of at most 1000; at most 100 users and 70 days per call).
  _shared/schedule_rows.ts loadScheduleDays (chunks of 100, spans sliced to 70 days, paged until a short page; any
  error, throw or non-array page fails the whole read). _shared/strip_day.ts (the strip rule with the shipped
  training types workout / custom_template). _shared/streak_fresh.ts (true only when the last workout day is
  completed or skipped-with-no-decision and every day after it up to today is rest / off / moved / dropped; at most
  56 days). streak-guardian: send only when today is strip-planned AND the streak is fresh; a failed read sends
  nobody. workout-window-closing: users with a listed week this Monday, today's row, strip-planned only, named
  from the row (deleted_template_filter.ts and its tests deleted: the week row is the day). i-see-you: the copy
  states its gate. Both changed push jobs take a tested `dry_run` body flag.
regression_test_planned: >
  test/contracts/server_push_day_rules_parity_test.dart (the app's own getScheduleForDate + stripWeek +
  DateTime.tryParse over strip_day_fixture.json; the real markCompleted + WorkoutCompletionBookkeeping +
  currentStreak over streak_fresh_fixture.json: fresh => walk == stored), the Deno fixture tests
  _shared/strip_day_test.ts, _shared/streak_fresh_test.ts, _shared/schedule_rows_test.ts, the handler tests
  streak-guardian/index_test.ts and workout-window-closing/index_test.ts, i-see-you-callout/index_test.ts (new copy
  pin), test/contracts/schedule_day_rows_migration_test.dart (presence only), and the local SQL rehearsal
  test/sql/schedule_day_rows_local.sh. Repointed, none loosened: test/contracts/streak_guardian_eligibility_test.dart
  (the select gains last_workout_date).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No lib/ change. The Dart parity test runs the app's own code on both fixtures (18 tests green, TZ=Asia/Kolkata)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Read only, through the app's writers in the parity test: rows via upsertScheduled, the last workout via markCompleted + afterCompletion." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "New function public.schedule_day_rows (migration 194). No table or column change; backups/live_schema_columns.json unchanged." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No row written. The function reads user_schedule_weeks and user_workout_plan." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "Migration 194 applied with its own go; backups/applied_migrations.json entry in the same commit; has_function_privilege post-check (see the plan-review record)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "streak-guardian, workout-window-closing, i-see-you-callout redeployed from main after the merge (versions in the retrospective); dry-run invokes." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "Jobs 13 (workout-window-closing 21:00), 15 (i-see-you 19:30), 20 (streak-guardian 20:00) unchanged; next ticks' cron_call_log rows checked." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "No policy touched; the function bypasses RLS as SECURITY DEFINER and is callable by service_role only (self-check + live has_function_privilege)." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "OneSignal: fewer pushes by design; dry runs send nothing (handler tests assert no send and no write)." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The week rows the app pushes (OI-530) are now read by the server through one function, with the app's own day rule on both sides of one fixture." }
impact_analysis: >
  Platform tier: three cron Edge Functions, _shared, one additive SQL function. No client code.
---

# 85e99f: the evening pushes follow the week strip and the streak walk

## What was wrong

- `streak-guardian` (20:00 IST) selected users with `current_streak_weeks >= 2` and `current_streak_days >= 1` who
  had no `workout_logs` row today, and sent each one "Don't break your streak" with the cached day count. It never
  looked at the schedule (A1) and trusted a value written at the last workout (A2).
- `workout-window-closing` (21:00 IST) read `scheduled_workouts` for today with status not in
  `(completed, skipped, rest)` (A3). That table is pushed by the app and never deleted in the cloud, so a moved day,
  a dropped day, a row with the removed `paused` status, or a regenerated plan's old row all drew a nudge.
- `i-see-you-callout` promised "two weeks of consistent work" (A4) for 14 distinct logged days among 28.

## The fix

One SQL function reads the app's schedule as the app stores it in the cloud (OI-530: `user_schedule_weeks.days`,
a week counted only when `user_workout_plan.weeks` lists its Monday). Two pure ports apply the app's rules, each
with ONE fixture that a Deno test and a Dart test both run (the Dart side runs the APP's own code):

- `strip_day.ts`: `getScheduleRowForDate`'s completed-early demotion (with a hand port of Dart's `DateTime.tryParse`
  grammar: Deno's `Date.parse` reads offset-less text as UTC), `getScheduleForDate`'s terminal filter, and
  `calendarDayStatusOf` with the shipped training types (`workout`, `custom_template`: the `logged` widening is a
  flag that is OFF and set nowhere in `lib/`). 44 day cases and 28 parse cases.
- `streak_fresh.ts`: true only when every day between the last workout and today is one the walk skips without a
  decision. The guard is a strict subset of the walk's skip set: it can be quieter than the app, never louder.
  24+2 cases; the 14 the real bookkeeping can produce run the app's `markCompleted` + `afterCompletion` on the last
  workout day and the walk on today, and every `fresh` case asserts walk == stored.

## Stated divergences and residuals

- The 8 pm push keeps its own policy where the app has no number: the `current_streak_weeks >= 2` eligibility; the
  app's banner also shows on a `skipped` / `pending` today and has a personal-hour gate; the push does neither.
- An offset-less `completed_at` is device-local in the app, IST on the server (equal on an IST device).
- The bookkeeping writes `last_workout_date` always but `current_streak_days` only after the restore settled; a
  workout finished on a fresh install before that leaves an older streak beside a new date until the next app
  open. Not detectable from the server; accepted (pre-launch).
- The walk's freeze cutoff (a7d2e6) can decide, in a later week, a missed day that waited for that week's credit
  when the stored value was written; the credit is rarely still due when the bookkeeping writes (named in
  `streak_fresh.ts`).
- A blank day after the last workout is not fresh whether it is a mid gap (the walk breaks) or a trailing gap
  (the walk skips): quieter, never louder.

## Tests mapped (handler suites)

- `streak-guardian/index_test.ts`: the four pre-4a handler cases KEPT (fixture extended: every user trained
  yesterday and has today planned, so they test the same thing); NEW: planned + fresh sends and the read spans
  [earliest last_workout_date .. today]; 8 today shapes (rest, moved, dropped, rest hybrid, logged, completed,
  pending, no row) send nobody; 4 between-day shapes (blank, logged, completed, missed) are not fresh; a rest day
  between stays fresh; null / malformed / future / >56-day dates are not read; the 56-day reach; a failed read
  (holding rows) sends nobody; zero rows raises `schedule_rows_empty`; dry run; 5 non-dry bodies; markers pin.
- `workout-window-closing/index_test.ts`: the five `deleted_template_filter` tests REMOVED with the module (no
  template read remains); the status test CHANGED: planned and custom_template nudged, moved / dropped / paused /
  pending / skipped / rest / completed / logged / rest-hybrid / unlisted not (the `paused` row was nudged before);
  the "Template Push" expectations CHANGED to the row's own name; S0 pins gain the two new deps; NEW: listed-users
  read, the name fallback, three failed-read shapes, the empty alarm, no-listed-users, dry run, non-dry bodies,
  `mondayOfKey`, `listUsersWithWeek` paging and failure.

## Mutations (rule 21)

Each mutant applied (confirmed by count), run, restored (cmp):

- `strip_day.ts` 8 mutants (logged trains, no demotion, `<=` demotion, no terminal filter, offset-less as UTC,
  today missed, offset sign, rest by type only): all red.
- `streak_fresh.ts` 7 mutants: all red. Two SURVIVED first (no last-row check; span 57) and were killed by two new
  fixture cases (a planned last day with today the next day; a 57-day span of off days).
- `schedule_rows.ts` 5 mutants (no paging, 71-day slice, error skipped, 101-user chunk, throw = ok): all red.
- `streak-guardian` 8 + 1 mutants: all red; the failed-read guard survived until the test's failed read held rows.
- `workout-window-closing` 8 mutants: all red; the same failed-read survivor, killed the same way.
- `i-see-you` copy reverted: red. Migration text contract: the anon REVOKE deleted: red.
- SQL (local docker, `test/sql/schedule_day_rows_local.sh`): cases C1-C12 pass; mutants M1-M17 all killed (M15,
  the 400-year leap rule, survived first and was killed by the 2000 / 2100 leap fixtures).

## B-pass folds (three seats on `ccee20e9`; review `docs/reviews/l4a-push-day-rules-bpass.md`)

- **P1, the 9 pm list read never worked (seat C).** `listUsersWithWeek` passed `[monday]` to `.contains` on the jsonb
  column `user_workout_plan.weeks`; postgrest-js 2.119.2 sends an array as the Postgres array literal
  `cs.{2026-11-30}`, which jsonb rejects (22P02), so every run would have failed toward "send nobody" with
  `schedule_read_failed`. The fake accepted the array. Fixed to `JSON.stringify([monday])`; verified live read-only
  (`weeks @> '["2026-11-30"]'` matched 5 of 25 plan rows; `'{2026-11-30}'::jsonb` raised 22P02); pinned by a wire
  test that drives the real supabase-js builder with a capturing fetch (`weeks=cs.["2026-11-30"]`).
- **A completed-early today (seat B).** `streakIsCurrent` now reads today's raw row: a `completed` today is fresh only
  when `last_workout_date` is today and `completed_at` reads today; a workout finished the day before against today's
  row is counted by the app's walk but not by the stored value. The Dart side runs the real completion door on the
  earlier day (`completed_on`) and asserts the walk and the stored value differ; a leftover `paused` day between
  likewise.
- **Tests that could not see their protection** (seats A, C): the early-return cron-log rows (now observed through an
  optional `logCronEnd` seam that keeps every literal call), the preference / degraded / dedup gates, the Monday of a
  Sunday run (an optional `todayIST` seam), the Saturday callout (moved unchanged to `i-see-you-callout/saturday.ts`
  with a clock and gate seam, behaviourally tested), string pages, unanchored presence pins, six parse shapes
  (confirmed by the app's own `DateTime.tryParse`).
- **SQL:** `ORDER BY user_id, day, week_start` (a total order when two listed weeks that are not Mondays overlap; the
  later week last, as the app's restore overwrites in `week_start` order); cases C13 (a one-day read ending on a listed
  Monday), C14 (a null offset), C15 (the overlap) and a `schedule_2026-11-00` key.
- **Stated, not changed:** a lower PostgREST `db-max-rows` would read as a short page (the project's is 1000); paging is
  not one snapshot (a push between pages can only drop a row); `->>` renders a non-string value as text (every app
  writer stores strings); freeze refills and a null refill stamp can also move the walk (beside the freeze cutoff);
  the parser's JS range edge is unreachable (the app's `istDateStr` throws a RangeError there).

### Fold mutants (rule 21), each applied (marker count 1), run, restored (sha256 checked)

| Mutant | Red |
|---|---|
| `listUsersWithWeek` back to `[monday]` | 2 (the fake, the wire test) |
| `schedule_rows.ts` without `!Array.isArray` | 2 (string pages) |
| `streak_fresh.ts`: no today check / `completed_at` not required / `last == today` not required / `paused` skipped | 2 / 2 / 2 / 2 |
| `strip_day.ts`: 4-digit years only / no 00 rollover / offset minutes dropped | 5 / 2 / 2 |
| window-closing: Monday from tomorrow / no-planned summary dropped / degraded `continue` / pref key swapped / dedup `continue` | 2 / 6 / 2 / 2 / 2 |
| streak-guardian: early dry-run summary dropped / early `dry_run` response dropped / rows-empty without `readable` / dedup `continue` | 2 / 2 / 2 / 2 |
| `saturday.ts`: gate inverted / Friday / default gate replaced | 4 / 4 / 2 |
| SQL M18 `<` p_to / M19 day 00 / M20 no null offset / M21 later week first | C13 / raise / C14 / C15 |
