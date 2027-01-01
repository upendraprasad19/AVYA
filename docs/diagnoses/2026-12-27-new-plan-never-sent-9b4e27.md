---
bug_id: 9b4e27
date: 2026-12-27
batch: onboarding-plan-push
tier: l_fix
status: fixed_in_code_merge_pending
blast_radius: platform
symptom: >
  A new user's workout plan often never reaches the server: 8 of the last 14 sign-ups with scheduled_workouts rows had no
  user_workout_plan row, so workout-window-closing never reminds them.
concept: The plan row of a new account and who sends it.
sot_registry_entry: workout_plan_row
writers:
  - { file: lib/features/onboarding/providers/onboarding_provider.dart, method: "_syncOnboardingAndPostActions", line: 796 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_syncWorkoutPlan", line: 1615 }
readers:
  - { file: lib/core/services/sync/sync_sched_weeks.dart, method_or_widget: "_restoreScheduleWeeks", line: 44 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: [_syncWorkoutPlan, sendPlanIfCloudHasNone]
restore_methods: [_restoreScheduleWeeks]
cloud_table: user_workout_plan
cloud_columns: [user_id, plan, plan_start_date, plan_end_date, weeks]
contract_test_path: test/sync/new_plan_push_test.dart
related_bugs: [b9e4d1, e5b2a9]
recurrence: >
  Not a repeat of one bug. b9e4d1 (OI-189) is why the fan-out has no plan push; the postponed first sweep
  (sync-storm-first-sweep W3) then took away the sender a new account still had.
ist_handling: "not touched: no date is built."
cross_account_guard: >
  The send checks the owner (signed in and Hive) before the read, after it, and at every upsert (the skip index).
provider_invalidations: none.
telemetry_op_types: plan_sent_no_cloud_row, plan_row_read_failed.
forbidden_patterns_checked: >
  The plan is not added to the syncWorkoutData fan-out. No push follows a failed or skipped cloud read.
proposed_fix: >
  Send the plan when the profile upsert of onboarding succeeded (first try and retry), then start the first reload. At
  launch, a device that holds a plan the cloud has no row for sends it.
regression_test_planned: >
  test/sync/new_plan_push_test.dart, test/onboarding/reload_after_onboarding_test.dart.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "onboarding_provider.dart, sync_workout.dart, sync_service.dart, sync_flags.dart; flutter analyze without warnings." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "tests read current_plan, the manifest and the flags on real Hive." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "migration 192 read: user_workout_plan, FK to users, own-row RLS, anon revoked. Nothing changed." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only queries of 2026-12-27, see below. No row written." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no function changed." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none changed." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "select/insert/update own rows only; a call without a session errors." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "the stub-server test reads the rows sent; a phone check is still to do." }
impact_analysis: >
  Every new account. Existing affected accounts are repaired at their next cold start, if the app is still installed and
  signed in. Only test accounts exist before the store launch.
---

# A new user's plan was never sent

Plan: `docs/plans/onboarding-plan-push.md`.

## Cause

Onboarding ends in `syncWorkoutData()`, whose fan-out has no plan push (OI-189). The only other sender a new account had
was `weeklyFullSync`, which `_postponeFirstSweep` puts off 24 hours on a fresh device.

## Live check (read-only, 2026-12-27)

8 of the last 14 sign-ups with `scheduled_workouts` had no plan row. 7 logged `first_sweep_postponed`. The eighth has one
auth session that was never refreshed and no event later than 3 minutes after sign-up: the app was never launched again,
so no sweep was reached at all. Same cause, no second one.

## Breaks

18 deliberate breaks (`sh scripts/remote_mutants.sh`, on `e590a7fea`): 17 turned a test red. The survivor, the "no
session, ask nothing" check, was proven by a test that could not reach it (an expired token is refused by the library
itself). The test now runs with no session at all; with the check removed it fails (the plan was sent), on a copy.
