---
bug_id: d7c41e
date: 2026-12-23
batch: scale2c-coach-deadline (scale and cost hardening, phase 2c)
status: fixed
blast_radius: platform
related_bugs: [d9a3b5, a5c8e2]
recurrence: "Same class as d9a3b5 (OI-505 fix 4: a Retry of a finished turn reserved a second row): a repeat of ONE turn is treated as a new ask. That fix covered the Retry button, which marks its request; the phone's automatic re-send after a gateway error carries no mark. The Hermes 2026-09-26 L29-F3 fix covered a FAILED first run and left a pending one as 'process'."
symptom: |
  Found by reading, not reported: when a gateway answers 502/503/504 while the coach's first run is still working, the app sends the message again by itself, the server runs it a second time and takes a second message from the day's allowance (free 7, PRO 20). How often this happened is not measured: ai_coach_interactions does not record why a request came.
concept: coach_pending_guard
sot_registry_entry: coach_pending_guard
writers:
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "chat reservation: inserts the row model_used='pending', which spends a unit (trg_chat_app_rate_limit)", line: 1198 }
readers:
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "the same-words query and its verdict", line: 1129 }
  - { file: supabase/functions/_shared/chat_dedup.ts, method_or_widget: "recentRowVerdict (new); dedupDecision said 'process' for a pending row", line: 104 }
hive_key_prefix: none
hive_key_formula: none
sync_methods: []
restore_methods: []
cloud_table: ai_coach_interactions
cloud_columns: [user_id, channel, user_message, ai_response, model_used, tokens_used, created_at]
contract_test_path: supabase/functions/_shared/chat_dedup_test.ts
ist_handling: ["none: ages in milliseconds between two UTC instants"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "The query is scoped to the authenticated user_id, as before."
forbidden_patterns_checked:
  - { pattern: "a repeat recognised by client_key without the Retry mark (the app reuses a key for the same words within 60 s, so a second 'yes' would get the first one's answer)", absent: true, scope: "supabase/functions/ai-proxy/index.ts" }
proposed_fix: |
  The existing same-words query looks back 75 s instead of 30. A pending row in that window answers 503 in_progress, the answer the Retry button already gets and every installed app already words ("still working on your last message"); no reservation, no model call. A finished or failed row counts for 30 s, as before. Past 75 s a pending row is a dead run and the message is processed. Switch: secret DISABLE_CHAT_PENDING_GUARD=true.
regression_test_planned: |
  supabase/functions/_shared/chat_dedup_test.ts: the ages of pending, finished and failed rows, the switch, and the wiring in ai-proxy (serve() at module scope: source order, plus the live smoke after the deploy).
mutation_proof: |
  Rule 21: six mutants of this fix, each applied and restored, each reddened 1 or 2 tests: the window back to 30 s, a finished row counting for 75 s, the pending check gone, a too old row kept, a keyed Retry refused, and (with the turn's limit) the start of the clock. The unreadable-time check proved redundant and was removed.
impact_analysis: |
  A user who sends the same words twice while the first is being answered gets "still working" instead of a second answer. A row that stays pending because its closing write failed blocks the same words for 75 s. The keyed Retry path runs first and is unchanged (its own window is 150 s). NOT closed: a turn that took over 30 s and had finished when the phone re-sent it, and two sends within about 2.5 s of each other, still take two messages (see the plan's risks).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: verified, evidence: "Unchanged. supabase_service.dart retryColdStart stops on an answer of our own handler (isHandlerAnswered; the direct HTTP fallback of ai_service.dart sends once more after 12 s and gets the same answer); ai_coach_provider.dart words in_progress." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Not involved." }
  - { tier: 3, name: "Postgres schema", status: verified, evidence: "live_structure.sql: idx_ai_coach_user_channel_created covers the query; created_at exists." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "No data change." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: fixed_in_this_batch, evidence: "ai-proxy v152, deployed 2026-12-23 17:07 IST from c01e57dcf (plan section 6)." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Service-role query, scoped by user_id." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: verified, evidence: "Two optional switches, unset; listed in SECRET_INVENTORY.md." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "One Gemini turn fewer per case." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The body {error: in_progress, deduplicated: true} with 503 is the one the keyed Retry has sent since OI-505." }
---

# The app's own re-send of a coach message spent a second message

The server recognises a repeated message by its words, but only when the first run has finished. While it was still working, the repeat was a new message: a second unit and a second model run.
Now a message that is still being answered gets "still working on it", and Retry returns the stored answer free of charge.
