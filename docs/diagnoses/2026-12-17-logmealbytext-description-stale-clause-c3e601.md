---
bug_id: c3e601
date: 2026-12-17
batch: coach-one-rule-b3
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach's logMealByText tool description told the model that meal suggestions belong to suggestMeal, coming later in Phase C. suggestMeal has been a registered tool for months, so the model was told a tool it holds does not exist yet. The same description also described a 5-second auto-confirm card the app removed; that sentence is already rewritten whenever the write-claim or meal-items rule is on (the live state).
concept: Rule 25 (coach and app use one rule), OI-601. A tool description stating app behaviour that is no longer true.
sot_registry_entry: coach_write_claim_wording
writers:
  - { file: supabase/functions/_shared/tools/nutrition/logMealByText.ts, method: "description: the clause now reads (the suggestMeal tool answers that, when it is offered)", line: 105 }
  - { file: supabase/functions/_shared/parity_declarations.ts, method: "PARITY_TOOL_TEXTS row logMealByText.suggestMeal (old text in PARITY_TOOL_OLD, parity_text_legacy.ts): the parity switch off serves the frozen bytes", line: 88 }
readers:
  - { file: supabase/functions/_shared/tool-loop.ts, method_or_widget: "runToolLoop: applyWriteClaimDescriptions, toolToFunctionDeclaration, then applyParityDeclarations (the declarations the model is served)", line: 370 }
  - { file: lib/features/ai_coach/widgets/tool_confirm_card.dart, method_or_widget: "the tool card: explicit Apply / Dismiss for every class, no countdown (the app behaviour the text must match)", line: 41 }
hive_key_prefix: none
hive_key_formula: "not applicable"
sync_methods: [none]
restore_methods: [none]
cloud_table: none
cloud_columns: [none]
contract_test_path: supabase/functions/_shared/parity_text_rules_test.ts
related_bugs: [e2b7d4, b3f7a1, 90a784]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a second copy of an app rule on the server. Not a recurrence of one earlier bug (docs/diagnoses/INDEX.md searched 2026-12-17). Known-good fix: one port or one text source, held to the app by a fixture or a parity test both sides read.
ist_handling: not_applicable (no date).
cross_account_guard: not_applicable (pure rule or prompt text; no per-user write path changes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The frozen goldens (parity_texts_pre_3d_iii.json, tool_declarations_pre_3d_i.json) are untouched: the clause is a parity pair, so the switch off maps it back and the OFF comparison stays byte for byte. The pair and the write-claim layer never touch one span (asserted: neither text contains or is contained in MEAL_OLD_CARD / MEAL_OLD_LOG or their new twins, and the write-claim-on declaration still holds MEAL_NEW_CARD and MEAL_NEW_LOG). The wording does not tell a free user to call a tool they are not offered (suggestMeal is PRO). The 5-second card sentence is served only with BOTH DISABLE_WRITE_CLAIM_RULE and DISABLE_COACH_MEAL_ITEMS_RULE set: the emergency-off record, unchanged and stated in the registry row.
proposed_fix: >
  Base description clause corrected, carried as a parity pair (row count 25 to 26; parity_texts_on_3d_iii.json re-captured). A sweep test reads every served declaration with all rules on.
regression_test_planned: >
  supabase/functions/_shared/parity_text_rules_test.ts: the once-only row check, the span check, and the sweep (free and PRO, meal-items on and off: no description of any tool or field holds auto-confirm, 5-second, 5 seconds, coming later, Phase C or Phase D; more than 100 descriptions read). MUTATION PROOF (self-attested, applied once, match count 1, restored): the old clause put back in logMealByText.ts: 2 tests red (the once-only row check and the sweep).
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code change." }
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
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the served declaration is built in the test by the same three calls tool-loop.ts makes." }
impact_analysis: >
  The model is no longer told suggestMeal does not exist. No app change.
---

# logMealByText description: no tool that is coming later

See the front matter.
