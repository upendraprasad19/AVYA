---
bug_id: c3e593
date: 2026-12-17
batch: coach-one-rule-b3
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach's manual told the model that meal scans and cart checks share ONE daily budget, free 4 a day combined, PRO 20 a day combined. The app shows and stops at a split: 3 meal scans and 1 cart check a day free, 10 and 10 for PRO. A free user told they had 4 scans was stopped by the app after the third.
concept: Rule 25 (coach and app use one rule), OI-593. The manual stated the server's combined counter instead of the allowances the app shows.
sot_registry_entry: none
writers:
  - { file: supabase/functions/_shared/ai_limits.ts, method: "FREE_SCAN_MEAL_DAILY, PRO_SCAN_MEAL_DAILY, FREE_CART_AUDITOR_DAILY, PRO_CART_AUDITOR_DAILY (new; the app's four allowances)", line: 36 }
  - { file: lib/core/constants/app_constants.dart, method: "freeScanMealPerDay, proScanMealPerDay, freeCartAuditorPerDay, proCartAuditorPerDay (the app's rule; unchanged)", line: 95 }
readers:
  - { file: supabase/functions/_shared/captain_manual.ts, method_or_widget: "PARITY_MANUAL_NEW.voice: Meal scans: free 3/day, PRO 10/day. Cart Auditor checks: free 1/day, PRO 10/day (numbers interpolated); the template line reads only that entry", line: 192 }
  - { file: lib/features/profile/screens/profile/subscription_section.dart, method_or_widget: "the Profile usage rows (Meal Scans, Cart Auditor) the user sees", line: 225 }
hive_key_prefix: none
hive_key_formula: "not applicable"
sync_methods: [none]
restore_methods: [none]
cloud_table: usage_counters
cloud_columns: [quota_key]
contract_test_path: test/contracts/ai_message_limit_parity_test.dart
related_bugs: [c7f4d1, e2b7d4]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a second copy of an app rule on the server. Not a recurrence of one earlier bug (docs/diagnoses/INDEX.md searched 2026-12-17). Known-good fix: one port or one text source, held to the app by a fixture or a parity test both sides read.
ist_handling: not_applicable (no date).
cross_account_guard: not_applicable (pure rule or prompt text; no per-user write path changes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The existing voice pair was EDITED, not a second pair added (withParityManualOff is split(new).join(old): new must occur once in the ON manual and old never), so the pair count stays 17 and the OFF manual is byte-identical: the frozen captain_prompt_chat_pre_3d_v.json and parity_texts_pre_3d_iii.json stay green unedited. The server's enforcement is unchanged: one combined counter (free 4, PRO 20), which is exactly the sum of each tier's pair, so the new sentence never overstates what the server allows. Founder choice: asked in chat 2026-12-17 (state the app's split, recommended); built as recommended; one sentence to change if answered otherwise.
proposed_fix: >
  Four constants in ai_limits.ts equal to the app's; the manual line interpolates them; the limits test repointed; the reviewed ON golden re-captured.
regression_test_planned: >
  test/contracts/ai_message_limit_parity_test.dart: the four TS constants equal the four AppConstants, each tier's pair sums to the vision cap, and the manual holds the interpolated line. supabase/functions/_shared/captain_manual_limits_test.ts: the ON manual holds the line with the numbers and no combined or ONE daily budget. MUTATION PROOF (self-attested, applied once, match count 1, restored): FREE_SCAN_MEAL_DAILY 3 to 4: the Dart parity test red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code change; the Dart test reads AppConstants." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no Hive read or write changes." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 16:01 IST from the merge commit 71ba3feb7 (PR #548): ai-proxy v142, ai-media-proxy v47, proactive-coach-promotion v28, evaluate-rank-promotions v36, weekly-report v58 (every function whose bundle holds a changed file); the live files equal the merge commit file for file (decoded multipart body) and each function answers its own 401 to an anon bearer. Rollback point: the previous live version of each, found equal to a known commit before the deploy." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job reads this." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the manual's numbers are the app's constants by a test that reads both files." }
impact_analysis: >
  The coach quotes the scan and cart allowances the user sees in the app. Enforcement unchanged.
---

# Coach scan and cart allowance: the app's split, not the combined counter

See the front matter.
