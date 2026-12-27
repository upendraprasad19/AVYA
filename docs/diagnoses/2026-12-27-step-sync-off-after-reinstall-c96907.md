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
  - { file: lib/features/profile/providers/profile_provider.dart, method: "BiometricNotifier.toggleSync", line: 870 }
  - { file: lib/core/services/health_sync_service.dart, method: "_syncToHiveLocked", line: 331 }
readers:
  - { file: lib/core/services/health_sync_service.dart, method_or_widget: "isEnabled (the splash reads the phone only when it is true)", line: 452 }
  - { file: lib/features/home/widgets/today_workout_card.dart, method_or_widget: "stepsTileNote", line: 885 }
  - { file: lib/features/home/widgets/health_reconnect_slot.dart, method_or_widget: "HealthReconnectSlot._check", line: 81 }
hive_key_prefix: "health_sync_enabled (configBox); health_reconnect_asked, health_sync_turned_off_by (migrationBox); step_ (healthBox)"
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
cross_account_guard: "both marks hold the account they are for; the owner is asked again after the wait for the phone; the rows looked at are of the open account's own box."
provider_invalidations: "biometricProvider and todayStepsProvider after a read that wrote something."
telemetry_op_types: "health_sync_read_again, health_sync_is_available (non-fatal reports)."
forbidden_patterns_checked: >
  The permission window opens only after a tap (4c1e7a): requestPermissions has one caller, toggleSync. A read at the start or on a return looks at what is allowed and never asks.
proposed_fix: >
  Home's row says CONNECT while the sync is off. For an account that had step counts from a phone in the last 30 days the sync comes on again by itself where the
  phone still allows it (after a sign-out), else the sheet comes up once. The phone is read again on each return to the app and when the sheet opens. A read never
  lowers the day's count. The sheet says what to do when the phone refuses.
regression_test_planned: >
  health_sync_lapsed_test, health_reconnect_slot_test, biometric_sync_card_test, health_sync_read_again_test, biometric_provider_behavioral_test,
  today_workout_card_macro_column_test, health_sync_sheet_open_test.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the seven test files above; the breaks below." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "two new device keys, health_reconnect_asked and health_sync_turned_off_by, in the box a sign-out leaves alone; the switch keeps its meaning (null: nobody touched it since the sign-in)." }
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

On a copy, over the seven test files of the change (62 tests, green without a break). 51 breaks, each found. One more reddens nothing and changes nothing: without
the early return after a quiet resume the switch is on already, so the sheet stays away by its own rule.

| Broken | Tests red |
|---|---|
| thirty-one days | 1 |
| typed steps count | 1 |
| another kind of row counts | 1 |
| no minute between | 1 |
| a read is not remembered | 1 |
| refusal turns it on | 1 |
| typed weight shown | 1 |
| eight days of weight | 1 |
| not the newest weight | 1 |
| in a browser | 1 |
| the usual words after an install | 6 |
| SYNCED turns off at once | 2 |
| KEEP IT ON turns off | 2 |
| refusal says nothing | 1 |
| missing says refused | 1 |
| old refusal stays | 1 |
| steps not refreshed | 1 |
| switch of the phone not asked | 2 |
| an off by the user not asked | 2 |
| reads while off | 3 |
| always says something came | 2 |
| a start opens the window | 2 |
| the switch stays on without a permission | 1 |
| no answer turns the switch off | 2 |
| steps and weight asked together | 2 |
| steps read without their permission | 1 |
| weight read without its permission | 1 |
| a lower count stored | 3 |
| 0 stored over a count | 2 |
| no end to a count that never comes | 1 |
| a clock set back stops it | 1 |
| the read's time not kept | 2 |
| yesterday's read shown | 1 |
| the day of the weight not named | 1 |
| off not kept | 2 |
| a new on keeps the off | 1 |
| another account's off removed | 1 |
| on again though refused | 7 |
| on again for another account | 1 |
| asked every time | 2 |
| asked once per phone | 1 |
| the mark goes with a sign-out | 2 |
| behind another tab | 1 |
| under a page of the app | 1 |
| under a window | 1 |
| signed out | 1 |
| no restore trigger | 1 |
| a return does not read | 1 |
| not when Home comes to the front | 6 |
| the sheet does not read | 1 |
| no thousands mark | 2 |
