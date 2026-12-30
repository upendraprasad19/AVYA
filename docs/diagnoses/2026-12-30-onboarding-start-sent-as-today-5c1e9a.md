---
bug_id: 5c1e9a
date: 2026-12-30
batch: free-ai-end-date
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  Found by a plan review, not reported. A new user who chooses "next Monday" has user_progress.phase_started_at = the moment onboarding was sent, until a later progress sync sends the start the phone holds.
concept: free_ai_window
sot_registry_entry: free_ai_window
writers:
  - { file: lib/features/onboarding/providers/onboarding_provider.dart, method: "completeOnboarding (Hive, the chosen start)", line: 667 }
  - { file: lib/features/onboarding/providers/onboarding_provider.dart, method: "onboardingProgressData (cloud, was DateTime.now())", line: 994 }
readers:
  - { file: supabase/migrations/240_free_ai_window.sql, method_or_widget: "public.free_ai_window_of", line: 89 }
hive_key_prefix: "userBox progress"
hive_key_formula: "progress.phase_started_at"
sync_methods: [_syncOnboardingToSupabase, _replayPendingOnboardingSync]
restore_methods: []
cloud_table: user_progress
cloud_columns: [phase_started_at]
contract_test_path: test/contracts/free_ai_window_end_behavioral_test.dart
related_bugs: [5a36ad, 3cbbce]
recurrence: >
  The class of 5a36ad: a timestamp made up at send time in place of the stored one. The replay had been repaired; the first send had not.
ist_handling: "The stored start is a midnight without a zone; the database reads it as UTC, 05:30 IST of the same day. DateTime.now() late in the evening landed on the next day."
cross_account_guard: "unchanged: the retry stops when another account is signed in."
provider_invalidations: none
telemetry_op_types: none
forbidden_patterns_checked: >
  No DateTime.now() as a stand-in: a start that cannot be read is left out.
proposed_fix: >
  onboardingProgressData takes the start from UserRepository.getPhaseStartedAtIso().
regression_test_planned: >
  test/contracts/free_ai_window_end_behavioral_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "onboarding_provider.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test stores each of the three starts and reads the payload back from the repository." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "user_progress.phase_started_at is timestamptz (supabase/local/live_structure.sql)." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "test accounts only; later syncs already corrected them." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "the fix needs none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the SQL rehearsal reads the same three starts as the app sends them." }
impact_analysis: >
  Without it the date free AI ends, stored once from the first start the server sees, would be a week early for everybody who starts next Monday.
---

# Onboarding sent today as the plan's start

See the front matter and `docs/plans/2026-12-30-free-ai-end-date.md`.

## Break

With `DateTime.now()` back in the payload, `the start the user chose is what the server gets` is red: one test.
