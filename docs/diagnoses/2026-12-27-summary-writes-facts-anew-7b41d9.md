---
bug_id: 7b41d9
date: 2026-12-27
batch: summary-health-list (OI-764)
tier: l_fix
status: fixed_in_code_deploy_pending
blast_radius: catastrophic
symptom: >
  The nightly chat summary invents a health fact, or brings an old one back. Measured on 2026-12-27 with made-up chats on the live model: a note "clarification regarding their knee" in the earlier summary became "knee pain (Nov 2026)" in 4 of 4 with the instruction that is live (v35) and with v38; "now that the knee injury has healed" became "knee injury (Nov 2026)" in 3 of 3 with v38. Wordings that stopped the first lost a true injury when the chat held a general "no injuries" (9 of 9).
concept: Which health facts the nightly summary holds, OI-764.
sot_registry_entry: coach_chat_archive
writers:
  - { file: supabase/functions/rolling-context/health_facts.ts, method: "factsAfter", line: 106 }
  - { file: supabase/functions/rolling-context/index.ts, method: "archiveUser, store", line: 476 }
readers:
  - { file: supabase/functions/rolling-context/summary_carry.ts, method_or_widget: "readSummarySoFar", line: 34 }
  - { file: lib/core/services/sync_service.dart, method_or_widget: "_syncFitnessSummary (fitness_summary alone, as before)", line: 3443 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: user_daily_snapshots
cloud_columns: [snapshot_json]
contract_test_path: supabase/functions/rolling-context/archive_user_test.ts
related_bugs: [844165, e27b64, b2a7e4, c747a1]
recurrence: >
  Yes, of 844165 and e27b64: three wordings of one instruction in a row, each of which moved the fault. The two causes that were read into it before (the words "drop such a note", then the example and the name of the line) were measured one by one and are none: the fault stays without each. The cause is that one free text, written anew every night, carries facts that must not change.
ist_handling: "the month of a fact without a date is the IST month of the newest turn (istDateStr); the dates in the prompt are IST as before."
cross_account_guard: "not touched: one user's chat, one user's summary."
provider_invalidations: none.
telemetry_op_types: "no client event; cron_call_log counts health_unread, health_blocked and health_guessed."
forbidden_patterns_checked: >
  No health fact is made from an earlier summary: the request that decides on them does not hold one, and a test says so. No list of words ends a fact: they write in three languages. One list only keeps an allergy that the user does not name.
proposed_fix: >
  The health facts are a list of their own in the row of the day. A request that holds that list and the new turns says what is new, changed or over at the end of them; code applies it and writes the first line. A second request writes the rest.
regression_test_planned: >
  health_facts_test.ts and archive_user_test.ts, 129 breaks on a copy, each red; 52 cases for the real model (testdata/health_cases.json); what it answered is in the plan, section 4.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "14 stored summaries on 2026-12-27, all of test accounts, none with the invented line; none has a list, so each starts with an empty one." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live with the next deploy of rolling-context, which needs the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "the job and its time stay." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "173 answers of the live model on 2026-12-27 (plan, section 2). The new requests: plan, section 4." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the phone reads fitness_summary, a text as before; no app sends the two new keys, and the day's merge keeps what a push does not name; NIGHT_KEYS holds them for an app that would." }
impact_analysis: >
  Users with 50 chat messages or more. No user but test accounts exists before the store launch.
---

# A text written anew every night carries facts that must not change

See the front matter and `docs/plans/summary-health-list.md`.
