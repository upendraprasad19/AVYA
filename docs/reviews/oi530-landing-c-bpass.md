---
reviewed_at: 2026-11-29T08:55:00+05:30
branch: oi530-plan-json-measure
review_type: b-pass
staged_against: 94eb3a0a
blast_radius: platform
reviewer: claude-sonnet-via-agent (two fresh context-blind seats on origin/main...94eb3a0a, CI-green head)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 7
verdict: accepted
verdict_note: no P0/P1; one P2 code defect and one P2 test gap fixed with mutants, the rest P3 (fixed or by design)
---

# B-pass review - OI-530 Landing C (week rows the only schedule sync path; bundle removed; backfill SQL)

Scope: PR #367 at `94eb3a0a` (code commit `a1b02a54` plus a sync merge of `main`). Plan
`docs/plans/oi530-landing-c-flip.md`; record `docs/plan-reviews/oi530-plan-json-measure.md`.
- Seat A (client): `sync_workout.dart` (`_syncWorkoutPlan`, `_pushScheduleWeeks` rule 3.1), `sync_sched_weeks.dart`,
  `sync_service.dart` (legacy and single-call restores), `sched_week_rows.dart`, `plan_integrity_reconciler.dart`, the
  repointed tests and the new fixture helper.
- Seat B: the backfill SQL, its check query, the docker rehearsal, the fixtures, golden and Dart parity test,
  `_shared/partial_day_loader.ts` with its tests, and the registry and docs.

Both briefs quoted the founder's decisions and the rejected alternatives (one release, the backfill as operator SQL,
`SyncSkipDomain.plan` and the flag-less `workout_plan` key kept until Landing D, the no-manifest gate) and an
exhaustive command list (no scripts, no network, no live database).

Verdict: no P0/P1. Seven findings, every one with a terminal state in
`docs/audit/oi530-landing-c-bpass.closure.yaml`.

## Findings + disposition

| # | Seat | Sev | Finding | Verified | Disposition |
|---|---|---|---|---|---|
| A1 | A | P3 | A FULL restore with no `user_workout_plan` row and no stored manifest returns without a report, so the restore marker can settle on a restore that restored no schedule | yes (`sync_sched_weeks.dart` `if (manifest == null) return;`) | BY DESIGN: no plan row means the cloud holds no plan for that user (as no bundle did before); reporting it as a failure would hold the marker closed for every new user. After the backfill every qualifying bundle has a plan row, which the check's class c3 proves before the merge. No code change |
| A2 | A | P3 | `restorePlanFromBundle` proved "the plan row was applied" by the stored manifest, which a second call with the same bundle (or an empty bundle, `[]`) could satisfy from an earlier call | yes | FIXED: the helper deletes `SchedWeekRows.manifestKey` before the restore, so the proof can only come from the call itself. The 6 test files that use it stay green (137 tests) |
| B1 | B | P2 | `partial_day_loader.ts` took today's row from the Monday's week row without the plan row's manifest. The push retires a week by leaving it out of `weeks` (never by deleting its row), so a week that lost all its local keys kept serving its old today row to the 8 pm / 9 pm reminders | yes (no `user_workout_plan` read in the loader; `sync_workout.dart` `_pushScheduleWeeks` doc "it leaves the manifest, which is what removes it for readers") | FIXED: one chunked `user_workout_plan (user_id, weeks)` read for the users whose week row has a today row; a row counts only when `weeks` lists that Monday; log line `week-rows users=N unlisted=M`. Tests: "manifest: a week row counts only when the user's plan row lists its Monday" (listed / left the manifest / no plan row / malformed `weeks`) and "the plan-row read asks only for users whose week row has a today row"; the throwing-read loop covers `user_workout_plan`; the cron mirror test seeds a plan row. Mutants: drop the filter, accept any `weeks` array: each reddened the manifest test. Not deployed (live order step 6) |
| B2 | B | P2 | The rehearsal header claimed "the check query sees each damage" but five clauses had no damage case and no mutant (empty `days`, orphan plan row, `plan` clause, `weeks` clause, a key of another week in a Monday row) | yes (by inspection of D1-D7) | FIXED: damages D8-D12 and check mutants C3-C7, one per clause; all killed. c4's isodow term is redundant with its key term (a non-Monday row holds either a key of another week or no valid key), stated in the header instead of an equivalent mutant |
| B3 | B | P3 | `->> 'plan_start_date'` turns a JSON number or object into text, while the app reads the window as `String` (anything else is null), and the check used the same expression | yes (local container: `'{"d":20261102}'::jsonb ->> 'd'` = `20261102`) | FIXED in the backfill and the check: `CASE WHEN jsonb_typeof(...) = 'string' THEN ... END`. Fixture user 12 (numeric start, object end) expects NULL on both sides (golden + Dart parity, which now mirrors `MigratedKey.read<String>`); mutant M10 (any JSON) killed, and the parity test reddens without its `is String` rule |
| B4 | B | P3 | `sync.md` "The plan push is NOT part of the workout fan-out" still said the fan-out "does NOT push `plan_json`" | yes | FIXED: "does NOT push the plan (the week rows + plan row; `plan_json` before Landing C)" |
| B5 | B | P3 | A `schedule_0000-01-01` key is dropped by Postgres and may be kept by Dart | known | BY DESIGN, already in the plan (section 2: "year `0000` is valid in Dart and invalid in Postgres (dropped by the SQL)"); the app never writes year 0, and a live SELECT on 2026-11-29 found 0 of 1034 bundle keys outside the shared rule |

## Mutations (mine, cp/cmp-restored after each)

- Loader: `if (!listed.has(uid))` -> `if (false)`; `Array.isArray(r.weeks) && r.weeks.includes(monday)` -> `Array.isArray(r.weeks)`: each 1 red (the manifest test), applied counts checked with `grep -c`.
- Backfill: M10 (start date from any JSON) killed by G1 (golden mismatch on user 12).
- Check: C3-C7 each killed by their own damage case (D8, D9, D11, D10, D12).
- Dart parity: dropping the `is String` window rule reddened user 12.

## Checked clean (reviewer, re-read by me)

- Every caller of the deleted functions is repointed to `_restoreScheduleWeeksReported` with the same scope
  (`restoreFromCloud`, step A of `restoreFromCloudForUser`, `restoreWorkoutPlanForSyncDomain`, the single-call apply,
  the launch pull); the plan restore is still awaited before `_restoreScheduledWorkouts`.
- Op-type set diff before/after: only the deleted subjects' strings are gone (`sync_service_if_17`,
  `sync_service_restore_sync_epoch_fetch`); `restore_workout_plan` still reported, by the week-row restore.
- Rule 3.1 walked through stored manifest present/absent x all confirmed / some failed / week absent locally: the
  manifest never lists a week the cloud lacks; dropping a week another device holds is the accepted last-writer-wins
  residue (plan section 6).
- Backfill parity on every shape constructed (keys, nulls, non-objects, arrays, empty schedules, Sunday, month and year
  ends); one transaction, a lock timeout rolls everything back; the check CTE is materialised so its guards hold.
- Seat B ran the rehearsal (all cases, all mutants) and the loader / cron Deno suites (60 green); no secrets in added
  lines (the only password is the local container's, bound to 127.0.0.1).

## Tuning entry
- **2026-11-29** - blast-radius platform - 7 findings; 0 false_alarm; tuning: lens 1 caught a server reader that
  skipped a gate every client reader applies (the week-row manifest). When a diff makes a new table a reader's only
  source, list the GATES the client readers apply to that table (manifest, owner, watermark) and check each server
  reader against the same list, not only the column names.
