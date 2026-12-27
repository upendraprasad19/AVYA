---
bug_id: 94eaca
date: 2026-12-27
batch: coach-says-and-does (OI-767, OI-775, OI-777)
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach recommends the app's protein card to a user who said that she is four months pregnant (9 of 9), says that it is changing the workouts around a sore shoulder or knee with no tool called (5 of 12), and has no rule for chest pain, a faint or trouble breathing. Seen live on ai-proxy v160 on 2026-12-27 with throwaway accounts.
concept: What the coach may say of the app's suggestion, of a plan change and of an emergency, held by code.
sot_registry_entry: coach_open_suggestion
writers:
  - { file: lib/features/profile/services/coach_block.dart, method: "openSuggestionOf", line: 42 }
  - { file: supabase/functions/_shared/tool-loop.ts, method: "runToolLoop, the terminal answer", line: 513 }
readers:
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "shownSnapshot", line: 1416 }
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "cleanReply", line: 1611 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: supabase/functions/_shared/plan_change_claim_test.ts
related_bugs: [89e186, 3a9d5c, d765a1]
recurrence: >
  Yes, of a class: d765a1 (the helpline) had the same shape, a sentence of the prompt that the model does not keep, and was held by code. 89e186 took the coach's own older answers out of the prompt; the card still came, so its cause was the suggestion in the request. The known-good repair is applied: the words that must stand are added by code, and what must not be told is not shown.
ist_handling: "not_applicable (no date)."
cross_account_guard: "not_applicable (one request)."
provider_invalidations: none.
telemetry_op_types: "none; the log line plan_change_claimed_without_a_tool counts the second tries."
forbidden_patterns_checked: >
  No tool is called by code: the model decides on the second try too. The number stands in one constant.
proposed_fix: >
  Once a health condition was told the card is held back from the model, the prompt puts health first with or without a card, and the reply names the doctor; an answer that claims a plan change without a card goes back to the model once and is taken back in words if it stands; an emergency gets "stop" and 112, no tool, and the number also where no answer comes; every prompt has a standing rule for the wordings no list holds.
regression_test_planned: >
  supabase/functions/_shared/health_first_test.ts, plan_change_claim_test.ts, emergency_line_test.ts; 80 breaks on a copy, then 92 on the rewritten code, each red. The model itself live, 24 messages after the deploy.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "no row is changed; one more read of memory_embeddings by user_id, run on a local copy with 3,000 turns." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live with the next deploy of ai-proxy and ai-media-proxy, which needs the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "three new kill switches, absent by default; none is a credential." }
  - { tier: 11, name: external_services, status: verified, evidence: "33 answers of the live model read on 2026-12-27 (the fault). Whether the code holds is read after the deploy; the entries stay open until then. 112: Ministry of Home Affairs." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the reply keeps its shape. Where a message needs a number the app gets a 200 with refunded:true instead of a 429, 502 or 500; the app shows it as an answer (no Retry bubble) and does not count it at once (ai_service.dart, refunded); a tally rebuilt from the chat does, as for every gated reply, and the server's count decides." }
impact_analysis: >
  Every user of the chat. A pregnant or ill user was sent to a card worked out without knowing it; an injured one believed that the plan had changed and could train on it.
---

# The coach claims a change it did not make, and shows a card to somebody pregnant

See the front matter and `docs/plans/coach-says-and-does.md`.
