---
bug_id: c18d3f
date: 2026-12-27
batch: coach-pain-gets-its-card (OI-767, OI-777)
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  "my knee hurts" and "my shoulder hurts now" on ai-proxy v163 (live for seven minutes): the card that changes the workouts in 1 of 6 answers, 112 named for a knee in 3 of 4, "a doctor must see you before the next session". And "I drank 500 ml of water and my knee is sore" gets the plan's card and loses the water.
concept: Which of the coach's standing texts a message about a pain gets, and what of a turn with a tool's call is kept.
sot_registry_entry: coach_write_claim_wording
writers:
  - { file: supabase/functions/_shared/emergency_line.ts, method: "emergencyAddendumFor", line: 154 }
  - { file: supabase/functions/_shared/tool-loop.ts, method: "runToolLoop, the text it returns", line: 920 }
readers:
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "the last part of the system prompt; extractLogActions of the loop's text", line: 1506 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "PendingLogActionsNotifier._parse", line: 1994 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: supabase/functions/_shared/emergency_line_test.ts
related_bugs: [5e81c4, 94eaca]
recurrence: >
  Yes, of 5e81c4: 112 for a sore knee was seen on v161 and answered there with a sentence in the rule ("everyday complaints are none"). It did not hold, as the sentences of 844165 and 94eaca did not. The known-good repair of 94eaca is applied: what the code can tell, the code decides, and the model is given the text for that case only. Measured before the deploy this time.
ist_handling: "not_applicable (no date)."
cross_account_guard: "not_applicable (one request)."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  A message on the list of emergencies never gets a training text (tested with a joint beside it); the injury text names no number and every one of the three names a doctor.
proposed_fix: >
  The code sorts a message about a pain into an injury for the plan, what training does to everybody, or neither; each has a text of its own, and only "neither" gets the standing emergency rule. The tag of a log that the model wrote beside a tool's call is put under the answer.
regression_test_planned: >
  supabase/functions/_shared/emergency_line_test.ts and plan_change_claim_test.ts; 53 breaks on a copy, each red. The model itself: 22 answers through the function's own code before the deploy (plan, section 4).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "ai_coach_provider.dart read: a tag of water, weight, sleep or a measurement makes a card whatever text stands before it. No app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none involved." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live is ai-proxy v164 (v160's code) and ai-media-proxy v56 until the next go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no new one." }
  - { tier: 11, name: external_services, status: verified, evidence: "18 live answers of v163 and 22 of the model through the function's own code on this machine, every one read." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the reply keeps its shape; the kept tag is read by extractLogActions as one written in the answer is." }
impact_analysis: >
  PRO users who tell the coach of a sore joint: no card, and an alarm. Everybody who tells of a drink and a pain in one message: the drink is lost. Seven minutes live for the first; the second is older. Test accounts only.
---

# A sore knee treated as an emergency

See the front matter and `docs/plans/coach-pain-gets-its-card.md`.
