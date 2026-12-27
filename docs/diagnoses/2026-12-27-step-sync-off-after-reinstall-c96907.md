---
bug_id: c96907
date: 2026-12-27
batch: steps-reconnect (OI-776)
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  After a new install no steps, no sleep and no weight come from the phone. Home shows "0/10k" as if nobody had walked, and nothing says that the sync is off.
  The founder's last count was of 16 December; the app was installed anew by 21 December; found on 27 December.
concept: The health sync's switch and permission across installs, OI-776.
sot_registry_entry: biometric_sync_state
writers:
  - { file: lib/features/profile/providers/profile_provider.dart, method: "BiometricNotifier.toggleSync", line: 849 }
  - { file: lib/core/services/health_sync_service.dart, method: "_syncToHiveLocked", line: 311 }
readers:
  - { file: lib/core/services/health_sync_service.dart, method_or_widget: "isEnabled (the splash reads the phone only when it is true)", line: 430 }
  - { file: lib/features/home/widgets/today_workout_card.dart, method_or_widget: "stepsTileNote", line: 885 }
  - { file: lib/features/home/widgets/health_reconnect_slot.dart, method_or_widget: "HealthReconnectSlot._check", line: 53 }
hive_key_prefix: "health_sync_enabled, health_reconnect_asked (configBox); step_ (healthBox)"
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/widgets/health_reconnect_slot_test.dart
related_bugs: [5d2a7e, 3c8e1f, 4c1e7a, 9a5c3f]
recurrence: >
  Not one. 5d2a7e and 3c8e1f are about counts that are too low while the sync is on; 9a5c3f is about an open sheet that did not rebuild.
ist_handling: "the thirty days and the week of weights are IST day keys."
cross_account_guard: "the asked mark holds the account it was asked for; the rows looked at are of the open account's own box."
provider_invalidations: "biometricProvider and todayStepsProvider after a read that wrote something."
telemetry_op_types: "health_sync_read_again, health_sync_is_available (non-fatal reports)."
forbidden_patterns_checked: >
  The permission window opens only after a tap (4c1e7a): the read on a return to the app looks at what is granted and never asks.
proposed_fix: >
  Home's row says CONNECT while the sync is off; the sheet comes up by itself once after a new install for an account that had step counts from a phone in the last
  30 days; the phone is read again on each return to the app and when the sheet opens; the sheet says what to do when the phone refuses.
regression_test_planned: >
  health_sync_lapsed_test, health_reconnect_slot_test, biometric_sync_card_test, health_sync_read_again_test, biometric_provider_behavioral_test,
  today_workout_card_macro_column_test, health_sync_sheet_open_test.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the seven test files above; the breaks below." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "one new device key, health_reconnect_asked; the switch keeps its meaning (null: nobody touched it here)." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read on 2026-12-27: the founder's last step row is of 2026-12-16, none after the new install until the sync was connected by hand." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no function." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "Android's documentation: the permissions of Health Connect go with an uninstall; Android 14 and later count steps on the phone only while some app holds the permission." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "the rows and their upload are as before." }
impact_analysis: >
  Everybody who installs the app again or changes the phone. The days between are lost: no app held the permission, so the phone did not count.
---

# The step sync is off after a new install

See the front matter and `docs/plans/steps-reconnect.md`.

## Breaks

On a copy, over seven test files of the change (49 tests, green without a break; the last five with Home's own).

| Broken | Tests red |
|---|---|
| switch of the phone not asked | 2 |
| thirty-one days | 1 |
| typed steps count | 1 |
| another kind of row counts | 1 |
| reads while off | 3 |
| asks with a window | 1 |
| no minute between | 2 |
| a read is not remembered | 2 |
| always says something came | 2 |
| a start never asks | 3 |
| refusal turns it on | 1 |
| typed time shown | 1 |
| typed weight shown | 1 |
| eight days of weight | 1 |
| not the newest weight | 1 |
| asked every time | 1 |
| asked once per phone | 1 |
| over another window | 1 |
| in a browser | 1 |
| signed out | 1 |
| no restore trigger | 1 |
| no return trigger | 1 |
| no first frame | 2 |
| the usual words after an install | 4 |
| SYNCED turns off at once | 2 |
| KEEP IT ON turns off | 2 |
| refusal says nothing | 1 |
| missing says refused | 1 |
| old refusal stays | 1 |
| no thousands mark | 1 |
| steps not refreshed | 1 |
| CONNECT also while on | 1 |
| CONNECT over steps that came another way | 1 |
| CONNECT in a browser | 1 |
| Home without the note | 1 |
| Home without the slot | 1 |
