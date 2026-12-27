---
bug_id: 6f2d9a
date: 2026-12-27
batch: workout-draft-resume
blast_radius: platform
status: fixed
symptom: >
  A workout begun on Friday at 23:15 and finished on Saturday at 00:20 was saved
  under Saturday: Saturday's own workout was ticked off, Friday stayed missed and
  could use a streak freeze. A Sunday workout finished on Monday did not count in
  its week. Found by the founder's question on 2026-12-27, read in the code.
  Beside it: logged sets lived only in memory until COMPLETE, so an app the phone
  closed lost the workout.
concept: unfinished_workout
sot_registry_entry: unfinished_workout
related_bugs: [a3c8e2]
recurrence: >
  The mirror of a3c8e2. That fix clamped the session to the day of the FINISH so a
  missed day's plan date is never written; nobody asked about a finish after
  midnight, and two tests pinned that as intended. Known-good part kept: the plan's
  day never dates a session.
writers:
  - { file: lib/features/train/providers/train_provider.dart, line: 3078, source: "_persistCompletionWrites - dates the save by _sessionDate" }
  - { file: lib/core/services/workout_write_service.dart, line: 714, source: "markCompleted(date:) - schedule_ and wlog_" }
readers:
  - { file: lib/features/train/repositories/workout_repository.dart, line: 513, source: "_calculateStreak - a day not completed is a miss" }
  - { file: lib/core/services/streak_settle.dart, line: 310, source: "historyReady - what the server may judge and credit" }
hive_key_prefix: schedule_
hive_key_formula: "'schedule_' + istDateStr(date)"
sync_methods: [syncWorkoutData]
restore_methods: [applySettledCompletions]
cloud_table: workout_schedule_completions
cloud_columns: [user_id, scheduled_date, completed_at]
contract_test_path: test/contracts/unfinished_workout_session_behavioral_test.dart
ist_handling:
  - { file: lib/features/train/providers/train_provider.dart, line: 790, fn: resolveSessionDate }
provider_invalidations: [currentPlanProvider, todayWorkoutProvider, calendarWeekProvider, streakProvider, streakFreezeProvider]
telemetry_op_types:
  success: [workout_write_service_mark_completed]
  failure: [active_workout_mark_completed_failed, unfinished_workout_unreadable]
cross_account_guard: >
  The stored workout is in the account's own box; the store needs an open owner,
  and the save removes it only while the owner is the one that began the save.
forbidden_patterns_checked: >
  All three callers of resolveSessionDate go through _sessionDate; no other site
  dates a session.
proposed_fix: >
  A session is saved under the day it started. The open workout is stored on the
  phone on every change and can be resumed; after midnight for 3 h from the last
  set. While it can be finished its day is not judged and Monday's freeze waits.
regression_test_planned: >
  test/contracts/unfinished_workout_session_behavioral_test.dart,
  test/contracts/unfinished_workout_hold_behavioral_test.dart,
  test/features/home/unfinished_workout_slot_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "behavioral tests through the real notifier, services and Hive" }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "schedule_, wlog_, exlog_ and streak rows of the start day; box closed and reopened" }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no schema change" }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "testing accounts only; past rows are left" }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration" }
  - { tier: 6, name: edge_function_deploy, status: not_applicable, evidence: "client only" }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron dates a session" }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no policy" }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none" }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none" }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none" }
  - { tier: 12, name: client_server_contract, status: verified, evidence: "migration 207 read: p_history_ready false judges no day and credits nothing; the wire is pinned in the session test" }
impact_analysis: >
  Anyone training across midnight, on every app version so far. Forward only: past
  rows stay (testing accounts before launch). Switch disable_unfinished_workout
  brings back the finish day and stores nothing.
---

# A workout finished after midnight ticked off the next day's workout

**Cause.** `completeWorkout` dated the session by the clock at COMPLETE (`resolveSessionDate(now: nowWall())`).
Correct on the same day, wrong across midnight: `markCompleted` then completes the NEW day's row.

**Why the streak had to wait too.** At 00:00 the rollover judges yesterday. The server gives a freeze back when the
day is completed later, but Monday's credit is stamped first: a Sunday judged after it can no longer be paid and the
streak breaks. So the whole settle waits, not only the day. No screen or coach line calls the day missed meanwhile, and
it cannot be swapped away.

**Residuals.** A value corrected after an app was killed inside COMPLETE is added beside the old one. A repeat-or-advance
decision made on the last Sunday night may read that Sunday as not done. Not checked on a phone.
