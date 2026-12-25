---
bug_id: c754a9
date: 2026-12-26
batch: weekly-report-line-by-code
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  A PRO user's weekly report says "Protein intake trending down" and "Stabilize protein intake at 100g" out of the average of the 7 days before, and leaves the earlier sessions out. The headline's date is sometimes another day or month.
concept: The weekly report beside the 7 days before (AS6b-3), OI-754.
sot_registry_entry: none (the text of the report has no entry; its numbers have theirs)
writers:
  - { file: supabase/functions/weekly-report/index.ts, method: "the handler; until this fix both earlier numbers stood in the model's data with a sentence that asks it not to judge them; now own_lines.ts writes them after the answer", line: 608 }
readers:
  - { file: lib/features/profile/screens/reports_screen.dart, method_or_widget: "the report screen draws summary as it was stored", line: 743 }
hive_key_prefix: not_applicable (the stored report is not changed in shape)
hive_key_formula: "not_applicable"
sync_methods: []
restore_methods: []
cloud_table: ai_coach_interactions
cloud_columns: [ai_response]
contract_test_path: supabase/functions/weekly-report/own_lines_test.ts
related_bugs: [9d2c7f, 5e8b3a]
recurrence: >
  The class "a model is asked to say exact words, and words them itself" (9d2c7f, 5e8b3a): what must be exact is written by the code.
ist_handling: "the headline's date and the line's dates are IST days of the one clock reading the report's window is made from; before, the headline read the clock a second time."
cross_account_guard: "unchanged: every read is filtered by the caller's id."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No user text reaches the new line (two counts and one average); no new read, no new call to the model; the lines are added before the row is stored, so the app, the stored copy and a reload show the same.
proposed_fix: >
  The model is told nothing about the 7 days before. withOwnLines (own_lines.ts) puts the code's headline above the finished text and the line about the 7 days before under it. Rejected: a sharper sentence, a search for the right place or date inside the model's text, and a search for forbidden words with a second call.
regression_test_planned: >
  own_lines_test.ts: the headline, the line and its dates, the model's text unchanged between them; week_before_test.ts: the prompt holds nothing about the earlier week. 48 breaks in a copy, all caught.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "reports_screen.dart (743) draws the text as it is; no app code is changed." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the cached report keeps its shape." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no table is touched." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "ai_coach_interactions.ai_response holds the same fields; older reports stay as they were written." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "code only; v66 stays live until its own deploy with the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "the report is asked for by the user." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "one call to Gemini as before, with a shorter prompt." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the answer's fields are unchanged; summary holds a line more or less." }
impact_analysis: >
  PRO users with two weeks of data whose earlier week was better, since 2026-12-25 23:31 IST; every account is a test account.
---

# The weekly report compared two weeks it was asked not to compare

See the front matter and `docs/plans/weekly-report-line-by-code.md`. Found by reading four live reports of test accounts after the deploy: the numbers were right in all of them, and one put them into words that our rule forbids.
