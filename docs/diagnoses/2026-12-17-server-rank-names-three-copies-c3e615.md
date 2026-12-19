---
bug_id: c3e615
date: 2026-12-17
batch: coach-one-rule-b3
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The promotion message (proactive-coach-promotion) and the rank ceremony (evaluate-rank-promotions) each printed a rank's name from their own hand-typed list of the 11 names, beside the ladder's own list. Nothing held the three equal to each other or to the names the app shows; they were equal on the day this was filed.
concept: Rule 25 (coach and app use one rule), OI-615. Three server copies of the rank display names.
sot_registry_entry: server_rank_rules
writers:
  - { file: supabase/functions/_shared/rank_engine.ts, method: "rankDisplayName(code): the ladder entry's displayName, the code itself when unknown (new, the ONE server reader of a rank's name)", line: 140 }
  - { file: lib/core/services/rank_ladder_data.dart, method: "kRankLadder displayName (the app's names; unchanged)", line: 76 }
readers:
  - { file: supabase/functions/proactive-coach-promotion/congrats.ts, method_or_widget: "composeCongrats: rankLabel = rankDisplayName(rankCode) (was the local RANK_LABELS map, deleted)", line: 57 }
  - { file: supabase/functions/_shared/ceremony_text.ts, method_or_widget: "rankDisplayFor returns rankDisplayName(code) (was the local RANK_DISPLAY map, deleted); read by evaluate-rank-promotions, the captain manual and getPromotionStatus", line: 41 }
hive_key_prefix: none
hive_key_formula: "not applicable"
sync_methods: [none]
restore_methods: [none]
cloud_table: rank_promotions
cloud_columns: [rank_code]
contract_test_path: test/contracts/server_rank_rules_parity_test.dart
related_bugs: [4b1e7d, 4b2b9e, c2e605]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a second copy of an app rule on the server. Not a recurrence of one earlier bug (docs/diagnoses/INDEX.md searched 2026-12-17). Known-good fix: one port or one text source, held to the app by a fixture or a parity test both sides read.
ist_handling: not_applicable (no date).
cross_account_guard: not_applicable (pure rule or prompt text; no per-user write path changes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  rank_engine.ts imports nothing, so ceremony_text.ts and congrats.ts importing it makes no cycle. An unknown code still reads as the code itself in both callers (index_test.ts ZZZ and the new ceremony test). The forms of address (RANK_ADDRESS) are a different list and stay in ceremony_text.ts. The source test that pinned five code-to-label pairs inside congrats.ts is repointed: no local map, the import and the call present, the five pairs asserted through the fixture.
proposed_fix: >
  One function rankDisplayName in _shared/rank_engine.ts over the ladder; both hand copies deleted and their readers call it. rank_ladder_fixture.json gains display_name per rung.
regression_test_planned: >
  supabase/functions/_shared/testdata/rank_ladder_fixture.json (display_name) read by supabase/functions/_shared/rank_rules_test.ts (rankDisplayName per rung), supabase/functions/_shared/ceremony_text_test.ts (rankDisplayFor per rung, unknown code) and test/contracts/server_rank_rules_parity_test.dart (kRankLadder displayName per rung); test/contracts/proactive_coach_promotion_test.dart (no local map). MUTATION PROOF (self-attested, applied once, match count 1, restored): one displayName changed in rank_engine.ts (Leading Seaman to Leading Sailor): the Deno run of rank_rules_test.ts, ceremony_text_test.ts and proactive-coach-promotion/ went red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code change; the Dart parity test reads the app ladder's displayName against the fixture." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no Hive read or write changes." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 16:01 IST from the merge commit 71ba3feb7 (PR #548): ai-proxy v142, ai-media-proxy v47, proactive-coach-promotion v28, evaluate-rank-promotions v36, weekly-report v58 (every function whose bundle holds a changed file); the live files equal the merge commit file for file (decoded multipart body) and each function answers its own 401 to an anon bearer. Rollback point: the previous live version of each, found equal to a known commit before the deploy." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "evaluate-rank-promotions keeps its handler and seam; only the name lookup moved. Its suite is green (evaluate-rank-promotions/index_test.ts)." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture holds the app's names and the server's reader equal." }
impact_analysis: >
  No visible change today (the three lists were equal). From now on a rank renamed in the app's ladder and its port cannot leave an old name in a push or a ceremony.
---

# Server rank names: one list, read by one function

See the front matter.
