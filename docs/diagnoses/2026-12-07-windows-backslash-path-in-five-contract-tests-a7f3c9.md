---
bug_id: a7f3c9
date: 2026-12-07
batch: review-board-filings
status: fixed
blast_radius: feature
related_bugs: [2026-10-21-windows-backslash-path-in-three-contract-tests-9b1621.md, 2026-09-27-alert-threshold-test-windows-path-separator-d4a7c1.md, 2026-09-30-migration-ledger-057-forward-slash-windows-path-d4e7c2.md]
recurrence: >
  FOURTH instance of bug class 2.111, "a test compares a FileSystemEntity.path string to a
  '/'-literal". CI is Linux, so it shows only on the founder's Windows machine. The fix is the
  known-good one from the earlier instances: `.path.replaceAll(r'\', '/')` where the string is made.
symptom: >
  On Windows, merging main into a feature branch was refused by the pre-commit regression catalog:
  custom_food_unit_behavioral_test.dart expected 'lib/core/services/nutrition_write_service.dart:1'
  and got the same path with backslashes. A run of the 41 test-folder files that put `.path` into a
  string found four more test files failing the same way. All are green in CI on main.
concept: >
  Each test walks a directory, then compares `File.path` (backslashes on Windows) with a literal
  written with '/': an expected set, an allow-listed file name, an `endsWith`, or a
  `split('/').last`. The allow-lists silently stop matching, so the allowed file reports itself.
sot_registry_entry: not_applicable
sot_registry_note: >
  Test-only defect in the tests' own plumbing. There is no writer/reader pair, Hive key or cloud
  column.
writers:
  - { file: test/contracts/custom_food_unit_behavioral_test.dart, method_or_widget: "hit string built from e.path", line: 408 }
  - { file: test/contracts/custom_food_approve_guard_migration_pin_test.dart, method_or_widget: "file name taken with split('/') from f.path", line: 117 }
  - { file: test/contracts/serving_unit_parity_test.dart, method_or_widget: "endsWith skip of custom_food_rules.dart", line: 79 }
  - { file: test/contracts/signout_callers_use_outcome_test.dart, method_or_widget: "endsWith skip of sign_out_copy.dart", line: 190 }
  - { file: test/contracts/pause_travel_copy_week_removed_test.dart, method_or_widget: "_productFiles: the walked file list and its server-test filter", line: 54 }
readers:
  - { file: test/contracts/custom_food_unit_behavioral_test.dart, method_or_widget: "expect(hits.toSet(), two '/'-literals)", line: 411 }
  - { file: test/contracts/custom_food_approve_guard_migration_pin_test.dart, method_or_widget: "expect(others, isEmpty)", line: 120 }
  - { file: test/contracts/serving_unit_parity_test.dart, method_or_widget: "expect(hits, isEmpty)", line: 83 }
  - { file: test/contracts/signout_callers_use_outcome_test.dart, method_or_widget: "expect(offenders, isEmpty)", line: 196 }
  - { file: test/contracts/pause_travel_copy_week_removed_test.dart, method_or_widget: "'the sweep reads a real tree' equality checks", line: 196 }
hive_key_prefix: null
hive_key_formula: "not_applicable -- no Hive involvement."
sync_methods: not_applicable — test-only code.
restore_methods: not_applicable — nothing is restored.
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/custom_food_unit_behavioral_test.dart
ist_handling:
  - { file: test/contracts/custom_food_unit_behavioral_test.dart, line: 408, fn: "not_applicable -- a path separator, no date." }
provider_invalidations: none — no client state.
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: >
  not_applicable — only the tests' own path strings change; what each test asserts about lib/ or
  supabase/ is unchanged.
forbidden_patterns_checked: >
  Copied the repo's inline idiom rather than adding a helper. No expected literal was loosened and
  no test was skipped. A line gate for this class was measured and dropped in 9b1621; that holds.
proposed_fix: >
  Normalise each walked path with `.replaceAll(r'\', '/')` before it is compared.
regression_test_planned:
  - test/contracts/custom_food_unit_behavioral_test.dart
  - test/contracts/custom_food_approve_guard_migration_pin_test.dart
  - test/contracts/serving_unit_parity_test.dart
  - test/contracts/signout_callers_use_outcome_test.dart
  - test/contracts/pause_travel_copy_week_removed_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "Five test files normalised; 76 of 76 green on Windows." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "No Hive box." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No DDL." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No rows." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration; one test only reads supabase/migrations." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "One test only reads supabase/functions." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets_api_keys, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "None." }
impact_analysis: >
  Product impact zero; CI impact zero (Linux). On Windows it blocked every merge commit whose
  regression catalog selected the first test.
mutation_evidence: >
  Before the fix the five files failed on Windows. After it: 76 passed. Then one violation was
  planted per test (a probe file in lib/ with a third switch reader, a `weight_unit == 'ml'` read,
  a removed symbol and a sign-out notice string; a probe migration naming
  auto_approve_community_item): all five target tests went red naming the probe. Probes removed;
  `git status` showed only the five test files.
---

# a7f3c9 — Windows backslash paths in five contract tests (4th instance of the class)

The same defect as 9b1621, in tests written since. It surfaced when a merge commit on Windows ran
the regression catalog. The fix and the proof are in the front matter above.

A sixth, test/widgets/weight_trend_graph_test.dart (added on main on 2026-12-07), failed the same way when main
was merged in again; same fix inside that merge commit. A planted second LineChart( file under
lib/shared/widgets turned it red. Other Windows-only failures seen in a wider run are NOT covered by this note.
