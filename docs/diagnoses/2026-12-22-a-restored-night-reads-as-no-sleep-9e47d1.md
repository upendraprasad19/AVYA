---
bug_id: 9e47d1
date: 2026-12-22
batch: athlete-state AS2d3 (OI-726)
status: fixed
blast_radius: account
related_bugs: [7b3e90]
recurrence: "Yes: writer and reader name one field differently (feedback class writer/reader drift). The readiness sheet's reader already knew both names; two later copies of the read did not."
symptom: |
  After a reinstall or on a new phone the coach is told 0 hours for every night of the last week that came back from the cloud, and Profile shows no sleep for today. Found in the review of the AS2d4 plan and confirmed in the code; nobody reported it.
concept: sleep_logs
sot_registry_entry: sleep_logs
writers:
  - { file: lib/core/services/sync/sync_health.dart, method_or_widget: "_restoreSleepLogs stores the cloud row as it is: duration_hrs, no sleep_hours", line: 542 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "_getSleep7d read sleep_hours, else hours, else 0 (main 0245588b7, before the fix)", line: 1593 }
  - { file: lib/features/profile/providers/profile_provider.dart, method_or_widget: "BiometricNotifier.build read sleep_hours only", line: 690 }
hive_key_prefix: "sleep_log_"
hive_key_formula: "sleep_log_ + sleepRowDateFor(instant)"
sync_methods: [_syncSleepLogs]
restore_methods: [_restoreSleepLogs]
cloud_table: sleep_logs
cloud_columns: [user_id, date, duration_hrs]
contract_test_path: test/contracts/sleep_logs_behavioral_test.dart
ist_handling:
  - { file: lib/core/services/health_read_service.dart, line: 43, fn: sleepHoursForDate }
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not changed: both readers go through HiveService.healthBox of the open session."
forbidden_patterns_checked:
  - { pattern: "'sleep_log_ built or read in profile_provider.dart", absent: true, scope: "lib/features/profile/providers/profile_provider.dart" }
proposed_fix: |
  One row rule in HealthReadService: sleep_hours, else duration_hrs, a number above 0 and at most 24, else no night. sleepHoursForDate uses it (the check-in, now Profile too) and the new sleepHoursByDay (the coach's sleep_7d and its count of nights).
regression_test_planned: |
  test/contracts/sleep_logs_behavioral_test.dart, group "one row rule for every reader": a restored-shaped row through the coach snapshot, Profile and the check-in's reader; rows without usable hours are no night; the restore's stored shape is pinned in source.
mutation_proof: |
  Rule 21: the old body of each reader put back (coach: 2 tests red, Profile: 1 red); six breaks of the shared rule (0 accepted, 25 accepted, 24 refused, one field only, a broken day accepted, the order reversed). All red.
impact_analysis: |
  The coach's sleep list and its count of nights leave out a row without hours; before, such a row was a night of 0 hours. Nothing stored or synced changes.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "health_read_service.dart, ai_snapshot_builder.dart, profile_provider.dart." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "sleep_log_<date> rows are read as they are; none is rewritten." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "Not involved." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "sleep_7d keeps its shape, a list of date and hours, ascending." }
---

# A restored night read as no sleep

The cloud calls the hours `duration_hrs`; two readers asked only for `sleep_hours`.
