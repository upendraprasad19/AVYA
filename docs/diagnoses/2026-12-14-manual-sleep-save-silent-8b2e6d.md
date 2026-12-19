---
bug_id: 8b2e6d
date: 2026-12-14
batch: number-field 3b (founder 2026-12-14, research on every number field; found by the field inventory)
status: fixed
tier: m_fix
blast_radius: platform
related_bugs: [3f8d1c, 9a4e2b]
recurrence: "Not a recurrence: a grep of docs/diagnoses for 'ManualSleep' / 'biometric_sync_card' / 'Log Sleep' (2026-12-14) finds nothing on this sheet. Same family as the weight sheet's silent refusal (9a4e2b): a guard with no visible reason."
symptom: |
  Profile > Health sync > Log Sleep: Save returned early with no message when the hours did not parse (`7,5` on a comma keypad), were 0 or less, or above 24; the sheet stayed open and nothing said why. Found by the number-field inventory (2026-12-14).
concept: sleep_logs
sot_registry_entry: sleep_logs
writers:
  - { file: lib/features/profile/widgets/biometric_sync_card.dart, method_or_widget: "ManualSleepSheet Save (was a silent early return)", line: 355 }
readers:
  - { file: lib/features/profile/widgets/health_sync_sheet.dart, method_or_widget: "onLogSleep -> the sleep log writer (unchanged)", line: 59 }
hive_key_prefix: not_applicable
hive_key_formula: "unchanged: the existing onLogSleep path"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/nutrition_number_fields_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: no new write path."
forbidden_patterns_checked:
  - { pattern: "a Save that returns early with no message", absent: true, scope: "lib/features/profile/widgets/biometric_sync_card.dart" }
proposed_fix: |
  The field is the shared `WardNumberInput` 2.1 (a comma reads as a dot). Save is disabled while the value is missing or outside 0 < h <= 24 (the pure `manualSleepHoursOf`), and a range line `0 to 24 hours` (the decoration's `helperText`; the `e.g. 7.5` hint shows only while empty) turns `AppColors.warn` while a typed value is invalid. The sheet class is public (`@visibleForTesting`) so it can be tested.
regression_test_planned: |
  test/contracts/nutrition_number_fields_test.dart group 'manual sleep (8b2e6d)': empty disables Save with no warning; 0 and 24.1 disable and warn; `7,5` saves 7.5 and 24 saves; the pure rule refuses '', '.', 0, 24.1, -5, 1e1, Infinity and NaN.
mutation_proof: |
  Rule 21, git archive copy: 0 allowed (red), 24.1 allowed (red), Save always enabled (red, 2 failures; the first form of this mutant did not compile and was rewritten), the warn colour off (red).
impact_analysis: |
  Client only. The sheet says why it will not save. Not verified here: a comma keypad on a phone (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "lib/features/profile/widgets/biometric_sync_card.dart; test/contracts/nutrition_number_fields_test.dart and the sheet tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "The sleep write path is unchanged." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1); no stored row is cleaned." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Manual sleep: Save silently did nothing

A bad value made Save return with no message. Save is now disabled with a visible range line that warns.
