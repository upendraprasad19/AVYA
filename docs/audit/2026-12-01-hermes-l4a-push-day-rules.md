---
staged_against: l4a-push-day-rules (B-pass fold head 16fad747 + the hermes folds, migration 196)
blast_radius: catastrophic
reviewer: claude-sonnet-via-agent (four fresh context-blind seats on the staged diff, then three delta seats on the fold)
lens_set: [L1, L2, L14, L21, L22, L23, L29, L31, L35, L40]
findings_count: 29
verdict: accepted
verdict_note: catastrophic by migration 194 (a SECURITY DEFINER function). Four seats found one P1 (the 8 pm push was near-inert because the cloud week row lags a completion) and seven P2 (one user's stored value could stall the read for everyone; a mistyped dry run sent for real; a deleted template's day still read planned; a failed read ended the cron row success; scale; the delete or unschedule lag); all folded (H-1..H-7, migration 196), and the fold plan took two plan-review rounds (14 + 7 findings). Three delta seats on the fold found no P0/P1, two P2 (the CASE order of the size bounds; the cross-user guard had one unpinned leg) and eight P3; all folded or recorded. Closure: docs/audit/l4a-push-day-rules.closure.yaml.
---

# Hermes cross-lens review: coach/app one rule, Landing 4a (the evening pushes follow the week strip and the streak walk)

Plan `docs/plans/2026-12-01-coach-parity-l4.md` (4a, "Hermes folds"); record `docs/plan-reviews/l4a-push-day-rules.md`;
diagnose `85e99f`; B-pass `docs/reviews/l4a-push-day-rules-bpass.md`.

Each seat is a fresh Sonnet agent with no conversation context, in its own detached worktree. Every brief carried
`docs/agent_brief_preamble.md`, the recorded decisions D-1..D-6 and an exhaustive command list, and named its lenses.
No seat touched the database, the network or a deploy. Reports were saved to the session scratchpad as they arrived
(not committed; every finding is reproduced in the tables below).

## Round 1: four seats on the staged diff

| Seat | Lenses | Sev | Finding | Outcome |
|---|---|---|---|---|
| A | L2, L23, abuse | P2 | one account could stall the read for everyone: 194 expanded every key with `jsonb_each`, and `days` has no size bound; the loader is all-or-nothing | H-3: migration 196 (a direct key lookup per requested day, two stored-size bounds) |
| A | L23 | P2 | a malformed dry-run body became a real run that sends | H-4: `_shared/cron_run_body.ts`; a 400 response and a `failed` cron row |
| A | L2 | P3 | no mutant for the search path or the three revokes | v2 rehearsal mutants W12-W14 and W16 KILLED (the self-check aborts the apply) |
| A | record | P3 | 194's header still says DRAFT | H-7: the file is immutable; stated in the diagnose and the test header |
| B | L35 | P2 | a day whose template was soft-deleted read planned on the server (the app drops it: `isGhostScheduleEntry`) | H-2: 196 returns `template_id`; `_shared/schedule_vetoes.ts` reads the deleted set the way the app reads it |
| B | record | P3 | the test and the script still described the draft | the contract test reads 196 only; the script defaults to the 196 file |
| B | L14 | P3 | after a rollback the handlers send nobody but log success | H-5: a failed read ends the row `failed` (pages through migration 139) |
| B | L2 | P3 | unpinned guards (`jsonb_typeof`, the lower bound, `ANY`, STABLE, the self-check) | pinned in `schedule_day_rows_migration_test.dart` (the re-created function group) |
| B | record | P3 | paging across calls is not one snapshot | stated in the diagnose (a row can only drop: quieter) |
| C | L1 | P1 | the cloud week row lags `markCompleted`, so the freshness guard saw `planned` and the 8 pm push was near-inert | H-1: `lastDayCompletedInCloud` from the user's own `scheduled_workouts` row |
| C | L1 | P2 | a template delete or unschedule after a plan push leaves the day in the week row (louder at 9 pm) | H-2 covers the delete; the unschedule / assign case is a stated residual (status stays `planned`, preconditions named) |
| C | L21 | P3 | the dry-run parse failed open | H-4 |
| C | record | P3 | 194's DRAFT header | H-7 |
| C | record | P3 | diagnose tiers 6 / 7 claimed work not yet done | marked PENDING until the deploy |
| D | L31, L22 | P2 | a failed or empty read ended the cron row success; no monitor reads `error_summary` | H-5 |
| D | L31 | P3 | about 550 sequential calls at 50 000 users; one failed chunk zeroed the run | H-6: at most 4 calls in flight, a call cap, retry once |
| D | L31, L29 | P3 | SQL cost (whole-week materialisation; one global `from` for streak-guardian; a short page ended the loop) | H-3 + H-6: direct lookups; a `from` per chunk; advance by rows received, stop only on an empty page |
| D | L40 | P3 | the RPC error was discarded unlogged; existing lines log a user id | the loader logs the error `code` only; the per-user lines are the codebase's convention in ten functions (the project's own logs) and this batch adds none |

## Fold plan review (two rounds, before any fold code)

Round 1: 14 findings (cross-product match, the `wlog_` reset, the bisect gaps, a poisoned user paging forever, the
silent empty read, the strict parse before `logCronStart`, page advance, chunking by date, the stored-size caveat,
the unminted number, two wrong citations, the completed-early veto, the unbounded deleted-id read, the
unschedule residual). Round 2: 7 findings (the unbounded `weeks` manifest; `scheduled_workouts` replaces the
`workout_logs` proxy; a retry before failing; the page cap; record fixes). All folded into the plan's
"Hermes folds" section before the build.

## Round 2: three delta seats on the fold

| Seat | Sev | Finding | Outcome |
|---|---|---|---|
| A | P3 | the 8 pm push's share of the lag residual was unrecorded | recorded, after verifying all three `assignTemplateToDate` callers refuse a past day |
| B | P2 | each size bound came after `jsonb_typeof`, which decompresses the value first | `CASE WHEN pg_column_size(..) <= N THEN jsonb_typeof(..) ELSE false END`, pinned by source |
| B | P2 | the cross-user guard was the join's ON clause alone, unpinned | a redundant `w.user_id = ANY` in `wk`; both pinned; case V7; mutants W26 / W27 KILLED |
| B | P3 | the looked-up value was recomputed for each `->>` | `hit AS MATERIALIZED` |
| B | P3 | the key-set claim fails for years past 9999 | the header states the date range |
| B | P3 | the header did not say ONE transaction or how the Destructive sign-off was met | both stated |
| C | P2 | the veto read had no retry | retried once about 2 s later; first-fails-then-succeeds test |
| C | P2 | the empty-read alarms are asymmetric | recorded as deliberate in the diagnose |
| C | P3 | a degraded preference read ended success | `prefs_read_failed` ends the row `failed` (a dry run stays success) |
| C | P3 | the deleted-template read was unbounded per user | `.in("id", ids)`, skipped when the asked days name none |
| C | P3 | a worker rejecting with `null` read as success | a separate failure flag; test |

Fold mutants (each applied, marker count 1, run, restored by sha256) are listed in the diagnose: every one red.
The SQL rehearsal of 196 passed on the draft and on the copied file (25 mutants KILLED, three equivalent ones
recorded). Live: 196 applied 2026-12-02 06:03 IST; the stored statement and body hashes equal the file's.

## Verdict

**accepted.** No finding is open; the stated residuals (the unschedule / assign lag, a stale `workout_name`, a
partial outage below the 9 pm threshold) are each quieter or cosmetic, or have their preconditions named in the
diagnose.
