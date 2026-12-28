---
bug_id: b3c95e
date: 2026-12-28
batch: coach-own-weight (OI-781)
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  "I weigh 75 kg today and my shoulder hurts when I press." on ai-proxy v166: the card for the shoulder comes, the weight is not logged, and the coach says "I need the sets/reps or a clear log to record it".
concept: Which call of logSet holds what the user weighs, and what the model reads then.
sot_registry_entry: coach_write_claim_wording
writers:
  - { file: supabase/functions/_shared/own_weight.ts, method: "isOwnWeightAsSet", line: 31 }
readers:
  - { file: supabase/functions/_shared/tool-loop.ts, method_or_widget: "runToolLoop, before a call is queued", line: 632 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "PendingLogActionsNotifier._parse, the log_weight tag", line: 1994 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: supabase/functions/_shared/own_weight_test.ts
related_bugs: [e52a07]
recurrence: >
  No. Beside e52a07 (the same check found it), another cause: there the second try was left out, here the refusal named only the missing repetitions.
ist_handling: "not_applicable (no date)."
cross_account_guard: "not_applicable (one request)."
provider_invalidations: none.
telemetry_op_types: "none new; a call stopped here is kept in tool_calls as invalid_args, also when its form was valid."
forbidden_patterns_checked: >
  No lift is offered the way to a body weight: the first version put a note behind every refused single set, "deadlifted 140 today" too (review 1, P1). Now the user's own words and their number decide. No walk, hold or named lift is stopped, and "my weight is 60 on lat pulldown" is a load (review 2). The set tool, its sentences and the bounds shared with the app are untouched.
proposed_fix: >
  When the user says what they weigh and the model hands logSet exactly that number, without a duration, a distance or a lift the message tells of, no set is queued, and the model reads that this is a body weight, which is logged with its tag.
regression_test_planned: >
  own_weight_test.ts (the words, the numbers, the whole turn); 110 breaks on a copy, each red. Whether the model follows the note is read live after the next deploy.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "ai_coach_provider.dart read: the log_weight tag makes the weight card. No app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none involved." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live is ai-proxy v166 (main 3c1dda22e) until the next go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no new one." }
  - { tier: 11, name: external_services, status: verified, evidence: "4 live answers of v166, every one read; the one with a weight called logSet, which refused it." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the reply keeps its shape; the kept tag is read by extractLogActions as one written in the answer is." }
impact_analysis: >
  Whoever tells the coach their weight beside something that needs a tool. Nothing false was said; they had to say it again.
---

# A body weight taken for a set

See the front matter and `docs/plans/coach-own-weight.md`.
