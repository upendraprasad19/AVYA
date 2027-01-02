---
bug_id: e27b64
date: 2026-12-27
batch: summary-taken-back (OI-764)
tier: l_fix
status: fixed_in_code_deploy_pending
blast_radius: catastrophic
symptom: >
  The nightly chat summary still points at a fact the user took back ("clarification regarding their knee"). Seen live on 2026-12-26 with throwaway accounts.
concept: What the nightly summary's prompt says about facts taken back, OI-764.
sot_registry_entry: coach_chat_archive
writers:
  - { file: supabase/functions/rolling-context/summary_carry.ts, method: "carryInstruction", line: 60 }
readers:
  - { file: supabase/functions/rolling-context/index.ts, method_or_widget: "buildSummaryRequest", line: 133 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: user_daily_snapshots
cloud_columns: [snapshot_json]
contract_test_path: supabase/functions/rolling-context/archive_user_test.ts
related_bugs: [b2a7e4, c747a1]
recurrence: >
  No entry of the index names a trace of a fact taken back. The prompt was written for the injury that must stay; what must go had half a sentence.
ist_handling: "not touched: the dates in the prompt are IST as before."
cross_account_guard: "not touched: one user's chat, one user's summary."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No code cuts words out of the model's answer: a word list would take out an injury that stays.
proposed_fix: >
  One line in the prompt, beside the other one on what to leave out.
regression_test_planned: >
  archive_user_test.ts (the line, the whole request), summary_model_test.ts with 35 cases for the real model.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no row is changed by hand; a stored summary is written anew when its user has 50 messages again." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live with the next deploy of rolling-context, which needs the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "the job and its time stay." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "32 summaries of the live model read on 2026-12-26, with the version before: the fault stands in them. Whether the model obeys the new line is not known until the runs of the plan's section 5." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "the summary is a text as before." }
impact_analysis: >
  Users with 50 chat messages or more. No user but test accounts exists before the store launch.
---

# The summary and what was taken back

See the front matter and `docs/plans/summary-taken-back.md`.

## Breaks

On a copy, over the four test files of `rolling-context` (52 tests, green without a break).

| Broken | Tests red |
|---|---|
| the line on what is taken back left out | 2 |
| it names the earlier summary always, or never | 2 each |
| illnesses, their medicines and a pregnancy out of the health line | 2 |
| "says it was a mistake" is a way out again | 3 |
| a corrected detail has no sentence | 2 |
| the health line is not named at the end of the new line | 2 |
| "Keep a fact the user corrected" gone | 2 |
