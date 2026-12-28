---
bug_id: c9e4d1
date: 2026-12-28
batch: second-device
status: fixed
blast_radius: platform
symptom: >-
  Weight logged on the phone, the web app opened the same day: Home's Weight
  button is grey while the weight trend shows today's figure (founder, OI-784).
concept: weight_entries
sot_registry_entry: weight_entries
writers:
  - { file: lib/core/services/sync_service.dart, method: "_pullWeightLogs (writes weight_<date>, tells no provider)", line: 3540 }
readers:
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "TodayWeightLoggedNotifier.build (read once)", line: 973 }
hive_key_prefix: "weight_ (healthBox)"
hive_key_formula: "weight_<istdate>, unchanged"
sync_methods: []
restore_methods:
  - _pullWeightLogs
cloud_table: weight_logs
cloud_columns: [date, weight_kg, created_at]
contract_test_path: test/contracts/home_weight_button_follows_the_pull_behavioral_test.dart
ist_handling: ["istDateStr of the key, unchanged"]
provider_invalidations: [todayWeightLoggedProvider]
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: true  # the provider's own guard for the signed-out window, unchanged
forbidden_patterns_checked:
  - { pattern: "Hive\\.box\\(", absent: true }
proposed_fix: >-
  The provider listens to its key in the box, whoever writes it.
regression_test_planned:
  - test/contracts/home_weight_button_follows_the_pull_behavioral_test.dart
related_bugs: []
recurrence: |
  Not one of this button. The class (a write from the cloud that no provider hears
  of) is known; the others wait for a signal of the restore, which the launch pull
  does not give.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "home_provider.dart TodayWeightLoggedNotifier" }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the real pull writes the real box in the new test" }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none" }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none" }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none" }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none" }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none" }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none" }
  - { tier: 9, name: storage_buckets, status: not_applicable, evidence: "none" }
  - { tier: 10, name: secrets_api_keys, status: not_applicable, evidence: "none" }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none" }
  - { tier: 12, name: client_server_contract, status: verified, evidence: "stub server, pull, box, provider: false, then true" }
impact_analysis: >-
  Home's Weight button, and the profile's edit screen that reads the same
  provider.
---

# Home's Weight button after the launch pull

`docs/plans/second-device.md`, section 3.

## Mutation proof (CLAUDE.md 4.4 rule 21)
2 breaks in a copy of the tree (the provider no longer re-reads on a write to its key; the listener stays when the provider goes): both red.
