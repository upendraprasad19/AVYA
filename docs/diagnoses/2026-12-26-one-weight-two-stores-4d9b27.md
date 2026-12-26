---
bug_id: 4d9b27
date: 2026-12-26
batch: one-weight-two-stores
tier: l_fix
status: fixed
blast_radius: account
symptom: >
  After a weight change in Edit Profile the Home chart and the Reports keep the older weigh-in; after a weigh-in imported from the phone's health app the profile, the targets and the coach keep the older weight; and one scale reading is stored as a new weigh-in every day for a week (OI-713).
concept: The newest weigh-in and the profile's weight are one fact.
sot_registry_entry: weight_logs
writers:
  - { file: lib/core/services/health_write_service.dart, method: "HealthWriteService.logWeight", line: 229 }
  - { file: lib/core/services/imported_weigh_in.dart, method: "ImportedWeighIns._store", line: 85 }
  - { file: lib/features/profile/services/weigh_in_profile_write.dart, method: "writeWeighInToProfile", line: 19 }
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method: "_save", line: 2219 }
readers:
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "WeightHistoryNotifier.build", line: 658 }
  - { file: lib/features/profile/services/goal_forecast.dart, method_or_widget: "forecastWeightKg", line: 127 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "the snapshot's current_weight_kg", line: 162 }
hive_key_prefix: "healthBox weight_, userBox profile"
hive_key_formula: "weight_${istDateStr(measuredAt)}"
sync_methods: [syncWeightNow, syncProfileNow]
restore_methods: [_restoreWeightLogs]
cloud_table: weight_logs
cloud_columns: [date, weight_kg]
contract_test_path: test/contracts/imported_weigh_in_behavioral_test.dart
related_bugs: [5d2a7e, 3c8e1f]
recurrence: >
  The import under today's date is the class of 5d2a7e (a reading of the phone filed under the wrong day); the wait for the restore is the lesson of 3c8e1f and of OI-744. The two stores: none in the index.
ist_handling: "istDateStr of the moment of measuring; a day after today is refused."
cross_account_guard: "writeWeighInToProfile writes only while the owner read before the first wait is the open account (patchProfileWith stillOwner)."
provider_invalidations: "Edit Profile: weightHistoryProvider, todayWeightLoggedProvider. The import (ImportedWeighIns.onStored, lib/app.dart): both, and the profile-derived surfaces."
telemetry_op_types: "weigh_in_target_refresh (unchanged), profile_surface_invalidate_health_import, imported_weigh_in"
forbidden_patterns_checked: >
  No second copy of the profile patch: it moved out of WeightLogNotifier into one function both writers call. The import pushes nothing before the restore of its start is over (OI-563: the splash decides first whether a session may open); its profile patch pushes the whole profile, so it waits for the user's own logs.
proposed_fix: >
  Edit Profile logs a changed weight as today's weigh-in; the import waits for the user's own logs, stores a reading under its own day and hands the newest one to the profile.
regression_test_planned: >
  test/contracts/imported_weigh_in_behavioral_test.dart, test/profile/imported_weigh_in_shown_test.dart, test/profile/edit_profile_target_impact_test.dart, test/contracts/hive_key_contracts_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "imported_weigh_in.dart, weigh_in_profile_write.dart, health_sync_service.dart, imported_weigh_in_shown.dart, home_provider.dart, app.dart, edit_profile_screen.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the tests import into real boxes and save the real Edit Profile screen." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "weight_logs is unique on user_id, date; no change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "old rows stay as they are; every account is a test account." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "Health Connect is read as before; the moment of a reading is its dateTo." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the row's shape and key are unchanged; the push sends every weight_ row by its own date." }
impact_analysis: >
  A weight typed in Edit Profile appears on the Home chart as today's. A scale connected to the phone's health app moves the profile's weight, and past the 2 kg band the targets, as a weigh-in typed in the app does. A reading is one weigh-in, on its own day.
---

# One weight in two stores

See the front matter and `docs/plans/one-weight-two-stores.md`.

## Breaks

Run on a copy of this tree after the first plan review; the unbroken copy has 26 green tests. All 20 reddened.

| Broken | Tests red |
|---|---|
| today instead of the day measured | 7 |
| the UTC day of measuring | 1 |
| does not wait for the own logs | 2 |
| does not hear the restore end | 1 |
| does not hear the restore give up | 1 |
| profile under a later weigh-in | 1 |
| a typed weigh-in is overruled | 1 |
| onlyWhile not asked | 2 |
| taken day overwritten | 3 |
| no guard for a missing profile | 1 |
| tomorrow allowed | 1 |
| a profile failure hides the weigh-in (the rule changed after the code review, below) | 1 |
| screens not told | 4 |
| badges not counted | 1 |
| oldest reading | 1 |
| charts not read again | 1 |
| targets not said | 1 |
| Edit Profile never logs | 1 |
| Edit Profile always logs | 1 |
| Edit Profile writes an untouched weight | 1 |

After the second plan review, nine more (19 green tests in the two import files without a break):

| Broken | Tests red |
|---|---|
| the profile write does not ask whose it is | 1 |
| a waiting reading goes to the next account | 1 |
| nothing is pushed | 1 |
| the health sync keeps its reading | 1 |
| the sentence has no screen | 1 |
| the first waiting reading wins | 1 |
| a later reading of the day is dropped | 1 |
| the same reading is stored again | 1 |
| seven days back | 1 |

After the code review, eleven more (34 green tests in three files without a break):

| Broken | Tests red |
|---|---|
| a row whose profile write failed is not taken back | 1 |
| the earlier reading of that day is not put back | 1 |
| a weigh-in typed meanwhile is taken back too | 1 |
| the screens are told after a failure | 1 |
| a waiting reading is kept for a later sign-in | 1 |
| the read starts a day earlier | 1 |
| the read does not use that start | 1 |
| targets that stay are called updated | 1 |
| Edit Profile: the chart is not read again | 1 |
| Edit Profile: the day is not read again | 1 |
| Edit Profile: the profile before the weigh-in | 1 |
