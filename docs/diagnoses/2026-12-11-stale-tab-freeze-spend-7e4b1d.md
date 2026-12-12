---
bug_id: 7e4b1d
date: 2026-12-11
batch: stale-tab-freeze-spend
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  OI-674 (founder, 2026-12-11). A web tab that had been open since 2026-12-09 spent a streak freeze at IST midnight of 2026-12-11 on Thursday 2026-12-10,
  a day completed on the phone that morning (completion row stamped 2026-12-10 04:28:55Z). The freeze count went 1 to 0 on every device and never came
  back. Side observation, same family: a fresh web boot logs `streak_freeze_first_pro_grant before=0 after=3` and the grant is then discarded by the merge
  (OI-448). Writer of the wrong spend: `WorkoutRepository._calculateStreak(consume: true)` through `reckonStreakDecayAndPersist`
  (`lib/features/train/repositories/workout_repository.dart`), fired by the midnight timer of `DayRolloverObserver`, persisted by
  `StreakProgressService.commitConsume` and pushed by `SyncService.syncFreezes` (`update_streak_progress`). Readers that made it permanent:
  `StreakProgressService.mergeFreezeProgress` at `_restoreFreezes`, the conflict retry and `UserRepository._mergeFreezeFamily` (lower count wins, union of
  the ledger, no refund for a completed day).
concept: >
  Bug class 2.203 (new): each device decides a shared countable resource from its OWN copy of the evidence, and the devices then reconcile the COUNT by
  a monotone merge that cannot undo a wrong decision. The decision "is this day a miss" read the device-local `schedule_<date>` row; the gate in front of
  it (`restoreSettledForCurrentUser`, b4e7a1) is set once per process and never ages; a web tab keeps its own in-memory Hive copy and a resume pulls only
  nutrition slots and the swap allowance. Fix shape: the decision moves to the place that holds every device's evidence. One database function decides,
  under a row lock; devices ask and cache.
sot_registry_entry: streak_freeze_server_settle
writers:
  - { file: supabase/migrations/207_streak_settle.sql, method: "_settle_streak_freezes_at (the rule; the migration file once applied): the ONE writer of the freeze columns of user_progress", line: 84 }
  - { file: supabase/migrations/207_streak_settle.sql, method: "settle_streak_freezes (the door: auth.uid() and now())", line: 439 }
  - { file: supabase/migrations/207_streak_settle.sql, method: "update_streak_progress (live body plus one early return for a server-owned row)", line: 463 }
  - { file: lib/core/services/streak_settle.dart, method: "StreakSettle.request / _runOnce / _adopt: asks, then caches the answer; never decides", line: 272 }
  - { file: lib/core/services/streak_progress_service.dart, method: "adoptServerRow + replaceFreezeKeysFromCloud (the ONE replace rule); the old bodies only request in server mode", line: 635 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "settleCandidates (the walk's collector) and the server-mode branch of reckonStreakDecayAndPersist; the persist site refuses", line: 329 }
  - { file: lib/core/services/sync/sync_restore_completeness.dart, method: "syncFreezes (no push in server mode), _restoreFreezes (replace)", line: 34 }
  - { file: lib/shared/repositories/user_repository.dart, method: "_mergeFreezeFamily (replace in server mode)", line: 848 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "applySettledCompletions (the completions the answer carried, through the restore's writer, owner checked)", line: 1368 }
readers:
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "StreakNotifier / StreakFreezeNotifier (follow freezeCacheTickProvider)", line: 262 }
  - { file: lib/features/home/screens/home_screen.dart, method_or_widget: "_checkStreakFreezeUsed (listens to freezeCacheTick; the notice is read and cleared in one call)", line: 261 }
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "_calculateStreak (cached stock, ledger, and the not-workout memory in server mode)", line: 496 }
  - { file: lib/core/services/day_rollover_service.dart, method_or_widget: "DayRolloverObserver: the midnight timer and the 15-minute tick both reach StreakSettle.request", line: 67 }
  - { file: lib/core/services/sync_service.dart, method_or_widget: "_onAppResumed -> StreakSettle.request('resume')", line: 329 }
hive_key_prefix: streak_settle_state
hive_key_formula: "userBox['streak_settle_state'] = {digest, owed, ok_at_ms, not_workout: {date: local row fingerprint}, gap_owed}; user-scoped, local only. The five freeze keys stay inside userBox['progress'] under their old names."
sync_methods: [settle_streak_freezes, syncFreezes (no-op in server mode), pushWorkoutPlanForSyncDomain (once per digest after an unknown verdict)]
restore_methods: [_restoreFreezes, mergeCloudProgress (_mergeFreezeFamily), applySettledCompletions]
cloud_table: user_progress
cloud_columns: "added: streak_freezes_server_owned boolean not null default false, streak_freezes_last_gap_reset date. New table streak_settle_config (id, enabled, updated_at): RLS on, no policy, no grant. Read only: workout_schedule_completions, user_schedule_weeks, user_workout_plan, subscriptions."
contract_test_path: test/contracts/streak_settle_behavioral_test.dart
related_bugs: [9c4a17, a8f3d1, b4e7a1, e5c9b1, c9d2f6, a7d2e6, f9d2e7]
recurrence: >
  Fourth defect of the freeze family (class 2.92 line: 9c4a17 restore max-merge, a8f3d1 same-week overwrite, b4e7a1 restore-settled marker, plus e5c9b1
  and c9d2f6 on the push and the progress merge). Each earlier fix repaired one path of "devices decide and merge"; this is a new variant none of them
  covered (a session whose settled restore is old), and two plan review rounds showed a device-side freshness check cannot close it. The known-good
  pattern from those fixes (one merge rule for every site) is kept as ONE replace rule; the mechanism they all patched is removed from the default path.
ist_handling: >
  The function derives "today" and this week's Monday in Asia/Kolkata from its own clock and refuses a call whose device IST date differs
  (clock_mismatch). The refund window for a completed day is [D 00:00 IST, D+1 06:00 IST), measured on live rows (48 same-day, 2 next-day before 06:00).
  The device sends istTodayStr(); the gap date is the IST day the reset was decided.
cross_account_guard: >
  The function takes the user from auth.uid() only; the inner function that accepts a user and a clock is revoked from PUBLIC, anon and authenticated
  (harness S21). On the device the owner is captured before the call and re-checked after the answer (Hive owner AND live user; D7); the completions
  writer checks the owner before each put (D7b); retry timers, the disabled answer and the outcome memory are cleared in SyncService._onUserChanged.
provider_invalidations: >
  StreakProgressService.freezeCacheTick (ValueNotifier) is bumped by adoptServerRow and a server-mode restore; freezeCacheTickProvider makes
  streakProvider and streakFreezeProvider rebuild; Home listens to it for the notice; completions written by an answer bump restoreCompletedTick.
telemetry_op_types: "streak_settle (LOW, one event per outcome change: ok, unknown, clockMismatch, disabled, failed), streak_settle_request / _run / _state_write / _plan_push / _old_bodies (non-fatal)."
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget; no device path writes a freeze key in server mode (D10, W2); no second copy of the walk's predicates (the
  candidates come from the walk's own collector, D9/D20); the grant flag is no longer upserted by a device; no cloud write other than the one RPC and the
  existing plan push; SECURITY DEFINER functions with search_path = '' and explicit REVOKEs (classes 2.32, 2.36, 2.119); CREATE OR REPLACE keeps the old
  RPC's ACL, pinned before and after (S38b). The one live write of this batch is the apply of migration 207 (2026-12-11 21:54 IST, founder go); it changed no row. (The file's second header line says three new functions; it creates four. An applied migration is immutable, so the miscount stays in the file and is stated here.)
proposed_fix: >
  Plan `docs/plans/streak-freeze-spend-integrity.md` v7 (six independent review rounds; v1 and v2, device-side designs, did not converge; founder
  decision 2026-12-11 "Server decides"). Landing A: `settle_streak_freezes(p_client_ist_date, p_candidates, p_gap_start)`: clock check, tier, lapse clamp
  after 72 h, first-PRO grant, refunds for spends that were not misses (completed in the day's window, moved away before the day ended, rescued),
  gap reset by date, then days before this IST Monday from the old stock, the weekly +1 (never lowers a count above the cap), this week's days. Verdicts:
  covered, completed, unknown (the device is newer than the cloud), not_workout, unfundable, spent, no_stock, beyond_break. `update_streak_progress`
  returns NULL for a row the function owns. Landing B: `StreakSettle` asks (digest, retry ladder, 10-minute staleness, resume and tick triggers) and
  caches with one replace rule; every device freeze body only requests in server mode. Switches: server `streak_settle_config.enabled`, device
  `disable_server_freeze_settle`, simulation. The founder's 2026-12-10 freeze comes back at the first settle (S19 pins his row shape).
regression_test_planned: >
  `test/sql/streak_settle_local.sh` (116 checks in a local docker Postgres, the SQL file applied verbatim twice), `test/contracts/streak_settle_behavioral_test.dart`
  (79 tests: real Hive, the real walk, a stub for the one call), `test/sync/streak_settle_wire_test.dart` (8 tests: the real SDK client against the stub
  server), `test/contracts/streak_settle_wiring_test.dart` (12 tests: providers, Home listener, resume, user change, the 15-minute tick),
  `test/contracts/streak_freeze_server_settle_writer_to_reader_test.dart` (6 tests: the names the SQL answer and the device share). The old bodies stay pinned by their 19 files through `test/helpers/legacy_freeze_path.dart` (none loosened).
  MUTATION PROOF (self-attested; each mutant applied once with its match count asserted, files restored after every run; the numbers in this paragraph are
  the first build's, the code review's additions are in the section Code review below). SQL: 60 mutants of the function,
  59 red, 1 equivalent (`greatest(available, 3)` against a flat 3: the CHECK keeps the count at 3 or below). First-run survivors that became tests: the row
  lock (the first S24 passed with FOR UPDATE removed, because a session that has already written serialises the next one by itself; S24c/d hold the first
  session INSIDE the function with a sleeping BEFORE UPDATE trigger) and the marker-exists test with room left (S12d second call); a flaky case (S37,
  stdout and stderr interleaved) was split. Dart: 58 mutants, 56 red, 2 equivalent (the 60-candidate cap, which no walk can reach because it stops at
  the first unfunded miss; `.retry(enabled: false)` on a POST, which the SDK does not retry). First-run survivors that became tests: the device push in
  server mode (W2, observable only on the wire), a request that arrives during a run (D6c), one plan push per digest (D16 second answer), the
  not-workout memory forgetting a day that got another verdict (D2 tail). The D6b case found a real defect before any review: a gap reset decided while
  a call was in flight was never sent (the stored digest already contained it); fixed (`revealed` now includes a gap that was not in the call).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "streak_settle.dart (new), streak_progress_service.dart, workout_repository.dart, sync_restore_completeness.dart, sync_workout.dart, user_repository.dart, sched_week_rows.dart, sync_flags.dart, day_rollover_service.dart, home_provider.dart, home_screen.dart, streak_freeze_clamp_migrator.dart; flutter analyze --no-fatal-infos: no error, no warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the behavioral tests read userBox['progress'], userBox['streak_settle_state'] and the schedule rows after every step (D1, D2, D3, D10, D14)." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "live column shapes of user_progress, user_schedule_weeks, user_workout_plan, subscriptions and workout_schedule_completions read through information_schema on 2026-12-11; UNIQUE(user_id, scheduled_date) on completions (migration 009:55); the two new columns and the config table exist only in the draft until the apply go." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only queries on the founder's rows (the 2026-12-10 completion at 04:28:55Z, the ledger, the week rows, the swap of 12-10 and 12-12) and the completion-time distribution; no write." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "migration 207_streak_settle applied live 2026-12-11 21:54 IST on the founder's go (.claude/apply_migration_via_api.js, HTTP 201), the exact file the local harness had just passed; backups/applied_migrations.json and backups/live_schema_columns.json updated in the same commit; post-apply read: four new functions with their ACLs, both columns, the config row with RLS on, 0 of 44 rows server-owned." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "streak_settle_config: RLS on, no policy, all revoked (S21h); the pre-existing gap (user_progress_update_own lets a user PATCH their own freeze columns) is not closed here and is filed as its own OI." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "W1 pins the exact request body on the wire against the function's parameter names; the answer shape the device parses is the one the harness reads (status, row, verdicts, spent_now, refunded_now, completions)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function changed." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron reads or writes the freeze columns." }
impact_analysis: >
  Stated behaviour changes (plan 2.7): offline or with the cloud unreachable nothing is spent, credited, granted or refunded (the chip shows the last
  known stock, the streak keeps its simulated cover) and it lands at the first reachable trigger; the Monday +1 is earned in a week in which the app
  reached the cloud at least once; a lapsed PRO count is cut to 1 only 72 hours after the subscription ended; a refund the cap holds back stays owed and
  is paid when there is room; a refunded day stays covered; the swap sheet no longer says "freeze given back" at the tap (the count rises when the
  server's answer lands, seconds later once the plan push is in). A build older than this one keeps computing locally but can no longer change the
  cloud count after the account's first settle (three short retries and one drop event per local freeze change); testers only, pre-launch. Residuals: a
  workout done on a device that never syncs stays a miss; a workout finished after 06:00 the next morning is never charged once known, but a spend
  already made for it is not refunded; a day turned into rest by a regenerate or a hold week on another device carries no arrangement stamp, so a spend
  made before that push is not refunded. Order of landing: the migration is applied live BEFORE the device code merges (without it every run ends
  `failed` and nothing is accounted). Founder checks: the 2026-12-10 freeze is back after the first launch of the new build; a missed day on one device
  with the workout done on another costs nothing; a real missed day costs one freeze on every device.
---

# A long-open session spent a streak freeze on a day completed on another device (OI-674)

## What happened (measured)

- 2026-12-10 04:28:55Z: the phone completes "Push + Core" for Thursday 2026-12-10 and pushes the completion.
- The web tab opened on 2026-12-09 (last settled restore 2026-12-09 16:35Z) stays open. Its copy of `schedule_2026-12-10` stays `planned`: a web tab
  keeps its own in-memory Hive copy, and a resume pulls only nutrition slots and the swap allowance. That it was THIS tab is by elimination, not
  observed: telemetry also shows a page loaded at 2026-12-10 06:49Z (a launch-time lightweight restore, no `restore_started` beside it), and that
  page either restored (then its Thursday is `completed`, `sync_workout.dart` `_restoreScheduleCompletions`, and it spends nothing) or did not
  settle a restore (then its reckon is gated off). The founder has not confirmed whether two tabs were open; the fix does not depend on it.
- IST midnight of 2026-12-11: the tab's midnight timer runs the rollover; `reckonStreakDecayAndPersist` passes its gate (the restore-settled marker is
  set once per process and never ages), the walk reads Thursday as a missed workout, `commitConsume` writes `1 -> 0` with `2026-12-10` in the ledger and
  `syncFreezes` pushes it.
- Every other device then takes the LOWER count and the union of the ledger. No path refunds a spend on a completed day.
- The swap of 12-10 and 12-12 made that morning (arranged 04:25Z) was checked and is not the cause: both days were workout days before and after.

## Why the fix is on the server

Two device-side designs were reviewed and did not converge: (v1) confirm against a fresh completions read before spending; (v2) refresh the local rows,
then run the old accounting. The reviews found, among others: the week-row merge never adopts a cloud `completed`; a "since" bound for the read cannot
be chosen for a future stamp or an early completion; a stale token returns an empty 200 that looks like "no completion"; a pending spend has no defined
order against the Monday credit and the horizon; two tabs still cover two days with one freeze. Every one of those sits in the same mechanism (a local
decision plus a count merge), so the mechanism was removed from the default path instead of patched a fifth time.

## The rule, in one place

`settle_streak_freezes` (plan 2.1). A candidate the cloud holds as completed, or as a day that is not a workout day, is never charged. A spend that was
not a miss is given back with the existing `refund:<date>` marker. A device that holds a newer copy of a week than the cloud says so and nothing is
spent until it has pushed. The weekly credit keeps the founder's rule (settle, then credit; a7d2e6).

## Evidence

- `bash test/sql/streak_settle_local.sh`: ALL CASES PASSED (116 checks after the code review; 93 at the first commit); `python3 test/sql/streak_settle_mutations.py`: 82 mutants, 81 red, 1 equivalent (m57).
- `flutter test` of the four new files (behavioral 79, wire 8, wiring 12, names 6): 105 tests green. Dart mutants: 58 at the first build (56 red, 2 equivalent), then the code review's (below).
- The existing test files that touch the freeze paths (68 by the first build's grep; 177 by the wider grep of the review round, which adds rollover, restore and registry tests): green; 20 of them select the old path through the legacy selector (19 at the first build, `test/train/streak_anchor_test.dart` added by the review).
- S19 replays the founder's row (ledger of eight dates, stock 0, stamp 2026-12-07, the completion at 04:28:55Z): the answer refunds 2026-12-10.

## Code review (B-pass of PR 501, 2026-12-11)

Four context-blind seats read the committed diff (the function, the device code, the strength of the new tests by mutation, the records). Record:
`docs/reviews/a56f8ff6b-review.md`. No finding showed a wrong spend, credit or refund in the function. What changed:

- **Function, two defects (both reproduced in the local harness).** `to_timestamp` raised on a millisecond stamp outside its range; the refund loop
  revisits every ledger date on every call, so ONE bad `arranged_at_ms` in a day row (which the user's own client writes) made every later settle call
  of that account fail. A stamp outside 1970..2100 is now no stamp (S42a/b/c). The lapse clamp's lag guard counted a row of ANY status, so a
  `cancelled` or `refunded` row with months left kept a non-PRO user's banked stock until its end date; it now reads `active` / `expired` rows by
  their end and any row by its creation (S43a/b/c).
- **Device, two P2 and five smaller.** (1) A fresh or reinstalled device asked before its restore settled: an empty-handed Monday call credits and
  stamps the new week, and last week's miss, sent after the restore, is then beyond the stamp. The plan had dropped the old path's wait on reasoning
  that holds for the spend and not for the credit. First fix: `StreakSettle.historyReady` in every guard. The delta review of the fix round showed
  that this also stopped what never needed device history (a new user who buys PRO in the first session would get no grant until the next start;
  refunds, the lapse clamp and the gap reset stopped in any session whose restore did not settle). Final fix: the device always calls, sends no
  candidates and `p_history_ready: false` while its history is not ready, and the function then judges no day and gives no weekly credit but still
  grants, clamps, refunds and resets a gap (R1, R1b, R1c, R1d; harness S47a to S47d, S21k; mutants m79 to m82 and g01 to g06, all red). (2) A request raised for the
  next user while the previous user's call was out was folded into a run that ended without reading it; `resetForUser` now detaches that run by a
  generation counter (R2). (3) The answer is not adopted when the mode changed while the call was out, and `adoptServerRow` refuses outside server
  mode (R3). (4) The run limit ending a chain with something still to ask stays owed and arms a retry (R4). (5) The "a freeze was used" notice
  also counts a spend made by this device's own call whose answer was lost: the dates of a failed call are kept until the next adoption and
  counted when the ledger then holds them (R6, R6b, R6c, R6d). The first fix used a bare ledger difference; the delta review showed it would
  announce another device's spends, so it was replaced. (6) The cache tick moves only when something the walk reads
  changed (R9). (7) A failure's telemetry carries the PostgREST code. A state write's rejected future is caught.
- **Harness gaps closed (seat A):** the write test per column (S44a to S44e: a second call that changes only the stamp, the grant flag, the gap
  date or the ledger is written), the 365-day boundaries, the gap's own Monday, `local_newer` as a string, refund for `off` / `dropped`, refund
  order, the pass-2 labels, and S23 now reads the fresh user's row back. 18 new mutants (m61 to m78), all red; three older mutants were re-anchored
  to the changed text.
- **Test strength (seat C):** 170 new single-point Dart mutants against the first build's tests: 92 red, 76 survived, 2 not applied. None of the
  survivors was a product defect. Each reachable one now has a test proven by its own mutant: the group `B-pass seat C` (C-E to C-W), the group
  `B-pass owner change mid-write` (H1, H2), W1b / W2c / W5 on the wire, and the new wiring file. Stated as equivalent, with the reason: a candidate
  always has a week group (W07), `init` has nothing to cancel (D04). The post-conflict retry of the old push cannot be entered in server mode; its
  own return is source-pinned. The review fixes' own mutants: 22 for the device fixes (all red after three first-run survivors became tests: the
  detached run's `finally`, the completions-only tick, and a redundant gate that was removed instead), 2 for the mid-write owner change (red).
- **A test that passed for the wrong reason (seat D):** `test/train/streak_anchor_test.dart` asserts "no freeze consumed before onboarding"; in
  server mode the walk never persists a spend, so it held whatever the anchor did. It now selects the old path, and R10 pins the anchor for the
  candidates.
- **Records:** two registry ranges that had swallowed new code, six older stale ranges in files this change touches, the harness count (the first
  commit said 88; the file had 93), the order of the bug-class index.

## Deep review after the live apply (Hermes pass, 2026-12-11)

Report: `docs/audit/2026-12-11-hermes-streak-freeze-server-settle.md` (26 findings, no P0). What it changed:

- **An answer before the restore.** `adoptServerRow` wrote through `UserRepository.updateProgress`, which on a device with no progress map
  invents `current_phase: 1` and pushes the map: on a reinstall the cloud's phase could be overwritten. It now writes through
  `UserRepository.patchProgressLocal` (no defaults, no push), and `_syncUserProgress` pushes nothing while the map holds no phase.
  Mutated: `patchProgressLocal` back to `updateProgress`, a default phase put into `patchProgressLocal`, the phase guard removed
  (3 mutants, W7 red each time).
- **A restore over a newer answer.** A restore writes the cloud freeze row as it was when fetched. New always-run trigger `restore`, asked by
  `_restoreFreezes` after a replace that changed the cache, by both `mergeCloudProgress` sites (`StreakSettle.requestIfRestoreReplaced`) and by
  `DayRolloverObserver.reckonAndNotifyAfterRestore`; an always-run trigger that is waiting for a run to end is not replaced by a later ordinary
  one. Mutated: the trigger removed from the always-run set, each of the four requests removed, the helper comparing every progress key, the
  waiting rule removed or inverted (8 mutants; W8, W9, W10, R04, D6b, C-U2 red).
- **Account change during a restore.** `_restoreFreezes` (server mode) and the workout-log write of `_restoreScheduleCompletions` re-check the
  live account and the Hive owner after their awaits. Mutated: each check removed, each term of the pair removed (4 mutants; W4b, W4c, W6 red).
- **Direct client writes (server).** RLS lets the owner PATCH, upsert or delete their own `user_progress` row, so an older build's flag upsert
  or a crafted request could still change the freeze columns, the ownership flag or the version of a server-owned row. A guard trigger is
  drafted in `test/sql/streak_freeze_guard_draft.sql` (fires only for a statement run as `authenticated` or `anon`; keeps the stored values;
  refuses a delete of an owned row) and proven by cases G0 to G13 of `test/sql/streak_settle_local.sh` (136 checks in all) and 21 mutants, all
  red. It is NOT applied: the live apply needs the founder's go. The live schema does not hold the guard until then.
- **Two older source pins.** The round's first push failed CI on three tests that read a fixed window of source: the 5000-character body
  of `_restoreFreezes` (`test/sync/restore_completeness_test.dart`) and 4000 characters after the first mention of
  `_restoreScheduleCompletions(` (`test/contracts/orphan_completion_synthesizes_wlog_test.dart`). The server-mode replace is now its own
  method, `_replaceFreezeCacheFromCloud`, so the old body is shorter than before; the second pin now starts at the method's definition (its
  first mention had become a call site in `applySettledCompletions`). Neither window was widened.
- **The guard is live (2026-12-12).** On the founder's go the draft became `supabase/migrations/208_streak_freeze_guard.sql`, rehearsed on the
  exact file (136 checks) and applied at 18:44 IST; the trigger, its role condition and the function's ACL were read back from the live
  database. Ledger entry 208 in the same commit.
