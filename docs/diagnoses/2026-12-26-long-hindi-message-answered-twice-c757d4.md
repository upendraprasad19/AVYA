---
bug_id: c757d4
date: 2026-12-26
batch: names-counted-as-seen (OI-757)
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  None reported. From the code: a coach message of very many Hindi letters (the limit lies between 1,900 and 3,700), sent twice within 75 seconds, is answered twice and counts twice against the day's messages.
concept: The coach's repeat check, OI-757. ai-proxy looks for a row of the same words before it answers.
sot_registry_entry: coach_pending_guard
writers:
  - { file: supabase/functions/ai-proxy/index.ts, method: "the chat reservation: the message whole, model_used pending", line: 1198 }
readers:
  - { file: supabase/functions/_shared/chat_dedup.ts, method_or_widget: "recentRowOfMessage, asked by ai-proxy before the reservation", line: 134 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: ai_coach_interactions
cloud_columns: [user_message, created_at, channel, model_used, ai_response, tokens_used]
contract_test_path: supabase/functions/_shared/chat_dedup_test.ts
related_bugs: [8d40ea, d7c41e, e5c9d2]
recurrence: >
  The same class as 8d40ea (OI-755) on the phone's side: the text of a chat message inside the address of a request. d7c41e (scale 2c) widened the window of this check and kept its question.
ist_handling: "not_applicable (instants in UTC)."
cross_account_guard: "the read is filtered by the user's id, as before; a test holds another user's row against it."
provider_invalidations: none.
telemetry_op_types: "none; one line in the function's log when the read is refused (the error's code, never its text)."
forbidden_patterns_checked: >
  No text of a person in the address or in the log. No new switch: DISABLE_CHAT_PENDING_GUARD keeps its meaning. No change of what follows a hit or a miss.
proposed_fix: >
  recentRowOfMessage reads the user's chat rows of the window (50 at most, more than a day has) and compares the words in the function.
regression_test_planned: >
  supabase/functions/_shared/chat_dedup_test.ts, five tests "same words" over the real client and the stand-in server. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "the same table and columns as before, user_message added to the list of what is read." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no row is changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live with the next deploy of ai-proxy, which needs the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "the function reads with its own key, filtered by the user's id." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret changes." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the phone's answers to 503 in_progress and to a replay are unchanged." }
impact_analysis: >
  A very long message in Hindi or another script outside Latin, sent twice (a tap, or the phone's own second try after a dropped answer): it is answered and counted once, like any other.
---

# A very long Hindi message sent twice was answered twice

See the front matter and `docs/plans/names-counted-as-seen.md`, part B.

**Breaks, each applied alone in a copy, checked to have applied, and put back: 19, all caught** by the 21 tests of `chat_dedup_test.ts`: no user, no channel, no window, a window that leaves out its first instant or begins now; the oldest row first; one row read, or no more than a day's messages; the words not compared, or compared without the blanks around them, or asked for in the address again; the words or the tokens not read; the error's text in the log; every channel but one let in; another word for an error without a code (these two stayed green at first; the first plan review found them); a shorter message or other capitals taken for the same words, an empty code printed as it is (found by the second). One more stayed green: the early return after a refused read. Without data there is no row anyway, so the return is gone.
