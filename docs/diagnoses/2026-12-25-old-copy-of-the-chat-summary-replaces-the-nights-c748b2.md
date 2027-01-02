---
bug_id: c748b2
date: 2026-12-25
batch: coach-memory-loose-ends
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  None seen. From the code: an app build of before 2026-09-21 sends its own, older copy of the nightly chat summary with the day's snapshot, and it replaces the one the night wrote. Since the summary carries on, the next night starts from the old copy. In the other direction the phone takes over a summary dated in the future, which hides every later one.
concept: The day's snapshot row and who owns its keys, OI-748. fitness_summary has one writer, the night.
sot_registry_entry: daily_snapshot_server_key_preservation
writers:
  - { file: supabase/functions/rolling-context/index.ts, method: "archiveUser: the owner of fitness_summary and the three keys beside it", line: 440 }
  - { file: supabase/functions/daily-snapshot/index.ts, method: "handler: merged the four keys in from any app that sent them", line: 734 }
readers:
  - { file: supabase/functions/rolling-context/summary_carry.ts, method_or_widget: "readSummarySoFar: the newest up to its own day that says something", line: 37 }
  - { file: lib/core/services/sync_service.dart, method_or_widget: "_syncFitnessSummary: took the newest one of any day, a blank one too", line: 3431 }
hive_key_prefix: fitness_summary
hive_key_formula: "coachBox 'fitness_summary' (unchanged)"
sync_methods: [_syncFitnessSummary]
restore_methods: []
cloud_table: user_daily_snapshots
cloud_columns: [snapshot_json, snapshot_date]
contract_test_path: test/sync/fitness_summary_pull_test.dart
related_bugs: [d8a2f6, b2a7e4]
recurrence: >
  Recurrence of a class: a writer that puts its lagging copy over a key another writer owns (d8a2f6, morning alert against the snapshot). The known-good fix there took the key out of what the app sends (sync_service.dart); an older build does not have it, so the same is done on the server, where every build passes.
ist_handling: "the phone's query is limited by istTodayStr(), the night's by its own IST day."
cross_account_guard: "the query stays filtered by the user's id; the merge is the caller's own row, as before. The phone asks ownerChangedSince once more before it stores the answer: until now a summary that arrived after a switch of accounts went into the other account's box."
provider_invalidations: none.
telemetry_op_types: sync_fitness_summary (unchanged, on a failed read).
forbidden_patterns_checked: >
  The keys are taken out in a function of their own and not inside mergeSnapshotJson, which rolling-context uses for its own write: there it would drop the night's summary. The path behind DISABLE_SNAPSHOT_MERGE_SAFE_UPSERT stays word for word. A read of the day's row that failed was treated as "no row" (d8a2f6): the push then replaced the row, the night's summary with it, whose messages are deleted by then. It ends the request with the error a failed write gives; the app sends the whole snapshot again with its next change.
proposed_fix: >
  withoutNightKeys (_shared/snapshot_merge.ts) takes fitness_summary, fitness_summary_updated_at, messages_summarized and messages_kept out of what an app sends, before the merge in daily-snapshot. _syncFitnessSummary asks as the night does: up to today's IST day, five rows, and of those the first whose summary is a text that says something.
regression_test_planned: >
  supabase/functions/_shared/snapshot_merge_test.ts (each of the four keys, and the night's own write through the same merge), daily-snapshot/index_test.ts (the wiring), test/sync/fitness_summary_pull_test.dart (the query the phone sends; a row of tomorrow, a blank one, a number; nine days without a summary). Breaks: see below.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "one query of _syncFitnessSummary." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "coachBox fitness_summary keeps its key and its one writer; the box is written only for a text that says something, as before." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "snapshot_date is a date and snapshot_json a jsonb (backups/live_schema_columns.json); nothing changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no stored row is corrected: no old build is known to have written after v32 went live." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "code only; daily-snapshot keeps its live version until its own deploy, which needs the founder's go (OI-748 stays open until then)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no job changes for this one." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "a user can write their own row (coach-one-rule and the plan of 663 say so); what they write reaches nobody else." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the app of today sends none of the four keys (sync_service.dart, snapshot.remove); the phone and the night now ask for the summary by the same three conditions." }
impact_analysis: >
  Only test phones can hold a build that old today; it matters from the first store release on. For everybody else nothing changes.
---

# An old copy of the chat summary could replace the one the night wrote

See the front matter and `docs/plans/coach-memory-loose-ends.md`.

**Breaks, each applied alone in a copy, checked to have applied, and put back.** Server, 4, all caught: a key left out of the list at either end, the filter turned round, the push merged as it came. App, 7: without the day, without `neq.`, one row for five, every row taken in turn, a text of spaces, anything that is not null: all caught. Without `not.is.null`: nothing red and nothing different, because in SQL a missing value passes `neq.` neither; it stands there because the night's query has it.
After the code review and the Hermes pass 5 more, all caught: the push merged with the keys, the keys kept where there is no row, a failed read that goes on; in the app, no question about the owner, and fifty rows for five.
