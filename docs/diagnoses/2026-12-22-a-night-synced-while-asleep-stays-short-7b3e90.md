---
bug_id: 7b3e90
date: 2026-12-22
batch: athlete-state AS2d3 (OI-695)
status: fixed
blast_radius: account
related_bugs: [5d2a7e, b4e595]
recurrence: "Second instance of a partial value stored and never read again; the first is 5d2a7e (steps), fixed one landing earlier. Found by reading OI-595's code (b4e595)."
symptom: |
  A night synced before the user is up (an app opened at 03:00, or a watch that has not handed over the whole night) stays at the hours slept so far. The readiness check-in and the coach then see a short night. Found by reading the code; nobody reported it.
concept: sleep_logs
sot_registry_entry: sleep_logs
writers:
  - { file: lib/core/services/health_sync_service.dart, method_or_widget: "syncSleepOnly and _syncToHiveLocked wrote sleep_log_<today> only when no row was there (shouldWriteSyncedSleep)", line: 213 }
readers:
  - { file: lib/core/services/health_read_service.dart, method_or_widget: "sleepHoursForDate (the readiness sheet's sleep axis)", line: 44 }
  - { file: lib/core/services/sync/sync_health.dart, method_or_widget: "_syncSleepLogs (cloud sleep_logs, read by the server's callout)", line: 318 }
hive_key_prefix: "sleep_log_"
hive_key_formula: "sleep_log_ + sleepRowDateFor(instant)"
sync_methods: [_syncSleepLogs]
restore_methods: [_restoreSleepLogs]
cloud_table: sleep_logs
cloud_columns: [user_id, date, duration_hrs, quality, bed_time, wake_time, notes, created_at]
contract_test_path: test/contracts/sleep_nights_behavioral_test.dart
ist_handling:
  - { file: lib/core/services/sleep_nights.dart, line: 88, fn: "syncSleepNights (the row day through sleepRowDateFor)" }
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: [health_sync_fetch_sleep, health_sync_sleep_only, health_write_service_keep_fuller_sleep]
cross_account_guard: "The Hive owner is taken before the read and checked in the writer, in the same synchronous stretch as the put."
forbidden_patterns_checked:
  - { pattern: "logSleep( from the health sync", absent: true, scope: "lib/core/services/health_sync_service.dart" }
proposed_fix: |
  One pass, syncSleepNights, for both callers. It reads the sessions once and gives each sleep whole to the day its middle falls in (18:00 to 18:00 on the phone's clock), overlaps counted once. keepFullerSleep replaces only a shorter row that Health Connect itself wrote; a manual, coach or restored row stays. Yesterday's short row is raised in the same pass; a missing yesterday stays missing, because the sync runs before the cloud restore.
regression_test_planned: |
  test/contracts/sleep_nights_behavioral_test.dart: the rule for ordinary nights, night workers, naps and overlaps; 03:00 then 08:00; every other source stays; yesterday; no session, another account, a manual entry during the read; two passes at once; a closed box; a phone in New York and one at home (the `debugPhoneUtcOffset` seam, so CI runs both). Source pins in sleep_night_key_parity_test.dart.
mutation_proof: |
  Rule 21, 26 mutants of the three files, each an exact-match replace that hit once. All red; one (yesterday raised although the phone is abroad) at first only with TZ=America/New_York, which CI does not run; after the code review the phone's offset is a test seam and that mutant, and a revert of the guard to `wall.toLocal()`, redden on any machine.
impact_analysis: |
  A synced night can grow during the day. Limits: check-in answers already given stay; nights before yesterday and nights that went through a reinstall keep what they have; an open Profile screen shows the old hours until it reads again; the cloud row is last-writer-wins between two phones, as before.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "sleep_nights.dart, health_write_service.dart, health_sync_service.dart; tests for a phone abroad and at home through the offset seam." }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "sleep_log_<date> of today and yesterday can be raised; same shape as before." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "Not involved." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: verified, evidence: "Read in the plugin (health 13.3.1): a SLEEP_SESSION point spans the session from start to end. Not tried on a phone." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "_syncSleepLogs sends the row when its fingerprint changed; unchanged. The callout reads the same row (b4e595)." }
---

# A night synced while asleep stayed short

The first reading of the day was kept for good, whatever a later one said.
