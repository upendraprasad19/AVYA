---
source: CLAUDE.md §4 + §15
migrated: 2026-05-18
status: scaffold
---

# Sync + Data Architecture — Reference

> Cross-cutting concern. Fetch via Read when working on sync, Hive contracts, or restore-completeness.
> Root CLAUDE.md contains pointers but not the full content.

## Overview — Offline-first architecture

```
┌─────────────────────────────────────────────────────┐
│                    FLUTTER APP                       │
│                                                      │
│  ALL reads/writes → Hive (LOCAL-FIRST)               │
│  Zero latency. Works fully offline.                  │
│                                                      │
│  SEED DATA (bundled JSON in APK):                    │
│    assets/data/exercise_library.json (200+ exercises)│
│    assets/data/food_database.json (1444 foods)        │
│    → Parsed into Hive on first launch                │
│                                                      │
│  SYNC TO SUPABASE:                                   │
│    Immediately: custom foods/exercises (community)    │
│    Every app launch: pushSnapshot() (AI context)     │
│    Daily (app launch if >1d): full sync all logs     │
│                                                      │
│  RESTORE (new device):                               │
│    Login → pull from Supabase → populate Hive        │
│    ALL users: full history (storage per user ~1-2MB)  │
│                                                      │
│  SUPABASE ROLE (NOT primary DB):                     │
│    • Auth (Supabase Auth)                            │
│    • Backup + cross-device restore                   │
│    • AI training corpus (snapshots, conversations)   │
│    • Community DB growth (custom foods/exercises)     │
│    • Subscription verification                       │
└─────────────────────────────────────────────────────┘
```

### Hive Boxes
| Box | Contents |
|-----|----------|
| `userBox` | user profile, preferences, progress |
| `workoutBox` | workout_logs, scheduled_workouts, templates, exercise_logs |
| `nutritionBox` | nutrition_logs, saved_meals |
| `healthBox` | weight_logs, measurements, streaks, sleep_logs |
| `exerciseBox` | exercise_library (seeded from bundled JSON) |
| `foodBox` | food_database (seeded from bundled JSON) |
| `customBox` | user_custom_exercises, user_custom_foods |
| `coachBox` | ai_coach_interactions, coaching_notes |
| `syncBox` | last_sync_timestamps + `pending_sync_<id>` rows (the retry queue — **corrected 2026-09-16**: this row said "planned, not yet implemented" for months after `lib/core/services/sync_queue.dart` shipped; see that file's header for the drain triggers and diagnose docs/diagnoses/ for the auto-drain gap this same date closed) |
| `configBox` | subscription status, feature flags, app config |

#### SyncBanner display policy (2026-09-17)

The "N changes waiting to sync" count is NOT the raw queue depth: it shows
**pending ops older than the 6-minute grace window**
(`syncBannerGraceWindow` in `lib/shared/providers/sync_state_provider.dart`,
applied by one state funnel `_stateFor` behind the
`disable_sync_banner_grace` kill-switch — which restores the raw count).
Rationale: a login-time `user_progress` version conflict enqueues an op
that the next 5-min auto-drain tick typically self-heals (observed live
2026-09-17, test2/web: enqueue 23:17:40 IST → cleared 23:22:38 IST); the
banner flashing for that window reads as an error when nothing needs the
user. Consequence: the banner can **undercount** transiently (an aged op
succeeds while a young op is still queued) — the intended tradeoff. The
manual **Retry** tap issues a FORCED drain (`drain(force: true)`,
`disable_sync_force_retry` kill-switch): it retries ops even inside their
backoff window, so the tap can never be a silent no-op; auto drains
(app-launch, connectivity, 5-min timer) stay unforced.

**`SyncPaused` (e5b2a9, 2026-10-01):** the same `_stateFor` funnel checks
`SyncRetryController.instance.paused` FIRST — while a push retry is pending after an
outage-shaped failure the banner reads "Sync paused — your data is safe" (one line)
and outranks the queue states; its tap calls `retryPausedSync()` (retry controller; the
queue drain only when the queue holds work, and nothing at all inside the 10 s cooldown).
See "Outage resilience" below.

#### workoutBox Key Patterns
| Key Pattern | Value |
|-------------|-------|
| `schedule_YYYY-MM-DD` | Schedule entry (type, status, workout_name, exercises, week) |
| `exercise_log_index_YYYY-MM-DD` | List of exercise log IDs for that date |
| `exlog_<timestamp>_<hash>` | Exercise log: exercise_name, logging_type, weight_kg, reps_completed, sets_completed, volume_kg (no stored is_pr since OI-538 4e-i-b3-ii-b) |
| `wlog_<timestamp>` | Workout log: workout_name, date, duration_seconds, sets_completed |
| `tmpl_<uuid-v4>` | Workout template (single-day) — fields: id, name, exercises[], exercise_count, type:'template', assigned_days:[int], created_at. OI-252 (2026-09-27): the uuid is client-minted ONCE at create time (`WorkoutWriteService.newTemplateKey()`), never re-derived from name/content — stable across rename/delete/recreate. Supersedes the legacy `tmpl_<ms>` / `tmpl_<nameHash>` schemes (`TemplateIdentityMigrator` rekeys any surviving legacy row). Delete is a rename-on-delete tombstone (`deleted_at` set server-side), not a row drop. A coach split (from the `createCustomTemplate` tool) is N independent rows named `<name> - <dayName>`, with `created_at` one millisecond apart so the library lists them in day order; nothing links them (Landing 2b, `9d4e1b`: the `group_*` fields a split once carried were Hive-local and a restore dropped them). `assigned_days`, `source`, `updated_at` and `exercise_count` are Hive-local too (since OI-771, `6d2f94`, the restore keeps `assigned_days` and `updated_at`, and counts the exercises anew): the push sends `id, user_id, name, workout_type, source ('user'), is_active, created_at, last_used_at`. |

## Sync schedule + SoT rules

| When | What | Where |
|------|------|-------|
| Immediately | Custom foods/exercises added | → Supabase (community contribution) |
| Immediately (fire-and-forget) | Every nutrition mutation (log meal, water, urine, edit/delete food, scan meal save, barcode save, custom exercise create) fires `SyncService.syncNutritionData()` + `pushSnapshot()` | → Supabase + AI snapshot |
| Immediately (fire-and-forget) | Every workout mutation (complete, edit log, template save/delete, schedule change) fires `SyncService.syncWorkoutData()` + `pushSnapshot()` | → Supabase + AI snapshot |
| Every app launch | user_daily_snapshot (AI context) via pushSnapshot() | → Supabase |
| Daily 11PM IST | coaching_notes extraction — watermark-bounded (conversations since the last successful extraction, NOT "that day's"; single-owner a2b-1, 2026-09-27) + metered 1/6h via `consume_quota` | → Hive + Supabase |
| Daily (app launch if >1d) | Full sync: all logs, progress, preferences | → Supabase |
| (removed by default, OI-568; old body behind `disable_community_pull_removal` until OI-570) | Check for new approved community items (own-only access rules: it could only read the user's own rows) | ← Supabase → Hive |
| On restore | Pull full history (all users) | ← Supabase → Hive |

### Fire-and-Forget Sync Pattern
All mutation paths use `unawaited()` from `dart:async` to push changes without blocking UI:

```dart
import 'dart:async';
import 'package:icanbefitter/core/services/sync_service.dart';

// In any mutation (logFood, addWater, saveMeal, completeWorkout, etc.):
await hiveBox.put(key, value);            // 1. Hive-first (blocking)
ref.invalidate(dependentProvider);        // 2. Refresh UI (blocking)
unawaited(SyncService.instance.syncNutritionData());  // 3. Push to Supabase (background)
unawaited(SyncService.instance.pushSnapshot());       // 4. Refresh AI context (background)
```

**Never `await` the sync calls** — they must not block the UI. Failures are logged via `debugPrint` inside the service and silently ignored; the local Hive write is the source of truth. Use `syncWorkoutData()` for workout mutations and `syncNutritionData()` for nutrition mutations (parallels the workout method, syncs `nutrition_logs` + `water_logs` in one batch).

### Sync Deduplication Rules
- **Streaks:** `onConflict: 'user_id,week_start'` (UNIQUE constraint in DB). Restore dedupes by `week_start` — cloud row replaces local if conflict found. Never dedup by cloud `id` alone (causes same-week duplicates).
- **Workout logs/exercises:** Upserted by deterministic UUID (`_deterministicId(localKey)`). Safe for re-sync.
- **Water logs:** `onConflict: 'user_id,date'` (UNIQUE constraint added migration 013). One row per user per day.
- **Scheduled workouts:** `onConflict: 'user_id,scheduled_date'` (UNIQUE constraint added migration 013). One schedule per user per date.

### Sync skip pattern: `SyncSkipIndex` (day-swapper + sync-load batch — supersedes the per-domain OI-204 fingerprint code)

**Problem this closes (OI-204, diagnose `d3f8a6`):** a coalesced, fire-and-forget sync entry
(`syncWorkoutData()` / `syncNutritionData()`, fired after every single mutation) re-walked the
caller's **entire** historical Hive log on **every** call — not just what changed since the
last successful push — and `await`ed a network upsert per row, sequentially. As a user's
history grew, a single pass routinely took 14-40s, tripping `SyncService.restoreOpTimeout`
(45s, diagnose `b7e4c1`).

**1. The one helper — `lib/core/services/sync/sync_skip_index.dart`.** Every history push in
the sync layer now goes through `SyncSkipIndex.pushIfChanged(rowKey, fingerprint, push,
{opType})`:
- Computes `fingerprint()` and compares it to the last CONFIRMED value stored for `rowKey`; a
  match skips the push entirely (fail-open: a fingerprint-computation exception pushes anyway
  and records nothing).
- Owns the `push()` try/catch itself — the domain loop cannot record a row as sent after a
  swallowed failure, the exact false-skip gap the pre-`SyncSkipIndex` per-domain OI-204 code
  (three hand-rolled fingerprint indexes, one per domain, each with its own swallowing-catch
  bookkeeping) could reach. `push()` throwing, or returning `false` (unconfirmed), both forget
  any stored fingerprint for that row and leave it unrecorded for the next pass.
- **Owner check:** `_ownerChangedNow()` is checked before AND after every push; once true the
  index is `aborted` and pushes/writes no more for the rest of the pass (an in-flight
  sign-out/account-swap cannot leak a write across accounts).
- **Kill switch:** each `SyncSkipDomain` carries its own `configBox` flag (below); when set,
  `pushIfChanged` never reads or writes the fingerprint (push every row, verbatim pre-pattern
  behaviour), and `commit()` deletes that domain's stored index outright.
- **`forcePushKeys`** (constructor, default empty; B-pass R1-F1, diagnose `a9d3f6`): row keys
  that push even when their fingerprint matches the stored one — for a caller that KNOWS the
  cloud lost a row the index still records as sent. Its one caller is the scheduled-workouts
  FK self-heal (`sync_workout.dart` `_syncScheduledWorkouts` → `_syncWorkoutTemplates(forceKeys:
  {rawTemplateId})`), which forces exactly the missing template. Deliberately not the kill
  switch: a disabled index deletes itself at `commit`, which would re-push EVERY row of that
  domain on the next pass. A forced push still records its fingerprint on success.
- **`commit({required liveKeys})`** persists the index ONCE per pass: prunes rows not in
  `liveKeys`, writes Hive only when something changed (`_dirty`), and no-ops entirely once the
  pass is `aborted`.
- **First failure per pass, per DISTINCT opType (D13):** a domain that shares one index across
  several underlying tables (`customItem`, for both `user_custom_exercises` and
  `user_custom_foods`) can see two different `opType` overrides fail in the same pass — both are
  reported once each. A single-opType domain still reports exactly once per pass, matching the
  pre-`SyncSkipIndex` behaviour.
- `Gate G1` (`scripts/check_sync_hash_skip_atomicity.dart`) is a structural rule, not a hand
  count: every `.upsert(`/`.insert(` inside a Hive-row loop in `lib/core/services/sync/**` and
  `sync_service.dart` must sit inside a `pushIfChanged(` closure (a short allowlist covers the
  single-row steps and the coach loop, which skips by its own stamped cloud id), and no code
  outside `sync_skip_index.dart` may write a `*_payload_hash_index` key.

**2. The domain table.** The `SyncSkipDomain` values (`lib/core/services/sync/sync_skip_index.dart`),
each `(indexKey, killSwitchKey, opType, box)`:

| Domain | Hive index key | box | Kill switch | Wraps |
|---|---|---|---|---|
| `sched` | `sync_sched_payload_hash_index` | workout | `disable_sched_hash_skip` | `_syncScheduledWorkouts` (`sync_workout.dart`) |
| `exlog` | `sync_exlog_payload_hash_index` | workout | `disable_exlog_hash_skip` | `_syncExerciseLogs` (`sync_workout.dart`) |
| `nlog` | `sync_nlog_payload_hash_index` | nutrition | `disable_nlog_hash_skip` | `_syncNutritionLogs` (`sync_nutrition.dart`), legacy mode only (`_syncNutritionLogsLegacy`) |
| `nslot` | `sync_nslot_payload_hash_index` | nutrition | `disable_nslot_hash_skip` | `NslotEngine.push` (`nutrition_slot_engine.dart`), op `sync_nslot_put` — SoT `nutrition_slot_sync`; a slot whose payload matches is skipped, the ledger decides put vs delete |
| `wlog` | `sync_wlog_payload_hash_index` | workout | `disable_wlog_hash_skip` | `_syncWorkoutLogs` (`sync_workout.dart`) — SoT concept `sync_workout_log_payload_hash_index` (the Hive key stays the short `wlog` form; only the SoT registry concept name spells it out) |
| `completion` | `sync_completion_payload_hash_index` | workout | `disable_completion_hash_skip` | `_syncScheduleCompletions` (`sync_workout.dart`) — SoT `sync_schedule_completion_payload_hash_index` |
| `template` | `sync_template_payload_hash_index` | workout | `disable_template_hash_skip` | `_syncWorkoutTemplates` (`sync_workout.dart`) — SoT `sync_workout_template_payload_hash_index` |
| `streak` | `sync_streak_payload_hash_index` | health | `disable_streak_hash_skip` | `_syncStreaks` (`sync_workout.dart`) |
| `water` | `sync_water_payload_hash_index` | health | `disable_water_hash_skip` | `_syncWaterLogs` (`sync_nutrition.dart`) — SoT `sync_water_log_payload_hash_index` |
| `steps` | `sync_steps_payload_hash_index` | health | `disable_steps_hash_skip` | `_syncStepsLogs` (`sync_health.dart`) — SoT `sync_daily_steps_payload_hash_index` |
| `urine` | `sync_urine_payload_hash_index` | health | `disable_urine_hash_skip` | `_syncUrineColorLogs` (`sync_health.dart`) — SoT `sync_urine_color_log_payload_hash_index` |
| `sleep` | `sync_sleep_payload_hash_index` | health | `disable_sleep_hash_skip` | `_syncSleepLogs` (`sync_health.dart`) — SoT `sync_sleep_log_payload_hash_index` |
| `weight` | `sync_weight_payload_hash_index` | health | `disable_weight_hash_skip` | `_syncWeightLogs` (`sync_health.dart`) — SoT `sync_weight_log_payload_hash_index` |
| `measurement` | `sync_measurement_payload_hash_index` | health | `disable_measurement_hash_skip` | `_syncMeasurements` (`sync_health.dart`) — SoT `sync_body_measurement_payload_hash_index`; wire body merge-safe, fingerprint of the legacy-shape content (point 3 exception), second switch `disable_measurement_merge_safe_push` |
| `readiness` | `sync_readiness_payload_hash_index` | health | `disable_readiness_hash_skip` | `_syncReadiness` (`sync_health.dart`) — SoT `sync_readiness_daily_payload_hash_index` |
| `sessionChanges` | `sync_session_changes_payload_hash_index` | workout | `disable_session_changes_hash_skip` | `_syncSessionChanges` (`sync_workout.dart`, OI-718): row key = the session id. `_restoreSessionChanges` also WRITES it, for the sessions it ADDED only (a held one that differs from the cloud must still be pushed) |
| `savedMeal` | `sync_saved_meal_payload_hash_index` | nutrition | `disable_saved_meal_hash_skip` | `_syncSavedMeals` (`sync_nutrition.dart`) |
| `customItem` | `sync_custom_item_payload_hash_index` | custom | `disable_custom_item_hash_skip` | `_syncCustomItems` (`sync_community.dart`, one shared index for `user_custom_exercises` + `user_custom_foods`, split by `opType` override). Since OI-579 `_restoreCustomFoods` also WRITES it (a first-time restored food, put-if-absent; an adopted edit, the written row's fingerprint) and `NutritionWriteService.adoptCloudFoodEdits` READS it inside the writer lock (a held food adopts another device's edit only when it still projects to the stored fingerprint) |

`sched`, `exlog` and `nlog` are the original OI-204 domains and deliberately kept their
pre-existing index/kill-switch names so already-stored fingerprints stay valid across this
batch. The other 14 are new to this batch. `sched` additionally dropped its old status-based
carve-out (never skip a `completed` row, d9b2c5's A-fix-1): a completed row now skips on a
fingerprint match like any other domain, because the server-side completed-day guard
(migration 149, below) refuses a stale overwrite of a completed row — migration 149 must
therefore be live BEFORE any build carrying this change of `sched`'s behaviour ships.

**3. What each fingerprint excludes.** Every fingerprint is computed via
`SyncFingerprint.of(value)` (UUID-v5 over canonical, key-sorted JSON) over the exact push
payload MINUS its own "sent-at" stamp — the field that would otherwise change every pass with
no other content change and defeat the skip on every call: `updated_at` on water and urine
logs, `synced_at` on steps and the plan bundle. A domain whose writer stamps a genuinely fresh
sent-at column on every push (water, steps) cannot be suppressed server-side either (point 4 below)
for the same reason — the client-side skip index is its only protection for those two tables.

**Exception — `measurement` (L2a, OI-297, diagnose `c8a4d1`).** The `body_measurements` push now sends only the sites the device
holds (a null site in an upsert body is an assignment that blanks another device's value; an absent key leaves the column alone),
so its wire body is NOT the legacy payload. Its fingerprint is `SyncFingerprint.of(measurementFingerprintContent(legacy))`
(`sync/measurement_push_rules.dart`): the LEGACY-shape content (every site, `notes`, `created_at`, with non-pushable values as
null), which equals the payload every earlier build fingerprinted. A wire-body change, an upgrade, or a toggle of
`disable_measurement_merge_safe_push` therefore re-pushes nothing. A change to the site registry (`kBodyMeasurementSites`) DOES
re-fingerprint every stored day, because the legacy payload iterates it: appending a token costs one re-push per day. A re-push is
a stale-overwrite trigger when the push sends held values another device has since corrected; the others are a new site on this
device, `sync_epoch` clearAll, `disable_measurement_hash_skip`, the first push of each restored day, an offline-retried push and a
cross-channel pull fill (founder rule 'last sync or write wins'; the per-site pending set is the L2b entry criterion).

**4. Server rules (migration `149_sync_noop_suppress_completed_guard_sync_epoch.sql`).**
Three independent fixes, one file:
1. **No-op suppression on 19 tables** — a `BEFORE UPDATE` trigger running Postgres's built-in
   `suppress_redundant_updates_trigger()` (no extension, not `SECURITY DEFINER`) on
   `workout_logs`, `workout_log_exercises`, `workout_log_sets`, `workout_schedule_completions`,
   `streaks`, `workout_templates`, `template_exercises`, `nutrition_logs`,
   `nutrition_log_items`, `water_logs`, `user_saved_meals`, `readiness_daily`, `sleep_logs`,
   `weight_logs`, `body_measurements`, `daily_steps`, `user_custom_exercises`,
   `user_custom_foods`, `ai_coach_interactions`. An identical UPDATE payload then creates no new
   row version at all — a backstop for app versions already installed. (`user_session_changes`, OI-718,
   gets the same trigger from its own migration 216.) `user_profile` is
   deliberately excluded (its sole writer chains `.upsert(...).select()`, and a `RETURN NULL`
   trigger would make PostgREST see zero rows and throw PGRST116 on `.single()`).
2. **`scheduled_workouts` never demotes a completed day.** A dedicated `SECURITY INVOKER`
   trigger function (`private.scheduled_workouts_completed_guard`) folds the same no-op check
   PLUS: `RETURN NULL` (never RAISE) when `OLD.status = 'completed' AND NEW.status IS DISTINCT
   FROM OLD.status` — the whole write is dropped, not just the status column, so a caller
   trying to demote AND correct another field in the same statement gets neither. A
   `completed_at`-only correction on an otherwise-unchanged completed row is NOT caught by that
   branch and still lands. `RETURN NULL` (not `RAISE`) matters structurally: `pushIfChanged`'s
   `push()` still resolves normally (no thrown error), so the row is recorded as sent and never
   retried for no reason, where a raised error would make a stale device retry the same refused
   write forever.
3. **`sync_epoch`.** `user_progress.sync_epoch integer NOT NULL DEFAULT 0` — the operator-driven
   "resend everything once" repair lever. See point 5 (launch reads) and
   `docs/operations/SYNC_EPOCH_RESYNC.md`.

**5. Launch reads.** `SyncService.restoreLightweightAlways` makes **one** `user_progress`
select and hands the SAME row to `_restoreUserProgress` and `_restoreWorkoutPlan` (or, on the
single-call restore path, to `_fetchSyncEpochRowForRestore`) via their existing pre-fetched
injection parameters — previously two independent network reads of the same row on every
returning-user launch. `_restoreUserProgress` (`sync/sync_profile.dart`) removes `plan_json`
AND `sync_epoch` from the cloud row before `UserRepository.mergeCloudProgress`, so neither
control-plane value lands inside `userBox['progress']` — the whole-blob `plan_json` copy that
used to be spread there on every restore is gone (the migrator below deletes the copy already
on disk for existing installs). `sync_epoch` is read separately and compared against
`workoutBox['sync_epoch_seen']` (`SyncService.kSyncEpochSeenKey`) by
`_applySyncEpochFromRestoreRow`: on first sight (no `sync_epoch_seen` key at all) it just
stores the baseline; once a baseline exists, a STRICTLY GREATER cloud epoch calls
`SyncSkipIndex.clearAll` (below) and only advances `sync_epoch_seen` when
`ClearAllResult.allSucceeded` — a partial clear leaves the seen-epoch untouched so the very
next launch retries the whole clear. The plan merge itself then follows point 6's L2: skip entirely
when nothing bundled is new.

**6. The restore merge (`PlanIntegrityReconciler`, `lib/core/services/plan_integrity_reconciler.dart`)
— L1, L2, L3, the normalizer, and the accepted residual.** `mergeScheduleEntry` is the ONE merge
function shared by `_restoreWorkoutPlan` and the boot-heal `reconcile` path, so the two
consumers of the same cloud snapshot can never disagree:
- A local `status: completed` row is always kept untouched — this guard runs FIRST, so nothing
  below it can ever demote a completed day.
- **L1 — never refill a rest row with workout content**
  (`SyncFlags.restRowRefillGuardEnabled`, opt-out kill switch `disable_rest_row_refill_guard`):
  a local row whose `type` is a rest type, or whose `status` is `'rest'`, is kept as-is rather
  than filled from the snapshot's workout content. NOT a verbatim revert of the old behaviour —
  the merge-output normalizer (next bullet) stays live even with L1 off, so a refill that brings
  NO exercises still comes out `type: 'rest'`; only a refill whose snapshot row carries
  exercises reproduces the old hybrid.
- **The merge-output normalizer** (`_normalizeHybrid`, deliberately UNSWITCHED — no kill switch)
  — applied to every `mergeScheduleEntry` return path: a row that would render `type: workout` +
  `status: rest` + no exercises is corrected to `type: rest`. `isRestHybrid` is the ONE hybrid
  predicate, shared with `ScheduleHybridRepairMigrator` (below) so the merge and the one-time
  repair can never disagree about what a hybrid is. Its body lives in
  `DaySwapRules.isRestHybrid` (`PlanIntegrityReconciler.isRestHybrid` delegates), so the swap
  engine's `DaySwapRules.isRest` counts a not-yet-normalized hybrid as rest too (Hermes h4F3,
  diagnose `c2d8e5`).
- **L3 — the newer arrangement wins, per Mon–Sun IST week**
  (`SyncFlags.swapArrangementMergeEnabled`, kill switch `disable_swap_arrangement_merge`):
  `snapshotArrangementWinsKeys` compares the MAX `arranged_at_ms` per week between local and
  downloaded rows (missing = 0; only dates stamped on either side and present on the snapshot
  side are eligible; a TIE keeps local — strictly newer required) and forces the snapshot's row
  WHOLESALE (content, status, markers) for every winning key. A `swap_merge_conflict` telemetry
  event fires ONCE per merge call (never per row) when at least one non-completed, previously
  `arranged_at_ms`-stamped local row was discarded this way.
  **Carry-forward makes this last-writer-wins per week, by design (spec §5.7; Hermes h4F1,
  2026-09-28).** `upsertScheduled`'s `carriesArrangement` re-stamps `arranged_at_ms = now` when a
  non-swap, non-restore writer (plan regeneration, coach edit, template change, manual edit)
  rewrites a date that ALREADY carries a stamp. A date that was never arranged is NOT re-stamped,
  so an edit to an unrelated, unstamped date cannot move the week's MAX. The consequence: if device
  B edits one of its own arranged dates AFTER device A's swap in the same week, B's week is newer,
  and when the two meet in a merge, B's rows win the whole week and A's swap is discarded
  (`swap_merge_conflict` fires). That is the spec's accepted residual ("the later swap wins that
  whole week"), extended to a later edit of an arranged date, which the spec counts as a newer
  arrangement. A stale device that never saw any arrangement in that week has no stamps, reads as
  0, and cannot win. Same-device coverage: `restore_merge_invariants_test.dart` I5.
- **L2 — merge only what is new**, one flag (`disable_plan_merge_skip_when_known`) gating BOTH
  halves: (a) `_restoreWorkoutPlan` skips the WHOLE bundle merge when the downloaded bundle's
  fingerprint equals the recorded one AND every bundled `schedule_<date>` key still exists
  locally — a locally-deleted row defeats the whole-bundle skip (commit `18183762`; a
  fingerprint match alone says the CLOUD is unchanged, not that local still holds it). An
  OI-252 ghost day (its template was deleted) is filtered out of every merge and so never
  written; an absent row whose `tmpl_<uuid>` template key is also absent locally therefore
  counts as present, or one ghost day would defeat the skip forever (merge review F3, diagnose
  `a3e7d9`). Residual: a real row deleted locally whose template is also missing locally is not
  put back until the bundle changes; (b)
  `mergeScheduleBundleIntoHive` writes a row only when the merged result's canonical fingerprint
  differs from the existing row's, even when the whole-bundle skip above did not fire.
- **Per-launch restore write-if-changed** (Hermes h7F1/h7F2, diagnose `f1c6b4`; kill switch
  `disable_restore_write_if_changed`, `SyncFlags.restoreWriteIfChangedEnabled`) — the same idea
  applied to the three other restore writers that run on EVERY launch via
  `restoreLightweightAlways`: `_restoreWorkoutTemplates` (per template), `_restoreUserProgress`
  (`userBox['progress']`) and `_restoreUserProfile` (`userBox['profile']`). Each compares the value
  it would write with the stored one via `SyncFingerprint.canonicalJson` and skips an identical
  write. The profile comparison drops `updated_at` from both sides, because
  `ProfileWriteService.updateProfile` re-stamps it on every call and it would otherwise never
  match (the field is server-set and never pushed). A declined progress demotion is still
  reported when the write is skipped.
- **The one-time `ScheduleHybridRepairMigrator`** (`lib/core/services/schedule_hybrid_repair_migrator.dart`,
  diagnose `b6e1c8`) — gated by `workoutBox['hybrid_schedule_repair_v1_done']` (per-user, NOT
  `migrationBox`, so a second account signing into the same device is repaired too). Walks every
  `schedule_<date>` row once: a `status: rest` + workout `type` + no-exercises row (the hybrid
  `isRestHybrid` predicate, shared with the normalizer above) is corrected to `type: 'rest'` (28
  live rows found 2026-09-26); the SAME shape but WITH exercises is the one ambiguous live case
  and is left alone (telemetry only — choosing a winner for the past would be a guess). Also
  deletes the dead `swaps_this_week` / `swap_week_start` keys (superseded by
  `DaySwapAllowance`) and the stale `plan_json` copy already sitting in
  `userBox['progress']` for pre-existing installs.

- **The schedule restore keeps an UNPUSHED day swap (OI-532, diagnose `f5a2c8`, kill switch
  `disable_sched_unpushed_swap_guard`).** The cloud `scheduled_workouts` row has no timestamp, so
  `_restoreScheduledWorkouts` cannot tell a stale row from a newer one. A positive marker does:
  `workoutBox['sched_swap_unpushed']` (`sync/sched_unpushed_swaps.dart`) holds `{date: token}` for
  every date a local swap rewrote and the cloud has not confirmed. `swapScheduledDays` puts the two
  dates in flight and marks them before its first row write and again after its last;
  `_syncScheduledWorkouts` clears a mark only when `pushIfChanged` returned true AND the mark still
  holds the token read with the row (a Case 2 omitted-template-key confirm stays unconfirmed for a
  marked row). The restore leaves a pending date's local row untouched, and also a date marked or
  cleared since its cloud rows were fetched (`SchedUnpushedSwaps.fetchMark()` before the fetch;
  the single-call restore takes it before `restore-user-snapshot`). A cloud `completed` still
  lands; a date with no local row restores. Not a timestamp, never inferred from a missing skip
  fingerprint, and gone once the push lands, so two devices still converge. Test
  `test/sync/sched_restore_unpushed_swap_test.dart`.

- **Burn correction (AS4a-3, 2026-12-23).** `user_profile.burn_correction_pct` and `burn_correction_basis` (migration 222). The push sends the pair, or a 0 alone; a profile without one sends neither key. Both merges ask `burnCorrectionDiffers` in place of comparing the two keys, so absent, 0 and a damaged value are one. Where a merge changed no input and a correction is in force, the phone keeps its own six calorie numbers (`keepCorrectedTargets`): an older client, or a push that has not landed, leaves the formula's beside the pair in the cloud.
- **The day the goal changed (AS6d-2, 2026-12-24).** `user_profile.goal_changed_at` (migration 223). The push sends a sound instant with a zone, as UTC (`goalStampPushEntry`); anything else is left out, because the server would refuse the whole profile for it. Both merges decide the key before they compare (`mergeGoalStamp`): the later of two sound instants, in the app's own form, so that the cloud's other spelling of one instant is no change and a start writes nothing. The goal itself is the cloud's, as for every answer (OI-256).
- **Target history (2026-11-25, `docs/plans/target-history-cloud.md`).** `user_profile.target_history` is NOT part of the profile map. `_restoreUserProfile` removes it from the cloud row always and merges it into `userBox['target_history']` through `TargetHistoryService.adoptFromCloud` before the profile write (also on the write-if-changed early return); the push is `pushTargetHistory`, the last step of `_syncUserProfile` after a successful upsert, through the `merge_target_history` function (a merge by day; a column upsert would let a short list delete a longer one). Kill switch `disable_target_history_cloud`.

**7. The past-timestamp rule (never "now") and Gate G2.** A sync payload never sends `DateTime.now()`
as a fallback for a timestamp describing the past. Resolution order: (1) the recorded value; (2)
derived from a `*_ms` sibling or a timestamp embedded in the Hive key (`coach_<ms>`,
`tmpl_<ms>`); (3) otherwise OMIT the field so the database keeps what it has (insert applies the
column default) — the same "absence beats null on the wire" convention already used elsewhere
in `sync_workout.dart`. **Completion time** gets its own resolver order:
`entry['completed_at']` (ISO) → `entry['completed_at_ms']` → the matching `wlog_<date>`'s
`completed_at` → omit — never `updated_at_ms` (recurrence of `5a36ad`).
`scripts/check_sync_no_now_fallback.dart` (Gate G2) fails a comment-stripped `?? DateTime.now()`
literal anywhere in sync payload code.

**8. The schedule-row field contract.** `arranged_at_ms` — the swap timestamp; computed by the
pure `DaySwapRules.landed`/`buildSwap` (`day_swap/day_swap_rules.dart`) with ONE `nowMs` for
both rows (same value on both sides), inside the build function `SwapService.swapDays` hands to
`WorkoutWriteService.swapScheduledDays` (which writes the rows it is given and never sets the field)
and carried forward by `upsertScheduled` whenever an already-arranged row is rewritten by a
non-swap, non-restore writer (`carriesArrangement`) — a swap writes its own stamp directly, a
restore copies the source row's; NEVER removed by a swap-back. `is_swapped: true` +
`original_date` — set together, `original_date` is the FIRST origin (kept across a chain of
swaps if the content already carries one); both are removed together only when content lands
back on its `original_date`. `displaced_<date>` — the backup a swap writes when the destination
date already carried a template link; travels WITH the template so a swap-back can restore it.

**9. Kill switches (all local `configBox` flags; no remote config for any of them):**
`disable_sched_hash_skip` / `disable_exlog_hash_skip` / `disable_nlog_hash_skip` /
`disable_wlog_hash_skip` / `disable_completion_hash_skip` / `disable_template_hash_skip` /
`disable_streak_hash_skip` / `disable_water_hash_skip` /
`disable_steps_hash_skip` / `disable_urine_hash_skip` / `disable_sleep_hash_skip` /
`disable_weight_hash_skip` / `disable_measurement_hash_skip` / `disable_readiness_hash_skip` /
`disable_saved_meal_hash_skip` / `disable_custom_item_hash_skip` (per-domain, point 2 table);
`disable_rest_row_refill_guard` (L1); `disable_swap_arrangement_merge` (L3);
`disable_sched_unpushed_swap_guard` (OI-532, the unpushed-swap restore guard);
`disable_day_swap_allowance_read` (OI-287: the swap-count read on launch restore, sign-in restore and resume);
`disable_plan_merge_skip_when_known` (L2, both halves); `disable_restore_write_if_changed`
(template / progress / profile restore writes); `disable_restore_single_plan_fetch`;
`disable_restore_paging_fix` (every legacy paged restore read's tie-break, the three formerly
un-paged reads, and the community pull's tie-break (the pull itself is removed by default since OI-568, behind `disable_community_pull_removal`); diagnose c7e2a9);
`disable_day_swap_train_ui` (Train UI only — see `lib/features/train/.claude/rules/swaps-and-pickers.md`).

**M1 (unchanged limitation):** two overlapping sync passes for the same domain can still both
read the OLD stored fingerprint before either writes the new one, so a genuinely concurrent
double-push is not fully closed by `SyncSkipIndex` alone — the mutex per Hive key at the
WriteService layer is the actual serialization point; the skip index is an optimization on top
of it, not a replacement for it.

Full detail: `docs/sot_registry.yaml` (search `payload_hash_index`),
`docs/diagnoses/2026-09-19-full-rescan-sync-timeout-d3f8a6.md`,
`docs/adr/0020-sync-sends-only-what-changed.md`.

### The exercise-log push sends the app's PR rule (OI-538 Landing 4e-i-b1, diagnose `4e1b1a`, 2026-12-03)

Founder ruling (c): coach, pushes and app use ONE PR rule. The cloud `workout_log_exercises.is_pr` that every
server reader uses (pr-detection and i-see-you-callout through `_shared/recent_prs.ts`, weekly-report,
future-prediction, the coach's getExerciseHistory and getProgressSummary) is no longer the device's stored flag:
`_syncExerciseLogs` computes it at push time.

1. **One snapshot.** A pass reads the box once (`WorkoutReadService.keyedExlogRows`), computes
   `exlogTwinPrFlags(entries, prFlagsOf(entries))` and pushes the snapshot's content with the snapshot's flag, so a
   row's content and flag are always one state. A row deleted since the snapshot is not pushed.
2. **Twins.** The OR gives every row of one reader key (pushed day, `lower(exercise_id)`, untrimmed: the key
   `liveSummaryRows` groups by) the group's flag, whichever row the reader picks.
3. **No lock.** Every pass and every restore row loop enters a per-user `ExlogPushTracker`. A pass that meets a live
   restore skips; one that sees `restoreSeq` move stops between rows; either marks the tracker dirty. Overlap marks
   it dirty. A key pushed while another entry is live is contested. The LAST exit of a debt fires one
   exercise-log-only follow-up pass that force-pushes the contested keys, so a stale pass that committed last cannot
   make the follow-up skip a row by its fingerprint. A follow-up never re-fires itself for a contested-only debt.
4. **Restore.** The restore records the fingerprint of the CLOUD flag (what the cloud row holds); the follow-up
   recomputes and re-pushes a row only when the rule's flag differs, once. A restore owes the follow-up only when it
   WROTE a row (a put or a re-key, counted before the await); a local row that won writes nothing and owes nothing
   (B-pass seat A F2). A follow-up that fails before its pass starts (the session open) hands its claimed keys and the
   debt back, as a null session or a user change does; a failure inside the pass is the pass's own `finally`'s.
5. **Cost (round 10).** The rule runs on the snapshot copy with pauses (after the copy, between name groups and
   every 250 rows inside one), and the ON row loop lets the event loop run every 25 rows: a fingerprint skip
   completes on a microtask, so today's loop walks a mostly-unchanged history in one block (about 200 ms for 2,000
   rows on the VPS). Measured longest ON gap: about 6-9 ms. After the rule and after each yield, a pass whose owner
   changed returns before any box read.
6. **No kill switch** since 4e-i-b3-ii-a: `disable_exlog_push_pr_rule` and its stored-flag loop were removed (a
   stored value is ignored); every pass and every restore row loop enters the tracker. A pass that skips for a live
   restore still commits its index (the prune of rows no longer live).

The device's own stored `is_pr` is gone: b2/b3-ii-a moved its readers to the rule, and b3-ii-b (`b3b2c9`) deleted
the rescans that wrote it and the restore's copy of the cloud flag. Untracked writers (`ExlogKeyMigrator`, the heal) rely on the trailing `syncWorkoutData()` their
callers fire, as before.

### First-launch push storm (sync-storm-first-sweep, 2026-10-25, diagnose `restored-device-resends-history`)

A device that restores its history must not push that history back. Three pieces, each with its own
opt-out kill switch (live by default; the OI that deletes them follows the runtime check):

1. **The exercise-log migrator leaves unchanged rows alone** (`exlog_key_migrator.dart`,
   `disable_exlog_migrator_skip_unchanged`). The restore records a push fingerprint per row; the
   push sends `completed_at = max(resolved, updated_at_ms)` and `completed_at` is part of the
   fingerprint, so the old unconditional rewrite (`updated_at_ms = now`) made every restored row
   look edited. A single canonical-keyed row whose recomputed aggregates already equal the stored
   row (`SyncFingerprint.canonicalJson`) is skipped; `PendingExlogDeletes.cancelFor` still runs. A
   restored row with several sets that came without them is only moved to its key (OI-782). Other rows
   with no `sets`, with differing aggregates or under a rogue key are rewritten as before; a
   comparison that throws (NaN / Infinity) falls back to the rewrite and reports once as
   `sync_exlog_migrator_compare`. The kill switch only matters before a device's first migrator run:
   afterwards the one-time flag `exlog_key_migration_v8` is set and the migrator never runs again, so
   reverting after rollout means clearing that flag (which re-runs the whole migrator).
2. **`SyncSkipIndex` saves progress while the pass runs** (`sync_skip_index.dart`,
   `disable_skip_index_incremental_flush`). Every `kSkipIndexFlushEvery` (25) durable events (a confirmed push, or the drop of a fingerprint that was stored) are
   written to a fresh re-read of the index (pending confirmations added, pending forgets removed; no
   await between the read and the put; never a prune, which stays in `commit`). A killed tab, a
   reload, a retry or an owner abort keeps every flushed batch of 25 (at most 24 unflushed events are
   lost). A failed `put` keeps the pending sets and is reported once per instance
   (`sync_skip_flush_<domain>`); a skipped or fingerprint-less row, and a failure that never had a
   stored fingerprint, do not advance the counter.
3. **The first sweep of a fresh device is postponed, not dropped** (`first_sweep_decision.dart`,
   `SyncService._markFreshDeviceIfEmpty` / `_postponeFirstSweep`, `disable_first_sweep_postpone`).
   `last_full_sync` is null on a device that never ran the sweep, so the first `checkAndSync` ran it
   at once, concurrently with the migrator-triggered workout push. The durable marker
   `syncBox['fresh_device_<userId>']` is written first-wins before any restore op writes history (top
   of `checkAndSync`, and the restore core after `openForUser`, because in-app sign-in never runs the
   launch sync until the next cold start). At the sweep decision a marker younger than
   `kFreshDeviceWindow` (1 h), with no owed failure, stamps `last_full_sync` with the MARKER time, so
   the next sweep is due 24 h after the first launch. Consequence: pushes that only the sweep carries
   (Health Connect rows, `plan_json`, profile / progress / prefs / coach) wait until the first launch
   at least 24 h after the first one (unbounded for an inactive user); every per-write fan-out is
   unaffected.

Not in this batch (tracked on the OI board): two overlapping live passes of the same domain, the
restore recording fingerprints for the other 15 domains, request batching, telemetry batching, the
phone cold start, Google `prompt=select_account`.

### Nutrition slot sync (OI-348 Landing 1a-ii, diagnose `a6c4e2`, 2026-11-23)

Cross-device meal sync per slot (`date` + `meal_type`). Spec: `docs/plans/nutrition-slot-sync.md`
(FINAL v17). SoT `nutrition_slot_sync`.

- **Identity.** Every `nlog_` row carries `entry_id` (uuid v4 at `logMeal`; `editLog` cannot change
  it). A row from before the build gets one at the first re-baseline (`stampLocked`).
- **Server (migration 181).** `nutrition_logs` gains `rev`, `updated_at`, `entries`, `legacy_rev`;
  items gain `entry_key`; `nutrition_slot_tombstones` keeps `rev` across a delete. INVOKER RPCs
  `nutrition_slot_put` / `nutrition_slot_delete` compare-and-set on `rev` and answer a conflict
  with the current state. A non-RPC write (an older app) sets `entries = null` and
  `legacy_rev = rev` (trigger `trg_zz_nutrition_rev`).
- **Device store** (nutritionBox, never read by a meal reader): `nslot_ledger_<date>` (per slot the
  last `rev` and entry signatures this device agreed with the server), `nslot_cursor`, `nslot_meta`.
  **A lost answer (OI-740, `docs/plans/meal-sync-lost-answer.md`):** before a put or a delete goes out
  its content is noted on the slot (`o`: entry id to the states sent, each signature and time, `''` = left out). Where the
  cloud later holds exactly such a state, that state is the base of the merge, so a delete, an edit or
  an UNDO made since then holds. The first answer that moves `rev` drops the note, and so do a pull, a restore and a re-baseline that take the slot from the cloud. Its limit: another
  phone's delete looks like this phone's own unanswered one, so a meal deleted and taken back here is kept. Off:
  `configBox['disable_nutrition_sent_note']` (OI-750).
- **Push.** Only slots whose rows differ from the ledger: put (or delete, when emptied), new slot
  before old slot. On a conflict the cloud state is merged in and the put retried (3 rounds). The
  ledger records the payload SENT, never the rows on disk after the call.
- **Pull.** Keyset cursor over rows and tombstones (5 min overlap); one winner per slot, largest
  `rev` over everything read; on app resume (2 min throttle) and in `checkAndSync`.
- **Merge.** Three-way by `entry_id` with the ledger as base (`nutrition_slot_merge.dart`, pure),
  then a day pass: one copy of an `entry_id` per date, the newer wins (a meal moved on two devices).
- **Names (OI-741).** `nslotFoodName` is the one reading of an item's name, for the signature and the
  payload: without what Postgres refuses (`lib/core/utils/pg_text.dart`), trimmed, at most 200
  characters. The phone keeps the name as typed. Never clean it on one side only: the signature would
  differ from the cloud's and the slot be sent for ever.
  A name typed for an exercise, a workout, a template, an own food or a saved meal, the profile's texts and
  the chat message are cleaned where the phone stores them, not at the push (OI-751, concept
  `text_the_database_takes`): a key is made of the name. Only a chat turn an older app kept is cleaned at the
  push too: no key is made of its text.
- **Entry keys beyond the fixed set (step 6d-ii, plan `docs/plans/custom-food-slot-carry.md`).** The
  RPC stores `p_entries` verbatim and validates only `id k s la ca src n t`, so an entry may carry
  optional keys: `u` (the logged entry's unknown marker, a list of `protein`/`carbs`/`fat`) and `ui` (a
  list of per-item lists, position WITHIN the entry), each present only when non-empty
  (`kEntryCloudUnknownKey` / `kEntryCloudItemUnknownKey`). `buildPayload` writes them,
  `NslotCloudRow.toLocalEntries` reads them (a faithful round trip, every read normalised), and
  `nslotCanonicalText` signs both sets (`~u=` after the fifth total and after a marked item's fiber
  number), so a marker-only change is pushed and equal signatures mean equal markers. An older
  build's `buildPayload` rewrites every entry of its slot from the fixed key set and so strips them.
  A third key, `qi` (`docs/plans/food-amount-text.md`): the amount of each food in words, one text or
  null by the same position, each read and written through `cleanAmountText`. It is deliberately NOT
  signed: a phone whose copy has no texts would otherwise delete them on the phone that logged them.
- **Legacy.** A row written by an older app (or `legacy_rev` above the ledger) stops the pass and
  schedules a FULL re-baseline. Kill switch `disable_nutrition_slot_sync` runs the old push / restore
  verbatim and forces a FULL re-baseline when it is cleared. Until the RPCs exist (migration 181
  unapplied) the probe fails and nothing changes.
- **Restore** runs through the same merge (`restoreBody`); it never moves a cursor and never treats
  an absent slot as deleted.

### Restore conflict policy — local-wins / additive (ADR-0014, diagnose c5a1f2)
Since the slow-boot guard, returning users reach /home WHILE the cloud restore runs in
the **background** — so the restore is concurrent with the user logging. Loss-sensitive
restore writers are therefore **additive / local-wins**: they only fill gaps, never
overwrite a present local row (`if (box.get(key) != null) continue;`).
- **Additive (skip-if-local-exists):** `_restoreExerciseLogs`, `_restoreWorkoutLogs`,
  `_restoreNutritionLogs`, `_restoreSavedMeals`, plus weight / measurements / water
  (already so — reference pattern `sync_health.dart:300`).
- **Timestamp-merge (per-writer exception):** `_restoreScheduledWorkouts` reconciles
  schedule *status* cloud↔local (keep-local-when-cloud-stale, d9b2c5) — it is NOT
  additive because schedule status genuinely needs merging.
- **Max-wins (monotonic marker):** `_restoreUserPreferences` adopts
  `user_preferences.coach_chat_cleared_at` (the AI Coach "Clear conversation" marker,
  OI-479, `5970aa`) as `max(local, min(cloud, device now))`, after a fresh owner check
  and with the local value read at the sink; it never lands in `userBox['preferences']`.
  The cloud side is raised only by `raise_coach_chat_cleared_at` (GREATEST), never by
  the preferences upsert, a wholesale replace that would let an older device lower it.
  Hidden chat rows are still restored in full (`_restoreCoachInteractions`); the marker
  hides them at read time.
- **Coach card outcome (OI-663, `6c3d9e`):** the outcome of a coach APPLY card (applied,
  applied in part, nothing changed, dismissed) is kept in `coachBox['card_outcome_outbox']`
  (`CoachCardOutcomeOutbox`) and sent by `pushCoachCardOutcomes` through the function
  `set_coach_card_outcome` (first write wins; it adds `outcome` / `outcome_at` to the
  card's own `queued` element of `ai_coach_interactions.tool_calls`, found by the
  `intent_id` ai-proxy stores there). One pass at a time; an answer removes the entry,
  a refusal by the server (`isCardOutcomeRefusal`; never an outage-shaped answer such as a 503) counts a try (dropped at 5), anything else keeps it. Retry legs:
  the head of `_syncCoachInteractions` and the sign-out teardown (2 s, read-only on the
  box). It never calls `_reportSyncFailure`. `coachRowFromCloud` spreads
  `coachRestoredCardLink(tool_calls)`, so a restored reply row carries `tool_intents`
  with each card's recorded outcome (or `unrecorded`); a local row that already exists
  is not touched. No switch since OI-665.
- **Shared turn key (coach chat, OI-503, `d4a7c9`):** a coach turn's identity is the
  phone's Hive key (`coach_<ms>`), carried through the server as
  `ai_coach_interactions.client_key` (migration 178; written by ai-proxy, ai-media-proxy
  and the keyed orphan push). `_restoreCoachInteractions` writes a keyed cloud row back AT
  that key: absent -> written; same turn text -> `id` stamped, and the reply filled only
  when the local row is incomplete, not in flight (`CoachInteractionRepository.isInFlight`),
  not already re-sent, and the cloud row is complete; different text -> left alone. A
  local reply is never replaced, `created_at` and media fields are never touched. Unkeyed
  rows keep `coach_<server ms>`. The push never sends a `cloud_restore` row back. Kill
  switch `configBox['disable_coach_client_key_restore']` (restore only).
- **Late link and the Retry of a finished turn (coach chat, OI-505, `b7e1f3` / `c8f2a4` /
  `d9a3b5`):** the push's text lookup for a row with no cloud id is anchored to the KEY's
  instant (`coachTurnInstantFromKey`: `created_at` from 5 min before to 10 min after it, only
  rows with no `client_key`, nearest to the instant wins, up to 10 read), not to `now - 5 min`,
  so an old turn that is linked hours later (a stuck send, a re-sign-in) finds its server row
  instead of uploading a second keyed one; the old `now - 5 min` lookup stays as step 2
  (device clock skew). Both ask through `_coachRowsByText`: a text of up to 500 characters is
  compared by the server, of a longer one the server gets the beginning (`like`) and the phone
  compares the whole, or exactly its first 500 characters, which a food entry keeps (OI-755,
  `8d40ea`). Kill switch `configBox['disable_coach_turn_time_window']` (step 1 only).
  The chat call has a time limit owned by `SendMessageNotifier` (75 s chat, 120 s photo, 90 s
  whole turn including the one 401 re-send); `CoachCallBudget.expired` stops the abandoned
  call's own retry loops. ai-proxy reuses a FINISHED turn when the body carries `client_key`
  and `client_retry: true` (sent only by the Retry button): the newest complete text-only row
  of that key (not older than 6 h) is replayed, a young pending row answers 503 `in_progress`,
  anything else runs as before. Kill switch env `DISABLE_CLIENT_KEY_REPLAY` = `1`.
  Without the marker (the app's own re-send, or the same words sent again) a `pending` row of the same
  words up to 75 s old also answers 503 `in_progress` (scale 2c, diagnose `d7c41e`).
- **Trade-off:** offline-first local-wins — a row edited on a 2nd device won't overwrite
  the local copy. Revisit with cloud-newer-wins if true multi-device editing is a goal.
- **Deletion survives restore via a server-side rename-on-delete trigger, NOT via the
  additive/skip-if-local-exists policy above.** `_restoreExerciseLogs` is additive, so a
  cloud row for a natural key the device no longer has locally would normally be treated
  as "new" and restored — a genuine `workout_log_exercises` delete instead lands as a
  cloud row whose `exercise_id` is suffixed (`workout_log_exercises_delete_final_rename`,
  migrations 150+151; same pattern as `workout_templates`' tombstone at the table above),
  which frees the natural key and makes the row invisible to every normal reader. OI-246
  (2026-09-29, diagnose `e1c8b4`): migration 150 only fired `BEFORE UPDATE`, so a client
  upsert that landed as a plain INSERT (no pre-existing cloud row for that natural key —
  exactly the shape a fresh device sync produces) never suffixed at all, and the additive
  restore then legitimately treated the un-suffixed deleted row as new data, resurrecting
  it. Migration 151 extends the trigger to `BEFORE INSERT OR UPDATE`. **Any future
  soft-delete-via-rename trigger on a natural-keyed table must fire on INSERT too, not
  just UPDATE** — an UPSERT from the client is a real INSERT whenever no conflicting row
  exists yet.

### Outage resilience (Phase 1 — e5b2a9, 2026-10-01)

Trigger: the 2026-10-01 Supabase API-gateway outage (521/522/504, PGRST002; the database
stayed healthy). Three client defects, four units (no migration, no Edge Function change):

- **Bounded routing read.** `AuthSessionBootstrapper.resolveBounded` puts an 8 s ceiling on
  `resolveDestination`. A device with local evidence of onboarding goes home on
  `DestinationUnknown('read_ceiling')`; a device with none keeps awaiting the original read.
  A timeout is never `StartMissionBrief`. The CONTINUE retry is bounded and guarded
  (`ExclusiveRun`). Kill-switch `disable_resolve_destination_timeout`.
  **Evidence-first:** a device that already holds local evidence of onboarding does not wait for
  the read at all — `resolveBounded(evidenceFirst: true)` returns `GoHome()` immediately (with
  evidence every `RestoringScreen` branch ends in `_goHome`, so the read cannot change where the
  user lands) and the read settles in the background (`applyLateAnswer`: the Plan A
  `onboarding_completed_at` stamp for `ResumeOnboarding`, the c2e9f4 override signal for
  `StartMissionBrief`), only while the Supabase uid AND the open Hive owner still name the user
  (`liveSessionOwnedBy`). `settleLateAnswer` is its error sink and has no ceiling (the user is
  already home); the stamp itself re-checks the session at entry and again before its profile push,
  and keeps an existing real stamp. It does NOT shorten the 3 s splash floor or the cold-start full-history restore
  (`restoreFromCloudForUser`, `since='2020-01-01'`), and a device whose only evidence is the
  onboarding flag (no `primary_goal` in the local profile) still awaits that restore in
  `_goHome`. Kill-switch `disable_evidence_first_routing`.
- **Push retry.** Every domain push already goes through `SyncSkipIndex.pushIfChanged`, so a
  re-run of `weeklyFullSync` re-sends only rows still unsent. `SyncRetryController` supplies
  the missing trigger: an OUTAGE-SHAPED failure (socket/DNS, TLS/handshake, `Load failed`,
  5xx/Cloudflare 52x, 408/429, PGRST000-003, 57014/53xxx/08xxx/40001/40P01,
  `TimeoutException`) on a PUSH opType the sweep actually re-sends arms a reachability-probed
  sweep on 30 s → 2 m → 10 m, capped at 6 failed runs. Op types the sweep does NOT re-send
  (`kNotSweptOpTypes`: the `sync_fitness_summary` / `sync_community_items` READS and pushes
  only their own writer retries, e.g. `sync_custom_items`, `sync_freezes`) never arm it. The
  classifier reads the status/code only up to `, details:` — Postgres echoes the user's own
  row into `details`/`hint`. The probe (`backend_probe.dart`) is ONE request
  (`.retry(enabled: false)` plus `RequestGate.once` — the SDK, or the gate in its place, otherwise retries a GET answered 503/520, or one that
  throws, three more times); a server that answers "no" (401/RLS) is REACHABLE. A banner tap
  is limited to one run per 10 s; a sweep not back in 5 min is abandoned as a failed run.
  `weeklyFullSync` runs serialised behind an in-flight sweep (`SerialSlot`) and stamps
  `last_full_sync` only when no retryable failure occurred during it. The controller's own
  state is memory-only, so an accepted failure also sets the DURABLE `syncBox['sync_sweep_owed']`
  flag; a clean sweep clears it and `checkAndSync` runs the launch sweep when it is set (so a
  web reload or the retry cap does not leave a row unsent until tomorrow). Kill-switch
  `disable_sync_retry_sweep` (also bypasses the serialisation). The predicate is deliberately
  NOT `SyncError.isTransient` (`UnknownError` is transient — an infinite loop).
- **Telemetry volume.** `restore_op_done` is logged only for ops ≥ 2 s (it had become 57% of
  `client_errors`; closes OI-151). Kill-switch `disable_restore_op_done_filter`.

Not in Phase 1: pull-on-resume (a second device refreshing itself without a cold start) is
Phase 1b (OI-279); per-row `updated_at`/tombstones, water entries and a cursor-based cold-start
restore are Phase 2 (OI-280); meal deletes that never reach the cloud are OI-281. All are on the OI board.

### Restore Pagination
- All restore queries use paginated fetch (1,000 rows per page, offset-based).
- Safety ceiling: 50,000 rows per table to prevent runaway fetches.
- No hardcoded `.limit(5000)` — truly full-history restore for all users.

### Source of Truth Rules (NON-NEGOTIABLE)
> Multiple-source bugs are the #1 cause of "UI says X but data says Y" issues. Establish ONE reader per derived concept.

- **Workout receipt:** `WorkoutReceiptData.fromExerciseLogs(date)` (in `workout_receipt_card.dart`) is the ONLY way to build receipt data after the fact. Reads from Hive `exlog_*` keys via `WorkoutRepository.getExerciseLogsForDate()`. Deduplicates by exercise name (sum sets, max weight). Never hand-build receipt data from a widget's in-memory state.
- **Workout log edit:** `EditWorkoutLogSheet` (in `lib/features/train/widgets/edit_workout_log_sheet.dart`) is the ONLY edit surface. Every entry point (receipt sheet Edit button, Home "View Card", calendar day detail, Train expanded view) routes through it. Save:
  1. Rewrites the Hive log map in place
  2. Recomputes `volume_kg` from the sets by the ONE volume rule `volumeOfSetMaps` (`lib/core/utils/exercise_volume.dart`: the sum of `weight_kg x reps` over the sets, OI-538 4e-ii-a1)
  3. (No PR rescan since OI-538 4e-i-b3-ii-b: no `is_pr` is stored; every reader computes PRs with the app's PR rule `prFlagsOf`.)
  4. Invalidates: `currentPlanProvider`, `calendarWeekProvider`, `streakProvider`, `todayWorkoutProvider`, `allExercisePRsProvider`
  5. Fires `SyncService.instance.syncWorkoutData() + pushSnapshot()` (fire-and-forget)
- **Exercise logs:** `WorkoutRepository.getExerciseLogsForDate()` is the read path the Train screens use; it duplicates the canonical `WorkoutReadService.exerciseLogsForIstDate` (OI-377). Uses O(1) index `exercise_log_index_YYYY-MM-DD` with legacy full-scan fallback. Never iterate `workoutBox.keys` manually to find logs for a date.
- **Home "View Card" state:** `todayWorkoutProvider` is the single source for the "DONE + View Card" state on home. Always derived from Hive schedule + exercise logs — never cached in the widget.
- **Scheduled workouts:** `WorkoutScheduleService` owns all schedule mutations (generate, clean-sync on template edit, reschedule on days/week change). Never write `schedule_YYYY-MM-DD` keys directly from a widget or repository.
- **Nutrition total calories:** After a meal is logged, `total_calories` comes from summing `items[]` with per-item Atwater fallback (`raw > 0 ? raw : 4P+4C+9F`). Never read `result['total_calories']` at the top level of an AI response — it's routinely missing.
- **AI snapshot:** `AiCoachRepository.buildAiContext()` is the ONE builder. `AiService._compactContext()` is the ONE trimmer. Never construct ad-hoc snapshots in provider code.
- **Subscription status:** `SubscriptionService.isPro()` + `gate()` are the ONLY entry points. Never read `configBox.get('isPro')` directly from a widget. High-value features (`phases_2_to_12`, `ai_coach_unlimited`, `progress_photos`) go through `verifyFromServer()`.
- **User-scoped Hive keys (MigratedKey discipline):** Anything user-specific that previously lived in shared `configBox` now reads/writes through `MigratedKey` (in `lib/core/services/migrated_key.dart`). The 31-key migrated set is enumerated in `UserConfigMigrator.userScopedKeys` (Test #10.1 + #11.1). Two keys deliberately stay in shared `configBox` and are listed in `_intentionallyShared`: `pending_referral_code` and `logout_in_progress`. When adding a new user-specific key, append it to `userScopedKeys`, bump `_flagKey` (`_v2_done` → `_v3_done` etc.) so existing devices re-run, and add the contract test pin. Never write directly to `configBox` for user-specific data.
- **Water target:** widgets read the daily water goal ONLY through `ref.watch(waterTargetProvider)` (in `nutrition_provider.dart`); the rule is `WaterTargetService` (`lib/core/services/water_target_service.dart`) plus the day's part in `lib/features/nutrition/services/water_day.dart`. Never hardcode `3000`. The user's own number (`userBox['water_target_override_ml']`, device-local, 2000 to 5000 ml) counts on every day; without one: 40 ml per kg for men, 35 for women, weight up to 90 kg, at least 2500 / 2000 ml, + 300 ml (`lightly_active`) or 800 ml (`very_active_job`), + 500 ml on a training day of the plan (founder, 2026-12-23; SoT `water_target`), + 300 or 500 ml today for many steps (AS8a). After `setUserOverride`, invalidate `waterNumbersProvider`. Onboarding seed routes through `WaterTargetService.computeFromProfile(profile)`.
- **Provider invalidation after mutation:** Any write that changes workout state (log, edit, delete, complete) MUST invalidate the full batch: `currentPlanProvider`, `calendarWeekProvider`, `streakProvider`, `todayWorkoutProvider`, `allExercisePRsProvider` (the coach write paths also invalidate `lastPerformanceProvider`). One missing invalidation = stale UI. The coach paths (tool dispatcher, chat draft `submitWorkoutDraft`, completion prompt) call ONE helper, `invalidateWorkoutSurfaces` in `lib/features/train/providers/workout_surface_invalidation.dart` (OI-370; it leaves out `aiInsightProvider`, which watches `todayWorkoutProvider` and refreshes through it); the other hand-written copies and the dead `WorkoutWriteService.onInvalidate` hook are OI-376.
- **Muster answers (the Muster screen and `recordMusterAnswer` were deleted 2026-11-14, onboarding-fuse-commit; new users get `physique_focus = 'balanced'` at commit; the text below describes the retired bridge; narrowed 2026-09-19, diagnose d6f1b8 — was a stale description of the PRE-restructure bridge):** `InductionService.recordMusterAnswer` (in `lib/features/ai_coach/services/induction_service.dart`) now accepts only `body_part_priorities` — its `_allowedMusterKeys` guard REJECTS (`ArgumentError`, no write on either side) `why_now`, `definition_of_winning`, `known_injuries`, `typical_wake_time`, and `preferred_workout_time` outright, closing a live clobber bug where muster's injuries answer silently overwrote onboarding Details' answer on every completion (muster always ran after onboarding, so muster's write always won). The one surviving key is ALSO bridged into `userBox['profile']` via `_bridgeToProfile`: `body_part_priorities[0]→physique_focus` (single-element only; legacy multi-select skipped). Injuries stays Details screen's job; wake/workout-time stays Edit Profile's job — neither is collected by muster anymore. `ai_snapshot_builder._getInductionAndMusterKeys()` reads all 4 non-`why_now`/`definition_of_winning` fields (`known_injuries`, `typical_wake_time`, `preferred_workout_time`, `body_part_priorities`) straight off `userBox['profile']` now, not the coachBox mirror, so the AI coach's context can't go stale relative to whichever screen (onboarding, muster, or a later Edit Profile change) last touched the data. Never write `body_part_priorities` to coachBox from anywhere else. `backfillMusterToProfileIfNeeded` (same class) is UNCHANGED — still a one-shot migration of any pre-restructure user's stored answers for the 5 retired keys. Pinned by `test/contracts/muster_bridge_backfill_test.dart` + `test/ai_coach/snapshot_keys_test.dart` (the two muster bridge tests were deleted with `recordMusterAnswer`, 2026-11-14).
- **Auth/Hive owner agreement (cross-account guard):** `authUserIdTokenProvider` (in `lib/features/auth/providers/auth_invalidation_provider.dart`) returns `'<anon>'` whenever Supabase `currentUser.id` disagrees with `HiveUserSession.currentOwnerFullId` (the live signOut+signUp race window). The 56 user-scoped Riverpod providers from c4055a all watch this token — they automatically render empty during disagreement and rebuild when the listenable confirms `openForUser` completed. Belt-and-suspenders: `wrapUserScopedBox` (in `lib/core/services/guarded_box.dart`) ALSO checks the same agreement and returns `GuardedBox.empty(authUid)` on disagreement, so reads serve null/empty even if the token-rebuild loop is broken. Never read user-scoped Hive without going through `wrapUserScopedBox`. Pinned by `test/contracts/auth_invalidation_timing_test.dart` + `test/contracts/wrap_user_scoped_box_disagreement_test.dart`.
- **AI coach memory upward sync (audit-2026-05-16 F3-1.1):** `coach_memory.coach_notes` cloud column is populated by `SyncService.syncCoachMemoryNow` projecting Hive `coachBox['coaching_notes']` (Hive key intentionally singular, cloud column intentionally singular too but DIFFERENT word). Pre-fix the upward projection was missing → AI memory lost on every reinstall (9th writer/reader drift instance). Pinned by `test/contracts/coach_notes_upward_sync_test.dart`. Never rename either side without updating BOTH and the contract test.
- **AI coach derive-only surface (2026-05-31, ADR-0012):** The `logPR` tool was **removed** — PRs are never AI-asserted, only derived. A coach `logSet` routes through `WorkoutWriteService.logExercise` (single-set `ExerciseSet`, same canonical writer as the UI active-workout flow); PR state is the app's one PR rule (`prFlagsOf`) over the logged rows (no stored flag or rescan since OI-538 4e-i-b3-ii-b), and the home/profile PR snapshot computes best-per-set from `exlog_*` via `WorkoutRepository.loadAllExercisePRs`. Completion is likewise **derived**: the dispatcher's `_maybeCompleteScheduledDay` auto-calls `WorkoutWriteService.markCompleted` after a coach `logSet` on a date that has a `schedule_*` row once every planned exercise is logged (idempotent — skips if already `completed`; since 2026-11-10 the decision is the shared `decideCoachDay`, OI-490 / `24e630`: never a future, rest, moved, dropped or no-plan day; the `completion_prompt_<date>` row stays local-only), replacing the removed `markWorkoutComplete` tool. Never call the legacy `WorkoutRepository.logSetWithPrRescan` from the dispatcher; that path was one of Test #16.1 Bug A's rogue exlog_* key formulas and bypasses the WriteService mutex + telemetry — its declaration is now deleted. Pinned by `test/contracts/derive_only_tool_surface_test.dart`, `test/contracts/coach_derived_pr_and_completion_test.dart`, and `test/contracts/no_legacy_log_set_with_pr_rescan_declaration_test.dart`.
- **AI coach chat photo references do NOT sync (OI-77, 2026-07-30):** `SyncService._syncCoachInteractions` push (`lib/core/services/sync/sync_coach.dart:149-157`) and `_restoreCoachInteractions` restore (`:204-217`) payloads carry no `media_*` field at all — not `media_url`/`media_type` (pre-existing), and not the coach-media-consent batch's `media_storage_path`/`media_save_state`. A historical AI-coach chat message with a photo degrades to caption-only text after a cross-device restore; the photo itself survives in Storage (an already-saved copy still renders in `SavedCoachPhotosScreen`, which lists directly from Storage, not restored Hive state) — only the inline chat-bubble thumbnail and save-consent chip are lost. Tracked, not yet fixed — see `docs/audit/open_issues.md` OI-77.
- **WorkoutScheduleService (audit-2026-05-16 E.6):** Every schedule mutation (markCompleted, markSkipped, hold week, swapExerciseInDay, shortenDay, day swap, assignTemplateToDate, unscheduleTemplateFromDate; copy week and Travel Mode were removed 2026-11-30, ADR-0023) routes through `WorkoutWriteService.upsertScheduled` for mutex + fan-out. 3 non-schedule writes (2 `_planKey` plan upserts + 1 template `last_used_at` stamp) stay direct + fire explicit `unawaited(SyncService.instance.syncWorkoutData())` adjacent. 1 internal `displacedKey` backup stays direct (rollback state, no cloud sync needed). Pinned by `test/contracts/workout_schedule_service_uses_write_service_test.dart`.
- **HealthWriteService (audit-2026-05-16 E.7):** Canonical writer for the health domain (sleep, weight, measurement, water, urine, hydration) mirroring `WorkoutWriteService` + `NutritionWriteService`. Per-(kind, date) mutex via `_acquireLock`. Every key uses `istDateStr(date)` (closes the F2-R2 IST drift in `profile_provider.logSleep`). Sole writer for all UI-layer health mutations — `profile_provider.BiometricNotifier.logSleep`, `nutrition_provider.WaterIntakeNotifier`, `nutrition_provider.UrineColorNotifier`, `nutrition_provider.HydrationSaveNotifier`, `home_provider.WeightLogNotifier`, `onboarding_provider` initial weight, `conversational_log_handler._logMeasurement`. The list key `coachBox['sleep_logs']` write in `conversational_log_handler._logSleep` is intentionally direct (list-append semantics) — documented with audit comment. Pinned by `test/contracts/health_write_service_writer_to_reader_test.dart` (15 tests).

### Hive field-name contract

WriteService output keys are a contract with every consumer. Field renames must:

1. Update the writer.
2. Update every consumer in the same PR (grep for the old field name).
3. Update or add a round-trip test in `test/contracts/`.

Current contracts:

- **`exlog_*`** (`WorkoutWriteService`) — fields: `exercise_name`, `date`, `sets[]` (List of Map), `set_number`, `reps_completed`, `weight_kg`, `volume_kg`, `logging_type`, `source`, `updated_at_ms`, optional `notes` (no `is_pr` since OI-538 4e-i-b3-ii-b).
  Consumers: `WorkoutReceiptData.fromExerciseLogs`, `WorkoutRepository.getExerciseLogsForDate`, `AiCoachRepository.buildAiContext` (recent_logs section), calendar week provider, the app's PR rule (`prFlagsOf`), `SyncService.syncWorkoutData` cloud projection.

- **`nlog_*`** (`NutritionWriteService`) — fields: `log_key`, `entry_id` (a6c4e2, never changes), `date`, `meal_type`, `total_calories`, `total_protein`, `total_carbs`, `total_fat`, `total_fiber`, `items[]` (List of Map; per-item keys: `name`, `quantity_g`, `calories`, `protein`, `carbs`, `fat`, `fiber`), `source`, `logged_at`, `created_at`. Consumers: `TodaysMealsCard`, `NutritionRepository`, `home_provider` daily-completion ring, `AiCoachRepository.buildAiContext` (meals_today / nutrition_trend_7d), `SyncService.syncNutritionData`.

If you rename a field in a WriteService, the corresponding contract test in `test/contracts/<x>_write_to_read_contract_test.dart` must be updated in the same commit. The receipt-rendering bug in APK Test #7 (set_number vs sets_completed) is the canonical failure mode this contract prevents.

### Sync fan-out contract

Two domain entry points are the contract for "everything in the
{workout, nutrition} domain is now in cloud":

- `SyncService.syncWorkoutData()` MUST fan out to every workoutBox
  prefix and the workout-domain healthBox keys. Currently:
  `_syncWorkoutLogs`, `_syncExerciseLogs`, `_syncScheduleCompletions`,
  `_syncWorkoutTemplates`, `_syncScheduledWorkouts`, `_syncStreaks`, `_syncSessionChanges` (OI-718).
- `SyncService.syncNutritionData()` MUST fan out to every nutritionBox
  prefix. Currently: `_syncNutritionLogs`, `_syncWaterLogs`,
  `_syncSavedMeals`.

Adding a new Hive prefix in either domain requires updating the matching
`syncX()` AND the contract test
(`test/contracts/sync_fanout_contract_test.dart`).

The 2026-05-03 sync gap (templates / schedules / streaks invisible to
cloud for >24h, **with `scheduled_workouts.template_id` and
`user_saved_meals.id` silently uuid-rejecting since 2026-04-18**) was the
canonical multi-failure-mode this contract prevents. `weeklyFullSync()`
remains the safety net but is no longer the only path for workout-domain
or nutrition-domain rows reaching cloud.

### The plan push is NOT part of the workout fan-out (OI-189, 2026-09-13)

The plan's cloud copy (until OI-530 Landing C the `user_progress.plan_json` whole-blob mirror of the workout box's
`plan_start_date`/`plan_end_date`/`schedule_*`/`displaced_*` keys, restored verbatim by `_restoreWorkoutPlan`; since
Landing C the week rows + plan row of the next section, restored by `_restoreScheduleWeeks`) is pushed by a SEPARATE,
targeted method —
`SyncService.pushWorkoutPlanForSyncDomain()` (`sync/sync_workout.dart`) — that
is **not** one of `syncWorkoutData()`'s fan-out targets above. A caller that
only fires `syncWorkoutData()`/`syncWorkoutDataNow()` after touching the plan
window does NOT push the plan (the week rows + plan row; `plan_json` before Landing C); `weeklyFullSync()` is the only
other caller.

**Invariant established by OI-189 (diagnose `b9e4d1`):** every writer that
SWEEPS non-completed rows past `plan_end` or MOVES the window
(`plan_start_date`/`plan_end_date`) must call `pushWorkoutPlanForSyncDomain()`
immediately after, or the swept/moved state is invisible to the cloud copy
and the plan restore/`PlanWindowReanchor` can resurrect it on the next
restore. Two exceptions, both deliberate: (1) `generateAndSchedule` (writer A)
pushes only when explicitly told to (`pushPlanWindow: true`, passed only at
the two live phase-advance sites) — its reinstall/repair callers generate a
plan on a fresh Hive BEFORE the cloud restore runs, and a push there would
overwrite the only real copy; (2) the push guards on
`SyncService.pausedForSimulation` first, so the dev year-sim harness's
in-loop advances no-op it (its own end-of-run flush pushes once instead).

### Schedule sync by week row (OI-530 Landing B 2026-11-28 built dark; Landing C: the only path)

Plan `docs/plans/oi530-per-day-schedule-sync.md`. The whole-history `plan_json` bundle (927 KB on the founder's
account, 2.28 MB per upload at two years) is replaced, step by step, by one cloud row per IST Monday-Sunday week
(`user_schedule_weeks`, `days` = that week's `schedule_<date>` map) plus one plan row per user (`user_workout_plan`:
`plan`, the phase window, `weeks` = the manifest). Migration 192 (applied 2026-11-28): own-row RLS, no delete policy,
anon revoked, a no-op-suppressing touch trigger that stamps `updated_at`.

- **Same behaviour, smaller unit.** Weeks feed the SAME merge as the bundle (ghost filter, then
  `PlanIntegrityReconciler.mergeScheduleBundleIntoHive`: L1 rest guard, L3 arrangement, completed preserve), always
  as whole weeks (a swap inside a week arrives on the other device in one row); merge only, never delete. A week row
  the manifest does not list is ignored, as a key absent from the bundle is never seen.
- **Push** (Landing C: no switch, no bundle): only from `_syncWorkoutPlan`, never the `syncWorkoutData()` fan-out
  (the OI-189 invariant above holds unchanged). Each changed week is upserted alone (`SyncSkipDomain.schedWeek`,
  key = the week's Monday); then the plan row (`planRow`) on every non-aborted pass (Landing C plan 3.1), whose
  manifest lists a local week only when this pass confirmed it or the stored manifest lists it, so it never lists a
  week the cloud lacks and one failing week cannot hold back a plan or window edit. With no stored manifest (first
  launch of the build, after `clearAll` or sign-out) the plan row goes only when every changed week confirmed. The
  `user_progress.plan_json` bundle is no longer written.
- **Restore and launch pull** (Landing C: no switch): every plan restore is `_restoreScheduleWeeks`
  (`sync/sync_sched_weeks.dart`) through `_restoreScheduleWeeksReported`: FULL (watermarks ignored) from
  `restoreFromCloud`, the legacy step A of `restoreFromCloudForUser` and `restoreWorkoutPlanForSyncDomain`;
  incremental from the per-launch `_launchPlanRestore`. The launch asks for the plan row and weeks with
  `updated_at >= watermark - 2 min` (a full pull on the first run or when the incremental read returns 1000 rows),
  then the stateless manifest catch-up (every listed week with no keys-index entry) and the per-week self-heal (a
  listed key missing locally). Watermarks are written only after the owner check. The single-call restore always
  sends `kSingleCallRestoreBody` (`{"week_rows": true}`) and feeds the two row sets in; an Edge Function that
  predates the flag omits the keys, which is a bundle fault, so the legacy restore runs. No user plan row = no
  schedule restored (no bundle fallback): the Landing C backfill (`test/sql/oi530_week_rows_backfill.sql`, before
  the merge) is what gives every existing account its rows.
- **Device bookkeeping** (SoT `schedule_week_sync_state`): `sched_week_manifest`, `sched_week_keys_index`,
  `sched_week_pull_wm`, `plan_row_pull_wm`; `SyncSkipIndex.clearAll` deletes all four, so a `sync_epoch` bump or the
  sim reset re-pulls every week. The old bundle fingerprint's domain (`SyncSkipDomain.plan`, workoutBox
  `sync_plan_payload_hash_index`, SoT `sync_workout_plan_payload_hash_index`) was retired at Landing D: the key is
  listed in `kRetiredSkipIndexKeys`, which `clearAll` also deletes (not counted in `cleared`, a throw counts in
  `failed`), so a value an older build stored still goes.
- **Server readers:** `partial_day_loader.ts` reads today's row from this IST week's row only (the `plan_json`
  fallback and env `PARTIAL_DAY_WEEK_ROWS` are gone; live after the `workout-window-closing` / `streak-guardian`
  redeploy). The boot heal (`PlanIntegrityReconciler.reconcile`) reads `SyncService.scheduleWeeksBundle`.
- **One reload per app start** (scale phase 4a-2): the splash announces the reload of `/restoring`; `_restoreIfNeeded`
  (in `checkAndSync`) waits for it and reads nothing when it covers the launch restore. So the launch pushes, the weekly
  sweep and the snapshot follow the merged cloud rows and stay out of the opening burst. `LaunchReload`, SoT `launch_reload`.
- **One statement first** (scale phase 4a-1, `docs/plans/scale4-startup-sync.md`): `restore-user-snapshot` asks the
  database function `public.restore_bundle()` (caller's token, row security applies) before its own reads, when the app
  sends `week_rows`. Function missing, refused, switched off (`RESTORE_BUNDLE=off`), over its 8 s limit or more than 8 MB:
  the reads. Database in trouble (no connection, no answer): 500 at once, no reads. A read changed in `restore_reads.ts` / `paged_reads.ts`
  needs a new version of the function; `scripts/ci/restore_bundle_check.py` compares the two on every pull request.
- **Landing D** (`docs/plans/oi530-landing-d-cleanup.md`, three review rounds): CODE (merged before the founder's
  APK): `restore-user-snapshot` never reads `plan_json` (`workout_plan` is a static `[]` slot for every caller, the
  `user_progress` row goes out without the column; the Landing A switch `RESTORE_SINGLE_PLAN_READ_OFF` is gone),
  `SyncSkipDomain.plan` retired (above). The three app strippers of `plan_json` (`sync_profile.dart`
  `_restoreUserProgress`, `UserRepository._controlPlaneKeys`, `ScheduleHybridRepairMigrator`) STAY: the column exists
  until the drop and no APK follows this one; after the drop they are no-ops. LIVE (after the APK and the device
  check, each its own go): the read-only gate `test/sql/oi530_cleanup_gate.sql` (bundle-set hash H unchanged since
  2026-11-29 10:07 IST, else g1-g4), the top-up only if H changed, the restore-user-snapshot deploy, migration A
  (private backup + null, drafted at `test/sql/oi530_plan_json_backup_null_draft.sql`), a 24 h soak, migration B
  (drop, `test/sql/oi530_plan_json_drop_draft.sql`; the late-write recipe `test/sql/oi530_plan_json_late_rebackup.sql`
  if a value came back). Orphan week rows are kept (readers ignore unlisted weeks). Rehearsal:
  `test/sql/oi530_plan_json_cleanup_local.sh`.

### Streak freezes: the server decides (OI-674, diagnose `7e4b1d`, 2026-12-11)

The freeze columns of `user_progress` (`streak_freezes_available`, `_used_dates`, `_last_refill`,
`_first_pro_grant_done`, plus `streak_freezes_server_owned` and `streak_freezes_last_gap_reset`) are NOT synced by
push and merge any more. One database function, `settle_streak_freezes(p_client_ist_date, p_candidates,
p_gap_start)`, is their only writer; a device asks and replaces its cache with the answer. Plan
`docs/plans/streak-freeze-spend-integrity.md`; device row in `lib/core/services/.claude/rules/streak-rank-phase.md`
(`streak_freeze_server_settle`).

Why: every device used to decide a spend from its OWN copy of the schedule, and two devices then reconciled by
"lower count wins, union of the ledger". A long-open web tab spent a freeze on a day the phone had completed
hours earlier (2026-12-10), and that merge cannot give a wrong spend back.

- **What a device sends:** the fresh missed days its read-only streak walk visits (at most 60), each with
  `local_newer` (it holds an unpushed swap of that day, or its copy of the week differs from the fingerprint the
  week push last confirmed), its IST date, and a gap date still to be acknowledged.
- **What the function reads:** `workout_schedule_completions` (a completion = never a miss), the cloud day row
  `user_schedule_weeks.days->'schedule_<date>'` of a week listed in `user_workout_plan.weeks` (anything else is
  "no cloud evidence", never "not a workout day"), `subscriptions` (tier; the lapse clamp waits 72 hours after an
  `active` or `expired` row's end, or after any row's creation). A millisecond stamp outside 1970..2100 in a day
  row is read as no stamp.
- **Verdicts:** `covered`, `completed`, `unknown` (the device is newer than the cloud: nothing is spent, the
  device pushes its plan once and asks again), `not_workout`, `unfundable`, `spent`, `no_stock`, `beyond_break`.
- **Order:** refunds for spends that were not misses, gap reset, days before this IST Monday from the old stock,
  the weekly +1, this week's days.
- **A device whose restore has not settled** sends no candidates and `p_history_ready: false`: the function
  judges no day and gives no weekly credit (a credit stamped then would put last week's miss, sent after the
  restore, beyond the stamp), and still does the first-PRO grant, the lapse clamp, the refunds and the gap
  reset. A sign-out or account change detaches a call that is still out, and its answer is dropped.
- **Old builds:** `update_streak_progress` answers NULL (their "version mismatch") for a row the function owns, so
  an old build can no longer change the cloud count; it retries three times and drops.
- **Restore:** `_restoreFreezes` and the progress merge's freeze family REPLACE the local keys with the cloud's
  (`StreakProgressService.replaceFreezeKeysFromCloud`); nothing is pushed back.
- **Switches:** `streak_settle_config.enabled` (server: `false` restores the old RPC and makes devices run the old
  bodies), `configBox['disable_server_freeze_settle']` (one device), `pausedForSimulation`.

### Restore-completeness sync (Theme A — Test #11, 2026-05-04)

Three additional ad-hoc sync methods exist outside the workout/nutrition
domain fan-outs. These cover surfaces that were Hive-only before Test #11
and silently lost on reinstall:

- `SyncService.syncFreezes()` — pushes `streak_freezes_{available, used_dates, last_refill}` into `user_progress`. Called from `WorkoutRepository.consumeMissedDayIfFreezeAvailable` (consume freeze; the query-named `calculateCurrentStreak` shim was deleted in OI-44 Unit 6) + `home_provider.StreakFreezeNotifier._refillIfNewWeek` (weekly refill).
- `SyncService.syncNotificationsInboxEntry(Map entry)` — upserts a single inbox entry to `notifications_inbox`. Called from `NotificationInboxService.record` after every Hive write.
- `SyncService.syncSavedDietPlan(Map planJson)` — upserts to `saved_diet_plans` (one row per user). Called from `diet_plan_screen._savePlan` after `UserRepository.saveDietPlan`.

Restore (`SyncService.restoreFromCloudForUser`) pulls these 3 surfaces +
`rank_promotions` history (last 20) + `coaching_notes` from `coach_memory`
+ folds `SubscriptionService.verifyFromServer(force: true)` as the final
restore step (was previously a separate post-auth hook in
`auth_provider.dart` — that callsite is kept as a fast-path fallback).

The `_*` private helpers in `sync_service.dart` are: `_restoreFreezes`,
`_restoreNotificationsInbox`, `_restoreSavedDietPlan`,
`_restoreRankPromotions`, `_restoreCoachMemory` (extended in Test #11 to
also pull `coaching_notes`).

Adding a new Hive-only surface that paying users would lose on reinstall
requires (1) a cloud column/table, (2) a `syncX()` method on SyncService,
(3) a `_restoreX()` method called from `restoreFromCloudForUser`, AND
(4) a contract test in `test/contracts/restore_completeness_writes_test.dart`
(currently 7 tests).

## Session changes: a restore that is owed until it succeeded (OI-718)

`user_session_changes` (migration 216) holds one row per Active Workout session: `payload` is the session map of
`session_changes_<date>` as stored on the device. Plan: `docs/plans/athlete-state-as1c-session-changes-sync.md`.

- **Push**: `_syncSessionChanges`, in `syncWorkoutDataNow` and `weeklyFullSync`; `recordSessionChanges` fires the
  workout push itself, because the pass `markCompleted` started may already have read the box. The pushed copy goes
  through `sessionChangesRow` (pure): text `jsonb` refuses is replaced by U+FFFD, a row that cannot be sent is
  reported once per app run and stays on the device.
- **Restore**: NOT part of the sign-in restore. `restoreSessionChangesIfOwed` runs at every launch, unawaited, right
  after `_restoreIfNeeded` in `checkAndSync`, until the marker `workoutBox['cloud_restored_session_changes']` holds
  this build's shape version. A failed read, a failed day or an account change leaves it owed; a skipped row does not.
- **Merge**: `WorkoutWriteService.mergeRestoredSessionChanges` under the day's lock; the date is the row's STRING,
  never a `DateTime`. It only adds sessions, never replaces or evicts one.
- **Switch**: `configBox['disable_session_changes_sync']` stops both; the restore stays owed.

## The decision log: one op both ways (AS3b-1)

`user_proposal_decisions` (migration 218) holds one row per answer to a suggestion card. Plan:
`docs/plans/athlete-state-as3b1-decision-log.md`. `syncProposalDecisions` (`sync/sync_proposals.dart`):

- **Send**: each event without `server_at`, one insert-ignore each, in order. A refusal of the event itself
  (`isDecisionRefusal`: SQLSTATE 22 / 23, PGRST102, 400) counts against it and the loop goes on; anything else ends the
  sending, not the pass, and is reported as `sync_proposal_decisions` (the sweep re-sends).
- **Read**: all of the user's rows, which confirms what was sent and brings another device's.
- **Call sites**: after a tap; the end of a succeeded `restoreFromCloudForUser`; `weeklyFullSync`; `checkAndSync` through
  `syncProposalDecisionsAtLaunch`, only while something is owed or the box has never read the cloud, so an ordinary
  app opening sends nothing. An account's first launch reads once; a box this build cannot read
  (a newer version's log after a downgrade) reads at every launch. One pass at a time; one past 60 s ends at its
  next await. A next phase built right after a restore waits for the first read (`firstReadOfProposalDecisions`, 5 s at
  most): it joins the restore's own pass, and asks itself, at each such build, only while that read has never worked.
- **No skip index**: `server_at` is the receipt.
