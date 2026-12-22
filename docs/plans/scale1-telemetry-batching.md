# Plan: scale and cost, Phase 1: batched error telemetry

Branch `scale1-telemetry-batching`, base `main` at `796ff6a5f`. Tier: platform (`sync_service.dart`,
`supabase/migrations/**`). Execution: inline, one session. Status: v4, converged after review round 3.

Goal: about 66 telemetry calls per active user-day become 1 to 5. A real error is lost only through the stated
bounds in 3.2 (age, caps, wipe), and every bounded drop is counted.

## 1. Measured (live, 7 days to 2026-12-21, read-only)
- 1,728 `client_errors` rows, 11 users, 26 active user-days; 1,650 rows have `error_code = 'event'`.
- Each row is one `log-client-error` call: a `getUser`, a 24 h count (55 ms mean), an insert (178 ms mean).
- In the last 24 h: 191 answers 200, 64 answers 401, 26 answers 546.
- 310 `logEvent` sites, 252 distinct first arguments (8 of them chosen at run time).
- By kind, with the lists in 3.1: debug 1,118 rows; product and error together 610 rows.

## 2. Facts the design rests on
- F1. `authenticated` holds INSERT and SELECT on `client_errors`. Policies: insert own, select own
  (`(select auth.uid()) = user_id`). A direct batch insert needs no new policy.
- F2. `ErrorTelemetry` (`error_telemetry.dart`) is the only sender for `logEvent` and `recordNonFatal`.
  `sync_service.dart` has three more: `_sendDeadLetterTelemetry`, `_reportSyncFailure`, `_sendQueuedReport`.
- F3. No server function, cron, alert or script selects any of the debug or moved names (comments and test
  fixtures only). No debug or product name matches the alert's failure pattern
  (`fail|error|crash|fallback|unknown|exception|timeout|denied|_null`).
- F4. The spike alert (migration 147) counts DISTINCT (user, left(message, 200), second of `created_at`).
  Rows of one batch share `created_at`, so identical errors in a batch would count once.
- F5. `clearAllData` clears `syncBox` on sign-out. `auth_signed_out` is logged before the teardown.
- F6. Signed-out failures are stored only by `log-client-error` (service role, `user_id` NULL, six
  allow-listed names). RLS refuses a NULL `user_id`. The function therefore stays.
- F7. Crashlytics exists on non-web, non-debug builds only (`crashlyticsAvailable`).

- F8. Hive 2.2.3 `put` inserts into the in-memory store before its first `await` (`keystore.dart`
  `beginTransaction` calls `insert`), so a synchronous read-modify-write is visible to the next caller.
- F9. Debug messages can hold user text (`upsert_user_saved_meals_success` sends the meal name).
- F10. `ensureFreshToken` reports its own refresh failure through `recordNonFatal`, so a flush can create entries.
- F11. `currentUser` is null until Supabase init, which runs after Hive init.

## 3. Design

### 3.1 One classification list: `lib/core/services/telemetry/telemetry_event_kinds.dart`
`enum TelemetryKind { error, product, debug }`; `const Set<String> kProductEvents, kDebugEvents, kErrorEvents`;
`TelemetryKind kindOf(String opType, {String? message})`.
- An unknown name is an `error`: sent, never silently dropped.
- `restore_completed` is `product`, except when the message contains `status=failed`: then `error`.
- Call sites do not change. A multi-line-aware test reads every `logEvent(` site in `lib/` and fails on a
  literal name missing from the lists. Run-time sites are listed in the test with their possible values.

**Debug (18), heartbeats, timings and successes only (1,118 of the 1,728 rows counted with the two names the code review moved to product):** auth_ensure_timing, auth_user_ensured, hive_session_closed, hive_session_opened, hive_session_reopen_noop, resolve_destination_retry_succeeded, restore_step_done, restoring_screen_migrator_done, speech_segments, subscription_refresh_grace_skip, subscription_refresh_no_active_row, subscription_refresh_success, units_pref_adopted, upsert_body_measurements_success, upsert_custom_items_success, upsert_saved_diet_plans_success, upsert_sleep_logs_success, upsert_user_saved_meals_success.

**Product (59), kept in Supabase; includes rare diagnostics that exist to show a silent fault:** auth_resend_confirmation_email, auth_signed_in, auth_signed_out, auth_signed_up, completed_title_healed, day_swap_done, day_swap_refused, diet_supplements_plan_healed, edge_function_cold_start_retry, edge_function_no_retry_quota_call, edge_function_storage_race_retry, exlog_no_aggregate_signal, first_sweep_postponed, food_ai_call_initiated, food_ai_call_succeeded, l2_custom_repair_push_skipped, l2_custom_repair_withheld, l2_custom_strip, nslot_push_gated_not_rebaselined, nslot_rebaseline_resumed, nutrition_pull_copies_removed, onboarding_commit, onboarding_step, paywall_dismissed, paywall_shown, paywall_unavailable_shown, paywall_upgrade_tapped, phase_progress_reconciled, phase_reconcile_skipped_advance_busy, phase_unlock_gate_routed_free, phase_unlock_gate_routed_pro, phase_unlock_initiated, phase_unlock_plan_generated, play_manage_tapped, play_purchase_pending, progress_restore_freeze_merge_engaged, rank_promotion_celebration_shown, rank_promotion_pending_stamped, rank_write_skipped, restore_completed, restore_op_done, restore_started, restoring_missionbrief_overridden_by_local_evidence, sched_restore_kept_unpushed_swap, schedule_hybrid_left_alone, splash_late_tail_skipped, streak_freeze_consume_done, streak_freeze_first_pro_grant, streak_freeze_gap_reset, streak_freeze_lapse_reset, streak_freeze_refill_check, streak_freeze_refill_deferred, streak_freeze_refill_done, streak_freeze_refund_done, streak_reckon_withheld, streak_settle, subscription_gate_routed, subscription_refresh_expired_state, subscription_state_written.

**Error:** every other name.

### 3.2 `lib/core/services/telemetry/telemetry_batcher.dart`
A singleton, inactive until `start()`, called in `main.dart` after Hive init. `bool offer(...)` returns false,
and the caller runs today's code unchanged, when it is inactive, when `SyncFlags.telemetryBatchingEnabled` is
false (`configBox['disable_telemetry_batching']`, opt-out, same shape as `telemetryResendFixEnabled`), when
nobody is signed in, or during a year simulation (an injected callback, so no import cycle with `SyncService`).
`logEvent` calls `offer` before its first `await`, so sign-out sees `auth_signed_out` in the queue.

- **Live user:** same resolution as `SyncService._liveUserId`, including the test resolver.
- **Storage:** `syncBox['telemetry_batch_v1']`, newest last. Entry: `id` (uuid v4), `uid`, `kind`, `op_type`,
  `error_code`, `error_message`, `retry_count`, `client_version`, `platform`, `event_at` (UTC). Text goes through
  `TelemetryResendQueue.cleanText`. The null-message value and each path's own cut stay as today; then the
  function's caps apply: message 2,000, code and op type 64, version 32, retry count 0 to 1,000. Each
  mutation is one synchronous read-modify-write with no `await` inside (F8). A failed disk write is caught on the
  returned future and reported to Crashlytics.
- **Bounds:** 200 entries and 64 KB; 20 per op type, keeping its first and its newest; over 200, the oldest product event
  goes first, then the oldest error (same order for the byte cap). Entries older than 7 days are dropped at flush. Daily budget per device per
  IST day, checked in `offer`: 1,000 rows, or 5,000 for `isHighPriorityOpType` names. A budget drop returns true, so the
  caller never falls back to the old path. Every drop adds to a persisted
  counter, sent as one `telemetry_entries_dropped` row (exempt from the budget) with the next successful flush.
- **Triggers:** 30 s after the first queued error; 15 min after the first queued product event; 50 entries, at
  least 5 s after the previous flush; `AppLifecycleListener` hide or pause; `checkAndSync`, beside
  `drainTelemetryQueue` (F11); sign-out.
- **Timers:** two, one per kind, so a waiting product event never delays an error. Each is armed only when it is not
  already armed and no backoff is active. 50 entries inside the 5 s floor arm a flush at the end of the floor. A
  backoff is cut short only by hide, pause or sign-out, and is reset when the live user changes. Entries created
  during a flush do not arm a timer; a successful flush arms one only if entries of the LIVE user remain, a failed flush never does (F10).
- **Flush:** single flight, up to 50 entries of the live user, oldest first. `ensureFreshToken` null: stop and back
  off. Then ONE `upsert(rows, onConflict: 'id', ignoreDuplicates: true)`, no `.select()`, 20 s limit, so a resend
  after a lost reply cannot duplicate. Removes by id from a fresh read. At most 8 requests per flush, halving included.
- **Failure**, by `PostgrestException.code`:
  - `22xxx`, `23502`, `23514` (bad data): halve the batch; a single refused entry is dropped and counted.
  - `23503` (account deleted): discard that uid's entries.
  - Anything else, including `42xxx`, `42501`, `PGRST*`, 4xx, 5xx, network and timeout: keep all, back off 30 s
    doubling to 15 min. The 7-day age limit bounds it. After 3 refusals in a row that are not network, timeout or
    5xx, one `telemetry_batch_refused` event with the code goes by a direct `callFunction` to `log-client-error`, never through
    `offer`, at most once a day; any success resets the count. So
    a schema or permission fault cannot make telemetry go dark unseen.
- **Another account's entries** are never sent under the live user. A row carries its own uid, so a token swapped
  mid-flush is refused by RLS (`42501`, kept) and cannot be misfiled.
- **Signed out:** the six allow-listed names keep today's immediate post. Any other event runs
  today's code too, which gets a 401 and is lost, as now. `recordNonFatal`, `_reportSyncFailure` and the dead-letter
  sender get false from `offer` and run today's code, which keeps the OI-559 queue.
- The batcher reports its own failures with `recordNonFatal(..., skipServerPost: true)`: Crashlytics only, no loop,
  and it satisfies `no_silent_debugprint_in_services_test.dart`.
- A device clock that jumps forward ages entries out early; they are counted as drops.

### 3.3 `ErrorTelemetry` (every new Crashlytics call lives in this file)
- `logEvent`: breadcrumb; `debug` stops there unless 3.5 is on; `product` and `error` go to `offer`; false runs
  today's body. `recordNonFatal`: Crashlytics leg unchanged; the server leg calls `offer` first.
- **Breadcrumb:** `FirebaseCrashlytics.instance.log(opType)`, the name only, never a message (F9). Keys:
  `signed_in`, `last_event`, `last_failed_op`. All behind `crashlyticsAvailable`.
- **Error events do not become Crashlytics non-fatals.** They have no stack, would group as one issue, and
  Crashlytics keeps few non-fatals per session, so they would push out real exceptions. Thrown errors already go
  there through `recordNonFatal`, now with the breadcrumb trail.
- On web and in debug builds Crashlytics is absent, so a debug event is a `debugPrint` only, unless 3.5 is on.

### 3.4 `sync_service.dart` and sign-out
- `_reportSyncFailure`: everything before the server `try` is unchanged; then `offer`; true returns; false runs
  today's code. `_sendDeadLetterTelemetry`: the same. The old queue still drains its entries.
- `auth_provider.dart`: a flush starts right after `auth_signed_out` is logged and is awaited, at most 2 s and never
  throwing, just before `clearAllData`. What is still unsent then is lost with the wipe.
- Account deletion calls `clearAllData` directly; its queue is wiped on purpose, the account is gone.

### 3.5 Full logging for one user, switched on remotely
`app_metadata.debug_log_until` (ISO time) on the user's auth record, set by the founder with SQL; a user cannot
write `app_metadata`. Read from `currentUser.appMetadata`, so it costs no query and takes effect at the next token
refresh (about an hour) or sign-in. Until then debug events are queued as product events. The SQL merges with
`||`, never replaces. Missing or unreadable means off. Sampling stays at 0 % and is not built.

### 3.6 Migration (`supabase/migrations/217_client_error_batches.sql`, applied live 2026-12-22 12:41 IST)
1. `ALTER TABLE client_errors ADD COLUMN event_at timestamptz` (nullable).
2. `cron.alter_job` for `ops_alerts_30min`, in migration 147's exact shape: both
   `date_trunc('second', created_at)` become `date_trunc('second', coalesce(event_at, created_at))`. The one-hour
   window stays on `created_at`; the other two sub-blocks stay byte-identical.

Rollback inline. A row cap trigger was considered and dropped: one-row statements pass it, so it protects little.
Before the founder is asked to apply: the draft is rehearsed on a disposable Postgres, including the insert with
`ON CONFLICT (id) DO NOTHING` as `authenticated` under both policies. The file moves to `supabase/migrations/` with
its ledger hash and `backups/live_schema_columns.json` in the apply commit. Order: apply, then merge.

### 3.7 Not in this branch
Removing the count query from `log-client-error`. Signed-in clients stop calling it; installed old versions still
rely on its budget, so removing it needs its own decision.

### 3.8 Registries
`sot_registry.yaml` (the queue, with `behavioral_test_path`), `naming_conventions.md` (`telemetry_batch_v1`,
`disable_telemetry_batching`, `event_at`, `debug_log_until`), `lib/core/services/CLAUDE.md`, and an open issue for
removing the old path.

## 4. Tests, written first
- `test/telemetry/telemetry_event_kinds_test.dart`: every site classified; lists disjoint; unknown is `error`; no
  debug name matches the alert pattern or is high priority; the rare-diagnostic names are not debug.
- `test/telemetry/telemetry_batcher_test.dart` (fake clock, stub sender): two offers in one tick both survive; 50
  sends once; both timers; hide and pause; per-type and total caps; age; both budgets (a drop returns true) and the drop count; only another account's entries: no re-arm; a lost reply
  re-sends the same ids; every failure code above; a failed flush does not shorten its backoff; null token sends
  nothing; another account's entries stay; an entry added mid-flush survives; restart keeps the queue.
- `test/telemetry/telemetry_batcher_wire_test.dart` (`SyncHarness`): one POST to `client_errors` for many events and
  none to `log-client-error`; row keys match the schema; the kill switch restores the old calls.
- `test/telemetry/telemetry_breadcrumb_test.dart`: the name only, never a message; the full-logging switch.
- Sign-out: the queue is sent before the wipe; a hung send ends at 2 s.
- `test/contracts/client_error_batches_migration_test.dart`; `ops_alerts_spike_breadth_test.dart` (its three pinned
  strings) and `crashlytics_guard_test.dart` (site count) updated on purpose.
- Also run: `no_silent_debugprint_in_services_test.dart`, `error_telemetry_payload_contract_test.dart` (row-building
  tokens stay in `error_telemetry.dart`), `alert_thresholds_sync_test.dart`, `alert_threshold_below_retention_test.dart`,
  `offline_signature_migration_147_parity_test.dart`.
- Existing files that name `ErrorTelemetry`, `log-client-error` or the resend queue. Each new rule is broken on
  purpose once and must turn a test red.

## 5. Risks
| Risk | Answer |
|---|---|
| Errors reach the table up to 30 s later | The alert runs every 30 minutes |
| App killed before a flush | The entry is in Hive and goes at the next `checkAndSync` |
| An endless error loop | Per-type cap, daily budgets, 5 s floor, 50 per batch |
| A late batch of old rows trips the spike alert | Known today (OI-248); the 7-day limit narrows it |
| A pending timer fails widget tests | The batcher is inactive unless started |
| Dashboards show fewer client errors | Expected: about 65 % of rows were debug notes |
| A field rollback | The switch is set only from a debug build; else revert the merge |

## 6. Review log
**Round 1 (2026-12-21, two seats, needs-changes).** Accepted: failure codes, no row trigger, no new table, high-priority
ceiling, age limit, draft location, one timer rule, name-only breadcrumbs, `checkAndSync` trigger, earlier sign-out
flush, per-type cap, no error-event non-fatals, web behaviour stated, `SyncFlags` getter, `onHide`.
Rejected: "two offers in one tick lose an entry" (refuted by F8; a test is kept). "Send unbatched through the Edge
Function": about 8 calls per user-day misses the founder's 1 to 5 target.

**Round 2 (2026-12-21, one fresh seat, needs-changes).** Accepted: rare diagnostics moved from debug to product (live
rows per name checked), two timers, write-failure count, signed-out paths, server caps, byte cap, re-arm after success,
request cap, refusal notice, persisted counter, injected simulation check, named tests. Not adopted: one storage key per
entry; the byte cap and the budget in `offer` bound the writes.

**Round 3 (2026-12-21, the round 2 seat on the corrections, needs-changes on two short items).** Accepted all: re-arm only
for live-user entries, a budget drop returns true, refusal notice by a direct call, wording, three more names moved to
product. No design change; both items have a named test. Converged.

**Code review (2026-12-22, `docs/reviews/9d6d0f970-review.md`).** Fixed: a timer that fired while batching was off blocked
later timers; the row's owner is captured before an await; a throwing `toString`; two names moved from debug to product;
tests for the wiring. Accepted as they are: sign-out clears `configBox` and `syncBox`, so it also resets the kill switch
and the daily budget; a phone that comes back online with 40 or more distinct queued errors can raise the spike alert once.
