---
bug_id: c38a0f
date: 2026-12-30
batch: web-check-screens
status: fixed
blast_radius: account
symptom: |
  The weekly report's RPE box always read N/A.
concept: weekly_report_workout_summary
sot_registry_entry: not_applicable
writers:
  - { file: supabase/functions/weekly-report/index.ts, method_or_widget: "avgRpe", line: 366 }
readers:
  - { file: lib/features/profile/screens/reports_screen.dart, method_or_widget: "workout summary", line: 880 }
hive_key_prefix: none
hive_key_formula: "none (display only)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/web_check_screens_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "display of the signed-in user's own rows"
forbidden_patterns_checked:
  - { pattern: "a second copy of the rule", absent: true }
proposed_fix: |
  Remove the box. Recording effort is parked (OI-298).
regression_test_planned: |
  test/profile/reports_screen_large_text_test.dart expects no RPE.
mutation_proof: |
  Putting the item back turns it red.
impact_analysis: |
  The app no longer reads avg_rpe; the server still sends it.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "nothing stored changes" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no contract touched" }
recurrence: "Not a recurrence."
related_bugs: []
---

# c38a0f - The report showed an effort figure nobody records

The app never writes workout_logs.rpe.
