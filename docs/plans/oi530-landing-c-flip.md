# OI-530 Landing C: copy the history into week rows, switch on, remove the plan bundle

Parent plan: `docs/plans/oi530-per-day-schedule-sync.md` (sections 5.0-5.8 are the design and stay authoritative;
5.7 "Landing C" lists the four steps this plan makes concrete). Landing B (merged PR #366, main `273b5f06`) built
every week-row path dark; its Edge Functions are live switched off (restore-user-snapshot v18,
workout-window-closing v24, streak-guardian v35).

**Scope after review round 2 (split, §4.12.1):** this landing is C1 (backfill), C2 (switch on, plan-row rule,
bundle upload removed) and the C3 device check. The live cleanup (C4: null `plan_json`, orphan week rows) and the
column drop (C5) move to their own plan, `docs/plans/oi530-landing-d-cleanup.md`, written after C3 with its own
×2 review: rounds 1 and 2 kept finding material issues in those post-merge steps (C4's gate, the orphan delete
against a device's skip index, C5's deploy order), and C4 cannot start before the founder's C3 confirmation
anyway (`blocked_on_user` until then). Section 4 records what Landing D must answer.

Tier: **L** (sync, schema data, Edge Functions). Full ×2 context-blind plan review, the §4.12.8 loop and CI before
each review with a diff, B-pass before the merge, founder go for each live step. This landing FLIPS the Landing B
switches, so §4.12.4 requires the full ×2 here (not the ship-dark single round). Execution mode: **inline** (one
coordinator, one worktree `oi530-plan-json-measure`, no subagent builds; reviewers are read-only).

## 1. Decisions and ground truth (2026-11-29)

- **Rollout (founder, 2026-11-29): one release.** Switch on and remove the bundle upload in the same merge; right
  after the merge the founder builds and installs the new APK on every Android test device. Until a device runs the
  new build, its edits and the web app's do not reach each other (stated residue, section 6).
- **Q1 of the parent plan, answered from the repo:** the web app deploys automatically from `main`
  (`vercel.json` `ignoreCommand` builds only `VERCEL_GIT_COMMIT_REF=main`). So the merge IS the web release, and the
  backfill (step C1) must be applied immediately BEFORE the merge, not after.
- **Live state (SELECT only):** 25 `user_progress` rows with a non-null `plan_json`; `user_schedule_weeks` and
  `user_workout_plan` empty (no device has the push switch on). No SQL function, view or cron job reads
  `plan_json` (`pg_proc.prosrc`, `pg_get_viewdef`, `cron.job.command`). Store launch: none (every account is a test
  account, CLAUDE.md §1).
- **Who touches the bundle today (main `273b5f06`):**
  - Writer: `lib/core/services/sync/sync_workout.dart:1491-1515` (`_syncWorkoutPlan`: `plan` SyncSkipIndex row
    `kPlanBundleRowKey`, upsert `user_progress.plan_json`).
  - Client readers: `_restoreWorkoutPlan` (`sync_workout.dart:1709`; bundle branch from `:1720`, with the L2 skip
    reading `SyncSkipDomain.plan`), reached from the single-call restore (`sync_service.dart:2526-2532`), the legacy
    restores (`_legacyPlanAndProgressRestores`, `sync_service.dart:1840`, used at `:1994` and `:2293`) and the
    launch pull (`_launchPlanRestore`, `sync_sched_weeks.dart:253`, switch-gated); the boot heal
    `plan_integrity_reconciler.dart:532-550` (`select('plan_json')` unless the restore switch is on).
  - Local strippers (drop `plan_json` from a cloud `user_progress` row before it reaches Hive):
    `user_repository.dart:585`, `schedule_hybrid_repair_migrator.dart:177-179`, `sync/sync_profile.dart:1124`.
  - Edge Functions: `restore-user-snapshot/restore_reads.ts` (`deriveWorkoutPlan`, the `workout_plan` bundle key;
    `[]` when `week_rows`), `_shared/partial_day_loader.ts` (the `user_progress` plan read, fallback while
    `PARTIAL_DAY_WEEK_ROWS` is on, the only read while it is off).
  - Switch readers: `SyncFlags.schedWeekPushEnabled` (`sync_workout.dart:1520`),
    `SyncFlags.schedWeekRestoreEnabled` (`sync_service.dart:2468`, `plan_integrity_reconciler.dart:532`,
    `sync_workout.dart:1715`, `sync_sched_weeks.dart:254`); definitions `sync_flags.dart:181-201`.

## 2. Step C1: backfill (reviewed operator SQL, live on the founder's go, rehearsed in local docker first)

NOT a migration (round 3 P1-1): a file under `supabase/migrations/` cannot be committed before its apply
(`supabase/migrations/CLAUDE.md:74`, Gate 14 + ledger pairing), so a migration would force a commit AFTER the apply,
a new head and another CI run (~16 min) between the backfill and the merge, during which an old build's bundle edits
are not in the week rows. The backfill changes data only (no schema, no function), like the operator-run
`sync_epoch` bump (`docs/operations/SYNC_EPOCH_RESYNC.md`). So it is ONE reviewed file,
`test/sql/oi530_week_rows_backfill.sql` (the two statements below in one `BEGIN … COMMIT` with `SET LOCAL
lock_timeout = '5s'` and `statement_timeout = '60s'`, preceded INSIDE the transaction by a `DO` block that raises
unless both tables are empty, and followed by one that raises unless the plan-row count equals the number of
qualifying bundles; round 4 P2-2: the re-backfill DELETE then rests on a check the file itself makes, not on an old
measurement), committed in the PR and therefore on the merge head, rehearsed
by `test/sql/oi530_backfill_local.sh`, and sent on the founder's go with `execute_sql` byte-identical to the
committed file (sha256 of the sent text = sha256 of the file, both in the record). `backups/applied_migrations.json`
and `backups/live_schema_columns.json` are unchanged. The apply is recorded after the merge (record, OI board),
never by a commit between the apply and the merge.

```sql
-- user_schedule_weeks: one row per (user, IST Monday) from each bundle's schedules object.
INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
SELECT p.user_id, substr(e.key, 10)::date - (extract(isodow FROM substr(e.key, 10)::date)::int - 1),
       jsonb_object_agg(e.key, e.value)
FROM public.user_progress p
CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(p.plan_json -> 'schedules') = 'object'
                                   THEN p.plan_json -> 'schedules' ELSE '{}'::jsonb END) e
WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
  AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb
  AND e.key ~ '^schedule_\d{4}-\d{2}-\d{2}$'
  AND pg_input_is_valid(substr(e.key, 10), 'date')
  AND e.value <> 'null'::jsonb
GROUP BY p.user_id, substr(e.key, 10)::date - (extract(isodow FROM substr(e.key, 10)::date)::int - 1)
ON CONFLICT (user_id, week_start) DO NOTHING;

-- user_workout_plan: one row per bundle; weeks = its sorted, distinct week starts as 'YYYY-MM-DD' strings.
INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks)
SELECT p.user_id, p.plan_json -> 'plan', p.plan_json ->> 'plan_start_date', p.plan_json ->> 'plan_end_date',
       COALESCE((SELECT jsonb_agg(w ORDER BY w) FROM (
         SELECT DISTINCT to_char(substr(k, 10)::date - (extract(isodow FROM substr(k, 10)::date)::int - 1),
                                 'YYYY-MM-DD') AS w
         FROM jsonb_each(CASE WHEN jsonb_typeof(p.plan_json -> 'schedules') = 'object'
                             THEN p.plan_json -> 'schedules' ELSE '{}'::jsonb END) s(k, v)
         WHERE k ~ '^schedule_\d{4}-\d{2}-\d{2}$' AND pg_input_is_valid(substr(k, 10), 'date')
           AND v <> 'null'::jsonb) x), '[]'::jsonb)
FROM public.user_progress p
WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
  AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb
ON CONFLICT (user_id) DO NOTHING;
```

Why each clause matches the Dart push (`_syncWorkoutPlan` + `SchedWeekRows`):
- A bundle exists only with a non-null `current_plan` (`sync_workout.dart:1465-1466`), so a row whose `plan` is
  null or absent is not a bundle the push could have sent: skipped in both statements.
- `schedules` holds only non-null values (`:1476`); `e.value <> 'null'` keeps the backfill equal on a hand-edited
  bundle.
- Key filter = `SchedWeekRows.dateOfKey` (regex + exact round trip; `pg_input_is_valid` rejects `2026-02-30`, which
  Dart also rejects). `d - (isodow(d) - 1)` is the ISO Monday = `DaySwapRules.mondayOf`, computed on the `date`
  alone (no `timestamptz` round trip through the session time zone, round 2 P2-7; the parent plan verified
  `date_trunc('week')` live in round 4, which gives the same Monday on a UTC/IST session). Manifest = `SchedWeekRows.manifestOf` (sorted, distinct `YYYY-MM-DD`).
- `jsonb_each` gets `'{}'` for a non-object `schedules` (round 1 P2-1): the WHERE filter alone does not fix the
  evaluation order of a LATERAL call, and an array would abort the whole migration.
- `pg_input_is_valid` needs Postgres 16+: the live server is 17.6 (`server_version_num` 170006, function present;
  SELECT 2026-11-29, round 1 P1-3 verified clean), the same major as the local `supabase/postgres:17.6.1.084` image.
- Known, irrelevant difference: year `0000` is valid in Dart and invalid in Postgres (dropped by the SQL).
- `ON CONFLICT DO NOTHING` on both: a row that exists came from a device's own push, newer than its bundle
  (parent plan round 4 #8). Expected to insert into empty tables (no device has the push on).
- `updated_at` takes the default `now()`; a device's first launch pull is a full pull (no watermark stored), so the
  value only orders later pulls.

**Check query (run right after the apply, BEFORE the merge, only then; round 2 P1-1), written out as
`test/sql/oi530_week_rows_backfill_check.sql` and rehearsed with the backfill (round 3 P2-2).** Every count must be 0:
(1) bundle keys missing from, or with a different value in, their week row (bundle -> week rows); (2) week-row keys
that are not valid non-null keys of that user's bundle, and week rows of a user with no qualifying bundle (week
rows -> bundle); (3) plan rows whose `plan`, `plan_start_date`, `plan_end_date` differ from the bundle's (`IS DISTINCT FROM`: the
dates can be NULL, round 4 P2-2), or whose
`weeks` differs from the sorted distinct week starts, and qualifying bundles with no plan row; (4) week rows whose
`week_start` is not a Monday or does not contain its keys' dates. Plus the three row counts. After the merge the bundle is frozen while week rows keep changing (every first
launch re-sends all weeks, every swap or completion rewrites one), so value equality is meaningless from then on;
Landing D defines its own gate.

**Rehearsal (local docker, `supabase/postgres` image, never prod; `feedback_rehearse_sql_in_local_docker_not_prod`):**
`test/sql/oi530_backfill_local.sh` loads migration 192 and a fixture `user_progress` set: a normal bundle; a
`2026-02-30` key; a `schedule_foo` key; a JSON-null day; a null `plan`; `schedules` as an array; a user whose
week row already exists with content DIFFERENT from the bundle (DO NOTHING keeps it byte-identical, so the `DO
UPDATE` mutant is visible); a user whose PLAN row already exists with different content (kills a `DO UPDATE` on the
second statement); a week whose only day is JSON null (no week row, and absent from the manifest); a week spanning a
month end; a Sunday key (belongs to the previous Monday). Each case asserts the rows. The JSON-null filter lives in `_syncWorkoutPlan`'s loop (`sync_workout.dart:1473-1478`), not in
`groupByWeek`, so C2 extracts that loop into a pure `SchedWeekRows.collectSchedules(Iterable<MapEntry>)` used by
`_syncWorkoutPlan` (round 3 P2-1). It keeps the loop exactly: the `key is String && key.startsWith('schedule_')`
prefilter and the shallow `Map<String, dynamic>.from` copy of a Map value (a non-Map value is kept as is; round 4
P2-5). The parity test runs `collectSchedules` then `groupByWeek` / `manifestOf`, with a non-String key and a
non-Map value among its fixtures.
**Dart parity (enforced on
both sides):** a committed golden `test/sql/fixtures/oi530_backfill_expected.json` (days per week and manifest per
fixture user); a Dart test, run by CI, asserts `SchedWeekRows.groupByWeek` / `manifestOf` of the fixture bundles
equals the golden; the shell rehearsal asserts the SQL output equals the same golden. A drift on either side then
fails a test (the shell half is local-only, run at the rehearsal and again before the apply).

## 3. Step C2: switch on, plan-row rule, remove the bundle (one commit series, one PR)

### 3.1 Plan-row rule when a week keeps failing (Landing B build review P2-1, required before the removal)
Today `_pushScheduleWeeks` (`sync_workout.dart:1571-1626`) sends the plan row only when every changed week of the
pass confirmed, so one week whose upsert keeps failing blocks plan and window edits from the cloud; the bundle
masked that. New rule:
- The plan row is pushed on every pass that was not aborted (owner change), whatever the week results, EXCEPT
  when no manifest is stored (round 1 P1-1): a new build's first launch, after `clearAll` / a `sync_epoch` bump,
  after sign-out. Then the device does not know which weeks the cloud lists, so it keeps today's rule: the plan row
  only when every changed week confirmed. (Without this, a first full push with one failing week would send a
  manifest without that week although the backfill holds it, hiding it from every reader, and C4's orphan delete
  would then remove it from the cloud.)
- Its manifest = the local weeks `w` (from `groupByWeek`) for which EITHER `w` confirmed in this pass (pushed or
  skipped as unchanged, `pushIfChanged` true) OR `w` is in the stored manifest (`SchedWeekRows.readManifest`, the
  last manifest this device sent and the cloud confirmed, or the one a restore adopted from the cloud: in both
  cases the cloud holds a row for `w`).
- So a failing week the cloud already lists stays listed (another device reads its previous cloud version, as it
  reads the previous bundle today when the bundle push fails); a failing NEW week is left out until it confirms (the
  cloud has no row for it); a week that left locally leaves the manifest (unchanged rule).
- The stored manifest is written only after a confirmed plan-row push (unchanged), and the keys index update is
  unchanged.
- Test (mutated): with NO stored manifest and one week failing, no plan row is sent (mutant: treat null as empty);
  then one week fails for N passes while the window moves: every pass sends the plan row with the new
  window; the manifest keeps the failing week when it was listed before and omits it when it was new; once the week
  confirms, the next pass lists it. Mutants: the old `allConfirmed` gate; dropping the stored-manifest leg; dropping
  the confirmed leg.

### 3.2 Switch on = remove the switches (§4.6 step 4: the old path is deleted in the batch that rolls the gate)
- Delete `SyncFlags.schedWeekPushEnabled` / `schedWeekRestoreEnabled` and every branch on them: the week push
  always runs inside `_syncWorkoutPlan`; restore, launch pull, single-call restore and the reconciler always use the
  week rows. The `configBox` keys `enable_sched_week_push` / `enable_sched_week_restore` are no longer read (a stored
  value on a test device is inert).
- Move both entries and `PARTIAL_DAY_WEEK_ROWS` from `pending:` to `resolved:` in
  `docs/ship_dark_pending_review.yaml` with `flip_reviewed: true` and, as the flip commit, the PR commit that
  deletes the switches (known inside the PR; the merge sha is not; round 4 P2-4) (round 3 P2-7; the file's own rule,
  line 8, requires the full ×2 record and `bpass: accepted`).

### 3.3 Remove the bundle paths (client)
- `_syncWorkoutPlan`: delete the `plan` SyncSkipIndex block and the `user_progress.plan_json` upsert; it gathers
  `plan` / window / `schedules` exactly as now and calls `_pushScheduleWeeks`. Its doc comment is rewritten.
  `SyncSkipDomain.plan` and `kPlanBundleRowKey` STAY (no writer): `SyncSkipIndex.clearAll` loops
  `SyncSkipDomain.values`, so a device that stored the bundle fingerprint still has it deleted by an epoch bump; the
  enum's doc says "no writer since OI-530 Landing C, kept for clearAll". (Review question: or delete the enum value
  and add its index key to `resetKeys`.)
- `_restoreWorkoutPlan` is deleted whole (its bundle branch from `sync_workout.dart:1720`, incl. the L2 skip
  `plan_bundle_cloud_fingerprint` read at `:1759` / `:1829`, and its switch-ON branch `:1715-1719`, which only
  duplicates `_restoreScheduleWeeksReported(userId, full: true)`; round 4 P2-8). Its callers call
  `_restoreScheduleWeeksReported(userId, full: true, ...)` instead, so every FULL restore stays full and only the
  launch pull is incremental (round 1 P1-2):
  `restoreWorkoutPlanForSyncDomain` (`sync_workout.dart:3153`, from `workouts_sync_domain.dart:64`), the test
  seam `restoreWorkoutPlanForTest` (`:3207`), and single-call (`sync_service.dart:2526-2532` consumes `week_rows` + the plan row only,
  never `workout_plan`), the legacy restores (`_legacyPlanAndProgressRestores`: the shared `user_progress` read stays
  for `_restoreUserProgress`; the plan half becomes `_restoreScheduleWeeksReported(userId, full: true)`), the launch
  pull (`_launchPlanRestore` without its switch, incremental).
- The seam `restoreWorkoutPlanForTest` is DELETED: `restoreScheduleWeeksForTest` (`sync_sched_weeks.dart:287`)
  already injects plan and week rows into the real restore (round 2 P2-5, no duplicate seam). Its callers
  (`test/sync/restore_merge_invariants_test.dart`, `restore_merge_l1_l3_test.dart`,
  `oi252_deleted_template_restore_behavioral_test.dart`, `sched_restore_unpushed_swap_test.dart`,
  `sched_week_restore_test.dart`, `test/contracts/streak_reckon_restore_settled_behavioral_test.dart`,
  `sync_service_public_api_snapshot_test.dart`; `sync_workout_plan_skip_test.dart` and
  `restore_plan_merge_skip_test.dart` test the deleted bundle skips) are REWRITTEN onto `restoreScheduleWeeksForTest`
  through a test helper that groups a bundle fixture with `SchedWeekRows.groupByWeek` (the push's own grouping) AND
  builds the plan row whose `weeks` lists those weeks (without it the restore returns before the merge and every
  old assertion would pass for the wrong reason; the helper asserts the merge ran), so their assertions (L1 rest guard, L3 arrangement, ghost days, completed preserve) now run on the week path. The two
  bundle-skip files: their cases move to the per-week skip tests in `sched_week_restore_test.dart` where a case
  is not already there; nothing is deleted without its behaviour pinned on the week path. Kill switch `disable_restore_single_plan_fetch` (Landing A) loses
  its subject: removed with it (its test file and registry row updated).
- `PlanIntegrityReconciler.reconcile`: the `select('plan_json')` branch is deleted; it always uses
  `scheduleWeeksBundle`; the `no_plan_json` skip outcome goes with it (its tests repointed).
- The single-call request always sends `week_rows: true`; the response check requires the two week keys (as
  today with the switch on). `_kSingleCallBundleKeys` (`sync_service.dart:2735`) keeps `workout_plan` until Landing
  D, which must change the client check and the EF together (round 3 P2-6); the new client ignores its value.
- `restoreLightweightAlways` has two branches (`sync_service.dart:1784` and `:1807`); both call `_launchPlanRestore`,
  which becomes the incremental week pull with no switch; the second branch's `preFetched: progressRows` argument is
  dropped (the bundle is no longer read from that row; the row still feeds `_restoreUserProgress` and the epoch).
- Failure scope (round 3 P2-6): in the legacy restores a failed shared `user_progress` read failed both
  `restore_workout_plan` and `restore_user_progress`; after C2 the plan half reads its own tables, so a failed week
  read fails `restore_workout_plan` alone (both op types stay in `kStreakCriticalRestoreOpTypes`, so the restore
  marker still refuses to settle).
- Wire cost (round 1 P2-3): every `user_progress` read is still whole (`restore_reads.ts:59-60` `select("*")`,
  `sync_service.dart:1853` `select()`, the launch read), so the bundle keeps travelling until C4 nulls it; C3 is
  not judged on bytes.
- The three strippers STAY until the column is dropped (old builds still write `plan_json`; a cloud row may carry
  it until C4).
- Tests that pin the deleted code, besides the seam callers above (round 2 P2-4, each repointed to the week
  path or deleted with its subject, never loosened): `test/contracts/audit_2026_06_07_batch5_regression_test.dart`,
  `test/sync/restore_ordering_and_sweep_test.dart` (extracts the `_restoreWorkoutPlan` body),
  `test/contracts/restore_plan_json_authoritative_test.dart`, `test/contracts/oi189_plan_end_bound_behavioral_test.dart`,
  `test/sync/restore_lightweight_single_plan_fetch_test.dart`, `test/sync/sync_skip_index_test.dart`,
  `test/contracts/sync_workout_plan_payload_hash_index_writer_to_reader_test.dart` (the bundle index has no writer:
  the SoT entry becomes `presence_only` with the reason, or is retired with the concept),
  `test/contracts/workout_completion_status_writer_to_reader_test.dart` (`:89`),
  `test/sync/restore_legacy_single_plan_fetch_test.dart`, `test/sync/restore_single_call_bundle_validation_test.dart`,
  `test/sync/restore_keys_deterministic_test.dart`, `test/sync/sched_week_push_test.dart`, the three Landing B
  writer-to-reader pins that set `enable_sched_week_*` in `configBox` (round 3 P2-5), plus whatever the pre-edit
  `grep -rn` of each deleted literal finds. The untracked local `test/sync/zz_oi530_plan_json_measure_test.dart`
  (a measurement harness, never committed) calls the deleted seam; it is left out of the PR and fixed or deleted
  locally.
- `scripts/check_hive_map_field_drift.dart:408-412` (plan-bundle field list) `test/sql/onconflict_live_arbiter.sql`, `test/sql/rls_initplan_ab_verify.sql` (both mention `plan_json`) and every
  source pin of the deleted code are repointed, never loosened (`grep -rn` of each deleted literal over `test/` and `docs/` first).

### 3.4 Edge Functions
- `_shared/partial_day_loader.ts`: today's row comes from this IST week's week row only; the `user_progress` plan
  read, `PLAN_FALLBACK_CHUNK_SIZE`, `planRead`, `weekRowRead` and `PARTIAL_DAY_WEEK_ROWS` are deleted (B-pass 1 of
  Landing B: the week rows are now the one copy). A failed week read degrades to "no counts" for every user
  through the outer catch: the per-read fallback Landing B's B-pass added has no second source left, so this is the
  same isolation as the single plan read before Landing B (stated, round 4 P2-6). The `[partial-day] week-rows
  users=N` log line stays (renamed fields only if a test pins them). Deploys: workout-window-closing, streak-guardian (go).
- `restore-user-snapshot`: the `week_rows` path is what every new build sends. The flag-less path (an old build)
  keeps returning `workout_plan` from `plan_json` UNTIL the column drop (section 4): it is the old builds'
  compatibility, not the new client's old path, and it costs nothing once C4 nulls the column. No deploy needed
  in C2 unless a review finds a reason.

### 3.5 Records and docs (same PR)
`docs/architecture/sync.md` (the `plan_json` section rewritten: week rows are the schedule's cloud copy),
`lib/core/services/CLAUDE.md` row (switches gone), `supabase/functions/CLAUDE.md` (loader), `docs/sot_registry.yaml`
(plan-bundle entries: writer gone, readers repointed; `schedule_week_sync_state` loses "switch"), registry cites
remapped through difflib per commit, `docs/naming_conventions.md` (no new term expected), diagnose doc: none (not
a bug fix; P2-1 is a design rule of this landing), `project_*` retrospective at the end.

## 4. C3, and what Landing D must answer

- **C3 device check (founder):** web app (auto-deployed) and the new APK on each Android test device: launch,
  Train shows the plan, a swap on one device appears on the other after a launch, a completed day stays completed,
  restore on a fresh sign-in shows the whole history. The founder confirms every test device runs the new build.
- **Landing D (`docs/plans/oi530-landing-d-cleanup.md`, own ×2 review, starts after C3):** null `plan_json` and the
  column drop (parent plan 5.7 step 4), the three strippers, the EF flag-less `workout_plan`, `SyncSkipDomain.plan`,
  `backups/live_schema_columns.json`. Questions rounds 1-2 raised that it must answer: (a) a cleanup gate that holds
  after the flip (key coverage of the frozen bundle by week rows plus the founder's confirmation that every device
  launched the new build, not value equality; round 2 P1-1); (b) whether to delete orphan week rows at all: a
  device whose `schedWeek` index still holds a deleted week as confirmed never re-sends it while its stored manifest
  keeps listing it (round 2 P2-1), so a delete needs a `sync_epoch` bump after it, or no delete (readers already
  ignore unlisted weeks); (c) the deploy order for the column drop: every function that selects `plan_json`
  (`restore-user-snapshot`'s flag-less path; the loader if it still does) is deployed without it BEFORE the column
  goes, after reading the live versions (round 2 P2-8); (d) an account whose bundle first appears after the backfill
  (an old build created it) has no plan row until a new build of that user pushes, so `_restoreScheduleWeeks`
  restores nothing for it (`sync_sched_weeks.dart:79-83`): Landing D re-runs the idempotent backfill (DO NOTHING)
  before nulling the column (round 3 P2-4). Until C3 is confirmed this is `blocked_on_user` (founder device
  confirmation), not a schedule.

## 5. Order of the live steps around the merge

1. Merge-ready FIRST (round 2 P2-3): the backfill and check files are committed in the PR; `sh scripts/land_pr.sh
   <pr> --ci-only` green on the FINAL head, `git fetch origin main && git merge-base --is-ancestor origin/main HEAD`
   true right before step 2 and again right before step 3 (round 4 P2-1: `land_pr.sh` syncs with `main` on every run,
   `land_pr.dart:342`, `:391-403`, so a moved `main` would add a merge commit and a CI run between the apply and the
   merge; if `main` moved, sync, re-run `--ci-only`, and use the re-backfill recipe below), B-pass accepted, record converged and committed on that head (so step
   3's CI wait is one poll). Nothing is committed between step 2 and step 3 (round 3 P1-1).
2. Founder go: run the shell rehearsal on the committed files once more, then `execute_sql` the committed backfill
   file (sha256 checked), then the committed check file (every count 0). Founder's devices idle.
3. Merge at once (`sh scripts/land_pr.sh <pr>` on the same head, one CI poll): the web app deploys from `main`.
   If the merge cannot follow within the hour, or a check fails, re-backfill before merging: `DELETE FROM
   user_schedule_weeks; DELETE FROM user_workout_plan;` then the committed backfill file again (execute_sql on the
   founder's go; safe ONLY before the merge, while no device pushes week rows: the tables were empty before step 2
   and the step-2 counts show only backfilled rows), then the check file.
3b. After the merge: the apply (time, sha256, counts) is recorded in the first commit of the Landing D branch
   (OI-530 entry + Landing D's record), a tracked-file change that needs its own PR (round 4 P2-4); until then it
   lives in the session's task board and the OI-530 board text is updated in that commit.
4. Founder builds and installs the APK (the founder initiates APK builds); C3.
5. Founder go: deploy workout-window-closing and streak-guardian (loader change), AFTER the devices run the new
   build (round 1 P2-2): until then the deployed loader (v24/v35, env unset) reads the bundle, which an old build
   still writes; after it, the week rows, which every new build writes. Either order leaves one side's reminder
   counting from a stale copy for the window; this order keeps the old devices' reminders right.
6. Landing D (section 4).

Between 2 and 3 an old build may still change the bundle; the window is minutes and the founder's devices are idle.
A web tab still running the old build after the deploy keeps writing the bundle until it reloads (section 6).

## 6. Residues (stated, not findings)

- Until a device runs the new build it neither sends nor reads week rows; schedule edits between it and an
  updated device do not meet (founder decision; pre-launch test accounts only).
- An old web tab open across the deploy writes the bundle until reloaded; after C4 those writes refill `plan_json`
  for that user (inert for new builds; cleared again by C5's column drop).
- On a device with no stored manifest, a week whose upsert can never be accepted keeps the plan row back (the
  null-manifest rule, 3.1) until that week confirms; every failed week reports through the skip index's
  `reportFailure` -> `_reportSyncFailure`, so it shows in `client_errors` (round 2 P2-2). Today the same week
  fails the whole bundle.
- First launch of the new build on a device whose `schedWeek` index is empty pushes every week once (the founder's
  account: about 927 KB in ~20 KB rows, once), then only changed weeks.
- Two devices: the plan row is last-writer-wins, so a device that has not pulled since another device added a week
  can push a manifest without it (parent design; the new rule pushes the plan row more often). Readers then ignore
  that week until a device lists it again; C4's orphan delete is gated on the report above (round 1 P2-4).
- Backfill then an old build edits the bundle before that device runs the new build (the web merge is minutes
  away; an Android test device can lag until the founder installs the APK): the week rows miss that edit, and the
  new build's first launch PULLS before it pushes (round 3 P2-3). Row content survives (the merge keeps a local
  completed day and a local rest row, L1; local swaps win on a newer arrangement, L3; the push then re-sends every
  week whose fingerprint differs), but two things can be reverted by the stale copy, as a stale bundle can revert
  them today: a same-phase plan restart (`PlanWindowReanchor` keeps a local window only when its phase is greater)
  and a day deleted locally but not yet pushed (the merge refills it). So between step 2 and installing the new APK
  the founder makes no schedule or plan change on an old build (the web app, already new, is the one to use);
  test accounts only, pre-launch.
- No kill switch after the flip (§4.6 step 4). Rollback is WEB-ONLY (an installed APK cannot be reverted; round 3):
  revert the merge (web) + redeploy the previous loader
  (v24/v35 sources, main `273b5f06`); before C4 the bundle still exists but is stale since the merge, and a reverted
  build re-sends it from local Hive on its next plan push (offline-first: Hive is the truth), after a `sync_epoch`
  bump (`docs/operations/SYNC_EPOCH_RESYNC.md`) so no device skips the re-send on a stored bundle fingerprint
  (round 2 P2-9).

## 7. Tests (each mutated once; rule 21)

- C1: `test/sql/oi530_backfill_local.sh` (cases above) + the Dart parity test; mutants: drop `pg_input_is_valid`
  (statement aborts on `2026-02-30`), `DO UPDATE` instead of `DO NOTHING` (existing row changed), keep JSON-null
  days, Sunday to the following Monday (`+ 1 day`).
- 3.1 plan-row rule (above), including the null-manifest case.
- `restoreWorkoutPlanForSyncDomain` runs a FULL week-row restore (request recorder: a `user_workout_plan` read and
  an unbounded `user_schedule_weeks` read, no watermark); the legacy restores make ONE `user_progress` read and
  take the plan from week rows (recorder; mutant: re-add the bundle consumption). `sched_week_restore_test.dart`
  covers ghost days and completed-preserve on the week path (add the case if missing).
- `clearAll` still deletes the stored bundle fingerprint (`SyncSkipDomain.plan` kept, section 8).
- 3.2/3.3: the switch-OFF byte-identity tests of Landing B are deleted with the switches; the ON tests become the
  only path. New: a restore with no `user_workout_plan` row and a bundle present restores nothing from the bundle
  (it is no longer read; mutant: re-add the bundle read); the reconciler never selects `plan_json` (request
  recorder); `_syncWorkoutPlan` sends no `user_progress` request (recorder; mutant: restore the upsert).
- 3.4: loader tests rewritten for the week-row-only read: today's row from the week row; no week row = not counted;
  a failed week read = empty map; the request recorder sees no `user_progress` read. Mutants: drop the week read
  (nothing counted), Monday off by a week (`+7`), read `user_progress` again (recorder).
- Failure scope: a failed week read during a full restore reports `restore_workout_plan` and the restore marker
  does not settle (`kStreakCriticalRestoreOpTypes`; mutant: report under another op type), round 4 P2-3.
- A stored `enable_sched_week_push = false` / `enable_sched_week_restore = false` in `configBox` changes nothing:
  the push still sends week rows and the restore still reads them (round 4 P2-7).
- The single-call request body is exactly `{week_rows: true}` (request recorder; mutant: send `{}`), round 3 P2-8.
- The manifest order: the golden compares the exact list, so an unsorted manifest fails it; the "drop ORDER BY"
  mutant is NOT listed (Postgres may return DISTINCT output sorted anyway, so it can survive as an equivalent).
- The full suite on CI (plan-generator sweeps ran) before each review with a diff.

## 8. Decisions after review round 1
- `SyncSkipDomain.plan` stays until Landing D (the `clearAll` loop and the value-count pins depend on it; no
  writer).
- The EF flag-less `workout_plan` stays until Landing D (old builds' `_kSingleCallBundleKeys` check needs the key); no
  restore-user-snapshot deploy in C2.
- 3.1: a stored manifest lists only weeks the cloud holds (written after a confirmed plan-row push, or adopted
  from the cloud's plan row at `sync_sched_weeks.dart:67`); a MISSING one is the hole (P1-1), closed by the
  null-manifest rule.

## 9. Review dispositions
### Round 1 (context-blind Sonnet, 2026-11-29): not converged, 3 P1 + 5 P2
| # | Finding | Disposition |
|---|---|---|
| P1-1 | No stored manifest: the new rule shrinks the cloud manifest; C4 then deletes real weeks | FIXED in 3.1 (null manifest keeps the all-confirmed gate) + C4 orphan report; test + mutant |
| P1-2 | `restoreWorkoutPlanForSyncDomain` and the test seam not named | FIXED in 3.3 (callers keep the full restore; seam takes week rows; test files rewritten, named) |
| P1-3 | `pg_input_is_valid` needs PG 16+ | VERIFIED CLEAN: live 17.6, function present (SELECT) |
| P2-1 | `jsonb_each` on a non-object `schedules` can abort | FIXED (CASE guard); Monday via `date_trunc` kept |
| P2-2 | Loader deploy before devices update | FIXED (deploy after C3, section 5) |
| P2-3 | Wire cost unchanged until C4 | STATED (3.3) |
| P2-4 | Last-writer-wins plan row | STATED (section 6), C4 gated on the orphan report |
| P2-5 | Test gaps (sync-domain, legacy recorder, null-manifest mutant, differing DO NOTHING fixture, two test/sql pins) | FIXED in sections 2, 3.3, 7 |

### Round 2 (context-blind Sonnet on the revised plan, 2026-11-29): not converged, 1 P1 + 9 P2
| # | Finding | Disposition |
|---|---|---|
| P1-1 | C4's "check query = 0 mismatches" gate cannot hold after the flip | FIXED: the check runs only before the merge (section 2); C4's gate moves to Landing D (section 4 (a)) |
| P2-1 | A deleted orphan week the device holds as confirmed is never re-sent while still listed | MOVED with C4 to Landing D (section 4 (b)); the reset-test-user skill enumerates tables live and signs out first (verified), so it leaves no stale confirmed state |
| P2-2 | Null manifest + a never-accepted week blocks the plan row | STATED residue (section 6), with its telemetry path |
| P2-3 | CI wait between backfill and merge; DO NOTHING cannot refresh | FIXED: merge-ready first, re-backfill recipe (section 5) |
| P2-4 | Unnamed tests that pin the deleted code | FIXED: named in 3.3 |
| P2-5 | Duplicate seam; helper must build the plan row; `no_plan_json` dead | FIXED in 3.3 |
| P2-6 | Backfill fixtures (existing plan row, null-only week); parity not enforced | FIXED in section 2 (golden on both sides) |
| P2-7 | SQL valid; prefer isodow over `date_trunc` | FIXED (isodow Monday) |
| P2-8 | C5 deploy order and live versions | MOVED to Landing D (section 4 (c)) |
| P2-9 | Rollback needs a `sync_epoch` bump | FIXED (section 6) |
| split | Rounds 1-2 kept finding material issues in C4/C5 | §4.12.1 split: C4/C5 -> Landing D after C3 |

### Round 3 (context-blind Sonnet on the split plan, 2026-11-29): not converged, 1 P1 + 8 P2
Backfill SQL and the plan-row rule verified equivalent / correct; no forgotten restore entry point.
| # | Finding | Disposition |
|---|---|---|
| P1-1 | Migration gates force a commit after the apply: new head, another CI run between backfill and merge | FIXED: operator SQL committed in the PR, applied byte-identical (sha256), no commit between apply and merge (sections 2, 5) |
| P2-1 | Parity test cannot see the JSON-null filter (it is in `_syncWorkoutPlan`'s loop) | FIXED: `SchedWeekRows.collectSchedules` extracted, parity runs it |
| P2-2 | Check query is prose, one direction | FIXED: committed SQL file, both directions + plan-row columns + Monday check |
| P2-3 | First pull before first push can revert a same-phase restart / refill a local delete | STATED (section 6) with the founder rule (no schedule edits on an old build until the APK is installed) |
| P2-4 | Bundle created after the backfill has no plan row | MOVED to Landing D (section 4 (d): re-run the idempotent backfill) |
| P2-5 | More tests pin the deleted code | FIXED: named in 3.3; the local measurement test stays out of the PR |
| P2-6 | `restoreLightweightAlways` second branch; `_kSingleCallBundleKeys`; failure scope | FIXED/STATED in 3.3 |
| P2-7 | Ship-dark entries go to `resolved:` | FIXED in 3.2 |
| P2-8 | Mutants: single-call body, ORDER BY, loader | FIXED in section 7 |

### Round 4 (NARROW, context-blind Sonnet, 2026-11-29): CONVERGED, 0 P0 / 0 P1, 8 P2
| # | Finding | Disposition |
|---|---|---|
| P2-1 | `land_pr.sh` syncs with main; a moved main adds a commit + CI between apply and merge | FIXED: ancestor check before apply and before merge, recipe if main moved (section 5) |
| P2-2 | `IS DISTINCT FROM` for nullable dates; empty-tables precondition inside the transaction | FIXED (section 2) |
| P2-3 | Failure-scope claim true but untested | FIXED (test, section 7) |
| P2-4 | Flip commit is not the merge sha; the post-merge record needs a PR | FIXED (3.2, step 3b) |
| P2-5 | `collectSchedules` must keep the prefilter + copy; parity fixtures | FIXED (section 2) |
| P2-6 | Loader loses its per-read isolation | STATED (3.4), log line kept |
| P2-7 | No test that stored switch values are inert | FIXED (section 7) |
| P2-8 | `_restoreWorkoutPlan` duplicates `_restoreScheduleWeeksReported` | FIXED: deleted, callers repointed (3.3) |
