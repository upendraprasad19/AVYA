# A new user's plan reaches the server

Branch `onboarding-plan-push`. Execution mode: inline. Tier: L (sync). No migration, no Edge Function change.

## Cause (read at main fa08c0d2f)
- `_syncOnboardingAndPostActions` (`lib/features/onboarding/providers/onboarding_provider.dart:766`) calls `syncWorkoutData()`,
  whose fan-out has no plan push (OI-189).
- `_syncWorkoutPlan` (`lib/core/services/sync/sync_workout.dart:1615`) runs, for a new user, only from `weeklyFullSync`
  (`sync_service.dart:1936`), and `_postponeFirstSweep` (`sync_service.dart:2166`) puts that off 24 h.
- Readers of `user_workout_plan`: `_restoreScheduleWeeks` (`sync_sched_weeks.dart:44`) and the server's
  `listUsersWithWeek` / `schedule_day_rows`.
- Live check (read-only, 2026-12-27): 8 of the last 14 sign-ups with `scheduled_workouts` have no plan row. 7 logged
  `first_sweep_postponed`. The eighth has one auth session never refreshed and no event later than 3 minutes after
  sign-up: they never launched again, so no sweep was ever reached. Same cause.

## Change
1. `SyncService.pushNewPlan(String? owner)` (sync_workout.dart, beside `pushWorkoutPlanForSyncDomain`): returns unless
   the switch is on, `owner` is non-null and `!ownerChangedSince(owner)`; then `pushWorkoutPlanForSyncDomain()`.
2. `_syncOnboardingAndPostActions`: at BOTH success sites (first try, 10 s retry) `_firstReload(owner)` becomes
   `unawaited(_sendPlanThenReload(owner))`: `await pushNewPlan(owner).timeout(20s)` inside try/catch, then
   `_firstReload(owner)`. Plan first: the reload then reads the row just written and merges identical data. The other
   order also is harmless (no plan row = `manifest == null` = the plan restore does nothing), but this one gives one
   state to reason about. A push that hangs holds the reload at most 20 s. Onboarding itself awaits nothing new.
3. `SyncService.sendPlanIfCloudHasNone(userId)`, called unawaited from `checkAndSync` after
   `_replayPendingOnboardingSync` (so after the restore and after the users row is there). Returns without any request
   unless ALL hold: switch on; not paused for simulation; `pending_onboarding_sync` not true; Hive owner == userId ==
   live user; onboarding committed on this device (`UserRepository.instance.isOnboarded`, a half-finished onboarding is not sent).
   What stops a sync that overlaps the upsert from sending before the users row is there is the pending flag, not this:
   the onboarded stamp is written BEFORE the upsert starts. Both guards stay; `current_plan` present; `SchedWeekRows.readManifest == null` (a manifest is written only by a confirmed
   plan-row push or by a restore that received the row, so a normal account costs no request). Then
   `ensureFreshToken()`, `select user_id from user_workout_plan where user_id = userId limit 1`. Any throw = nothing
   sent. A row = nothing sent. Empty = re-check the owner, delete the plan-row skip index (`SyncSkipDomain.planRow.indexKey`: the cloud just
   said it has no row, so a stored fingerprint without a manifest must not skip the send), `_syncWorkoutPlan(userId)`.
   It catches everything (it runs unawaited). Telemetry: `plan_backstop_sent` only when the manifest exists afterwards
   (the plan row was confirmed; a failed send reports `sync_workout_plan` as before), `plan_backstop_read_failed` when
   the read threw. Both names go into `telemetry_event_kinds.dart`.
   This is also what covers `_replayPendingOnboardingSync`: it clears the flag only on success, and this runs right
   after it. A replay goes through the read, never a blind push: it can run days later, after another phone of the
   same account made its own plan.
4. Switch `configBox['disable_new_plan_push']` (`SyncFlags.newPlanPushEnabled`, unreadable = on). On: both new paths
   return at once; `_firstReload` runs as before. Removal gets its own OI.

## Changed after the code review (B-pass)
Step 1 and the "direct push" of step 2 are gone: onboarding calls `sendPlanIfCloudHasNone(owner)` too, so it reads first.
A re-onboarding whose overwrite guard failed open would otherwise have replaced the account's cloud weeks at once. The
second owner check after the index delete is gone (the upsert sinks check). `_clearPendingSync(owner)` no longer clears
the owed-upsert flag of an account signed in since. Telemetry: `plan_sent_no_cloud_row`, `plan_row_read_failed`.

## Kept
24 h sweep postponement; `syncWorkoutData` fan-out; onboarding does not wait on the network.

## Limits
- A user who never opens the app again after a failed first send stays without a row: the plan is only on the device.
- An affected account that has since signed out or reinstalled holds no local plan and cannot be repaired.
- The launch call is not reached when the splash skips its late steps, when an earlier step of `checkAndSync` throws, on
  an in-app sign-in, or in a process that is only resumed. It runs at the next cold start that gets that far.
- Existing affected accounts are repaired at such a start of a build with this fix.
- The cloud may hold week rows without a plan row (an earlier half-failed push). The send replaces those weeks with
  this device's copy. Readers ignore weeks no plan row lists, so nothing visible is overwritten.
- Unchanged and not made worse: the daily sweep pushes this device's plan without reading first (`weeklyFullSync`), so
  across two phones of one account the last writer wins, as before. For a user back after 24 h it can run at the same
  time as the launch send; both upsert the same rows.

## Records
`check_sot_registry_citations` after the edits (line ranges move). Diagnose-doc (related: OI-189, b9e4d1), `docs/sot_registry.yaml` (the new push triggers of the plan row),
`sync_service_public_api_snapshot_test.dart`, `lib/features/onboarding/CLAUDE.md` (first-reload row: the plan goes first).

## Tests (`test/sync/new_plan_push_test.dart`, stub server, signed-in stub session, real `completeOnboarding`)
Harness (on top of `SyncHarness`): ONE client instance seated with `auth.setInitialSession`;
`SupabaseService.instance.markInitializedForTest()` (reset in teardown); `debugCurrentUidResolverForTests` follows
`client.auth.currentSession` (the harness pins one id, which would hide an account swap); `pagedTables
['user_workout_plan'] = []` so a GET can be held; `SyncStubServer` gets an auth-token answer (today
`POST /auth/v1/token` falls through, so `refreshSession` throws and T2 could not pass with or without the fix);
"first upsert fails" is a counting `writeFailers['users']`. T2 waits the real 10 s.
- T1 finishing onboarding sends week rows and one plan row with a non-empty `weeks`, and the reload
  (`RestoreHealth.bind` fake) starts only after the plan row arrived.
- T2 the first `users` upsert fails, the 10 s retry works: plan sent.
- T3 a device with a plan, onboarded, sweep just postponed, cloud has no row: `sendPlanIfCloudHasNone` sends.
- T4 read fails / T5 cloud has a row: nothing sent. Same fixture as T3 (the positive control), so only the one thing
  differs. Also: pending flag set; not onboarded; Hive owner differs; account changes while the select is held;
  manifest present (no request at all); switch on (no request), on BOTH paths: with the switch on, onboarding sends no
  plan row and the reload still runs.
- T6 the account changes while the `users` upsert is held: nothing sent. The second account is SEEDED with a plan, so
  only the guard stops the send.
- T7 the onboarding push throws, and (timeout set short by a test seam) hangs: the reload still runs.
- A source pin: `checkAndSync` calls `sendPlanIfCloudHasNone` after `_replayPendingOnboardingSync` (checkAndSync cannot
  run in the harness).
- `test/onboarding/reload_after_onboarding_test.dart` pins are repointed to the new call shape, not loosened.
- Each guard is broken once and its test seen red (rule 21).
