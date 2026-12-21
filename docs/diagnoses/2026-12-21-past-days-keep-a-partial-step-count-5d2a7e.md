---
bug_id: 5d2a7e
date: 2026-12-21
batch: athlete-state AS2d2 (OI-724)
status: fixed
blast_radius: account
related_bugs: []
recurrence: "Not a recurrence. Its sleep twin is OI-695 (a night stored before waking), the next landing."
symptom: |
  A day's step count stays at what the phone had at the last sync of that day. An app opened at 10:00 and not again leaves the day at its 10:00 count for good, on the phone, in daily_steps and in the coach's step_history_7d. Found by reading the code while planning AS2d; nobody reported it.
concept: daily_steps
sot_registry_entry: daily_steps
writers:
  - { file: lib/core/services/health_sync_service.dart, method_or_widget: "_syncToHiveLocked wrote step_<today> from fetchStepsToday (midnight to now); nothing wrote an earlier day", line: 419 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "_getStepHistory (step_history_7d)", line: 880 }
  - { file: lib/core/services/sync/sync_health.dart, method_or_widget: "_syncStepsLogs (cloud daily_steps)", line: 371 }
hive_key_prefix: "step_"
hive_key_formula: "step_ + IST day; marker steps_reread_on"
sync_methods: [_syncStepsLogs]
restore_methods: [_restoreStepsLogs]
cloud_table: daily_steps
cloud_columns: [user_id, date, steps, source, synced_at]
contract_test_path: test/contracts/steps_reread_behavioral_test.dart
ist_handling:
  - { file: lib/core/services/steps_reread.dart, line: 17, fn: istDayInterval }
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: [steps_reread, steps_reread_pass, health_write_service_raise_past_steps, health_write_service_mark_steps_reread]
cross_account_guard: "The Hive owner is captured at the start and checked after every wait, and again in the writer in the same synchronous stretch as the put."
forbidden_patterns_checked:
  - { pattern: "getTotalStepsInInterval with a device-local midnight", absent: true, scope: "lib/core/services/health_sync_service.dart" }
proposed_fix: |
  Once an IST day the sync hands its reader to StepsReread, which reads the last 14 IST days again and raises the counts that were too low. Never lowered; 0 is never stored. Not awaited, because the splash waits for the sync. Today's read now starts at the IST midnight of the instant that also names the row, so a sync that crosses midnight cannot write a small count into yesterday's row.
regression_test_planned: |
  test/contracts/steps_reread_behavioral_test.dart: the 14 intervals as instants (run by hand with TZ=America/New_York too; CI runs India time only); raised, filled, kept, a stored 0; once a day; two calls at once; a row written during the wait; no answer, an error, an answer after the limit; another account and a sign-out during a wait; source pins for the call and for today's instant.
mutation_proof: |
  Rule 21, 24 mutants of the three files, each an exact-match replace that hit once. First run: 17 red, 1 did not compile, 6 green. Of the six: two were the same owner check written twice (one is removed, the other is red now); one is only visible off India time (red with TZ=America/New_York); three were gaps, now tests (an equal count writes nothing, the writer refuses another account, a signed-out call reads nothing). All red after that. The code review's survivor (another account joins a running pass) is a test now.
impact_analysis: |
  Counts of the last 14 days can rise once after the update. Limits: the cloud row is last-writer-wins between two phones, as before; west of India today's row starts at the IST midnight, in the phone's afternoon or evening, so it shows part of the phone's own day; days older than 14 days keep what they have; a count the health store later lowers stays at the higher number.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "steps_reread.dart, health_write_service.dart, health_sync_service.dart; tests in India time, and by hand in New York time." }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "step_<date> rows of the last 14 days are raised; the marker steps_reread_on is new and local." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "Not involved." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: verified, evidence: "Read in the plugin (health 13.3.1, Android and iOS): getTotalStepsInInterval aggregates over the instants given; Android answers 0 with no data and null on an exception. Not tried on a phone." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "_syncStepsLogs names its columns and sends every step_ row whose fingerprint changed; unchanged." }
---

# A past day kept the step count of its last sync

Every sync asked for "midnight to now" and stored it under today. No code asked for a day that was over.
