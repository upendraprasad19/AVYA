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
cloud_table: user_schedule_weeks (read), user_workout_plan (read), user_progress (read; last_workout_date added to the streak-guardian select), scheduled_workouts and workout_templates (read by the hermes-fold vetoes). New function public.schedule_day_rows (migration 194), re-created by migration 196 (hermes folds H-2a / H-3).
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
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "New function public.schedule_day_rows (migration 194), re-created by migration 196 (template_id, the direct lookup, two size bounds). No table or column change; backups/live_schema_columns.json unchanged." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No row written. The function reads user_schedule_weeks and user_workout_plan." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "Migration 194 applied 2026-12-01 21:09 IST via MCP apply_migration (cloud version 20261201153947), under the founder standing authorisation; ledger entry in the same commit. Live post-check: stored statements md5 = file md5 (4c9f0198...); prosecdef true, search_path pinned, anon / authenticated cannot execute, service_role can; a read of this week returned rows (count only). Migration 196 applied 2026-12-02 06:03 IST (cloud version 20261202003305; a first attempt expired at its confirmation prompt, and a read-only check showed 194's seven output columns still live). Live post-check: stored statements md5 = file md5 (9ad7d5da...), md5(prosrc) = the file's body (7941647c...); prosecdef true, STABLE, search_path pinned, eight output columns ending template_id, anon / authenticated cannot execute, service_role can; a 7-day read for up to 100 plan users returned rows (count only). Ledger entry and the draft's deletion in the same commit." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "PENDING at commit time (hermes seat C5): streak-guardian, workout-window-closing and i-see-you-callout are redeployed from main after the merge; the versions and the dry-run invokes are recorded in the retrospective, not here." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "Jobs 13 (workout-window-closing 21:00), 15 (i-see-you 19:30), 20 (streak-guardian 20:00) unchanged by this batch. Their live command bodies were read 2026-12-01 (read-only `cron.job`): `'{}'::jsonb` (jobs 13, 15) and `jsonb_build_object()` (job 20), both accepted by the H-4 strict body parse (section Hermes folds, live reads); the first ticks after the deploy are checked in the retrospective (PENDING at commit time)." }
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

### Delta seat folds (fold commit `16fad747`; five test gaps, no behaviour change)

The delta seat ran 10 mutants on the fold; five survived and each now has a test: a completed today with a missing
or unreadable `completed_at` is never fresh (`_shared/streak_fresh_test.ts`); with two overlapping listed weeks the
loader keeps the row the SQL sends last (`_shared/schedule_rows_test.ts`); a throw inside either run answers a
sanitised 500 and writes a `failed` cron-log row (both handler suites); the all-logged return of window-closing
carries the schedule flags, real and dry run; the 00:10 IST Saturday test asserts the `lt` bound too.

| Mutant | Red |
|---|---|
| `streak_fresh.ts`: a null `completed_at` read as today | 1 |
| `schedule_rows.ts`: the earlier listed week wins (`has` then `continue`) | 1 |
| window-closing / streak-guardian: catch `"failed"` -> `"success"` | 1 / 1 |
| window-closing: `...scheduleFlags()` dropped from the all-logged return | 1 |
| `saturday.ts`: tomorrow = +23 h | 1 |

## Hermes folds (catastrophic tier: migration 194 is SECURITY DEFINER; plan "Hermes folds", H-1..H-7)

Four Sonnet seats on the staged diff (`docs/audit/2026-12-01-hermes-l4a-push-day-rules.md`) and two plan-review
rounds on the fold plan (14 + 7 findings, folded). Root of H-1 / H-2: the cloud week row is NOT a live mirror of the
device's day row. A day edit runs `upsertScheduled` -> the fan-out (`sync_workout.dart:62-69`), which pushes
`scheduled_workouts` and `workout_logs` at once but never the week rows; those go only from `_syncWorkoutPlan`
(`_pushScheduleWeeks` at `sync_workout.dart:1464`). That is deliberate (OI-189 / OI-530), so the fix is on the server:
never louder than the app while the week row lags.

- **H-1 (P1)** the 8 pm push was near-inert (a day completed since the last plan push reads `planned` in the week
  row). `streakIsCurrent(..., { lastDayCompletedInCloud })`: the last workout day counts as completed when the week
  row has no row for it or reads it `planned` / null AND the user's OWN `scheduled_workouts` row for that date reads
  `completed` (plan review round 2 F2 replaced the earlier `workout_logs` proxy: a `wlog_` row survives a reset to
  planned). A `skipped` or other week-row status is never overridden.
- **H-2 (P2, louder)** today's `scheduled_workouts` status vetoes a planned day (null = planned; a missing row never
  adds a push), and a day whose `template_id` names a deleted template is not planned (the app's
  `isGhostScheduleEntry` / `cloudIdFromKey`, deleted set read as `sync_workout.dart:1962-1967` reads it). Both in
  `_shared/schedule_vetoes.ts`, per 100-user chunk; a failed chunk sends nobody in it. Stated quieter case: a
  completed-early today (the strip draws it planned, the cloud row reads `completed`) loses its push; pinned.
- **H-3 (P2)** one user's large stored value could stall the read for everyone: migration 196 re-creates the
  function with no `jsonb_each` (a direct key lookup per requested day of the row's own week: exactly 194's key set,
  `to_char` zero-pads the year) and two stored-size bounds (`weeks` manifest <= 65536, plan review round 2 F1; week
  row <= 262144; live maxima about 300 and 14 940 bytes); the loader stays all-or-nothing and the bisect was removed.
- **H-4 (P2)** a mistyped dry run was a real run: after `logCronStart`, any body but empty / `{}` /
  `{"dry_run": <boolean>}` answers 400 with a `failed` cron row (`_shared/cron_run_body.ts`; unknown keys refused too).
- **H-5 (P2)** a failed read was invisible to monitoring: a failed whole read (schedule, or the veto read for every
  user, or at 9 pm >= 10 listed users with zero rows) ends the row `failed` (it pages through migration 139); the
  schedule read is retried once about 2 s later first (round 2 F3); a failed chunk is a `veto_read_failed users=<n>`
  summary on a `success` row; a dry run stays `success`.
- **H-6 (P3)** scale: at most 4 calls in flight; streak-guardian sorts users by `last_workout_date` and reads each
  100-user chunk from its own earliest date; the loader advances by rows received, stops only on an empty page, and
  fails past a call cap of ceil(users x days x 7 / 1000) + 1 (round 2 F5); only the RPC error's `code` is logged.
- **Live reads before the deploy (read-only, 2026-12-01):** the three cron jobs send `'{}'::jsonb` (jobs 13, 15) and
  `jsonb_build_object()` (job 20), both accepted by the strict parse; `scheduled_workouts` has the unique index
  `uq_scheduled_workouts_user_date` (one status per user and date); `user_workout_plan.weeks` max 372 bytes stored,
  26 entries over 25 rows.
- **H-7 (records)** migration 194's file is never edited; its header still says DRAFT (it was copied byte for byte
  from the reviewed draft at the apply). The contract test reads 194 as applied and pins the re-created function.

Residuals, stated: a template ASSIGNED or UNSCHEDULED after a plan push keeps the earlier day in the week row until
the next launch-day sweep (the 9 pm push can name or nudge it; status stays `planned`, so the veto cannot see it); a
content-only edit (swap, shorten, superset) can leave a stale `workout_name` in the 9 pm push (cosmetic); a rest day
backdated to completed makes the quoted streak lower than Home's (quieter). The same lag reaches the 8 pm freshness walk only
through a day BETWEEN `last_workout_date` and today that the week row reads rest / moved / dropped while the device
has since made it a training day; a template cannot be assigned to a past day (hermes delta seat A: every caller of
`assignTemplateToDate` refuses one: the Train picker `schedule_template.dart:87-92`, the template builder
`template_builder_screen.dart:466`, the coach dispatcher `tool_dispatcher.dart:1789` `NotAppliedReason.past`), so no
such edit was found; stated, not exercised by a test. 4c's `schedule_day_bounds` (195) takes
the same direct-lookup shape and both bounds AND reports what it skipped (for counts a silent skip is not quieter).

### SQL rehearsal of migration 196 (`test/sql/schedule_day_rows_v2_local.sh`, local docker replica)

Run on the draft and again on the 196 file once copied (`cmp` identical): PASS both times, 25 mutants killed.
Applied live 2026-12-02 (tier 5 above); the draft is deleted and the script now defaults to the 196 file.

194's cases C1-C15 re-run on the new body, plus V1-V7 (template_id, the week size bound with a ~1.3 MB random-hex
fixture, 3000 junk keys, the output columns, the grants after DROP + CREATE, the manifest bound, and V7 the cross-user
case). 25 mutants KILLED (W1-W6, W8-W14, W16-W27); three removed as equivalent: W7 (a direct `->` on a non-object days
value yields NULL), W15 (dropping the GRANT to service_role: Supabase's default privileges, mirrored by the replica,
already grant it; the GRANT is restated so the file does not depend on that default, and the self-check reads the
result) and W28 (the plans CTE's `ANY`, behind the two cross-user legs; delta pass below).

### Fold mutants (rule 21), each applied (marker count 1), run, restored (sha256 checked)

| Mutant | Red |
|---|---|
| vetoes: only `skipped` vetoes | 2 |
| vetoes: `completedInCloud` with `some` | 1 |
| vetoes: `isGhostDay` never true | 3 |
| `streak_fresh.ts`: the flag ignored (always on) | 2 |
| `streak_fresh.ts`: any week-row status counts as a stale copy | 1 |
| loader: no retry | 4 |
| loader: call cap + 1 | 1 |
| loader: offset by page size | 2 |
| loader: stop on a short page | 6 |
| loader: unbounded concurrency | 1 |
| loader: the RPC error message logged | 1 |
| streak-guardian: no status veto / failed users ignored / flag false / always success / one global `from` / today only / body check skipped / all-failed never | 4 / 3 / 1 / 3 / 1 / 1 / 9 / 2 |
| window-closing: no ghost veto / `>` 10 / all-failed ignored / body check skipped | 1 / 1 / 1 / 1 |
| `cron_run_body.ts`: other keys accepted | 4 |
| vetoes: unasked pairs kept / templates read without `deleted_at` filter | 1 / 1 |

The first run of the last mutant removed a comma with the filter (a syntax error, not a kill); re-run as a compiling
mutant, 1 red.

### Hermes delta pass on the fold (three Sonnet seats; reports in the session scratchpad, not committed)

No P0 or P1. Folded:
- **SQL (seat B):** each stored-size bound is now tested BEFORE `jsonb_typeof` reads the value (`CASE WHEN
  pg_column_size(..) <= N THEN jsonb_typeof(..) = .. ELSE false END`: equal-cost quals keep their written order, and
  `jsonb_typeof` decompresses the whole value first); a redundant `w.user_id = ANY (p_user_ids)` in `wk` beside the
  join (the only cross-user guard was the join's ON clause), pinned in Dart, with a cross-user case V7 and mutants
  W26 (join ON true) / W27 (both legs) KILLED; W28 (the plans `ANY` alone) removed as equivalent behind the two legs;
  `hit AS MATERIALIZED` (the lookup is computed once, not once per `->>`); the header says the file is applied as ONE
  transaction (the self-check then rolls back the DROP too) and states the date range of the key-set claim; the
  `Destructive?: yes` sign-off is the founder's standing authorisation and the dry run the local replica (as 194).
  The CASE order changes cost, never a row: pinned by source only.
- **Loader and vetoes (seat C):** the veto read of a 100-user chunk is retried once about 2 s later before it fails
  (one blip no longer pages and silences a night); the deleted-template read asks only for the ids the asked days
  name and is skipped when none (no nightly read of every tombstone); the loader fails on a rejection carrying `null`
  (its own flag, not the `null` sentinel); a degraded preference read that skips every candidate now ends the row
  `failed` (`prefs_read_failed`), consistent with H-5 (a dry run stays `success`).
- **Records (seats A, C):** the 8 pm residual (above); the empty-read alarms are deliberately asymmetric: at 8 pm
  `schedule_rows_empty` stays a summary (a streak user on a build without week rows legitimately has none), at 9 pm
  >= 10 listed users with zero rows fails, and nobody listed is not an alarm (the listed read itself fails loudly);
  a partial outage below that rule is not paged (stated).

Mutants on this fold, each applied, run and restored by sha256: veto retry removed (1 red), template ids unfiltered
(1), the `null` sentinel restored (1), degraded preferences not a failure at 8 pm / 9 pm (1 / 1), no template ids
asked at 8 pm / 9 pm (2 / 1). SQL rehearsal: 25 mutants KILLED, three removed as equivalent (W7, W15, W28).

