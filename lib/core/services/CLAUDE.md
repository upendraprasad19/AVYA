---
scope: core_services
parent: ../../../CLAUDE.md
created: 2026-05-18
updated: 2026-12-24
status: active
---

# Core Services — Local Rules

> This file is auto-loaded by Claude Code when working under `lib/core/services/`.
> Root CLAUDE.md (../../../CLAUDE.md) contains process invariants and a pointer index.

## What lives here

`lib/core/services/` is the **service layer between widgets and storage**. Every
write to Hive that participates in cloud sync goes through a *WriteService*
class (`WorkoutWriteService`, `NutritionWriteService`, `HealthWriteService`,
`ProfileWriteService`, `WaterTargetService`, etc.). Every read with a public
domain contract goes through a *ReadService* (`WorkoutReadService`,
`NutritionReadService`, `HealthReadService`). Widgets and Riverpod providers
**must never call `Hive.box(...)` directly** — the WriteService wires
provider invalidation + sync fan-out + telemetry as one atomic unit.

Also in this directory:

- `sync_service.dart` + `sync/sync_*.dart` — orchestrator + per-domain sync extensions.
- `hive_service.dart` — boot, lifecycle compaction, user-session swap.
- `hive_user_session.dart` — cross-account ownership lock (`auth_hive_owner_agreement`).
- `auth_session_bootstrapper.dart` — post-auth decision tree owner.
- `subscription_service.dart` — entitlement. **Three entry points (`a9c4e1`):** `isPro()` = DECISION path (may WRITE); `proStateSnapshot()` = PURE read, **required in every Riverpod build method**; `evaluateEntitlement()` = enforce at boot/account swap. Gate via `gateAndVerify()`. Kill-switch `disable_cqrs_pure_pro_read`; gate `scripts/check_cqrs_query_naming.dart`.
- `error_telemetry.dart` — `recordNonFatal` (the helper every catch block must use).
- `usage_counter_service.dart` — increment-at-API-call counters (post Test #11).
- Migrators: `exlog_key_migrator.dart`, `nlog_key_migrator.dart`, `hive_field_rename_migrator.dart`, `user_config_migrator.dart`, `legacy_goal_healer.dart` (Unit 3B, OI-487: after every SUCCEEDED `restoreFromCloudForUser` and after the launch-path `_restoreIfNeeded` (both branches), a stored `strength` goal becomes `build_muscle` (+ the Strength focus when the focus is Balanced / empty) and `recompose` becomes `lose_fat`, with the new targets, in ONE `ProfileWriteService.patchProfileWith` write decided under the profile lock after an owner re-check; local write + the normal profile push, no awaited network; kill switch `disable_legacy_goal_heal`; SoT `legacy_goal_heal`), `body_fat_default_healer.dart` (nulls a legacy fabricated body-fat `18.0` where `body_fat_percent==18.0 && body_fat_assessed_at==null`; clears the CLOUD column FIRST, then local; idempotent; kill-switch `disable_bodyfat_heal`), `l2_custom_append_repair_migrator.dart` (c3e9a4: one-time per-user strip of the customs the removed generator lever L2 put into planned rows after today; predicate `auto_appended_custom.dart`, shared with the repeat-pin read; writes through `upsertScheduled(ifUnchangedFrom:)`; post-restore, after `PlanIntegrityReconciler`; kill-switch `disable_l2_custom_strip`), etc.

## Rules by topic

The rules below are split: each topic file loads by itself when one of its code files (the `paths:` at its top) is read or edited.
Looking for a concept, or working without that automatic loading: open the file. A NEW code file, or a rule that names one, goes through `test/scripts/rule_topic_files_test.dart`.
A NEW file belongs to no topic yet: read the topic it will belong to BEFORE writing it, its rules for new code included.

| Topic file | Concepts and pitfalls in it |
|---|---|
| `.claude/rules/food.md` | `nutrition_total_calories` / `food_log_delete_with_undo`; `nutrition_item_move` (step 5b, `5b2d71`); `meal_relog`; `custom_food_mutations` (step 4a, `d3b7e1`); `custom_food_delete` (step 4b, `b3c7d4`); `custom_food_lock` (step 4c, OI-588, diagnose `a2d7c5`); `custom_food_adopt_edit` (OI-579, diagnose `0addc4`); `custom_food_values` (step 6a, bug class 2.188); `custom_food_unit` (step 6b, bug class 2.189); `logged_item_amount_text`; `nutrition_logged_unknown` (step 6d-i, bug class 2.190); `saved_food_resolution` (programme step 7); `sync_nutrition_log_payload_hash_index`; `nutrition_slot_sync` (a6c4e2, OI-348 1a-ii); `nutrition_pull_copy_cleanup` (b1d2a8) |
| `.claude/rules/custom-exercises.md` | `custom_exercise_delete` (founder 2026-12-10: no cascade); `custom_exercise_approved_flag` (same plan, diagnose `e3b9d1`) |
| `.claude/rules/exercise-log.md` | `exercise_logs_read_path` / `workout_receipt_rendering`; `exercise_logging_type` (OI-759, OI-266, `b41e9d`); `exlog_rows_read_path` (`81c4e2`); `restored_log_keeps_its_sets` (OI-782, `c7d18e`); `new_log_adds_to_the_clouds` (OI-393, `f3b8a2`); `sync_exercise_log_payload_hash_index`; `exlog_push_pr_flag` (OI-538 4e-i-b1, `4e1b1a`); `pending_exlog_deletes` / `exlog_workout_day` (L1a-2, diagnoses `a4e7b1` `b5f8c2` `c6a9d3` `d7bae4`); `session_changes_store` (OI-717 store, OI-718 cloud copy) |
| `.claude/rules/schedule.md` | `day_swap_engine`; `day_swap_allowance`; `user_sick_days`; `no_gym_days`; `schedule_arrangement_stamp`; `sched_unpushed_swap_marker` (OI-532, `f5a2c8`); `completed_title_follows_log` (OI-284, diagnose d4a7e1); `schedule_week_sync_state` + `sync_schedule_week_payload_hash_index` / `sync_plan_row_payload_hash_index` (OI-530; the schedule's only cloud copy since Landing C, no switch); "Restore skips the cloud plan when a local plan already exists"; "Restore/reconcile merge refills a local rest row with stale workout content (L1)"; "An older arrangement from another device overwrites a newer local swap on restore (L3)"; "Restore re-downloads and re-writes an unchanged plan every launch (L2)"; "A schedule write's `WriteResult` is dropped and the screen says done (`5aa251`, `8f3d22`, `7c2e91`)"; `swapScheduledDays` / `ScheduleHybridRepairMigrator` |
| `.claude/rules/streak-rank-phase.md` | `day_rollover_provider_invalidation`; `rank_monotonic_current_code` / `rank_floor_never_announced` (8b1f3d); `streak_decay_restore_settled_marker` (b4e7a1) / `progress_restore_freeze_merge` (c9d2f6); `streak_freeze_server_settle` (OI-674, `7e4b1d`); `pro_phase_ensure_current` (d9b3e7) / `plan_window_reanchor` (`ensureProPhaseAfterRestore`); `lapse_gap_policy` (d7a3e5); held day (`unfinished_workout`, `6f2d9a`); "Cloud→Hive restore merge lowers a monotonic field" |
| `.claude/rules/health.md` | `health_write_service`; `daily_steps` (AS2d2, OI-724, `5d2a7e`); `weight_logs` from the phone (OI-713, `4d9b27`); `sleep_logs` from the phone (AS2d3, OI-695, `7b3e90`); `water_target`; "An upsert body carries NULL for a column the device does not hold" |
| `.claude/rules/target-history.md` | `nutrition_target_history` (2026-11-25) |
| `.claude/rules/payments.md` | `free_ai_window`; `subscription_state` / `subscription_payment_grace_window`; `trial_stacking_client_estimate` (OI-341 B2b) |
| `.claude/rules/exercise-media.md` | `exercise_media_delivery` (Batch M2a) |
| `.claude/rules/progress-photos.md` | `progress_photo_device_files` (progress-photo device files) |
| `.claude/rules/speech.md` | `speech_input_session_owner` (2026-11-14) |
| `.claude/rules/sign-out.md` | "Web sign-out stalls while a second tab is open (OI-526, `9d5d5e`)"; "A late sign-out teardown wipes, signs out or unbinds a NEW sign-in (OI-526 gap 2, `a8d3f5`)" (`_stepMayRun`); "A second phone keeps the data of a deleted account (OI-763, `c4a96e`)" |
| `.claude/rules/sync-restore.md` | `owner_token_pin` (OI-564, `c5e8a2`); `sync_fanout_workout_domain` / `sync_fanout_nutrition_domain`; `sync_failure_retry_sweep` (e5b2a9); `missed_workout_questions`; `welcome_back`; `user_first_weeks`; `user_weekly_aims`; `first_launch_sweep_decision` (sync-storm-first-sweep W3); `new_plan_push` (`9b4e27`); `open_day_record` (`7d1a04`); `user_day_cards`; `restoring_destination_read_timeout` (e5b2a9); `proposal_decisions` (AS3b-1); `restore_completeness`; `restore_health` (6d2f9b); readiness prefetch (OI-348 B10, `a0d5f7`); `sync_epoch`; "Restore writer keyed differently from production writer"; "Restore overwrites a local row the user just logged" (additive / local-wins); "A restore-path Supabase SELECT with no retry silently drops a field on a stale token"; "A legacy restore read silently stops at 1000 rows, or pages on a non-unique sort"; "A per-launch restore writer rewrites an unchanged row every launch"; "A caller's own `ErrorTelemetry.recordNonFatal` sits earlier in the same catch block as a `_reportSyncFailure`, so the SAME failure posts to `client_errors` TWICE"; "`_safeRestoreOp` once wrote one `client_errors` row per SUCCESS (57% of the table)"; "The push retry loops forever on a rejection, or fires on a restore/read failure, or arms on an op the sweep never re-sends"; "A "one tiny request" probe is really four" |
| `.claude/rules/telemetry.md` | `telemetry_resend_queue` (OI-559, `8c53f1`) |
| `.claude/rules/coach.md` | `coach_card_outcome` (OI-663, `6c3d9e`); `coach_answer_helpful` (`docs/plans/coach-helpful.md`); "A text lookup anchored to `now` links an OLD row to a NEW one (OI-505, `b7e1f3`)" |
| `.claude/rules/web-update.md` | "An open web tab keeps the version it loaded"; "The page never reloads by itself, and never over work" |
| `.claude/rules/play-update.md` | "Never wait for the Play plugin"; "Google's window opens only after a tap" |
| `.claude/rules/version-floor.md` | "Only an answer of this run may close the app"; "The must-update screen lies over the app, not in it" |

## Single-source-of-truth contracts

Every WriteService here is the canonical writer for at least one SoT-registry
concept. Selected mappings (full list in `docs/sot_registry.yaml`):

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `error_telemetry_helper` | `error_telemetry.dart` `recordNonFatal` | every catch block app-wide |
| `telemetry_batch_queue` | `telemetry/telemetry_batcher.dart` `offer` (from `ErrorTelemetry.logEvent`/`recordNonFatal`, `_reportSyncFailure`, `_sendDeadLetterTelemetry`). A NEW `logEvent` name must be added to `telemetry_event_kinds.dart` (a test fails otherwise); a fault signal is never `debug`. The batcher reports its own faults with `skipServerPost: true` only. | `flush`: one insert per batch into `client_errors`; sign-out flushes before the wipe. Plan `docs/plans/scale1-telemetry-batching.md`, tests `test/telemetry/`. |
| `user_scoped_hive_keys` / `hive_deletion_and_session_helpers` | `hive_user_session.dart` + `hive_service.dart` | `wrapUserScopedBox` (helper used everywhere) |
| `auth_hive_owner_agreement` | `hive_user_session.dart` + `wrapUserScopedBox` | every WriteService + every Hive-touching Riverpod provider |
| `singleton_lifecycle_registry` | `singleton_lifecycle_registry.dart` | hot-restart cleanup |

The WriteService pattern enforces three steps every write:

1. **Write to Hive first** (via `wrapUserScopedBox`).
2. **Invalidate the registered provider set** (see `provider_invalidation_set` in `docs/sot_registry.yaml`).
3. **Fire-and-forget `unawaited(syncDomain())`** — never block the UI on cloud.

Failures from step 3 are captured by `ErrorTelemetry.recordNonFatal` with an
`op_type` literal (the high-priority ones are `ErrorTelemetry.highPriorityOpTypes`,
parity-tested; there is no `op_types_canonical.dart`); the catch block never
bubbles up to the user. Every WriteService method returns a `WriteResult` so the caller can
distinguish "Hive succeeded" from "cloud succeeded".

**A push WAITS (scale phase 2b, `docs/plans/scale2b-delayed-push.md`).** `syncWorkoutData()` / `syncNutritionData()` only arm a timer (30 s, 60 s at most), `pushSnapshot()` one of 5 min. Rules: need it in the cloud now? `flushWaiting()` or the `...Now()` form. A push part that steps aside without a failure report must bump `_passGaps`, or its rows count as sent and a sign-out loses them. A restore writer that REPLACES a local row must take `UnsentPushes.fetchMark()` before its fetch and leave the row when `UnsentPushes.protects(..)`. Switch `disable_sync_push_delay`. Tests `test/sync/delayed_push_sync_test.dart`.

**Sync fan-out is COALESCED (Unit H).** `syncWorkoutData()` / `syncNutritionData()` / `pushSnapshot()` are fire-and-forget coalesced entries (`SyncCoalescer`, in-flight + dirty do-while): a burst of per-write calls collapses to 1–2 cloud passes (diagnoses c4f8d2 / b4f7e2 / e7c1a9). Rules:
- **Awaited / durability-critical callers MUST call the non-coalesced `*Now()` variant** (`syncWorkoutDataNow` / `syncNutritionDataNow` / `pushSnapshotNow`) — a coalesced call may only set `_dirty` and return. Current `*Now()` callers: resync migrator, sim harness, `checkAndSync`, onboarding first-context, `coach_memory_service`.
- **All three coalescers are reassigned in `_onUserChanged`.** Kill-switches `disable_sync_debounce` / `disable_sched_hash_skip` / `disable_snapshot_debounce`. `_syncScheduledWorkouts` skips unchanged rows (incl. `completed`) via `SyncSkipIndex` (domain `sched`); migration 149's completed-day guard is a HARD prerequisite for any build carrying that skip.

**`SyncSkipIndex` is the ONLY way a sync history step may skip a push** — Gate G1 (`scripts/check_sync_hash_skip_atomicity.dart`) fails any `.upsert(`/`.insert(` in a Hive-row loop under `lib/core/services/sync/**`/`sync_service.dart` outside a `pushIfChanged(` closure, and any `*_payload_hash_index` literal written outside `sync_skip_index.dart`. `SyncSkipIndex.clearAll` returns a `ClearAllResult`; only `allSucceeded` may advance `workoutBox['sync_epoch_seen']` (`a9d3f6`).

Coalesced-entry audit (2026-09-21, A3-follow): every `unawaited(SyncService.instance.<sync|push>...)` call site across `lib/` calls the coalesced entry; the 5 raw `*Now()` sites match the documented exception list. Detail: `docs/architecture/services-detail.md`.

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| A sign-out wipe closes the boxes while the Hive owner is still set (OI-526 gap 1, `c4e7a9`) | `_deleteAllFilesForCurrentUserLocked` clears the owner, hash and `currentOwnerListenable` BEFORE its first close and sets `HiveUserSession.isSessionWipeRunning` for the loop (kill switch `migrationBox['disable_signout_teardown_hardening']`, read silently, unreadable = ON). A reader that must not mistake the wipe for "no session" consults the flag: `wrapUserScopedBox` serves empty (BEFORE its auto-open fallback), `ensureOpenedForCurrentSession` returns null, `MigratedKey.write` returns (owner null would put the departing user's value in the shared `configBox`), the router (`AppRouter.ownerOpenForGate`, and the `postSessionRedirect` sign-out argument). A NEW reader that opens the session or writes with an owner-null fallback adds the term. `_closeAllLocked` is not reordered (account swap: Layer A already serves empty) but a throwing `close()` no longer leaves the owner set. A same-owner `openForUser` / `ensureOpenedForCurrentSession` reopens only closed boxes, never deletes one, and rests 60 s per box that failed to open. Tests `session_wipe_owner_first_behavioral_test.dart`, `hive_session_same_owner_repair_behavioral_test.dart`; the hooks `debugTeardownStepHookForTests` (outside the per-box try) / `debugCloseBoxForTests` / `debugOpenBoxForTests`. | diagnose `c4e7a9` |
| Hive box not open | Open ALL boxes in main.dart before runApp(). | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Adapter not registered | Register ALL Hive adapters before openBox(). | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Hive file bloat over time | `HiveService` (a `WidgetsBindingObserver`) runs `box.compact()` on **8** mutation-heavy boxes every 7 days on `AppLifecycleState.paused`, gated via `configBox['last_compact_at']`; telemetry reasons `hive_service_maybe_compact_box` / `hive_service_maybe_compact`. User-scoped box switch is race-safe via `HiveUserSession._sessionLock`. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Force-unwrap `!` on map keys or `.first` on possibly-empty lists | Null-safe the map read (`(m['k'] as num?)?.toDouble() ?? 0.0`); guard `.first` with `isNotEmpty`. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Hive `path_provider` MissingPluginException in unit tests | In tests needing Hive boxes: `TestWidgetsFlutterBinding.ensureInitialized()` + mock `plugins.flutter.io/path_provider` (return `tempDir.path`) BEFORE `Hive.init(tempDir.path)` / `HiveService.instance.init()`. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Increment a usage counter at save time | Counters MUST increment at the API-call site, not at the save site. Pre-Test-#11 free-tier users saw "50 remaining" while the Postgres trigger had counted every Edge Function call. Counter callsites: `food_logger_section._analyse`, `ScanMealNotifier.scanImage`, `cart_auditor_section.analyseCart`. A coach meal spends no unit (OI-493; the server never counts the coach parse). | (relocated 2026-05-18 — see `lib/features/nutrition/CLAUDE.md`) |
| `callFunction` re-sends a gateway failure up to three times, and each send that reached the handler can spend a daily unit (OI-428, `5b1e0a`) | `callFunction(..., maxColdStartRetries: n)` caps the re-sends of a gateway-shaped failure at `n` and waits the LAST ladder entry before the capped one; `isHandlerAnswered(FunctionException)` (a Map body with a String `error`, not a relay error) is thrown at once, status 0 is never re-sent; the call site mints ONE `client_request_id` per tap (`GatewayRetryPlan.forTap`) so the server can answer a re-send from the first run. Distinct from `spendsQuotaPerCall` (a single send, no re-send at all, for calls with no result to wait for). Event `edge_function_retry_cap_reached` (LOW) only when the cap stops a gateway-shaped re-send. Pins `test/contracts/gateway_retry_cap_behavioral_test.dart`, `edge_function_503_retry_test.dart`. | OI-428, diagnose `5b1e0a` |
| Writer unconditionally overwrites a "lifetime / peak / earned" field with a recomputed value | Lifetime monotonic fields (rank, lifetime workouts, longest streak, peak weight, deployments_complete, badge unlock) MUST have an only-increment writer guard: extract a pure helper (`shouldPromote(...)`-style) and mirror it to every parallel writer (client + server crons). Diagnose 3a7b9f; debugging skill 2.19. | `feedback_monotonic_field_recompute_demotion.md` |
| A sparse map is written into a jsonb COLUMN with a plain upsert | Assignment, not a merge: a writer with FEWER keys than the store DELETES. Per-key additive write: migration 123's `merge_notification_preferences` RPC; multi-writer `snapshot_json` uses `_shared/snapshot_merge.ts` `mergeSnapshotJson`, and the client push strips cron-owned keys (`SyncService.compileDailySnapshot()`). Never pad the map to the full key set. Diagnoses `e4a1b7`, `d8a2f6`. | `feedback_mistake_guard_without_its_mirror.md` (#17) |
| Two readers "share" one PostgREST read by caching the builder | A supabase-dart builder is not a Future: every `await`/`.then` sends a NEW request, so a cached builder still reads twice. Cache a real Future (`shared ??= () async => await builder()` invoked once) and pin it with a stub-server request count. OI-530 Landing A did this for the legacy plan + progress read; Landing C removed the plan's share (the plan reads the week rows), so that helper and its switch `disable_restore_single_plan_fetch` are gone. | `test/sync/restore_legacy_single_plan_fetch_test.dart` |
| An error's text reaches telemetry with the user's row data in it | Postgres echoes the rejected row into its error and `PostgrestException.toString()` carries it. Every sink that ships error text off the device calls `ErrorTelemetry.redactRowValues` first (both `recordNonFatal` legs, `_reportSyncFailure`, the re-send queue, retry queue, dead-letter post); a NEW direct `log-client-error` post owes the same call. Diagnose `e8c3a1`. | `test/core/error_telemetry_redact_row_values_test.dart`, `test/sync/sync_error_row_values_redacted_test.dart` |
| A typed text is stored as it came: U+0000 or half an emoji in it, and Postgres refuses the row at every push, for ever, unseen (OI-751, `e7a4d1`) | A door that stores a typed name, note or profile text cleans it FIRST (`pgSafeText` / `pgSafeRow`, `lib/core/utils/pg_text.dart`), before a key, an id, a lock or a taken-name check sees it; never at the push (the cloud's name would differ from the key's). The key rules (`exerciseNameKey`, `exlogKey`, `customFoodNameKey`) clean what they are given: new code asks through them, not with a `toLowerCase()` of its own. Cut with `cutText`, never `substring(0, n)`. | registry `text_the_database_takes`; test `names_safe_to_send_behavioral_test.dart` |
| `request_gate` (scale phase 2a, `docs/plans/scale2a-request-gate.md`) | `request_gate.dart` is the http client of the Supabase SDK. New background work (nobody waits for it) starts inside `RequestGate.background(..)`; what it wakes on a screen inside `RequestGate.foreground(..)`. Never retry a read yourself: the gate does, twice, within a budget. A new Edge Function whose second call could act twice goes in `functionRetryKind` as `never`. | `request_gate_test.dart`, `request_gate_wiring_test.dart` |

**A failed load and a cloud call that never answers (OI-649, diagnose `c9a4e7`).** Two rules, each in one file. `provider_retry.dart` `appProviderRetry` is the `ProviderScope(retry:)` of `lib/main.dart`, `main_dev.dart` and `main_prod.dart`: a final answer (an `Error`, `ProviderException`, `FinalLoadAnswer`, `TimeoutException`, any `FunctionException` with a status, a 4xx `AuthException`, a request / schema / auth / data / integrity / privilege `PostgrestException` code) is never asked again, anything else at most twice (0.5 s, 1 s); Riverpod 3's default asked ten times over 38 s and held the screen on its skeleton. A NEW exception that is a final answer implements `FinalLoadAnswer`; the rule never reads text. `function_call_timeout.dart` `effectiveFunctionTimeout` is the limit of ONE attempt of `callFunction`: an explicit `timeout:` wins, a call with a `CoachCallBudget` has none, any other call 120 s; it sits around the one raw invoke, so a `TimeoutException` is never re-sent (the handler may still run). A caller that can legitimately run longer than 120 s names its own limit (delete-account 150 s, the weekly report its gate's limit + 10 s). Switches (configBox, debug-set, unreadable = ON, removal: their own OI): `disable_provider_retry_rule`, `disable_function_default_timeout` (the default only). Tests `provider_retry_{rule,behavioral,wiring_pins}_test.dart`, `function_timeout_rule_test.dart`, `call_function_timeout_behavioral_test.dart`.

## Tests pinning the rules here

- `test/contracts/`: `auth_hive_owner_agreement_behavioral_test` (Layer A+B), `progress_restore_monotonic_behavioral_test` (d1f6b3 / OI-83), `sync_fanout_workout_domain_writer_to_reader_test` (+ nutrition), `error_telemetry_helper_writer_to_reader_test`, `health_write_service_writer_to_reader_test`, `restore_completeness_writes_test`, `restore_local_wins_additive_test`, `workout_write_service_*_test`, `nutrition_write_service_*_test`, `subscription_state_*_test`.
- `test/sync/restore_completeness_test.dart` — every `_restoreXxx` round-trips.

## See also

- `lib/CLAUDE.md` — cross-feature rules.
- `docs/architecture/services-detail.md` — moved-out history, provenance and audit results for this file.
- `docs/architecture/sync.md` — sync schedule + restore-completeness + Hive field-name contracts.
- `docs/sot_registry.yaml` — full SoT registry.
