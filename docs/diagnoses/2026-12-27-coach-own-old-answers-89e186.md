---
bug_id: 89e186
date: 2026-12-27
batch: coach-own-old-answers (OI-775)
tier: l_fix
status: fixed_in_code_deploy_pending
blast_radius: platform
symptom: >
  The coach gives an earlier answer of its own again although the question or the user's state has changed: a suggestion card to a user who said that they are pregnant, "Queued. Tap APPLY" with no tool called, an answer about forgetting to "my knee hurts". Seen live on 2026-12-27 with throwaway accounts.
concept: What of a kept chat turn the coach is shown again, OI-775.
sot_registry_entry: coach_chat_archive
writers:
  - { file: supabase/functions/ai-proxy/index.ts, method: "the embed store after a reply (User / Coach)", line: 1677 }
  - { file: supabase/functions/rolling-context/index.ts, method: "memoryText", line: 91 }
readers:
  - { file: supabase/functions/_shared/memory_retrieval.ts, method_or_widget: "retrieveRelevantMemories, userWordsOnly", line: 78 }
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "formatRetrievalBlock", line: 315 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: memory_embeddings
cloud_columns: [content, source_type]
contract_test_path: supabase/functions/_shared/memory_retrieval.test.ts
related_bugs: [3a9d5c, d765a1]
recurrence: >
  Not one of those: 3a9d5c and d765a1 changed what the coach's texts say. This is what the model is shown beside them. APK +43 obs 2 kept the apology out of the same table for the same reason, one kind of answer only.
ist_handling: "unchanged: the day of a memory is the one the row carries."
cross_account_guard: "unchanged: match_memories filters by the user."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No sentence in the prompt asks the model not to repeat itself; the words are not there. One sentence before the block says as a fact what its lines hold. No row of the table is changed or deleted.
proposed_fix: >
  Of a kept turn only the user's words are shown; the same question asked again is not. Fifteen near rows are asked for and five shown.
regression_test_planned: >
  supabase/functions/_shared/memory_retrieval.test.ts; the model itself live after the deploy.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "measured live 2026-12-27: 251 of 251 rows of kind conversation have the label of the coach exactly once, 1 is a bare answer (ok), the others of up to six words are foods, questions and orders, none has more than 185 characters of a user; the 110 of kind daily_summary have no label." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live with the next deploy of ai-proxy, which needs the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "the nightly job reads and writes the table as before." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: verified, evidence: "a new kill switch, absent = the change is on; named in SECRET_INVENTORY.md." }
  - { tier: 11, name: external_services, status: verified, evidence: "57 answers of the live model read on 2026-12-27 (the fault). Whether it is gone is read after the deploy; OI-775 stays open until then." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "request and reply keep their shape." }
impact_analysis: >
  Every user of the text chat who asks about the same thing twice. Test accounts only today.
---

# The coach gives its own older answer again

See the front matter and `docs/plans/coach-own-old-answers.md`.

## Breaks

On a copy, over `memory_retrieval.test.ts` (15 tests, green without a break; the last six with the 19 of after the code review).

| Broken | Tests red |
|---|---|
| the coach's answer stays | 8 |
| cut at the first label, not the last | 2 |
| cut at a label inside a line too | 1 |
| the same question stays | 2 |
| the same words twice | 2 |
| the older day of two equal turns | 1 |
| the later one's day always | 1 |
| a turn without words stays | 1 |
| an event of the app stays | 1 |
| Hindi signs dropped in the comparison | 1 |
| letters of Hindi dropped | 1 |
| numbers dropped in the comparison | 1 |
| capitals make two of one | 3 |
| not trimmed | 1 |
| a day's summary or a note is cut too | 2 |
| only the day's summary stays whole | 1 |
| the rule is not called | 3 |
| no more than five asked for | 1 |
| more than five shown | 1 |
| the switch does not lower the number | 1 |
| the switch is not read | 1 |
| any value of the switch counts | 1 |
| no line in the log | 1 |
| the log line with the switch on too | 1 |
| the sentence never comes | 1 |
| the sentence for whole turns too | 1 |
| the sentence for a summary too | 1 |
| the longer line never | 1 |
| ai-proxy cuts at 200 | 1 |
| ai-proxy leaves the sentence out | 1 |
| the newer day goes to the first row shown | 1 |
| a turn without an answer loses its last letter | 1 |
| only ten of the fifteen looked at | 1 |
| a row without text stops the turn | 1 |
| the line's length asks a row without text | 1 |
| more than five shown after such a row | 1 |
