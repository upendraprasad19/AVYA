---
bug_id: 7d1a04
date: 2026-12-27
batch: user-open-days
tier: l_fix
status: fixed_in_code_migration_pending
blast_radius: platform
symptom: >
  users.last_active_at is older than 7 days for people who used the app this week, so the messages and counts that
  read it leave them out.
concept: When a user last had the app open, and which days.
sot_registry_entry: user_open_days
writers:
  - { file: lib/core/services/auth_session_bootstrapper.dart, method: "hydrateFromCloud", line: 806 }
  - { file: lib/features/onboarding/providers/onboarding_provider.dart, method: "_syncOnboardingToSupabase", line: 941 }
  - { file: lib/core/services/sync_service.dart, method: "_replayPendingOnboardingSync", line: 2020 }
readers:
  - { file: supabase/functions/morning-alert/index.ts, method_or_widget: "candidate query", line: 647 }
  - { file: supabase/functions/weekly-recap-ready/index.ts, method_or_widget: "candidate query", line: 161 }
  - { file: supabase/functions/i-see-you-callout/index.ts, method_or_widget: "candidate query", line: 105 }
  - { file: supabase/migrations/117_reengagement_silent_candidates_rpc.sql, method_or_widget: "find_reengagement_silent_candidates", line: 49 }
  - { file: supabase/migrations/028_compute_coach_signals_cron.sql, method_or_widget: "active_users_for_signals", line: 44 }
hive_key_prefix: open_days_
hive_key_formula: "'open_days_' + uid"
sync_methods: [OpenDayRecorder.seen]
restore_methods: []
cloud_table: user_open_days
cloud_columns: [user_id, opened_on, first_opened_at, platform, app_version]
contract_test_path: test/contracts/user_open_days_writer_to_reader_test.dart
related_bugs: [c4d8a2]
recurrence: >
  Not a repeat. c4d8a2 fixed the time zone of the three writers; none of them runs on a normal open.
ist_handling: "the day is the IST day (istDateStr); the function and the row rules use Asia/Kolkata."
cross_account_guard: >
  The function takes no user id (auth.uid()). The device keys its record by uid, sends with a token pinned to that
  account, writes nothing for another account and nothing during a sign-out.
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No call from a timer, sync, push or background path (a test lists the callers).
proposed_fix: >
  A table of open days and one function that adds the day and moves last_active_at forward; the app calls it when it is
  on screen.
regression_test_planned: >
  test/contracts/user_open_days_writer_to_reader_test.dart, test/sql/user_open_days_local.sh, test/supabase/open_day_test.dart.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "open_day_recorder.dart and its three callers; flutter analyze without warnings." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "syncBox open_days_<uid>, tested on real Hive." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "supabase/migrations/227_user_open_days.sql, rehearsed locally. Live read after the apply: RLS on, two own-row policies, SELECT-only table grant, anon no execute, SECURITY INVOKER." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only, 2026-12-27: 8 accounts with events in 7 days, 4 with a last_active_at older than 7 days." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "227 applied 2026-12-27 20:43 IST on the founder's go; ledger backups/applied_migrations.json." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no function changed." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none changed; three of them read the column." }
  - { tier: 8, name: rls_policies, status: fixed_in_this_batch, evidence: "select own and insert own within the date window; users_update_own read live." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "Play Data safety form not yet submitted (GO_LIVE_CHECKLIST 3.2): it has to name app interactions." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "test/supabase/open_day_test.dart calls the function through the REST API on the CI database." }
impact_analysis: >
  Every user. Once the column is right, more people pass the 7-day filters of the pushes. Only test accounts exist
  before the store launch.
---

# A normal open recorded nothing

Plan: `docs/plans/user-open-days.md`.

## Cause

The only writers of `users.last_active_at` are the email / phone sign-in hydrate, onboarding and its replay. Opening
the app signed in writes nothing, and a Google sign-in does not pass through the hydrate.
