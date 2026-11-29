---
branch: oi530-plan-json-measure
plan: docs/plans/oi530-landing-d-cleanup.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi530-landing-d-bpass.md
---

# Plan Review — OI-530 Landing D (retire the plan bundle: back up, null, drop `user_progress.plan_json`)

- **Scope of this merge:** the CODE half of `docs/plans/oi530-landing-d-cleanup.md`: `restore-user-snapshot`
  never reads `plan_json` (static `workout_plan: []` slot, the Landing A switch removed), `SyncSkipDomain.plan`
  retired (`kRetiredSkipIndexKeys`), the reviewed operator SQL (top-up, cleanup gate, late-write recipe), the two
  migration DRAFTS and their local rehearsal, docs and records. No live change: every live step (L0-L6) follows the
  founder's APK and C3 check, each with its own go.
- **Founder decisions (2026-11-29 ~09:45 IST):** D code first, then one APK, no APK after it; keep orphan week rows;
  back up privately, then null and drop; the reminder loader deployed after a fresh review (done 09:54 IST).
- **Blast radius:** `platform` (sync, Edge Function, schema drafts).
- **Plan rounds:** 3 context-blind Sonnet rounds: round 1 full (0 P0/P1, 7 P2, 3 P3), round 2 full on the revised plan
  (0 P0/P1, 4 P2, 5 P3), round 3 narrow on the text rounds 1-2 changed (converged: 3 P2 on test design, 4 P3, all
  folded). Dispositions in the plan, section 7.
- **B-pass:** ACCEPTED (`docs/reviews/oi530-landing-d-bpass.md`): two context-blind seats on the CI-green head
  `e44c7ec0`, then a fresh delta seat on the folds (`cda0fd0e`), then a final narrow seat on the delta folds
  (`80d38d49`); no P0/P1 in any; 13 findings (2 P2, 11 P3), all terminal in
  `docs/audit/oi530-landing-d-bpass.closure.yaml`. The P2s were rehearsal gaps (gate clauses without a damage case;
  the recipe's report unasserted): every gate and guard clause now has its own case and mutant (39/39 killed).
  Migration drafts A and B and the gate never changed. The last fold (E1, one DROP moved before `BEGIN`) is
  mutation-proven (R7, `R_marker_drop_in_tx`) and not re-reviewed.

## Ground truth verified (this session, SELECT only, 2026-11-29)
- 25 non-null `plan_json` rows (all qualifying), 1811 kB; 150 week rows and 25 plan rows, every one at
  `updated_at = 2026-11-29 03:49:19.856113+00` (T0); 0 rows pushed since the merge.
- The Landing C check re-run at 10:07 IST: c1-c4 all 0; bundle-set hash H = `d7d7dc6348f249f49cd79b3f7123c8f4`
  (same at 10:07:17 and 10:07:28 IST).
- `user_progress`: `user_id` unique, FK `users(id) ON DELETE CASCADE`; `users.id` FK `auth.users(id) ON DELETE
  CASCADE`; no trigger, no publication; `plan_json` is `jsonb`, no `pg_depend` row, policy or index on it.
- Schema `private`: no tables, no USAGE for anon / authenticated / service_role; no default ACL for it, none global.
- No Edge Function secret `RESTORE_SINGLE_PLAN_READ_OFF` / `PARTIAL_DAY_WEEK_ROWS`.
- Live functions: restore-user-snapshot v18, workout-window-closing v25, streak-guardian v36.

## History: Landing C (merged as PR #367, main `1cafb25f`; record as it stood at that merge)

Front matter then: `plan: docs/plans/oi530-landing-c-flip.md`, `review_rounds: 4`, `verdict: converged`,
`bpass: accepted`, `bpass_review: docs/reviews/oi530-landing-c-bpass.md`.

**Landing C apply (recorded here per that plan's section 5 step 3b):** 2026-11-29 ~09:18 IST via `execute_sql` on the
founder's go; sent text sha256 `0c69e7cf987687b56009e7b76ad7f3ea83cd87c3415bf32f57b080110f8d1ac4` =
`test/sql/oi530_week_rows_backfill.sql`; check sha256 `b94cf46673794c6f3860ee9592a52e6f2c12a13bcace2104b3c9ad8ba9d4b683`
= `test/sql/oi530_week_rows_backfill_check.sql`, c1-c4 all 0; 25 bundles, 1034 entries, 150 week rows, 25 plan rows.
Reminder loader deployed 09:54 IST (workout-window-closing v25, streak-guardian v36) after a fresh delta review.

### Plan Review — OI-530 Landing C (backfill, switch on, plan bundle removed)

- **Scope of this merge:** Landing C of `docs/plans/oi530-landing-c-flip.md`: the reviewed backfill SQL
  (`test/sql/oi530_week_rows_backfill.sql`, applied by `execute_sql` on the founder's go right before the merge),
  the flip (the Landing B switches deleted, the week rows always on), the plan-row rule for a failing week, and the
  plan-bundle upload and read paths removed. The cleanup after the device check (null `plan_json`, orphans, the
  column drop) is Landing D, after the founder's C3 confirmation.
- **Founder decisions:** one release (2026-11-29); the web app deploys from `main` on every push (`vercel.json`).
- **Blast radius:** `platform` (sync, Edge Function, data).
- **Plan rounds:** 4 context-blind Sonnet rounds, each on the revised plan (round 1: 3 P1; round 2: 1 P1, then the
  §4.12.1 split of C4/C5 into Landing D; round 3: 1 P1; round 4 narrow: converged). Dispositions in the plan,
  section 9. This landing flips ship-dark switches, so it carries the full ×2 (not the ship-dark single round).
- **B-pass:** ACCEPTED (`docs/reviews/oi530-landing-c-bpass.md`, two context-blind seats on the CI-green head
  `94eb3a0a`): no P0/P1; 7 findings (2 P2, 5 P3), all terminal in `docs/audit/oi530-landing-c-bpass.closure.yaml`. The P2s
  are fixed with mutants: the reminder loader now honours the plan row's manifest, and the rehearsal protects every
  check clause. The backfill also copies a window date only when it is a JSON string.

#### Ground truth verified for Landing C (that session, SELECT only)
- Postgres 17.6 (`server_version_num` 170006), `pg_input_is_valid` present.
- 25 `user_progress` rows with a non-null `plan_json`; `user_schedule_weeks` and `user_workout_plan` empty.
- No SQL function, view or cron job reads `plan_json`.
- Backfill SQL run on a local `supabase/postgres:17.6.1.084` copy: Sunday files under its Monday, invalid keys and
  JSON-null days skipped, a null plan and an array `schedules` skipped.


## History: Landing B (merged as PR #366, main `273b5f06`; record as it stood at that merge)

- **Scope of this merge:** Landing B of `docs/plans/oi530-per-day-schedule-sync.md` (5.1-5.6): migration 192
  (applied live on the founder's go, 2026-11-28 23:27 IST), the week push, the restore + launch pull, the Edge
  Function half. Every switch default OFF: `enable_sched_week_push`, `enable_sched_week_restore` (client),
  request flag `week_rows` (sent only with the restore switch), env `PARTIAL_DAY_WEEK_ROWS`. Landing C (backfill,
  flip with full x2 review, old path removed, cleanup) is separate.
- **Blast radius:** `platform` (`scripts/blast_radius_from_diff.dart` over `origin/main..HEAD` paths).
- **Plan rounds:** 8 context-blind rounds on the plan (converged at round 8; dispositions in the plan, section 6).
- **Build round (§4.12.4 ship-dark):** one context-blind Sonnet reviewer on the CI-green head `ca00b10f`
  (diff `25382f4f..ca00b10f`, lenses L1, L2, L9, L10, L11, L14, L15, L17): **converged**, no P0/P1, five P2.
  Dispositions in `docs/audit/oi530-landing-b-build-review.closure.yaml`: P2-3 (loader falls back when the week
  row has no row for today) and P2-4 (an over-cap body is never read) fixed with mutated tests; P2-2 verified
  clean on live data (0 of 1034 keys); P2-5 by design, precondition written on the switch; P2-1 (plan row
  blocked by one failing week, masked by the dual write) written into the plan as required before Landing C
  step 3.
- **B-pass:** **accepted** (`docs/reviews/oi530-landing-b-bpass.md`, one fresh context-blind Sonnet seat on
  `97a25f1a`): no P0/P1, three P2. #2 (a failed week read turned the loader off for everyone) and #3 (the launch
  plan-row watermark advanced while a phase advance pinned the window) fixed with mutated tests; #1 (a stale
  week row that has today's key) by design: `PARTIAL_DAY_WEEK_ROWS` turns on only with Landing C step 3, the
  precondition is written on its ship-dark entry and the loader's over-claiming comment is reworded.

### Ground truth verified (this session)
- Live after the apply: both tables exist, RLS on, own-row policies only (no delete), anon has no privilege,
  authenticated has no TRUNCATE/REFERENCES/TRIGGER, both touch triggers enabled, both tables empty (SELECT only).
- Writers/readers by file: push `sync/sync_workout.dart` `_pushScheduleWeeks` (from `_syncWorkoutPlan` only);
  restore `sync/sync_sched_weeks.dart` `_restoreScheduleWeeks`; boot heal `plan_integrity_reconciler.dart`
  `reconcile` -> `scheduleWeeksBundle`; EF `restore-user-snapshot/restore_reads.ts` READS (last two tuples),
  `_shared/partial_day_loader.ts`.

### Deviations from the plan (stated for the build round)
- Timing pin (plan 7): the test seeds the post-`generateAndSchedule` state and runs `syncWorkoutDataNow`,
  instead of running `generateAndSchedule` itself; the fan-out mutant reddens it.
- Reconcile source: a source pin (the switch branch calls `scheduleWeeksBundle` before the `plan_json` read)
  plus a behaviour test of `scheduleWeeksBundle`.
- OI-532 pending-swap marker (plan 7 "merge rules"): read only by `_restoreScheduledWorkouts` (step B), which
  this landing leaves unchanged; neither the bundle merge nor the week merge consults it, so both paths agree.
- The single-call restore consumes the EF week rows (`preFetchedPlanRows` / `preFetchedWeekRows`), so the
  flag saves the two reads; the plan named the flag, not the consumption.
- RLS case (e): an UPDATE-policy-only loosening is not reddened, because Postgres applies the SELECT policy to
  the rows an UPDATE's WHERE reads (an equivalent mutant here); the SELECT-policy mutant is.
- `test/contracts/sync_noop_trigger_tables_test.dart` was red from the push commit `f9880f8d` until `298fff3e`
  (classified there); found by running it, before CI.

### Mutations (rule 21)
- Migration 192 local harness: 17 mutants, all killed. Push: 4. Restore: R1-R6, launch wiring, watermark write.
- Edge Functions: 5 (restore_reads) + 5 (partial_day_loader). Client single-call: 3 (one re-run as a
  compiling mutant after the first form was a compile error). Migration 192 no-op pin: 1 (restored by `cp`,
  ledger hash re-verified). B-pass folds: 3 killed, 1 recorded survivor (the review file lists them).

### History: Landing A (merged as PR #364, main `25382f4f`; record as it stood at that merge)

- **Scope of this branch:** Landing A only (`docs/plans/oi530-landing-a-one-plan-read.md`). The wider plan
  `docs/plans/oi530-per-day-schedule-sync.md` (Landings B/C, schedule sync by week row) is committed here as a
  design document; it converged at review round 8 (draft 8) and no B/C code is in this commit range. Split under CLAUDE.md §4.12.1.
- **Blast radius:** `platform` (`scripts/blast_radius_from_diff.dart` over the branch paths).
- **Founder decision:** Option C + the quick win, 2026-11-28. EF deploy needs its own go (§4.3).

### Rounds (context-blind Sonnet reviewers, each verified claims against code; rounds 1-2 also read the live DB, SELECT only)

| Round | Reviewed | Verdict | Landing-A findings | Disposition |
|---|---|---|---|---|
| 1 | whole plan, draft 1 | not converged (2 P0, 8 P1 — B/C) | #8: the EF change is not a one-line edit (READS run concurrently); stripping `plan_json` breaks no client reader (verified) | folded: placeholder slot + pure post-step |
| 2 | whole plan, draft 2 | not converged (7 P1 — B/C) | #6: a post-step append reorders the golden's keys; H-1 header; rollback needs the slot. #8: the lightweight helper swallows a fetch failure to `[]` (would settle the streak marker over an unrestored row); sharing one row list is safe (`Map.from` copy) | folded: placeholder keeps the key position; strict shared fetch, op names kept |
| 3 | Landing A plan only | **converged** (P2 only) | copy before strip (the fake shares row objects); `singlePlanRead` defaults false so every existing test is the rollback mode; timing test per mode; registry range; switch doc; test locations | all folded (plan section 6) |

### Ground truth verified (this session)
- `restore_reads.ts` READS reads `user_progress` `*` (:54-55) and `plan_json` (:68-70); `assembleTables` assigns
  tables by input index; index.ts reads nothing from `user_progress[0]` after assembly.
- Client readers: `_restoreUserProgress` copies then removes `plan_json` (`sync_profile.dart:1105-1124`);
  `_restoreWorkoutPlan` reads only `rows.first['plan_json']` (`sync_workout.dart:1556`).
- Legacy paths: `restoreFromCloud` and `restoreFromCloudForUser` step A each issued two `user_progress` reads.
- Found while building (a test caught it): a PostgREST builder sends a new request every time it is awaited, so a
  cached builder still made two reads; the shared read is an async closure's Future
  (`sync_service.dart` `_legacyPlanAndProgressRestores`).

### Mutations (rule 21)
- EF: (1) issue the skipped request anyway, (2) skip the strip, (3) derive from the wrong table: each reddened
  3 of 25 `restore_reads_test.ts` tests.
- Client: (1) swallow the shared-read error (the marker test reddened), (2) ignore the kill switch (the
  switch test reddened); the builder-caching defect itself reddened the request-count test before the fix.

### B-pass
- `docs/reviews/oi530-landing-a-bpass.md`: one fresh Sonnet seat on `a23e72622eed`; 3 P2 registry cites (the
  TS file's sibling cites not shifted), all fixed; reviewer mutants M1-M3 each reddened a test.

### Deploy (founder go 2026-11-28)
- `restore-user-snapshot` v16 -> v17 at 22:16 IST from `251f4858` (host-shell `emit_payload --auto` +
  `deploy_via_api`, verify_jwt true, 4 files). Before: live v16 decoded files equal `main` `bde20648` (4/4) =
  rollback source. After: decoded v17 files equal `251f4858` (4/4); anon-Bearer boot-verify = the module's own
  401 `{error: unauthenticated}`.
- Real-token check (founder, iPhone Safari, web build 1.0.0+51): two restores, both 200, 240,663 bytes (v16
  restores of the same size class were 333-336 KB), `restore_timings` with no `workout_plan_ms` (the plan read
  is skipped). The first load hung on the splash: telemetry shows a sign-out followed by a fresh OAuth session,
  then `HiveError: Box not found` across restore writers and providers = OI-526 (session close gap), not this
  change (the EF changes only which rows the server reads). A fresh tab loaded Home.
- Rollback: `RESTORE_SINGLE_PLAN_READ_OFF=true` (no redeploy) or `deploy_via_api.js --rollback
  restore-user-snapshot bde20648`.
