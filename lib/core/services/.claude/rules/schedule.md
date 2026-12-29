---
paths:
  - "swap_service.dart"
  - "streak_progress_service.dart"
  - "deload_evaluator.dart"
  - "day_swap/**"
  - "workout_schedule_read_service.dart"
  - "workout_schedule_write_service.dart"
  - "workout_schedule_service.dart"
  - "template_service.dart"
  - "template_assign_copy.dart"
  - "template_identity.dart"
  - "template_identity_migrator.dart"
  - "template_names.dart"
  - "pending_template_deletes.dart"
  - "plan_integrity_reconciler.dart"
  - "plan_window_reanchor.dart"
  - "schedule_hybrid_repair_migrator.dart"
  - "scheduled_workouts_resync_migrator.dart"
  - "l2_custom_append_repair_migrator.dart"
  - "auto_appended_custom.dart"
  - "completed_title_healer.dart"
  - "workout_write_service.dart"
  - "sync/sched_unpushed_swaps.dart"
  - "sync/sched_week_rows.dart"
  - "sync/schedule_completion_time.dart"
  - "sync/sync_sched_weeks.dart"
  - "sync/sync_workout.dart"
  - "sync/sync_skip_index.dart"
  - "sync_domains/workouts_sync_domain.dart"
  - "sync_service.dart"
  - "sync_flags.dart"
  - "service_providers.dart"
  - "day_rollover_service.dart"
---

# Schedule, day swap, templates and plan restore

## Single-source-of-truth contracts

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `day_swap_engine` | `swap_service.dart` `SwapService.swapDays` — the ONE entry point (Train drag, ⇅, Home long-press, coach); every check re-runs at confirm time under `WorkoutWriteService.swapScheduledDays`'s two-date lock, and the whole swap (allowance check → write → `recordSwap`) runs under `SwapService._withWeekLock` (one lock per IST Mon–Sun week; `e2b9d4`). Counted only after the write succeeds. **Horizon (OI-594, `c1e594`):** a week more than `DaySwapRules.maxWeeksAhead` (8) weeks after this one is refused `tooFarAhead` right after the pair check, before the lock, the write and the count (`swapHorizonOf`, the server's `validateWeekStart` window, fixture `day_swap_horizon_fixture.json`); a past week keeps the `past` lock. OI-348 P3 (`missed_day_rescue`): a MISSED past day may swap with today's true rest day only (`DaySwapRules.pairLock`/`rescueLockOf`, never for the coach origin; `preview(origin:)` agrees); the past row gets `rescued_into`; then `StreakProgressService.settleRescueRefunds` (ledger marker `refund:<date>`, counted by `mergeFreezeProgress` only on a side that debited the date) + reckon. Switch `disable_missed_day_rescue`. | `day_swap_provider.dart`, `SwapPickerSheet`, `DaySwapRowTrailing`. |
| `day_swap_allowance` | (`DaySwapOrigin.missedCard`, Home's question about a missed workout, neither asks nor spends it: `spendsAllowance`; test `test/services/day_swap/missed_card_swap_test.dart`.) `day_swap/day_swap_allowance.dart` `DaySwapAllowance.recordSwap` — phone copy at `userBox['day_swap_allowance']` (+1 on the phone immediately, then a background `consume-day-swap` call corrects it; server wins when it answers, no answer keeps the phone copy). **OI-287 (`1e852c`):** `refreshFromServer({force})` makes the ACCOUNT's counts the phone copy through the function's read mode (`{mode: 'read'}`, nothing spent; the copy is per device and a sign-out wipes it). Triggers, all fire-and-forget through `SyncService._refreshDaySwapAllowance`: the launch restore (`_restoreIfNeeded`, in a `finally`, forced), the sign-in restore (`restoreFromCloudForUser`, in a `finally`, forced) and app resume (`_onAppResumed`, at most one read per 2 minutes). Never from a widget or provider build (a write bumps `revision`). The server wins both ways: a stored week the reply does not list reads 0. No read while a consume is in flight; a reply is dropped when a swap was recorded meanwhile, when the session it began under is gone (box closed or owner changed), or when it changes nothing (no write, no revision bump). The stored `pro` is the tier the limit belongs to: the SERVER's from both replies (a consume reply without it stamps the caller's). A 400 (a function without the read mode) is silent. Kill switch `configBox['disable_day_swap_allowance_read']` (`SyncFlags.daySwapAllowanceReadEnabled`) | `DaySwapAllowance.current` → `daySwapAllowanceProvider`, the picker/confirm sheets' allowance line, the coach snapshot's `swaps_left`. Tests `test/contracts/day_swap_allowance_writer_to_reader_test.dart` (group refreshFromServer), `test/sync/day_swap_allowance_restore_triggers_test.dart`, `test/contracts/day_swap_allowance_read_wiring_test.dart`. |
| `schedule_arrangement_stamp` | `day_swap/day_swap_rules.dart` `buildSwap`/`landed` set `arranged_at_ms` inside the build function `SwapService.swapDays` passes to `swapScheduledDays` (which only writes it); `upsertScheduled`'s `carriesArrangement` carries it forward on a non-swap, non-restore rewrite | `plan_integrity_reconciler.dart` `snapshotArrangementWinsKeys` (restore-merge L3, `docs/architecture/sync.md`). |
| `sched_unpushed_swap_marker` (OI-532, `f5a2c8`) | `swapScheduledDays` marks both dates (`sync/sched_unpushed_swaps.dart`, `workoutBox['sched_swap_unpushed']`) in flight + before the first row write and again after the last; `_syncScheduledWorkouts` clears a date only on `pushIfChanged` true AND an unchanged token read with the row (a marked Case 2 omitted-template-key confirm stays unconfirmed); prune of rowless dates at pass end. Kill switch `disable_sched_unpushed_swap_guard` | `_restoreScheduledWorkouts` keeps a pending date's local row byte-identical (also one marked/cleared since the fetch: `fetchMark()` before the fetch, the single-call restore passes its own); cloud `completed` still lands; no local row → restores. `_onUserChanged` calls `resetForUser`. Test `test/sync/sched_restore_unpushed_swap_test.dart` |
| `completed_title_follows_log` (OI-284, diagnose d4a7e1) | `completed_title_healer.dart` `CompletedTitleHealer.run` — after a SUCCEEDED `restoreFromCloudForUser` (`SyncService.healCompletedTitlesAfterRestore`, wrapper before the core) and at the tail of `restoreFromCloud`: a completed non-template row's `workout_name` := its own `wlog_<date>` name (local Hive only; title ONLY; guards + placeholder set `kPlaceholderWorkoutNames`; kill switch `disable_completed_title_heal`). It must NOT bump `restoreCompletedTick` (the background heal bumps it LAST via `DayRolloverObserver.reckonAndNotifyAfterRestore`; since b4e7a1 streak decay is gated by `restoreSettledForCurrentUser`, not the tick). Not hooked on `restoreLightweightAlways` (restores no logs) or the `*ForSyncDomain` entry points (flag-gated off): whoever flips them, or OI-279's resume-pull, calls `CompletedTitleHealer.run()` after restoring logs. | Train row / Home Today widget title (`schedule_<date>.workout_name`); the completed card still reads `wlog_<date>`. Test `test/contracts/completed_title_follows_log_test.dart`. |
| `schedule_week_sync_state` + `sync_schedule_week_payload_hash_index` / `sync_plan_row_payload_hash_index` (OI-530; the schedule's only cloud copy since Landing C, no switch) | `sync/sync_workout.dart` `_pushScheduleWeeks` (inside `_syncWorkoutPlan` only, never the fan-out; no `plan_json` bundle is written): one `user_schedule_weeks` upsert per changed IST week (`SyncSkipDomain.schedWeek`), then the `user_workout_plan` row (`planRow`) on every non-aborted pass, its manifest = local weeks confirmed this pass OR in the stored manifest (no stored manifest: only when every changed week confirmed; Landing C plan 3.1), then `sched_week_manifest` + `sched_week_keys_index` | `sync/sync_sched_weeks.dart` `_restoreScheduleWeeks` (every plan restore: `restoreFromCloud`, the legacy step A and the sync domain run it FULL via `_restoreScheduleWeeksReported`; the launch pull incremental): plan row -> `_applyCloudPlanAndWindow`, weeks by watermark (`sched_week_pull_wm`, minus 2 min; 1000 rows -> full pull), manifest catch-up, per-week self-heal, the shared merge; the single-call path always sends `kSingleCallRestoreBody` (`{week_rows: true}`) and passes its rows. The boot heal reads `scheduleWeeksBundle`. `clearAll` deletes `SchedWeekRows.resetKeys` and `kRetiredSkipIndexKeys` (the old plan-bundle index `sync_plan_payload_hash_index`; its domain `SyncSkipDomain.plan` was retired at Landing D; neither is counted in `cleared`, a throw counts in `failed`). Tests `test/sync/sched_week_{push,restore}_test.dart`. `docs/architecture/sync.md` |

`swapScheduledDays` (`workout_write_service.dart`) is the day-swap engine's one atomic write (`WriteSource.daySwap`, two-date lock, all-four-keys-or-none); its `carriesArrangement` helper is the sole decider of when `upsertScheduled` carries an `arranged_at_ms` stamp forward. `ScheduleHybridRepairMigrator` is a ONE-TIME PER-USER repair gated by `workoutBox['hybrid_schedule_repair_v1_done']` — deliberately NOT `migrationBox`
(a single shared box opened once per device), because `workoutBox` is opened per-user via
`HiveUserSession.openForUser`, so a second account signing into the same device is repaired too.

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Restore skips the cloud plan when a local plan already exists | The plan restore (`_restoreScheduleWeeks` since OI-530 Landing C; `_restoreWorkoutPlan` before) must NOT early-return on `current_plan != null`; apply the cloud schedule authoritatively via `PlanIntegrityReconciler.mergeScheduleEntry` (completed-day-preserving) — cloud `scheduled_workouts` has no exercises column. Boot heal `PlanIntegrityReconciler` (`needsHeal`, kill-switch `disable_plan_integrity_reconciler`). Diagnose a7d3f1. | `feedback_writer_reader_field_drift_recurring.md` |
| Restore/reconcile merge refills a local rest row with stale workout content (L1) | `PlanIntegrityReconciler.mergeScheduleEntry` never refills a local `rest`-type/status row; kill switch `disable_rest_row_refill_guard` (the `_normalizeHybrid` normalizer stays live regardless). Diagnose `b6e1c8`. A `reason: 'pre_onboarding'` row of the cloud replaces the plan's own planned session (a second phone's sign-in wrote it; `8e2f51`). | `docs/architecture/sync.md` 'Sync skip pattern' point 6, `plan_integrity_reconciler_*_test.dart` |
| An older arrangement from another device overwrites a newer local swap on restore (L3) | `PlanIntegrityReconciler.snapshotArrangementWinsKeys` compares MAX `arranged_at_ms` per Mon–Sun IST week and lets the snapshot win only on a STRICT `>`. Kill switch `disable_swap_arrangement_merge`. A completed row is never a candidate. | `docs/architecture/sync.md` 'Sync skip pattern' point 6 |
| Restore re-downloads and re-writes an unchanged plan every launch (L2) | Two skips, ONE kill switch (`disable_plan_merge_skip_when_known`): skip a WEEK's merge (the whole bundle before OI-530 Landing C) only when its fingerprint matches AND every listed `schedule_<date>` key still exists locally (an OI-252 ghost day whose `tmpl_<uuid>` key is also absent counts as present; `a3e7d9`); `mergeScheduleBundleIntoHive` writes only when the merged result differs. | `docs/architecture/sync.md` 'Sync skip pattern' point 6 |
| A schedule write's `WriteResult` is dropped and the screen says done (`5aa251`, `8f3d22`, `7c2e91`) | Bind the result of `upsertScheduled` to a name and branch on it. `assignTemplateToDate` returns `AssignTemplateRejected(writeFailed)` (and removes only the `displaced_<date>` backup it wrote itself); `unscheduleTemplateFromDate` returns `false` and KEEPS the backup when the restore fails; `swapExerciseInDay` / `shortenDay` throw `write_failed`, and `workout_moved` for a `moved` / `dropped` row. A coach handler holding an IST date string passes `utcDateOfIstDateStr` (`ist_date.dart`), never `DateTime.parse`. Test seam: `WorkoutWriteService.debugUpsertScheduledResultForTests`. The two Train routes word a refused template day through `TemplateAssignCopy`. App-side sites still dropping the result: OI-543; `assignTemplateToDate`'s local-date input: OI-544. | `test/contracts/upsert_scheduled_result_not_dropped_test.dart` (source sweep with fixtures), `template_assign_write_result_test.dart`, `swap_shorten_write_result_test.dart` |
