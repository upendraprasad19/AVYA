---
bug_id: c3e591
date: 2026-12-17
batch: coach-one-rule-b3
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  A user who told the coach they drank a bottle of water got 750 ml logged, while the app's own BOTTLE button logs 500 ml. The coach's tag instructions (both the chat and the photo proxy) typed their own list of sizes; the app's sizes were typed again in the Home water sheet, the hydration card and the provider's increment.
concept: Rule 25 (coach and app use one rule), OI-591. A typed server copy of the app's named water sizes, with a different value.
sot_registry_entry: water_target
writers:
  - { file: lib/core/constants/water_sizes.dart, method: "kWaterQuickSizes (new): the app's ONE table of named sizes (small glass 150, glass 250, bottle 500, large 750)", line: 31 }
  - { file: supabase/functions/_shared/water_sizes.ts, method: "WATER_QUICK_SIZES (the port) and waterSizesLine() (the prompt line built from it)", line: 18 }
readers:
  - { file: supabase/functions/_shared/write_claim_prompt.ts, method_or_widget: "icbfLogInstructions / mediaIcbfLogInstructions: with opts.waterSizes the old typed line is replaced by waterSizesLine()", line: 142 }
  - { file: lib/features/home/widgets/water_quick_sheet.dart, method_or_widget: "the four quick-add buttons, built from kWaterQuickSizes (were four typed literals)", line: 188 }
  - { file: lib/features/nutrition/widgets/hydration_card.dart, method_or_widget: "the +250 / +500 buttons read the glass and bottle entries", line: 124 }
hive_key_prefix: water_
hive_key_formula: "unchanged (HealthWriteService water rows)"
sync_methods: [none]
restore_methods: [none]
cloud_table: water_logs
cloud_columns: [amount_ml]
contract_test_path: test/contracts/water_sizes_parity_test.dart
related_bugs: [90a784, b3f7a1, 3f8d1c]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a second copy of an app rule on the server. Not a recurrence of one earlier bug (docs/diagnoses/INDEX.md searched 2026-12-17). Known-good fix: one port or one text source, held to the app by a fixture or a parity test both sides read.
ist_handling: not_applicable (no date).
cross_account_guard: not_applicable (pure rule or prompt text; no per-user write path changes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The two frozen goldens (icbf_blocks_pre_write_claim.json, icbf_blocks_pre_meal_items.json) pin the old line and are untouched: the new line is an opt-in (opts.waterSizes, undefined = today's bytes, the mealItems / workoutAsk pattern), so every golden assertion is unchanged. Production passes the parity text switch: ai-proxy through chatLeadParts({parityTextRules: parityTextOn}), ai-media-proxy reads isParityTextRulesDisabled() once per request; both call sites are source-pinned (chat_suffix_test.ts, coach_write_claim_wiring_test.dart, water_sizes_test.ts). So the app's sizes are live by default and DISABLE_COACH_PARITY_TEXT_RULES=true restores the old line. The hydration card's stepper (375 ml, one cell of its 8-cell grid) is not a named size and is unchanged. cup (the model's word for a glass, the same 250) and litre (a unit) are in the line and are not buttons of the app; stated in the port's comment.
proposed_fix: >
  One Dart table read by the three app surfaces; one TS port that builds the prompt line; a fixture both sides read.
regression_test_planned: >
  supabase/functions/_shared/testdata/water_sizes_fixture.json read by supabase/functions/_shared/water_sizes_test.ts (the port equals it; the line; both builders with and without the option, every flag combination; chatLeadParts; both production call sites) and test/contracts/water_sizes_parity_test.dart (kWaterQuickSizes equals it; the port's table text equals it; no typed size left in the sheet, the card or the provider; the pumped Home water sheet shows one button per entry). MUTATION PROOF (self-attested, each applied once, match count 1, restored): bottle 500 to 750 in the TS table: 2 Deno tests and 1 Dart test red; bottle 500 to 750 in the Dart table: 2 Dart tests red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the app's sizes moved into one table; flutter analyze clean; the water sheet's own typing test stays green." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "no key or value shape changes: the same ml are written through the same addWater." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 16:01 IST from the merge commit 71ba3feb7 (PR #548): ai-proxy v142, ai-media-proxy v47, proactive-coach-promotion v28, evaluate-rank-promotions v36, weekly-report v58 (every function whose bundle holds a changed file); the live files equal the merge commit file for file (decoded multipart body) and each function answers its own 401 to an anon bearer. Rollback point: the previous live version of each, found equal to a known commit before the deploy." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job reads this." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture holds the app's table and the server's port equal; the call sites are pinned." }
impact_analysis: >
  A bottle said to the coach is 500 ml, as in the app; a small glass (150) and a large bottle (750) are now known to it. No visible app change.
---

# Coach water sizes: the app's table (a bottle is 500 ml)

See the front matter.
