---
reviewed_at: 2026-11-29T11:23:00+05:30
branch: oi530-plan-json-measure
review_type: b-pass
staged_against: e44c7ec0
blast_radius: platform
reviewer: claude-sonnet-via-agent (two fresh context-blind seats on origin/main...e44c7ec0, CI-green head)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 13
verdict: accepted
verdict_note: no P0/P1; two P2 test gaps in the SQL rehearsal and six P3 (seats A and B), four P3 (delta seat on the folds), one P3 (final narrow seat), all folded; drafts A and B unchanged
---

# B-pass review - OI-530 Landing D (restore never reads plan_json; plan skip domain retired; cleanup SQL drafted)

Scope: PR #368 at `e44c7ec0` (records `682a5c65`, code `65d7f813`, the wiring-test repoint `e44c7ec0`). Plan
`docs/plans/oi530-landing-d-cleanup.md`; record `docs/plan-reviews/oi530-plan-json-measure.md`.
- Seat A (Edge Function + client): `restore_reads.ts`, `index.ts`, `restore_reads_test.ts`, `sync_skip_index.dart` and
  every `clearAll` caller, the five repointed tests, the registry and doc hunks.
- Seat B (SQL): the gate, the top-up, migration drafts A and B, the late-write recipe, the docker rehearsal, the
  `onconflict_live_arbiter.sql` hunk, the records.

Both briefs quoted the founder's decisions (code first then one APK; keep orphan week rows; private backup, then
null and drop) and the recorded design choices (strippers kept, `workout_plan` kept as a static slot, drafts in
`test/sql/`, the equivalent top-up mutants), with an exhaustive command list (no scripts, no network, no remote
database; seat B on the local container only).

Verdict: no P0/P1. Thirteen findings (eight from seats A and B, four from a fresh delta seat on the folds, one from a
final narrow seat on the delta folds), every one terminal in `docs/audit/oi530-landing-d-bpass.closure.yaml`.

## Findings + disposition

| # | Seat | Sev | Finding | Verified | Disposition |
|---|---|---|---|---|---|
| A1 | A | P3 | `docs/naming_conventions.md` READS row said "the 29 `[name, "paged"\|"query", fn]` tuples" | yes (31 entries, a third kind) | FIXED: 31 tuples, the three kinds, the static slot named |
| A2 | A | P3 | `docs/sot_registry.yaml` `additional_tests` comment of `restore_reads_test.ts` still described Landing A's `singlePlanRead` / `deriveWorkoutPlan` | yes (`:3920`) | FIXED: reworded to what the Landing D tests pin |
| A3 | A | P3 | `withoutPlanJson` would turn an ARRAY row 0 into an object | yes, unreachable (`.limit(1)` of a table read returns objects) | BY DESIGN: no change; the realistic shapes are tested and the seat's strip mutants reddened 7 tests |
| B1 | B | P2 | No damage case for g2's NULL branch (a key the bundle gained in a frozen week), g4's start / end / weeks clauses, or g1's plan-row filter; 4 seat mutants survived | yes (seat B run2) | FIXED: GD7-GD11 and mutants `G2_ne`, `G4_no_start`, `G4_no_end`, `G4_no_weeks`, `G1_no_planrow_exists`, each killed by its own case |
| B2 | B | P2 | The recipe's report was never asserted, compared only week rows (not the plan or window), and ran before COMMIT | yes | FIXED: COMMIT first, the report is the last statement (static check RL), scoped to the latest run, with plan-row columns (g3, plan / window / weeks for g4); R6 asserts the whole row; six report mutants |
| B3 | B | P3 | Guard clauses without a case: A's lock and timeout clauses, the recipe's lock clause, B's timeout clause; A's `ENABLE ROW LEVEL SECURITY` | yes | FIXED: cases A5/A6, R4/R5, B3/B4 (each draft with ONE line removed must raise in its guard and change nothing), A10 (`relrowsecurity`); one mutant per clause |
| B4 | B | P3 | A3 asserted only that the run failed; unguarded dumps inside `$( )` could compare two empty files | yes | FIXED: A3 greps `LOCK TABLE can only be used in transaction blocks`; every dump is `|| dumpfail` (STEP FAIL); the gate reader and the damage loop fail closed (`GATE SQL ERROR`, counted as an INVALID kill) |
| B5 | B | P3 | The top-up took no lock: a plan row committed between its statements' snapshots would still get bundle week rows | yes (READ COMMITTED, per-statement NOT EXISTS) | FIXED: `LOCK user_workout_plan IN SHARE ROW EXCLUSIVE` first, a guard asserting the lock and the timeout; cases T5/T6 and mutants `T_guard_no_lock`, `T_guard_no_timeout`. Also the header's stale rehearsal path |

## Delta seat (fresh, context-blind Sonnet on the folds `cda0fd0e`, CI green): 0 P0 / P1 / P2, 4 P3

It ran the harness on the unmodified tree (every case green, 34/34 killed) and recomputed the R6 row from the fixture.

| # | Sev | Finding | Verified | Disposition |
|---|---|---|---|---|
| D1 | P3 | The report scoped to `max(backed_up_at)` would print an EARLIER run's rows (A's, every user) when this run backed up nothing | yes (`R_report_scope_min` output) | FIXED: the run's `now()` is kept in a session temp table (`pg_temp.oi530_recipe_run`) across the COMMIT and the report reads only that run; R3 asserts a 0-row run reports nothing; mutant `R_report_scope_max` (the old scope) |
| D2 | P3 | The top-up locked `user_workout_plan` but not `user_progress`, so an old build's bundle rewrite between its two inserts gives week rows from one version and the plan row from another | yes (one LOCK line) | FIXED: `LOCK user_progress` then `user_workout_plan`, the guard asserts both; case T7, mutant `T_guard_no_progress_lock` |
| D3 | P3 | One late user with `plan`, `window` and `weeks` all true cannot tell the start-date clause from the end-date clause, or two columns apart | yes (LATE's start date equals the plan row's) | FIXED: a second late writer after A (U1, ONLY its start date changed: `4/0/0/f/f/t/f`), U3 differs in its END date only; mutants `R_report_no_start`, `R_report_no_end` |
| D4 | P3 | A report error after the COMMIT reads as "recipe failed" although the backup committed | by reading (no reachable error found) | FIXED: header note: read `private.oi530_plan_json_backup` before running anything again |

## Final narrow seat (fresh, context-blind Sonnet on `cda0fd0e..80d38d49`, test/sql only): 0 P0 / P1 / P2, 1 P3

It ran the harness once (every case green, every mutant killed), recomputed the U1 row (`4|0|0|f|f|t|f`) from the
fixture, and probed temp-table behaviour in a scratch database (survives COMMIT; a second connection gets "does not
exist"; two runs in one session work).

| # | Sev | Finding | Verified | Disposition |
|---|---|---|---|---|
| E1 | P3 | The marker's DROP sat INSIDE the transaction: an aborted run rolls it back and restores the earlier run's marker, so a report still sent after the abort (a client that keeps going) prints the earlier run's rows | yes (seat probe; no `execute_sql` path found that does it) | FIXED: the DROP runs before `BEGIN` in its own autocommit statement, so an aborted run leaves no marker and its report errors; header: send the whole file in one request. Case R7 (one session: a good run, then a run aborted in its guard with its report still sent: exactly one report row, and the second report errors); mutant `R_marker_drop_in_tx` |

## My own measurements while folding

- The first R6 run failed on MY fixture assumption, not the report: U3's 2026-11-11 and 2026-11-17 bundle entries are
  JSON null, so U3 has a week row only for Monday 2026-11-09. The late day was moved into that week (lens 8).
- `R_report_missing_inverted` then SURVIVED: the late value had one entry in each kind of week, so `EXISTS` and
  `NOT EXISTS` printed the same 1 (the constant-coincidence sub-check). The late value now has 2 entries in a missing
  week and 1 in an existing one.
- Local docker run on the seat folds (2026-11-29, finished 11:46 IST): every case green, 34 of 34 mutants KILLED; on the
  delta folds (finished 12:19 IST): every case green, 38 of 38 KILLED; on the final fold (finished 13:00 IST):
  every case green, 39 of 39 KILLED, each by the case
  written for it (the runner rejects a kill by setup, a SUBST, a STEP FAIL or a GATE SQL ERROR as INVALID).
- The RL check was proven by hand: the real recipe passes it, a copy with the COMMIT moved to the end fails it, and
  the checked code is byte-identical to the harness's.

## Checked clean (seats, re-read by me)

- Seat A: a `week_rows: true` response is byte-identical to `origin/main` (key order, row shape, timing line); a
  flag-less response falls back to the legacy restore in the new client; nothing else treats the kind set as closed;
  `clearAll`'s retired-key block counts a throw in `failed` so `sync_epoch_seen` does not advance; registry cites of
  every diffed code file map correctly. Seat A mutants: strip no-op (7 red), `slice(0)` (7), static branch off (2,
  timing only, the body reads nothing), retired-key delete removed (3 Dart files).
- Seat B: A cannot null a value it did not back up byte-equal under any interleaving (join + count + EXISTS, the
  lock); B cannot drop over a late value; the H expression is identical in the gate, A and the plan; T0 appears once;
  `SET LOCAL lock_timeout` reads back `5s`; no user id or per-user value is committed (only `a0000000-...` fixtures).

The last fold (E1) is not re-reviewed: a one-statement move proven by case R7 and its mutant; a further seat on it
would review a review. Verdict: accepted.

## Tuning entry
- **2026-11-29** - blast-radius platform - 8 findings; 0 false_alarm; tuning: lens 6 on a SQL rehearsal: list the
  CLAUSES of every check and guard, not the checks, and require one damage case and one mutant per clause; give a
  report-type deliverable an exact-row assertion with DISTINCT counts per column, or an inverted clause prints the
  same figure.
