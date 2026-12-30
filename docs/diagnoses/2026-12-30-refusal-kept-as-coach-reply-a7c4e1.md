---
bug_id: a7c4e1
date: 2026-12-30
batch: free-ai-screens
tier: m_fix
status: fixed
blast_radius: platform
symptom: >
  Found by a plan review, not reported. (1) A refusal the server words as an answer (`model_used` "gated" or "paywall": a daily limit with the help lines, a photo that needs PRO) is read back from the cloud as a normal turn, so the coach's history hands it to the model as its own earlier words. (2) Under a photo that was refused the chat asks whether to keep the photo, as if it had been looked at.
concept: coach_chat_history_replay
sot_registry_entry: coach_chat_history_replay
writers:
  - { file: supabase/functions/ai-media-proxy/index.ts, method: "the refusals of handleRequest and checkFreeImageQuota", line: 346 }
  - { file: lib/core/services/sync/sync_coach.dart, method: "_restoreCoachInteractions / _syncCoachInteractions", line: 296 }
readers:
  - { file: lib/features/ai_coach/repositories/coach_interaction_repository.dart, method_or_widget: "recentHistoryExchanges", line: 443 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "ChatHistoryNotifier.build, _sendWithMediaKeyed", line: 322 }
hive_key_prefix: "coachBox coach_<ms>"
hive_key_formula: "coach_<ms>.had_hard_failure, .model_used"
sync_methods: [_syncCoachInteractions]
restore_methods: [_restoreCoachInteractions]
cloud_table: ai_coach_interactions
cloud_columns: [model_used, ai_response]
contract_test_path: test/contracts/free_ai_screens_behavioral_test.dart
related_bugs: [a1c6b9, a2c9e5, f4a7c2]
recurrence: >
  The class of a1c6b9: text that is not the model's comes back from the cloud without its flag (the table has no column for it) and is replayed. That fix knew the two apologies and the marker "failed"; the refusals were not on its list.
ist_handling: none
cross_account_guard: "unchanged."
provider_invalidations: none
telemetry_op_types: none
forbidden_patterns_checked: >
  The answer's text is not matched: the model's name decides (isRefusedAnswer).
proposed_fix: >
  isRefusedAnswer(modelUsed). isRestoredHardFailureRow says yes to it; mediaAnalysisComplete is false for it, live and after a rebuild. isCompleteCloudCoachRow is unchanged for these rows: which of two copies wins is as before.
regression_test_planned: >
  test/contracts/free_ai_screens_behavioral_test.dart, test/sync/coach_client_key_push_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sync_coach.dart, ai_coach_provider.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the tests write and restore real rows and read the history and the bubble back." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "ai_coach_interactions has no column for a failure (backups/live_schema_columns.json)." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "nothing is rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "the fix needs none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "client only; the names are those the live functions send." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "every model_used the two chats send without a model is gated or paywall (grep of both index.ts)." }
impact_analysis: >
  Rare today (a restore after a refusal). When the free AI ends, every ended user who writes once and later buys PRO would have had "the coach is part of PRO now" in the coach's own memory.
---

# A refusal was kept as the coach's own reply

See the front matter and `docs/plans/2026-12-30-free-ai-screens.md`.

## Break

Each part taken out once, each time one test red: the refusal in `isRestoredHardFailureRow`, the word `paywall`, the
condition of the live photo turn, the condition after a rebuild, and the exception in `isCompleteCloudCoachRow`.

The code review found one more reader: after a restore such a row, which has lost `mode` and `refunded`, counted as a
message of the day (`getTodayUserMessageCount`). It asks `isRefusedAnswer` too; taken out once, one test red.
