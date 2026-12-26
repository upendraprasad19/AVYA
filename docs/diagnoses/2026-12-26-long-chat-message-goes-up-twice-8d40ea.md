---
bug_id: 8d40ea
date: 2026-12-26
batch: long-chat-found-again
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  None seen. From the code: a chat message of more than 500 characters whose cloud row carries no key of the phone is never found by its text, and the push writes a second row for it (channel in_app_orphan).
concept: The coach's chat between phone and cloud, OI-755. How the push finds the server's row of a turn by its text.
sot_registry_entry: coach_interactions
writers:
  - { file: supabase/functions/ai-proxy/index.ts, method: "the chat insert: the message whole, up to 5,000 characters (unchanged)", line: 1207 }
  - { file: lib/core/services/sync/sync_coach.dart, method: "_syncCoachInteractions: the orphan upsert (line 572) that follows a look-up without a hit", line: 382 }
readers:
  - { file: lib/core/services/sync/sync_coach.dart, method_or_widget: "_lookupCoachTurnWindowRow (step 1) and step 2 in _syncCoachInteractions, both through _coachRowsByText", line: 645 }
hive_key_prefix: coach_
hive_key_formula: "coachBox['coach_<phone ms>'], unchanged"
sync_methods: [_syncCoachInteractions]
restore_methods: []
cloud_table: ai_coach_interactions
cloud_columns: [id, user_message, created_at, client_key]
contract_test_path: test/sync/coach_late_link_test.dart
related_bugs: [b7e1f3, d4a7c9, e7a4d1]
recurrence: >
  The third fault of the same look-up: d4a7c9 gave a turn its key, b7e1f3 tied the window to the turn's own time. Both kept the cut at 500 from the first version of 2026-05, which took the length of a food entry's stored text for that of a chat message. Found by the first plan review of e7a4d1.
ist_handling: "not_applicable (instants in UTC, no date key)."
cross_account_guard: "unchanged: every look-up is filtered by the user's id, and the row level policy holds."
provider_invalidations: none.
telemetry_op_types: "unchanged (coach_turn_window_lookup_failed)."
forbidden_patterns_checked: >
  The longest address of today (500 Hindi letters, 4,500 characters) grows by about twenty signs (the pattern, the columns read with it). A text of 500 signs that the pattern must escape goes from 1,500 to 3,000 and stays below it. The requests for a text of up to 500 characters are unchanged. No half emoji in it (cutText). The pattern's signs are escaped, and what a wider pattern brings back is dropped by the comparison on the phone. No key, no stored row and no restore changes.
proposed_fix: >
  _coachRowsByText for both look-ups: eq up to 500 characters; above that like with the first 500 (coachLikePrefix), the text read with the row, the whole compared on the phone (or exactly those 500: a food entry's text is stored so), the ten oldest rows that begin so.
regression_test_planned: >
  test/sync/coach_late_link_test.dart, group "a long message": eleven tests over the stub that filters as PostgREST does. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sync_coach.dart, sync_service.dart (its import); dart analyze without an error or a warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test reads the id stamped onto the coach_<ms> row." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no row is changed; a pair that exists stays (test accounts only)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server code changes." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "the same table read with the same user filter." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the like request tried on a throwaway PostgREST 12.2 and Postgres 17 with Hindi, quotes, commas, a line break, a percent sign, an underscore, a backslash and a star: every row that begins with the text comes back." }
impact_analysis: >
  Rare: a turn without a key in the cloud and a message over 500 characters. After the fix it is stamped with its row's id and not sent again.
---

# A long chat message went up a second time

See the front matter and `docs/plans/long-chat-found-again.md`.

**Breaks. The first state, each applied alone on GitHub (`scripts/remote_mutants.sh`): 24, all caught** by the 44 tests of the four files that name the look-ups: the cut through an emoji; the signs of the pattern not escaped, or the underscore alone; no wildcard at its end; the limit of 500 one off, gone, or 5,000; every text asked as a long one; the text not read with the row, or read for a short one too; one row, or a thousand, read instead of ten; ten for a short text of step 2; the comparison on the phone left out, made by length only, or without the trim; a short text compared on the phone; another user's rows asked for; an order for step 2's short text, none for step 1, none for a long text; the newest row first; the last hit taken; step 2 looking back thirty days. The order of a long text stayed green on the first run: the test's rows stood in the right order already. Before that, three of the first fourteen had stayed green: the stub answered with every column whatever was asked for, and the other message in the test was longer. The stub now gives only the asked columns (all 541 tests that use it stay green) and the other message has the same length.

After the second plan review (a row that holds exactly the first 500 characters is kept too) the list was run again on the new code with ten breaks of the new comparison and of the stand-in server's star: 31, all caught. The third review named two more places no test held, the length of the cut and the star itself; each has a test now.
