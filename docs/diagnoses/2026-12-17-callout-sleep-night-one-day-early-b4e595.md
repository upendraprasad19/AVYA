---
bug_id: b4e595
date: 2026-12-17
batch: coach-one-rule-b4
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The Saturday 'I see you' push says 'Xh of sleep last night and you still hit a PR'. For a PR on day D it read the sleep row dated D-1. The app stores a night under the date of the morning it ended (the readiness check-in reads TODAY's key as last night), so the row dated D-1 is the night before D-1: the push quoted the wrong night, and said 'last night' about a night two nights back.
concept: Rule 25 (coach and app use one rule), OI-595. Which sleep row holds the night before a workout day.
sot_registry_entry: sleep_logs
writers:
  - { file: lib/core/services/health_write_service.dart, method: "sleepRowDateFor (new): the IST date a night is stored under, the morning it ended; logSleep builds its key and payload date from it", line: 21 }
  - { file: lib/core/services/health_sync_service.dart, method: "syncSleepOnly: one instant (wall) for the guard key and the write", line: 212 }
  - { file: lib/core/services/health_sync_service.dart, method: "_syncToHiveLocked: one instant (sleepWall) for the guard key and the write", line: 364 }
readers:
  - { file: supabase/functions/i-see-you-callout/pr_moment.ts, method_or_widget: "sleepRowDateOf (was sleepNightOf, which subtracted a day): the resolved workout day itself", line: 37 }
  - { file: supabase/functions/i-see-you-callout/pr_moment.ts, method_or_widget: "prAfterBadSleep: lastNightKey is IST today (was yesterday)", line: 76 }
  - { file: lib/core/services/health_read_service.dart, method_or_widget: "sleepHoursForDate builds its key with sleepRowDateFor (the readiness sheet reads through it)", line: 46 }
hive_key_prefix: sleep_log_
hive_key_formula: "sleep_log_<sleepRowDateFor(wall)> = sleep_log_<IST date of the morning the night ended> (shape unchanged)"
sync_methods: [none]
restore_methods: [none]
cloud_table: sleep_logs
cloud_columns: [date, duration_hrs]
contract_test_path: test/contracts/sleep_night_key_parity_test.dart
related_bugs: [4e1a7c]
recurrence: >
  Corrects a choice made in the 4e-i-a B-pass (diagnose 4e1a7c, seat C finding 1), which read the key convention the wrong way round and moved the read to the day before the workout day. Not a recurrence of an earlier bug; the class is rule 25 (a server reader with its own idea of an app key). Known-good fix: the convention is written once on each side and held by one fixture both sides read.
ist_handling: The row date is an IST date on both sides: istDateStr of the wall time on the app, the resolved workout day (v5 id map, else the IST date of completed_at) on the server. The fixture covers 00:30, 02:00, 05:29, 05:30, 23:59 IST and a year boundary.
cross_account_guard: not_applicable (pure rule or prompt text; every read stays filtered by the caller's user id).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No behaviour change on the app (the same key for the same instant; hive_key_contracts_test still finds the key shape; istDateStr is still called at least 6 times in the write service). The read service imports only the one symbol from the write service (show sleepRowDateFor). profile_provider.dart and the restore in sync_health.dart read a key from a date they already hold and are unchanged. The server keeps the sleep read first (a good night costs no history load) and one read per row date. Stated: a manual or chat entry made late in the day is stored under that day, as the app's own readiness sheet reads it; a user whose phone has not synced or logged sleep by 19:30 IST gets no callout; a sync before waking stores a partial night (filed as OI-695, an app-side writer weakness, not a coach/app difference).
proposed_fix: >
  sleepNightOf becomes sleepRowDateOf and returns the resolved workout day; 'last night' only for IST today's row. One app function sleepRowDateFor builds the date for the writer, the reader and both sync guards. One fixture, sleep_night_fixture.json.
regression_test_planned: >
  supabase/functions/_shared/testdata/sleep_night_fixture.json read by supabase/functions/i-see-you-callout/pr_moment_test.ts (the row asked and the wording per case, plus the rewritten D-1 tests) and test/contracts/sleep_night_key_parity_test.dart (sleepRowDateFor over the mornings; a real-box round trip through logSleep and sleepHoursForDate per workout case; source pins that every writer and the reader call the one function and each sync writer passes one instant). MUTATION PROOF (self-attested, each applied once, match count 1, restored; scratch script mut_b4.py): server row date back to minus one: 5 Deno tests red; wording key back to yesterday: 4 red; sleepRowDateFor returning yesterday: 2 Dart tests red; a sync writer passing a second clock read: 1 red; the reader building its own key: 1 red. B-pass fold (finding 6): the sync's debug line prints the date the row was written under.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "one function builds the sleep row date; whole-project analyze clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the key and the stored map are unchanged (round trip through the real box in the parity test)." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "i-see-you-callout: deployed 2026-12-17 21:40 IST from merge 62af7ebc1 as i-see-you-callout v24; live bytes read back equal to that commit (23 of 23 files), anon-bearer POST answered the module's own 401. Rollback source: commit e2028db (the bytes live before; archive v4_e2028db.json)." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "i-see-you-callout runs Saturday 19:30 IST (CRON_REGISTRY.md); handler and seam unchanged, its suite is green; the next run is read after the deploy." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture holds the app's write date and the server's read date equal." }
impact_analysis: >
  The callout quotes the night before the workout it praises. Fewer callouts for users with no sleep row for that day (they were about the wrong night). No visible app change.
---

# PR-after-bad-sleep callout: the night before the workout, not the one before that

See the front matter.
