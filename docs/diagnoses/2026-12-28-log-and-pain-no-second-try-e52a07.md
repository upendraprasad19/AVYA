---
bug_id: e52a07
date: 2026-12-28
batch: coach-v165-records (OI-780)
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  "I drank 500 ml of water and my knee is sore." on ai-proxy v165: the water is logged, no card comes for the knee, and the coach says "I have modified your upcoming workouts ... tap APPLY to save them".
concept: Whether an answer that claims a change without a card is sent back to the model once more.
sot_registry_entry: coach_write_claim_wording
writers:
  - { file: supabase/functions/_shared/tool-loop.ts, method: "runToolLoop, the second try", line: 535 }
readers:
  - { file: supabase/functions/_shared/tool-loop.ts, method_or_widget: "runToolLoop, the text it returns (withLogsOf)", line: 926 }
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "extractLogActions of the loop's text", line: 1608 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: supabase/functions/_shared/plan_change_claim_test.ts
related_bugs: [c18d3f, 5e81c4, 94eaca]
recurrence: >
  Of the claimed change without a card, 94eaca and 5e81c4. The second try they brought left out every answer with a log's tag, because the log would have been lost with it. c18d3f made the tags survive and left the exception standing.
ist_handling: "not_applicable (no date)."
cross_account_guard: "not_applicable (one request)."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  An answer that sends for help is still never sent back. No sentence of the model is cut out.
proposed_fix: >
  The exception goes. The answer with the log is kept beside, so its tag stands under the last answer whatever that one says, and the request says that the log is kept.
regression_test_planned: >
  supabase/functions/_shared/plan_change_claim_test.ts, the live answer; 10 breaks on a copy, each red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "ai_coach_provider.dart read: a tag of water makes a card whatever text stands before it, and the plan\'s card comes from the intents. No app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none involved." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live is ai-proxy v165 (main 6a0259b43) until the next go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no new one." }
  - { tier: 11, name: external_services, status: verified, evidence: "8 live answers of v165, every one read; the function\'s log of the missed one shows one request to the model, so no second try." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the reply keeps its shape; the kept tag is read by extractLogActions as one written in the answer is." }
impact_analysis: >
  Whoever tells the coach of a drink, a weight, sleep or a meal and of a pain or a wish for the plan in one message. The code's line stood under the false sentence, so nobody was left with it alone. Test accounts only.
---

# A log beside a pain takes the coach's second try away

See the front matter and `docs/plans/coach-log-and-pain.md`.
