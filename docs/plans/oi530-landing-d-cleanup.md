# OI-530 Landing D: retire the plan bundle for good (back up, null, drop `user_progress.plan_json`)

Parent plans: `docs/plans/oi530-per-day-schedule-sync.md` (5.7 step 4) and `docs/plans/oi530-landing-c-flip.md`
(section 4 lists what this plan must answer: (a) to (d)). Landing C merged as PR #367 (main `1cafb25f`,
2026-11-29 09:20 IST); the week rows are the schedule's only cloud copy and `plan_json` has no writer or reader in
a Landing C build.

Tier: **L** (schema drop, sync, Edge Function). Full ×2 context-blind plan review, the §4.12.8 loop and CI before
each review with a diff, B-pass before the merge, a founder go for every live step. Execution mode: **inline** (one
coordinator, worktree `oi530-plan-json-measure`, no subagent builds; reviewers are read-only).

## 1. Founder decisions (2026-11-29 ~09:45 IST)

1. **Order:** Landing D CODE first (this plan ×2, build, B-pass, merge), then ONE APK with Landing C + D + the
   founder's parallel work. D's live steps come after that APK and the C3 device check, each with its own go. No
   APK after this one. Until the APK, schedule changes are made only on the web.
2. **Orphan week rows:** keep them, no delete. Every reader ignores a week the manifest does not list; a delete
   would need a `sync_epoch` bump so no device keeps a deleted week as confirmed (Landing C round 2 P2-1).
3. **The column:** back up the bundles into a PRIVATE-schema table (never the repo, which is public), then null
   and drop `plan_json`. Removing the backup table is its own go, tracked on the OI board.
4. **Reminder loader:** deployed 2026-11-29 09:54 IST after a fresh delta review (workout-window-closing v25,
   streak-guardian v36; every live file hash-equal to `1cafb25f`). Not part of this plan's live steps.

## 2. Ground truth (2026-11-29 ~10:00 IST, SELECT only, project `dedsavbjuwgarrhphgnl`)

- `user_progress`: 25 rows with non-null `plan_json` (all 25 qualify: `schedules` object and non-null `plan`),
  1811 kB in total, last `updated_at` 2026-11-27 16:36 UTC. `user_id` is unique (`user_progress_user_id_unique`)
  and references `public.users(id) ON DELETE CASCADE`; `public.users(id)` references `auth.users(id) ON DELETE
  CASCADE`. No non-internal trigger on `user_progress`; the table is in no publication.
- `user_schedule_weeks` 150 rows and `user_workout_plan` 25 rows, ALL with `updated_at = 2026-11-29
  03:49:19.856113+00` (the backfill transaction's `now()`, call it **T0**); 0 rows pushed since the merge; every
  qualifying bundle has a plan row (0 without).
- No SQL function, view or trigger mentions `plan_json` except through the two columns
  (`user_progress.plan_json`, `saved_diet_plans.plan_json`, which is a different table and is not touched).
- Schema `private` exists, holds no tables, and `anon`, `authenticated`, `service_role` have no USAGE on it. That is
  the real barrier: `pg_default_acl` (read 2026-11-29) grants new tables to the API roles only in `public`,
  `storage`, `graphql`, `graphql_public` (and to `dashboard_user` in `auth`/`realtime`), with NO entry for `private`,
  so a new table there gets no grant at all; the REVOKE in A is defence in depth (round 2). Also 0 global default
  ACLs (`defaclnamespace = 0`) and 0 for `private`; `user_progress.plan_json` is `jsonb` (round 3, read 2026-11-29).
- Nothing else depends on the column: no `pg_depend` row references `user_progress.plan_json`, no policy on
  `user_progress` mentions it, no index covers it (round 2 P3, read 2026-11-29). The apply role is `postgres`.
- No Edge Function secret named `*PLAN*`, `*WEEK*`, `*PARTIAL*`, `*RESTORE*` is set (so
  `RESTORE_SINGLE_PLAN_READ_OFF` is unset: the Landing A single read is in force).
- Live functions: restore-user-snapshot v18 (Landing B code; its payload archive is
  `backups/edge_function_payloads/restore-user-snapshot/v4_b4e9c10.json`), workout-window-closing v25,
  streak-guardian v36.
- **Bundle-set hash H (the gate's anchor, round 1 F4).** 2026-11-29 10:07 IST: the reviewed Landing C check
  (`test/sql/oi530_week_rows_backfill_check.sql`, sha256 `b94cf466...`) re-run read-only: c1-c4 all 0, 25 / 1034 /
  150 / 25, 0 week rows and 0 plan rows after T0; and `md5(string_agg(user_id::text || ':' || md5(plan_json::text),
  ',' ORDER BY user_id))` over the 25 non-null rows = **`d7d7dc6348f249f49cd79b3f7123c8f4`**, the same at 10:07:17
  and 10:07:28 IST (one hash over all rows: no per-user value is recorded in this public repo). So at 10:07 IST every
  bundle still equals what the backfill copied. An unchanged H later proves no bundle changed since.

### Who still touches `user_progress.plan_json` (main `1cafb25f`)

| Where | What | Fate in Landing D |
|---|---|---|
| `restore-user-snapshot/restore_reads.ts:72-74` | READS tuple `workout_plan` = `user_progress select("plan_json")`, issued only for a caller with no `week_rows` flag AND `RESTORE_SINGLE_PLAN_READ_OFF=true` | never issued (3.1) |
| `restore_reads.ts:310-334` `deriveWorkoutPlan` | copies `plan_json` from the `user_progress` row into the `workout_plan` slot (flag-less callers) and strips it from the row | replaced by a strip only (3.1) |
| `restore_reads.ts:359-394`, `index.ts:140-148` | `singlePlanRead` option, env `RESTORE_SINGLE_PLAN_READ_OFF` | removed (3.1) |
| `sync_profile.dart:1124` | `cloud.remove('plan_json')` before the progress merge | KEPT (3.3) |
| `user_repository.dart:585` `_controlPlaneKeys` | `plan_json` never merged into `userBox['progress']` | KEPT (3.3) |
| `schedule_hybrid_repair_migrator.dart:177-179` | deletes an old LOCAL copy inside `userBox['progress']` | KEPT (3.3) |
| `sync_skip_index.dart:48-50, 100-103` | `SyncSkipDomain.plan`, `kPlanBundleRowKey` (no writer or reader; kept so `clearAll` deletes an old build's stored fingerprint) | removed, the key moves to a retired-keys list (3.2) |
| pre-Landing-C builds, a web tab loaded before 09:20 IST (RLS `user_progress_update_own` lets a user PATCH their row) | push and read `plan_json` | must not exist any more: gate (4, L0); A and B lock against a late write (3.5) |
| `test/sql/onconflict_live_arbiter.sql:249-256` (operator script, `scripts/check_onconflict_live_arbiter.dart`, no CI runner) | case 11 inserts `user_progress (user_id, plan_json)` | repointed to `current_phase` in this PR (round 1 F6) |

Full-row readers that need nothing (they select `*` / `select()` and the strippers or a column list handle it; listed
so the next audit does not rediscover them, round 1 F8): `sync_service.dart:1788` `_fetchUserProgressRowForRestore`,
`sync_profile.dart:1099`, `auth_session_bootstrapper.dart:921` (stripped by `_controlPlaneKeys`, applied at
`user_repository.dart:675`), `future-prediction/index.ts:299`. Explicit-column readers and every progress upsert / RPC
carry no `plan_json` (round 1 answer 1).

The new client (`sync_service.dart:2604-2633`) REQUIRES the key `workout_plan` in the single-call bundle (an
absent key = legacy fallback) and never reads its value (no `['workout_plan']` read under `lib/`).

## 3. Code (one PR, merged before the APK)

### 3.0 First commit: records

- The Landing C apply (plan `oi530-landing-c-flip.md` 5 step 3b): 2026-11-29 ~09:18 IST via `execute_sql`, sent text
  sha256 `0c69e7cf987687b56009e7b76ad7f3ea83cd87c3415bf32f57b080110f8d1ac4` = `test/sql/oi530_week_rows_backfill.sql`;
  check sha256 `b94cf46673794c6f3860ee9592a52e6f2c12a13bcace2104b3c9ad8ba9d4b683` = the check file; c1-c4 all 0;
  25 bundles, 1034 entries, 150 week rows, 25 plan rows. Into the OI-530 board entry and the plan-review record.
- The reminder deploy (09:54 IST, v25 / v36) and its payload archives
  (`backups/edge_function_payloads/{workout-window-closing,streak-guardian}/v4_0432af8.json`, the pruned old ones
  deleted).

### 3.1 `restore-user-snapshot`: never read `plan_json`

- The `workout_plan` READS entry stays in place (the key keeps its position in `tables`) but becomes a STATIC kind
  with no query builder (round 1 F5): its slot is always `[]`, for every caller, flag or not, and no
  `select("plan_json")` literal is left for `scripts/check_schema_column_refs.dart` (which scans
  `supabase/functions/**/*.ts`) to flag once `backups/live_schema_columns.json` loses the column. Pins
  `restore_reads_test.ts` and `test/contracts/restore_user_snapshot_paged_reads_wiring_test.dart` follow.
- The `user_progress` row is always sent as a COPY without `plan_json` (today's `deriveWorkoutPlan` strip, kept as
  `withoutPlanJson`; never mutates the input, same as now). Kept after the drop as a no-op, because between the
  APK and the drop the column still exists, and a stale old web tab can refill it (3.3).
- `singlePlanRead`, `DERIVED_PLAN_READ`'s copy branch and the env `RESTORE_SINGLE_PLAN_READ_OFF` are deleted.
- Effect: a caller WITH `week_rows: true` (every Landing C or D build) gets a byte-identical response to v18 (pinned
  by the golden). A caller WITHOUT it (only a pre-Landing-C build) gets an empty plan slot instead of the bundle:
  that build would restore no plan from the bundle. The deploy is therefore a live step after the gate (L0).

### 3.2 Client: retire `SyncSkipDomain.plan`

- Delete `SyncSkipDomain.plan` and `kPlanBundleRowKey`; add `kRetiredSkipIndexKeys = ['sync_plan_payload_hash_index']`
  (workoutBox), which `SyncSkipIndex.clearAll` deletes alongside every live domain, so an index an old build stored
  is still removed by the next epoch bump. The configBox flag `disable_plan_hash_skip` is retired (no reader).
- Counting (round 1 F9): the retired keys are handled like the `SchedWeekRows.resetKeys` block
  (`sync_skip_index.dart:491-503`): deleted when present, NOT counted in `cleared` (which counts live domain
  indexes), and a throw counts in `failed` (so `allSucceeded` stays false and `sync_epoch_seen` does not advance).
- The op type `sync_workout_plan` stays where `_syncWorkoutPlan` reports failures (`sync_workout.dart:1475`,
  `sync_service.dart:1436`); nothing else reads `SyncSkipDomain.plan.opType`.
- Pins to repoint (not loosen): `test/contracts/sync_workout_plan_payload_hash_index_writer_to_reader_test.dart`
  (clearAll removes the retired key; a forced failure on it counts in `failed`), `test/sync/sync_skip_index_test.dart`
  `:252-299` (seed a live domain, e.g. `template`, instead of `plan`: the counts 2 and 1 keep their meaning),
  `test/sync/sched_week_push_test.dart:65` (asserts the retired key literal), `test/contracts/sync_domain_interface_test.dart`,
  `test/contracts/sim_reset_clears_all_sync_skip_indexes_test.dart` (seed the retired key too; its "17" becomes the
  real count of `SyncSkipDomain.values`, read from the enum, not typed), `test/sync/sync_telemetry_test.dart` pair
  count (re-derive).

### 3.3 Client strippers: KEPT (decision, for review)

The three strippers stay. The D APK is installed BEFORE the null and the drop (founder order), so for that window
the column exists and the legacy restore reads `user_progress select("*")`; and a web tab still on an old build can
write the bundle again after the null (Landing C plan section 6 residue). Without the strip that blob (up to
~900 kB for one account) would land in `userBox['progress']` and ride every progress push. There is no APK after
this one, so they stay as no-ops after the drop; their comments are rewritten to say exactly that. Existing pins
(`restore_plan_json_authoritative_test.dart`, `progress_restore_freeze_merge_behavioral_test.dart`,
`schedule_hybrid_repair_migrator_test.dart`) stay green unchanged.

### 3.4 Operator SQL (committed now, applied on a go in section 4)

- `test/sql/oi530_week_rows_topup.sql` (case (d)): same rules as the backfill, but only for a user whose qualifying
  bundle has NO plan row (`NOT EXISTS user_workout_plan`); both inserts `ON CONFLICT DO NOTHING`; no "tables
  empty" precondition; postcondition: every qualifying bundle has a plan row. One transaction, `lock_timeout 5s`,
  `statement_timeout 60s`, and (B-pass F5, delta F2) `LOCK user_progress` then `user_workout_plan IN SHARE ROW
  EXCLUSIVE` first with a guard that asserts both locks and the timeout, so no plan row and no bundle can change
  between the two inserts' snapshots. Today it would insert nothing (0 bundles without a plan row); it exists for a bundle an
  old build creates between now and the null.
- `test/sql/oi530_cleanup_gate.sql` (case (a), READ-ONLY). Its FIRST column is `h_unchanged`: the bundle-set hash
  H (section 2) recomputed equals `d7d7dc6348f249f49cd79b3f7123c8f4`. TRUE = no bundle changed since 10:07 IST, when
  every bundle equalled the backfilled rows: the null loses nothing, whatever the g columns below say (a week a new
  build re-pushed later is newer by design). FALSE = some bundle changed (an old build or a stale tab wrote it):
  then the g columns locate it, and every one must be 0 before L1-L3. The g columns:
  - `g1_entry_without_week_row`: a valid non-null bundle entry of a user WITH a plan row whose IST-Monday week row
    does not exist (a user without a plan row is g3's, and the top-up's).
  - `g2_frozen_week_differs`: a bundle entry whose week row still has `updated_at = T0` (never pushed by a new
    build) and whose value differs. A new build's push moves a week past T0 and then wins by design, so value
    equality is asked only where no new build has spoken (Landing C round 2 P1-1: whole-table value equality
    cannot hold after the flip).
  - `g3_bundle_without_plan_row`: a qualifying bundle with no plan row.
  - `g4_plan_row_at_t0_differs` (round 1 F3): a plan row still at `updated_at = T0` whose `plan`, string-typed
    window dates or `weeks` differ from its bundle (the c3 rule of the backfill check; an old build's phase advance
    changes the bundle's plan and window only). Sound because migration 192's touch triggers
    (`192_schedule_week_rows.sql` section 4) drop an identical re-send, so `updated_at = T0` means no new build
    sent anything different.
  - `g2b_newer_week_differs` (round 1 F4, INFORMATIONAL, never a pass/fail): week rows with `updated_at > T0` whose
    days differ from the bundle, per user count, so a "new build at T1, old build at T2" interleave is visible when
    H changed.
  - plus counts: bundles, entries, week rows with `updated_at > T0`, users with any such row.
  T0 is a literal in the file (`2026-11-29 03:49:19.856113+00`), read from the live table above.
- Rehearsal (build deviation: in `test/sql/oi530_plan_json_cleanup_local.sh` with A, B and the recipe, so the Landing C
  script stays the frozen record of what was applied): cases for both files (local docker, container
  `oi530-pgtest`): top-up leaves a user with a plan row byte-identical and fills a user without one; the gate is 0
  on the golden, and each g column turns non-zero on its own damage (a missing week row, a frozen week edited in
  the bundle, a deleted plan row, a T0 plan row whose plan or window differs), and stays 0 when a week row is newer
  than T0 and differs; `h_unchanged` flips on one edited bundle (the fixture's own H, computed in the script).
  Mutants (each reachable, round 1 F7; the plan-row side's `NOT EXISTS` / `DO UPDATE` are NOT listed: with the
  filter in place no conflict can occur, and without it `DO NOTHING` still keeps the row, so both are equivalent):
  - the WEEK insert without its `NOT EXISTS` (case: a user with a plan row whose bundle has a week with no row; the
    top-up must not invent it, that is g1's to report);
  - the week insert `DO UPDATE` (case: a user with no plan row but one week row a new build already pushed; that
    row must stay byte-identical);
  - g2 without `updated_at = T0` (a legitimately newer week reddens); g4 without it (a newer plan row reddens);
  - g1 on the wrong Monday (`+ 7`);
  - H without `ORDER BY` inside `string_agg` (case: the fixture's rows inserted in a non-id order; the recorded
    fixture H must stop matching).

### 3.5 Migrations (reviewed as DRAFTS, `supabase/migrations/CLAUDE.md` "Review a migration as a DRAFT")

Both are committed in THIS PR as drafts `test/sql/oi530_plan_json_backup_null_draft.sql` (A) and
`test/sql/oi530_plan_json_drop_draft.sql` (B), each with the four-tag header (`Destructive?: yes`, `Rollback
strategy: inline` with the reverse SQL commented at file end, `Linked diagnose-doc: n/a` (feature plan: this file)),
rehearsed and mutated in the local docker image (3.5.1), and covered by the B-pass. After each founder go: reserve
the number (`scripts/mint_migration.sh`), copy the draft to its migration name (`cmp` identical), rehearse that file
once more, apply it, commit file + `backups/applied_migrations.json` (+ `backups/live_schema_columns.json` for B)
and delete the draft. `Destructive?: yes` REQUIRES a dry run on a Supabase branch plus founder sign-off
(`supabase/migrations/CLAUDE.md:64`): each apply go (L3, L5) asks for it with its cost, and it is either run on a
branch or explicitly waived by the founder in writing in that go (recorded in the plan-review record); the local
docker rehearsal runs either way.

**Apply path (round 2 P2).** Each migration is applied with MCP `apply_migration`, which runs the file as one
transaction (as migrations 181 and 192 relied on for `SET LOCAL lock_timeout`). The drafts do not rely on that
silently: `LOCK TABLE` outside a transaction block errors (fails closed), and A's and B's DO blocks first assert,
from `pg_locks` (`pid = pg_backend_pid()`, `granted`, the expected mode on `public.user_progress`) and
`current_setting('lock_timeout') = '5s'`, that the lock and the timeout are in force, and RAISE otherwise. The
rehearsal runs the drafts with `psql --single-transaction -v ON_ERROR_STOP=1`.

**Draft A, back up and null.** One transaction. Locks are taken up front, `public.users` then
`public.user_progress` (round 2 P3: the new FK takes `SHARE ROW EXCLUSIVE` on `users`). This does NOT prevent a
deadlock (round 3 P3-3: a client INSERT into `user_progress` takes its RI lock on `users` in the opposite order);
`deadlock_timeout` and the 5 s `lock_timeout` BOUND it, and an aborted A changes nothing. The table lock blocks every concurrent write to
`user_progress` (a stale tab's PATCH waits behind it, or `lock_timeout` aborts the migration, nothing changed) and
still allows reads. Under that lock A re-asserts the gate (round 2 P2, time-of-check to time-of-use): the bundle-set
hash must equal the H the founder's L0 gate passed on, given as a literal in the file; a different H raises and
nothing is changed. The null is JOINED to the backup and counted, so it can only null a value the backup holds
byte-equal (round 1 F1). If L0 passed on the g columns with a NEW H (section 4), the draft's literal is updated to
that H and the changed draft gets a delta review before the mint.

```sql
SET LOCAL lock_timeout = '5s';
LOCK TABLE public.users IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE public.user_progress IN SHARE ROW EXCLUSIVE MODE;
DO $guard$
BEGIN
  IF current_setting('lock_timeout') <> '5s'
     OR NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = pg_backend_pid() AND granted
                    AND relation = 'public.user_progress'::regclass AND mode = 'ShareRowExclusiveLock')
     OR (SELECT md5(string_agg(user_id::text || ':' || md5(plan_json::text), ',' ORDER BY user_id))
           FROM public.user_progress WHERE plan_json IS NOT NULL) IS DISTINCT FROM 'd7d7dc6348f249f49cd79b3f7123c8f4' THEN
    RAISE EXCEPTION 'oi530: lock, timeout or bundle hash not as gated; nothing changed';
  END IF;
END $guard$;
CREATE TABLE private.oi530_plan_json_backup (
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  plan_json jsonb NOT NULL,
  progress_updated_at timestamptz,
  backed_up_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, backed_up_at)
);
ALTER TABLE private.oi530_plan_json_backup ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.oi530_plan_json_backup FROM PUBLIC, anon, authenticated, service_role;
INSERT INTO private.oi530_plan_json_backup (user_id, plan_json, progress_updated_at)
SELECT user_id, plan_json, updated_at FROM public.user_progress WHERE plan_json IS NOT NULL;
DO $null$
DECLARE n_backup int; n_nulled int;
BEGIN
  SELECT count(*) INTO n_backup FROM private.oi530_plan_json_backup;
  UPDATE public.user_progress p SET plan_json = NULL
  FROM private.oi530_plan_json_backup b
  WHERE b.user_id = p.user_id AND p.plan_json IS NOT DISTINCT FROM b.plan_json;
  GET DIAGNOSTICS n_nulled = ROW_COUNT;
  IF n_nulled <> n_backup OR EXISTS (SELECT 1 FROM public.user_progress WHERE plan_json IS NOT NULL) THEN
    RAISE EXCEPTION 'oi530: % nulled for % backed up, or a value is left; rolled back', n_nulled, n_backup;
  END IF;
END $null$;
```

The composite key (round 1 F2) lets a later re-backup of the same user (the late-write recipe below) add a row
instead of colliding. The FK keeps account deletion complete (the backup rows go with the `users` row, DPDP §17).
`updated_at` does not move (no trigger), so no client sees a changed progress row. Rollback (on a go, latest backup
per user): `UPDATE public.user_progress p SET plan_json = b.plan_json FROM (SELECT DISTINCT ON (user_id) user_id,
plan_json FROM private.oi530_plan_json_backup ORDER BY user_id, backed_up_at DESC) b WHERE b.user_id = p.user_id;`.

**Draft B, drop.** `ACCESS EXCLUSIVE` before the check, so no write lands between the check and the drop (F2):

```sql
SET LOCAL lock_timeout = '5s';
LOCK TABLE public.user_progress IN ACCESS EXCLUSIVE MODE;
DO $pre$
BEGIN
  IF current_setting('lock_timeout') <> '5s'
     OR NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = pg_backend_pid() AND granted
                    AND relation = 'public.user_progress'::regclass AND mode = 'AccessExclusiveLock') THEN
    RAISE EXCEPTION 'oi530: lock or timeout not in force; nothing dropped';
  END IF;
  IF EXISTS (SELECT 1 FROM public.user_progress WHERE plan_json IS NOT NULL) THEN
    RAISE EXCEPTION 'oi530: plan_json was written again after the null; run the late-write recipe, then retry';
  END IF;
END $pre$;
ALTER TABLE public.user_progress DROP COLUMN plan_json;
```

**Late-write recipe** (reviewed operator SQL, `test/sql/oi530_plan_json_late_rebackup.sql`, committed in this PR,
run on a go only if B's pre-check fires; round 2 P2 fixes its scope): one transaction, the same lock order and
guard (without the H clause); `INSERT ... SELECT` the non-null rows into the backup with `backed_up_at = now()`
(the transaction's start time, so no key conflict with A's rows and one value for the whole run); then the null
joined ONLY to this run's rows (`b.backed_up_at = now()`) and counted against ONLY this run's rows, so a late value
equal to one backed up earlier matches exactly one backup row; 0 rows backed up = 0 nulled = pass. It then COMMITS
and REPORTS, read-only, as the file's last statement (B-pass F2: so its rows are what `execute_sql` returns), for each
late value of THIS run (its `now()` kept in a session temp table across the COMMIT, so a run that backed up nothing
reports nothing; delta F1): entries, week row missing (g1), value differs (g2), plan row missing (g3), plan /
window / weeks differ (g4): no automatic repair; the late value stays in the backup, and the founder decides per user (a stale tab's edit
also sits in that browser's local Hive and reaches the week rows when the tab reloads into the new build). Then B
again. Rehearsed with A and B.

Same commit as B's apply: `backups/live_schema_columns.json` regenerated (`check_schema_column_refs.dart`), the
ledger. Rollback of B: `ALTER TABLE public.user_progress ADD COLUMN plan_json jsonb;` then A's rollback.

#### 3.5.1 Local rehearsal of A, B and the recipe (`test/sql/oi530_plan_json_cleanup_local.sh`, container
`oi530-pgtest`, replica = `users` + `user_progress` + the `private` schema + roles `anon`/`authenticated`/
`service_role`)

**The H literal in the rehearsal (round 3 P2-1).** The fixture cannot hash to the live H, so every positive case
runs a COPY of the draft with the literal replaced by the fixture's own H: a single-token substitution, the script
asserts exactly one occurrence was replaced and that `diff` against the draft shows only that token. The
H-differs case runs the UNMODIFIED draft. The same applies to the post-mint rehearsal of the migration file; the
guard's pass path against live data is exercised only by the live apply itself (its fail path is the H-differs
case).

**Mechanics (round 3 P3-2).** Every case runs `psql -v ON_ERROR_STOP=1` (with `--single-transaction` except the
no-transaction case), so a failed statement never lets the rest run in autocommit. A case that needs a writer IN the
middle of a draft runs the draft's statements in an interactive session (`BEGIN`, the statements up to the pause,
session 2 acts, the rest, `COMMIT`), driven by the script.

Cases: A on the fixture (backup = every non-null row byte-equal, all nulled, `updated_at` unchanged); A with a
fixture whose H differs from the literal (the guard raises, nothing changed); A run WITHOUT a transaction (`psql`
without `--single-transaction`, `ON_ERROR_STOP`: `LOCK TABLE` errors, nothing changed); a concurrent writer: session
2 updates a `plan_json` after A took its lock (session 2 waits; after A commits its value is NOT nulled and B's
pre-check then fires); the recipe then B (backup gains the late value, the column is gone); the recipe when the late
value EQUALS the one A backed up (exactly one row nulled, the count holds); the recipe on an already-nulled table
(backs up 0, nulls 0, passes); `has_schema_privilege(..., 'private', 'USAGE')` and `has_table_privilege` false for
anon, authenticated, service_role; `DELETE FROM users` of one user removes its backup rows; the rollback SQL of A
and of B restores the exact values.

Mutants (each with the case that kills it):
- the null without the join: in the interactive session an existing backed-up user's value is CHANGED between the
  INSERT and the null (not a new user, which the count would catch instead); the unbacked value is nulled and the
  equality must raise only with the join removed;
- the count clause removed: a backed-up user's `plan_json` is set to NULL between the INSERT and the null, so
  `n_nulled < n_backup` with no non-null value left; only the count clause raises (round 3 P2-2);
- the `EXISTS (plan_json IS NOT NULL)` clause of A removed: one backup row is deleted before the null, so that user's
  value is left non-null with the counts equal; only the EXISTS clause raises;
- the guard's H clause removed: the H-differs case stops raising;
- the recipe's `backed_up_at = now()` scope removed: the equal-value case (the count raises, or A's rows re-match);
- B's lock assertion removed: B run without its lock statement, the assertion must raise;
- B's `EXISTS (plan_json IS NOT NULL)` pre-check removed (round 3 P2-3): a late value committed after A, then B run;
  B must raise and keep the value (with the mutant the column and the value are gone);
- REVOKE removed (round 3 P3-1): the fixture first runs `ALTER DEFAULT PRIVILEGES IN SCHEMA private GRANT SELECT ON
  TABLES TO anon, authenticated, service_role` (stricter than live, which has none), so the table privilege turns
  true without the REVOKE.

Recorded as EQUIVALENT with the reason: a session-2 write issued while B holds `ACCESS EXCLUSIVE` waits and then
fails on the dropped column; no in-transaction check can see it (this is the in-transaction scenario only, not B's
pre-check above).

### 3.6 Docs and records (same PR)

`docs/architecture/sync.md` (Landing D section; remove the `plan` domain row at `:186` and `disable_plan_hash_skip`
at `:384`), `lib/core/services/CLAUDE.md` (the week-row row: `SyncSkipDomain.plan` gone), `supabase/functions/CLAUDE.md`
(restore row: the Landing A switch gone, `workout_plan` always `[]`; the partial_day row unchanged),
`docs/naming_conventions.md` (retire `PLAN_FALLBACK_CHUNK_SIZE` and `PARTIAL_DAY_WEEK_ROWS`, both stale since Landing
C, plus `RESTORE_SINGLE_PLAN_READ_OFF`, `disable_plan_hash_skip`; add `oi530_plan_json_backup` and `kRetiredSkipIndexKeys`),
`docs/sot_registry.yaml` (remap with the tool; the `user_progress` / `plan_json` cloud blocks of
`l2_custom_autoappend_repair` (~14175), `past_phase_display_buckets` (~14855), `restore_user_snapshot_paged_reads`
(~3810) and `progress_restore_freeze_merge` (~6503) rewritten to what they read now; `sync_workout_plan_payload_hash_index`
stays `retired` with its writer `clearAll` via `kRetiredSkipIndexKeys`), `docs/ship_dark_pending_review.yaml:185-190`
(the "Residue kept until Landing D" note, now resolved), `docs/architecture/sync.md:714` (the `SyncSkipDomain.plan`
sentence), `test/sql/onconflict_live_arbiter.sql` case 11
(F6), the OI-530 entry, and a new OI for "drop `private.oi530_plan_json_backup`" (OI-535, minted with `scripts/mint_oi.sh`;
`reopen_when`: the founder's go after the drop has soaked).

## 4. Live order (after the merge, the APK and C3; each step its own founder go)

- **L0 gate.** The founder confirms (1) every Android test device runs the new APK and has launched once online,
  (2) every browser that ever opened the web app runs the new build: close every tab, then open the app once with a
  hard reload (Flutter web caches its build in a service worker, so a plain reopen can still run an old one; round 2
  P3), or clear the site data. I confirm (3) the LIVE
  web app serves the Landing C build (round 1 F10: fetch `app.icanbefitter.com` and match its build to `main`'s
  Vercel deployment, read-only; `vercel.json` builds only `main`). Then the read-only
  `test/sql/oi530_cleanup_gate.sql`: `h_unchanged` TRUE = pass (L1 is then a no-op and may be skipped); FALSE =
  g1, g2, g4 must be 0, g3 may be non-zero only for a bundle created after T0 for a user with no device on the new
  build (L1 fills those); anything else = stop, report per user (no automatic repair).
- **L1 top-up** (only when H changed: `execute_sql` of `oi530_week_rows_topup.sql`, sent text sha256 = file), then
  the gate again.
- **L2 restore-user-snapshot deploy** (host-shell deploy from main, `verify_jwt` true; the deploy smoke, the
  anon-key boot check (503 = broken), and a REAL user token restore with `{week_rows: true}` (deploy skill 6.7,
  round 1 F10): HTTP 200 and the response equal to a v18 response for the same user taken just before the deploy,
  ignoring `generated_at` / timing fields; every live file hash-equal to main (skill 6.16); rollback = forward-deploy
  `backups/edge_function_payloads/restore-user-snapshot/v4_b4e9c10.json` (v18) with `true`). Before the null, so no
  function can select `plan_json` when the column goes (case (c)); the loader reads nothing of it (v25/v36).
- **L3 migration A** (go = the branch dry run or its written waiver, 3.5; immediately before the apply, in the
  same session, the gate is re-run read-only with the same pass rule, and if H differs from the literal in the file
  the apply stops (literal update + delta review again, round 3 P3-4); A's own guard then re-checks H under its
  lock; apply, then commit the file + ledger in a small PR).
- **L4 soak, at least 24 h:** `client_errors` and the function logs for any `plan_json` / `PGRST` failure,
  `restore_workout_plan`, `sync_workout_plan`; the founder opens the app once (Train, a swap, a completed day).
- **L5 migration B** (go = the branch dry run or its written waiver; apply, commit the file + ledger +
  `live_schema_columns.json`). OI-530 closes here.
- **L6 later:** the backup removal, on its own go (the OI from 3.6).

## 5. Residues (stated, not findings)

- A pre-Landing-C build that survives L0 by mistake: after L2 its single-call restore gets no plan; after L3 it
  reads a null bundle; after L5 its plan push fails with an unknown column (and its legacy read too). Its local
  Hive keeps the schedule (offline-first); installing the new APK heals it. Test accounts only, pre-launch.
- Orphan week rows stay forever (decision 2); they are small and ignored by every reader.
- The backup table holds test-account data until L6; it is unreachable through the API and goes with an account
  deletion.

## 6. Tests (each mutated once; rule 21)

- EF: `restore_reads_test.ts`: with `week_rows: true` the bundle and the request list are byte-identical to the
  pre-change golden; without the flag the `workout_plan` slot is `[]`, no `select("plan_json")` request is made
  (recorder) and the `user_progress` row has no `plan_json`; the input object is not mutated. Mutants: re-issue
  the plan read for the flag-less caller; drop the strip (the row carries `plan_json`); mutate the input.
- Client: `clearAll` deletes `sync_plan_payload_hash_index` (mutant: drop the retired-keys loop); no code path
  writes it (source pin on `kRetiredSkipIndexKeys` being read only by `clearAll`).
- SQL: section 3.4 rehearsal cases and mutants.
- The full suite on CI before each review with a diff; `deno test` over the whole functions tree locally.

## 7. Review dispositions

### Round 1 (context-blind Sonnet, 2026-11-29): not converged, 0 P0 / 0 P1, 7 P2, 3 P3

| # | Finding | Disposition |
|---|---|---|
| F1 P2 | A stale-tab write between A's backup and its null is nulled unbacked | FIXED: `SHARE ROW EXCLUSIVE` lock first; the null joined to the backup on equal value and counted (3.5) |
| F2 P2 | B's pre-check fires in the case 3.3 expects, with no recovery; no lock between check and drop | FIXED: backup key `(user_id, backed_up_at)`, the late-write recipe, `ACCESS EXCLUSIVE` before the check (3.5) |
| F3 P2 | The gate drops the backfill check's plan-row comparison | FIXED: g4 (3.4) |
| F4 P2 | A new-build push at T1 then an old-build edit at T2 is invisible to g2 | FIXED: the bundle-set hash H recorded at 10:07 IST is the gate's first column (section 2, 3.4); g2b informational |
| F5 P2 | The kept `select("plan_json")` tuple trips `check_schema_column_refs.dart` at B | FIXED: a static slot kind, no literal (3.1); claim verified in the gate's header (`scripts/check_schema_column_refs.dart:23-35`) |
| F6 P2 | `onconflict_live_arbiter.sql` case 11 writes `plan_json` | FIXED: repointed in this PR (section 2 table, 3.6); verified at `:249-256` |
| F7 P2 | An equivalent mutant; A and B not rehearsed; the draft rule and `Destructive?: yes` dry run | FIXED: reachable mutants only (3.4), drafts + 3.5.1 rehearsal, branch dry run offered at each go (3.5); rule verified at `supabase/migrations/CLAUDE.md:64,74` |
| F8 P3 | Benign full-row readers and stale registry blocks unnamed | FIXED: listed (section 2), registry blocks named (3.6) |
| F9 P3 | `clearAll` counting for the retired key; count tests seed `plan` | FIXED: counted like the reset keys, tests repointed (3.2); verified at `sync_skip_index.dart:470-505` |
| F10 P3 | L2 smoke needs a real user token; name the rollback payload; verify the live web build | FIXED: L0 (3) and L2 (section 4) |

### Round 2 (context-blind Sonnet on the revised plan, 2026-11-29): not converged, 0 P0 / 0 P1, 4 P2, 5 P3 (none changes the design)

| # | Finding | Disposition |
|---|---|---|
| P2-1 | Gate checked at L0, used at L3: a write in between is not covered | FIXED: gate re-run right before A's go; A's guard re-checks H under its lock with the gated literal (3.5, L3) |
| P2-2 | Recipe counts every backup row; equal late value matches twice; "A replayed" cannot run | FIXED: recipe scoped to `backed_up_at = now()`, equal-value and nulled-table cases, the replay case removed (3.5, 3.5.1) |
| P2-3 | REVOKE mutant equivalent in a bare replica | VERIFIED and recorded: live `pg_default_acl` has no `private` entry, so it is equivalent live too; the schema USAGE assertion is the protection (section 2, 3.5.1) |
| P2-4 | `apply_migration` transaction not pinned | FIXED: in-block `pg_locks` + `lock_timeout` assertions, single-transaction rehearsal, a no-transaction case (3.5) |
| P3 | Lock order with the new FK; service-worker cache; `ship_dark_pending_review.yaml:190` and `sync.md:714`; column dependencies; branch dry run is required | FIXED: fixed lock order (A); hard reload in L0 (2); both docs in 3.6; `pg_depend`/policy/index read live (section 2); the dry run or a written waiver at each go (3.5, L3, L5) |

### Round 3 (NARROW, context-blind Sonnet on sections 2, 3.5, 3.5.1, 4, 2026-11-29): CONVERGED, 0 P0 / 0 P1, 3 P2 (test design), 4 P3

| # | Finding | Disposition |
|---|---|---|
| P2-1 | The live H literal makes A's positive rehearsal impossible | FIXED: rehearsal copy with a one-token substitution, asserted; the H-differs case uses the unmodified draft (3.5.1) |
| P2-2 | The count-clause mutant case is killed by the EXISTS clause instead (equivalent) | FIXED: a case only the count clause catches; the backup-row-deleted case now kills the EXISTS-clause mutant (3.5.1) |
| P2-3 | B's EXISTS pre-check had no mutant | FIXED: mutant + case, equivalent note reworded (3.5.1) |
| P3-1 | REVOKE mutant killable with a default ACL in the fixture | FIXED: fixture adds one; section 2 records 0 global / 0 `private` default ACLs and `jsonb` (read live) |
| P3-2 | Pause mechanism; `ON_ERROR_STOP` | FIXED: "Mechanics" (3.5.1) |
| P3-3 | Lock order bounds a deadlock, does not prevent it | FIXED: wording (3.5) |
| P3-4 | H moving twice | FIXED: L3 |

### B-pass (two context-blind Sonnet seats on `e44c7ec0`, CI green, 2026-11-29): 0 P0 / 0 P1, 2 P2, 6 P3

Dispositions: `docs/reviews/oi530-landing-d-bpass.md`, ledger `docs/audit/oi530-landing-d-bpass.closure.yaml`. The
rehearsal now has a damage case and a mutant for every gate clause (GD7-GD11), the recipe's report runs after its
COMMIT and is asserted (R6, RL), each guard clause of the top-up, A, the recipe and B has its own case (T5/T6, A5/A6,
R4/R5, B3/B4) and mutant, A10 checks RLS, and the top-up locks the plan-row table. Drafts A and B are unchanged.
A fresh delta seat on the folds (`cda0fd0e`, CI green): 0 P0 / 0 P1 / 0 P2, 4 P3, all folded (the report scoped to
this run, the top-up also locks `user_progress` (T7), a second late user tells the report's columns apart, a header
note for a report error after the commit). A final narrow seat on those folds: 1 P3, folded (the marker's DROP
before `BEGIN`, so an aborted run cannot restore an earlier run's marker; case R7).

**Converged after round 3** (rounds 1 and 2 full, round 3 narrow on the text they changed; no P0/P1 in any round).
Execution: inline, worktree `oi530-plan-json-measure`.
