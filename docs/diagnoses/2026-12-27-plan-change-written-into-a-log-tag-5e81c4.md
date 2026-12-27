---
bug_id: 5e81c4
date: 2026-12-27
batch: coach-rules-live (OI-767, OI-775, OI-777)
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  "I am adjusting your plan for the next 7 days. Review the changes below and confirm." with no card and no change, in three of five answers to a PRO user about a sore knee or shoulder, on ai-proxy v161, whose check should have caught it. And 112 for a chest sore from bench, for being out of breath after a run and for one sore knee.
concept: What counts as a card of the coach's answer, and what is no emergency.
sot_registry_entry: coach_write_claim_wording
writers:
  - { file: supabase/functions/_shared/tool-loop.ts, method: "runToolLoop, the terminal answer", line: 521 }
  - { file: supabase/functions/ai-proxy/index.ts, method: "extractLogActions", line: 261 }
readers:
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "PendingLogActionsNotifier._parse", line: 1994 }
  - { file: supabase/functions/_shared/plan_change_claim.ts, method_or_widget: "claimsPlanChange", line: 147 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: supabase/functions/_shared/plan_change_claim_test.ts
related_bugs: [94eaca, 89e186]
recurrence: >
  Yes, of 94eaca, whose own exemption let it through: every answer with a log tag passed, on the belief that a tag has a card. The app makes a card of six tags only. The same shape as the sore throat that silenced a chest pain in that batch: an exemption wider than the thing it exempts. The known-good repair is applied: the exemption is bound to the six tags, and a test compares them with the app's code.
ist_handling: "not_applicable (no date)."
cross_account_guard: "not_applicable (one request)."
provider_invalidations: none.
telemetry_op_types: "none; the log line plan_change_claimed_without_a_tool now says named=<tool or none>."
forbidden_patterns_checked: >
  A call is forced only when the model wrote it out itself and this user has the tool, never in the message after an emergency of the list, and never in place of an answer that names 112; its card still waits for APPLY.
proposed_fix: >
  A tag is a card only when the app knows it; an answer that writes a plan tool's call out instead of making it goes back with that call forced; what still claims a change keeps its words and gets the line; the photo chat gets the line too; the standing emergency rule says what is none and that doubt counts as one.
regression_test_planned: >
  supabase/functions/_shared/plan_change_claim_test.ts and emergency_line_test.ts; 71 breaks on a copy, each red. The model itself live, 18 messages after the deploy.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "ai_coach_provider.dart read: six actions make a card, any other returns null. No app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "the rows of the test accounts read before they were deleted: tool_calls held legacy_log_actions for two of the answers, null for the third, whose own words are all that is left of it." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live is v162, which is v160's code, until the next go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no new one." }
  - { tier: 11, name: external_services, status: verified, evidence: "24 answers of the live model read; the forced call is the one the meal card uses since OI-650." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the reply keeps its shape; beside a claim a tag that the app would drop is taken out; any other such tag goes as before and the app drops it." }
impact_analysis: >
  PRO users who tell the coach of an injury: they believe that the plan spares the joint and train on it. Ten minutes live, no user but the test accounts wrote in them.
---

# A plan change written into a log tag, taken for a card

See the front matter and `docs/plans/coach-rules-live.md`.
