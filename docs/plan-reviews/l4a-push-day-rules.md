---
branch: l4a-push-day-rules
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 5
ground_truth_verified: true
verdict: converged
bpass: pending
bpass_review: docs/reviews/l4a-push-day-rules-bpass.md
---

# Plan Review — Coach/app one rule, Landing 4a: the evening pushes follow the week strip and the streak walk (OI-538)

- **Scope of this merge:** piece 4a of the Landing 4 plan. One additive SQL function `public.schedule_day_rows`
  (migration 194, reviewed as the draft `test/sql/schedule_day_rows_draft.sql`), one server reader
  (`_shared/schedule_rows.ts`), two ports of the app's rules (`_shared/strip_day.ts`, `_shared/streak_fresh.ts`),
  and their use in `streak-guardian` (20:00: today strip-planned AND the stored streak still the walk's value),
  `workout-window-closing` (21:00: only a strip-planned today, named from the row; `deleted_template_filter.ts`
  deleted) and the `i-see-you-callout` copy (states its own gate). Both changed push jobs take a tested `dry_run`.
  Diagnose `85e99f`.
- **Not in this merge:** pieces 4c, 4d, 4b-i, 4b-ii, 4e-i, 4e-ii, 4e-iii, 4f (their own branches and records).
- **Founder decisions:** the standing instruction (run the board autonomously; pushes, merges and deploys
  authorised), ruling (c) (coach, pushes and app follow one rule).
- **Blast radius:** platform (three cron Edge Functions, `_shared`, one additive SQL function). Tier L (schema + EF).
- **Execution mode (decided at batch start):** inline, one worktree per piece, one writer.
- **Plan rounds:** rounds 1-5 over the whole Landing 4 plan; 4a's folds are tagged [R1-A] .. [R5-4a] in the plan.
  Round 3 found two P1s in 4a (an unbounded rpc read; the read window's `min()`), round 4 P2s (the freshness guard's
  last-day rule; a per-key exception block), round 5: 4a CONVERGED with P2 / P3 text folds only (the injected
  `listUsersWithWeek` read; the date-in-the-future rule; the SQL implementation notes). The plan was split by piece
  when later rounds kept surfacing issues in other pieces (CLAUDE.md 4.12.1); 4a ships alone.
- **Ground truth:** every anchor re-read on `2c881b4d` before the build: `calendar_day_status.dart:43-58`,
  `getScheduleRowForDate` `:1083-1105` (the demotion), `plan_engine_flags.dart:494-519` (the `logged` flag, default
  OFF, set nowhere), the walk `workout_repository.dart:430-575`, the bookkeeping writes `:244-245`, the Dart SDK
  `DateTime._parseFormat` (the port's grammar, byte for byte), `streak-guardian` and `workout-window-closing` in
  full, `partial_day_loader.ts`'s manifest rule, `check_unbounded_cron_reads.dart` `:97-98 / :398`.
- **Deviations from the plan text, decided at build:** `stripDayStatusOf(row, dateKey, todayIST)` takes the keys
  (the plan wrote `{isPast, isToday}`; `calendarDayStatusOf` keeps that form and the wrapper derives them); the
  diagnose id `d4a7c1` named in the plan was already taken (`2026-09-27-alert-threshold-...`), so the doc is
  `85e99f`; the SQL's per-key exception backstop was not needed (keys are validated by arithmetic in a
  MATERIALIZED CTE before any cast; the plan's R5 note allowed it). The freshness guard's freeze-cutoff residual is
  named in `streak_fresh.ts` and the diagnose.
- **Build-time evidence:** Deno: `_shared/strip_day_test.ts` 5, `_shared/streak_fresh_test.ts` 3,
  `_shared/schedule_rows_test.ts` 8, `streak-guardian/` 43, `workout-window-closing/` 27, `i-see-you-callout/` 12;
  Dart (`TZ=Asia/Kolkata`): `server_push_day_rules_parity_test.dart` 18 (44 strip cases + 28 parse cases on the
  app's own readers; 14 streak cases through the real bookkeeping and walk), `schedule_day_rows_migration_test.dart`
  4, the ten related contract files 206 green; SQL: `test/sql/schedule_day_rows_local.sh` all cases, M1-M17 killed.
  Mutations: listed in the diagnose (every survivor named and killed by a new case).
- **B-pass:** pending (seats + delta before the merge).
- **Live steps (each its own go under the standing authorisation):** migration 194 copied byte for byte from the
  draft, rehearsed, applied, ledger + `has_function_privilege` post-check; then the three functions deployed from
  `main`, dry-run invokes, the next ticks' `cron_call_log`.
