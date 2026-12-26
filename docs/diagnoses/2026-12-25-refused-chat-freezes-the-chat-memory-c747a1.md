---
bug_id: c747a1
date: 2026-12-25
batch: coach-memory-loose-ends
tier: l_fix
status: fixed
blast_radius: catastrophic
symptom: >
  None seen. From the code: when the model refuses to read the oldest stretch of a user's chat, the nightly summary asks for the same stretch every night, that user's chat memory stands still for good, and every night an alert says "Gemini exhausted all attempts", which sends the reader to the quota.
concept: The nightly chat memory (AS6b-2a, AS6b-2b), OI-747. What a night does with an answer that is a decision about the content.
sot_registry_entry: coach_chat_archive
writers:
  - { file: supabase/functions/rolling-context/index.ts, method: "archiveUser: the only writer of the summary and the only one that deletes chat rows after it", line: 269 }
  - { file: supabase/functions/_shared/gemini.ts, method: "geminiChat: told a refusal of the content from an outage for the last attempt only (deterministicFailure)", line: 478 }
readers:
  - { file: supabase/functions/rolling-context/index.ts, method_or_widget: "summarizeMessages: read content, lastError and attemptStatuses, and nothing about a refusal", line: 195 }
  - { file: supabase/functions/rolling-context/index.ts, method_or_widget: "handler: the end of the run is success or failed, and error_summary holds the counts", line: 705 }
hive_key_prefix: not_applicable (server only)
hive_key_formula: "not_applicable (server only)"
sync_methods: []
restore_methods: []
cloud_table: ai_coach_interactions
cloud_columns: [user_message, ai_response, created_at]
contract_test_path: supabase/functions/rolling-context/archive_user_test.ts
related_bugs: [b2a7e4, b6e3a8]
recurrence: >
  Not a recurrence of a fixed bug. The archive was rewritten with b2a7e4 (it deleted what it had not kept) and the alert came with b6e3a8; neither looked at the reason of a missing answer, which _shared/gemini.ts has told apart since the empty-reply work.
ist_handling: not_applicable (no date key changes).
cross_account_guard: "every read and delete stays filtered by the user's id; the order of the users changes nothing in it."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No new rule about what may be deleted: only turns that stand in memory_embeddings go, as for a text the night refuses. No secret, no new query, no message text in a log line or in error_summary.
proposed_fix: >
  geminiChat gets the field refusedByAll: every attempt of the last pass refused the content, by a named reason (a block for OTHER is none). The field it had, deterministicFailure, is the last attempt's alone and is set too when the first model is busy and the second one refuses; giving up a batch on that would delete chat because of load. summarizeMessages says which of three it was: a text, "blocked" (refusedByAll) or "none". A refusal raises no exhaustion alert, has a state of its own (answer_blocked, counted in error_summary) and is treated as a refused text is: the stored summary stays, and on a full batch the kept turns go. A night in which the database refused something for every user (a read, the store, a delete) ends as failed, as in the other jobs with a list of users. The users are done with the longest chat first, in a function of its own (archiveAll).
regression_test_planned: >
  supabase/functions/rolling-context/archive_user_test.ts over a database of the test's own: refused on a full batch, on one that is all there is, with an embedding that failed, one model busy beside one that refuses, an outage with its alert, isFailedNight for every state, and archiveAll (the order, one user's throw). _shared/gemini_chat_block_seen_test.ts runs the real geminiChat over a stubbed network. Breaks: see below.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "server only." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "server only." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "no column and no constraint is touched; the state is a word inside error_summary." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read live 2026-12-25: 53 accounts have a coach chat, 2 have 50 messages or more, the longest 73; this job has never written the exhaustion alert." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "code only; rolling-context v32 stays live until its own deploy, which needs the founder's go (OI-747 names it)." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "read live 2026-12-25: the last four nights of rolling-context ended with success and no error_summary; schedule unchanged. alert_cron_failures turns a failed row into an alert, which is what a night refused for everybody is." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "service role, no policy changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: verified, evidence: "Google's documentation, 2026-12-25: the filters that can be set are off by default for Gemini 2.5 and later, core harms are always blocked; the function sends no safety settings." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the row the phone reads (snapshot_json.fitness_summary) is unchanged: after a refusal it is the last one that was stored." }
impact_analysis: >
  Rare by F3 of the plan, and for whoever it meets it was for good. What a refused full batch said is in no summary; its messages stay findable in memory_embeddings.
---

# A chat the model refuses froze that user's chat memory

See the front matter and `docs/plans/coach-memory-loose-ends.md`.

**Breaks, each applied alone in a copy, checked to have applied, and put back.** 32 for this bug, all caught by the 117 tests of the touched folders and files: the refusal not asked for, asked for by the wrong field, taken for an outage and the other way round; the batch given up always, never, or after an outage; the state's name; each fault of a failed night, the empty night, `some` for `every`; the order turned round or gone; one user's throw not counted or thrown on; the alert's source and its attempts; in `gemini.ts` the flag that forgets an attempt, that the last attempt decides, each branch without it, the reasons one too few and one too many.
After the code review and the Hermes pass 10 more, all caught: a block for `OTHER` that refuses, no block that does, one reason left out, a block that is asked again; a refused delete that is fine, that fails the night for one user, embeddings counted too; equal chats turned round, the list sorted in place; a night with nobody to do called a failure.
