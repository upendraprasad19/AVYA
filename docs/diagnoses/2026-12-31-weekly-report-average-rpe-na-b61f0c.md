---
bug_id: b61f0c
date: 2026-12-31
batch: web-check-fixes
status: fixed
blast_radius: account
symptom: |
  The written weekly report was handed "Average RPE: N/A" and could write about it, although the app asks nobody how hard a workout was.
concept: weekly_report_data
sot_registry_entry: weekly_report_data
writers:
  - { file: supabase/functions/weekly-report/index.ts, method_or_widget: "avgRpe", line: 366 }
readers:
  - { file: supabase/functions/weekly-report/week_facts.ts, method_or_widget: "weekWorkoutLines", line: 91 }
hive_key_prefix: exlog_
hive_key_formula: "exlog_<date>_<name hash>"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: supabase/functions/weekly-report/week_facts_test.ts
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a second copy of the rule", absent: true }
proposed_fix: |
  No number, no line. The response keeps its key for older apps.
regression_test_planned: |
  supabase/functions/weekly-report/week_facts_test.ts
mutation_proof: |
  The line put back for N/A: 1 test red.
impact_analysis: |
  A user with a stored effort number still gets the line.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: not_applicable, evidence: "targeted tests and analyze" }
  - { tier: 6, name: "Edge Function code vs deploy", status: fixed_in_this_batch, evidence: "deno tests; the deploy waits for the founder yes" }
  - { tier: 12, name: "Client -> server contract", status: verified, evidence: "payload and response keys unchanged" }
recurrence: "Not a recurrence."
related_bugs: []
---

# b61f0c
