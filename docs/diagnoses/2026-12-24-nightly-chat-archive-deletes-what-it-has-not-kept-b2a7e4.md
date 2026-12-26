---
bug_id: b2a7e4
date: 2026-12-24
batch: as6b2a-chat-archive
status: fixed
blast_radius: catastrophic
related_bugs: [a5c8e2, e7b3c5]
recurrence: "The class of a Supabase call whose {error} nobody reads (supabase-js returns it, it does not throw), here twice on the way to a delete. OI-398 (found with OI-390, 2026-10-23) named the copies; their cause is not one but two writers of the same memory, and rows that the phone sent up again until 2026-10-04."
symptom: |
  Found by reading, no user report. The nightly job that summarises old coach messages and deletes them (rolling-context) could delete messages it had not kept: a message whose memory entry failed to be written, and the newest part of a long backlog, whose text was cut before the summary read it. After a failed read it replaced the day's stored snapshot by four keys, and a fragment of 40 characters replaced a whole summary. It also stored the same message in the coach's memory again and again: 1,527 entries hold 187 different messages, so the five memories the coach is given can be two.
concept: coach_chat_archive
sot_registry_entry: coach_chat_archive
writers:
  - { file: supabase/functions/rolling-context/index.ts, method_or_widget: "archiveUser: memory_embeddings insert, user_daily_snapshots upsert, ai_coach_interactions delete", line: 266 }
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "memory_embeddings insert after a finished chat turn", line: 1666 }
readers:
  - { file: supabase/functions/rolling-context/index.ts, method_or_widget: "keptAlready", line: 229 }
  - { file: supabase/functions/_shared/memory_retrieval.ts, method_or_widget: "retrieveRelevantMemories: the five nearest go into the coach's prompt", line: 86 }
hive_key_prefix: none
hive_key_formula: none
sync_methods: []
restore_methods: []
cloud_table: memory_embeddings
cloud_columns: [user_id, content, source_type, metadata, created_at]
contract_test_path: supabase/functions/rolling-context/archive_user_test.ts
ist_handling: ["the snapshot's day is the IST day, as before (getTodayIST)"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Every query is scoped to one user_id; the same words of another user do not count as kept (tested)."
forbidden_patterns_checked:
  - { pattern: "a delete of ai_coach_interactions rows that are not in memory_embeddings", absent: true, scope: "supabase/functions/rolling-context/index.ts" }
proposed_fix: |
  One function per user (archiveUser): it takes the oldest turns that fit the summary's limit whole, writes each into the memory once (it reads what is there, by turn id and by text) and counts it as kept only after the insert succeeded, refuses a summary under 200 characters (a full batch still moves on: its turns are in the memory), stops when the day's row cannot be read or written, and deletes only what is kept. The run's cron_call_log row says what went wrong, by kind.
regression_test_planned: |
  supabase/functions/rolling-context/archive_user_test.ts: 25 cases of the always-on night (and 9 of the dark part) through a fake client that keeps real rows, embedding and model faked. The request to the model equals the one recorded from the old source.
mutation_proof: |
  Rule 21: 36 mutants of the new code, each applied once and restored, all red; 15 more of what the code reviews changed, 13 red, two that only change how a failed read is worded in the log.
impact_analysis: |
  Every part keeps rows where the old job deleted them; nothing new is deleted. A user whose summary is refused every night costs one model call a night and is counted in the log row. A turn whose reply was the hard-coded apology is deleted unkept, its question with it, as before. Fewer embeddings than before, one more read per user. Nobody was eligible on 2026-12-24 (the fullest user has 48 of the 50 messages).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: not_applicable, evidence: "No app change; the app restores fitness_summary as before." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Not involved." }
  - { tier: 3, name: "Postgres schema", status: verified, evidence: "live_structure.sql: memory_embeddings has content, metadata, created_at; its index is on user_id and created_at." }
  - { tier: 4, name: "Postgres data", status: verified, evidence: "Read 2026-12-24: 1,527 archived memories, 187 texts, 60 of them also live copies; 14 summaries, two of 40 and 54 characters; longest turn 4,238 characters." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: fixed_in_this_batch, evidence: "Live since 2026-12-24 16:37 IST, v32 from 2491064, verify_jwt false as before, on the founder's go. First night 2026-12-25 02:30 IST: status success, no error_summary, nobody at 50 messages. OI-398 stays open for the clean-up of the old copies." }
  - { tier: 7, name: "Cron jobs", status: verified, evidence: "Schedule and auth unchanged; the run's cron_call_log row gains an error_summary on trouble." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Service role, scoped by user_id." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "None new." }
  - { tier: 11, name: "External services", status: verified, evidence: "Same model, prompt, limits and retry; the request is pinned byte for byte but for the random marker." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "fitness_summary keeps its place and its shape." }
---

# The nightly job deleted chat messages it had not kept

Once a user has 50 coach messages, a nightly job summarises all but the newest ten and deletes them. It did not check that a message had really been kept before it deleted it, and it kept many messages several times.

Now a message goes only when the coach's memory holds it (or its reply was the hard-coded apology), and it stands there once, under the day it was said. What could not be kept stays and is tried again.
